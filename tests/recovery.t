# Recovery in the app: after it stops, when the game opens, when the user quits, and with two copies of the app.
# tests/changes.t checks each step of the changes themselves.
use strict;
use warnings;
use Test::More;
use POSIX ();
use Time::HiRes ();
use SafeTest qw(setup load_app make_command make_mod read_file write_file special_names tree);

my $root = setup();
my ($mods, $data) = ("$root/mods", "$root/home/data");
my $where = { root => $mods, data_root => $data };
load_app(
    pgrep => make_command('pgrep', 'exit(-e "$ENV{HOME}/game-open" ? 0 : 1);'),
    df    => make_command('df', 'print "Disk 1 2 3 4 5\nx 1000 10 100000000 5% /\n";'),
);
sub game { my ($open) = @_; $open ? write_file("$root/home/game-open", '') : unlink "$root/home/game-open" }
sub go { my ($name) = @_; write_file("$root/home/$name", '') }
# For the task's process: waits until the test says to continue.
sub wait_file { my ($name) = @_; my $end = time + 20; Time::HiRes::sleep(0.01) until -e "$root/home/$name" || time > $end }

my $state;
sub new_app {
    $state = main::new_state(%$where, cache_root => "$root/home/cache");
    main::check_change($state);
    main::check_mods($state);
}
sub wait_until {
    my ($check) = @_;
    my $end = Time::HiRes::time() + 15;
    until ($check->()) {
        return 0 if Time::HiRes::time() > $end;
        main::check_tasks($state->{tasks});
        Time::HiRes::sleep(0.01);
    }
    return 1;
}
sub finish { return wait_until(sub { !@{ $state->{tasks} } }) }
sub watch { $state->{next_look} = 0; main::watch_change($state, time); finish() }
sub kind { return $state->{change} ? $state->{change}{kind} : 'none' }
sub files { my $tree = tree($mods); return { map { $_ => $tree->{$_} } grep { !m{/\z} } keys %$tree } }
sub landing { return map { $_->{text} } main::menu_items({ %$state, screens => [{ name => 'landing' }] }) }

# A change that disables A-Mod. $extra can change its options, and gets the staging folder.
sub make_plan {
    my (%extra) = @_;
    return sub {
        my ($report) = @_;
        return (
            staging => main::new_staging($where),
            moves   => [map { ["$mods/$_/A-Mod", "$mods/disabled/$_/A-Mod"] } qw(plugins plugins_data)],
            records => { 'A-Mod' => { %{ main::open_safe_records($data)->{'A-Mod'} }, test => 'new' } },
            %extra,
        );
    };
}
sub fresh {
    for my $path ($mods, $data) { main::remove_folder($root, $path) if -e $path }
    SafeTest::make_folder($mods);
    game(0);
    unlink map { "$root/home/$_" } qw(started continue moved second);
    make_mod($mods, $_) for qw(A-Mod B-Mod);
    new_app();
    finish();
}
# Stops a process in the middle of a change, after a number of steps.
sub interrupt {
    my ($steps, %extra) = @_;
    my $pid = fork;
    die $! unless defined $pid;
    if (!$pid) {
        no warnings 'redefine';
        my ($real, $count) = (\&main::do_step, 0);
        local *main::do_step = sub { $real->(@_); POSIX::_exit(9) if ++$count == $steps };
        eval { main::run_change($where, make_plan(%extra)->()) };
        POSIX::_exit(1);
    }
    waitpid $pid, 0;
    return $? >> 8 == 9;
}
fresh();
my $old = files();
my ($old_record) = $state->{records}{'A-Mod'};

# ---- A normal change ----
my @answers;
main::start_change($state, text => 'Disable a mod', plan => make_plan(), done => sub { push @answers, $_[0]{status} });
is(kind(), 'working', 'the app knows that it is changing mods');
like((landing())[0], qr/Disable a mod/, '...and says so first on Landing');
ok(finish(), 'the change finishes');
is("@answers $state->{activity}[0]{status}", 'complete complete', '...and is complete');
is(kind(), 'none', '...with nothing left to do');
is_deeply([$state->{mods}{'A-Mod'}, $state->{records}{'A-Mod'}{test}], ['off', 'new'], '...and the app has the new mods and records');

# ---- The app stops during a change ----
for my $steps (1 .. 5) {
    fresh();
    ok(interrupt($steps), "the app stops after step $steps");
    my ($middle, $records) = (files(), read_file("$data/mods.json"));
    new_app();
    is(kind(), 'ready', 'the next start finds the change');
    like((landing())[0], qr/earlier change is not complete/, '...and shows it before anything else');
    is_deeply([files(), read_file("$data/mods.json")], [$middle, $records], '...without changing mods or their records yet');
    ok(!grep({ $_->{removed} } values %{ $state->{records} }), '...or calling any removed');
    is(scalar @{ $state->{tasks} }, 0, '...or recording files');
    watch();
    is_deeply(files(), $old, 'the app then puts every file back');
    is_deeply($state->{records}{'A-Mod'}, $old_record, '...and the record');
    is(kind() . " $state->{activity}[0]{status}", 'none undone', '...and says that it undid the change');
    like($state->{message}, qr/The app undid the change/, '...in a message');
    is(main::screen($state)->{name}, 'landing', '...without changing the screen');
}

# A new change recovers the earlier one first.
fresh();
interrupt(3);
new_app();
@answers = ();
main::start_change($state, text => 'Disable', plan => make_plan(), done => sub { push @answers, $_[0]{status} });
finish();
is("@answers", 'complete', 'a new change can start after it recovers the earlier one');
is($state->{mods}{'A-Mod'}, 'off', '...and is complete');

# A complete change that only needs cleanup stays complete.
fresh();
my $staging = main::new_staging($where);
write_file("$staging/new/plugins/C-New/main.lua", 'new');
my $pid = fork;
if (!$pid) {
    no warnings 'redefine';
    no warnings 'once';
    local *main::finish_change = sub { POSIX::_exit(9) };
    main::run_change($where, staging => $staging, moves => [["$staging/new/plugins/C-New", "$mods/plugins/C-New"]], records => {});
    POSIX::_exit(1);
}
waitpid $pid, 0;
new_app();
game(1);
main::check_change($state);
is(kind(), 'game', 'cleanup waits while the game is open');
ok(-d $staging, '...and keeps its files');
game(0);
watch();
is(read_file("$mods/plugins/C-New/main.lua"), 'new', 'a complete change stays complete');
ok(!-e $staging && kind() eq 'none', '...and its cleanup finishes');

# ---- The game opens ----
fresh();
interrupt(3);
game(1);
my $middle = files();
new_app();
is(kind(), 'game', 'if the game is open, recovery waits');
like((landing())[0], qr/Close Hades II.*might not have loaded correctly/, '...and the app says what to do, with a warning about the mods');
watch();
is_deeply(files(), $middle, '...and nothing moves');
ok(!$state->{changing} && !grep({ $_->{text} =~ /earlier change/ } @{ $state->{activity} }), '...or starts');
ok(main::watch_change($state, 1_000_000_000_000), 'it checks again later');
ok(!main::watch_change($state, 1_000_000_000_001), '...but not all the time');
@answers = ();
main::start_change($state, text => 'New change', plan => make_plan(), failed => sub { push @answers, @_ });
finish();
like("@answers", qr/cannot complete the earlier change.*Hades II is open/, "a new change can't start either");
is_deeply(files(), $middle, '...so nothing moves');
game(0);
watch();
is_deeply(files(), $old, 'when the game closes, the app puts everything back');
is(kind(), 'none', '...by itself');

# The game opens partway through, and the user is told.
fresh();
main::start_change($state, text => 'Disable', plan => make_plan(verify => sub { game(1); die "A test failure.\n" }), done => sub { push @answers, $_[0]{status} });
finish();
is(kind(), 'game', 'if the game opens during a change, the app stops');
like($state->{message}, qr/Hades II is open.*might not have loaded correctly in this game session/s, '...and warns that the mods might not have loaded');
game(0);
watch();
is_deeply(files(), $old, '...and undoes the change after the game closes');

# ---- Quitting ----
sub slow_change {
    my (%extra) = @_;
    @answers = ();
    main::start_change($state, text => 'Slow change', plan => make_plan(verify => sub { go('started'); wait_file('continue'); $extra{verify}->() if $extra{verify} }),
        done => sub { push @answers, $_[0]{status} });
    wait_until(sub { -e "$root/home/started" });
}
for my $test (['complete', sub { }], ['undone', sub { die "Undo.\n" }]) {
    my ($expected, $verify) = @$test;
    fresh();
    slow_change(verify => $verify);
    my $waiting = main::start_change($state, text => 'Waiting change', plan => sub { go('second'); die "Not started.\n" });
    is($waiting->{status}, 'waiting', 'a second change waits');
    main::handle_action($state, 'quit', 20);
    ok(!$state->{quit}, "quitting waits until a change is $expected");
    like($state->{message}, qr/will close after/, '...and says so');
    is($waiting->{status}, 'canceled', '...and cancels changes that have not started');
    go('continue');
    ok(wait_until(sub { $state->{quit} }), '...then the app closes');
    is("@answers", $expected, "...after it's $expected");
    ok(!-e "$root/home/second", '...without starting the other change');
    is(eval { main::open_change($data) } ? 'left' : 'none', 'none', '...with nothing left to recover');
}
fresh();
slow_change(verify => sub { game(1); die "Undo.\n" });
main::request_quit($state);
go('continue');
finish();
ok(!$state->{quit}, "if the game has to close first, the app stays open so the user can decide");
is(kind(), 'game', '...and waits for the game');
main::handle_action($state, 'quit', 20);
ok($state->{quit}, '...or they can close the app');
game(0);
new_app();
watch();
is_deeply(files(), $old, '...and it recovers the next time it starts');

# A change can't be canceled, or stopped with the other tasks.
fresh();
slow_change();
my $entry = $state->{activity}[0];
main::cancel_activity($state, $entry);
like($state->{message}, qr/must be completed or undone/, "a change can't be canceled, and the app says why");
main::stop_tasks($state->{tasks});
ok(kill(0, $entry->{task}{pid}), '...and never stops with other tasks');
go('continue');
finish();
is("@answers", 'complete', '...so it finishes');

# The window closes: the app goes away, but its change still finishes.
for my $test (['complete', sub { }], ['undone', sub { die "Undo.\n" }]) {
    my ($expected, $verify) = @$test;
    fresh();
    my $app = fork;
    die $! unless defined $app;
    if (!$app) {
        POSIX::setpgid(0, 0);
        # It sends a lot of progress, which nothing reads after the app closes.
        main::start_change($state, text => 'Change', plan => sub {
            my ($report) = @_;
            return make_plan(verify => sub { go('started'); wait_file('continue'); $report->('x' x 1000) for 1 .. 500; $verify->() })->();
        });
        sleep 30;
        POSIX::_exit(0);
    }
    POSIX::setpgid($app, $app);
    wait_until(sub { -e "$root/home/started" });
    kill 'KILL', -$app;
    waitpid $app, 0;
    new_app();
    is(kind(), 'other', 'after the window closes, a new copy of the app sees the change');
    like((landing())[0], qr/different copy of h2macmods is changing mods/, '...and shows it');
    my $during = files();
    main::check_mods($state);
    ok(!grep({ $_->{removed} } values %{ $state->{records} }), "...without changing any records");
    go('continue');
    ok(wait_until(sub { $state->{next_look} = 0; main::watch_change($state, time); kind() eq 'none' }), '...until the change finishes');
    finish();
    is($state->{mods}{'A-Mod'}, $expected eq 'complete' ? 'off' : 'on', "...and is $expected");
}

# ---- Waiting changes ----
fresh();
slow_change();
my @order;
my @waiting = map { my $n = $_; main::start_change($state, text => "Change $n", plan => sub { die "Not possible: $n\n" }, failed => sub { push @order, $_[0] }) } 1 .. 3;
like(main::format_activity($waiting[0]), qr/^Waiting: Change 1\. To cancel/, 'Activity shows waiting changes');
is(scalar(grep { $_->{keep} } @{ $state->{tasks} }), 1, 'only one change runs at a time');
main::cancel_activity($state, $waiting[1]);
is($waiting[1]{status}, 'canceled', 'a waiting change can be canceled');
go('continue');
ok(wait_until(sub { @order == 2 }), 'the others then start');
is_deeply(\@order, ["Not possible: 1\n", "Not possible: 3\n"], '...in order, even if one fails');
is(kind(), 'none', 'a change that never starts leaves nothing to recover');

# ---- Two copies and their records ----
fresh();
my $first = $state;
new_app();
main::change_records($state, sub { return { %{ $_[0] }, 'B-Mod' => { %{ $_[0]{'B-Mod'} }, chosen => 0 } } });
$state = $first;
make_mod($mods, 'C-Mod');
main::check_mods($state);
finish();
is_deeply([$state->{records}{'B-Mod'}{chosen}, exists $state->{records}{'C-Mod'} ? 1 : 0], [0, 1], "one copy never saves old records over another copy's");
$entry = undef;
fresh();
slow_change();
my $records = read_file("$data/mods.json");
$first = $state;
new_app();
make_mod($mods, 'D-During');
main::check_mods($state);
is($state->{mods}{'D-During'}, 'on', 'another copy still shows the mods during a change');
is(read_file("$data/mods.json"), $records, "...but doesn't change the records");
$state = $first;
go('continue');
finish();
main::check_mods($state);
finish();
ok($state->{records}{'D-During'}, '...which are updated afterward');

# Saving records uses the lock for a moment. That must never stop a change.
fresh();
pipe my $locked, my $tell_locked or die $!;
my $holder = fork;
die $! unless defined $holder;
if (!$holder) {
    my $lock = main::lock_changes($data);
    syswrite $tell_locked, 'x';
    Time::HiRes::sleep(1);
    POSIX::_exit(0);
}
close $tell_locked;
sysread $locked, my $byte, 1;
@answers = ();
main::start_change($state, text => 'Disable', plan => make_plan(), done => sub { push @answers, $_[0]{status} }, failed => sub { push @answers, $_[0] });
finish();
waitpid $holder, 0;
is("@answers", 'complete', 'a change waits while the lock is used for a moment');

fresh();
slow_change();
make_mod($mods, 'E-During');
$records = read_file("$data/mods.json");
my $called = 0;
ok(!main::change_records($state, sub { $called++; return {} }), "the app doesn't use the lock for records during its own change");
is_deeply([$called, read_file("$data/mods.json")], [0, $records], '...and changes nothing');
go('continue');
finish();

# The file list for a new mod is ready during a change, so it can't be saved yet.
fresh();
make_mod($mods, 'F-New');
main::check_mods($state);
ok($state->{recording}, 'the app starts to record a new mod');
$state->{changing} = 1;
ok(wait_until(sub { !$state->{recording} }), 'this finishes during a change');
ok(!$state->{records}{'F-New'}{files} && !$state->{not_recorded}{'F-New'}, '...and will be tried again');
$state->{changing} = 0;
main::check_mods($state);
finish();
ok($state->{records}{'F-New'}{files}, '...after the change');

# ---- Problems the user has to fix ----
fresh();
interrupt(5);
my ($moved) = grep { $_->{type} eq 'move' && !-e $_->{from} } @{ main::open_change($data)->{steps} };
write_file("$moved->{from}/theirs", 'theirs');
my $kept = tree($moved->{to});
new_app();
watch();
is(kind(), 'stuck', "if it isn't safe to continue, the app stops");
like((landing())[0], qr/needs your help.*\Q$moved->{from}\E.*\Q$moved->{to}\E.*kept all the files/, '...and shows where both copies are');
is_deeply([read_file("$moved->{from}/theirs"), tree($moved->{to})], ['theirs', $kept], '...and keeps them');
my $tasks = @{ $state->{activity} };
watch();
is(scalar @{ $state->{activity} }, $tasks, "...and doesn't keep trying");
new_app();
is(kind(), 'stuck', '...even the next time it starts');
my ($retry) = grep { $_->{id} eq 'recover' } main::menu_items($state);    # on Landing, which is the first screen
ok($retry, 'the user can try again');
$retry->{run}->();
finish();
is(kind(), 'stuck', "...but it's still checked");
is(read_file("$moved->{from}/theirs"), 'theirs', '...and still never replaces anything');
main::remove_folder($root, $moved->{from});
($retry) = grep { $_->{id} eq 'recover' } main::menu_items($state);    # on Landing, which is the first screen
$retry->{run}->();
finish();
is(kind(), 'none', '...and it works after the problem is fixed');
is_deeply(files(), $old, '...with every file back');

fresh();
interrupt(3);
$middle = files();
write_file("$data/change.json$_", 'damaged') for '', '.backup';
new_app();
watch();
is(kind(), 'error', "two damaged records stop the app from changing mods");
like((landing())[0], qr/cannot tell if an earlier change is complete/, '...and it says so');
is_deeply(files(), $middle, '...and keeps every file');

fresh();
interrupt(3);
$middle = files();
SafeTest::make_folder("$root/home/other");
$state = main::new_state(%$where, root => "$root/home/other", cache_root => "$root/home/cache");
main::check_change($state);
is(kind(), 'error', "a change isn't recovered in a different mod folder");
like($state->{change}{text}, qr/different mod folder: \Q$mods\E/, '...and the app says which one it used');

# Files that were kept are shown.
fresh();
main::start_change($state, text => 'Remove', plan => sub {
    my $new = main::new_staging($where);
    return (staging => $new, moves => [["$mods/plugins/B-Mod", "$new/old/B-Mod"]], records => {});
});
finish();
like($state->{message}, qr/kept files.*staging.*old\/B-Mod/, 'the app says where it kept files');
like(main::format_activity($state->{activity}[0]), qr/Complete.*kept files/, '...also in Activity');

# ---- Starting ----
fresh();
chmod 0500, $data or die $!;
new_app();
is($state->{mods}{'A-Mod'}, 'on', "mods are shown even if the app can't use its lock");
chmod 0700, $data or die $!;
for my $name (special_names()) {
    next if length $name > 200;
    my $special = { root => "$root/home/$name/mods", data_root => "$root/home/$name/data" };
    make_mod($special->{root}, 'A-Mod');
    $state = main::new_state(%$special, cache_root => "$root/home/cache");
    main::check_mods($state);
    finish();
    main::start_change($state, text => 'Disable', plan => sub { return (staging => main::new_staging($special),
        moves => [["$special->{root}/plugins/A-Mod", "$special->{root}/disabled/plugins/A-Mod"]], records => {}, verify => sub { die "Undo.\n" }) });
    finish();
    is("$state->{activity}[0]{status} $state->{mods}{'A-Mod'}", 'undone on', 'undoes a change in: ' . substr $name, 0, 20);
}

done_testing();
