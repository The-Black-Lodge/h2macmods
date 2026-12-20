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

# Waits until the mod has the given status. A change runs in the background.
# It keeps reading the screen, so the app never waits to draw.
sub wait_mod {
    my ($app, $name, $status) = @_;
    my $end = time + 10;
    until ((main::inspect_mods("$root/mods")->{$name} // '') eq $status) {
        return 0 if time > $end;
        drain($app, 0.05);
    }
    return 1;
}

sub resize {
    my ($app, $rows, $columns) = @_;
    $app->{out} = '';
    $app->{slave}->set_winsize($rows, $columns);
    kill 'WINCH', $app->{pid};
}

sub press { my ($app, $keys) = @_; syswrite $app->{pty}, $keys }

# The column and row of a dialog button, from the last screen the app drew.
sub button_click {
    my ($out, $label) = @_;
    my $text = $out;
    # Each positioned write starts a new line. Color codes take no columns.
    $text =~ s/\e\[(\d+);(\d+)H/\n$1;$2|/g;
    $text =~ s/\e\[[0-9;]*m//g;
    utf8::decode($text);
    while ($text =~ /^(\d+);(\d+)\|(.*)$/mg) {
        my ($row, $column, $line) = ($1, $2, $3);
        my $at = index($line, $label);
        next if $at < 0;
        my $x = $column + $at + int(length($label) / 2);
        return sprintf "\e[<0;%d;%dM", $x, $row;
    }
    return;
}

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

# Goes from Home to Browse. Home starts on Start unmodded. Browse is below and to the left, next to Advanced.
# On an open mod card, moves left until Enable or Disable is selected.
sub card_to_disable {
    my ($app) = @_;
    # The app ignores keys pressed while a question opens, so wait until it is shown.
    select undef, undef, undef, 0.3;
    for (1 .. 4) {
        $app->{out} = '';
        press($app, "\e[D");
        my $out = wait_for($app, qr/\xe2\x86\x92 (?:Enable|Disable|Link|Update|Uninstall)/) or return;
        return 1 if $out =~ /\xe2\x86\x92 (?:Enable|Disable)/;
    }
    return;
}

# From Browse mods, opens the card of the first mod, then its enable or disable question. Returns the question.
sub open_toggle_question {
    my ($app) = @_;
    press($app, ' ');
    wait_for($app, qr/\xe2\x86\x92 Cancel/) or return;
    card_to_disable($app) or return;
    select undef, undef, undef, 0.5;
    $app->{out} = '';
    press($app, "\r");
    my $out = wait_for($app, qr/\?.*\xe2\x86\x92 Cancel/s) or return;
    # Cancel can arrive before the Confirm button. On a busy Mac the rest of the screen comes in a later read.
    my $end = time + 10;
    until (button_click($out, "\x{2502}   Enable") || button_click($out, "\x{2502}   Disable")) {
        return $out if time > $end;
        drain($app, 0.1);
        $out .= $app->{out};
        $app->{out} = '';
    }
    return $out;
}

# The first time in a run, the mod browser help shows over the list, unless the user turned it off. OK closes it.
sub open_browse {
    my ($app) = @_;
    wait_for($app, qr/Start unmodded/) or return;
    press($app, "\e[B\e[D\r");
    # The key line of the list shows only when no question is open over it.
    my $out = wait_for($app, qr/Mod browser|Tab: sort/) or return;
    return $out if $out !~ /Mod browser/;
    # The app ignores keys pressed while a question opens. Read the whole box first, so the app is not waiting to
    # write, and then wait for the time that the app needs between keys.
    wait_for($app, qr/\xe2\x86\x92 OK/);
    drain($app, 0.5);
    select undef, undef, undef, 0.3;
    $app->{out} = '';
    press($app, "\r");
    return wait_for($app, qr/Tab: sort/);
}

File::Path::make_path("$root/home/Library/Application Support", "$root/home/Library/Caches");
my $app = start(24, 100);
ok(open_browse($app), 'the first screen opens, then the list');
isnt(settings($app->{pty}), $app->{before}, 'the app changes the terminal settings');
press($app, "\e[B");
ok(wait_for($app, qr/2\/3/), 'Down selects the next mod');
press($app, "\t");
ok(wait_for($app, qr/Sort: Author/), 'Tab changes the sort');
press($app, "\e[F");
ok(wait_for($app, qr/3\/3/), 'End selects the last mod');
press($app, 'q');
ok(wait_for($app, qr/manage mods/), 'q goes back to Home');
is(waitpid($app->{pid}, POSIX::WNOHANG()), 0, 'Home is still open');
press($app, 'q');
is(finish($app), 0, 'q from Home closes the app');
like($app->{out}, qr/\e\[\?25h.*\e\[\?1049l/s, '...and puts back the cursor and the normal screen');
is(settings($app->{pty}), $app->{before}, '...and the terminal settings');

$app = start(24, 100);
open_browse($app);
press($app, " ");
ok(wait_for($app, qr/First 1\.0\.0 by A.*Link/s), 'Space opens the mod card, the same as Enter');
ok(card_to_disable($app), '...and Left selects Disable');
select undef, undef, undef, 0.5;
$app->{out} = '';
press($app, " ");
ok(wait_for($app, qr/Disable A-First\?.*\xe2\x86\x92 Cancel/s), 'Space uses the selected button, and the question has Cancel selected');
drain($app);
$app->{out} = '';
press($app, "\e");
ok(wait_for($app, qr/Esc or q: back/), 'Esc does the same as Cancel');
is(main::inspect_mods("$root/mods")->{'A-First'}, 'on', '...so the mod is still on');
press($app, "\cC\e[C\r");
ok(wait_for($app, qr/Close h2macmods\?.*\xe2\x86\x92 Cancel/s), 'Ctrl-C asks first, and ignores keys sent with it');
press($app, "\cC");
select undef, undef, undef, 0.4;
is(waitpid($app->{pid}, POSIX::WNOHANG()), 0, "another Ctrl-C doesn't confirm it");
press($app, "\e[C");
wait_for($app, qr/\xe2\x86\x92 Close/);
select undef, undef, undef, 0.5;
press($app, "\r");
is(finish($app), 0, 'the app closes when this is confirmed');
is(settings($app->{pty}), $app->{before}, '...and puts back the terminal settings');

# The help does not fit in a small window. The user turned it off.
main::set_app_flag("$root/home/Library/Application Support/h2macmods", 'hide_browse_help');
$app = start(6, 30);
ok(wait_for($app, qr/Start unmodded/), q{a small window still opens});
select undef, undef, undef, 0.7;
press($app, "\e[B\e[D\r");
ok(wait_for($app, qr/1\/3/), '...and opens Browse mods');
press($app, ' ');
ok(wait_for($app, qr/\xe2\x86\x92 Cancel/), 'a small window still shows the question, with Cancel selected');
select undef, undef, undef, 0.4;
is(main::inspect_mods("$root/mods")->{'A-First'}, 'on', '...and nothing changed');
resize($app, 24, 100);
ok(wait_for($app, qr/\xe2\x86\x92 Cancel/), 'a larger window shows it again, with Cancel selected');
ok(card_to_disable($app), 'Left selects Disable on the card');
select undef, undef, undef, 0.5;
$app->{out} = '';
press($app, "\r");
ok(wait_for($app, qr/Disable A-First\?.*\xe2\x86\x92 Cancel/s), 'Enter opens the question, with Cancel selected');
press($app, "\e[C");
ok(wait_for($app, qr/\xe2\x86\x92 Disable/), 'Right selects the other button');
resize($app, 4, 15);
ok(wait_for($app, qr/q: quit/), 'a very small window still says how to quit');
resize($app, 24, 100);
ok(wait_for($app, qr/\xe2\x86\x92 Cancel/), '...and Cancel is selected when it is larger');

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
ok(wait_for($app, qr/\xe2\x86\x92 Disable/), 'keys sent together can select a button');
select undef, undef, undef, 0.1;
press($app, "\r") , select(undef, undef, undef, 0.05) for 1 .. 5;
is(main::inspect_mods("$root/mods")->{'A-First'}, 'on', '...but Enter does nothing if it is sent or repeated quickly');
$app->{out} = '';
press($app, '?a');
drain($app);
unlike($app->{out}, qr/Keyboard help|Activity/, 'the keys ? and a do nothing');
press($app, "\e[C");
ok(wait_for($app, qr/\xe2\x86\x92 Disable/), 'select Disable again');
select undef, undef, undef, 0.5;
press($app, "\r");
ok(wait_mod($app, 'A-First', 'off'), 'Enter on its own, after a wait, confirms');
ok(wait_mod($app, 'B-Second', 'off'), '...and makes the whole change');
press($app, 'q');
wait_for($app, qr/manage mods/);
press($app, 'q');
is(finish($app), 0, 'a small window closes normally');
is(settings($app->{pty}), $app->{before}, '...and puts back the terminal settings');

# The app opens before the list arrives, and it still reads keys.
{
    local $main::COMMANDS{curl} = make_command('slow-curl', 'sleep 30;');
    $app = start(24, 100);
    ok(wait_for($app, qr/manage mods/), 'the app opens while the list loads');
    unlike($app->{out}, qr{[-/\\|] The app is (?:checking|opening)}, 'Home does not show the status line');
    my $began = time;
    press($app, 'q');
    is(finish($app), 0, 'q works while the list loads');
    cmp_ok(time - $began, '<', 5, '...right away');
    is(settings($app->{pty}), $app->{before}, '...and puts back the terminal settings');
}

# Mouse clicks, the wheel, and Esc. The reports are the sequences a terminal sends for SGR mouse mode.
$app = start(24, 100);
ok(open_browse($app), 'the list is open for a click');
press($app, "\e[<0;8;5M");
my $card = wait_for($app, qr/Second .* by .*Cancel/s);
ok($card, 'a click on a mod row opens the card of that mod');
like($card, qr/Cancel/, '...with a Cancel button');
press($app, 'qqqq');
is(finish($app), 0, 'the click test closes');

$app = start(6, 100);
my $short = open_browse($app);
ok($short, 'a short list opens');
unlike($short, qr/Third/, 'the last mod starts off the page');
press($app, "\e[<65;1;1M");
my $scrolled = wait_for($app, qr/Third/);
ok($scrolled, 'the wheel scrolls the visible rows');
like($scrolled, qr/1\/3/, '...and with the pointer on the key to the columns, the selected row stays selected');
$app->{out} = '';
press($app, "\e[<65;1;4M");
ok(wait_for($app, qr/3\/3/), 'with the pointer on a row, the wheel selects the row under the pointer');
press($app, 'q');
press($app, 'q');
press($app, 'q');
is(finish($app), 0, 'the scroll test closes');

$app = start(24, 100);
open_browse($app);
my $before = main::inspect_mods("$root/mods")->{'A-First'};
my $asked = open_toggle_question($app);
ok($asked, 'Cancel is selected first');
my $plain = $asked =~ s/\e\[[0-9;]*m//gr;
utf8::decode($plain);
my ($word) = $plain =~ /\x{2502} {3}(Enable|Disable) /;
my $click = $word && button_click($asked, "\x{2502}   $word");
ok($click, 'the Confirm button has a position');
press($app, "$click$click");
select undef, undef, undef, 0.6;
is(main::inspect_mods("$root/mods")->{'A-First'}, $before, 'two fast clicks do not confirm');
select undef, undef, undef, 0.5;
press($app, $click);
ok(wait_mod($app, 'A-First', $before eq 'on' ? 'off' : 'on'), 'one click after a wait confirms once');
ok(wait_for($app, qr/Esc or q: back/), '...and the question closes');
press($app, 'q');
press($app, 'q');
press($app, 'q');
is(finish($app), 0, 'the confirm click test closes');

# Moving the pointer onto Confirm must not count as the last input.
$app = start(24, 100);
open_browse($app);
$before = main::inspect_mods("$root/mods")->{'A-First'};
$asked = open_toggle_question($app);
$plain = $asked =~ s/\e\[[0-9;]*m//gr;
utf8::decode($plain);
($word) = $plain =~ /\x{2502} {3}(Enable|Disable) /;
$click = $word && button_click($asked, "\x{2502}   $word");
ok($click, 'the Confirm button has a position after pointer movement');
my ($mark_x, $mark_y) = $click =~ /<0;(\d+);(\d+)M/;
select undef, undef, undef, 0.5;
press($app, sprintf("\e[<35;%d;%dM", $mark_x - 3, $mark_y));
press($app, sprintf("\e[<35;%d;%dM", $mark_x, $mark_y));
select undef, undef, undef, 0.05;
press($app, $click);
ok(wait_mod($app, 'A-First', $before eq 'on' ? 'off' : 'on'), 'a click right after the pointer moved still confirms');
ok(wait_for($app, qr/Esc or q: back/), '...and the question closes');
press($app, 'q');
press($app, 'q');
press($app, 'q');
is(finish($app), 0, 'the pointer movement test closes');

$app = start(24, 100);
open_browse($app);
press($app, '/');
ok(wait_for($app, qr/Esc: clear the search/), 'search opens a search box');
# Keys pressed while a question opens are thrown away. Read the whole box first, so the app is not waiting to write.
drain($app, 0.5);
press($app, 'q');
# The text is in the box: the side border and its color code, a space, then the text.
ok(wait_for($app, qr/\xe2\x94\x82(?:\e\[[\d;]*m)* q/), 'q types the letter q');
$app->{out} = '';
press($app, "\e");
my $closed = wait_for($app, qr/Esc or q: back/);
ok($closed, 'Esc closes the search box');
unlike($closed, qr/clear the search/, 'Esc does not type a letter');
press($app, 'q');
press($app, 'q');
press($app, 'q');
is(finish($app), 0, 'the text field test closes');

$app = start(24, 100);
ok(wait_for($app, qr/Esc or q: quit/), 'Home shows that Esc quits');
press($app, "\e");
is(finish($app), 0, 'Esc on Home quits, the same as q');
like($app->{out}, qr/\e\[\?1003l\e\[\?1006l\e\[\?1000l/, 'the app turns mouse reporting off when it closes');

{
    local $main::MOUSE_REPORTING = 0;
    my $buffer = "\e[<0;4;3Mq";
    my @events = main::drain_buffer(\$buffer);
    is($main::MOUSE_REPORTING, 0, 'mouse reporting is off');
    is($buffer, '', 'a click is consumed when mouse reporting is off');
    is_deeply(\@events, ['q'], 'a click after mouse reporting is off does nothing');
}

{
    is_deeply(main::mouse_event(35, 7, 5, 0), { kind => 'hover', x => 7, y => 5 }, 'movement with no button is a hover');
    is(main::mouse_event(32, 7, 5, 0), undef, 'a drag with the left button is not a hover');
    is_deeply(main::mouse_event(0, 7, 5, 0), { kind => 'click', x => 7, y => 5 }, 'a left press is a click');
    is(main::mouse_event(0, 7, 5, 1), undef, 'a release is not a click');
    is_deeply(main::mouse_event(64, 7, 5, 0), { kind => 'wheel', way => 'up', x => 7, y => 5 }, 'the wheel still scrolls');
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
