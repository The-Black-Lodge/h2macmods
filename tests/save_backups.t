# Checked save backups. Invented saves only. No internet, Steam, or real game files.
use strict;
use warnings;
use Test::More;
use SafeTest qw(setup load_app make_command make_folder read_file write_file special_names tree);

my $root = setup();
my $home = "$root/home";
my $data = "$home/data";
load_app(
    pgrep => make_command('pgrep', 'exit(-e "$ENV{HOME}/game-open" ? 0 : 1);'),
    df    => make_command('df', 'open my $f, "<", "$ENV{HOME}/df" or exit 1; print <$f>;'),
);
{
    no warnings qw(redefine once);
    *IO::Handle::sync = sub { 1 };
    *main::game_running = sub { return -e "$home/game-open" };
}
sub disk { my ($kb) = @_; write_file("$home/df", "Filesystem 1024-blocks Used Available Capacity Mounted on\nmap 1000 10 $kb 50% /\n") }
sub game { my ($open) = @_; $open ? write_file("$home/game-open", '') : unlink "$home/game-open" }
disk(10_000_000);
game(0);

my $saves = "$home/Library/Application Support/Supergiant Games/Hades II";
sub put_saves {
    write_file("$saves/Profile1.sav", 'profile-one');
    write_file("$saves/GlobalSettingsmacOS.sjson", 'settings');
    write_file("$saves/steam_autocloud.vdf", '"steam_autocloud"\n{\n}');
    write_file("$saves/Data Dumps/dump.txt", 'nested');
}
put_saves();

sub backup {
    my (%extra) = @_;
    return main::make_save_backup(
        data_root => $data, source => $saves, sync_ok => 1,
        metadata => { h2macos => '0.2.0', game => { depot => '1145355', manifest => '1' },
            mods => ['A-Mod'], last_start => 'modded' },
        %extra,
    );
}

# ---- Discovery ----
is_deeply(main::find_save_folders(home => $home), [$saves], 'finds the default save folder');
is_deeply(main::find_save_folders(home => "$home/empty"), [], '...or none');

# ---- Complete backup ----
my $one = backup();
is($one->{label}, 'complete', 'a usual backup is complete');
ok(-d $one->{path} && ($one->{path} =~ m{/save-backups/}), '...in save-backups');
ok($one->{files}{'Profile1.sav'} && $one->{files}{'steam_autocloud.vdf'}, '...includes profile and cloud file');
ok($one->{files}{'Data Dumps/dump.txt'}, '...and subfolders');
is(read_file("$saves/Profile1.sav"), 'profile-one', '...and does not change the original');
like($one->{record}{note}, qr/Matching files do not prove/, '...and does not claim saves work with other mods');
like($one->{record}{warning}, qr/public places/, '...and warns not to post backups');
is_deeply($one->{record}{mods}, ['A-Mod'], '...records the mod list');
like($one->{record}{mods_note}, qr/might not have been used/, '...with the might-not-have-been-used note');

# Second backup keeps the first
my $two = backup();
isnt($two->{path}, $one->{path}, 'a second backup uses a new folder');
ok(-d $one->{path}, '...and keeps the earlier one');

# ---- Open game ----
game(1);
ok(!eval { backup(); 1 }, 'an open game refuses a backup');
like($@, qr/Close Hades II/, '...with a clear reason');
game(0);

# ---- Unknown sync ----
ok(!eval { backup(sync_ok => 0); 1 }, 'unknown Steam Cloud sync refuses a backup');
like($@, qr/Cloud|sync/i, '...until the user confirms');

# ---- No space ----
disk(1);
ok(!eval { backup(); 1 }, 'low disk space refuses a backup');
like($@, qr/disk space/i, '...with a disk space reason');
disk(10_000_000);

# ---- Changing files ----
{
    no warnings 'redefine';
    my $real = \&main::hash_files;
    my $n = 0;
    local *main::hash_files = sub {
        $n++;
        my $got = $real->(@_);
        write_file("$saves/Profile1.sav", 'changed-during-backup') if $n == 1;
        return $got;
    };
    ok(!eval { backup(); 1 }, 'saves that change during the backup fail');
    like($@, qr/changed during the backup|not correct/i, '...and ask the user to try again');
}
write_file("$saves/Profile1.sav", 'profile-one');

# ---- Links out of the folder ----
symlink "$home/outside", "$saves/escape" or die $!;
write_file("$home/outside", 'secret');
ok(!eval { backup(); 1 }, 'a link in the save folder is not a complete backup');
like($@, qr/not safe to copy|link/i, '...with an unsafe-type reason');
unlink "$saves/escape";

# ---- Special path characters ----
my $special = (special_names())[0];
write_file("$saves/$special.txt", 'named');
my $named = backup();
ok($named->{files}{"$special.txt"}, 'backs up a save file whose name has special characters');
is(main::read_save_backup($named->{path})->{label}, 'complete', '...and the record still checks');

done_testing();
