# Package download. A local zip folder is for this test only. The Thunderstore path uses a stand-in for curl.
# Nothing here uses the internet, the game, or Steam.
use strict;
use warnings;
use Test::More;
use Compress::Raw::Zlib ();
use SafeTest qw(setup load_app make_command read_file write_file make_folder package_data);

my $root = setup();
my $home = "$root/home";
load_app(
    pgrep => make_command('pgrep', 'exit 1;'),
    curl  => make_command('curl', <<'CODE'),
open my $log, '>>', "$ENV{HOME}/curl-log" or exit 22;
print {$log} "$ARGV[-1]\n";
close $log;
my $url = $ARGV[-1];
my ($owner, $name, $version) = $url =~ m{\Ahttps://thunderstore\.io/package/download/([A-Za-z0-9_]+)/([A-Za-z0-9_]+)/([0-9A-Za-z._+-]+)/\z}
    or exit 22;
open my $in, '<:raw', "$ENV{HOME}/zips/$owner-$name-$version.zip" or exit 22;
binmode STDOUT;
while (1) {
    my $count = sysread $in, my $part, 65536;
    exit 22 unless defined $count;
    last unless $count;
    print $part;
}
exit 0;
CODE
);
{
    no warnings qw(redefine once);
    *main::game_running = sub { return -e "$home/game-open" };
}

my $MODE = 0100644 << 16;
sub make_zip {
    my ($files) = @_;
    my ($zip, $list, $count) = ('', '', 0);
    for my $file (@$files) {
        my %f = (method => 8, flags => 0, attributes => $MODE, extra => '', %$file);
        my $data = defined $f{data} ? $f{data} : '';
        my ($deflate) = Compress::Raw::Zlib::Deflate->new(
            -WindowBits => -Compress::Raw::Zlib::MAX_WBITS(), -AppendOutput => 1,
        );
        my $packed = '';
        $deflate->deflate($data, $packed);
        $deflate->flush($packed);
        %f = (crc => Compress::Raw::Zlib::crc32($data), packed => length $packed, size => length $data, offset => length $zip, %f);
        $zip .= pack('a4 v5 V3 v2', "PK\3\4", 20, $f{flags}, $f{method}, 0, 0, $f{crc}, $f{packed}, $f{size},
            length $f{name}, length $f{extra}) . $f{name} . $f{extra} . $packed;
        $list .= pack('a4 v6 V3 v5 V2', "PK\1\2", 0x0314, 20, $f{flags}, $f{method}, 0, 0, $f{crc}, $f{packed}, $f{size},
            length $f{name}, length $f{extra}, 0, 0, 0, $f{attributes}, $f{offset}) . $f{name} . $f{extra};
        $count++;
    }
    return $zip . $list . pack('a4 v4 V2 v', "PK\5\6", 0, 0, $count, $count, length $list, length $zip, 0);
}

sub mod_zip {
    my ($mod, $version, $dep) = @_;
    my ($owner, $name) = split /-/, $mod, 2;
    my $deps = $dep ? qq{,"dependencies":["$dep"]} : qq{,"dependencies":[]};
    my $manifest = qq{{"name":"$name","version_number":"$version"$deps}};
    my $bytes = make_zip([
        { name => 'manifest.json', data => $manifest },
        { name => 'plugins/main.lua', data => "-- $mod $version\n" },
    ]);
    my $file = "$mod-$version.zip";
    write_file("$home/fixture/$file", $bytes);
    write_file("$home/zips/$file", $bytes);
    return $bytes;
}

my $need_zip = mod_zip('B-Need', '1.0.0');
my $top_zip  = mod_zip('A-Top', '1.0.0', 'B-Need-1.0.0');
my $next_zip = mod_zip('B-Need', '2.0.0');

sub one_package {
    my ($mod, $version, $bytes, @deps) = @_;
    my $package = package_data($mod, version => $version);
    $package->{versions}[0]{dependencies} = \@deps;
    $package->{versions}[0]{file_size} = length $bytes;
    my ($owner, $name) = split /-/, $mod, 2;
    $package->{versions}[0]{download_url} = "https://thunderstore.io/package/download/$owner/$name/$version/";
    return $package;
}

my @packages = (
    one_package('A-Top', '1.0.0', $top_zip, 'B-Need-1.0.0'),
    one_package('B-Need', '1.0.0', $need_zip),
);

ok(!eval { main::thunderstore_package_url('http://thunderstore.io/package/download/A/Top/1.0.0/'); 1 },
    'refuses an address that is not HTTPS');
ok(!eval { main::thunderstore_package_url('https://example.com/package.zip'); 1 },
    'refuses an address that is not Thunderstore');
is(main::thunderstore_package_url($packages[0]{versions}[0]{download_url}),
    $packages[0]{versions}[0]{download_url}, 'keeps a Thunderstore HTTPS address');

my $data = main::private_folder("$home/data");
my $fixture_mods = "$root/mods-fixture";
make_folder($fixture_mods);
my $state = main::new_state(root => $fixture_mods, data_root => $data, cache_root => "$home/cache");
unlink "$home/curl-log" if -e "$home/curl-log";
my $plan = main::plan_install_mods(mod => 'A-Top', packages => \@packages, mods => {}, records => {});
is_deeply([map { $_->{mod} } @{ $plan->{steps} }], ['B-Need', 'A-Top'], 'the plan includes the needed mod');
ok(eval { main::install_downloaded_packages(state => $state, plan => $plan, fixture => "$home/fixture"); 1 },
    'a local fixture installs the mod and the mod it needs') or diag($@);
ok(-f "$fixture_mods/plugins/B-Need/main.lua", '...including the needed mod');
ok(-f "$fixture_mods/plugins/A-Top/main.lua", '...and the selected mod');
ok(!-e "$home/curl-log", 'the local fixture does not start a download');

# ---- Records of installed mods (REC-01) ----
my $records = main::open_safe_records($data);
is($records->{'A-Top'}{source}, 'thunderstore', 'the app records where an installed mod came from');
is_deeply([@{ $records->{'A-Top'} }{qw(version confirmed manifest chosen)}], ['1.0.0', 1, '1.0.0', 1],
    '...its version, confirmed, and that the user chose it');
is($records->{'B-Need'}{chosen}, 0, '...and a needed mod is not chosen');
is_deeply($records->{'A-Top'}{needs}, ['B-Need-1.0.0'], '...with what it needs');
is($records->{'A-Top'}{package}{version_number}, '1.0.0', '...and the package manifest');
ok($records->{'A-Top'}{files}{'plugins/main.lua'}{sha256}, '...and a checksum for each file');
ok(!exists $records->{'A-Top'}{found}, '...and nothing is found outside the app');
main::check_mods($state);
is_deeply([main::record_version($state->{records}{'A-Top'})], ['1.0.0', 1], 'the next check confirms the version');
is(main::update_status($state->{records}{'A-Top'}, '1.0.0'), 'current', '...so the mod is current');

my $net_mods = "$root/mods-net";
make_folder($net_mods);
# A new cache, so the zips from the fixture are not used again.
my $net = main::new_state(root => $net_mods, data_root => $data, cache_root => "$home/cache-net");
unlink "$home/curl-log" if -e "$home/curl-log";
ok(eval { main::install_downloaded_packages(state => $net, plan => $plan); 1 },
    'with no fixture, the app downloads from the Thunderstore address') or diag($@);
my $log = read_file("$home/curl-log");
like($log, qr{https://thunderstore\.io/package/download/B/Need/1\.0\.0/}, '...and asks for the needed mod');
like($log, qr{https://thunderstore\.io/package/download/A/Top/1\.0\.0/}, '...and asks for the selected mod');
is(read_file("$net_mods/plugins/A-Top/main.lua"), "-- A-Top 1.0.0\n", '...then installs the checked zip');
is(read_file("$home/cache-net/packages/A-Top-1.0.0.zip"), $top_zip, '...and keeps a copy of the zip in the cache');

# ---- One cache for all profiles: each install gets its own copy ----
my $again_mods = "$root/mods-again";
make_folder($again_mods);
my $again = main::new_state(root => $again_mods, data_root => $data, cache_root => "$home/cache-net");
unlink "$home/curl-log";
ok(eval { main::install_downloaded_packages(state => $again, plan => $plan); 1 }, 'a second install uses the saved zips') or diag($@);
ok(!-e "$home/curl-log", '...and does not download them again');
is(read_file("$again_mods/plugins/A-Top/main.lua"), "-- A-Top 1.0.0\n", '...and installs the same files');
isnt((stat "$again_mods/plugins/A-Top/main.lua")[1], (stat "$net_mods/plugins/A-Top/main.lua")[1], '...as a separate copy, not a link');
ok(!-l "$again_mods/plugins/A-Top" && !-l "$again_mods/plugins/A-Top/main.lua", '...with no links');

write_file("$home/cache-net/packages/A-Top-1.0.0.zip", 'x' x length $top_zip);
my $damaged_mods = "$root/mods-damaged";
make_folder($damaged_mods);
my $damaged = main::new_state(root => $damaged_mods, data_root => $data, cache_root => "$home/cache-net");
ok(eval { main::install_downloaded_packages(state => $damaged, plan => $plan); 1 }, 'a damaged saved zip does not stop an install') or diag($@);
like(read_file("$home/curl-log"), qr{/A/Top/1\.0\.0/}, '...because the app downloads it again');
is(read_file("$damaged_mods/plugins/A-Top/main.lua"), "-- A-Top 1.0.0\n", '...and installs the good zip');
is(read_file("$home/cache-net/packages/A-Top-1.0.0.zip"), $top_zip, '...and keeps the good zip in place of the damaged one');

my $bad = {
    steps => [{
        mod => 'A-Top', action => 'install', version => '1.0.0',
        zip_size => length($top_zip), download_url => 'https://example.com/A-Top-1.0.0.zip', label => 'A Top',
    }],
};
my $bad_mods = "$root/mods-bad";
make_folder($bad_mods);
my $bad_state = main::new_state(root => $bad_mods, data_root => $data, cache_root => "$home/cache-bad");
my $before = read_file("$home/curl-log");
ok(!eval { main::install_downloaded_packages(state => $bad_state, plan => $bad); 1 },
    'a non-Thunderstore address stops the install');
is(read_file("$home/curl-log"), $before, '...before any download starts');
ok(!-e "$bad_mods/plugins/A-Top", '...and no mod folder is made');

# The screen path uses the same download. Install is selected first, and Confirm runs it.
my $ui_mods = "$root/mods-ui";
make_folder($ui_mods);
my $ui = main::new_state(root => $ui_mods, data_root => $data, cache_root => "$home/cache");
$ui->{all} = main::prepare_rows(\@packages);
$ui->{mods} = {};
$ui->{records} = {};
main::ask_to_install_mod($ui, 'B-Need');
is($ui->{dialog}{choice}, 'confirm', 'Install is selected first');
$ui->{deliberate} = 1;
main::handle_action($ui, 'enter', 20);
ok(!$ui->{dialog}, 'Confirm starts the download');
my $end = time + 20;
until (!@{ $ui->{tasks} }) {
    last if time > $end;
    main::check_tasks($ui->{tasks});
    select undef, undef, undef, 0.05;
}
ok(!@{ $ui->{tasks} }, 'the download task ends');
ok(-f "$ui_mods/plugins/B-Need/main.lua", '...and the mod is on disk');

# An update can also save the old zip. That zip is not installed.
main::check_mods($state);
my $newer = one_package('B-Need', '2.0.0', $next_zip);
push @{ $newer->{versions} }, {
    version_number => '1.0.0', description => 'old', downloads => 1, dependencies => [],
    file_size => length($need_zip),
    download_url => 'https://thunderstore.io/package/download/B/Need/1.0.0/',
};
my $update = main::plan_update_mod(
    mod => 'B-Need', packages => [$newer], mods => $state->{mods}, records => $state->{records}, download_old => 1,
);
ok($update->{download_old}, 'the old version can be downloaded for comparison');
ok(eval { main::install_downloaded_packages(state => $state, plan => $update, fixture => "$home/fixture"); 1 },
    'an update uses the same download path') or diag($@);
is(read_file("$fixture_mods/plugins/B-Need/main.lua"), "-- B-Need 2.0.0\n", '...and installs the new version');
ok(-f "$data/comparisons/B-Need-1.0.0.zip", '...and saves the old zip');
is(-s "$data/comparisons/B-Need-1.0.0.zip", length($need_zip), '...with the listed size');
is(read_file("$fixture_mods/plugins/B-Need/main.lua"), "-- B-Need 2.0.0\n", 'the old zip is not installed');
main::check_mods($state);
is_deeply([main::record_version($state->{records}{'B-Need'})], ['2.0.0', 1], 'an update records the new version');
is($state->{records}{'B-Need'}{chosen}, 0, '...and keeps a needed mod not chosen');
ok(!$state->{records}{'B-Need'}{found}, '...and it is not an outside change');

# ---- A version that the user installs by hand, such as a beta from GitHub ----
write_file("$fixture_mods/plugins/B-Need/manifest.json", '{"name":"Need","version_number":"2.1.0-beta.1","dependencies":[]}');
write_file("$fixture_mods/plugins/B-Need/main.lua", "-- B-Need beta\n");
main::check_mods($state);
my $by_hand = $state->{records}{'B-Need'};
is_deeply($by_hand->{found}, { manifest => '2.1.0-beta.1', mod_id => 'B-Need' }, 'a version from outside the app is found');
is_deeply([main::record_version($by_hand)], ['2.1.0-beta.1', 0], '...and shown, but not confirmed');
is($by_hand->{source}, 'thunderstore', '...and the record of the app install stays');
is(main::update_status($by_hand, '2.0.0'), main::phrase('update_status.not_confirmed'), '...and an older Thunderstore version is not offered');
is(main::update_status($by_hand, '2.2.0'), 'maybe', '...but a newer one is');
my $compare = main::compare_files($by_hand, main::hash_files({ main::mod_paths($fixture_mods, 'B-Need', 'on') }));
ok(!$compare->{packaged}, '...and before a change, the app does not treat its files as package files');

done_testing();
