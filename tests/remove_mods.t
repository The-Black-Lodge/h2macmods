# Remove mods with dependents and unused suggestions. No Thunderstore download.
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

make_mod($mods, 'A-Base');
make_mod($mods, 'B-Uses', 'A-Base-1.0.0');
make_mod("$mods/disabled", 'C-OffUses', 'A-Base-1.0.0');
make_mod($mods, 'D-Alone');
main::private_folder($data);
main::save_record($data, 'mods', 1, {
    'A-Base' => { version => '1.0.0', confirmed => 1, source => 'thunderstore' },
    'B-Uses' => { version => '1.0.0', confirmed => 1, source => 'thunderstore' },
    'C-OffUses' => { version => '1.0.0', confirmed => 1, source => 'thunderstore' },
    'D-Alone' => { version => '1.0.0', confirmed => 1, source => 'thunderstore' },
});

my $ins = main::inspect_mods($mods);
my $rec = {
    'A-Base' => { version => '1.0.0', confirmed => 1 },
    'B-Uses' => { version => '1.0.0', confirmed => 1 },
    'C-OffUses' => { version => '1.0.0', confirmed => 1 },
    'D-Alone' => { version => '1.0.0', confirmed => 1 },
};

my $plan = main::plan_remove_mods(
    mod => 'A-Base',
    mods => $ins,
    records => $rec,
    root => $mods,
);
is_deeply([sort @{ $plan->{remove} }], [qw(A-Base B-Uses C-OffUses)],
    'removes the mod and every installed dependent, including disabled');
ok(!(grep { $_ eq 'D-Alone' } @{ $plan->{remove} }), 'does not auto-remove unrelated mods');
ok(!(grep { $_ eq 'D-Alone' } @{ $plan->{suggest} || [] }),
    'does not suggest unrelated mods as unused');
ok($plan->{keep_settings}, 'keeps settings by default');

# Unused suggestion: remove a leaf so its needed mod may become unused
{
    my $leaf = "$root/leaf";
    make_folder($leaf) unless -d $leaf;
    make_mod($leaf, 'N-Need');
    make_mod($leaf, 'L-Leaf', 'N-Need-1.0.0');
    make_mod($leaf, 'O-Other');
    my $leaf_plan = main::plan_remove_mods(
        mod => 'L-Leaf',
        mods => main::inspect_mods($leaf),
        records => {
            'N-Need' => { version => '1.0.0', confirmed => 1 },
            'L-Leaf' => { version => '1.0.0', confirmed => 1 },
            'O-Other' => { version => '1.0.0', confirmed => 1 },
        },
        root => $leaf,
    );
    is_deeply($leaf_plan->{remove}, ['L-Leaf'], 'leaf remove is only the leaf');
    is_deeply($leaf_plan->{suggest}, ['N-Need'], 'suggests the needed mod that nothing else uses');
    ok(!(grep { $_ eq 'O-Other' } @{ $leaf_plan->{suggest} }), '...not unrelated mods');
    ok(!(grep { $_ eq 'N-Need' } @{ $leaf_plan->{remove} }), 'never auto-removes the suggestion');
}
# Mutual need
make_folder("$root/mutual") unless -d "$root/mutual";
my $m = "$root/mutual";
make_mod($m, 'E-One', 'F-Two-1.0.0');
make_mod($m, 'F-Two', 'E-One-1.0.0');
$plan = main::plan_remove_mods(
    mod => 'E-One',
    mods => main::inspect_mods($m),
    records => {
        'E-One' => { version => '1.0.0', confirmed => 1 },
        'F-Two' => { version => '1.0.0', confirmed => 1 },
    },
    root => $m,
);
is_deeply([sort @{ $plan->{remove} }], [qw(E-One F-Two)], 'removes mods that need each other together');

# Apply remove keeps config, removes plugins; undo on failure
write_file("$mods/config/A-Base.cfg", "keep-me\n");
write_file("$mods/config/B-Uses.cfg", "keep-b\n");
my $done = main::apply_remove_mods(
    plan => main::plan_remove_mods(
        mod => 'D-Alone',
        mods => main::inspect_mods($mods),
        records => $rec,
        root => $mods,
    ),
    root => $mods,
    data_root => $data,
    save_copy => 0,
);
ok(!-e "$mods/plugins/D-Alone", 'removes plugin folder');
ok(!-e "$mods/plugins_data/D-Alone", 'removes plugins_data');
# D-Alone had no config

# Remove A-Base chain: B and C go too; configs stay
$plan = main::plan_remove_mods(
    mod => 'A-Base',
    mods => main::inspect_mods($mods),
    records => $rec,
    root => $mods,
);
main::apply_remove_mods(plan => $plan, root => $mods, data_root => $data, save_copy => 0);
ok(!-e "$mods/plugins/A-Base", 'removed A-Base plugins');
ok(!-e "$mods/plugins/B-Uses", 'removed dependent B-Uses');
ok(!-e "$mods/disabled/plugins/C-OffUses", 'removed disabled dependent');
ok(-f "$mods/config/A-Base.cfg", 'kept A-Base settings');
ok(-f "$mods/config/B-Uses.cfg", 'kept B-Uses settings');

# Undo when a later move fails
{
    my $u = "$root/undo-mods";
    make_mod($u, 'G-One');
    make_mod($u, 'H-Two', 'G-One-1.0.0');
    # Make H-Two plugins_data a link so removal refuses mid-way after G is staged
    my $bad = main::plan_remove_mods(
        mod => 'G-One',
        mods => main::inspect_mods($u),
        records => {
            'G-One' => { version => '1.0.0', confirmed => 1 },
            'H-Two' => { version => '1.0.0', confirmed => 1 },
        },
        root => $u,
    );
    # Replace H-Two plugins with a link after planning paths captured... apply re-checks.
    # Simpler: pass a plan with a fake second mod path that is a link.
    rename "$u/plugins/H-Two", "$u/plugins/H-Two-real" or die $!;
    symlink "$u/plugins/H-Two-real", "$u/plugins/H-Two" or die $!;
    my $before = read_file("$u/plugins/G-One/main.lua");
    ok(!eval {
        main::apply_remove_mods(plan => $bad, root => $u, save_copy => 0);
        1;
    }, 'stops when a folder is a link');
    ok(-f "$u/plugins/G-One/main.lua" || -f "$u/.aside-plugins-G-One/main.lua"
        || read_file("$u/plugins/G-One/main.lua"),
        'failure path does not leave G-One deleted without undo');
    # After undo, G-One should be back
    ok(-f "$u/plugins/G-One/main.lua", 'undo restores G-One after failed remove');
    is(read_file("$u/plugins/G-One/main.lua"), $before, '...with prior content');
}

# Game open
write_file("$root/home/game-open", '');
ok(!eval {
    main::plan_remove_mods(mod => 'D-Alone', mods => {}, records => {}, root => $mods);
    1;
}, 'refuses when the game is open');
unlink "$root/home/game-open";

# Details offers Remove
make_mod($mods, 'Z-Show');
my $state = main::new_state(root => $mods, data_root => $data, cache_root => "$root/home/cache");
$state->{mods} = main::inspect_mods($mods);
$state->{records} = { 'Z-Show' => { version => '1.0.0', confirmed => 1 } };
$state->{all} = main::prepare_rows([package_data('Z-Show')]);
main::set_status($_, $state->{mods}{ $_->{package}{full_name} }) for @{ $state->{all} };
$state->{screens} = [{ name => 'details', mod => 'Z-Show' }];
my ($rm) = grep { $_->{id} eq 'remove' } main::menu_items($state);
ok($rm && $rm->{run}, 'Installed details offers Remove');
$rm->{run}->();
ok($state->{dialog} || (main::screen($state) || {})->{name} =~ /remove/, 'opens remove confirm or screen');
if ($state->{dialog}) {
    is($state->{dialog}{choice}, 'cancel', 'Cancel selected first');
}

done_testing();
