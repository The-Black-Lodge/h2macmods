# A few checks of the real screen code in a simulated terminal. They don't check colors or exact positions.
use strict;
use warnings;
use Test::More;
use IO::Pty ();
use File::Path ();
use JSON::PP ();
use POSIX ();
use SafeTest qw(setup load_app write_file make_mod make_command package_data);

my $root = setup();
write_file("$root/list.json", JSON::PP->new->utf8->encode([map { package_data($_) } qw(A-First B-Second C-Third)]));
make_mod("$root/mods", 'A-First');
make_mod("$root/mods", 'B-Second', 'A-First-1.0.0');
load_app(
    pgrep => make_command('pgrep', 'exit 1;'),
    df    => make_command('df', 'print "Disk 1 2 3 4 5\nx 1000 10 100000000 5% /\n";'),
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

sub resize {
    my ($app, $rows, $columns) = @_;
    $app->{out} = '';
    $app->{slave}->set_winsize($rows, $columns);
    kill 'WINCH', $app->{pid};
}

sub press { my ($app, $keys) = @_; syswrite $app->{pty}, $keys }

# Reads any remaining screen output so a large dialog cannot fill the pty and stall the app.
sub drain {
    my ($app, $seconds) = @_;
    my $end = time + ($seconds // 0.3);
    while (time <= $end) {
        my $ready = '';
        vec($ready, fileno $app->{pty}, 1) = 1;
        last unless select($ready, undef, undef, 0.05) > 0;
        sysread $app->{pty}, $app->{out}, 65536, length $app->{out} or last;
    }
}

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

# Goes from the first screen to the full mod list.
sub open_browse {
    my ($app) = @_;
    wait_for($app, qr/Installed mods \(2\)/) or return;    # the list has arrived
    # It's after the two start options and Installed mods, and after Set up h2macos the first time.
    press($app, "\e[B" x ($app->{first} ? 4 : 3) . "\r");
    return wait_for($app, qr/1\/3/);
}

File::Path::make_path("$root/home/Library/Application Support", "$root/home/Library/Caches");
my $app = start(24, 100);
$app->{first} = 1;
ok(open_browse($app), 'the first screen opens, then the list');
isnt(settings($app->{pty}), $app->{before}, 'the app changes the terminal settings');
press($app, "\e[B");
ok(wait_for($app, qr/2\/3/), 'Down selects the next mod');
press($app, "\t");
ok(wait_for($app, qr/Sort: Author/), 'Tab changes the sort');
press($app, "\e[F");
ok(wait_for($app, qr/3\/3/), 'End selects the last mod');
press($app, 'q');
ok(wait_for($app, qr/Start modded/), 'q goes back to the first screen');
press($app, "\e");
select undef, undef, undef, 0.6;
is(waitpid($app->{pid}, POSIX::WNOHANG()), 0, "Esc doesn't close the app there");
press($app, 'q');
is(finish($app), 0, '...but q does');
like($app->{out}, qr/\e\[\?25h.*\e\[\?1049l/s, '...and puts back the cursor and the normal screen');
is(settings($app->{pty}), $app->{before}, '...and the terminal settings');

$app = start(24, 100);
open_browse($app);
press($app, "  ");
ok(wait_for($app, qr/Disable A-First/), 'Space asks before disabling a mod that others need');
drain($app);
press($app, " \r");
ok(wait_for($app, qr/Canceled\. The app did not disable any mods/), 'Cancel is selected first, and Space does nothing');
is(main::inspect_mods("$root/mods")->{'A-First'}, 'on', '...so the mod is still on');
press($app, "\cC\e[C\r");
ok(wait_for($app, qr/Close h2macmods\?.*>\[ Cancel \]</s), 'Ctrl-C asks first, and ignores keys sent with it');
press($app, "\cC");
select undef, undef, undef, 0.4;
is(waitpid($app->{pid}, POSIX::WNOHANG()), 0, "another Ctrl-C doesn't confirm it");
press($app, "\e[C");
wait_for($app, qr/>\[ Close \]</);
select undef, undef, undef, 0.5;
press($app, "\r");
is(finish($app), 0, 'the app closes when this is confirmed');
is(settings($app->{pty}), $app->{before}, '...and puts back the terminal settings');

$app = start(6, 30);
ok(wait_for($app, qr/Start modded/), 'a small window still opens');
select undef, undef, undef, 0.7;
# One more than usual, because Start unmodded takes two lines here.
press($app, "\e[B" x 4 . "\r");
ok(wait_for($app, qr/1\/3/), '...and can go to the list');
press($app, ' ');
ok(wait_for($app, qr/Make the window larger/), 'a window too small for the question hides it');
press($app, "\e[C");
select undef, undef, undef, 0.4;
press($app, "\r");
select undef, undef, undef, 0.4;
is(main::inspect_mods("$root/mods")->{'A-First'}, 'on', '...and nothing can be confirmed');
resize($app, 24, 100);
ok(wait_for($app, qr/>\[ Cancel \]</), 'a larger window shows it again, with Cancel selected');
press($app, "\e[C");
ok(wait_for($app, qr/>\[ Disable \]</), 'Right selects the other button');
resize($app, 4, 15);
ok(wait_for($app, qr/q: quit/), 'a very small window still says how to quit');
resize($app, 24, 100);
ok(wait_for($app, qr/>\[ Cancel \]</), '...and Cancel is selected when it is larger');

# Pasted text and keys that come too quickly.
press($app, "\e[200~\e[C\r\e[201~");
select undef, undef, undef, 0.4;
press($app, "\e[200~\e[C");
select undef, undef, undef, 0.4;
press($app, "\r\e[20");
select undef, undef, undef, 0.4;
press($app, "1~");
select undef, undef, undef, 0.4;
is(main::inspect_mods("$root/mods")->{'A-First'}, 'on', 'pasted text does nothing, even in parts');
$app->{out} = '';
press($app, "\e[C\r\r\r");
ok(wait_for($app, qr/>\[ Disable \]</), 'keys sent together can select a button');
select undef, undef, undef, 0.1;
press($app, "\r") , select(undef, undef, undef, 0.05) for 1 .. 5;
is(main::inspect_mods("$root/mods")->{'A-First'}, 'on', '...but Enter does nothing if it is sent or repeated quickly');
press($app, '?');
ok(wait_for($app, qr/Keyboard help.*Use the selected button/s), '? opens help for the question');
press($app, '?');
ok(wait_for($app, qr/Disable A-First.*>\[ Cancel \]</s), '...then goes back to it with Cancel selected');
press($app, "\e[C");
ok(wait_for($app, qr/>\[ Disable \]</), 'select Disable again');
select undef, undef, undef, 0.5;
press($app, "\r");
ok(wait_for($app, qr/Disabled A-First/), 'Enter on its own, after a wait, confirms');
is(main::inspect_mods("$root/mods")->{'B-Second'}, 'off', '...and makes the whole change');
press($app, 'q');
wait_for($app, qr/Start modded/);
press($app, 'q');
is(finish($app), 0, 'a small window closes normally');
is(settings($app->{pty}), $app->{before}, '...and puts back the terminal settings');

# The app opens before the list arrives, and it still reads keys.
{
    local $main::COMMANDS{curl} = make_command('slow-curl', 'sleep 30;');
    $app = start(24, 100);
    ok(wait_for($app, qr/checking for a new mod list/), 'the app opens while the list loads');
    ok(wait_for($app, qr{[-/\\|] The app is (?:checking|opening)}), '...and shows that it is working');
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
