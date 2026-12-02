# Install and repair h2macos from a checked package. No internet, Steam, or real game files.
use strict;
use warnings;
use Digest::CRC ();
use Digest::SHA qw(sha1 sha256_hex);
use Test::More;
use SafeTest qw(setup load_app make_command read_file write_file);

my $root = setup();
my $home = "$root/home";
my $data = "$home/data";
load_app(
    pgrep    => make_command('pgrep', 'exit(-e "$ENV{HOME}/game-open" ? 0 : 1);'),
    plutil   => make_command('plutil', 'exec "/usr/bin/plutil", @ARGV;'),
    df       => make_command('df', 'open my $f, "<", "$ENV{HOME}/df" or exit 1; print <$f>;'),
    xattr    => make_command('xattr', 'exit 1;'),
    codesign => make_command('codesign', 'exit 0;'),
);
{
    no warnings qw(redefine once);
    *IO::Handle::sync = sub { 1 };
    *main::game_running = sub { return -e "$home/game-open" };
}
write_file("$home/df", "Filesystem 1024-blocks Used Available Capacity Mounted on\nmap 1000 10 10000000 50% /\n");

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
    my $meta = pb_var(1, $depot) . pb_var(2, $manifest_id) . pb_var(3, 1) . pb_var(4, 0)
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
my $LIB = 'Contents/Frameworks/libsdkencryptedappticket.dylib';
my $ORIG = 'Contents/Frameworks/libsdkencryptedappticket.orig.dylib';
my $original = 'ORIGINAL-LIBRARY-BYTES';
my $h2macos  = 'H2MACOS-BUILD-BYTES!!!!';

write_file("$steam/depotcache/${depot}_${manifest_id}.manifest",
    make_manifest($depot, $manifest_id, [$LIB, $original]));
write_file("$library/steamapps/appmanifest_1145350.acf", qq(
"AppState" { "appid" "1145350" "installdir" "Hades II" "StateFlags" "4" "buildid" "100" "TargetBuildID" "100"
  "InstalledDepots" { "$depot" { "manifest" "$manifest_id" } } }
));
write_file("$app/Contents/Info.plist",
    qq{<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key>}
    . qq{<string>com.supergiantgames.macos.hades2</string></dict></plist>});
write_file("$app/Contents/MacOS/Hades II", 'game');

sub release {
    return {
        version => '0.2.0', type => 'final', commit => 'a' x 40,
        url => 'https://github.com/The-Black-Lodge/h2macos/releases/download/v0.2.0/h2macos.zip',
        sha256 => 'b' x 64, size => '100',
        dylib_sha256 => sha256_hex($h2macos), min_h2macmods => '0.1.0',
    };
}
sub tested_data {
    return {
        project => 'h2macos', format => '1', number => '1', date => '2026-01-15',
        releases => [release()],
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
        id => join(':', (stat $app)[0, 1]), flags => '4', build => '100', target => '100',
    };
}
sub make_package {
    my ($dir) = @_;
    write_file("$dir/libsdkencryptedappticket.dylib", $h2macos);
    write_file("$dir/NOTICE.txt", "Copyright notices for h2macos.\n");
    write_file("$dir/LGPL-SOURCE.txt", "Source: https://github.com/The-Black-Lodge/h2macos/releases/tag/v0.2.0\n");
    return $dir;
}

# ---- Package checks ----
my $pkg = make_package("$home/pkg");
my $checked = main::check_h2macos_package($pkg, release());
is($checked->{sha256}, sha256_hex($h2macos), 'package dylib matches the signed checksum');

write_file("$pkg/NOTICE.txt", "   \n");
like(eval { main::check_h2macos_package($pkg, release()); 1 } ? '' : $@, qr/notices are empty/, 'empty notices are rejected');
write_file("$pkg/NOTICE.txt", "Copyright notices for h2macos.\n");
write_file("$pkg/LGPL-SOURCE.txt", "no url here\n");
like(eval { main::check_h2macos_package($pkg, release()); 1 } ? '' : $@, qr/LGPL source/, 'LGPL source needs an https address');
write_file("$pkg/LGPL-SOURCE.txt", "Source: https://github.com/The-Black-Lodge/h2macos/releases/tag/v0.2.0\n");
write_file("$pkg/libsdkencryptedappticket.dylib", 'wrong');
like(eval { main::check_h2macos_package($pkg, release()); 1 } ? '' : $@, qr/checksum/, 'a bad dylib checksum is rejected');
make_package($pkg);

# ---- App too old ----
my $old = { %{ release() }, min_h2macmods => '9.0.0' };
like(eval { main::check_h2macos_app_version($old, '0.1.0-dev'); 1 } ? '' : $@, qr/Update h2macmods/, 'an old app is refused');

# ---- Save release for offline repair ----
main::private_folder($data);
my $saved = main::save_h2macos_release($data, release(), $pkg);
ok(-f "$data/h2macos-releases/0.2.0/NOTICE.txt", 'notices are kept with the saved release');
ok(-f "$data/h2macos-releases/0.2.0/LGPL-SOURCE.txt", '...and the LGPL source location');
is((main::load_saved_h2macos_release($data, release()) || {})->{sha256}, sha256_hex($h2macos),
    'a saved release still checks');

# ---- Install from package ----
write_file("$app/$LIB", $original);
unlink "$app/$ORIG" if -e "$app/$ORIG";
my $plan = main::plan_library_change(
    action => 'install', game => game_hash(), data_root => $data,
    tested => tested_data(), new_dylib => $saved->{dylib},
);
is((main::run_change($plan->{where}, %$plan))->{status}, 'complete', 'install from a saved package completes');
is(read_file("$app/$LIB"), $h2macos, '...active is h2macos');
is(read_file("$app/$ORIG"), $original, '...orig is the right original');

# ---- Repair missing .orig ----
unlink "$app/$ORIG" or die $!;
my $exam = main::examine_game_libraries(
    app => $app, library => $library, depot => $depot, manifest => $manifest_id, tested => tested_data(),
);
is($exam->{state}, 'needs_repair', 'missing .orig needs repair');
ok($exam->{can_change}, '...and can be repaired');
$plan = main::plan_library_change(
    action => 'repair', game => game_hash(), data_root => $data, tested => tested_data(),
);
is((main::run_change($plan->{where}, %$plan))->{status}, 'complete', 'repair places the original');
is(read_file("$app/$ORIG"), $original, '...orig is restored');
is(main::examine_game_libraries(
    app => $app, library => $library, depot => $depot, manifest => $manifest_id, tested => tested_data(),
)->{state}, 'installed', '...and the state is installed');

# ---- GAME-11 warnings ----
my @warn = main::game_file_install_warnings({ status => 'changed' });
ok(@warn >= 1, 'changed game files produce install warnings');
ok(!main::game_file_install_warnings({ status => 'intact' }), 'intact game files produce no warning');

# ---- Unknown orig is not repaired ----
write_file("$app/$ORIG", 'not-the-original!!');
$exam = main::examine_game_libraries(
    app => $app, library => $library, depot => $depot, manifest => $manifest_id, tested => tested_data(),
);
ok(!$exam->{can_change}, 'an unknown .orig cannot be changed');
ok(!eval {
    main::plan_library_change(action => 'repair', game => game_hash(), data_root => $data, tested => tested_data()); 1
}, 'repair refuses an unknown .orig');

# ---- Update keeps .orig ----
write_file("$app/$ORIG", $original);
write_file("$app/$LIB", $h2macos);
my $h2macos2 = 'H2MACOS-BUILD-SECOND!!!';
my $rel2 = {
    version => '0.3.0', type => 'final', commit => 'c' x 40,
    url => 'https://github.com/The-Black-Lodge/h2macos/releases/download/v0.3.0/h2macos.zip',
    sha256 => 'e' x 64, size => '100',
    dylib_sha256 => sha256_hex($h2macos2), min_h2macmods => '0.1.0',
};
my $tested2 = { %{ tested_data() }, releases => [release(), $rel2] };
my $pkg2 = make_package("$home/pkg2");
write_file("$pkg2/libsdkencryptedappticket.dylib", $h2macos2);
write_file("$pkg2/NOTICE.txt", "Copyright notices for h2macos 0.3.0.\n");
write_file("$pkg2/LGPL-SOURCE.txt", "Source: https://github.com/The-Black-Lodge/h2macos/releases/tag/v0.3.0\n");
my $saved2 = main::save_h2macos_release($data, $rel2, $pkg2);
$plan = main::plan_library_change(
    action => 'update', game => game_hash(), data_root => $data,
    tested => $tested2, new_dylib => $saved2->{dylib},
);
is((main::run_change($plan->{where}, %$plan))->{status}, 'complete', 'update completes');
is(read_file("$app/$LIB"), $h2macos2, '...active is the newer h2macos');
is(read_file("$app/$ORIG"), $original, '...and .orig stays');

# Newer-only: select_h2macos_release refuses same or older
ok(!eval { main::select_h2macos_release($tested2, '0.3.0', '0.1.0-dev'); 1 }, 'no update when already newest');

# ---- Remove restores original ----
$plan = main::plan_library_change(
    action => 'remove', game => game_hash(), data_root => $data, tested => $tested2,
);
is((main::run_change($plan->{where}, %$plan))->{status}, 'complete', 'remove completes');
is(read_file("$app/$LIB"), $original, '...active is the original');
ok(!-e "$app/$ORIG", '...and .orig is removed');

# ---- Steam restored original: remove only extra .orig ----
write_file("$app/$LIB", $original);
write_file("$app/$ORIG", $original);
$plan = main::plan_library_change(
    action => 'remove', game => game_hash(), data_root => $data, tested => $tested2,
);
like($plan->{text}, qr/Steam restored/, 'Steam-restored plan only clears .orig');
is((main::run_change($plan->{where}, %$plan))->{status}, 'complete', '...and completes');
is(read_file("$app/$LIB"), $original, '...keeps the restored original');
ok(!-e "$app/$ORIG", '...and removes the extra .orig');

# Unknown files: remove refuses
write_file("$app/$LIB", 'mystery-bytes!!!!!!!!');
ok(!eval {
    main::plan_library_change(action => 'remove', game => game_hash(), data_root => $data, tested => $tested2); 1
}, 'remove refuses an unknown active library');

# ---- A preview is plain data and changes nothing ----
write_file("$app/$LIB", $original);
unlink "$app/$ORIG" if -e "$app/$ORIG";
sub game_sizes { return join ',', map { "$_=" . ((-s "$app/$_") // 'none') } ($LIB, $ORIG) }
my $before_files = game_sizes();
my $preview = main::plan_library_change(
    action => 'install', game => game_hash(), data_root => $data, tested => tested_data(),
    new_dylib => $saved->{dylib}, preview => 1,
);
ok(!grep({ ref $_ eq 'CODE' } values %$preview), 'a preview has no code in it');
ok(eval { JSON::PP->new->canonical->encode($preview); 1 }, '...so a question can compare it');
is(game_sizes(), $before_files, '...and it changes no game file');
ok(!defined main::local_dylib_sha256(), 'no local checksum is one undefined value');
is(scalar(() = main::local_dylib_sha256()), 1, '...not an empty list');

# ---- Each question opens, confirms, and changes the game ----
my $ui = main::new_state(root => "$root/mods", data_root => $data, cache_root => "$home/cache", game => game_hash());
$ui->{info}{tested}{data} = tested_data();
sub confirm_and_wait {
    my ($label) = @_;
    ok($ui->{dialog}, "$label asks first") or return 0;
    is($ui->{dialog}{choice}, 'cancel', '...with Cancel selected');
    $ui->{dialog}{choice} = 'confirm';
    $ui->{deliberate} = 1;
    main::handle_action($ui, 'enter', 20);
    ok(!$ui->{dialog}, '...and Enter on Confirm closes it');
    my $end = time + 20;
    until (!$ui->{changing} && !@{ $ui->{change_queue} || [] } && !@{ $ui->{tasks} }) {
        last if time > $end;
        main::check_tasks($ui->{tasks});
        select undef, undef, undef, 0.05;
    }
    return 1;
}
main::ask_to_install_h2macos($ui, package => "$data/h2macos-releases/0.2.0", release => release());
is($ui->{message}, '', 'Install opens its question without an error') or diag($ui->{message});
confirm_and_wait('Install');
is(read_file("$app/$LIB"), $h2macos, '...and the confirmed install changes the library');
is(read_file("$app/$ORIG"), $original, '...and saves the right original');

unlink "$app/$ORIG" or die $!;
$ui->{message} = '';
main::ask_to_repair_h2macos($ui);
is($ui->{message}, '', 'Repair opens its question without an error') or diag($ui->{message});
confirm_and_wait('Repair');
is(read_file("$app/$ORIG"), $original, '...and the confirmed repair puts the original back');

$ui->{message} = '';
main::ask_to_remove_h2macos($ui);
is($ui->{message}, '', 'Remove opens its question without an error') or diag($ui->{message});
confirm_and_wait('Remove');
is(read_file("$app/$LIB"), $original, '...and the confirmed remove restores the original');
ok(!-e "$app/$ORIG", '...and removes the renamed copy');

done_testing();
