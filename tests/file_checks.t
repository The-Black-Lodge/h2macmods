# Full checks of a mod's files. They only read files, and only start when the user chooses something.
use strict;
use warnings;
use Test::More;
use POSIX ();
use Time::HiRes ();
use SafeTest qw(setup load_app make_command make_mod write_file special_names tree);

my $root = setup();
my ($mods, $data) = ("$root/mods", "$root/home/data");
load_app(pgrep => make_command('pgrep', 'exit 1;'));

my ($state, @answer);
sub new_app { $state = main::new_state(root => $mods, data_root => $data, cache_root => "$root/home/cache"); main::check_mods($state); finish() }
sub finish {
    my $end = Time::HiRes::time() + 10;
    while (@{ $state->{tasks} } && Time::HiRes::time() < $end) { main::check_tasks($state->{tasks}); Time::HiRes::sleep(0.01) }
}
sub start { @answer = (); main::check_mod_files($state, $_[0], sub { @answer = ('done', @_) }, sub { @answer = ('failed', @_) }) }
sub check { start($_[0]); finish(); return $answer[1] }
sub names { my ($result) = @_; return join ' | ', map { "$_: @{ $result->{$_} }" } grep { @{ $result->{$_} } } qw(changed added missing unknown) }
sub details { my ($name) = @_; $state->{screens} = [{ name => 'details', mod => $name }]; return join "\n", map { $_->{text} } main::menu_items($state) }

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
like(details('A-Mod'), qr/Mod files: not checked$/m, 'at first, the files are not checked');
my $activity = @{ $state->{activity} };
main::handle_action($state, 'refresh', 20);
finish();
is((grep { $_->{text} =~ /checking the files/ } @{ $state->{activity} }) + 0, 0, 'a full check never starts by itself');

my $before = tree($mods);
ok(check('A-Mod')->{same}, 'a mod with no changes');
ok(check('B-Off')->{same}, '...also if it is disabled');
is_deeply(tree($mods), $before, '...and the check changes no files');
like(details('A-Mod'), qr/no files changed since the app installed this mod\. Last check: \d{4}.*can be different now/, 'the result and its date are shown');
like(details('B-Off'), qr/no files changed since the app found this mod/, '...without saying an existing mod is the same as its package');
new_app();
like(details('A-Mod'), qr/no files changed/, '...and saved');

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
    like(details('A-Mod'), qr/1 file changed since.*does not show that there is a problem/, '...and the app does not say what changed it');
    is_deeply($state->{records}{'A-Mod'}{files}, $record->{files}, '...and the record of its files stays');
    unlink $main, "$mods/plugins/A-Mod/pipe";
    main::remove_folder($mods, "$mods/plugins_data/A-Mod/cache") if -e "$mods/plugins_data/A-Mod/cache";
    write_file($main, "-- A-Mod\n");
}
write_file("$mods/config/A-Mod.cfg", 'changed');
write_file("$mods/config/A-Mod/a.cfg", 'changed');
ok(check('A-Mod')->{same}, 'changed settings are normal');

# ---- Mods that come back ----
for my $changed (0, 1) {
    rename "$mods/plugins/A-Mod", "$root/home/away" or die $!;
    rename "$mods/plugins_data/A-Mod", "$root/home/away-data" or die $!;
    main::check_mods($state);
    rename "$root/home/away", "$mods/plugins/A-Mod" or die $!;
    rename "$root/home/away-data", "$mods/plugins_data/A-Mod" or die $!;
    write_file($main, 'different') if $changed;
    main::check_mods($state);
    like(details('A-Mod'), qr/version not confirmed/, 'a mod that came back is not trusted');
    check('A-Mod');
    $changed ? like(details('A-Mod'), qr/version not confirmed/, '...and still is not if its files changed')
        : unlike(details('A-Mod'), qr/version not confirmed/, '...until all of its files are the same');
}
write_file($main, "-- A-Mod\n");
check('A-Mod');

# ---- Checks that can't finish ----
my $saved = $state->{records};
chmod 0000, $main or die $!;
check('A-Mod');
is($answer[0], 'failed', "a file that can't be read stops the check");
like($answer[1], qr/Cannot open.*main\.lua/, '...with the reason');
chmod 0644, $main or die $!;
is_deeply($state->{records}, $saved, '...and no result is saved');
for my $test (['moved', sub { SafeTest::move_mod($mods, 'A-Mod', 'off') }, sub { SafeTest::move_mod($mods, 'A-Mod', 'on') }, qr/moved during the check/],
    ['removed', sub { rename "$mods/plugins/A-Mod", "$root/home/away" or die $!; rename "$mods/plugins_data/A-Mod", "$root/home/away-data" or die $! },
        sub { rename "$root/home/away", "$mods/plugins/A-Mod" or die $!; rename "$root/home/away-data", "$mods/plugins_data/A-Mod" or die $! }, qr/moved during the check|Cannot/]) {
    my ($name, $change, $fix, $error) = @$test;
    start('A-Mod');
    Time::HiRes::sleep(0.2);    # it's finished, but the app hasn't seen the result
    $change->();
    finish();
    like("@answer", qr/^failed .*$error/, "a mod that is $name during the check has no result");
    $fix->();
    main::check_mods($state);
}
start('A-Mod');
main::cancel_activity($state, $state->{activity}[0]);
like("@answer", qr/^failed .*canceled/, 'a check can be canceled');
is(check('Z-None'), "This mod is not installed.\n", 'a mod has to be installed');
make_mod("$mods/disabled", 'A-Mod');
main::check_mods($state);
like(check('A-Mod'), qr/enabled copy and a disabled copy/, "a mod with two copies isn't checked, because either could be right");
main::remove_folder($mods, "$mods/disabled/$_/A-Mod") for qw(plugins plugins_data);
main::check_mods($state);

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

# ---- From the app ----
$state->{screens} = [{ name => 'details', mod => 'A-Mod', item => 'check', part => 0 }];
main::handle_action($state, 'enter', 20);
like($state->{activity}[0]{text}, qr/checking the files of A-Mod/, 'it can be started from Details');
finish();
like($state->{message}, qr/check is complete/, '...and says when it finishes');
is_deeply([map { $_->{name} } @{ $state->{screens} }], ['details'], '...without changing the screen');

done_testing();
