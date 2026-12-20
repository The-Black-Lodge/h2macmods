# The app's private folder and records.
use strict;
use warnings;
use Test::More;
use Errno ();
use JSON::PP ();
use POSIX ();
use SafeTest qw(setup load_app write_file read_file special_names tree);

my $root = setup();
load_app();

sub mode { return (stat $_[0])[2] & 07777 }

# ---- Folders ----
umask 0;
my $data = main::private_folder("$root/home/data");
is(mode($data), 0700, 'a new folder is private, whatever the umask is');
chmod 0755, $data or die $!;
main::private_folder($data);
is(mode($data), 0700, 'an open folder is made private');
write_file("$root/home/file", 'mine');
symlink "$root/mods", "$root/home/link" or die $!;
chmod 0755, "$root/mods" or die $!;
ok(!eval { main::private_folder("$root/home/$_"); 1 }, "a $_ isn't used as the folder") for qw(file link);
is(mode("$root/mods"), 0755, '...and what the link points to is not changed');

# ---- Saving and loading ----
my $path = "$data/mods.json";
my $load = sub { main::load_record($data, 'mods', $_[0] || 1) };
my $save = sub { my ($value, $format, $reader) = @_; main::save_record($data, 'mods', $format || 1, { value => $value }, $reader) };
is($load->()->{status}, 'missing', 'nothing saved yet');
$save->("caf\x{e9} \x{1f3ae}");
is($load->()->{status}, 'ok', 'a saved record loads');
is($load->()->{data}{value}, "caf\x{e9} \x{1f3ae}", '...with the same data');
is(mode($path), 0600, '...and the file is private');
$save->(2);
is($load->()->{data}{value}, 2, 'a second save replaces it');
is(mode("$path.backup"), 0600, 'the backup is private too');
main::save_record($data, 'types', 1, { number => 1.5, big => 12345678901, yes => JSON::PP::true, none => undef, text => '01', list => [1, '1'] });
is(main::load_record($data, 'types', 1)->{status}, 'ok', 'every kind of value keeps its checksum');

# ---- Damage ----
my $good = read_file($path);
for my $bad ('', '{', '[]', substr($good, 0, 40), $good =~ s/"value" : 2/"value" : 3/r, $good =~ s/"mods"/"other"/r,
    $good =~ s/"format" : 1/"format" : "x"/r, $good =~ s/"sha256" : "\w+"/"sha256" : null/r) {
    write_file($path, $bad);
    my $found = $load->();
    is($found->{status}, 'backup', 'damage is found: ' . substr($bad =~ s/\s+/ /gr, 0, 30));
    is($found->{data}{value}, "caf\x{e9} \x{1f3ae}", '...and the backup is used');
}
my $old_backup = read_file("$path.backup");
$save->(4);
is(read_file("$path.backup"), $old_backup, 'a damaged copy never replaces the good backup');
is($load->()->{data}{value}, 4, '...and the new record is good');

write_file("$root/mods/plugins/A-Mod/main.lua", 'mod');
my $mods = tree("$root/mods");
write_file($_, 'damaged') for $path, "$path.backup";
is($load->()->{status}, 'damaged', 'two damaged copies have no data');
ok(!exists $load->()->{data}, '...not even some of it');
is_deeply(tree("$root/mods"), $mods, '...and the mods are not changed');
unlink $path or die $!;
is($load->()->{status}, 'damaged', 'a missing copy and a damaged backup are damaged, not missing');

# ---- Files that can't be opened ----
unlink "$path.backup" or die $!;
$save->(5);
$save->(6);
chmod 0000, $path or die $!;
my $before = read_file("$path.backup");
is($load->()->{status}, 'unreadable', "a file that can't be opened is not called damaged");
ok(!eval { $save->(7); 1 }, '...and is not replaced');
chmod 0600, $path or die $!;
is($load->()->{data}{value}, 6, '...so its data is still there');
is(read_file("$path.backup"), $before, '...and so is the backup');
rename $path, "$data/real" or die $!;
symlink "$data/real", $path or die $!;
is($load->()->{status}, 'unreadable', 'a link is not followed');
unlink $path or die $!;
POSIX::mkfifo($path, 0600) or die $!;
is($load->()->{status}, 'unreadable', "a pipe doesn't make the app wait");
unlink $path or die $!;
rename "$data/real", $path or die $!;

# ---- Failed saves ----
sub fails_safely {
    my ($name, $stop) = @_;
    my $start = tree($data);
    ok(!eval { $stop->(); 1 }, "$name: the save fails");
    my $end = tree($data);
    is($end->{'/mods.json'}, $start->{'/mods.json'}, '...the current record stays');
    is($load->()->{data}{value}, 6, '...and still loads');
    is_deeply([grep { /\.new-/ } keys %$end], [], '...with no unfinished files');
}
{
    no warnings 'redefine';
    my $real_write = \&main::write_all;
    # Fill the disk partway through each file: the backup first, then the record.
    for my $number (1, 2) {
        my $count = 0;
        local *main::write_all = sub {
            my ($file, $bytes) = @_;
            return $real_write->($file, $bytes) if ++$count != $number;
            syswrite $file, substr $bytes, 0, 10;
            $! = Errno::ENOSPC();
            die "$!\n";
        };
        fails_safely("a full disk at file $number", sub { $save->(8) });
        like($@, qr/No space left/, '...and gives the cause') if $@;
    }
    local *main::write_all = sub { $real_write->($_[0], substr $_[1], 1) };
    fails_safely('wrong data on the disk', sub { $save->(8) });
}
chmod 0500, $data or die $!;
fails_safely('a folder that cannot be changed', sub { $save->(8) });
chmod 0700, $data or die $!;

# Stop the process at every file step. Each time, a full record must still load.
for my $step (1 .. 12) {
    my $pid = fork;
    die $! unless defined $pid;
    if (!$pid) {
        no warnings 'redefine';
        my $at = 0;
        for my $name (qw(write_all read_private_file)) {
            no strict 'refs';
            my $real = \&{"main::$name"};
            *{"main::$name"} = sub {
                POSIX::_exit(7) if ++$at == $step;
                my $result = $real->(@_);
                POSIX::_exit(7) if ++$at == $step;
                return $result;
            };
        }
        eval { $save->(9) };
        POSIX::_exit(0);
    }
    waitpid $pid, 0;
    my $found = $load->();
    ok($found->{status} eq 'ok' && ($found->{data}{value} == 6 || $found->{data}{value} == 9), "stopped at step $step: a full record loads");
}

# ---- Newer and older formats ----
$save->(10);
main::save_record($data, 'mods', 2, { value => 11, extra => 'new' }, 1);
like(read_file("$data/mods.format-1.json"), qr/"value" : 10/, 'a format change keeps a copy in the old format');
is(mode("$data/mods.format-1.json"), 0600, '...which is private');
my $found = $load->(1);
is($found->{status}, 'ok', 'the older version can read a new format that allows it');
is($found->{data}{extra}, 'new', '...including keys it does not know');
$before = tree($data);
ok(!eval { $save->(12, 1); 1 }, "...but it can't save over it");
is_deeply(tree($data), $before, '...or change any file');
main::save_record($data, 'mods', 3, { value => 13 });
like(read_file("$data/mods.format-2.json"), qr/"value" : 11/, 'each format change keeps its own copy');
$found = $load->(2);
is($found->{status}, 'too_new', 'a format it cannot read is too new, even though the backup can be read');
ok(!exists $found->{data}, '...and has no data');
$before = tree($data);
ok(!eval { $save->(14, 2); 1 }, '...and is never replaced');
is_deeply(tree($data), $before, '...in any file');
unlink $path or die $!;
is($load->(1)->{status}, 'backup', 'the backup is used if the new record is gone');
ok(!eval { $save->(15, 1); 1 }, "...but an older version still can't save over a newer format");

# ---- Names that cause problems ----
for my $name (special_names()) {
    main::private_folder("$root/home/$name");
    main::save_record("$root/home/$name", 'mods', 1, { name => 'ok' }) for 1, 2;
    unlink "$root/home/$name/mods.json" or die $!;
    is(main::load_record("$root/home/$name", 'mods', 1)->{status}, 'backup', 'saves and loads in: ' . substr $name, 0, 20);
}

# ---- A different mod folder ----
my $loader = "$root/home/Library/Application Support/Hell2Pomegranate";
ok(!main::uses_other_mod_root($loader, $loader), 'the usual folder, before it exists');
ok(!main::uses_other_mod_root("$loader/", $loader), '...even with an extra slash');
ok(main::uses_other_mod_root("$root/mods", $loader), 'a different folder');
write_file("$loader/plugins/A-Mod/main.lua", '');
symlink $loader, "$root/home/same" or die $!;
ok(!main::uses_other_mod_root("$root/home/same", $loader), 'a link to the usual folder is the same folder');
ok(main::uses_other_mod_root("$root/mods", $loader), 'two folders that exist');
for my $other (0, 1) {
    for my $screen (qw(landing browse)) {
    my $state = main::new_state(other_root => $other, screens => [{ name => $screen }]);
    my $shown = join ' ', main::render_screen($state, 100, 10);
    # The status line under a list has less room, so the end of the warning can be cut.
    is($shown =~ /not the mod folder that Hell2Pomegranate/ ? 1 : 0, $other, ($other ? 'the app shows it: ' : 'the usual folder has no warning: ') . $screen);
    }
}

# ---- Preparing files ----
my $staging = main::staging_folder($data, "$root/mods");
is($staging, "$data/staging", "files are prepared in the app's folder");
is((stat $staging)[0], (stat "$root/mods")[0], '...on the same disk as the mods');
is(mode($staging), 0700, '...and the folder is private');
ok(!eval { main::staging_folder($data, "$root/missing"); 1 }, 'a missing mod folder stops this');
ok(!-e "$root/missing", '...without making it');

done_testing();
