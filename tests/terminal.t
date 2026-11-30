# A few checks of the real screen code in a simulated terminal. They don't check colors or exact positions.
use strict;
use warnings;
use Test::More;
use IO::Pty ();
use JSON::PP ();
use POSIX ();
use SafeTest qw(setup load_app write_file make_mod make_command package_data);

my $root = setup();
write_file("$root/list.json", JSON::PP->new->utf8->encode([map { package_data($_) } qw(A-First B-Second C-Third)]));
make_mod("$root/mods", 'A-First');
make_mod("$root/mods", 'B-Second', 'A-First-1.0.0');
load_app(
    pgrep => make_command('pgrep', 'exit 1;'),
    curl  => make_command('curl', 'open my $f, "<", "$ENV{HOME}/../list.json" or exit 22; print <$f>;'),
);

# Starts the app in a new terminal.
sub start {
    my ($rows, $columns) = @_;
    my $pty   = IO::Pty->new;
    my $slave = $pty->slave;
    $slave->set_winsize($rows, $columns);
    my $before = settings($pty);
    my $pid = fork;
    die "Can't fork: $!\n" unless defined $pid;
    if (!$pid) {
        $pty->make_slave_controlling_terminal;
        close $pty;
        open STDIN,  '<&', $slave or POSIX::_exit(9);
        open STDOUT, '>&', $slave or POSIX::_exit(9);
        open STDERR, '>&', $slave or POSIX::_exit(9);
        my $ok = eval { main::main(); 1 };
        print $@ unless $ok;
        close STDOUT;
        POSIX::_exit($ok ? 0 : 1);
    }
    # Keep the slave open, so the settings stay after the app closes. macOS only lets the other end read them.
    return { pty => $pty, slave => $slave, pid => $pid, before => $before, out => '' };
}

sub settings {
    my ($pty) = @_;
    my $termios = POSIX::Termios->new;
    $termios->getattr(fileno $pty) or die "Can't read the terminal settings: $!\n";
    return join ',', $termios->getlflag, $termios->getiflag, $termios->getoflag,
        map { $termios->getcc($_) } POSIX::VMIN(), POSIX::VTIME(), POSIX::VINTR();
}

# Waits until new output matches, then returns that output.
sub wait_for {
    my ($app, $pattern) = @_;
    my $end = time + 10;
    while ($app->{out} !~ $pattern) {
        return if time > $end;
        my $ready = '';
        vec($ready, fileno $app->{pty}, 1) = 1;
        next unless select($ready, undef, undef, 0.2) > 0;
        sysread $app->{pty}, $app->{out}, 65536, length $app->{out} or last;
    }
    my $out = $app->{out};
    $app->{out} = '';
    return $out =~ $pattern ? $out : undef;
}

sub press { my ($app, $keys) = @_; syswrite $app->{pty}, $keys }

# Waits for the app to close, stopping it if it doesn't. Returns its exit status.
sub finish {
    my ($app) = @_;
    my $end = time + 10;
    while (time <= $end) {
        my $done = waitpid $app->{pid}, POSIX::WNOHANG();
        return $? if $done == $app->{pid};
        my $ready = '';
        vec($ready, fileno $app->{pty}, 1) = 1;
        sysread $app->{pty}, $app->{out}, 65536, length $app->{out} if select($ready, undef, undef, 0.1) > 0;
    }
    kill 'KILL', $app->{pid};
    waitpid $app->{pid}, 0;
    return -1;
}

my $app = start(24, 100);
ok(wait_for($app, qr/1\/3/), 'the list opens');
isnt(settings($app->{pty}), $app->{before}, 'the app changes the terminal settings');
press($app, "\e[B");
ok(wait_for($app, qr/2\/3/), 'Down selects the next mod');
press($app, "\t");
ok(wait_for($app, qr/Sort: Author/), 'Tab changes the sort');
press($app, "\e[F");
ok(wait_for($app, qr/3\/3/), 'End selects the last mod');
press($app, 'q');
is(finish($app), 0, 'q closes the app');
like($app->{out}, qr/\e\[\?25h.*\e\[\?1049l/s, '...and puts back the cursor and the normal screen');
is(settings($app->{pty}), $app->{before}, '...and the terminal settings');

$app = start(24, 100);
wait_for($app, qr/1\/3/);
press($app, "  ");
ok(wait_for($app, qr/Disable A-First/), 'Space asks before disabling a mod that others need');
press($app, " \r");
ok(wait_for($app, qr/Canceled\. No mods were disabled/), 'Cancel is selected first, and Space does nothing');
is(main::find_installed("$root/mods")->{'A-First'}, 'on', '...so the mod is still on');
press($app, "\cC");
is(finish($app), 0, 'Ctrl-C closes the app');
is(settings($app->{pty}), $app->{before}, '...and puts back the terminal settings');

$app = start(6, 30);
ok(wait_for($app, qr/1\/3/), 'a small window still opens');
press($app, ' ');
ok(wait_for($app, qr/No mods were disabled/), 'a window too small for the question cancels the change');
is(main::find_installed("$root/mods")->{'A-First'}, 'on', '...so the mod is still on');
press($app, 'q');
is(finish($app), 0, 'a small window closes normally');
is(settings($app->{pty}), $app->{before}, '...and puts back the terminal settings');

# The app opens before the list arrives, and it still reads keys.
{
    local $main::COMMANDS{curl} = make_command('slow-curl', 'sleep 30;');
    $app = start(24, 100);
    ok(wait_for($app, qr/getting the mod list/), 'the app opens while the list loads');
    ok(wait_for($app, qr{[-/\\|] The app is getting}), '...and shows that it is working');
    my $began = time;
    press($app, "\e");
    press($app, 'q');
    is(finish($app), 0, 'q works while the list loads');
    cmp_ok(time - $began, '<', 5, '...right away');
    is(settings($app->{pty}), $app->{before}, '...and puts back the terminal settings');
}

# Start the real script, not just its functions. Without a terminal it must stop before it does anything, and
# it only gets that far if everything above main() is ready.
{
    my $script = $INC{'SafeTest.pm'} =~ s{tests/lib/SafeTest\.pm\z}{h2macmods}r;
    open my $run, '-|', "/usr/bin/perl '$script' 2>&1 </dev/null" or die $!;
    like(join('', <$run>), qr/^Run this app in a Terminal window\.$/, 'the script starts, then needs a terminal');
    close $run;
    my $source = SafeTest::read_file($script);
    like($source, qr/^main\(\) unless caller;\n\n1;\n\z/m, 'main is the last thing in the script');
}

done_testing();
