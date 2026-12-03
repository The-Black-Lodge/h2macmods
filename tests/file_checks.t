# Comparing the files of a mod with its record. These checks only read files.
use strict;
use warnings;
use Test::More;
use POSIX ();
use Time::HiRes ();
use SafeTest qw(setup load_app make_command make_mod write_file special_names tree);

my $root = setup();
my ($mods, $data) = ("$root/mods", "$root/home/data");
load_app(pgrep => make_command('pgrep', 'exit 1;'));

my $state;
sub new_app { $state = main::new_state(root => $mods, data_root => $data, cache_root => "$root/home/cache"); main::check_mods($state); finish() }
sub finish {
    my $end = Time::HiRes::time() + 10;
    while (@{ $state->{tasks} } && Time::HiRes::time() < $end) { main::check_tasks($state->{tasks}); Time::HiRes::sleep(0.01) }
}
sub check {
    my ($name) = @_;
    my %paths = main::mod_paths($mods, $name, $state->{mods}{$name});
    return main::compare_files($state->{records}{$name}, main::hash_files(\%paths));
}
sub names { my ($result) = @_; return join ' | ', map { "$_: @{ $result->{$_} }" } grep { @{ $result->{$_} } } qw(changed added missing unknown) }

# ---- Comparing ----
my $a = { size => 1, sha256 => 'a' };
my $b = { size => 1, sha256 => 'b' };
my %old = ('plugins/same' => $a, 'plugins/changed' => $a, 'plugins/missing' => $a, 'plugins/link' => { link => 'x' }, 'plugins/retarget' => { link => 'x' },
    'plugins/to-link' => $a, 'plugins/special' => { other => 1 }, 'config/a.cfg' => $a);
my %now = ('plugins/same' => $a, 'plugins/changed' => $b, 'plugins/added' => $a, 'plugins/link' => { link => 'x' }, 'plugins/retarget' => { link => 'y' },
    'plugins/to-link' => { link => 'x' }, 'plugins/special' => { other => 1 });
my $installed = { source => 'thunderstore', files => \%old };
my $result = main::compare_files($installed, \%now);
is("@{ $result->{unchanged} }", 'plugins/link plugins/same', 'finds unchanged files and links');
is(names($result), 'changed: plugins/changed plugins/retarget plugins/special plugins/to-link | added: plugins/added | missing: plugins/missing | unknown: plugins/added',
    'finds changed, added and missing files, but ignores settings');
is_deeply([@$result{qw(packaged same)}], [1, 0], 'the record is for the package, and the files are not the same');
ok(main::compare_files({ source => 'thunderstore', files => { 'plugins/same' => $a, 'config/a.cfg' => $a } }, { 'plugins/same' => $a })->{same}, 'finds a mod with no changes');
for my $test (['an existing mod', { source => 'existing', files => { 'plugins/same' => $a } }], ['a different version', { %$installed, found => { manifest => '2' } }],
    ['no list of files', { source => 'thunderstore', files => undef }], ['no record', undef]) {
    my ($name, $record) = @$test;
    $result = main::compare_files($record, { 'plugins/same' => $a });
    is_deeply([$result->{packaged}, $result->{unknown}], [0, ['plugins/same']], "with $name, every file could be the user's");
}
ok(!main::compare_files($_, {})->{same}, 'nothing is called unchanged without a list of files') for undef, { source => 'existing', files => undef };

# ---- Real files ----
make_mod($mods, 'A-Mod');
make_mod("$mods/disabled", 'B-Off');
new_app();
my $record = $state->{records}{'A-Mod'};
main::save_mod_records($state, { %{ $state->{records} }, 'A-Mod' => main::installed_record(%$record, chosen => 1, package => {}) });
my $before = tree($mods);
ok(check('A-Mod')->{same}, 'a mod with no changes');
ok(check('B-Off')->{same}, '...also if it is disabled');
is_deeply(tree($mods), $before, '...and the check changes no files');

my $files = check('A-Mod')->{files};
my %paths = main::mod_paths($mods, 'A-Mod', 'on');
ok(main::check_same_files(\%paths, $files), 'a second check finds no changes');
my $main = "$mods/plugins/A-Mod/main.lua";
my %changes = (
    'a changed file'            => [sub { write_file($main, '-- B-Mod') }, 'changed: plugins/main.lua'],
    'a missing file'            => [sub { unlink $main or die $! }, 'missing: plugins/main.lua'],
    'an added file'             => [sub { write_file("$mods/plugins_data/A-Mod/cache/new", 'x') }, 'added: plugins_data/cache/new | unknown: plugins_data/cache/new'],
    'a file that becomes a link' => [sub { unlink $main or die $!; symlink "$root/home/x", $main or die $! }, 'changed: plugins/main.lua'],
    'a special file'            => [sub { POSIX::mkfifo("$mods/plugins/A-Mod/pipe", 0600) or die $! }, 'added: plugins/pipe | unknown: plugins/pipe'],
);
for my $name (sort keys %changes) {
    my ($change, $expected) = @{ $changes{$name} };
    $change->();
    ok(!eval { main::check_same_files(\%paths, $files); 1 } && $@ =~ /changed after the check/, "$name: the second check stops the change");
    $result = check('A-Mod');
    is(names($result), $expected, "$name: found");
    ok(!$result->{same}, '...so the mod is not called unchanged');
    unlink $main, "$mods/plugins/A-Mod/pipe";
    main::remove_folder($mods, "$mods/plugins_data/A-Mod/cache") if -e "$mods/plugins_data/A-Mod/cache";
    write_file($main, "-- A-Mod\n");
}
write_file("$mods/config/A-Mod.cfg", 'changed');
write_file("$mods/config/A-Mod/a.cfg", 'changed');
ok(check('A-Mod')->{same}, 'changed settings are normal');

# ---- A file that cannot be read ----
chmod 0000, $main or die $!;
ok(!eval { check('A-Mod'); 1 }, "a file that can't be read stops the check");
like($@, qr/Cannot open.*main\.lua/, '...with the reason');
chmod 0644, $main or die $!;

# ---- Progress, links and special names ----
write_file("$mods/plugins/A-Mod/large", 'x' x 20_000_000);
my @progress;
main::hash_files(\%paths, sub { push @progress, [@_] });
cmp_ok(scalar @progress, '>', 2, 'a long check shows progress');
ok(!grep({ $_->[0] > $_->[1] } @progress), '...with a real total');
unlink "$mods/plugins/A-Mod/large" or die $!;

write_file("$root/home/outside/file", 'x');
symlink "$root/home/outside", "$mods/plugins/A-Mod/link" or die $!;
is(names(check('A-Mod')), 'added: plugins/link | unknown: plugins/link', 'a linked folder is found, but not followed');
unlink "$mods/plugins/A-Mod/link" or die $!;
rename "$mods/plugins_data/A-Mod", "$root/home/real" or die $!;
symlink "$root/home/real", "$mods/plugins_data/A-Mod" or die $!;
is(names(check('A-Mod')), 'added: plugins_data | missing: plugins_data/data.txt | unknown: plugins_data', '...even if it is the whole data folder');
unlink "$mods/plugins_data/A-Mod" or die $!;
rename "$root/home/real", "$mods/plugins_data/A-Mod" or die $!;

for my $name (special_names()) {
    write_file("$mods/plugins/A-Mod/$name/$name", 'x');
    is("@{ check('A-Mod')->{added} }", "plugins/$name/$name", 'finds the exact name: ' . substr $name, 0, 20);
    main::remove_folder($mods, "$mods/plugins/A-Mod/$name");
}

done_testing();
