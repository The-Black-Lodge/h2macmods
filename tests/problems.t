# Problems screen, game file warnings, dismissable notices. No game or Steam.
use strict;
use warnings;
use Test::More;
use SafeTest qw(setup load_app make_mod make_command package_data write_file);

my $root = setup();
my $mods = "$root/mods";
my $data = "$root/home/data";
load_app(
    pgrep => make_command('pgrep', 'exit 1;'),
    open  => make_command('open', 'open my $f, ">>", "$ENV{HOME}/opened"; print $f "@ARGV\n";'),
);

make_mod($mods, 'A-Good');
make_mod($mods, 'B-Bad');
# Create a duplicate-style problem via both on and off folders if possible; use status both via inspect mock.
my $state = main::new_state(root => $mods, data_root => $data, cache_root => "$root/home/cache");
$state->{mods} = { 'A-Good' => 'on', 'B-Bad' => 'both' };
$state->{all} = main::prepare_rows([map { package_data($_) } qw(A-Good B-Bad)]);
$state->{info}{thunderstore}{checked} = time - 48 * 3600;
$state->{info}{compatibility}{checked} = time;

# ---- Each problem type ----
$state->{game_check} = {
    status => 'changed', checked => 1_700_000_000,
    changed => ['a'], missing => ['b'],
};
$state->{change} = { kind => 'stuck', text => 'An earlier change needs your help.' };
$state->{libraries} = { state => 'needs_repair', h2macos_version => '0.1.0' };

my $problems = main::collect_problems($state);
my %by = map { $_->{id} => $_ } @$problems;
ok($by{change}, 'unfinished change');
ok($by{game_files}, 'game files');
like($by{game_files}{next}, qr/Steam file check/, '...with file instructions');
ok($by{broken_mods}, 'mod folder problems');
ok($by{h2macos}, 'h2macos problem');
ok($by{stale_thunderstore}, 'stale list warning');
ok($by{stale_thunderstore}{dismissable}, '...dismissable');
ok(!$by{game_files}{dismissable}, 'game file problem is not dismissable');

# ---- Landing / Setup / Troubleshooting show game files ----
is(main::game_file_status_line($state), $by{game_files}{text}, 'status line matches');
$state->{screens} = [{ name => 'landing' }];
my %landing = map { $_->{id} => $_ } main::menu_items($state);
ok($landing{game_files}, 'Landing shows game files');
ok($landing{problems}{run}, 'Landing problems opens the list');
like($landing{problems}{text}, qr/need attention/, 'Landing problem summary');

$state->{screens} = [{ name => 'setup' }];
ok((grep { $_->{id} eq 'game_files_warn' } main::menu_items($state)), 'Setup shows game file warning');

$state->{screens} = [{ name => 'troubleshooting' }];
ok((grep { $_->{id} eq 'game_files' } main::menu_items($state)), 'Troubleshooting shows game files');
ok((grep { $_->{id} eq 'problems' && $_->{run} } main::menu_items($state)), 'Troubleshooting opens problems');
ok((grep { $_->{id} eq 'discord' } main::menu_items($state)), 'Troubleshooting keeps Discord');

# ---- Problems screen: effect, next, Discord, hide ----
$state->{screens} = [{ name => 'problems' }];
my @ids = map { $_->{id} } main::menu_items($state);
ok((grep { $_ eq 'e game_files' } @ids), 'shows effect');
ok((grep { $_ eq 'n game_files' } @ids), 'shows next step');
ok((grep { $_ eq 'discord' } @ids), 'Discord with problems');
ok((grep { $_ eq 'hide stale_thunderstore' } @ids), 'can hide a safe warning');

$state->{dismissed_problems}{stale_thunderstore} = 1;
ok(!grep({ $_->{id} eq 'stale_thunderstore' } @{ main::collect_problems($state) }), 'hidden warning omitted');
ok(grep({ $_->{id} eq 'game_files' } @{ main::collect_problems($state) }), '...safety problem remains');

# ---- Offline list text and try again ----
like(main::describe_list($state, 'thunderstore', time), qr/out of date|last good check/i, 'offline list has date guidance');
$state->{screens} = [{ name => 'landing' }];
ok((grep { $_->{id} eq 'refresh' } main::menu_items($state)), 'Landing can try list check again');
ok((grep { $_->{id} eq 'backup' } main::menu_items($state)), 'safe backup stays available');

# ---- Intact clears game file problem ----
$state->{game_check} = { status => 'intact', checked => time };
ok(!main::game_file_problem($state), 'intact is not a problem');

# ---- New attempt after data changes: recovery still offered when stuck ----
$state->{screens} = [{ name => 'landing' }];
$state->{change} = { kind => 'stuck', text => 'An earlier change needs your help.' };
ok((grep { $_->{id} eq 'recover' } main::menu_items($state)), 'stuck change offers a new undo attempt');

done_testing();
