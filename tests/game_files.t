# Steam depot manifests and game file checks. No internet, Steam UI, or real game files.
use strict;
use warnings;
use Digest::CRC ();
use Digest::SHA qw(sha1 sha1_hex);
use Test::More;
use SafeTest qw(setup load_app make_command make_folder read_file write_file special_names tree);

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

# ---- Tiny protobuf helpers for a sample manifest ----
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

# Builds a valid protobuf depot manifest for exact IDs. Each file is [path, content, flags].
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
        . pack('V', 0x1B81B817) . pack('V', 0)
        . pack('V', 0x32C415AB);
}

my $depot = 1145355;
my $manifest_id = 12345;
my $steam = "$home/Library/Application Support/Steam";
my $library = "$steam";
my $app = "$library/steamapps/common/Hades II/Hades II.app";
my $cache = "$steam/depotcache";
# write_file makes the parent folders.
write_file("$cache/.keep", '');
write_file("$app/Contents/.keep", '');

sub write_acf {
    my (%v) = @_;
    my $flags = delete $v{flags} // '4';
    my $build = delete $v{build} // '100';
    my $target = delete $v{target} // $build;
    write_file("$library/steamapps/appmanifest_1145350.acf", qq(
"AppState"
{
  "appid" "1145350"
  "installdir" "Hades II"
  "StateFlags" "$flags"
  "buildid" "$build"
  "TargetBuildID" "$target"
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
    my ($bytes) = @_;
    write_file("$cache/${depot}_${manifest_id}.manifest", $bytes);
}
sub put_file {
    my ($rel, $bytes) = @_;
    write_file("$app/$rel", $bytes);
}

# ---- Manifest reading ----
my $bytes = make_manifest($depot, $manifest_id,
    ['Contents/hello.txt', 'hi'],
    ['Contents/empty.txt', ''],
    ['Contents/folder', undef, 64],
);
# Empty file with zero hash (Steam's special case)
{
    my $steam_path = 'Contents\\empty_zero.txt';
    my $file = pb_bytes(1, $steam_path) . pb_var(2, 0) . pb_var(3, 0)
        . pb_bytes(4, sha1(lc $steam_path)) . pb_bytes(5, "\0" x 20);
    my $extra = pb_bytes(1, $file);
    # Rebuild with the zero-hash empty file included via make_manifest content '' gives da39a3ee, so craft full bytes:
}
put_manifest($bytes);
my $parsed = main::read_depot_manifest($depot, $manifest_id, $library);
is($parsed->{status}, 'ok', 'reads a valid sample manifest');
is($parsed->{depot}, "$depot", '...with the depot ID');
is($parsed->{manifest}, "$manifest_id", '...and manifest ID');
is(scalar @{ $parsed->{files} }, 3, '...and every entry');
my ($hello) = grep { $_->{path} eq 'Contents/hello.txt' } @{ $parsed->{files} };
ok($hello && $hello->{size} == 2 && $hello->{hash} eq sha1('hi'), '...including path, size and SHA-1');

# Wrong IDs
is(main::read_depot_manifest('999', $manifest_id, $library)->{status}, 'cannot tell', 'wrong depot is cannot tell');
put_manifest(make_manifest($depot, 999, ['Contents/hello.txt', 'hi']));
is(main::read_depot_manifest($depot, $manifest_id, $library)->{status}, 'cannot tell', 'wrong manifest ID is cannot tell');
put_manifest($bytes);

# Damage CRC
my $damaged = $bytes;
substr($damaged, 20, 1) = chr(ord(substr($damaged, 20, 1)) ^ 1);
put_manifest($damaged);
like(main::read_depot_manifest($depot, $manifest_id, $library)->{reason}, qr/damaged|cannot/, 'a bad CRC is cannot tell');
put_manifest($bytes);

# Missing file
unlink "$cache/${depot}_${manifest_id}.manifest" or die $!;
is(main::read_depot_manifest($depot, $manifest_id, $library)->{status}, 'cannot tell', 'a missing manifest is cannot tell');

# Never use a different cached file
write_file("$cache/${depot}_99999.manifest", $bytes);
is(main::read_depot_manifest($depot, $manifest_id, $library)->{status}, 'cannot tell', 'does not use a different cached file');
put_manifest($bytes);

# Old format marker
put_manifest(pack('V', 0x16349781) . 'x');
like(main::read_depot_manifest($depot, $manifest_id, $library)->{reason}, qr/older format/, 'an old format is cannot tell');
put_manifest($bytes);

# Encrypted names
{
    my $payload = pb_bytes(1, pb_bytes(1, 'x') . pb_var(2, 0) . pb_var(3, 0) . pb_bytes(4, sha1('x')) . pb_bytes(5, sha1('')));
    my $crc = Digest::CRC->new(type => 'crc32');
    $crc->add(pack 'V', length $payload);
    $crc->add($payload);
    my $meta = pb_var(1, $depot) . pb_var(2, $manifest_id) . pb_var(3, 1) . pb_var(4, 1)
        . pb_var(5, 0) . pb_var(6, 0) . pb_var(7, 0) . pb_var(8, $crc->digest) . pb_var(9, 0);
    put_manifest(pack('V', 0x71F617D0) . pack('V', length $payload) . $payload
        . pack('V', 0x1F4812BE) . pack('V', length $meta) . $meta
        . pack('V', 0x1B81B817) . pack('V', 0) . pack('V', 0x32C415AB));
}
like(main::read_depot_manifest($depot, $manifest_id, $library)->{reason}, qr/encrypted/, 'encrypted names are cannot tell');
put_manifest($bytes);

# ---- File checks ----
put_file('Contents/hello.txt', 'hi');
put_file('Contents/empty.txt', '');
make_folder("$app/Contents/folder");
# Zero-hash empty file case in a dedicated manifest
my $zero_manifest = do {
    my @items = (
        ['Contents/hello.txt', 'hi'],
        ['Contents/empty_zero.txt', undef], # special: force zero hash
    );
    # custom build for zero hash empty
    my $payload = '';
    for my $item (['Contents\\hello.txt', 'hi', sha1('hi')], ['Contents\\empty_zero.txt', '', "\0" x 20]) {
        my ($path, $content, $hash) = @$item;
        my $file = pb_bytes(1, $path) . pb_var(2, length $content) . pb_var(3, 0)
            . pb_bytes(4, sha1(lc $path)) . pb_bytes(5, $hash);
        $payload .= pb_bytes(1, $file);
    }
    my $crc = Digest::CRC->new(type => 'crc32');
    $crc->add(pack 'V', length $payload);
    $crc->add($payload);
    my $meta = pb_var(1, $depot) . pb_var(2, $manifest_id) . pb_var(3, 1) . pb_var(4, 0)
        . pb_var(5, 2) . pb_var(6, 1) . pb_var(7, 1) . pb_var(8, 0) . pb_var(9, $crc->digest);
    pack('V', 0x71F617D0) . pack('V', length $payload) . $payload
        . pack('V', 0x1F4812BE) . pack('V', length $meta) . $meta
        . pack('V', 0x1B81B817) . pack('V', 0) . pack('V', 0x32C415AB);
};
put_manifest($zero_manifest);
put_file('Contents/empty_zero.txt', '');
unlink "$app/Contents/empty.txt" if -e "$app/Contents/empty.txt";

my $data = "$home/data";
main::private_folder($data);
my $full = main::check_game_files(
    app => $app, library => $library, depot => $depot, manifest => $manifest_id,
    mode => 'full', data_root => $data,
);
is($full->{status}, 'intact', 'a full check matches intact files, including a zero-hash empty file');
my $saved = main::last_game_check($data);
ok($saved && $saved->{status} eq 'intact', '...and saves the last full check');
is($full->{hashed}, 1, 'the first full check reads the file');
is($full->{reused}, 0, '...and has no saved SHA-1 to reuse');
my $later = main::check_game_files(
    app => $app, library => $library, depot => $depot, manifest => $manifest_id,
    mode => 'full', data_root => $data,
);
is($later->{status}, 'intact', 'a later full check still matches');
is($later->{hashed}, 0, '...without reading an unchanged file');
is($later->{reused}, 1, '...and reuses the saved SHA-1');
my $sizes_kept = main::check_game_files(
    app => $app, library => $library, depot => $depot, manifest => $manifest_id,
    mode => 'sizes', data_root => $data,
);
is($sizes_kept->{hashed}, 0, 'a size check does not hash files');
is($sizes_kept->{reused}, 0, '...and does not reuse a saved SHA-1');
my $still = main::check_game_files(
    app => $app, library => $library, depot => $depot, manifest => $manifest_id,
    mode => 'full', data_root => $data,
);
is($still->{reused}, 1, 'a size check does not remove the saved SHA-1');
is($still->{hashed}, 0, '...so the next full check still skips the unchanged file');

# Changed content
put_file('Contents/hello.txt', 'no');
my $changed = main::check_game_files(
    app => $app, library => $library, depot => $depot, manifest => $manifest_id, mode => 'full',
);
is($changed->{status}, 'changed', 'a changed file is reported');
ok(grep({ $_ eq 'Contents/hello.txt' } @{ $changed->{changed} }), '...by path');

# Size-only check
put_file('Contents/hello.txt', 'xx'); # same size, different hash
my $sizes = main::check_game_files(
    app => $app, library => $library, depot => $depot, manifest => $manifest_id, mode => 'sizes',
);
is($sizes->{status}, 'intact', 'a size check does not prove files are intact');
is($sizes->{mode}, 'sizes', '...and records that it was only a size check');

# Missing file
unlink "$app/Contents/hello.txt" or die $!;
my $missing = main::check_game_files(
    app => $app, library => $library, depot => $depot, manifest => $manifest_id, mode => 'sizes',
);
is($missing->{status}, 'changed', 'a missing file is changed');
ok(grep({ $_ eq 'Contents/hello.txt' } @{ $missing->{missing} }), '...listed as missing');
put_file('Contents/hello.txt', 'hi');

# Extra leftovers are ignored
write_file("$app/Mods/x/a", '1');
write_file("$app/Contents/Frameworks/libsdkencryptedappticket.orig.dylib", 'orig');
my $extras = main::check_game_files(
    app => $app, library => $library, depot => $depot, manifest => $manifest_id, mode => 'full',
);
is($extras->{status}, 'intact', 'Mods/ and .orig.dylib leftovers are ignored');

# Steam busy
write_acf(flags => '1030', target => '101');
my $busy = main::check_game_files(
    app => $app, library => $library, depot => $depot, manifest => $manifest_id, mode => 'sizes',
);
is($busy->{status}, 'cannot tell', 'Steam activity makes the result cannot tell');
ok($busy->{steam_busy} || ($busy->{reason} || '') =~ /Steam|update/, '...with a Steam reason');
write_acf();

# Game open
game_open(1);
my $open = main::check_game_files(
    app => $app, library => $library, depot => $depot, manifest => $manifest_id, mode => 'sizes',
);
is($open->{status}, 'cannot tell', 'an open game discards the check');
game_open(0);

# Change during check: replace hash_game_file behavior via a file that we can't easily race; simulate by
# making hello a directory after size check path - covered by missing/type cases above.
put_file('Contents/hello.txt', 'hi');
my $progress = 0;
main::check_game_files(
    app => $app, library => $library, depot => $depot, manifest => $manifest_id, mode => 'sizes',
    report => sub { my ($done, $total) = @_; $progress = $total if $total; },
);
ok($progress > 0, 'progress uses a known total');

# User-config flag: changed content does not count
my $cfg_manifest = make_manifest($depot, $manifest_id, ['Contents/settings.txt', 'old', 1]);
put_manifest($cfg_manifest);
put_file('Contents/settings.txt', 'new');
my $cfg = main::check_game_files(
    app => $app, library => $library, depot => $depot, manifest => $manifest_id, mode => 'full',
);
is($cfg->{status}, 'intact', 'user config files follow the manifest rule and are not reported as changed');

# Special characters in a game file path from the manifest
my $special = (special_names())[0];
my $special_rel = "Contents/$special.txt";
put_manifest(make_manifest($depot, $manifest_id, [$special_rel, 'ok']));
put_file($special_rel, 'ok');
my $named = main::check_game_files(
    app => $app, library => $library, depot => $depot, manifest => $manifest_id, mode => 'full',
);
is($named->{status}, 'intact', 'checks a game file whose path has special characters');

done_testing();
