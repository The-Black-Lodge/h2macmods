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
like(join(' ', @steps), qr/Steam can remove h2macos/i, '...and warns that Steam can remove h2macos');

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
like($need_exam->{install}{reason}, qr/Examine/, '...with an examine reason');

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

done_testing();
