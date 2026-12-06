# Safe install of Hell2Pomegranate over the game library: steps, undo, and blocked states.
use strict;
use warnings;
use Digest::SHA qw(sha256_hex);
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

my $depot = 1145355;
my $manifest_id = 12345;
my $steam = "$home/Library/Application Support/Steam";
my $library = "$steam";
my $app = "$library/steamapps/common/Hades II/Hades II.app";
my $LIB = 'Contents/Frameworks/libsdkencryptedappticket.dylib';
my $ORIG = 'Contents/Frameworks/libsdkencryptedappticket.orig.dylib';
my $original = 'ORIGINAL-LIBRARY-BYTES';
my $h2macos  = 'H2MACOS-BUILD-BYTES!!!!';
my $h2macos2 = 'H2MACOS-BUILD-SECOND!!!';
my $unknown  = 'UNKNOWN-LIBRARY-BYTES!!';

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
is(orig_bytes(), $original, '...and .orig is the original');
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

# ---- The app trusts a library that it does not know ----
wipe_libs();
main::remove_folder($root, $data) if -e $data;
main::private_folder($data);
put_file($LIB, $unknown);
put_file($ORIG, 'AN-OLDER-ORIG-FILE');
$plan = main::plan_library_change(
    action => 'install', game => game_hash(), data_root => $data,
    tested => tested_data(), new_dylib => $new_path,
);
is(result(main::run_change($plan->{where}, %$plan)), 'complete 0', 'an unknown active library is the original');
is(active_bytes(), $h2macos, '...active is Hell2Pomegranate');
is(orig_bytes(), $unknown, '...and .orig is a copy of the earlier active library');
ok(-f "$data/library-originals/$depot-$manifest_id/" . sha256_hex('AN-OLDER-ORIG-FILE') . '.dylib',
    '...and the app saved the older .orig before it replaced it');

# An unlisted build with the version mark is Hell2Pomegranate, so the app does not install over it.
wipe_libs();
put_file($LIB, 'BUILD hell2pomegranate-version: 9.9.9');
put_file($ORIG, $original);
is(main::examine_game_libraries(
    app => $app, library => $library, depot => $depot, manifest => $manifest_id, tested => tested_data(),
)->{state}, 'installed', 'a build with the version mark is Hell2Pomegranate');
ok(!eval {
    main::plan_library_change(
        action => 'install', game => game_hash(), data_root => $data,
        tested => tested_data(), new_dylib => $new_path,
    ); 1
}, '...and the app does not install over it');
is(read_file("$app/$LIB"), 'BUILD hell2pomegranate-version: 9.9.9', '...and the file is unchanged');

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
my $recovered = main::recover_change($plan->{where});
is($recovered->{status}, 'undone', 'an interrupted install is undone');
is(active_bytes(), $original, '...and the active library is usable');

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
    qr/App Management.*does not always mean/s, 'LOAD-11 wording does not claim EPERM proves App Management');

done_testing();
