# Identify the active library, .orig.dylib, and known h2macos builds. No internet, Steam, or real game files.
use strict;
use warnings;
use Digest::SHA qw(sha256_hex);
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

my $depot = 1145355;
my $manifest_id = 12345;
my $steam = "$home/Library/Application Support/Steam";
my $library = "$steam";
my $app = "$library/steamapps/common/Hades II/Hades II.app";
my $LIB = 'Contents/Frameworks/libsdkencryptedappticket.dylib';
my $ORIG = 'Contents/Frameworks/libsdkencryptedappticket.orig.dylib';
my $original = 'ORIGINAL-LIBRARY-BYTES';
my $h2macos  = 'H2MACOS-BUILD-BYTES!!!!';
my $other    = 'UNKNOWN-LIBRARY-BYTES!!';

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

# ---- The game's own library ----
wipe_libs();
put_file($LIB, $original);
my $not_installed = examine();
is($not_installed->{status}, 'intact', 'the game library is intact');
is($not_installed->{state}, 'not_installed', '...and Hell2Pomegranate is not installed');
is($not_installed->{active}{kind}, 'original', '...active is the original');
is($not_installed->{orig}{kind}, 'missing', '...with no .orig.dylib');
ok($not_installed->{can_change}, '...and a later install can change it');
is(main::game_file_path($app, "Hades II.app/$LIB"), "$app/$LIB", 'game_file_path maps the Steam path into the app');
is(main::game_file_path($app, 'Hades_II.swiftmodule/x'),
    "$library/steamapps/common/Hades II/Hades_II.swiftmodule/x",
    '...and keeps install-folder siblings outside the app');

# The app trusts the game files. A library that it does not know is the original.
wipe_libs();
put_file($LIB, $other);
put_file($ORIG, $original);
my $trusted = examine();
is($trusted->{state}, 'not_installed', 'a library that the app does not know is the original');
ok($trusted->{can_change}, '...and the app can install over it');

# An unlisted build is Hell2Pomegranate when it has the version mark.
wipe_libs();
put_file($LIB, 'BUILD hell2pomegranate-version: 9.9.9');
put_file($ORIG, $original);
my $marked = examine();
is($marked->{state}, 'installed', 'a build with the version mark is installed');
is($marked->{h2macos_version}, undef, '...with no version from the signed list');

# ---- Known h2macos with the right .orig.dylib ----
wipe_libs();
put_file($LIB, $h2macos);
put_file($ORIG, $original);
my $installed = examine();
is($installed->{status}, 'intact', 'known h2macos with .orig is intact');
is($installed->{state}, 'installed', '...state is installed');
is($installed->{h2macos_version}, '0.2.0', '...with the release version');
is($installed->{active}{kind}, 'known_h2macos', '...active is known h2macos');
is($installed->{orig}{kind}, 'original', '...and .orig is the original');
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
delete $ui->{libraries};
$ui->{examining} = 0;
ok(main::start_library_examine($ui), q{the app checks the library again, without a scan question});
$until = time + 10;
until ($ui->{libraries} || time > $until) {
    main::check_tasks($ui->{tasks});
    select undef, undef, undef, 0.02;
}

# The tested list can arrive after the library check. The version then comes from the list, by the checksum.
{
    my $release_bytes = 'BUILD hell2pomegranate-version: 0.3.2';
    my $with_release = tested_data(releases => [{
        version => '0.3.2', type => 'final', commit => 'c' x 40,
        url => 'https://github.com/The-Black-Lodge/h2macos/releases/download/v0.3.2/lib.dylib',
        sha256 => 'd' x 64, size => '100', dylib_sha256 => sha256_hex($release_bytes), min_h2macmods => '0.1.0',
    }]);
    wipe_libs();
    put_file($LIB, $release_bytes);
    put_file($ORIG, $original);
    my $wait = sub {
        my ($state) = @_;
        my $end = time + 10;
        until ($state->{libraries} || time > $end) {
            main::check_tasks($state->{tasks});
            select undef, undef, undef, 0.02;
        }
    };
    my $late = main::new_state(root => "$root/mods", data_root => "$home/data", cache_root => "$home/cache",
        steam_root => $steam, first_start => 0, game => $ui->{game});
    main::start_library_examine($late);
    $wait->($late);
    is($late->{libraries}{h2macos_version}, undef, 'before the tested list, the version is not known');
    like(main::footer_versions($late), qr/h2pom: unknown/, '...and the footer says unknown');
    main::use_list($late, 'tested', { data => $with_release, checked => time, number => 1, date => '2026-01-15', source => 'current' });
    is($late->{libraries}{h2macos_version}, '0.3.2', 'when the tested list arrives, the app gives the version');
    like(main::footer_versions($late), qr/h2pom: 0\.3\.2/, '...and the footer shows it');

    # The list can also arrive while the check runs. The check uses the list when it ends.
    my $during = main::new_state(root => "$root/mods", data_root => "$home/data", cache_root => "$home/cache",
        steam_root => $steam, first_start => 0, game => $ui->{game});
    main::start_library_examine($during);
    $during->{info}{tested}{data} = $with_release;
    $wait->($during);
    is($during->{libraries}{h2macos_version}, '0.3.2', 'a list that arrives during the check also gives the version');
}

# ---- Known h2macos with no .orig ----
wipe_libs();
put_file($LIB, $h2macos);
my $no_orig = examine();
is($no_orig->{status}, 'cannot tell', 'known h2macos without .orig is cannot tell');
is($no_orig->{state}, 'needs_repair', '...and needs repair');
ok(!$no_orig->{can_change}, '...and the app does not change it');

# ---- Local developer build (exact one checksum) ----
my $local_bytes = 'LOCAL-DEV-BUILD-BYTES!!';
my $local_sha = sha256_hex($local_bytes);
wipe_libs();
put_file($LIB, $local_bytes);
put_file($ORIG, $original);
my $local = examine(local => $local_sha);
is($local->{active}{kind}, 'known_h2macos', 'an approved local checksum is recognized');
is($local->{h2macos_version}, 'local build', '...labeled local build');
is($local->{state}, 'installed', '...and treated as installed');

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
    is($bad_env->{active}{kind}, 'original', 'a damaged local setting does not recognize a build');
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

done_testing();
