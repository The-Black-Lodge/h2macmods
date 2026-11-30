# Background tasks, and keeping functions separate from the screen.
use strict;
use warnings;
use Test::More;
use JSON::PP ();
use Time::HiRes ();
use SafeTest qw(setup load_app write_file read_file make_command package_data);

my $root = setup();
load_app(
    pgrep => make_command('pgrep', 'exit 1;'),
    curl  => make_command('curl', 'open my $f, "<", "$ENV{HOME}/../list.json" or exit 22; print <$f>;'),
);

my (@tasks, %result);
sub start {
    my ($name, $work) = @_;
    return main::start_task(\@tasks, text => $name, work => $work,
        done => sub { $result{$name} = [done => $_[0]] }, failed => sub { $result{$name} = [failed => $_[0]] });
}

sub wait_until {
    my ($check) = @_;
    my $end = Time::HiRes::time() + 10;
    until ($check->()) {
        return 0 if Time::HiRes::time() > $end;
        main::check_tasks(\@tasks);
        Time::HiRes::sleep(0.01);
    }
    return 1;
}

# ---- Results ----
start(good => sub { return { list => [1, "caf\x{e9} \x{1f3ae}"], yes => JSON::PP::true } });
ok(wait_until(sub { $result{good} }), 'a task finishes');
is($result{good}[1]{list}[1], "caf\x{e9} \x{1f3ae}", '...and sends back its result');
ok($result{good}[1]{yes}, '...including true and false');
is(scalar @tasks, 0, '...and is removed');

start(empty => sub { return });
wait_until(sub { $result{empty} });
is_deeply($result{empty}, [done => undef], 'an empty result is not an error');
start(large => sub { 'x' x 5_000_000 });
wait_until(sub { $result{large} });
is(length $result{large}[1], 5_000_000, 'a result can be larger than the pipe');

# ---- Errors, with another task still running ----
start(slow => sub { Time::HiRes::sleep(0.5); 'finished' });
start(bad => sub { die "The reason.\n" });
start(missing => sub { POSIX::_exit(0) });
my $killed = start(killed => sub { sleep 30 });
my $group = $killed->{pid};
ok(wait_until(sub { $result{bad} && $result{missing} }), 'failed tasks end');
is_deeply($result{bad}, [failed => "The reason.\n"], 'an error gives its reason');
is($result{missing}[0], 'failed', 'a task with no result failed');
ok(!$result{slow}, '...while another task keeps going');
kill 'KILL', $killed->{pid};
wait_until(sub { $result{killed} });
like($result{killed}[1], qr/stopped before it was complete/, 'a stopped process is an error');
wait_until(sub { $result{slow} });
is_deeply($result{slow}, [done => 'finished'], 'the other task finishes');

# ---- Progress ----
my $task = start(progress => sub {
    my ($report) = @_;
    $report->(1, 4);
    Time::HiRes::sleep(0.2);
    $report->('Second step');
    Time::HiRes::sleep(0.2);
    return 1;
});
ok(!defined main::task_percent($task), 'no percentage before a total is known');
like(main::format_task($task, 0), qr/^\| progress$/, '...so it shows a spinner');
wait_until(sub { $task->{total} });
is(main::task_percent($task), 25, 'a known total gives a percentage');
like(main::format_task($task, 0), qr/25%/, '...which is shown');
wait_until(sub { $task->{text} eq 'Second step' });
unlike(main::format_task($task, 1), qr/%/, 'a new step with no total goes back to a spinner');
wait_until(sub { $result{progress} });
is(main::task_percent({ count => 1, total => 0 }), undef, 'a total of 0 has no percentage');
is(main::task_percent({ count => 9, total => 4 }), 100, 'a percentage is never more than 100');

# ---- Separation from the screen and private data ----
$ENV{MY_PRIVATE_KEY} = 'secret';
pipe my $screen, my $screen_write or die $!;
{
    open my $saved, '>&', \*STDOUT or die $!;
    open STDOUT, '>&', $screen_write or die $!;
    start(quiet => sub {
        print STDOUT 'drawn';
        print STDERR 'drawn';
        system '/bin/echo', 'drawn';
        return [exists $ENV{MY_PRIVATE_KEY} ? 1 : 0, scalar <STDIN>];
    });
    open STDOUT, '>&', $saved or die $!;
}
close $screen_write;
wait_until(sub { $result{quiet} });
is_deeply($result{quiet}[1], [0, undef], "a task can't read keys or environment data it doesn't need");
is(join('', <$screen>), '', "...and it can't draw on the screen");

# ---- Stopping ----
write_file("$root/home/pid", '');
start(parent => sub {
    my $child = fork;
    if (!$child) { exec '/bin/sleep', '30' }
    open my $file, '>', "$ENV{HOME}/pid" or die $!;
    print {$file} $child;
    close $file;
    sleep 30;
});
wait_until(sub { -s "$root/home/pid" });
my $child = read_file("$root/home/pid");
ok(kill(0, $child), 'a task can start another program');
main::stop_tasks(\@tasks);
is(scalar @tasks, 0, 'all tasks stop when the app closes');
ok(wait_until(sub { !kill 0, $child }), '...along with the programs they started');

# ---- Damaged messages ----
for my $bytes (pack('N', 4_000_000_000) . 'x', pack('N', 4) . 'junk', pack('N', 100) . 'short') {
    my $name = 'damaged ' . length $bytes;
    pipe my $read, my $write or die $!;
    print {$write} $bytes;
    close $write;
    $read->blocking(0);
    my $pid = fork;
    POSIX::_exit(0) if !$pid;
    push @tasks, { pid => $pid, pipe => $read, buffer => '', done => sub { $result{$name} = ['done'] },
        failed => sub { $result{$name} = ['failed'] } };
    wait_until(sub { $result{$name} });
    is_deeply($result{$name}, ['failed'], "a damaged result is an error ($name)");
}

# ---- The mod list ----
my $state = main::new_state(root => "$root/mods", data_root => "$root/home/data", cache_root => "$root/home/cache");
my $browse = $state->{lists}{browse};
sub load {
    main::refresh_list($state, 'thunderstore');
    my $end = time + 10;
    while (@{ $state->{tasks} } && time < $end) { main::check_tasks($state->{tasks}); Time::HiRes::sleep(0.01) }
}
load();
like($state->{message}, qr/cannot download the mod list.*push r/, 'a failed list gives the cause and the next step');
write_file("$root/list.json", JSON::PP->new->utf8->encode([
    package_data('B-Two'), package_data('A-One'), package_data('C-Three', is_deprecated => JSON::PP::true),
]));
load();
is_deeply([map { $_->{name} } @{ $browse->{rows} }], ['One', 'Two'], 'the list arrives, sorted and filtered');
is($state->{total}, 3, '...with the full count');

# The functions stay the same even if all the screen code is replaced.
{
    no warnings qw(redefine once);
    local *main::render_screen   = sub { die 'drew the screen' };
    local *main::render_box = sub { die 'drew the screen' };
    $browse->{rows} = [];
    load();
    is(scalar @{ $browse->{rows} }, 2, 'loading the list needs no screen code');
}
my $source = read_file($INC{'SafeTest.pm'} =~ s{tests/lib/SafeTest\.pm\z}{h2macmods}r);
my ($functions) = $source =~ /^# ---- Thunderstore(.*?)^# ---- Drawing/ms;
ok($functions, 'found the functions');
unlike($functions, qr/^\s*print\b(?! \{)|\\e\[\d|\$COMMANDS\{stty\}|\b(?:paint|render_\w+|terminal_size)\(/m, 'they never use the screen');

done_testing();
