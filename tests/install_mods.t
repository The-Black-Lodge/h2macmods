# Plan mod installs with needed mods. No downloads, game, or Steam.
use strict;
use warnings;
use Test::More;
use SafeTest qw(setup load_app make_command make_mod package_data write_file make_folder);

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
ok((grep { /does not work/i } @{ $plan->{warnings} }), 'warns for Does not work');

# Apply from prepared packages; undo if a later step fails
{
    my $clean = "$root/clean-mods";
    make_folder($clean) unless -d $clean;
    my $prep = "$root/prep-B";
    write_file("$prep/plugins/B-Need/manifest.json",
        '{"name":"B-Need","version_number":"2.0.0","dependencies":[]}');
    write_file("$prep/plugins/B-Need/main.lua", "-- B\n");
    write_file("$prep/plugins_data/B-Need/data.txt", "data\n");
    my $install_plan = main::plan_install_mods(
        mod => 'B-Need',
        packages => \@packages,
        mods => {},
        records => {},
    );
    main::apply_install_mods(
        plan => $install_plan,
        root => $clean,
        prepared => { 'B-Need' => $prep },
    );
    ok(-f "$clean/plugins/B-Need/main.lua", 'installs prepared plugin files');
    ok(-f "$clean/plugins_data/B-Need/data.txt", '...and plugins_data');

    # On a new Mac, the mod folder is not there until the game starts with the loader once
    my $new_root = "$root/new-home/Application Support/Hell2Pomegranate";
    my $prep_new = "$root/prep-new";
    write_file("$prep_new/plugins/B-Need/main.lua", "-- B\n");
    write_file("$prep_new/plugins_data/B-Need/data.txt", "data\n");
    ok(!-e "$root/new-home", 'test setup: the mod folder and the folder above it are not there');
    ok(eval {
        main::apply_install_mods(plan => $install_plan, root => $new_root, prepared => { 'B-Need' => $prep_new });
        1;
    }, 'installs when the mod folder is not there') or diag $@;
    ok(-f "$new_root/plugins/B-Need/main.lua", '...and makes the mod folder with plugins');
    ok(-f "$new_root/plugins_data/B-Need/data.txt", '...and plugins_data');

    # A file where a folder must go stops the install
    my $file_root = "$root/file-root";
    write_file("$file_root/plugins", "not a folder\n");
    my $prep_file = "$root/prep-file";
    write_file("$prep_file/plugins/B-Need/main.lua", "-- B\n");
    ok(!eval {
        main::apply_install_mods(plan => $install_plan, root => $file_root, prepared => { 'B-Need' => $prep_file });
        1;
    }, 'stops when a file is where the plugins folder must go');
    is(SafeTest::read_file("$file_root/plugins"), "not a folder\n", '...and does not change that file');
    ok(-f "$prep_file/plugins/B-Need/main.lua", '...and keeps the prepared files');

    # Failure undoes earlier installs in the same call
    my $prep_a = "$root/prep-A";
    write_file("$prep_a/plugins/A-Top/manifest.json",
        '{"name":"A-Top","version_number":"1.0.0","dependencies":["B-Need-2.0.0"]}');
    write_file("$prep_a/plugins/A-Top/main.lua", "-- A\n");
    # Intentionally omit B-Need prepared folder so the second step would be needed first —
    # use a two-step plan where the second prepared path is missing.
    my $bad_plan = {
        steps => [
            { mod => 'A-Top', action => 'install', version => '1.0.0' },
            { mod => 'B-Need', action => 'install', version => '2.0.0' },
        ],
    };
    my $staging = "$root/staging-root";
    make_folder($staging) unless -d $staging;
    ok(!eval {
        main::apply_install_mods(
            plan => $bad_plan,
            root => $staging,
            prepared => { 'A-Top' => $prep_a },    # B-Need missing on purpose
        );
        1;
    }, 'stops when a prepared package is missing');
    ok(!-e "$staging/plugins/A-Top", 'undoes the earlier install in the failed set');
}

# The mod card
my $state = main::new_state(root => $mods, data_root => $data, cache_root => "$root/home/cache");
$state->{all} = main::prepare_rows(\@packages);
$state->{mods} = {};
main::open_mod_card($state, main::mod_row($state, 'B-Need'));
my ($install) = grep { $_->{id} eq 'install' } main::dialog_buttons($state->{dialog});
ok($install && $install->{run}, 'the card of a mod that is not installed offers Install');
is($state->{dialog}{choice}, 'install', 'the card selects Install first');
{
    # The install itself is replaced here, so no download starts.
    my @ran;
    no warnings qw(redefine once);
    local *main::run_install_mod = sub { push @ran, $_[1] };
    local $state->{deliberate} = 1;
    main::handle_action($state, 'enter', 20);
    ok(!$state->{dialog}, 'a plan with no warnings does not ask a second question');
    is(scalar @ran, 1, '...and starts the install one time');
    is($ran[0]{mod}, 'B-Need', '...for this mod');
}

done_testing();
