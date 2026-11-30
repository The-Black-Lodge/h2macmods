# Enabling and disabling mods: the plan, the question, and all-or-nothing changes.
use strict;
use warnings;
use Test::More;
use POSIX ();
use Time::HiRes ();
use SafeTest qw(setup load_app make_command make_folder make_mod move_mod read_file write_file special_names tree);

my $root  = setup();
my $where = { root => "$root/mods", data_root => "$root/home/data" };
my ($mods, $data) = @$where{qw(root data_root)};
load_app(
    pgrep => make_command('pgrep', 'exit(-e "$ENV{HOME}/game-open" ? 0 : 1);'),
    df    => make_command('df', 'print "Disk 1 2 3 4 5\nx 1000 10 100000000 5% /\n";'),
);
sub game { my ($open) = @_; $open ? write_file("$root/home/game-open", '') : unlink "$root/home/game-open" }

my $state;
sub new_app { $state = main::new_state(%$where, cache_root => "$root/home/cache"); main::check_change($state); main::check_mods($state); finish() }
sub finish {
    my $end = Time::HiRes::time() + 15;
    while (@{ $state->{tasks} } && Time::HiRes::time() < $end) { main::check_tasks($state->{tasks}); Time::HiRes::sleep(0.01) }
}
sub fresh { for my $path ($mods, $data) { main::remove_folder($root, $path) if -e $path } make_folder($mods); game(0) }
sub off { my ($name, @needs) = @_; return make_mod("$mods/disabled", $name, @needs) }
sub on { my ($name, @needs) = @_; return make_mod($mods, $name, @needs) }
sub files { my $tree = tree($mods); return { map { $_ => $tree->{$_} } grep { !m{/\z} } keys %$tree } }
sub make_plan { my ($mod, $action) = @_; return eval { main::plan_toggle($where, $mod, $action) } || { error => $@ } }
sub others { my ($plan) = @_; return $plan->{error} || join ' ', @{ $plan->{others} } }
sub statuses { my $found = main::inspect_mods($mods); return join ' ', map { "$_=$found->{$_}" } sort keys %$found }
sub toggle { my ($mod, $action) = @_; my $plan = main::plan_toggle($where, $mod, $action); return main::run_change($where, main::toggle_options($where, $plan)) }
sub question { my $dialog = $state->{dialog} or return ''; return join "\n", $dialog->{title}, @{ $dialog->{text} } }
sub press { my ($action) = @_; $state->{deliberate} = 1; main::handle_action($state, $action, 20) }
no warnings 'redefine';

# ---- What each action includes ----
fresh();
on('A-Base');
on('B-Middle', 'A-Base-1.0.0', 'Hell2Modding-Hell2Modding-1.0.0');
on('C-Top', 'B-Middle-1.2.3');
on('D-Alone');
off('E-Off', 'A-Base-1.0.0');
write_file("$mods/config/A-Base.cfg", 'settings');
my $before = files();
is(others(make_plan('A-Base', 'disable')), 'B-Middle C-Top', 'disabling includes mods that need it, directly or not');
is(others(make_plan('C-Top', 'disable')), '', '...but not the mods it needs');
is(others(make_plan('D-Alone', 'disable')), '', '...or other mods');
is(scalar @{ make_plan('A-Base', 'disable')->{moves} }, 6, 'the plan has both folders of each mod');
is_deeply(files(), $before, 'a plan changes nothing');

is(toggle('A-Base', 'disable')->{status}, 'complete', 'disables all of them together');
is(statuses(), 'A-Base=off B-Middle=off C-Top=off D-Alone=on E-Off=off', '...and nothing else');
is(read_file("$mods/disabled/plugins_data/B-Middle/data.txt"), "data for B-Middle\n", '...with their data');
is(read_file("$mods/config/A-Base.cfg"), 'settings', '...but settings stay');
is(others(make_plan('B-Middle', 'enable')), 'A-Base', 'enabling includes disabled mods it needs, but not Hell2Modding or mods that need it');
is(others(make_plan('C-Top', 'enable')), 'A-Base B-Middle', '...directly or not');
toggle('B-Middle', 'enable');
is(statuses(), 'A-Base=on B-Middle=on C-Top=off D-Alone=on E-Off=off', '...and enables only those');
toggle('C-Top', 'enable');
is_deeply(files(), $before, 'disabling and then enabling puts every file back');
ok(!-e "$data/staging" || !%{ tree("$data/staging") }, '...with no temporary files');

move_mod($mods, 'A-Base', 'off');
is(others(make_plan('C-Top', 'disable')), '', 'a mod whose needed mod is already disabled can be disabled');
move_mod($mods, 'C-Top', 'off');
is(others(make_plan('C-Top', 'enable')), 'A-Base', 'a needed mod can be behind one that is already enabled');

# Mods that need each other
fresh();
on('A-Loop', 'B-Loop-1.0.0');
on('B-Loop', 'A-Loop-1.0.0', 'B-Loop-1.0.0');
is(others(make_plan('A-Loop', 'disable')), 'B-Loop', 'mods that need each other are disabled together');
toggle('A-Loop', 'disable');
is(others(make_plan('B-Loop', 'enable')), 'A-Loop', '...and enabled together');
toggle('B-Loop', 'enable');
is(statuses(), 'A-Loop=on B-Loop=on', '...in one change');

# A mod with no data folder
fresh();
on('A-Mod');
main::remove_folder($mods, "$mods/plugins_data/A-Mod");
toggle('A-Mod', 'disable');
is(statuses(), 'A-Mod=off', 'a mod with one folder can be disabled');
toggle('A-Mod', 'enable');
is(statuses(), 'A-Mod=on', '...and enabled');

# ---- What each mod needs ----
fresh();
on('A-Base');
on('B-Hidden');
off('C-Hidden');
main::private_folder($data);
my %record = (source => 'thunderstore', version => '1.0.0', confirmed => 1, needs => ['A-Base-1.0.0']);
main::save_record($data, 'mods', 1, { 'B-Hidden' => \%record, 'C-Hidden' => \%record });
is(others(make_plan('A-Base', 'disable')), 'B-Hidden', 'a need that the installed manifest leaves out is in the record');
move_mod($mods, $_, 'off') for qw(A-Base B-Hidden);
is(others(make_plan('C-Hidden', 'enable')), 'A-Base', '...for enabling too');
main::save_record($data, 'mods', 1, { 'C-Hidden' => { %record, found => { manifest => '2.0.0' } } });
is(others(make_plan('C-Hidden', 'enable')), '', "...but not for a different version");
main::save_record($data, 'mods', 1, { 'C-Hidden' => { %record, source => 'existing' } });
is(others(make_plan('C-Hidden', 'enable')), '', "...or for a mod the app didn't install");

fresh();
on('A-Base');
off('B-Newer', 'A-Base-2.0.0');
main::private_folder($data);
main::save_record($data, 'mods', 1, { 'A-Base' => { version => '1.5.0', confirmed => 1 } });
is_deeply(make_plan('B-Newer', 'enable')->{warnings}, ['B-Newer needs A-Base 2.0.0 or newer, but version 1.5.0 is installed.'], 'warns if a needed mod is too old');
for my $version ('2.0.0', '2.1.0', '10.0.0', 'x') {
    main::save_record($data, 'mods', 1, { 'A-Base' => { version => $version, confirmed => 1 } });
    is_deeply(make_plan('B-Newer', 'enable')->{warnings}, [], "...but not for $version");
}
main::save_record($data, 'mods', 1, { 'A-Base' => { version => '1.5.0', confirmed => 0 } });
is_deeply(make_plan('B-Newer', 'enable')->{warnings}, [], "...or if the version isn't confirmed, because manifests can be wrong");

# ---- Plans that stop ----
sub stops {
    my ($name, $pattern, $mod, $action) = @_;
    my $before = files();
    like(make_plan($mod, $action)->{error} || 'no error', $pattern, "$name: stops, and says why");
    is_deeply(files(), $before, "$name: nothing changes");
}
fresh();
off('A-Mod', 'B-Missing-1.0.0', 'C-Off-1.0.0');
off('C-Off', 'D-Missing-1.0.0');
stops('missing mods', qr/not installed.*B-Missing \(A-Mod\); D-Missing \(C-Off\)/s, 'A-Mod', 'enable');
write_file("$mods/plugins_data/B-Missing/data", 'x');
main::private_folder($data);
main::save_record($data, 'mods', 1, { 'B-Missing' => {} });
stops('a missing mod with data left', qr/not installed.*B-Missing/, 'A-Mod', 'enable');

fresh();
on('A-Base');
on('B-Needs', 'A-Base-1.0.0');
stops('already enabled', qr/A-Base is not disabled now/, 'A-Base', 'enable');
stops('not installed', qr/Z-None is not enabled now/, 'Z-None', 'disable');
game(1);
stops('the game is open', qr/Hades II is open/, 'A-Base', 'disable');
game(0);
off('B-Needs');
stops('two copies', qr/B-Needs needs attention.*enabled copy and a disabled copy/, 'B-Needs', 'disable');
stops('two copies of a mod that needs it', qr/B-Needs needs attention/, 'A-Base', 'disable');
main::remove_folder($mods, "$mods/plugins/B-Needs");
stops('folders in different places', qr/B-Needs needs attention.*Some folders/, 'B-Needs', 'enable');
main::remove_folder($mods, "$mods/disabled/plugins/B-Needs");
on('B-Needs', 'A-Base-1.0.0');
main::remove_folder($mods, "$mods/disabled/plugins_data/B-Needs");
write_file("$mods/plugins/B-Needs/manifest.json", '{broken');
stops('a manifest that cannot be read', qr/Cannot read the dependencies.*B-Needs/, 'A-Base', 'disable');
main::remove_folder($mods, "$mods/plugins/B-Needs");

# Links
for my $test (['../../home/linked', 0], ["$root/home/linked", 1]) {
    my ($target, $works) = @$test;
    fresh();
    on('A-Link');
    main::remove_folder("$root/home", "$root/home/linked") if -e "$root/home/linked";
    rename "$mods/plugins/A-Link", "$root/home/linked" or die $!;
    symlink $target, "$mods/plugins/A-Link" or die $!;
    if (!$works) {
        stops('a relative link', qr/relative link/, 'A-Link', 'disable');
        next;
    }
    my $linked = tree("$root/home/linked");
    toggle('A-Link', 'disable');
    is(readlink "$mods/disabled/plugins/A-Link", $target, 'a full link moves');
    is_deeply(tree("$root/home/linked"), $linked, '...and its files stay');
}

# ---- All or nothing, at every step ----
sub three { fresh(); on('A-Base'); on('B-Middle', 'A-Base-1.0.0'); on('C-Top', 'B-Middle-1.0.0'); on('D-Alone') }
for my $action (qw(disable enable)) {
    my ($count, $complete) = (0, 0);
    for my $how (qw(fail stop)) {
        for my $undo_too (0, 1) {
            for my $number (1 .. 40) {
                three();
                toggle('A-Base', 'disable') if $action eq 'enable';
                my $start = files();
                my $run = sub {
                    my ($real_do, $real_undo, $at, $back) = (\&main::do_step, \&main::undo_step, 0, 0);
                    local *main::do_step = sub {
                        if (++$at == $number) { $how eq 'fail' || $undo_too ? die "A test failure.\n" : POSIX::_exit(9) }
                        $real_do->(@_);
                    };
                    local *main::undo_step = sub {
                        if ($undo_too && ++$back == 2) { $how eq 'fail' ? die "A test failure.\n" : POSIX::_exit(9) }
                        $real_undo->(@_);
                    };
                    my $result = toggle($action eq 'enable' ? 'C-Top' : 'A-Base', $action);
                    return $result->{status};
                };
                my $pid = fork;
                die $! unless defined $pid;
                POSIX::_exit($run->() eq 'complete' ? 0 : 1) if !$pid;
                waitpid $pid, 0;
                main::recover_change($where);
                if ($? == 0) { $complete++; last }
                $count++;
                my $now = files();
                if (join("\0", %$now{sort keys %$now}) ne join("\0", map { $_, $start->{$_} } sort keys %$start)) {
                    is_deeply($now, $start, "$action: $how at step $number" . ($undo_too ? ', and again while undoing' : ''));
                }
            }
        }
    }
    cmp_ok($count, '>', 20, "$action: after $count failures and stops, every file was back");
    is($complete, 4, '...and it works with no failure');
    is(main::open_change($data), undef, '...with nothing left to recover');
}

# ---- The question ----
three();
new_app();
$state->{screens} = [{ name => 'landing' }, { name => 'installed' }];
($state->{lists}{installed}{selected}) = grep { $state->{lists}{installed}{rows}[$_]{package}{full_name} eq 'A-Base' } 0 .. 3;
$before = files();
press('toggle');
like(question(), qr/Disable A-Base\?.*also disables 2 mods that cannot work without it:\n  B-Middle\n  C-Top.*Warning:.*backup.*does not download.*puts all the mods back/s,
    'the question shows every change, a warning, and what happens if it fails');
is($state->{dialog}{choice}, 'cancel', '...with Cancel selected');
is_deeply(files(), $before, '...and changes nothing');
press('enter');
like($state->{message}, qr/Canceled\. The app did not disable any mods/, 'Cancel works');
press('toggle');
press('right');
press('enter');
ok(!$state->{dialog}, 'one question starts the change');
finish();
is(statuses(), 'A-Base=off B-Middle=off C-Top=off D-Alone=on', '...and makes all of it');
is($state->{message}, 'Disabled A-Base and 2 mods that cannot work without it', '...and says so');
is(main::current_row($state)->{package}{full_name}, 'A-Base', '...and keeps the same mod selected');
ok(main::current_row($state)->{off}, '...with its new status');

main::ask_to_toggle($state, 'D-Alone', 'disable');
like(question(), qr/Disable D-Alone\?.*does not disable other mods/s, 'it asks even for one mod');
press('escape');
main::ask_to_toggle($state, 'C-Top', 'enable');
like(question(), qr/Enable C-Top\?.*also enables 2 mods that it needs:\n  A-Base\n  B-Middle/s, 'enabling asks too');
unlike(question(), qr/can cause problems with the save/, '...without the warning for disabling');
press('right');
press('enter');
finish();
is($state->{message}, 'Enabled C-Top and 2 mods that it needs', '...and says what it enabled');
is_deeply(files(), $before, '...with every file back');

off('E-Needs', 'Z-Missing-1.0.0');
main::check_mods($state);
main::ask_to_toggle($state, 'E-Needs', 'enable');
ok(!$state->{dialog}, "if a needed mod is missing, the app doesn't ask");
like($state->{message}, qr/not installed.*Z-Missing \(E-Needs\).*did not change your mods/, '...and says which one');

# The plan changes after the question
main::ask_to_toggle($state, 'A-Base', 'disable');
press('right');
on('F-New', 'A-Base-1.0.0');
$before = files();
press('enter');
like(question(), qr/plan changed.*F-New/s, 'if the plan changes, the app shows the new one');
is($state->{dialog}{choice}, 'cancel', '...and asks again');
press('right');
{
    # This time it changes after the last check in the app, just before the change starts.
    my $real = \&main::start_change;
    local *main::start_change = sub { on('G-New', 'A-Base-1.0.0'); $before = files(); $real->(@_) };
    press('enter');
}
finish();
is_deeply(files(), $before, "a plan that changes just before it starts changes nothing");
like(join(' ', map { $_->{error} || '' } @{ $state->{activity} }), qr/The plan changed/, '...and Activity says why');
like(question(), qr/G-New/, '...and the app asks again with the new plan');
ok(!glob(qq{"$data/staging/*"}), '...with no temporary folders');
press('escape');

# ...but it never takes the place of a different question.
main::ask_to_toggle($state, 'A-Base', 'disable');
press('right');
{
    my $real = \&main::start_change;
    local *main::start_change = sub { on('H-New', 'A-Base-1.0.0'); $real->(@_) };
    press('enter');
}
main::ask_to_quit($state);
finish();
like($state->{dialog}{title}, qr/Close h2macmods/, 'a changed plan never replaces a different question');
press('escape');

# The plan also changes after the lock, at the last check.
fresh();
on('A-Base');
my $plan = main::plan_toggle($where, 'A-Base', 'disable');
my %options = main::toggle_options($where, $plan);
on('B-Late', 'A-Base-1.0.0');
$before = files();
ok(!eval { main::run_change($where, %options); 1 } && $@ =~ /The plan changed/, 'the plan is checked again after the lock');
is_deeply(files(), $before, '...and nothing changes');

# The game
fresh();
on('A-Base');
new_app();
main::ask_to_toggle($state, 'A-Base', 'disable');
press('right');
game(1);
press('enter');
ok(!$state->{dialog} && $state->{message} =~ /Hades II is open/, 'if the game opens after the question, nothing starts');
is(statuses(), 'A-Base=on', '...and the mod stays');
game(0);
main::ask_to_toggle($state, 'A-Base', 'disable');
press('right');
{
    my $real = \&main::do_step;
    my $count = 0;
    local *main::do_step = sub { $real->(@_); game(1) if ++$count == 3 };
    press('enter');
}
finish();
is($state->{change}{kind}, 'game', 'if the game opens during the change, the app waits');
main::ask_to_toggle($state, 'A-Base', 'disable');
ok(!$state->{dialog}, '...and makes no other changes');
game(0);
$state->{next_look} = 0;
main::watch_change($state, time);
finish();
is(statuses(), 'A-Base=on', '...then puts the mod back after the game closes');

$state->{change} = { kind => 'stuck', text => 'It needs your help.' };
main::ask_to_toggle($state, 'A-Base', 'disable');
is($state->{message}, 'It needs your help.', 'a change that needs help has to be fixed first');

# ---- Names that cause problems ----
for my $name (special_names()) {
    next if length $name > 150;
    fresh();
    on("A-$name");
    write_file("$mods/plugins/A-$name/$name", $name);
    my $start = files();
    toggle("A-$name", 'disable');
    is(main::inspect_mods($mods)->{"A-$name"}, 'off', 'disables: ' . substr $name, 0, 20);
    toggle("A-$name", 'enable');
    is_deeply(files(), $start, '...and puts it back exactly');
}

done_testing();
