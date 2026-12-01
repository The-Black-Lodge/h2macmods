# Update h2macmods in ~/.local/bin only. No internet, game, or Steam.
use strict;
use warnings;
use Digest::SHA ();
use File::Basename ();
use Test::More;
use SafeTest qw(setup load_app make_command write_file read_file);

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
if (\@ARGV && \$ARGV[0] eq '--self-check') {
    print "h2macmods \$APP_VERSION self-check ok\\n";
    exit 0;
}
print "ok\\n";
APP
    chmod 0755, $path or die $!;
    my $bytes = read_file($path);
    return (Digest::SHA->new(256)->add($bytes)->hexdigest, length $bytes, $bytes);
}

main::private_folder($data);
my ($sha1, $size1) = fake_app($bin, '0.1.0');
my ($sha2, $size2, $bytes2) = fake_app("$root/pkg-0.2.0", '0.2.0');
my $release = {
    version => '0.2.0',
    type => 'final',
    commit => 'a' x 40,
    sha256 => $sha2,
    size => $size2,
    url => 'https://github.com/The-Black-Lodge/h2macmods/releases/download/v0.2.0/h2macmods',
};

# Self-check mode
{
    my $app_path = File::Basename::dirname(__FILE__) . '/../h2macmods';
    my $out = "$root/self-check-out";
    open my $null, '>', $out or die $!;
    my $old = select $null;
    my $code = eval { main::run_self_check($app_path) };
    my $err = $@;
    select $old;
    close $null;
    is($code, 0, 'self-check exits 0 for this app') or diag($err);
}

# Install path only
ok(main::is_updatable_install($bin), 'install path is updatable');
ok(!main::is_updatable_install("$root/h2macmods"), 'a repo or other copy is not updatable');
my $plan = eval {
    main::plan_update_h2macmods(
        release => $release,
        install_path => $bin,
        running_path => "$root/copy",
        data_root => $data,
    );
};
ok(!$plan, 'other copies cannot replace themselves');
like($@, qr/local\/bin|install/i, '...and explain how');

# Game open / unfinished
write_file("$home/game-open", '');
ok(!eval {
    main::plan_update_h2macmods(release => $release, install_path => $bin, running_path => $bin, data_root => $data);
    1;
}, 'refuses when game open');
unlink "$home/game-open";

# Valid update from a prepared package (no network)
$plan = main::plan_update_h2macmods(
    release => $release,
    install_path => $bin,
    running_path => $bin,
    data_root => $data,
);
is($plan->{to_version}, '0.2.0', 'plans update to new version');
is($plan->{from_version}, '0.1.0', '...from the current version');

my $done = main::apply_update_h2macmods(
    release => $release,
    package_path => "$root/pkg-0.2.0",
    install_path => $bin,
    running_path => $bin,
    data_root => $data,
);
like(read_file($bin), qr/0\.2\.0/, 'replaces the install path');
ok(-f "$bin.previous", 'keeps previous version');
is(main::read_previous_app(install_path => $bin)->{version}, '0.1.0', '...as the checked previous');

# Bad checksum keeps current
fake_app($bin, '0.2.0');
my $before = read_file($bin);
ok(!eval {
    main::apply_update_h2macmods(
        release => { %$release, sha256 => '0' x 64 },
        package_path => "$root/pkg-0.2.0",
        install_path => $bin,
        running_path => $bin,
        data_root => $data,
    );
    1;
}, 'bad checksum stops');
is(read_file($bin), $before, '...and keeps the current app');

# Bad self-check keeps current
write_file("$root/pkg-bad", <<"APP");
#!/usr/bin/perl
# Manage Hades II mods on a Mac. Uses only what ships with macOS.
our \$APP_VERSION = '0.3.0';
if (\@ARGV && \$ARGV[0] eq '--self-check') { print "fail\\n"; exit 2 }
print "ok\\n";
APP
chmod 0755, "$root/pkg-bad";
my $bad_bytes = read_file("$root/pkg-bad");
my $bad_sha = Digest::SHA->new(256)->add($bad_bytes)->hexdigest;
my $bad_rel = {
    version => '0.3.0', type => 'final', commit => 'b' x 40,
    sha256 => $bad_sha, size => length $bad_bytes,
    url => 'https://github.com/The-Black-Lodge/h2macmods/releases/download/v0.3.0/h2macmods',
};
ok(!eval {
    main::apply_update_h2macmods(
        release => $bad_rel,
        package_path => "$root/pkg-bad",
        install_path => $bin,
        running_path => $bin,
        data_root => $data,
    );
    1;
}, 'failed self-check stops');
like($@, qr/check/i, '...with a clear reason');
like(read_file($bin), qr/0\.2\.0/, '...and keeps the current app');

# Version types: final does not take test; test can
{
    local $main::APP_VERSION = '0.1.0';
    my $offer = main::app_release_to_offer({
        releases => [
            { version => '0.2.0-test.1', type => 'test', sha256 => 'a' x 64, size => 1 },
            { version => '0.2.0', type => 'final', sha256 => 'b' x 64, size => 1 },
        ],
    }, '0.1.0', '0.1.0');
    is($offer->{version}, '0.2.0', 'final app offers final release');
    local $main::APP_VERSION = '0.1.0-test.1';
    $offer = main::app_release_to_offer({
        releases => [
            { version => '0.2.0-test.1', type => 'test', sha256 => 'a' x 64, size => 1 },
        ],
    }, '0.1.0-test.1', '0.1.0-test.1');
    is($offer->{version}, '0.2.0-test.1', 'test app can offer test release');
}

# collect_updates surfaces app update when list present
my $state = main::new_state(root => "$root/mods", data_root => $data, cache_root => $cache);
$state->{running_path} = $bin;
$state->{info}{app}{checked} = time;
$state->{info}{app}{data} = {
    releases => [{
        version => '9.0.0', type => 'final', commit => 'c' x 40,
        sha256 => 'd' x 64, size => 10,
        url => 'https://github.com/The-Black-Lodge/h2macmods/releases/download/v9.0.0/h2macmods',
    }],
};
{
    local $main::APP_VERSION = '0.1.0';
    my $u = main::collect_updates($state);
    is($u->{app}{status}, 'update', 'Updates lists an app update');
    is($u->{app}{available}, '9.0.0', '...with the version');
}

# Non-install copy message
{
    local $main::APP_VERSION = '0.1.0';
    $state->{running_path} = "$root/repo/h2macmods";
    my $u = main::collect_updates($state);
    like($u->{app}{note}, qr/local\/bin|install/i, 'other copies explain install instead of self-update');
    is($u->{app}{status}, 'elsewhere', '...and do not offer a self-replace');
}

# Updates menu action when updatable
$state->{running_path} = $bin;
{
    local $main::APP_VERSION = '0.1.0';
    $state->{screens} = [{ name => 'updates' }];
    my @ids = map { $_->{id} } main::menu_items($state);
    ok((grep { $_ eq 'app_update' } @ids), 'Updates offers Update h2macmods when install copy');
}

done_testing();
