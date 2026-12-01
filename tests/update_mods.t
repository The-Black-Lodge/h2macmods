# Update installed mods while keeping settings and enabled state. No Thunderstore download.
use strict;
use warnings;
use Test::More;
use SafeTest qw(setup load_app make_command make_mod package_data write_file make_folder read_file);

my $root = setup();
my $mods = "$root/mods";
my $data = "$root/home/data";
load_app(pgrep => make_command('pgrep', 'exit 1;'));
{
    no warnings qw(redefine once);
    *main::game_running = sub { return -e "$root/home/game-open" };
}

make_mod($mods, 'A-Mod');
main::private_folder($data);
main::save_record($data, 'mods', 1, {
    'A-Mod' => { version => '1.0.0', confirmed => 1, source => 'thunderstore' },
});

my $pkg = package_data('A-Mod', version => '2.0.0');
$pkg->{versions}[0]{file_size} = 1000;
$pkg->{versions}[1] = {
    version_number => '1.0.0', description => 'old', downloads => 1, dependencies => [], file_size => 800,
};

my $plan = main::plan_update_mod(
    mod => 'A-Mod',
    packages => [$pkg],
    mods => main::inspect_mods($mods),
    records => { 'A-Mod' => { version => '1.0.0', confirmed => 1 } },
    keep_state => 1,
);
is($plan->{from_version}, '1.0.0', 'plans from installed version');
is($plan->{to_version}, '2.0.0', '...to newest');
is($plan->{enabled}, 1, 'remembers enabled state');
ok($plan->{offer_old}, 'offers old version download when the list still has it');

# Disabled stays disabled
make_folder("$mods/disabled") unless -d "$mods/disabled";
main::remove_folder($mods, "$mods/plugins/A-Mod");
main::remove_folder($mods, "$mods/plugins_data/A-Mod") if -e "$mods/plugins_data/A-Mod";
make_mod("$mods/disabled", 'A-Mod');
$plan = main::plan_update_mod(
    mod => 'A-Mod',
    packages => [$pkg],
    mods => main::inspect_mods($mods),
    records => { 'A-Mod' => { version => '1.0.0', confirmed => 1 } },
);
ok(!$plan->{enabled}, 'disabled mods stay disabled after update plan');

# Missing old version on Thunderstore
my $pkg_new_only = package_data('A-Mod', version => '2.0.0');
$pkg_new_only->{versions}[0]{file_size} = 1000;
$plan = main::plan_update_mod(
    mod => 'A-Mod',
    packages => [$pkg_new_only],
    mods => main::inspect_mods($mods),
    records => { 'A-Mod' => { version => '1.0.0', confirmed => 1 } },
);
ok(!$plan->{offer_old}, 'no old download when Thunderstore dropped it');
like(join(' ', @{ $plan->{notes} || [] }), qr/old version|not on Thunderstore|cannot download the old/i,
    '...and explains');

# Not on Thunderstore
ok(!eval {
    main::plan_update_mod(mod => 'A-Mod', packages => [], mods => main::inspect_mods($mods), records => {});
    1;
}, 'cannot update a mod that is not on Thunderstore');

# Apply update keeps disabled location
my $prep = "$root/prep-A";
write_file("$prep/plugins/A-Mod/manifest.json",
    '{"name":"A-Mod","version_number":"2.0.0","dependencies":[]}');
write_file("$prep/plugins/A-Mod/main.lua", "-- v2\n");
write_file("$prep/plugins_data/A-Mod/data.txt", "new\n");
# Move current disabled aside is handled by apply: remove old then install into disabled
my $done = main::apply_update_mod(
    plan => main::plan_update_mod(
        mod => 'A-Mod',
        packages => [$pkg],
        mods => main::inspect_mods($mods),
        records => { 'A-Mod' => { version => '1.0.0', confirmed => 1 } },
    ),
    root => $mods,
    prepared => { 'A-Mod' => $prep },
    save_copy => 0,
);
ok(-f "$mods/disabled/plugins/A-Mod/main.lua", 'updated files stay in disabled');
like(read_file("$mods/disabled/plugins/A-Mod/main.lua"), qr/v2/, '...with the new content');

# Details offers Update → screen with compare choice and Cancel-first ask
my $state = main::new_state(root => $mods, data_root => $data, cache_root => "$root/home/cache");
$state->{mods} = main::inspect_mods($mods);
$state->{records} = { 'A-Mod' => { version => '1.0.0', confirmed => 1 } };
$state->{all} = main::prepare_rows([$pkg]);
main::set_status($_, $state->{mods}{ $_->{package}{full_name} }) for @{ $state->{all} };
$state->{screens} = [{ name => 'details', mod => 'A-Mod' }];
my ($upd) = grep { $_->{id} eq 'update' } main::menu_items($state);
ok($upd && $upd->{run}, 'Installed details offers Update');
$upd->{run}->();
is((main::screen($state) || {})->{name}, 'update_mod', 'opens the update screen');
my @uids = map { $_->{id} } main::menu_items($state);
ok((grep { $_ eq 'compare' } @uids), 'offers old version for comparison when listed');
ok((grep { $_ eq 'confirm' } @uids), 'confirm line present');
my ($confirm) = grep { $_->{id} eq 'confirm' } main::menu_items($state);
$confirm->{run}->();
ok($state->{dialog}, 'asks before update');
is($state->{dialog}{choice}, 'cancel', 'Cancel selected first');
main::cancel_dialog($state);
like($state->{message}, qr/Canceled/, 'cancel does not update');

# Undo when a later prepared package is missing (needed mod updates first)
{
    make_mod($mods, 'B-Need');
    # Put A-Mod back enabled for this undo case
    main::remove_folder($mods, "$mods/disabled/plugins/A-Mod") if -e "$mods/disabled/plugins/A-Mod";
    main::remove_folder($mods, "$mods/disabled/plugins_data/A-Mod") if -e "$mods/disabled/plugins_data/A-Mod";
    make_mod($mods, 'A-Mod');
    my $pkg_a = package_data('A-Mod', version => '2.0.0');
    $pkg_a->{versions}[0]{dependencies} = ['B-Need-2.0.0'];
    $pkg_a->{versions}[0]{file_size} = 1000;
    my $pkg_b = package_data('B-Need', version => '2.0.0');
    $pkg_b->{versions}[0]{file_size} = 500;
    my $prep_b = "$root/prep-undo-B";
    write_file("$prep_b/plugins/B-Need/manifest.json",
        '{"name":"B-Need","version_number":"2.0.0","dependencies":[]}');
    write_file("$prep_b/plugins/B-Need/main.lua", "-- B2\n");
    write_file("$prep_b/plugins_data/B-Need/data.txt", "b2\n");
    my $fail_plan = main::plan_update_mod(
        mod => 'A-Mod',
        packages => [$pkg_a, $pkg_b],
        mods => main::inspect_mods($mods),
        records => {
            'A-Mod' => { version => '1.0.0', confirmed => 1 },
            'B-Need' => { version => '1.0.0', confirmed => 1 },
        },
    );
    my $before_b = read_file("$mods/plugins/B-Need/main.lua");
    ok(!eval {
        main::apply_update_mod(
            plan => $fail_plan,
            root => $mods,
            prepared => { 'B-Need' => $prep_b },    # A-Mod missing on purpose
            save_copy => 0,
            mods => main::inspect_mods($mods),
        );
        1;
    }, 'stops when a later prepared package is missing');
    is(read_file("$mods/plugins/B-Need/main.lua"), $before_b, 'undo restores the earlier updated mod');
}
# No connection / game open
write_file("$root/home/game-open", '');
ok(!eval {
    main::plan_update_mod(mod => 'A-Mod', packages => [$pkg], mods => main::inspect_mods($mods), records => {});
    1;
}, 'refuses when the game is open');
unlink "$root/home/game-open";

done_testing();
