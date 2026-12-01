# Plan mod installs with needed mods. No downloads, game, or Steam.
use strict;
use warnings;
use Test::More;
use SafeTest qw(setup load_app make_command make_mod package_data write_file);

my $root = setup();
my $mods = "$root/mods";
my $data = "$root/home/data";
load_app(pgrep => make_command('pgrep', 'exit 1;'));
{
    no warnings qw(redefine once);
    *main::game_running = sub { return -e "$root/home/game-open" };
}

sub pkg {
    my ($name, %extra) = @_;
    my $version = delete $extra{version} || '1.0.0';
    my $deps = delete $extra{deps} || [];
    my $p = package_data($name, version => $version, %extra);
    $p->{versions}[0]{dependencies} = $deps;
    $p->{versions}[0]{file_size} = delete $extra{file_size} // 1000;
    return $p;
}

my @packages = (
    pkg('A-Top', deps => ['B-Need-2.0.0', 'Hell2Modding-Hell2Modding-1.0.0'], file_size => 5000),
    pkg('B-Need', version => '2.0.0', file_size => 2000),
    pkg('Hell2Modding-Hell2Modding', version => '1.0.0'),
);

# Needed mods, skip Hell2Modding
my $plan = main::plan_install_mods(
    mod => 'A-Top',
    packages => \@packages,
    mods => {},
    records => {},
);
is_deeply([map { $_->{mod} } @{ $plan->{steps} }], ['B-Need', 'A-Top'], 'installs needed mod first');
ok(!(grep { /Hell2/ } map { $_->{mod} } @{ $plan->{steps} }), 'skips Hell2Modding');
is($plan->{bytes}, 7000, 'sums download sizes');

# Old needed mod must update
make_mod($mods, 'B-Need');
main::private_folder($data);
main::save_record($data, 'mods', 1, {
    'B-Need' => { version => '1.0.0', confirmed => 1 },
});
$plan = main::plan_install_mods(
    mod => 'A-Top',
    packages => \@packages,
    mods => main::inspect_mods($mods),
    records => { 'B-Need' => { version => '1.0.0', confirmed => 1 } },
);
my ($b) = grep { $_->{mod} eq 'B-Need' } @{ $plan->{steps} };
is($b->{action}, 'update', 'updates an old needed mod');

# Disabled needed mod asks to enable
main::remove_folder($mods, "$mods/plugins/B-Need") if -e "$mods/plugins/B-Need";
main::remove_folder($mods, "$mods/plugins_data/B-Need") if -e "$mods/plugins_data/B-Need";
make_mod("$mods/disabled", 'B-Need');
my $installed = main::inspect_mods($mods);
is($installed->{'B-Need'}, 'off', 'test setup: B-Need is disabled');
$plan = main::plan_install_mods(
    mod => 'A-Top',
    packages => \@packages,
    mods => $installed,
    records => { 'B-Need' => { version => '2.0.0', confirmed => 1 } },
);
($b) = grep { $_->{mod} eq 'B-Need' } @{ $plan->{steps} };
is($b->{action}, 'enable', 'enabling a disabled needed mod');
ok((grep { $_ eq 'B-Need' } @{ $plan->{ask_enable} }), '...and lists it for confirmation');

# Missing dependency package
ok(!eval {
    main::plan_install_mods(
        mod => 'A-Top',
        packages => [pkg('A-Top', deps => ['Z-Missing-1.0.0'])],
        mods => {},
        records => {},
    );
    1;
}, 'stops when a needed mod is missing');

# Hell2Modding cannot install
ok(!eval {
    main::plan_install_mods(mod => 'Hell2Modding-Hell2Modding', packages => \@packages, mods => {}, records => {});
    1;
}, 'refuses Hell2Modding');

# Game open
write_file("$root/home/game-open", '');
ok(!eval {
    main::plan_install_mods(mod => 'B-Need', packages => \@packages, mods => {}, records => {});
    1;
}, 'refuses when the game is open');
unlink "$root/home/game-open";

# Does not work warning
$plan = main::plan_install_mods(
    mod => 'B-Need',
    packages => \@packages,
    mods => {},
    records => {},
    compatibility => {
        results => [],
        by_mod => {
            'B-Need' => [{
                mod => 'B-Need', version => '2.0.0', status => 'Does not work', status_key => 'does_not_work',
                reason => 'Broken.', problems => [], links => [], tested => '2026-01-01',
                h2macos => undef, game => undef, dependencies => {}, exceptions => [], not_a_game_mod => 0,
            }],
        },
    },
);
ok((grep { /Does not work/ } @{ $plan->{warnings} }), 'warns for Does not work');

# Details UI
my $state = main::new_state(root => $mods, data_root => $data, cache_root => "$root/home/cache");
$state->{all} = main::prepare_rows(\@packages);
$state->{mods} = {};
$state->{screens} = [{ name => 'details', mod => 'B-Need' }];
my ($install) = grep { $_->{id} eq 'install' } main::menu_items($state);
ok($install && $install->{run}, 'Browse details offers Install');
main::ask_to_install_mod($state, 'B-Need');
ok($state->{dialog}, 'asks before install');
is($state->{dialog}{choice}, 'cancel', 'Cancel selected first');

done_testing();
