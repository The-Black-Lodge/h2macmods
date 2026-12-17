# Mods from other sources in dev mode (MOD-12). The tests use a temporary folder and local zip files. They do not
# use the game, Steam, or the internet.
use strict;
use warnings;
use Test::More;
use Compress::Raw::Zlib ();
use SafeTest qw(setup load_app make_command read_file write_file make_folder package_data);

my $root = setup();
my $home = "$root/home";
# The stand-in for curl logs its arguments and its input. It sends the file in ~/web that has the name of the
# address, with each character that is not a letter or a number changed to _.
load_app(
    pgrep => make_command('pgrep', 'exit 1;'),
    curl  => make_command('curl', <<'CODE'),
my $input = '';
if (grep { $_ eq '--config' } @ARGV) { local $/; $input = <STDIN> // '' }
open my $log, '>>', "$ENV{HOME}/curl-log" or exit 22;
print {$log} join("\t", @ARGV), "\tINPUT:", $input =~ s/\n/\\n/gr, "\n";
close $log;
(my $key = $ARGV[-1]) =~ s/[^A-Za-z0-9]/_/g;
open my $in, '<:raw', "$ENV{HOME}/web/$key" or exit 22;
binmode STDOUT;
local $/;
print scalar <$in>;
exit 0;
CODE
);
sub web { my ($url, $bytes) = @_; (my $key = $url) =~ s/[^A-Za-z0-9]/_/g; write_file("$ENV{HOME}/web/$key", $bytes) }
sub curl_log { return -e "$ENV{HOME}/curl-log" ? read_file("$ENV{HOME}/curl-log") : '' }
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
        my ($deflate) = Compress::Raw::Zlib::Deflate->new(-WindowBits => -Compress::Raw::Zlib::MAX_WBITS(), -AppendOutput => 1);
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

# The bytes of a package. %options can give a different manifest name or version, and what it needs.
sub package_zip {
    my ($mod, $version, %options) = @_;
    my (undef, $name) = split /-/, $mod, 2;
    my $deps = join ',', map { qq{"$_"} } @{ $options{needs} || [] };
    my $manifest = sprintf '{"name":"%s","version_number":"%s","dependencies":[%s]}',
        $options{name} // $name, $options{version} // $version, $deps;
    return make_zip([
        { name => 'manifest.json', data => $manifest },
        { name => 'plugins/main.lua', data => $options{lua} // "-- $mod $version\n" },
    ]);
}
sub wrap_zip { my (@entries) = @_; return make_zip([map { { name => $_->[0], data => $_->[1] } } @entries]) }

my $data = main::private_folder("$home/data");
my $cache = "$home/cache";
sub folder { return main::new_download_folder($data) }
# Checks a file in a new download folder. Without $keep, the folder is removed after the check.
sub check_file {
    my ($path, $keep) = @_;
    my $folder = folder();
    my $info = eval { main::check_source_file(path => $path, folder => $folder) };
    my $error = $@;
    main::remove_download_folder($data, $folder) unless $info && $keep;
    return $info // $error;
}
sub downloads { opendir my $folder, "$data/downloads" or return (); return sort grep { !/\A\.\.?\z/ } readdir $folder }

# ---- The text in the box ----
my $files = "$home/My Downloads";
make_folder($files);
write_file("$files/A-Top-1.0.0.zip", package_zip('A-Top', '1.0.0'));
my $path = "$files/A-Top-1.0.0.zip";
sub source_path { my $source = eval { main::read_source_text($_[0], $home) }; return $source ? $source->{path} : "error: $@" }
is(source_path('/x/../nothing'), "error: There is no file at /x/../nothing.\n", 'a path to nothing gives the reason');
is(source_path("$home/My\\ Downloads/A-Top-1.0.0.zip"), $path, 'a dropped path with a backslash before a space is the file');
is(source_path("$path\n"), $path, 'a new line at the end is removed');
is(source_path("  '$path'  "), $path, 'quotes and spaces around the path are removed');
is(source_path(qq{"$path"}), $path, 'double quotes are removed too');
is(source_path('~/My Downloads/A-Top-1.0.0.zip'), $path, 'a typed path can start with ~/, and spaces need no backslashes');
is(source_path('~/My\\ Downloads/A-Top-1.0.0.zip'), $path, '...and a copied path with backslashes also operates');
write_file("$home/odd\\name.zip", 'x');
is(source_path("$home/odd\\name.zip"), "$home/odd\\name.zip", 'a backslash stays if the text is already the path of a file');
like(source_path('My Downloads/A-Top-1.0.0.zip'), qr{\Aerror: A path must start with / or ~/}, 'a relative path is refused');
like(source_path('   '), qr/\Aerror: Give the path of a zip file/, 'an empty box gives the reason');

sub path_error { return eval { main::check_source_path($_[0]); 1 } ? '' : $@ }
like(path_error($files), qr/is a folder\. Give the path of a zip file\. To use a mod folder in dev mode, add it to Include folders\./,
    'a folder is refused, and the message tells about Include folders');
write_file("$files/A-Top-1.0.0/manifest.json", '{}');
like(path_error("$files/A-Top-1.0.0"), qr/probably an unzipped package\. Give the path of the zip file that you downloaded\./,
    'a folder with a manifest is probably an unzipped package');
symlink $path, "$files/link.zip" or die $!;
like(path_error("$files/link.zip"), qr/is a link\./, 'a link is refused');
like(check_file("$files/link.zip"), qr/is a link\./, '...also when the check starts with it');

# ---- Names, the manifest, and the wrapper ----
sub put { my ($name, $bytes) = @_; write_file("$files/$name", $bytes); return "$files/$name" }
my $info = check_file($path, 1);
is_deeply([@$info{qw(mod version source)}], ['A-Top', '1.0.0', 'file'], 'a package file gives the mod and the version from its name');
is($info->{from}{file}, 'A-Top-1.0.0.zip', '...and the file name');
like($info->{from}{sha256}, qr/\A[0-9a-f]{64}\z/, '...and the SHA-256 of the package');
ok(!exists $info->{from}{inner}, '...and no inner name, because it is not a wrapper');
ok(index($info->{zip}, "$data/downloads/") == 0, '...and the zip is a copy in a download folder');
ok(!-e "$cache", '...and the package cache is not used');
main::remove_download_folder($data, File::Basename::dirname($info->{zip}));

like(check_file(put('Top-1.0.0.zip', package_zip('A-Top', '1.0.0'))), qr/Top-1\.0\.0\.zip is not a Thunderstore package/, 'a name without a namespace is refused');
like(check_file(put('A-Top.zip', package_zip('A-Top', '1.0.0'))), qr/is not a Thunderstore package/, 'a name without a version is refused');
like(check_file(put('A-Top-1.0.0.tar', package_zip('A-Top', '1.0.0'))), qr/is not a Thunderstore package/, 'a name that does not end with .zip is refused');
like(check_file(put('A-Top-1.0.0 copy.zip', package_zip('A-Top', '1.0.0'))), qr/is not a Thunderstore package/, 'a name with other text is refused');
like(check_file(put('A-Top-2.0.0.zip', package_zip('A-Top', '1.0.0'))), qr/The manifest of the package gives Top 1\.0\.0, but the file name gives A-Top-2\.0\.0\.zip/,
    'a manifest with a different version is refused');
like(check_file(put('A-Other-1.0.0.zip', package_zip('A-Top', '1.0.0'))), qr/gives Top 1\.0\.0, but the file name gives A-Other-1\.0\.0\.zip/,
    'a manifest with a different name is refused');
is(check_file(put('A-Top-1.0.0 2.zip', package_zip('A-Top', '1.0.0')))->{mod}, 'A-Top', 'a name with " 2" from macOS is accepted');
is(check_file(put('A-Top-1.0.0 (1).zip', package_zip('A-Top', '1.0.0')))->{version}, '1.0.0', 'a name with " (1)" from a browser is accepted');
like(check_file(put('A-Top-1.0.0 (1) 2.zip', package_zip('A-Top', '1.0.0'))), qr/is not a Thunderstore package/, 'only one number is removed');
like(check_file(put('A-Top-1.0.0.zip.zip', 'not a zip')), qr/damaged or not safe/, 'a file that is not a zip is refused');

my $package = package_zip('A-Top', '1.0.0');
$info = check_file(put('A-Top-1.0.0 (2).zip', wrap_zip(['A-Top-1.0.0.zip', $package])), 1);
is_deeply([@$info{qw(mod version)}], ['A-Top', '1.0.0'], 'a wrapper with a browser name gives the package in it');
is($info->{from}{file}, 'A-Top-1.0.0 (2).zip', '...and the record has the name of the file');
is($info->{from}{inner}, 'A-Top-1.0.0.zip', '...and the name of the package in it');
is($info->{from}{sha256}, Digest::SHA::sha256_hex($package), '...and the SHA-256 of the package, not of the wrapper');
is(read_file($info->{zip}), $package, '...and the zip to install is the package');
main::remove_download_folder($data, File::Basename::dirname($info->{zip}));
like(check_file(put('Artifact.zip', wrap_zip(['A-Top-1.0.0.zip', $package], ['README.txt', 'x']))), qr/Artifact\.zip is not a Thunderstore package/,
    'a zip with two entries is not a wrapper');
like(check_file(put('B-Two-1.0.0.zip', wrap_zip(['B-Two-1.0.0.zip', wrap_zip(['A-Top-1.0.0.zip', $package])]))), qr/more than one zip/,
    'a wrapper in a wrapper is refused');
like(check_file(put('Odd.zip', wrap_zip(['A-Top-2.0.0.zip', $package]))), qr/The manifest of the package gives Top 1\.0\.0, but the file name gives A-Top-2\.0\.0\.zip/,
    'the name of the package in a wrapper must agree with its manifest');
{
    my $bytes = wrap_zip(['A-Top-1.0.0.zip', $package]);
    my $at = index $bytes, "PK\3\4", 4;    # the data of the inner zip starts with its own header
    substr($bytes, $at + 10, 1) ^= "\x01";
    like(check_file(put('Damaged.zip', $bytes)), qr/damaged/, 'a damaged inner zip is refused');
    my $folder = folder();
    main::copy_private_bytes(put('Large.zip', wrap_zip(['A-Top-1.0.0.zip', $package])), "$folder/source.zip");
    local $main::SOURCE_MAX = length($package) - 1;
    ok(!eval { main::unwrap_package("$folder/source.zip", 'Large.zip', $folder) }, 'an inner zip that is too large is refused');
    like($@, qr/The package in the zip file is too large/, '...with the reason');
    ok(!-e "$folder/package.zip", '...before it is read');
    main::remove_download_folder($data, $folder);
    $main::SOURCE_MAX = 10;
    like(check_file($path), qr/The zip file is too large/, 'a file that is too large is refused');
}
is_deeply([downloads()], [], 'the checks left no download folder');

# ---- Plan and install ----
my $mods = "$root/mods";
my $fixture = "$home/fixture";
write_file("$fixture/B-Need-1.0.0.zip", package_zip('B-Need', '1.0.0'));
write_file("$fixture/A-Top-1.0.0.zip", package_zip('A-Top', '1.0.0', lua => "-- Thunderstore A-Top 1.0.0\n"));
sub one_package {
    my ($mod, $version, @deps) = @_;
    my $package = package_data($mod, version => $version);
    $package->{versions}[0]{dependencies} = \@deps;
    $package->{versions}[0]{file_size} = -s "$fixture/$mod-$version.zip";
    my ($owner, $name) = split /-/, $mod, 2;
    $package->{versions}[0]{download_url} = "https://thunderstore.io/package/download/$owner/$name/$version/";
    return $package;
}
my @packages = (one_package('B-Need', '1.0.0'), one_package('A-Top', '1.0.0'));
my $state = main::new_state(root => $mods, data_root => $data, cache_root => $cache, package_fixture => $fixture);
$state->{all} = main::prepare_rows(\@packages);
$state->{libraries} = { state => 'installed' };
main::check_mods($state);

sub new_info {
    my ($name, $bytes) = @_;
    return check_file(put($name, $bytes), 1);
}
sub install {
    my ($plan) = @_;
    my $ok = eval { main::install_downloaded_packages(state => $state, plan => $plan); 1 };
    my $error = $@;
    main::check_mods($state);
    return $ok ? '' : $error;
}

$info = new_info('C-Beta-0.1.0.zip', package_zip('C-Beta', '0.1.0', needs => ['B-Need-1.0.0', 'Z-Gone-1.0.0', 'Hell2Modding-Hell2Modding-1.0.0']));
my $plan = main::source_install_plan($state, $info);
is_deeply([map { "$_->{mod} $_->{action} $_->{version}" } @{ $plan->{steps} }], ['B-Need install 1.0.0', 'C-Beta install 0.1.0'],
    'the plan installs the needed mods from Thunderstore, then the mod');
is_deeply($plan->{missing}, ['Z-Gone'], '...and names a needed mod that is not on Thunderstore');
ok(!$plan->{replace} && !@{ $plan->{warnings} }, '...and a new install has no warning');
ok(!$plan->{loader}, '...and Hell2Pomegranate is installed, so it is not in the plan');
is(install($plan), '', 'the install operates') or diag(install($plan));
is(read_file("$mods/plugins/C-Beta/main.lua"), "-- C-Beta 0.1.0\n", '...and the mod is in place');
is(read_file("$mods/plugins/B-Need/main.lua"), "-- B-Need 1.0.0\n", '...and the needed mod from Thunderstore');
my $record = $state->{records}{'C-Beta'};
is_deeply([@$record{qw(source version confirmed chosen)}], ['file', '0.1.0', 1, 1], 'the record has the source, the version, and that the user chose it');
is_deeply($record->{from}, { file => 'C-Beta-0.1.0.zip', sha256 => $info->{from}{sha256} }, '...and the file name and the SHA-256');
ok($record->{files}{'plugins/main.lua'}{sha256}, '...and the files');
is($state->{records}{'B-Need'}{source}, 'thunderstore', '...and the needed mod is from Thunderstore');
ok(!-e "$cache/packages/C-Beta-0.1.0.zip", 'the zip from a different source is not put in the package cache');
ok(main::compare_files($record, main::hash_files({ main::mod_paths($mods, 'C-Beta', 'on') }))->{packaged},
    'the record lists the files of the package, as for a Thunderstore mod');
is_deeply(main::mod_needs($mods, 'C-Beta', 'on', $record), { 'B-Need' => '1.0.0', 'Z-Gone' => '1.0.0' }, '...and what it needs');

# A version on Thunderstore with the same number does not change the compatibility or the update status.
my ($row) = grep { $_->{package}{full_name} eq 'A-Top' } @{ $state->{all} };
$info = new_info('A-Top-1.0.0.zip', package_zip('A-Top', '1.0.0', lua => "-- GitHub A-Top 1.0.0\n"));
is(install(main::source_install_plan($state, $info)), '', 'a mod that is also on Thunderstore can come from a file');
main::set_status($row, $state->{mods}{'A-Top'});
$state->{info}{compatibility}{data} = { 'A-Top' => [] };
my $compatibility_calls = 0;
{
    no warnings qw(redefine once);
    my $real = \&main::compatibility_status;
    *main::compatibility_status = sub { $compatibility_calls++; return { status => 'Works' } };
    main::set_compatibility($state, $row);
    *main::compatibility_status = $real;
}
is($compatibility_calls, 0, 'the compatibility list is not used for a mod from a different source');
ok(!$row->{compat_result} && $row->{compat} eq '', '...so it is Not tested, also with the same version');
is(main::update_status($state->{records}{'A-Top'}, '1.0.0'), 'current', 'the same version on Thunderstore is not an update');
is(main::update_status($state->{records}{'A-Top'}, '1.1.0'), 'update', '...and a newer version on Thunderstore is');
my $card = main::mod_card_plan($state, 'A-Top');
is($card->{source}, 'Source: the file A-Top-1.0.0.zip', 'the mod card shows the source');
ok(!$card->{update}, '...and no Update button for the same version');
like(join("\n", @{ main::mod_card_question($state, $card)->{text} }),
    qr/Source: the file A-Top-1\.0\.0\.zip\nThe compatibility list does not apply to a mod from a different source, so its Mac compatibility is Not tested\.\nMac compatibility: Not tested\./,
    '...and that the compatibility list does not apply');

# A replacement of a Thunderstore mod, and an older version, with warnings and the COPY rules.
write_file("$mods/plugins/B-Need/main.lua", "-- changed by the user\n");
$info = new_info('B-Need-0.9.0.zip', package_zip('B-Need', '0.9.0'));
$plan = main::source_install_plan($state, $info);
ok($plan->{replace}, 'an installed mod is replaced');
is_deeply([map { "$_->{mod} $_->{action} $_->{version}" } @{ $plan->{steps} }], ['B-Need update 0.9.0'], '...with an update step');
is_deeply($plan->{warnings}, ['0.9.0 is older than the installed version 1.0.0.',
    'The installed version is from Thunderstore. This replaces it with a version from a different source.'],
    '...and warnings for an older version and a Thunderstore version');
$state->{deliberate} = 1;
my @installs;
{
    no warnings qw(redefine once);
    my $real = \&main::run_install_mod;
    *main::run_install_mod = sub { push @installs, $_[1]; $_[2]->() };
    my $finished = 0;
    main::ask_to_install_from_source($state, $info, sub { $finished++ });
    is($state->{dialog}{choice}, 'cancel', 'the question has Cancel selected');
    my $text = join "\n", @{ $state->{dialog}{text} };
    like($text, qr/\ASource: the file B-Need-0\.9\.0\.zip\nThis will install or change:\n- B-Need: update 0\.9\.0\nThis replaces the installed version 1\.0\.0\.\nThe mod stays enabled\./,
        '...and shows the source, the change, and the version that it replaces');
    like($text, qr/Warnings:\n- 0\.9\.0 is older than the installed version 1\.0\.0\.\n- The installed version is from Thunderstore/, '...and the warnings');
    unlike($text, qr/Total download size/, '...and no download size, because nothing comes from Thunderstore');
    main::cancel_dialog($state);
    is($finished, 1, 'Cancel removes the download folder');
    main::ask_to_install_from_source($state, $info, sub { $finished++ });
    main::use_dialog_button($state, 'confirm');
    is(scalar @installs, 1, 'Install runs the install');
    is($finished, 2, '...and then removes the download folder');
    *main::run_install_mod = $real;
}
is(install($plan), '', 'the older version replaces the installed version');
is(read_file("$mods/plugins/B-Need/main.lua"), "-- B-Need 0.9.0\n", '...and its files are in place');
ok(-d "$data/mod-copies/B-Need", '...and the changed file was saved first, by the COPY rules');
is_deeply([@{ $state->{records}{'B-Need'} }{qw(source version)}], ['file', '0.9.0'], '...and the record has the new source');

# A disabled mod stays disabled.
SafeTest::move_mod($mods, 'B-Need', 'off');
main::check_mods($state);
$info = new_info('B-Need-0.9.1.zip', package_zip('B-Need', '0.9.1'));
$plan = main::source_install_plan($state, $info);
ok(!$plan->{enabled}, 'a disabled mod is replaced as a disabled mod');
is_deeply($plan->{warnings}, [], '...and a newer version of a mod from a file has no warning');
is(install($plan), '', '...and the install operates');
is(read_file("$mods/disabled/plugins/B-Need/main.lua"), "-- B-Need 0.9.1\n", '...and the new files are in the disabled folder');
is($state->{mods}{'B-Need'}, 'off', '...and the mod stays disabled');

# The zip must be the one that the check accepted.
$info = new_info('D-New-1.0.0.zip', package_zip('D-New', '1.0.0'));
$plan = main::source_install_plan($state, $info);
write_file($info->{zip}, package_zip('D-New', '1.0.0', lua => "-- other\n"));
like(install($plan), qr/The package changed after the check/, 'a zip that changed after the check is not installed');
ok(!-e "$mods/plugins/D-New", '...and no mod folder is made');

# Other problems stop the plan.
$info = new_info('Hell2Modding-Hell2Modding-1.0.0.zip', package_zip('Hell2Modding-Hell2Modding', '1.0.0'));
ok(!eval { main::source_install_plan($state, $info) }, 'Hell2Modding cannot come from a file');
write_file("$home/game-open", '');
ok(!eval { main::source_install_plan($state, $info) } && $@ =~ /Close Hades II/, 'the game must be closed');
unlink "$home/game-open";
opendir my $saved, "$cache/packages" or die $!;
is_deeply([sort grep { !/\A\.\.?\z/ } readdir $saved], ['B-Need-1.0.0.zip'], 'only the zip from Thunderstore is in the package cache');

# ---- Developer options ----
$state->{dialog} = undef;
$state->{profile} = { dev_mode => 0 };
my ($developer) = main::developer_items($state);
ok(!$developer->{run}, 'with dev mode off, Developer options cannot open, so the action is not shown');
$state->{profile} = { dev_mode => 1, current => 'default', profiles => { order => ['default'] } };
($developer) = main::developer_items($state);
$developer->{run}->();
my ($button) = grep { $_->{id} eq 'source' } main::dialog_buttons($state->{dialog});
is($button->{label}, 'Install a mod from a file or address', 'with dev mode on, Developer options has the action');
sub finish {
    my $end = Time::HiRes::time() + 15;
    while (@{ $state->{tasks} } && Time::HiRes::time() < $end) { main::check_tasks($state->{tasks}); Time::HiRes::sleep(0.01) }
}
$button->{run}->();
is($state->{dialog}{title}, 'Install a mod from a file or address', 'the action opens a box');
ok($state->{field} && $state->{field}{in_dialog}, '...and the user can type in it');
main::handle_field($state, \"$home/My\\ Downloads/E-Drop-1.0.0.zip\n");
ok($state->{field}, 'a dropped path never counts as Enter');
write_file("$files/E-Drop-1.0.0.zip", package_zip('E-Drop', '1.0.0'));
my @before = downloads();
main::handle_field($state, "\r");
finish();
is($state->{dialog}{title}, 'Install E-Drop?', 'Enter checks the file and asks once');
like(join("\n", @{ $state->{dialog}{text} }), qr/\ASource: the file E-Drop-1\.0\.0\.zip\n/, '...with the source');
main::cancel_dialog($state);
is_deeply([downloads()], \@before, '...and Cancel removes the download folder');

$state->{dialog} = undef;
$button->{run}->();
main::handle_field($state, $_) for split //, "~/My Downloads";
main::handle_field($state, "\r");
finish();
like(join("\n", @{ $state->{dialog}{text} }), qr/is a folder\./, 'a problem shows a message');
ok(!$state->{field}, '...and the box is not open under it');
main::cancel_dialog($state);
is($state->{dialog}{title}, 'Install a mod from a file or address', 'after OK, the box comes back');
is($state->{field}{text}, '~/My Downloads', '...with the same text');

# ---- A GitHub release (#135) ----
sub address { my $source = eval { main::read_source_text($_[0], $home) }; return $source || "error: $@" }
my $release = address('https://github.com/Some-One/My.Mod_2/releases/tag/v1.0.0-beta+1');
is_deeply($release, { kind => 'github_release', owner => 'Some-One', repo => 'My.Mod_2', tag => 'v1.0.0-beta+1',
    address => 'https://github.com/Some-One/My.Mod_2/releases/tag/v1.0.0-beta+1' }, 'a release address gives each part');
is(address(" https://github.com/o/r/releases/tag/v1\n")->{tag}, 'v1', '...also with spaces and a new line around it');
for my $bad (
    'http://github.com/o/r/releases/tag/v1', 'https://example.com/o/r/releases/tag/v1', 'https://www.github.com/o/r/releases/tag/v1',
    'https://github.com/o/r/releases/download/v1/A-B-1.0.0.zip', 'https://github.com/o/r/releases/tag/v1/extra',
    'https://github.com/o/r/releases/tag/v1?x=1', 'https://github.com/o/r/releases/tag/', 'https://github.com/o/r/releases',
    'https://github.com/o/../releases/tag/v1', 'https://github.com/-o/r/releases/tag/v1', 'https://github.com/o/r/releases/tag/v1#x',
    'https://github.com/o/r r/releases/tag/v1', 'https://github.com/o/r/releases/tag/.v1', 'https://github.com:8443/o/r/releases/tag/v1',
) {
    like(address($bad), qr/\Aerror: The address is not correct/, "the address is refused: $bad");
}

my $api = 'https://api.github.com/repos/o/r/releases/tags/v1';
my $one = package_zip('G-Rel', '2.0.0-beta.1', needs => ['B-Need-1.0.0']);
my $asset = 'https://github.com/o/r/releases/download/v1/G-Rel-2.0.0-beta.1.zip';
sub asset_json { my (@assets) = @_; return JSON::PP->new->canonical->encode({ tag_name => 'v1', assets => \@assets }) }
my $source = address('https://github.com/o/r/releases/tag/v1');
web($api, asset_json());
like(eval { main::source_choices($source) } // $@, qr/The release has no Thunderstore package/, 'a release with no asset is refused');
web($api, asset_json(
    { name => 'notes.txt', browser_download_url => 'https://github.com/o/r/releases/download/v1/notes.txt', size => 5 },
    { name => 'G-Rel-2.0.0-beta.1.zip', browser_download_url => 'https://example.com/G-Rel-2.0.0-beta.1.zip', size => length $one },
    { name => 'G-Rel-2.0.0-beta.1.zip', browser_download_url => $asset, size => 'x' },
));
like(eval { main::source_choices($source) } // $@, qr/no Thunderstore package/, '...and so is a release with only assets that cannot be used');
like(curl_log(), qr{-H\tAccept: application/vnd\.github\+json\t.*--url\t\Q$api\E\tINPUT:\n}, 'the release comes from the GitHub API, with no token');
web($api, asset_json({ name => 'G-Rel-2.0.0-beta.1.zip', browser_download_url => $asset, size => length $one,
    digest => 'sha256:' . uc Digest::SHA::sha256_hex($one) }));
my $items = main::source_choices($source);
is_deeply($items, [{ name => 'G-Rel-2.0.0-beta.1.zip', url => $asset, size => length $one, digest => Digest::SHA::sha256_hex($one) }],
    'a release with one package gives it, with its size and digest');
web($asset, $one);
@before = downloads();
sub download {
    my ($item, $keep) = @_;
    my $folder = folder();
    my $info = eval { main::check_source_download(source => $source, item => $item, folder => $folder) };
    my $error = $@;
    main::remove_download_folder($data, $folder) unless $info && $keep;
    return $info // $error;
}
like(download({ %{ $items->[0] }, digest => '0' x 64 }), qr/The SHA-256 of the download does not agree with GitHub/, 'a digest that does not agree stops the install');
like(download({ %{ $items->[0] }, size => 1 + length $one }), qr/The file is not complete/, 'a size that does not agree stops the install');
like(download({ %{ $items->[0] }, size => length($one) - 1 }), qr/The file is too large/, '...also when the file is larger');
is_deeply([downloads()], \@before, '...and the download folders are removed');
$info = download({ %{ $items->[0] }, digest => undef }, 1);
is($info->{mod}, 'G-Rel', 'without a digest, the size and the package checks are enough');
main::remove_download_folder($data, File::Basename::dirname($info->{zip}));
$info = download($items->[0], 1);
is_deeply($info->{from}, { address => 'https://github.com/o/r/releases/tag/v1', asset => 'G-Rel-2.0.0-beta.1.zip', sha256 => Digest::SHA::sha256_hex($one) },
    'the download gives the release address, the asset, and the SHA-256');
is(install(main::source_install_plan($state, $info)), '', 'the mod from the release installs');
is_deeply([@{ $state->{records}{'G-Rel'} }{qw(source version)}], ['github_release', '2.0.0-beta.1'], '...and the record has the source and the version');
is_deeply($state->{records}{'G-Rel'}{from}, $info->{from}, '...and where it came from');
is(main::source_text('github_release', $info->{from}), 'Source: G-Rel-2.0.0-beta.1.zip from the GitHub release https://github.com/o/r/releases/tag/v1',
    '...and the mod card shows it');

web($api, asset_json(map { { name => $_, browser_download_url => "https://github.com/o/r/releases/download/v1/$_", size => 10 } }
    'Z-Two-1.0.0.zip', 'Y-One-1.0.0.zip', 'readme.md'));
is_deeply([map { $_->{name} } @{ main::source_choices($source) }], ['Y-One-1.0.0.zip', 'Z-Two-1.0.0.zip'], 'a release with more packages gives all of them');
$state->{dialog} = undef;
$button->{run}->();
main::handle_field($state, \'https://github.com/o/r/releases/tag/v1');
main::handle_field($state, "\r");
finish();
is($state->{dialog}{title}, 'Select a package', 'the user selects one of them');
is_deeply([ids()], ['item-0', 'item-1', 'cancel'], '...with a button for each, and Cancel');
sub ids { return map { $_->{id} } main::dialog_buttons($state->{dialog}) }
main::cancel_dialog($state);
is($state->{field}{text}, 'https://github.com/o/r/releases/tag/v1', 'Cancel goes back to the box, with the address');

# ---- A GitHub Actions artifact (#136) ----
my $run = address('https://github.com/o/r/actions/runs/123456');
is_deeply($run, { kind => 'github_artifact', owner => 'o', repo => 'r', run => '123456', address => 'https://github.com/o/r/actions/runs/123456' },
    'a run address gives each part');
for my $bad ('https://github.com/o/r/actions/runs/abc', 'https://github.com/o/r/actions/runs/1/job/2', 'https://github.com/o/r/actions/runs/',
    'https://github.com/o/r/actions/runs/0', 'https://github.com/o/r/actions/runs/12?pr=3', 'https://github.com/o/r/actions/runs/1/artifacts/2') {
    like(address($bad), qr/\Aerror: The address is not correct/, "the address is refused: $bad");
}

# The token goes only to api.github.com, and only on the input of curl.
my $TOKEN = 'gho_Test0123456789abcdefTOKEN';
sub fetch_error { my ($url, %options) = @_; return eval { main::fetch_text($url, what => 'x', max => 100, seconds => 5, %options); 1 } ? '' : $@ }
unlink "$home/curl-log";
like(fetch_error('https://example.com/x', token => $TOKEN), qr/A token can go only to api\.github\.com/, 'a token is never sent to a different host');
like(fetch_error('https://api.github.com.example.com/x', token => $TOKEN), qr/only to api\.github\.com/, '...also a host that starts with the same name');
like(fetch_error('https://api.github.com/x', token => 'bad"token'), qr/The token is not correct/, 'a token with other characters is refused');
like(fetch_error('https://api.github.com/x', headers => ["Authorization: Bearer $TOKEN"]), qr/A request header is not correct/,
    'a token cannot go in the headers, because they are curl arguments');
is(curl_log(), '', '...and none of these starts curl');
unlike(fetch_error('https://api.github.com/x', token => $TOKEN), qr/\Q$TOKEN\E/, 'an error does not show the token');
my ($args, $input) = split /\tINPUT:/, curl_log();
unlike($args, qr/\Q$TOKEN\E/, 'the token is not in the curl arguments');
like($args, qr/\t--config\t-\t/, '...because curl reads its header from its input');
unlike($args, qr/--location-trusted/, '...and curl does not send it after a redirect to a different host');
is($input, 'header = "Authorization: Bearer ' . $TOKEN . '"\n' . "\n", '...and the input has the header');

# gh is only in the two places, and it must be safe.
my $ghs = "$home/gh";
@main::GH_PATHS = ("$ghs/opt/bin/gh", "$ghs/local/bin/gh");
like(eval { main::github_token() } // $@, qr/Install the GitHub command gh, and then run gh auth login/, 'without gh, the user is told to install it');
write_file("$ghs/opt/bin/gh", "#!/usr/bin/perl\nexit 1;\n");
chmod 0755, "$ghs/opt/bin/gh";
like(eval { main::github_token() } // $@, qr/gh is not logged in to GitHub\. Run gh auth login/, 'gh that is not logged in gives the reason');
write_file("$ghs/local/Cellar/gh/bin/gh", "#!/usr/bin/perl\nprint qq{$TOKEN\\n};\n");
chmod 0755, "$ghs/local/Cellar/gh/bin/gh";
make_folder("$ghs/local/bin") unless -d "$ghs/local/bin";
symlink "$ghs/local/Cellar/gh/bin/gh", "$ghs/local/bin/gh" or die $!;
@main::GH_PATHS = ("$ghs/local/bin/gh");
is(main::github_token(), $TOKEN, 'a Homebrew link to gh in its Cellar is used');
chmod 0757, "$ghs/local/Cellar/gh/bin/gh";
like(eval { main::github_token() } // $@, qr/Install the GitHub command gh/, '...but not if other users can change it');
chmod 0755, "$ghs/local/Cellar/gh/bin/gh";
write_file("$home/elsewhere/gh", "#!/usr/bin/perl\nprint qq{$TOKEN\\n};\n");
chmod 0755, "$home/elsewhere/gh";
make_folder("$ghs/far") ; make_folder("$ghs/far/bin");
symlink "$home/elsewhere/gh", "$ghs/far/bin/gh" or die $!;
@main::GH_PATHS = ("$ghs/far/bin/gh");
like(eval { main::github_token() } // $@, qr/Install the GitHub command gh/, '...and not a link to a different folder');
{
    local $ENV{PATH} = "$home/elsewhere:$ENV{PATH}";
    @main::GH_PATHS = ("$ghs/none/bin/gh");
    like(eval { main::github_token() } // $@, qr/Install the GitHub command gh/, 'gh in PATH is not used');
}
@main::GH_PATHS = ("$ghs/local/bin/gh");

my $list = 'https://api.github.com/repos/o/r/actions/runs/123456/artifacts?per_page=100';
my $pkg = package_zip('H-Art', '0.0.1');
my $wrapped = wrap_zip(['H-Art-0.0.1.zip', $pkg]);
sub artifact { my (%a) = @_; return { name => 'H-Art-0.0.1.zip', expired => JSON::PP::false, size_in_bytes => length $wrapped,
    archive_download_url => 'https://api.github.com/repos/o/r/actions/artifacts/77/zip', %a } }
sub artifacts { web($list, JSON::PP->new->canonical->encode({ total_count => scalar @_, artifacts => [@_] })) }
artifacts();
like(eval { main::source_choices($run) } // $@, qr/The run has no Thunderstore package/, 'a run with no artifact is refused');
artifacts(artifact(expired => JSON::PP::true), artifact(name => 'logs'));
like(eval { main::source_choices($run) } // $@, qr/All the Thunderstore packages of this run are expired/, 'a run with only expired packages says so');
artifacts(artifact(archive_download_url => 'https://example.com/77/zip'), artifact(archive_download_url => 'https://api.github.com/repos/x/y/actions/artifacts/77/zip'));
like(eval { main::source_choices($run) } // $@, qr/no Thunderstore package/, 'an artifact with a download address on a different host or repository is not used');
unlink "$home/curl-log";
artifacts(artifact(digest => 'sha256:' . Digest::SHA::sha256_hex($wrapped)), artifact(name => 'H-Art-0.0.2.zip', expired => JSON::PP::true));
$items = main::source_choices($run);
is_deeply([map { $_->{name} } @$items], ['H-Art-0.0.1.zip'], 'only an artifact that is not expired is used');
is($items->[0]{max}, length $wrapped, '...with size_in_bytes as the limit');
($args) = split /\tINPUT:/, curl_log();
like($args, qr{--url\t\Q$list\E\z}, '...from the GitHub API');
like(curl_log(), qr/INPUT:header = "Authorization: Bearer \Q$TOKEN\E"/, '...with the token of gh');
artifacts(artifact(), artifact(name => 'H-Art-0.0.2.zip'));
is(scalar @{ main::source_choices($run) }, 2, 'a run with more packages gives all of them');

my $zip_url = 'https://api.github.com/repos/o/r/actions/artifacts/77/zip';
$source = $run;
@before = downloads();
web($zip_url, $wrapped);
$info = download($items->[0], 1);
is_deeply([@$info{qw(mod version source)}], ['H-Art', '0.0.1', 'github_artifact'], 'a downloaded artifact is a wrapper with the package in it');
is_deeply($info->{from}, { address => 'https://github.com/o/r/actions/runs/123456', artifact => 'H-Art-0.0.1.zip', inner => 'H-Art-0.0.1.zip',
    sha256 => Digest::SHA::sha256_hex($pkg) }, '...and the record has the run address, the artifact, and the SHA-256 of the package');
like(curl_log(), qr{--url\t\Q$zip_url\E\tINPUT:header = "Authorization: Bearer}, '...and the download uses the token too');
is(install(main::source_install_plan($state, $info)), '', 'the mod from the artifact installs');
is($state->{records}{'H-Art'}{source}, 'github_artifact', '...with the source in the record');
main::remove_download_folder($data, File::Basename::dirname($info->{zip}));
is(main::source_text('github_artifact', $state->{records}{'H-Art'}{from}), 'Source: the GitHub artifact H-Art-0.0.1.zip from https://github.com/o/r/actions/runs/123456',
    '...and the mod card shows it');
web($zip_url, $pkg);
$info = download({ %{ $items->[0] }, max => length $pkg, digest => undef });
is($info->{mod}, 'H-Art', 'a download that is the package itself is accepted too (archive: false)');
web($zip_url, wrap_zip(['H-Art-0.0.3.zip', package_zip('H-Art', '0.0.3')]));
like(download({ %{ $items->[0] }, digest => undef, max => 10_000 }), qr/The package H-Art-0\.0\.3\.zip does not agree with the artifact name H-Art-0\.0\.1\.zip/,
    'a package name that does not agree with the artifact name is refused');
web($zip_url, $wrapped);
like(download({ %{ $items->[0] }, digest => '1' x 64 }), qr/The SHA-256 of the download does not agree with GitHub/, 'a digest that does not agree is refused');
like(download({ %{ $items->[0] }, max => length($wrapped) - 1 }), qr/The file is too large/, 'a download larger than size_in_bytes is refused');
unlink "$ghs/local/bin/gh";
like(download($items->[0]), qr/Install the GitHub command gh/, 'the download also needs gh');
is_deeply([downloads()], \@before, '...and the download folders are removed');

done_testing();
