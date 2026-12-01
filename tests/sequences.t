# Full sequences for start, install, update, and remove. No Steam or game.
# Covers TEST-05 gaps left from #76: plans, apply, undo, full disk, and empty-folder safety.
use strict;
use warnings;
use Test::More;
use JSON::PP ();
use SafeTest qw(setup load_app make_command write_file make_folder make_mod package_data read_file);

my $root = setup();
my $home = "$root/home";
my $data = "$home/data";
my $mods = "$root/mods";
load_app(pgrep => make_command('pgrep', 'exit 1;'));
{
    no warnings qw(redefine once);
    *main::game_running = sub { return -e "$home/game-open" };
}
main::private_folder($data);

sub libs {
    return {
        status => 'intact', state => 'installed', can_change => 1,
        h2macos_version => '0.1.0',
        active => { kind => 'known_h2macos', version => '0.1.0' },
        orig => { kind => 'right_original' },
    };
}

# ---- Start modded and unmodded ----
my $start = main::plan_start_game(mode => 'modded', libraries => libs(), data_root => $data);
ok(!$start->{block}, 'sequence: modded start is allowed');
ok($start->{command}, 'sequence: modded start has a command');
$start = main::plan_start_game(mode => 'unmodded', libraries => libs(), data_root => $data);
ok(!$start->{block}, 'sequence: unmodded start is allowed');
write_file("$home/game-open", '');
$start = main::plan_start_game(mode => 'modded', libraries => libs(), data_root => $data);
ok($start->{block}, 'sequence: modded start blocked while game open');
unlink "$home/game-open";

# ---- Install with undo on failure ----
my @packages = (
    package_data('B-Need', version => '2.0.0'),
    package_data('A-Top', version => '1.0.0', dependencies => ['B-Need-2.0.0']),
);
my $clean = "$root/seq-install";
make_folder($clean);
my $prep_b = "$root/prep-B";
write_file("$prep_b/plugins/B-Need/manifest.json",
    '{"name":"B-Need","version_number":"2.0.0","dependencies":[]}');
write_file("$prep_b/plugins/B-Need/main.lua", "-- B\n");
my $install_plan = main::plan_install_mods(
    mod => 'B-Need',
    packages => \@packages,
    mods => {},
    records => {},
);
main::apply_install_mods(
    plan => $install_plan,
    root => $clean,
    prepared => { 'B-Need' => $prep_b },
);
ok(-f "$clean/plugins/B-Need/main.lua", 'sequence: install applies prepared package');

my $prep_a = "$root/prep-A";
write_file("$prep_a/plugins/A-Top/manifest.json",
    '{"name":"A-Top","version_number":"1.0.0","dependencies":["B-Need-2.0.0"]}');
write_file("$prep_a/plugins/A-Top/main.lua", "-- A\n");
my $bad_plan = {
    steps => [
        { mod => 'A-Top', action => 'install', version => '1.0.0' },
        { mod => 'B-Need', action => 'install', version => '2.0.0' },
    ],
};
my $staging = "$root/seq-staging";
make_folder($staging);
ok(!eval {
    main::apply_install_mods(
        plan => $bad_plan,
        root => $staging,
        prepared => { 'A-Top' => $prep_a },
    );
    1;
}, 'sequence: install stops when a later prepared package is missing');
ok(!-e "$staging/plugins/A-Top", 'sequence: install undoes the earlier step');

# ---- Update warns without keep rules ----
make_mod($mods, 'U-Mod');
write_file("$mods/plugins/U-Mod/extra.dat", 'user-data');
my $cmp = {
    files => {
        'plugins/U-Mod/main.lua' => { size => 10, sha256 => 'a' x 64 },
        'plugins/U-Mod/extra.dat' => { size => 9, sha256 => 'b' x 64 },
    },
    packaged => 1,
    changed => [],
    unknown => ['plugins/U-Mod/extra.dat'],
    unchanged => ['plugins/U-Mod/main.lua'],
    missing => [],
};
my $copies = main::plan_mod_copies(
    action => 'update',
    comparison => $cmp,
    mod => 'U-Mod',
    version => '1.0.0',
    to_version => '1.1.0',
    new_files => { 'plugins/U-Mod/main.lua' => { size => 10, sha256 => 'c' x 64 } },
);
ok((grep { /no tested rule/ } @{ $copies->{warnings} || [] }),
    'sequence: update warns when there is no keep-file rule');
ok($copies->{needs_data_warning}, '...and needs a data warning');

# With an explicit keep rule, an exact file can stay
{
    no warnings 'once';
    local @main::KEEP_FILE_RULES = ({
        mod => 'U-Mod', from_version => '1.0.0', to_version => '1.1.0',
        files => ['plugins/U-Mod/extra.dat'],
    });
    my $kept = main::plan_mod_copies(
        action => 'update',
        comparison => $cmp,
        mod => 'U-Mod',
        version => '1.0.0',
        to_version => '1.1.0',
        new_files => { 'plugins/U-Mod/main.lua' => { size => 10, sha256 => 'c' x 64 } },
    );
    ok((grep { $_ eq 'plugins/U-Mod/extra.dat' } @{ $kept->{keep} || [] }),
        'sequence: keep rule can keep an exact file');
}

# ---- Remove sequence ----
make_mod($mods, 'R-Alone');
main::save_record($data, 'mods', 1, {
    'R-Alone' => { version => '1.0.0', confirmed => 1, source => 'thunderstore' },
});
write_file("$mods/config/R-Alone.cfg", "keep\n");
my $remove = main::plan_remove_mods(
    mod => 'R-Alone',
    mods => main::inspect_mods($mods),
    records => { 'R-Alone' => { version => '1.0.0', confirmed => 1 } },
    root => $mods,
);
is_deeply($remove->{remove}, ['R-Alone'], 'sequence: remove plans the mod');
main::apply_remove_mods(
    plan => $remove,
    root => $mods,
    data_root => $data,
    save_copy => 0,
);
ok(!-e "$mods/plugins/R-Alone", 'sequence: remove deletes the plugin folder');
is(read_file("$mods/config/R-Alone.cfg"), "keep\n", 'sequence: remove keeps settings by default');

# ---- Empty folder deletion identity ----
my $base = "$data/empty-seq";
main::private_folder($base);
make_folder("$base/a");
make_folder("$base/a/b");
main::remove_empty_folders($base, "$base/a");
ok(!-e "$base/a", 'sequence: remove_empty_folders clears empty trees');
make_folder("$base/c");
write_file("$base/c/file", 'x');
main::remove_empty_folders($base, "$base/c");
ok(-e "$base/c/file", 'sequence: remove_empty_folders keeps non-empty folders');

# Empty file-keep rules file in the repository
{
    my $repo = $INC{'SafeTest.pm'} =~ s{tests/lib/SafeTest\.pm\z}{}r;
    my $bytes = do { open my $fh, '<:raw', "$repo/data/file-keep-rules.json" or die $!; local $/; <$fh> };
    my $json = JSON::PP->new->utf8->decode($bytes);
    is($json->{format}, 1, 'file-keep-rules format is 1');
    is_deeply($json->{rules}, [], 'file-keep-rules has no approved rules yet');
}

done_testing();
