# Install Hell2Pomegranate with the first mod that needs Hell2Modding. Test versions of curl and codesign only.
# Nothing here uses the internet, Steam, or the real game.
use strict;
use warnings;
use Compress::Raw::Zlib ();
use Digest::SHA qw(sha256_hex);
use Time::HiRes ();
use Test::More;
use SafeTest qw(setup load_app make_command make_folder package_data read_file write_file);

my $root = setup();
my $home = "$root/home";
my $data = "$home/data";
load_app(
    pgrep    => make_command('pgrep', 'exit(-e "$ENV{HOME}/game-open" ? 0 : 1);'),
    plutil   => make_command('plutil', 'exec "/usr/bin/plutil", @ARGV;'),
    df       => make_command('df', 'print "Filesystem 1024-blocks Used Available Capacity Mounted on\nmap 1000 10 10000000 50% /\n";'),
    xattr    => make_command('xattr', 'exit 1;'),
    open     => make_command('open', 'open my $log, ">>", "$ENV{HOME}/open-log" or exit 1; print {$log} "@ARGV\n"; close $log; exit 0;'),
    codesign => make_command('codesign', 'exit(-e "$ENV{HOME}/bad-signature" ? 1 : 0);'),
    curl     => make_command('curl', <<'CODE'),
my $url = $ARGV[-1];
open my $log, '>>', "$ENV{HOME}/curl-log" or exit 22;
print {$log} "$url\n";
close $log;
exit 22 unless $url =~ m{\Ahttps://github\.com/The-Black-Lodge/hell2pomegranate/releases/download/};
open my $in, '<:raw', "$ENV{HOME}/served.dylib" or exit 22;
binmode STDOUT;
local $/;
print <$in>;
exit 0;
CODE
);
{
    no warnings qw(redefine once);
    *IO::Handle::sync = sub { 1 };
}
sub game_open { my ($open) = @_; $open ? write_file("$home/game-open", '') : unlink "$home/game-open" }
game_open(0);

# ---- A game with its own library ----
my $steam   = "$home/Library/Application Support/Steam";
my $app     = "$steam/steamapps/common/Hades II/Hades II.app";
my $LIB     = 'Contents/Frameworks/libsdkencryptedappticket.dylib';
my $ORIG    = 'Contents/Frameworks/libsdkencryptedappticket.orig.dylib';
my $depot   = 1145355;
my $manifest_id = 12345;
my $original = 'ORIGINAL-LIBRARY-BYTES';
my $loader   = 'HELL2POMEGRANATE-0.2.0-BYTES';
write_file("$steam/steamapps/appmanifest_1145350.acf", qq(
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
write_file("$app/Contents/Info.plist", qq{<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key>}
    . qq{<string>com.supergiantgames.macos.hades2</string></dict></plist>});
write_file("$app/Contents/MacOS/Hades II", 'game');
sub fresh_game {
    unlink "$app/$ORIG" if -e "$app/$ORIG";
    write_file("$app/$LIB", $original);
}
fresh_game();

my $release_url = 'https://github.com/The-Black-Lodge/hell2pomegranate/releases/download/v0.2.0/libsdkencryptedappticket.dylib';
sub release {
    my ($version, %extra) = @_;
    my $bytes = delete $extra{bytes} // $loader;
    return {
        version => $version, type => 'final', commit => 'a' x 40, url => $release_url,
        sha256 => sha256_hex($bytes), dylib_sha256 => sha256_hex($bytes), size => length($bytes) . '',
        min_h2macmods => '0.1.0', %extra,
    };
}
sub tested {
    my (@releases) = @_;
    return {
        project => 'hell2pomegranate', format => '1', number => '1', date => '2026-12-03',
        releases => [@releases ? @releases : release('0.2.0')],
        games => [],
    };
}

# ---- Mod packages ----
my $MODE = 0100644 << 16;
sub make_zip {
    my ($files) = @_;
    my ($zip, $list, $count) = ('', '', 0);
    for my $file (@$files) {
        my %f = (method => 8, flags => 0, attributes => $MODE, extra => '', %$file);
        my $bytes = $f{data};
        my ($deflate) = Compress::Raw::Zlib::Deflate->new(-WindowBits => -Compress::Raw::Zlib::MAX_WBITS(), -AppendOutput => 1);
        my $packed = '';
        $deflate->deflate($bytes, $packed);
        $deflate->flush($packed);
        %f = (crc => Compress::Raw::Zlib::crc32($bytes), packed => length $packed, size => length $bytes, offset => length $zip, %f);
        $zip .= pack('a4 v5 V3 v2', "PK\3\4", 20, $f{flags}, $f{method}, 0, 0, $f{crc}, $f{packed}, $f{size},
            length $f{name}, length $f{extra}) . $f{name} . $f{extra} . $packed;
        $list .= pack('a4 v6 V3 v5 V2', "PK\1\2", 0x0314, 20, $f{flags}, $f{method}, 0, 0, $f{crc}, $f{packed}, $f{size},
            length $f{name}, length $f{extra}, 0, 0, 0, $f{attributes}, $f{offset}) . $f{name} . $f{extra};
        $count++;
    }
    return $zip . $list . pack('a4 v4 V2 v', "PK\5\6", 0, 0, $count, $count, length $list, length $zip, 0);
}
sub mod_package {
    my ($mod, @deps) = @_;
    my ($owner, $name) = split /-/, $mod, 2;
    my $deps = join ',', map { qq{"$_"} } @deps;
    my $bytes = make_zip([
        { name => 'manifest.json', data => qq{{"name":"$name","version_number":"1.0.0","dependencies":[$deps]}} },
        { name => 'plugins/main.lua', data => "-- $mod\n" },
    ]);
    write_file("$home/fixture/$mod-1.0.0.zip", $bytes);
    my $package = package_data($mod);
    $package->{versions}[0]{dependencies} = \@deps;
    $package->{versions}[0]{file_size} = length $bytes;
    $package->{versions}[0]{download_url} = "https://thunderstore.io/package/download/$owner/$name/1.0.0/";
    return $package;
}
my @packages = (
    mod_package('A-Top', 'B-Need-1.0.0'),
    mod_package('B-Need', 'Hell2Modding-Hell2Modding-1.0.0'),
    mod_package('C-Plain'),
    mod_package('D-Direct', 'Hell2Modding-Hell2Modding-1.0.0'),
    mod_package('Hell2Modding-Hell2Modding'),
);

# ---- Which plans need Hell2Pomegranate ----
sub needs { return main::plan_install_mods(mod => $_[0], packages => \@packages, mods => {}, records => {})->{needs_loader} }
ok(needs('D-Direct'), 'a mod that needs Hell2Modding needs Hell2Pomegranate');
ok(needs('A-Top'), '...also through a mod that it needs');
ok(!needs('C-Plain'), 'a mod that does not need Hell2Modding does not');

# ---- Which release ----
is(main::select_loader_release(tested(release('0.2.0'), release('0.3.0'), release('0.1.0')), '0.1.0')->{version}, '0.3.0',
    'the newest final release is used');
is(main::select_loader_release(tested(release('0.2.0'), release('0.3.0', bad => 'It loses saves.')), '0.1.0')->{version}, '0.2.0',
    '...but never a bad release');
is(main::select_loader_release(tested(release('0.2.0'), release('0.3.0-test.1', type => 'test')), '0.1.0')->{version}, '0.2.0',
    '...or a test build');
is(main::select_loader_release(tested(release('0.2.0'), release('0.3.0', min_h2macmods => '9.0.0')), '0.1.0')->{version}, '0.2.0',
    '...or a release that needs a newer app');
is(main::select_loader_release(tested(release('0.2.0'), release('0.3.0', sha256 => 'c' x 64)), '0.1.0')->{version}, '0.2.0',
    '...or a release whose download is not the library file');
ok(!eval { main::select_loader_release(undef, '0.1.0'); 1 }, 'without the signed list, there is no release');
like($@, qr/signed list/, '...and the reason says so');

# ---- The app ----
my $mods = "$root/mods";
make_folder($mods) unless -d $mods;
my $state;
sub wait_tasks {
    my $end = Time::HiRes::time() + 20;
    while (@{ $state->{tasks} } && Time::HiRes::time() < $end) { main::check_tasks($state->{tasks}); Time::HiRes::sleep(0.02) }
}
sub new_app {
    $state = main::new_state(root => $mods, data_root => $data, cache_root => "$home/cache", steam_root => $steam);
    $state->{package_fixture} = "$home/fixture";
    $state->{all} = main::prepare_rows(\@packages);
    $state->{info}{tested}{data} = tested();
    $state->{game} = main::read_game($steam);
    $state->{libraries} = main::examine_game_libraries(
        app => $app, library => $steam, depot => $depot, manifest => $manifest_id, tested => tested(),
    );
    main::check_mods($state);
    wait_tasks();
}
sub card_buttons {
    my ($mod) = @_;
    return map { $_->{id} } @{ main::mod_card_question($state, main::mod_card_plan($state, $mod))->{buttons} };
}
sub message { return $state->{dialog} ? join("\n", $state->{dialog}{title}, @{ $state->{dialog}{text} }) : '' }

new_app();
is($state->{libraries}{state}, 'not_installed', 'at first, Hell2Pomegranate is not installed');
is(main::install_mod_plan($state, 'C-Plain')->{loader}, undef, 'a mod that does not need it does not install it');
my $plan = main::install_mod_plan($state, 'A-Top');
is($plan->{loader}{release}{version}, '0.2.0', 'a mod that needs it adds Hell2Pomegranate to the plan');

# Install with no question. Hell2Pomegranate goes in first.
write_file("$home/served.dylib", $loader);
unlink "$home/curl-log";
main::install_mod($state, 'A-Top');
ok(!$state->{dialog}, 'Install asks no question');
wait_tasks();
is(message(), '', '...and shows no error');
is(read_file("$app/$LIB"), $loader, 'the active library is Hell2Pomegranate');
is(read_file("$app/$ORIG"), $original, '...and the renamed file is the original');
ok(-f "$mods/plugins/A-Top/main.lua" && -f "$mods/plugins/B-Need/main.lua", 'the mod and the mod it needs are installed');
ok(-f "$data/library-originals/$depot-$manifest_id/" . sha256_hex($original) . '.dylib', 'the app keeps a copy of the original');
is(read_file("$data/loader-releases/0.2.0/libsdkencryptedappticket.dylib"), $loader, 'the app keeps the checked release file');
like(read_file("$data/loader-releases/0.2.0/release.json"), qr/"version" : "0\.2\.0"/, '...with a record of the release');
is(read_file("$home/curl-log"), "$release_url\n", 'it downloaded only the release file from GitHub');
is($state->{libraries}{state}, 'installed', 'the app checks the library again after the install');
is(main::open_change($data), undef, 'no change is left open');

# A later mod does not install Hell2Pomegranate again.
is(main::install_mod_plan($state, 'D-Direct')->{loader}, undef, 'when it is installed, a later mod does not add it');

# ---- Problems stop the whole install ----
sub fresh_mods {
    main::remove_folder($root, $mods) if -e $mods;
    make_folder($mods);
    fresh_game();
    main::remove_folder($data, "$data/loader-releases") if -e "$data/loader-releases";
    new_app();
}
fresh_mods();
write_file("$home/served.dylib", "X" x length $loader);
main::install_mod($state, 'D-Direct');
wait_tasks();
like(message(), qr/was not installed.*not correct/s, 'a wrong download stops the install and says why');
is(read_file("$app/$LIB"), $original, '...the library does not change');
ok(!-e "$mods/plugins/D-Direct", '...and the mod is not installed');
ok(!-e "$data/loader-releases/0.2.0/libsdkencryptedappticket.dylib", '...and the wrong file is not kept');
main::cancel_dialog($state);

write_file("$home/served.dylib", $loader);
write_file("$home/bad-signature", '');
main::install_mod($state, 'D-Direct');
wait_tasks();
like(message(), qr/signature/, 'a file with a bad signature stops the install');
ok(!-e "$mods/plugins/D-Direct", '...and the mod is not installed');
unlink "$home/bad-signature";
main::cancel_dialog($state);

$state->{info}{tested}{data} = undef;
main::install_mod($state, 'D-Direct');
like(message(), qr/needs Hell2Pomegranate.*signed list/s, 'without the signed list, the app says why it cannot install');
main::cancel_dialog($state);
$state->{info}{tested}{data} = tested();

$state->{libraries} = undef;
$state->{examining} = 1;
main::install_mod($state, 'D-Direct');
like(message(), qr/Still checking/, 'before the library check is complete, the app asks you to try again');
main::cancel_dialog($state);
$state->{examining} = 0;

$state->{libraries} = { state => 'needs_repair', can_change => 0, reason => 'Hell2Pomegranate is present, but the renamed original library is missing.' };
main::install_mod($state, 'D-Direct');
like(message(), qr/cannot be installed: Hell2Pomegranate is present/, 'a damaged Hell2Pomegranate install is not replaced');
main::cancel_dialog($state);
ok(!-e "$mods/plugins/D-Direct", '...and no mod is installed');

$state->{game} = undef;
main::install_mod($state, 'D-Direct');
like(message(), qr/Find Hades II/, 'without the game location, the app says to find the game');
main::cancel_dialog($state);
new_app();

# ---- An open game ----
ok((grep { $_ eq 'install' } card_buttons('C-Plain')), 'the card has Install while the game is closed');
game_open(1);
ok(!(grep { $_ eq 'install' } card_buttons('C-Plain')), 'the card has no Install while the game is open');
like(join("\n", @{ main::mod_card_question($state, main::mod_card_plan($state, 'C-Plain'))->{text} }), qr/Close Hades II/,
    '...and says to close the game');
game_open(0);

# ---- A swap that stopped is recovered ----
ok(main::is_game_library_root("$app/Contents/Frameworks"), 'the game library folder is a change root that the app knows');
ok(!main::is_game_library_root("$home/elsewhere/Contents/Frameworks"), '...but not a different folder');
main::save_change($data, { state => 'working', next => 0, steps => [], records => {}, staging => "$data/library-staging/1-1",
    root => "$app/Contents/Frameworks" });
main::check_change($state);
is($state->{change}{kind}, 'ready', 'an open change to the library can be recovered');
main::save_change($data, { state => 'none' });


# ---- Advanced: reinstall and uninstall ----
fresh_mods();
write_file("$home/served.dylib", $loader);
main::install_mod($state, 'D-Direct');
wait_tasks();
is(read_file("$app/$LIB"), $loader, 'test setup: Hell2Pomegranate and a mod are installed');
new_app();

# Reinstall puts a new copy of the release over the active library.
write_file("$app/$LIB", 'BROKEN hell2pomegranate-version: 0.2.0');
new_app();
is($state->{libraries}{state}, 'installed', 'a damaged build with the version mark is still Hell2Pomegranate');
main::reinstall_loader($state);
wait_tasks();
like(message(), qr/installed again/, 'Reinstall says that it is complete');
is(read_file("$app/$LIB"), $loader, '...the active library is the release again');
is(read_file("$app/$ORIG"), $original, '...and the renamed original does not change');
main::cancel_dialog($state);

# Reinstall also installs Hell2Pomegranate when it is not installed.
fresh_game();
new_app();
main::reinstall_loader($state);
wait_tasks();
is(read_file("$app/$LIB"), $loader, 'Reinstall installs Hell2Pomegranate when it is not there');
is(read_file("$app/$ORIG"), $original, '...with the original beside it');
main::cancel_dialog($state);

game_open(1);
main::reinstall_loader($state);
like(message(), qr/Close Hades II/, 'Reinstall does not start while the game is open');
main::cancel_dialog($state);
game_open(0);

# Uninstall asks first, with Cancel selected.
new_app();
write_file("$mods/config/D-Direct/settings.cfg", "keep\n");
main::ask_to_uninstall_all($state);
like(message(), qr/Remove H2MacMods and Hell2Pomegranate\?/, 'Uninstall asks first');
is_deeply([map { $_->{label} } main::dialog_buttons($state->{dialog})], ['Cancel', 'Remove', 'Remove with config'],
    '...with Cancel, Uninstall, and Uninstall and remove settings');
like(message(), qr/This removes Hell2Pomegranate and all mods, and puts the original game file back\./, '...and says what it removes from the game');
like(message(), qr/Then it removes the app, the Desktop shortcut, and the PATH line/, '...and from the Mac');
like(message(), qr/The config files stay, unless you select Remove with config\. The app data stays\. It has your save backups and your other profiles\./, '...and says what stays');
like(message(), qr/After the removal, the app opens this folder in Finder\./, '...and that Finder shows it after');
is($state->{dialog}{choice}, 'cancel', '...and Cancel is selected first');
main::cancel_dialog($state);
is(read_file("$app/$LIB"), $loader, 'Cancel changes nothing');

main::ask_to_uninstall_all($state);
$state->{deliberate} = 1;
main::use_dialog_button($state, 'confirm');
wait_tasks();
like(message(), qr/Hell2Pomegranate and all mods are removed/, 'Uninstall says that it is complete');
like(message(), qr/This copy of the app is not the installed copy/, '...says that a copy from the repository stays');
like(message(), qr/The app data folder is open in Finder: .*save backups and your other profiles/, '...and says where the app data is');
like(read_file("$home/open-log"), qr/^\Q$data\E$/m, '...and opens the app data folder in Finder');
ok(-d $data, '...and the app data stays');
is(read_file("$app/$LIB"), $original, '...the original library is active again');
ok(!-e "$app/$ORIG", '...the renamed original is gone');
ok(!-e "$mods/plugins/D-Direct", '...the mods are removed');
is(read_file("$mods/config/D-Direct/settings.cfg"), "keep\n", '...and settings stay');
is($state->{libraries}{state}, 'not_installed', '...and the app checks the library again');
main::cancel_dialog($state);

# Uninstall and remove settings moves the settings into the app data. It does not delete them.
write_file("$home/served.dylib", $loader);
main::install_mod($state, 'D-Direct');
wait_tasks();
main::cancel_dialog($state) if $state->{dialog};
new_app();
write_file("$mods/config/D-Direct/settings.cfg", "keep\n");
write_file("$mods/config/Old-Mod.cfg", "old\n");
main::ask_to_uninstall_all($state);
$state->{deliberate} = 1;
main::use_dialog_button($state, 'settings');
wait_tasks();
like(message(), qr/Hell2Pomegranate and all mods are removed.*config files are now in/s, 'Uninstall and remove settings says where the settings are');
is(read_file("$app/$LIB"), $original, '...puts the original library back');
ok(!-e "$mods/plugins/D-Direct", '...removes the mods');
ok(!-e "$mods/config/D-Direct" && !-e "$mods/config/Old-Mod.cfg", '...and no settings stay in the mod folder');
opendir my $moved_dh, "$data/removed-settings" or die $!;
my ($moved) = grep { !/^\./ } readdir $moved_dh;
closedir $moved_dh;
is(read_file("$data/removed-settings/$moved/D-Direct/settings.cfg"), "keep\n", '...but keeps a copy of each in the app data');
is(read_file("$data/removed-settings/$moved/Old-Mod.cfg"), "old\n", '...including settings of mods that are not installed');
main::cancel_dialog($state);

# ---- The installed copy removes itself, the shortcut, and the PATH line ----
{
    no warnings 'once';
    local $ENV{SHELL} = '/bin/zsh';
    my $bin = "$home/.local/bin";
    my $installed = "$bin/h2macmods";
    my $app_text = "#!/usr/bin/perl\n# Manage Hades II mods on a Mac.\nour \$APP_VERSION = '0.3.1';\n";
    my $shortcut = "$home/Desktop/H2MacMods.command";
    my $rc = "$home/.zshrc";
    my $setup = sub {
        write_file($installed, $app_text);
        write_file("$installed.previous", $app_text);
        write_file("$installed.previous.json", "{}\n");
        write_file($shortcut, $main::SHORTCUT_TEXT);
        write_file($rc, "alias ll='ls -l'\n\n$main::PATH_LINE_LABEL\n$main::PATH_LINE\n");
        new_app();
        $state->{running_path} = main::running_app_path($installed);
    };
    $setup->();
    main::ask_to_uninstall_all($state);
    $state->{deliberate} = 1;
    main::use_dialog_button($state, 'confirm');
    wait_tasks();
    like(message(), qr/Removed the app at .*\.local\/bin\/h2macmods/, 'the installed copy says that it removed the app');
    ok(!-e $installed && !-e "$installed.previous" && !-e "$installed.previous.json", '...the app and its previous copy are gone');
    ok(!-e $shortcut, '...the Desktop shortcut is gone');
    like(message(), qr/Removed the shortcut at/, '...and the message says so');
    is(read_file($rc), "alias ll='ls -l'\n", '...the PATH line is gone and the other settings stay');
    ok(-e "$rc.h2macmods-bak", '...with a copy of the earlier file');
    unlink "$rc.h2macmods-bak";
    like(message(), qr/Removed the PATH line from .*\.zshrc/, '...and the message says so');
    unlike(message(), qr/not the installed copy/, '...it does not say that this copy stays');
    like(message(), qr/H2MacMods closes when you close this message/, '...and says that the app closes');
    ok(!$state->{quit}, 'the app stays open while the message shows');
    main::cancel_dialog($state);
    ok($state->{quit}, '...and closes when the user closes the message');

    # A changed shortcut, an unknown file at the install path, and a PATH line that the app cannot change stay.
    $setup->();
    write_file($shortcut, "#!/bin/sh\necho mine\n");
    write_file($installed, "#!/bin/sh\necho not the app\n");
    $state->{running_path} = '/somewhere/else/h2macmods';
    # All the names for a copy of the settings file are in use, so the app cannot change it.
    my @copies = ("$rc.h2macmods-bak", map { "$rc.h2macmods-bak-$_" } 2 .. 100);
    write_file($_, '') for @copies;
    main::ask_to_uninstall_all($state);
    $state->{deliberate} = 1;
    main::use_dialog_button($state, 'confirm');
    wait_tasks();
    is(read_file($shortcut), "#!/bin/sh\necho mine\n", 'a changed shortcut stays');
    like(message(), qr/is not the shortcut that H2MacMods made, so it stays/, '...and the message says so');
    is(read_file($installed), "#!/bin/sh\necho not the app\n", 'a file at the install path that is not h2macmods stays');
    like(message(), qr/is not H2MacMods\. It was not removed\..*delete .*\.local\/bin\/h2macmods yourself/s, '...and the message tells what to do');
    like(message(), qr/delete these two lines from .*\.zshrc:\n\Q$main::PATH_LINE_LABEL\E\n\Q$main::PATH_LINE\E/,
        'a PATH line that the app cannot remove gets the manual step');
    unlike(message(), qr/closes when you close/, '...and the app does not close');
    main::cancel_dialog($state);
    ok(!$state->{quit}, '...after the message');
    unlink $_ for $shortcut, $installed, $rc, @copies;

    # The shell is different since the install: the app removes the line from each file that the installer can change.
    $setup->();
    local $ENV{SHELL} = '/bin/bash';
    my $bash = "$home/.bash_profile";
    write_file($bash, "export EDITOR=vi\n\n$main::PATH_LINE_LABEL\n$main::PATH_LINE\n");
    write_file("$home/.profile", "$main::PATH_LINE\n");
    unlink "$home/open-log";
    main::ask_to_uninstall_all($state);
    $state->{deliberate} = 1;
    main::use_dialog_button($state, 'confirm');
    wait_tasks();
    is(read_file($rc), "alias ll='ls -l'\n", 'with bash, the PATH line in .zshrc is also gone');
    is(read_file($bash), "export EDITOR=vi\n", '...and the line in .bash_profile is gone');
    is(read_file("$home/.profile"), "$main::PATH_LINE\n", '...but a line that the user wrote stays');
    like(message(), qr/Removed the PATH line from .*\.zshrc.*Removed the PATH line from .*\.bash_profile/s, '...and the message names each file');
    main::cancel_dialog($state);

    # If Finder cannot open the folder, the message still gives its path.
    $setup->();
    my $open = $main::COMMANDS{open};
    $main::COMMANDS{open} = make_command('open-fails', 'exit 1;');
    main::ask_to_uninstall_all($state);
    $state->{deliberate} = 1;
    main::use_dialog_button($state, 'confirm');
    wait_tasks();
    like(message(), qr/The app data stays in \Q$data\E\. It has your save backups and your other profiles\./, 'if Finder cannot open the folder, the message gives its path');
    main::cancel_dialog($state);
    $main::COMMANDS{open} = $open;
    unlink glob(qq{"$home/.zshrc.h2macmods-bak*" "$home/.bash_profile.h2macmods-bak*"}), $shortcut, $installed, $rc, $bash, "$home/.profile";
    $state->{quit} = 0;
}
fresh_game();
write_file("$home/served.dylib", $loader);

# With Hell2Pomegranate present but no original beside it, the app does not change the game.
write_file("$app/$LIB", $loader);
unlink "$app/$ORIG";
new_app();
main::ask_to_uninstall_all($state);
like(message(), qr/original game file that it replaced is missing/, 'Uninstall stops when the original is missing');
is(read_file("$app/$LIB"), $loader, '...and does not change the library');
main::cancel_dialog($state);
fresh_game();

done_testing();
