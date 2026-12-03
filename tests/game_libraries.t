# Identify the active library, .orig.dylib, and known h2macos builds. No internet, Steam, or real game files.
use strict;
use warnings;
use Digest::CRC ();
use Digest::SHA qw(sha1 sha1_hex sha256_hex);
use Test::More;
use SafeTest qw(setup load_app make_command make_folder read_file write_file);

my $root = setup();
my $home = "$root/home";
load_app(
    pgrep  => make_command('pgrep', 'exit(-e "$ENV{HOME}/game-open" ? 0 : 1);'),
    plutil => make_command('plutil', 'exec "/usr/bin/plutil", @ARGV;'),
);
{
    no warnings qw(redefine once);
    *main::game_running = sub { return -e "$home/game-open" };
}
sub game_open { my ($open) = @_; $open ? write_file("$home/game-open", '') : unlink "$home/game-open" }
game_open(0);

# ---- Manifest helpers (same shape as game_files.t) ----
sub pb_varint {
    my ($n) = @_;
    my $out = '';
    while (1) {
        my $byte = $n & 0x7f;
        $n >>= 7;
        $out .= chr($n ? $byte | 0x80 : $byte);
        last unless $n;
    }
    return $out;
}
sub pb_key { return pb_varint(($_[0] << 3) | $_[1]) }
sub pb_bytes { my ($f, $s) = @_; return pb_key($f, 2) . pb_varint(length $s) . $s }
sub pb_var { my ($f, $n) = @_; return pb_key($f, 0) . pb_varint($n) }

sub make_manifest {
    my ($depot, $manifest_id, @files) = @_;
    my ($payload, $total) = ('', 0);
    for my $item (@files) {
        my ($path, $content, $flags) = @$item;
        $flags ||= 0;
        my $steam_path = $path;
        $steam_path =~ tr{/}{\\};
        my $hash = defined $content ? sha1($content) : ("\0" x 20);
        $content = '' unless defined $content;
        my $size = length $content;
        $total += $size unless $flags & 64;
        my $file = pb_bytes(1, $steam_path) . pb_var(2, $size) . pb_var(3, $flags)
            . pb_bytes(4, sha1(lc $steam_path)) . pb_bytes(5, $hash);
        $payload .= pb_bytes(1, $file);
    }
    my $crc = Digest::CRC->new(type => 'crc32');
    $crc->add(pack 'V', length $payload);
    $crc->add($payload);
    my $meta = pb_var(1, $depot) . pb_var(2, $manifest_id) . pb_var(3, 1_700_000_000) . pb_var(4, 0)
        . pb_var(5, $total) . pb_var(6, 1) . pb_var(7, 1) . pb_var(8, 0) . pb_var(9, $crc->digest);
    return pack('V', 0x71F617D0) . pack('V', length $payload) . $payload
        . pack('V', 0x1F4812BE) . pack('V', length $meta) . $meta
        . pack('V', 0x1B81B817) . pack('V', 0) . pack('V', 0x32C415AB);
}

my $depot = 1145355;
my $manifest_id = 12345;
my $steam = "$home/Library/Application Support/Steam";
my $library = "$steam";
my $app = "$library/steamapps/common/Hades II/Hades II.app";
my $cache = "$steam/depotcache";
my $LIB = 'Contents/Frameworks/libsdkencryptedappticket.dylib';
my $ORIG = 'Contents/Frameworks/libsdkencryptedappticket.orig.dylib';
my $original = 'ORIGINAL-LIBRARY-BYTES';
my $h2macos  = 'H2MACOS-BUILD-BYTES!!!!';
my $other    = 'UNKNOWN-LIBRARY-BYTES!!';

write_file("$cache/.keep", '');
write_file("$app/Contents/.keep", '');

sub write_acf {
    write_file("$library/steamapps/appmanifest_1145350.acf", qq(
"AppState"
{
  "appid" "1145350"
  "installdir" "Hades II"
  "StateFlags" "4"
  "buildid" "100"
  "TargetBuildID" "100"
  "InstalledDepots"
  {
    "$depot"
    {
      "manifest" "$manifest_id"
    }
  }
}
));
    write_file("$app/Contents/Info.plist",
        qq{<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key>}
        . qq{<string>com.supergiantgames.macos.hades2</string></dict></plist>});
    write_file("$app/Contents/MacOS/Hades II", 'game');
}
write_acf();

sub put_manifest {
    my (@files) = @_;
    write_file("$cache/${depot}_${manifest_id}.manifest", make_manifest($depot, $manifest_id, @files));
}
sub put_file {
    my ($rel, $bytes) = @_;
    write_file("$app/$rel", $bytes);
}
sub wipe_libs {
    unlink "$app/$LIB" if -e "$app/$LIB" || -l "$app/$LIB";
    unlink "$app/$ORIG" if -e "$app/$ORIG" || -l "$app/$ORIG";
}

sub tested_data {
    my (%args) = @_;
    my $orig_size = length $original;
    return {
        project  => 'h2macos',
        format   => '1',
        number   => '1',
        date     => '2026-01-15',
        releases => [
            {
                version => '0.2.0', type => 'final', commit => 'a' x 40,
                url => 'https://github.com/The-Black-Lodge/h2macos/releases/download/v0.2.0/lib.dylib',
                sha256 => 'b' x 64, size => '100',
                dylib_sha256 => sha256_hex($h2macos),
                min_h2macmods => '0.1.0',
            },
            @{ $args{releases} || [] },
        ],
        originals => $args{originals} || [
            { depot => "$depot", manifest => "$manifest_id", size => "$orig_size", sha256 => sha256_hex($original) },
        ],
        games => $args{games} || [],
    };
}

sub examine {
    my (%args) = @_;
    return main::examine_game_libraries(
        app => $app, library => $library, depot => $depot, manifest => $manifest_id,
        tested => $args{tested} // tested_data(),
        local_dylib_sha256 => $args{local},
    );
}

# Manifest always lists the original library unless a test overrides it.
put_manifest([$LIB, $original]);

# ---- Right original from the Steam manifest ----
wipe_libs();
put_file($LIB, $original);
my $not_installed = examine(tested => { %{ tested_data() }, originals => [] });
is($not_installed->{status}, 'intact', 'active right original is intact');
is($not_installed->{state}, 'not_installed', '...and h2macos is not installed');
is($not_installed->{active}{kind}, 'right_original', '...active is the right original');
is($not_installed->{orig}{kind}, 'missing', '...with no .orig.dylib');
ok($not_installed->{can_change}, '...and a later install can change it');

# Real Steam depot paths include Hades II.app/ before Contents/...
put_manifest(["Hades II.app/$LIB", $original]);
wipe_libs();
put_file($LIB, $original);
my $prefixed = examine(tested => { %{ tested_data() }, originals => [] });
is($prefixed->{status}, 'intact', 'a Steam manifest path under Hades II.app still finds the library');
is($prefixed->{state}, 'not_installed', '...and reports h2macos as not installed');
is(main::game_file_path($app, "Hades II.app/$LIB"), "$app/$LIB", 'game_file_path maps the Steam path into the app');
is(main::game_file_path($app, 'Hades_II.swiftmodule/x'),
    "$library/steamapps/common/Hades II/Hades_II.swiftmodule/x",
    '...and keeps install-folder siblings outside the app');
put_manifest([$LIB, $original]);

# ---- Right original from the signed originals list only ----
unlink "$cache/${depot}_${manifest_id}.manifest" or die $!;
wipe_libs();
put_file($LIB, $original);
my $from_list = examine();
is($from_list->{status}, 'intact', 'signed originals identify the right library when the manifest is missing');
is($from_list->{original_source}, 'originals', '...and record the source');
put_manifest([$LIB, $original]);

# ---- Known h2macos with the right .orig.dylib ----
wipe_libs();
put_file($LIB, $h2macos);
put_file($ORIG, $original);
my $installed = examine();
is($installed->{status}, 'intact', 'known h2macos with the right original is intact');
is($installed->{state}, 'installed', '...state is installed');
is($installed->{h2macos_version}, '0.2.0', '...with the release version');
is($installed->{active}{kind}, 'known_h2macos', '...active is known h2macos');
is($installed->{orig}{kind}, 'right_original', '...and .orig is the right original');
ok($installed->{can_change}, '...and updates or removal can use this state');

# A later open checks the two library files, so Start can appear without another full scan.
my $ui = main::new_state(
    root => "$root/mods", data_root => "$home/data", cache_root => "$home/cache",
    steam_root => $steam, first_start => 0,
    game => {
        app => $app, library => $library, depot => "$depot", manifest => "$manifest_id",
        flags => '4', build => '100', target => '100', id => 'game',
    },
);
$ui->{info}{tested}{data} = tested_data();
ok(main::start_library_examine($ui), 'a finished setup checks the library without a full scan');
my $until = time + 10;
until ($ui->{libraries} || time > $until) {
    main::check_tasks($ui->{tasks});
    select undef, undef, undef, 0.02;
}
is($ui->{libraries}{state}, 'installed', '...and finds the installed h2macos');
my @start_ids = map { $_->{id} } main::menu_items($ui);
ok((grep { $_ eq 'modded' } @start_ids) && (grep { $_ eq 'unmodded' } @start_ids),
    '...so Home shows both starts');
$ui->{first_start} = 1;
delete $ui->{libraries};
$ui->{examining} = 0;
ok(main::start_library_examine($ui), q{the first open also checks the library, without a scan question});

# ---- GAME-07: check_game_files treats that replacement as intact ----
my $check = main::check_game_files(
    app => $app, library => $library, depot => $depot, manifest => $manifest_id, mode => 'full',
    tested => tested_data(),
);
is($check->{status}, 'intact', 'check_game_files accepts a known h2macos library when .orig is right');

# Without tested data, the same files are a change
my $plain = main::check_game_files(
    app => $app, library => $library, depot => $depot, manifest => $manifest_id, mode => 'full',
);
is($plain->{status}, 'changed', 'without known h2macos checksums, the replaced library is changed');

# ---- Unknown active library (old manual install) ----
wipe_libs();
put_file($LIB, $other);
put_file($ORIG, $original);
my $unknown = examine();
is($unknown->{status}, 'cannot tell', 'an unknown active library is cannot tell');
is($unknown->{state}, 'unknown', '...state unknown');
is($unknown->{active}{kind}, 'unknown', '...active is unknown');
ok(!$unknown->{can_change}, '...and the app must not change either file');
like($unknown->{reason}, qr/not recognize|unknown/i, '...with an explanation');

# ---- Known h2macos but wrong or missing .orig ----
wipe_libs();
put_file($LIB, $h2macos);
my $no_orig = examine();
is($no_orig->{status}, 'cannot tell', 'known h2macos without .orig is cannot tell');
is($no_orig->{state}, 'needs_repair', '...needs repair from a saved original');
ok($no_orig->{can_change}, '...and repair can place a missing .orig');

wipe_libs();
put_file($LIB, $h2macos);
put_file($ORIG, $other);
my $bad_orig = examine();
is($bad_orig->{status}, 'cannot tell', 'known h2macos with an unknown .orig is cannot tell');
ok(!$bad_orig->{can_change}, '...and leaves both files alone');

# ---- Conflicting sources ----
my $conflict = examine(tested => tested_data(
    originals => [{ depot => "$depot", manifest => "$manifest_id", size => '1', sha256 => 'c' x 64 }],
));
is($conflict->{status}, 'cannot tell', 'manifest and signed originals that disagree are cannot tell');
like($conflict->{reason}, qr/disagree/i, '...with a disagreement reason');
ok(!$conflict->{can_change}, '...and change nothing');

# Manifest says original A; list says same size but we verify both hashes must match when both present
wipe_libs();
put_file($LIB, $original);
my $both_ok = examine();
is($both_ok->{active}{kind}, 'right_original', 'a file that matches both sources is the right original');
is($both_ok->{original_source}, 'both', '...source is both');

# File matches manifest sha1/size but not list sha256 → not the right original
my $wrong_list = {
    %{ tested_data() },
    originals => [{
        depot => "$depot", manifest => "$manifest_id",
        size => (length $original) . '', sha256 => 'd' x 64,
    }],
};
wipe_libs();
put_file($LIB, $original);
my $mismatch = examine(tested => $wrong_list);
is($mismatch->{active}{kind}, 'unknown', 'matching only one of two sources is not the right original');
ok(!$mismatch->{can_change}, '...so the app does not change the library');

# ---- Local developer build (exact one checksum) ----
my $local_bytes = 'LOCAL-DEV-BUILD-BYTES!!';
my $local_sha = sha256_hex($local_bytes);
wipe_libs();
put_file($LIB, $local_bytes);
put_file($ORIG, $original);
my $local = examine(local => $local_sha);
is($local->{active}{kind}, 'known_h2macos', 'an approved local checksum is recognized');
is($local->{h2macos_version}, 'local build', '...labeled local build');
is($local->{state}, 'installed', '...and treated as installed when .orig is right');

# Local setting must not skip the original check
wipe_libs();
put_file($LIB, $local_bytes);
put_file($ORIG, $other);
my $local_bad = examine(local => $local_sha);
ok(!$local_bad->{can_change}, 'a local build still requires the right original');

# Env var form of the same setting
{
    local $ENV{H2_LOCAL_DYLIB_SHA256} = $local_sha;
    wipe_libs();
    put_file($LIB, $local_bytes);
    put_file($ORIG, $original);
    my $from_env = examine(local => undef);
    is($from_env->{h2macos_version}, 'local build', 'H2_LOCAL_DYLIB_SHA256 permits one local build');
}

# Bad env value is ignored (does not recognize anything extra)
{
    local $ENV{H2_LOCAL_DYLIB_SHA256} = 'not-a-hash';
    wipe_libs();
    put_file($LIB, $local_bytes);
    put_file($ORIG, $original);
    my $bad_env = examine(local => undef);
    is($bad_env->{active}{kind}, 'unknown', 'a damaged local setting does not recognize a build');
}

# ---- Missing active library ----
wipe_libs();
my $missing = examine();
is($missing->{status}, 'changed', 'a missing active library is changed');
is($missing->{active}{kind}, 'missing', '...active is missing');

# ---- Links and unreadable shapes ----
wipe_libs();
symlink 'somewhere', "$app/$LIB" or die $!;
my $link = examine();
is($link->{active}{kind}, 'cannot_tell', 'a linked active library is cannot tell');
ok(!$link->{can_change}, '...and is not changed');

# ---- Busy game discards the result ----
wipe_libs();
put_file($LIB, $original);
game_open(1);
my $open = examine();
is($open->{status}, 'cannot tell', 'an open game makes the library result cannot tell');
game_open(0);

# ---- No source for the original ----
unlink "$cache/${depot}_${manifest_id}.manifest" or die $!;
wipe_libs();
put_file($LIB, $original);
my $none = examine(tested => { %{ tested_data() }, originals => [] });
is($none->{status}, 'cannot tell', 'with no manifest and no originals entry, the result is cannot tell');
ok(!$none->{can_change}, '...and nothing is changed');
put_manifest([$LIB, $original]);

# ---- describe_h2macos ----
{
    my $state = { libraries => $installed };
    like(main::describe_h2macos($state), qr/0\.2\.0/, 'describe_h2macos shows the installed version');
    is(main::describe_h2macos({}), 'not examined', '...and not examined with no result');
}

done_testing();
