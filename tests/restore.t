# Restore one checked previous h2macmods version. No game, Steam, or internet.
use strict;
use warnings;
use Digest::SHA ();
use File::Basename ();
use Test::More;
use SafeTest qw(setup load_app make_command write_file read_file make_folder);

my $root = setup();
my $home = "$root/home";
my $data = "$home/data";
my $cache = "$home/cache";
my $bin = "$home/.local/bin/h2macmods";
$ENV{H2_INSTALL_PATH} = $bin;
load_app(pgrep => make_command('pgrep', 'exit 1;'));
{
    no warnings qw(redefine once);
    *main::game_running = sub { return -e "$home/game-open" };
    *IO::Handle::sync = sub { 1 };
}

sub fake_app {
    my ($path, $version) = @_;
    $version ||= '0.1.0';
    write_file($path, <<"APP");
#!/usr/bin/perl
# Manage Hades II mods on a Mac. Uses only what ships with macOS.
use strict;
our \$APP_VERSION = '$version';
print "ok\\n";
APP
    chmod 0755, $path or die $!;
    return Digest::SHA->new(256)->add(read_file($path))->hexdigest;
}

my $cur_sha = fake_app($bin, '0.2.0');
my $prev_sha = fake_app("$bin.previous", '0.1.0');
main::write_previous_app_meta("$bin.previous.json", {
    version => '0.1.0',
    sha256 => $prev_sha,
    mods_format => 1,
    change_format => 1,
    app_format => 1,
});
main::private_folder($data);
main::save_record($data, 'app', 1, { started => JSON::PP::true });
main::save_record($data, 'mods', 1, {});

# Read and check previous
my $info = main::read_previous_app(install_path => $bin);
is($info->{version}, '0.1.0', 'reads previous version');
is($info->{sha256}, $prev_sha, '...and its checksum');
ok(main::previous_can_use_data($info, $data), 'previous can use current data formats');

# Bad saved file
write_file("$bin.previous", "not the app\n");
ok(!eval { main::read_previous_app(install_path => $bin); 1 }, 'rejects a bad previous file');
like($@, qr/not a h2macmods|checksum|not correct/i, '...with a clear reason');
fake_app("$bin.previous", '0.1.0');
# wrong checksum in meta
main::write_previous_app_meta("$bin.previous.json", {
    version => '0.1.0', sha256 => '0' x 64, mods_format => 1, change_format => 1, app_format => 1,
});
ok(!eval { main::read_previous_app(install_path => $bin); 1 }, 'rejects checksum mismatch');
$prev_sha = fake_app("$bin.previous", '0.1.0');
main::write_previous_app_meta("$bin.previous.json", {
    version => '0.1.0', sha256 => $prev_sha, mods_format => 1, change_format => 1, app_format => 1,
});

# Newer data format blocks restore
main::save_record($data, 'mods', 1, { x => 1 }, 2);  # reader 2
$info = main::read_previous_app(install_path => $bin);
ok(!main::previous_can_use_data($info, $data), 'refuses when previous cannot read data');
ok(!eval { main::plan_restore_h2macmods(data_root => $data, install_path => $bin); 1 }, 'plan dies for too-new data');
like($@, qr/cannot use|newer|data/i, '...and explains');
# Reset mods to readable
unlink "$data/mods.json", "$data/mods.json.backup";
main::save_record($data, 'mods', 1, {});

# Open game / unfinished
write_file("$home/game-open", '');
ok(!eval { main::plan_restore_h2macmods(data_root => $data, install_path => $bin); 1 }, 'refuses when game open');
unlink "$home/game-open";

my $plan = main::plan_restore_h2macmods(data_root => $data, install_path => $bin);
is($plan->{from_version}, '0.1.0', 'plan names previous version');
is($plan->{to_skip}, '0.2.0', 'plan names version that will be skipped');
ok((grep { /mods|settings|saves/i } @{ $plan->{keep} }), 'keeps user data');

my $done = main::restore_h2macmods(data_root => $data, install_path => $bin);
like(read_file($bin), qr/0\.1\.0/, 'restores previous app bytes');
ok(!-e "$bin.previous", 'clears the previous slot after restore');
my $prefs = main::load_record($data, 'app', 1);
is($prefs->{data}{skipped_version}, '0.2.0', 'records skipped version');
ok(-e "$data/mods.json", 'keeps mods record');

# Skipped version not offered; newer is; include_skipped allows it
my $releases = {
    releases => [
        { version => '0.2.0', type => 'final', sha256 => 'a' x 64, size => 1 },
        { version => '0.3.0', type => 'final', sha256 => 'b' x 64, size => 1 },
        { version => '0.4.0', type => 'final', sha256 => 'c' x 64, size => 1, bad => 'Broken' },
    ],
};
my $offer = main::app_release_to_offer($releases, '0.1.0', '0.1.0', skipped => '0.2.0');
is($offer->{version}, '0.3.0', 'offers newer than skipped');
$offer = main::app_release_to_offer($releases, '0.1.0', '0.1.0', skipped => '0.2.0', include_skipped => 1);
is($offer->{version}, '0.3.0', 'include_skipped still prefers newer');
# Only skipped exists as newer
$releases = {
    releases => [
        { version => '0.2.0', type => 'final', sha256 => 'a' x 64, size => 1 },
    ],
};
$offer = main::app_release_to_offer($releases, '0.1.0', '0.1.0', skipped => '0.2.0');
ok(!$offer, 'does not offer only the skipped version');
$offer = main::app_release_to_offer($releases, '0.1.0', '0.1.0', skipped => '0.2.0', include_skipped => 1);
is($offer->{version}, '0.2.0', '...unless the user selects it');

# Bad release warning; never auto-change
$releases = {
    releases => [
        { version => '0.2.0', type => 'final', sha256 => 'a' x 64, size => 1, bad => 'A problem' },
        { version => '0.1.5', type => 'final', sha256 => 'b' x 64, size => 1 },
    ],
};
is(main::release_problem($releases, '0.2.0'), 'A problem', 'bad release warns users');
$offer = main::app_release_to_offer($releases, '0.2.0', '0.2.0');
ok(!$offer, 'bad current release is not offered again; no automatic downgrade');

# save_previous_app keeps one checked copy
fake_app($bin, '0.3.0');
main::save_previous_app(from => $bin, install_path => $bin, version => '0.3.0',
    mods_format => 1, change_format => 1, app_format => 1);
ok(-f "$bin.previous", 'saves previous copy');
$info = main::read_previous_app(install_path => $bin);
is($info->{version}, '0.3.0', '...with version metadata');

# No previous
unlink "$bin.previous", "$bin.previous.json";
ok(!eval { main::plan_restore_h2macmods(data_root => $data, install_path => $bin); 1 }, 'no previous refuses restore');

# Setup menu
fake_app("$bin.previous", '0.1.0');
$prev_sha = Digest::SHA->new(256)->add(read_file("$bin.previous"))->hexdigest;
main::write_previous_app_meta("$bin.previous.json", {
    version => '0.1.0', sha256 => $prev_sha, mods_format => 1, change_format => 1, app_format => 1,
});
my $state = main::new_state(root => "$root/mods", data_root => $data, cache_root => $cache);
$state->{screens} = [{ name => 'setup' }];
my ($restore) = grep { $_->{id} eq 'restore' } main::menu_items($state);
ok($restore && $restore->{run}, 'Setup offers Restore when previous exists');

# Installer documents --restore
my $repo = File::Basename::dirname(__FILE__) . '/..';
my $help = do { open my $fh, '<', "$repo/install-h2macmods" or die $!; local $/; <$fh> };
like($help, qr/--restore/, 'installer documents --restore');

done_testing();
