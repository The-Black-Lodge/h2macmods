# Follow a game start: wait, match log state, UI while open. Fake processes/logs only.
use strict;
use warnings;
use Test::More;
use JSON::PP ();
use SafeTest qw(setup load_app make_command write_file make_folder read_file);

my $root = setup();
my $home = "$root/home";
my $data = "$home/data";
my $probe = "$home/Library/Logs/h2macos";
make_folder("$home/Library");
make_folder("$home/Library/Logs");
make_folder($probe);
load_app(pgrep => make_command('pgrep', 'exit 1;'));
{
    no warnings qw(redefine once);
    *main::game_running = sub { return -e "$home/game-open" };
}
main::private_folder($data);

# rom: boot done alone never proves mods on
my $boot_only = main::read_start_state_from_text("rom: boot done\nother\n");
is($boot_only->{mod_state}, 'unknown', 'rom: boot done alone is unknown, not on');

# Full state record
my $state_text = join "\n",
    'h2macos-start-state:1',
    'pid: 4242',
    'start_time: 1700000100',
    'h2macos_version: 0.1.0',
    'mod_state: on',
    'path: /Games/Hades II.app',
    '';
my $parsed = main::read_start_state_from_text($state_text);
is($parsed->{mod_state}, 'on', 'parses mod_state on');
is($parsed->{pid}, 4242, 'parses pid');
is($parsed->{start_time}, 1700000100, 'parses start_time');

# Match against current process
my $match = main::match_game_session(
    state => $parsed,
    process => { pid => 4242, start_time => 1700000100, path => '/Games/Hades II.app' },
    expected_path => '/Games/Hades II.app',
    requested_mode => 'modded',
);
is($match->{status}, 'on', 'matching log confirms mods on');
is($match->{message}, 'Mod support is on.', '...with the approved message');

# Old log must not prove a new start
$match = main::match_game_session(
    state => $parsed,
    process => { pid => 9999, start_time => 1700000999, path => '/Games/Hades II.app' },
    expected_path => '/Games/Hades II.app',
    requested_mode => 'modded',
);
is($match->{status}, 'cannot_confirm', 'old log does not prove a new start');
like($match->{message}, qr/cannot confirm/i, '...says cannot confirm');

# Wrong mode warning
$parsed->{mod_state} = 'off';
$match = main::match_game_session(
    state => $parsed,
    process => { pid => 4242, start_time => 1700000100, path => '/Games/Hades II.app' },
    expected_path => '/Games/Hades II.app',
    requested_mode => 'modded',
);
is($match->{status}, 'mismatch', 'mods off after modded request is a mismatch');
like($match->{message}, qr/quit|save/i, '...warns before a save');

# No state / no log
$match = main::match_game_session(
    state => undef,
    process => { pid => 1, start_time => 1, path => '/Games/Hades II.app' },
    expected_path => '/Games/Hades II.app',
    requested_mode => 'modded',
);
like($match->{message}, qr/cannot confirm that mods are on/i, 'no log after modded start');
$match = main::match_game_session(
    state => undef,
    process => { pid => 1, start_time => 1, path => '/Games/Hades II.app' },
    expected_path => '/Games/Hades II.app',
    requested_mode => 'unmodded',
    libraries => { state => 'not_installed', active => { kind => 'right_original' } },
);
like($match->{message}, qr/Hell2Pomegranate is not installed/i,
    'unmodded with confirmed original can say Hell2Pomegranate is not installed');

# Quick exit
my $session = main::observe_game_session(
    opened_at => 100,
    closed_at => 105,
    process_seen => 1,
);
ok($session->{quick_exit}, 'marks a quick exit');
unlike($session->{message} || '', qr/crash/i, '...without calling it a crash');

# Wait plan: after 60s suggests Steam check; stop does not cancel Steam
my $wait = main::plan_start_wait(sent_at => 1000, now => 1000);
ok(!$wait->{suggest_steam_check}, 'no Steam check suggestion immediately');
$wait = main::plan_start_wait(sent_at => 1000, now => 1061);
ok($wait->{suggest_steam_check}, 'after one minute suggests Steam check');
ok($wait->{can_stop}, 'user can stop the wait');

# New request asks to close earlier Steam message
my $again = main::plan_start_game(
    mode => 'modded',
    libraries => {
        status => 'intact', state => 'installed', can_change => 1,
        h2macos_version => '0.1.0',
        active => { kind => 'known_h2macos', version => '0.1.0' },
        orig => { kind => 'right_original' },
    },
    data_root => $data,
    prior_request_open => 1,
);
ok($again->{block}, 'blocks a new request while an earlier Steam message may be open');
like(join(' ', @{ $again->{errors} || [] }), qr/Steam message|earlier/i,
    '...and explains that the earlier message must be closed');

# UI-12: game open shown; changes blocked
write_file("$home/game-open", '');
my $ui = main::new_state(root => "$root/mods", data_root => $data, cache_root => "$home/cache");
$ui->{game_session} = { open => 1, message => 'Mod support is on.' };
$ui->{screens} = [{ name => 'landing' }];
my ($banner) = main::game_session_banner($ui);
like($banner->{text}, qr/Hades II is open/, 'the game-open line says the game is open');
ok(main::game_running(), 'game_running is true while the marker exists');
unlink "$home/game-open";

# Start can be offered again after the game closes
{
    my $libs = {
        status => 'intact', state => 'installed', can_change => 1,
        h2macos_version => '0.1.0',
        active => { kind => 'known_h2macos', version => '0.1.0' },
        orig => { kind => 'right_original' },
    };
    my $watch = main::new_state(root => "$root/mods", data_root => $data, cache_root => "$home/cache");
    $watch->{libraries} = $libs;
    my %ids = map { $_->{id} => 1 } main::menu_items($watch);
    ok($ids{modded} && $ids{unmodded}, 'both starts show before a request');

    $watch->{prior_steam_request} = 1;
    $watch->{requested_start_mode} = 'modded';
    %ids = map { $_->{id} => 1 } main::menu_items($watch);
    my %items = map { $_->{id} => $_ } main::menu_items($watch);
ok($items{modded}{error} && $items{unmodded}{error}, q{both starts are dimmed while a request may be open});
ok(!$items{modded}{run} && !$items{unmodded}{run}, q{...and do not start});
    ok(!main::watch_game_session($watch, 100), 'nothing changes while the game has not opened');
    ok($watch->{prior_steam_request}, '...and the request stays open');

    write_file("$home/game-open", '');
    ok(main::watch_game_session($watch, 200), 'the watcher sees a game that opens after the wait');
    ok($watch->{game_session}{open}, '...and records that the game is open');
    is($watch->{game_session}{mode}, 'modded', '...with the mode that was requested');
    ok(!main::watch_game_session($watch, 200.5), 'the watcher looks only once each second');
    unlink "$home/game-open";
    ok(main::watch_game_session($watch, 300), 'the watcher sees the game close');
    ok($watch->{game_session}{closed} && !$watch->{game_session}{open}, '...and records that it closed');
    ok(!$watch->{prior_steam_request}, '...and the earlier request is no longer open');
    %ids = map { $_->{id} => 1 } main::menu_items($watch);
    ok($ids{modded} && $ids{unmodded}, 'both starts show again after the game closes');
    ok(!main::watch_game_session($watch, 400), 'the watcher stops when nothing is open');
}

# Load state from a probe log file
write_file("$probe/probe-20260101-120000-1.log", $state_text . "rom: boot done\n");
my $from_file = main::read_start_state_file("$probe/probe-20260101-120000-1.log");
is($from_file->{mod_state}, 'on', 'reads state from a startup log file');
is($from_file->{mod_state}, 'on', '...and boot done does not override it');

done_testing();
