# Setup h2macos action availability and Steam file check steps. No internet or real game.
use strict;
use warnings;
use Test::More;
use SafeTest qw(setup load_app);

my $root = setup();
load_app(pgrep => SafeTest::make_command('pgrep', 'exit 1;'));

# ---- Steam steps (offline, no steam:// link) ----
my @steps = main::steam_file_check_steps();
ok(@steps >= 5, 'Steam file check has several steps');
ok(!grep({ /steam:\/\//i } @steps), '...and never uses steam://validate');
like(join(' ', @steps), qr/Verify integrity/i, '...and names Verify integrity of game files');
like(join(' ', @steps), qr/Steam can remove Hell2Pomegranate/i, '...and warns that Steam can remove Hell2Pomegranate');

# ---- Action availability by library state ----
sub actions {
    my (%extra) = @_;
    return main::h2macos_setup_actions({ game => { app => '/x' }, %extra });
}
my $need_game = main::h2macos_setup_actions({});
ok(!$need_game->{install}{ok}, 'without a game, install is unavailable');
like($need_game->{install}{reason}, qr/Find Hades II/, '...with a find-game reason');

my $need_exam = actions();
ok(!$need_exam->{install}{ok}, 'without an examine result, install is unavailable');
like($need_exam->{install}{reason}, qr/Scan/, '...with a scan reason');

my $not_installed = actions(libraries => {
    state => 'not_installed', can_change => 1, status => 'intact', orig => { kind => 'missing' },
});
ok($not_installed->{install}{ok}, 'not installed: install is available');
ok(!$not_installed->{update}{ok}, '...update is not');
ok(!$not_installed->{repair}{ok}, '...repair is not');

my $installed = actions(libraries => {
    state => 'installed', can_change => 1, status => 'intact', h2macos_version => '0.2.0',
});
ok($installed->{update}{ok}, 'installed: update is available');
ok($installed->{remove}{ok}, '...remove is available');
ok(!$installed->{install}{ok}, '...install is not');

my $repair = actions(libraries => {
    state => 'needs_repair', can_change => 1, status => 'cannot tell',
});
ok($repair->{repair}{ok}, 'needs repair with can_change: repair is available');
ok(!$repair->{remove}{ok}, '...remove waits for repair');

my $unknown = actions(libraries => {
    state => 'unknown', can_change => 0, status => 'cannot tell',
    reason => 'The app does not recognize the active game library.',
});
ok(!$unknown->{install}{ok}, 'unknown libraries block install');
ok(!$unknown->{update}{ok}, '...and update');
ok(!$unknown->{repair}{ok}, '...and repair');
ok(!$unknown->{remove}{ok}, '...and remove');
like($unknown->{install}{reason}, qr/recognize|not clear|cannot/i, '...with a clear reason');

my $restored = actions(libraries => {
    state => 'not_installed', can_change => 1, status => 'intact',
    active => { kind => 'right_original' }, orig => { kind => 'right_original' },
});
ok($restored->{remove}{ok}, 'Steam-restored original with extra .orig can use remove');

# ---- Setup menu wires Steam steps ----
my $state = main::new_state(root => "$root/mods", data_root => "$root/home/data", cache_root => "$root/home/cache");
main::go_to($state, 'setup');
my ($steps_item) = grep { $_->{id} eq 'steps' } main::menu_items($state);
ok($steps_item && $steps_item->{run}, 'Setup has Steam file check steps');
$steps_item->{run}->();
is(main::screen($state)->{name}, 'steam_steps', '...and opens the steam_steps screen');
my $shown = join ' ', map { $_->{text} } main::menu_items($state);
like($shown, qr/Malware Detected/, 'steam steps include the Malware Detected warning');
like($shown, qr/Paste Anyway/, '...and the Possible malware Paste Anyway warning');
unlike($shown, qr/steam:\/\//i, '...still without a steam:// link');
my ($done) = grep { $_->{id} eq 'done' } main::menu_items($state);
ok($done && $done->{run}, 'steam steps have a Steam is done action');
like($done->{text}, qr/Scan the game files/, '...and asks to scan again');

# ---- Setup game lines: location before scan ----
main::go_to($state, 'setup');
my @setup_ids = map { $_->{id} } main::menu_items($state);
ok((grep { $_ eq 'scan' } @setup_ids), 'Setup has one Scan the game files action');
ok(!(grep { $_ eq 'check' || $_ eq 'libraries' } @setup_ids), '...and no separate check or examine lines');
my ($scan) = grep { $_->{id} eq 'scan' } main::menu_items($state);
ok($scan->{error}, 'Scan waits until Hades II is found');
$state->{game} = {
    app => '/tmp/Hades II.app', library => '/tmp', depot => '1', manifest => '2',
    version => '1', build => '1', flags => '4', id => '1:1',
};
@setup_ids = map { $_->{id} } main::menu_items($state);
ok((grep { $_ eq 'game' } @setup_ids), 'found game shows a location line');
my ($game_line) = grep { $_->{id} eq 'game' } main::menu_items($state);
like($game_line->{text}, qr/^\[ok\] Hades II:/, '...with an [ok] mark');
($scan) = grep { $_->{id} eq 'scan' } main::menu_items($state);
ok($scan->{run} && !$scan->{error}, 'Scan is available after the game is found');
my ($game_at) = grep { $setup_ids[$_] eq 'game' } 0 .. $#setup_ids;
my ($scan_at) = grep { $setup_ids[$_] eq 'scan' } 0 .. $#setup_ids;
ok($game_at < $scan_at, 'Hades II location comes before Scan');
$scan->{run}->();
ok($state->{dialog}, 'Scan asks before it reads files');
is($state->{dialog}{choice}, 'cancel', '...with Cancel selected');
is($state->{dialog}{action}, 'Scan', '...and Scan as the action');
like(join("\n", @{ $state->{dialog}{text} }), qr/will not change any file/i, '...and says it will not change files');

done_testing();
