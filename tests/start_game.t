# Plan and request modded/unmodded starts. No real Steam or game.
use strict;
use warnings;
use Test::More;
use SafeTest qw(setup load_app make_command write_file make_folder);

my $root = setup();
my $home = "$root/home";
my $data = "$home/data";
my $opened = "$home/opened";
load_app(
    pgrep => make_command('pgrep', 'exit 1;'),
    open => make_command('open', 'open my $f, ">>", "$ENV{HOME}/opened"; print {$f} "$ARGV[0]\n";'),
);
{
    no warnings qw(redefine once);
    *main::game_running = sub { return -e "$home/game-open" };
}
main::private_folder($data);

sub libs {
    my (%extra) = @_;
    return {
        status => 'intact', state => 'installed', can_change => 1,
        h2macos_version => '0.1.0',
        active => { kind => 'known_h2macos', version => '0.1.0' },
        orig => { kind => 'right_original' },
        %extra,
    };
}

# Exact commands
is(main::steam_start_url('modded'), 'steam://rungameid/1145350', 'modded start URL');
is(main::steam_start_url('unmodded', h2macos => 0), 'steam://rungameid/1145350',
    'unmodded without h2macos uses the same URL');
is(main::steam_start_url('unmodded', h2macos => 1),
    'steam://run/1145350//--rom_enabled%20false/',
    'unmodded with h2macos uses rom_enabled false');

# Game already open
write_file("$home/game-open", '');
my $plan = main::plan_start_game(mode => 'modded', libraries => libs(), data_root => $data);
ok($plan->{block}, 'blocks when the game is open');
like(join(' ', @{ $plan->{errors} || [] }), qr/already open|is open/i, '...with a clear reason');
unlink "$home/game-open";

# Steam busy
$plan = main::plan_start_game(
    mode => 'modded',
    libraries => libs(),
    data_root => $data,
    steam_busy => 'Steam has an update for Hades II. Let Steam complete the update first.',
);
ok($plan->{block}, 'blocks when Steam is busy');

# Incomplete mod change blocks modded, not safe unmodded
$plan = main::plan_start_game(
    mode => 'modded',
    libraries => libs(),
    data_root => $data,
    change_open => 1,
);
ok($plan->{block}, 'modded start blocked by incomplete change');
$plan = main::plan_start_game(
    mode => 'unmodded',
    libraries => libs(),
    data_root => $data,
    change_open => 1,
);
ok(!$plan->{block}, 'unmodded can proceed with incomplete mod change when library is safe');
ok($plan->{command}, '...and still has a command');

# An unknown library blocks modded only. Unmodded needs no scan.
$plan = main::plan_start_game(
    mode => 'modded',
    libraries => { status => 'cannot tell', state => 'unknown', can_change => 0, reason => 'unknown' },
    data_root => $data,
);
ok($plan->{block}, q{an unknown library blocks modded});
$plan = main::plan_start_game(
    mode => 'unmodded',
    libraries => { status => 'cannot tell', state => 'unknown', can_change => 0, reason => 'unknown' },
    data_root => $data,
);
ok(!$plan->{block}, q{an unknown library does not block unmodded});
ok($plan->{command}, q{...and unmodded has a command});
$plan = main::plan_start_game(mode => q{unmodded}, data_root => $data);
ok(!$plan->{block}, q{unmodded needs no library check});
is($plan->{command}, 'steam://run/1145350//--rom_enabled%20false/',
    q{...and without a check, unmodded turns the loader off, because it can be there});
$plan = main::plan_start_game(mode => q{unmodded}, data_root => $data,
    libraries => libs(state => 'not_installed', h2macos_version => undef, active => { kind => 'right_original' }));
is($plan->{command}, 'steam://rungameid/1145350', q{only the original library gives the plain unmodded start});
$plan = main::plan_start_game(mode => q{unmodded}, data_root => $data, present => 1);
is($plan->{command}, 'steam://run/1145350//--rom_enabled%20false/', q{a present loader gives the loader-off start});
$plan = main::plan_start_game(mode => q{modded}, data_root => $data);
ok($plan->{block} && $plan->{needs_h2macos}, q{modded without a library check needs Hell2Pomegranate});
$plan = main::plan_start_game(mode => q{modded}, data_root => $data, present => 1);
ok(!$plan->{block}, q{modded can start when Hell2Pomegranate is present, without a scan});

# h2macos missing: modded offers alternatives, never auto-selects unmodded
$plan = main::plan_start_game(
    mode => 'modded',
    libraries => libs(state => 'not_installed', h2macos_version => undef, active => { kind => 'right_original' }),
    data_root => $data,
);
ok($plan->{needs_h2macos}, 'modded notes missing h2macos');
ok((grep { $_ eq 'unmodded' } @{ $plan->{alternatives} || [] }), 'offers unmodded as an alternative');
ok((grep { $_ eq 'install' } @{ $plan->{alternatives} || [] }), 'offers install');
is($plan->{choice}, undef, 'does not select unmodded for the user');

# Version warning alone does not block modded
$plan = main::plan_start_game(
    mode => 'modded',
    libraries => libs(),
    data_root => $data,
    version_status => 'untested',
    version_detail => 'This game version is untested.',
);
ok(!$plan->{block}, 'untested version does not block modded');
ok((grep { /untested|crash|save/i } @{ $plan->{warnings} || [] }), '...but warns');

# No start suggests a save backup
$plan = main::plan_start_game(
    mode => 'modded',
    libraries => libs(),
    data_root => $data,
);
ok(!(grep { /backup/i } @{ $plan->{warnings} || [] }), 'the first modded start does not suggest a backup');
main::record_game_start($data, 'modded');
$plan = main::plan_start_game(
    mode => 'modded',
    libraries => libs(),
    data_root => $data,
);
ok(!(grep { /backup/i } @{ $plan->{warnings} || [] }), 'a later modded start does not suggest a backup either');

# First unmodded warns about modded saves
$plan = main::plan_start_game(
    mode => 'unmodded',
    libraries => libs(),
    data_root => $data,
);
ok((grep { /modded save|without their mods|mods off/i } @{ $plan->{warnings} || [] }),
    'first unmodded warns about modded saves');
ok(!(grep { /backup/i } @{ $plan->{warnings} || [] }), 'the first unmodded start does not suggest a backup');

# Request writes exact command
unlink $opened if -e $opened;
main::request_steam_start(main::steam_start_url('modded'));
like(read_file($opened), qr{steam://rungameid/1145350}, 'request sends modded URL');
unlink $opened;
main::request_steam_start(main::steam_start_url('unmodded', h2macos => 1));
like(read_file($opened), qr{steam://run/1145350//--rom_enabled%20false/}, 'request sends unmodded URL');

# Home always shows both starts. A blocked start is dimmed and does not run.
my $state = main::new_state(root => "$root/mods", data_root => $data, cache_root => "$home/cache");
$state->{screens} = [{ name => 'landing' }];
my %ids = map { $_->{id} => $_ } main::menu_items($state);
ok($ids{modded} && $ids{modded}{error} && !$ids{modded}{run}, q{without a library check, Start modded is dimmed});
ok($ids{unmodded}{run}, q{...and Start unmodded can start});
$state->{libraries} = libs();
%ids = map { $_->{id} => $_ } main::menu_items($state);
ok($ids{modded}{run}, 'Home shows Start modded when the libraries are safe');
ok($ids{unmodded}{run}, 'Home shows Start unmodded when the libraries are safe');
my @home = map { $_->{id} } main::menu_items($state);
my ($at_modded) = grep { $home[$_] eq 'modded' } 0 .. $#home;
my ($at_unmodded) = grep { $home[$_] eq 'unmodded' } 0 .. $#home;
ok($at_modded < $at_unmodded, 'Start unmodded comes after Start modded');
$state->{screens} = [{ name => 'advanced' }];
%ids = map { $_->{id} => $_ } main::menu_items($state);
ok(!$ids{unmodded}, 'Advanced does not repeat Start unmodded');
$state->{screens} = [{ name => 'landing' }];
$state->{libraries} = libs(state => 'unknown', status => 'cannot tell', reason => 'not safe');
%ids = map { $_->{id} => $_ } main::menu_items($state);
ok($ids{modded}{error} && !$ids{modded}{run}, q{Start modded is dimmed when the libraries are not safe});
ok($ids{unmodded}{run}, q{...and Start unmodded can still start});
$state->{libraries} = libs();
%ids = map { $_->{id} => $_ } main::menu_items($state);
unlink $opened if -e $opened;
$ids{modded}{run}->();
ok(!$state->{dialog}, 'Start modded does not open a question');
like(read_file($opened), qr{steam://rungameid/1145350}, 'Start modded sends the request at once');

done_testing();

sub read_file {
    my ($path) = @_;
    open my $fh, '<:raw', $path or return '';
    local $/; return <$fh> // '';
}
