# Safe changes to the two h2macos library files: steps, undo, Steam updates, and blocked states.
use strict;
use warnings;
use Digest::CRC ();
use Digest::SHA qw(sha1 sha256_hex);
use POSIX ();
use Test::More;
use SafeTest qw(setup load_app make_command make_folder read_file write_file tree);

my $root = setup();
my $home = "$root/home";
my $data = "$home/data";
load_app(
    pgrep    => make_command('pgrep', 'exit(-e "$ENV{HOME}/game-open" ? 0 : 1);'),
    plutil   => make_command('plutil', 'exec "/usr/bin/plutil", @ARGV;'),
    df       => make_command('df', 'open my $f, "<", "$ENV{HOME}/df" or exit 1; print <$f>;'),
    xattr    => make_command('xattr', 'exit 1;'),                 # no quarantine
    codesign => make_command('codesign', 'exit 0;'),             # signature ok
);
{
    no warnings qw(redefine once);
    *IO::Handle::sync = sub { 1 };
    *main::game_running = sub { return -e "$home/game-open" };
}
sub disk { my ($kb) = @_; write_file("$home/df", "Filesystem 1024-blocks Used Available Capacity Mounted on\nmap my disk 1000 10 $kb 50% /\n") }
sub game_open { my ($open) = @_; $open ? write_file("$home/game-open", '') : unlink "$home/game-open" }
disk(10_000_000);
game_open(0);

# ---- Manifest helpers ----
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
my $h2macos2 = 'H2MACOS-BUILD-SECOND!!!';
my $unknown  = 'UNKNOWN-LIBRARY-BYTES!!';

write_file("$cache/.keep", '');
sub write_acf {
    my (%v) = @_;
    my $flags = $v{flags} // '4';
    my $man = $v{manifest} // $manifest_id;
    write_file("$library/steamapps/appmanifest_1145350.acf", qq(
"AppState"
{
  "appid" "1145350"
  "installdir" "Hades II"
  "StateFlags" "$flags"
  "buildid" "100"
  "TargetBuildID" "100"
  "InstalledDepots"
  {
    "$depot"
    {
      "manifest" "$man"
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
write_file("$cache/${depot}_${manifest_id}.manifest", make_manifest($depot, $manifest_id, [$LIB, $original]));

sub put_file { write_file("$app/$_[0]", $_[1]) }
sub wipe_libs {
    unlink "$app/$LIB" if -e "$app/$LIB" || -l "$app/$LIB";
    unlink "$app/$ORIG" if -e "$app/$ORIG" || -l "$app/$ORIG";
}
sub tested_data {
    return {
        project => 'h2macos', format => '1', number => '1', date => '2026-01-15',
        releases => [
            {
                version => '0.2.0', type => 'final', commit => 'a' x 40,
                url => 'https://github.com/The-Black-Lodge/h2macos/releases/download/v0.2.0/lib.dylib',
                sha256 => 'b' x 64, size => '100', dylib_sha256 => sha256_hex($h2macos),
                min_h2macmods => '0.1.0',
            },
            {
                version => '0.3.0', type => 'final', commit => 'c' x 40,
                url => 'https://github.com/The-Black-Lodge/h2macos/releases/download/v0.3.0/lib.dylib',
                sha256 => 'd' x 64, size => '100', dylib_sha256 => sha256_hex($h2macos2),
                min_h2macmods => '0.1.0',
            },
        ],
        originals => [{
            depot => "$depot", manifest => "$manifest_id",
            size => (length $original) . '', sha256 => sha256_hex($original),
        }],
        games => [],
    };
}
sub game_hash {
    return {
        app => $app, library => $library, depot => "$depot", manifest => "$manifest_id",
        id => join(':', (lstat $app)[0, 1]), flags => '4', build => '100', target => '100',
    };
}
sub fresh_original {
    wipe_libs();
    put_file($LIB, $original);
    main::remove_folder($root, $data) if -e $data;
    main::private_folder($data);
}
sub active_bytes { return read_file("$app/$LIB") }
sub orig_bytes { return -f "$app/$ORIG" ? read_file("$app/$ORIG") : undef }
sub result { my ($r) = @_; return join ' ', $r->{status}, scalar @{ $r->{kept} || [] } }

# ---- Install keeps an active library and saves the original ----
fresh_original();
my $new_path = "$home/new-h2macos.dylib";
write_file($new_path, $h2macos);
my $plan = main::plan_library_change(
    action => 'install', game => game_hash(), data_root => $data,
    tested => tested_data(), new_dylib => $new_path,
);
ok(-f "$data/library-originals/$depot-$manifest_id/" . sha256_hex($original) . '.dylib',
    'install saves a checked original before any rename');
is(result(main::run_change($plan->{where}, %$plan)), 'complete 0', 'install can complete');
is(active_bytes(), $h2macos, '...active is h2macos');
is(orig_bytes(), $original, '...and .orig is the right original');
is(main::examine_game_libraries(
    app => $app, library => $library, depot => $depot, manifest => $manifest_id, tested => tested_data(),
)->{state}, 'installed', '...examine agrees');

# Second save of the same original does not replace
my $saved = "$data/library-originals/$depot-$manifest_id/" . sha256_hex($original) . '.dylib';
my $before = read_file($saved);
is(main::save_library_original(
    data_root => $data, depot => "$depot", manifest => "$manifest_id", path => "$app/$ORIG",
), $saved, 'saving the same original again keeps the path');
is(read_file($saved), $before, '...without replacing the file');

# ---- Update replaces only the active library ----
write_file($new_path, $h2macos2);
$plan = main::plan_library_change(
    action => 'update', game => game_hash(), data_root => $data,
    tested => tested_data(), new_dylib => $new_path,
);
is(result(main::run_change($plan->{where}, %$plan)), 'complete 0', 'update can complete');
is(active_bytes(), $h2macos2, '...active is the new h2macos');
is(orig_bytes(), $original, '...and .orig stays');

# ---- Remove restores the original ----
$plan = main::plan_library_change(
    action => 'remove', game => game_hash(), data_root => $data, tested => tested_data(),
);
is(result(main::run_change($plan->{where}, %$plan)), 'complete 0', 'remove can complete');
is(active_bytes(), $original, '...active is the right original');
ok(!defined orig_bytes(), '...and .orig is gone');

# ---- Unknown active file is refused ----
wipe_libs();
put_file($LIB, $unknown);
ok(!eval {
    main::plan_library_change(
        action => 'install', game => game_hash(), data_root => $data,
        tested => tested_data(), new_dylib => $new_path,
    ); 1
}, 'unknown active library is refused');
like($@, qr/cannot change|not recognize|unknown/i, '...with a reason');
is(active_bytes(), $unknown, '...and the file is unchanged');

# ---- Open game refuses ----
fresh_original();
write_file($new_path, $h2macos);
game_open(1);
ok(!eval {
    main::plan_library_change(
        action => 'install', game => game_hash(), data_root => $data,
        tested => tested_data(), new_dylib => $new_path,
    ); 1
}, 'an open game refuses a library plan');
like($@, qr/Hades II is open/, '...and names the game');
game_open(0);

# ---- Interrupt and undo ----
fresh_original();
write_file($new_path, $h2macos);
$plan = main::plan_library_change(
    action => 'install', game => game_hash(), data_root => $data,
    tested => tested_data(), new_dylib => $new_path,
);
{
    no warnings 'redefine';
    my $n = 0;
    my $real = \&main::do_step;
    local *main::do_step = sub {
        $n++;
        POSIX::_exit(0) if $n == 1;
        $real->(@_);
    };
    my $pid = fork();
    die "fork: $!" unless defined $pid;
    if (!$pid) {
        eval { main::run_change($plan->{where}, %$plan) };
        POSIX::_exit(1);
    }
    waitpid $pid, 0;
}
my $recovered = main::recover_library_change($plan->{where}, game_hash());
is($recovered->{status}, 'undone', 'an interrupted install is undone');
is(active_bytes(), $original, '...and the active library is usable');

# ---- Steam update during recovery ----
fresh_original();
write_file($new_path, $h2macos);
$plan = main::plan_library_change(
    action => 'install', game => game_hash(), data_root => $data,
    tested => tested_data(), new_dylib => $new_path,
);
{
    no warnings 'redefine';
    my $n = 0;
    my $real = \&main::do_step;
    local *main::do_step = sub {
        $n++;
        POSIX::_exit(0) if $n == 1;
        $real->(@_);
    };
    my $pid = fork();
    die "fork: $!" unless defined $pid;
    if (!$pid) {
        eval { main::run_change($plan->{where}, %$plan) };
        POSIX::_exit(1);
    }
    waitpid $pid, 0;
}
write_acf(manifest => '99999');
my $steam_update = main::recover_library_change($plan->{where}, game_hash());
like($steam_update->{message}, qr/Steam updated|new plan/i, 'a Steam update stops recovery with a new plan');
write_acf();
# Put a usable library back for later tests: undo manually if needed
if (!-f "$app/$LIB" || active_bytes() ne $original) {
    wipe_libs();
    put_file($LIB, $original);
}
# Clear stuck change
main::save_change($data, { state => 'none' });

# ---- Low disk space ----
fresh_original();
write_file($new_path, $h2macos);
$plan = main::plan_library_change(
    action => 'install', game => game_hash(), data_root => $data,
    tested => tested_data(), new_dylib => $new_path,
);
disk(1);
ok(!eval { main::run_change($plan->{where}, %$plan); 1 }, 'low disk space refuses the change');
like($@, qr/disk space/i, '...with a disk space reason');
is(active_bytes(), $original, '...and keeps the original active');
disk(10_000_000);

# ---- rename failure message mentions App Management carefully ----
like(main::rename_failure('/tmp/x', 'Operation not permitted'),
    qr/App Management.*does not prove/s, 'LOAD-11 wording does not claim EPERM proves App Management');

done_testing();
