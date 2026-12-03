# Finding the game, with made-up Steam libraries. Nothing here reads the real Steam folders.
use strict;
use warnings;
use Test::More;
use File::Basename ();
use POSIX ();
use Time::HiRes ();
use SafeTest qw(setup load_app make_command make_folder read_file write_file special_names tree);

my $root = setup();
my $home = "$root/home";
load_app(
    pgrep  => make_command('pgrep', 'exit(-e "$ENV{HOME}/game-open" ? 0 : 1);'),
    plutil => make_command('plutil', 'exec "/usr/bin/plutil", @ARGV;'),
);
sub error { my ($code) = @_; return eval { $code->(); 1 } ? 'no error' : $@ }

# ---- Steam's text format ----
sub parse { return main::parse_vdf($_[0]) }
is_deeply(parse(qq{\xEF\xBB\xBF// a comment\r\n"A"\r\n{\r\n\t"b"\t\t"1" // another\n "c" { "d" "" } }\n"e""f"}),
    [['A', [['b', '1'], ['c', [['d', '']]]]], ['e', 'f']], 'reads sections, comments, and different spaces');
is(parse('"a" "{ } // \"x\" \\\\n \\n"')->[0][1], qq({ } // "x" \\n \n), 'quoted text can have any characters, and each code is read once');
for my $bytes ("caf\xc3\xa9", "cafe\xcc\x81", "\xff") {
    is(parse(qq{"a" "$bytes"})->[0][1], $bytes, 'text stays exactly the same');
}
is_deeply(parse(''), [], 'an empty file has no data');
for my $bad ('"a"', '"a" {', '}', '"a" "b" }', '{ }', '"a" "b', '"a" "b\\', '"a" "\\x"', 'a "b"', '"a" b', '"a" [$WIN32] "b"', '#base "x"', '"#include" "x"',
    "\"a\" \"b\0\"", '"a" {' x 40 . '}' x 40, '"a" { "b" }', '"a" "' . 'x' x 1_100_000 . '"') {
    like(error(sub { parse($bad) }), qr/cannot read a Steam file/, 'does not guess: ' . (substr($bad, 0, 25) =~ s/\0/?/r));
}
my $list = parse('"a" "1" "B" "2" "b" "3" "c" { }');
is(main::vdf_value($list, 'A'), '1', 'capitals in names do not matter');
is(main::vdf_value($list, 'z'), undef, 'a name can be missing');
like(error(sub { main::vdf_value($list, 'b') }), qr/more than one b/, 'two of the same name are an error');
like(error(sub { main::vdf_text($list, 'c') }), qr/not correct/, 'a section is not text');

# ---- A made-up Steam ----
my ($steam, $number);
sub escape { return $_[0] =~ s/([\\"])/\\$1/gr }
sub libraries { my (@paths) = @_; my $n = 0; write_file("$steam/steamapps/libraryfolders.vdf", qq("libraryfolders"\n{\n) . join('', map { '"' . $n++ . '" { "path" "' . escape($_) . qq(" "apps" { "1" "2" } }\n) } @paths) . '}') }
sub acf {
    my (%v) = (appid => '1145350', installdir => 'Hades II', StateFlags => '4', buildid => '100', TargetBuildID => '100', depot => '1145355', manifest => '6074399018039939872', @_);
    my ($depot, $manifest) = delete @v{qw(depot manifest)};
    return qq("AppState" { "LastOwner" "PRIVATE-ACCOUNT" ) . join(' ', map { '"' . $_ . '" "' . escape($v{$_}) . '"' } grep { defined $v{$_} } sort keys %v)
        . ($depot ? qq( "InstalledDepots" { "1" { "manifest" "5" } "$depot" { ) . (defined $manifest ? qq("manifest" "$manifest" ) : '') . '} }' : '') . ' }';
}
sub plist { my ($id, $version) = @_; return qq{<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>$id</string><key>CFBundleShortVersionString</key><string>$version</string></dict></plist>} }
sub install {
    my ($library, %acf) = @_;
    my $folder = defined $acf{installdir} && $acf{installdir} =~ m{\A[^/]+\z} && $acf{installdir} !~ /\A\.+\z/ ? $acf{installdir} : 'Hades II';
    write_file("$library/steamapps/appmanifest_1145350.acf", acf(%acf));
    write_file("$library/steamapps/common/$folder/Hades II.app/Contents/Info.plist", plist('com.supergiantgames.macos.hades2', '1.143476'));
    write_file("$library/steamapps/common/$folder/Hades II.app/Contents/MacOS/Hades II", 'game');
    return "$library/steamapps/common/$folder/Hades II.app";
}
sub fresh { $steam = "$home/steam-" . ++$number; make_folder($_) for $steam, "$steam/steamapps"; return $steam }
sub find { return main::find_games($steam) }
sub apps { return join ' | ', map { $_->{app} } @{ find()->{games} } }

# ---- One copy, in any library ----
my $app = install(fresh());
my $before = tree($steam);
my ($game) = @{ find()->{games} };
is($game->{app}, $app, "finds the game in Steam's own folder, even without a list of libraries");
is_deeply([@$game{qw(depot manifest build flags target)}], [qw(1145355 6074399018039939872 100 4 100)], '...and its version and state');
is($game->{manifest}, '6074399018039939872', 'a long ID is never rounded');
is(main::game_version($game), '1.143476', "...and the game's own version");
ok(!grep({ defined && /PRIVATE/ } values %$game), 'the account is never included');
is_deeply(tree($steam), $before, 'nothing changes');

fresh();
$app = install("$home/drive-$number");
libraries($steam, "$home/drive-$number");
is(apps(), $app, 'finds the game in a different library, even if the list of apps does not have it');
for my $name (special_names()) {
    next if length $name > 100;
    fresh();
    my $library = "$home/lib-$number/$name";
    $app = install($library, installdir => "Game $name");
    libraries($steam, $library);
    is(apps(), $app, 'finds the game in: ' . substr $name, 0, 20);
    is(eval { main::find_game_at($app)->{app} }, $app, '...also when the user gives that location');
}
fresh();
write_file("$steam/steamapps/libraryfolders.vdf", qq{"LibraryFolders" { "TimeNextStatsReport" "5" "1" "$home/old-style" }});
$app = install("$home/old-style");
is(apps(), $app, 'reads the older form of the list');

# ---- Missing drives, and lists that can't be read ----
fresh();
$app = install($steam);
make_folder("$home/empty-mount");
libraries($steam, "$home/not-connected", "$home/empty-mount");
my $found = find();
is_deeply($found->{unavailable}, ["$home/not-connected", "$home/empty-mount"], 'a missing drive, or an empty folder where it was, is not available');
is($found->{games}[0]{app}, $app, '...but other libraries still work');
ok(!-e "$home/not-connected" && !%{ tree("$home/empty-mount") }, '...and no folders are made');
for my $bad ('"libraryfolders" {', '"libraryfolders" "x"', '"libraryfolders" { "0" { "path" "relative" } }', '"libraryfolders" { "0" { } }',
    '"libraryfolders" { "0" { "path" "/a" "path" "/b" } }', '"x" "y"') {
    write_file("$steam/steamapps/libraryfolders.vdf", $bad);
    $found = find();
    is(scalar @{ $found->{problems} }, 1, "a list that can't be read is a problem: $bad");
    is(scalar @{ $found->{games} }, 1, "...but Steam's own folder is still checked");
}
fresh();
is_deeply(find(), { games => [], unavailable => [], problems => [] }, 'no game');
$steam = "$home/no-steam";
is_deeply(find(), { games => [], unavailable => [$steam], problems => [] }, 'no Steam');
ok(!-e $steam, '...which is not made');

# ---- More than one copy ----
fresh();
my @apps = map { install($_) } $steam, "$home/second-$number";
symlink "$home/second-$number", "$home/link-$number" or die $!;
libraries($steam, "$home/second-$number", "$home/link-$number", $steam);
is(apps(), join(' | ', @apps), 'finds every copy, but only once for each');

# ---- Copies that can't be confirmed ----
sub rejects {
    my ($name, $error, $change, %acf) = @_;
    fresh();
    $app = install($steam, %acf);
    $change->() if $change;
    my $found = find();
    is(scalar @{ $found->{games} }, 0, "$name: not used");
    like("@{ $found->{problems} }", $error, "$name: says why");
    unlike("@{ $found->{problems} }", qr/PRIVATE/, "$name: without private data");
}
rejects('a different app ID', qr/record is not correct/, undef, appid => '1145360');
rejects('the folder ' . ($_ eq '' ? '(empty)' : $_ =~ s/\n/?/r), qr/folder is not safe/, undef, installdir => $_) for '', '.', '..', '../x', '/x', 'a/b';
rejects('no folder', qr/folder is not safe/, undef, installdir => undef);
rejects('no depots', qr/not the Mac version from Steam/, undef, depot => undef);
rejects('the Windows depot', qr/not the Mac version from Steam/, undef, depot => '1145351');
rejects('no manifest', qr/version is not clear/, undef, manifest => undef);
rejects("the manifest '$_'", qr/version is not clear/, undef, manifest => $_) for '', '0', '-1', 'x', '1' x 21;
rejects('a different bundle ID', qr/not the Mac version of Hades II/, sub { write_file("$app/Contents/Info.plist", plist('com.example.other', '1')) });
rejects('a damaged Info.plist', qr/cannot read the version data/, sub { write_file("$app/Contents/Info.plist", 'x') });
rejects('missing files', qr/files are not there/, sub { unlink "$app/Contents/MacOS/Hades II" or die $! });
rejects('a missing game', qr/files are not there/, sub { main::remove_folder(File::Basename::dirname($app), $app) });
rejects('a game outside its library', qr/not in its Steam library/, sub {
    rename $app, "$home/outside-$number" or die $!;
    symlink "$home/outside-$number", $app or die $!;
});
rejects('two values for one name', qr/more than one buildid/, sub { write_file("$steam/steamapps/appmanifest_1145350.acf", acf() =~ s/("buildid")/$1 "5" $1/r) });
rejects('a damaged record', qr/cannot read a Steam file/, sub { write_file("$steam/steamapps/appmanifest_1145350.acf", substr acf(), 0, 60) });
rejects('a record that is too large', qr/too large/, sub { write_file("$steam/steamapps/appmanifest_1145350.acf", acf() . ' ' x 1_100_000) });
rejects('a record that is a pipe', qr/not a file/, sub { unlink "$steam/steamapps/appmanifest_1145350.acf" or die $!; POSIX::mkfifo("$steam/steamapps/appmanifest_1145350.acf", 0600) or die $! });
rejects('a record that cannot be opened', qr/Cannot open a Steam file/, sub { chmod 0000, "$steam/steamapps/appmanifest_1145350.acf" or die $! });
fresh();
write_file("$steam/steamapps/common/Hades II/Hades II.app/Contents/Info.plist", plist('com.supergiantgames.macos.hades2', '1'));
is(apps(), '', "a game without a Steam record isn't the Steam version");

# ---- A location from the user ----
fresh();
$app = install($steam);
(my $folder = $app) =~ s{/[^/]+\z}{};
for my $path ($app, "$app/", $folder, $steam, "$steam/steamapps", "$steam/steamapps/common") {
    is(eval { main::find_game_at($path)->{app} } || $@, $app, 'finds it from: ' . substr $path, length $home);
}
write_file("$steam/steamapps/common/Other/Hades II.app/Contents/Info.plist", plist('com.supergiantgames.macos.hades2', '1'));
like(error(sub { main::find_game_at("$steam/steamapps/common/Other/Hades II.app") }), qr/different copy/, 'a different copy in the same library is not the same one');
for my $path ('relative', '', '/', $home, "$home/none", "$steam\n", '~/Steam') {
    like(error(sub { main::find_game_at($path) }), qr/full path|cannot find the Steam version|Give the/, 'not a location: ' . ($path =~ s/\n/?/r =~ s/^\Q$home\E//r));
}
write_file("$steam/steamapps/appmanifest_1145350.acf", acf(depot => '1'));
like(error(sub { main::find_game_at($app) }), qr/not the Mac version from Steam/, "giving a location doesn't skip any checks");

# ---- Whether Steam is ready ----
for my $test (['4', '100', '100', 1], ['4', '100', undef, 1], ['4', '100', '101', 0], ['4', '100', '0', 0], ['4', undef, '100', 0], ['4', 'x', 'x2', 0],
    map({ [$_, '100', '100', 0] } '', '0', '2', '6', '8', '132', '1026', '1028', '04', 'x', undef)) {
    my ($flags, $build, $target, $ready) = @$test;
    fresh();
    install($steam, StateFlags => $flags, buildid => $build, TargetBuildID => $target);
    my ($game) = @{ find()->{games} };
    my $name = join ' ', map { defined ? "'$_'" : 'missing' } $flags, $build, $target;
    is(main::game_busy($game) ? 0 : 1, $ready, ($ready ? 'ready: ' : 'not ready: ') . $name);
    is(error(sub { main::check_game_ready($game) }) eq 'no error' ? 1 : 0, $ready, '...also just before a change');
}
my %changes = (
    'a new version'       => sub { write_file("$steam/steamapps/appmanifest_1145350.acf", acf(manifest => '5')) },
    'a new folder'        => sub { install($steam, installdir => 'Moved') },
    'a replaced game'     => sub { rename $app, "$app.old" or die $!; install($steam) },
    'a removed game'      => sub { unlink "$steam/steamapps/appmanifest_1145350.acf" or die $! },
    'a drive that is gone' => sub { rename $steam, "$steam-gone" or die $! },
    'a Steam update'      => sub { write_file("$steam/steamapps/appmanifest_1145350.acf", acf(StateFlags => '1030', TargetBuildID => '101')) },
    'the game opens'      => sub { write_file("$home/game-open", '') },
);
for my $name (sort keys %changes) {
    fresh();
    $app = install($steam);
    ($game) = @{ find()->{games} };
    is(main::check_game_ready($game)->{app}, $app, "ready before: $name");
    $changes{$name}->();
    like(error(sub { main::check_game_ready($game) }), qr/changed|not in its Steam library|Steam (?:must|has)|Hades II is open/, "...but not after");
    ok(!-e $steam, '...and the missing folder is not made') if $name =~ /gone/;
    unlink "$home/game-open";
}

# ---- In the app ----
my ($state, $data) = (undef, "$home/data");
sub new_app { $state = main::new_state(root => "$root/mods", data_root => $data, cache_root => "$home/cache", steam_root => $steam); main::find_game($state); finish() }
sub finish { my $end = time + 10; while (@{ $state->{tasks} } && time < $end) { main::check_tasks($state->{tasks}); Time::HiRes::sleep(0.01) } }
sub lines { my ($screen) = @_; return join "\n", map { $_->{text} } main::menu_items({ %$state, screens => [{ name => $screen }] }) }
sub item { my ($pattern) = @_; $state->{screens} = [{ name => 'setup' }]; my ($found) = grep { $_->{text} =~ $pattern } main::menu_items($state); return $found }

$state = main::new_state(root => "$root/mods", data_root => $data, cache_root => "$home/cache", steam_root => $steam);
like(main::describe_game($state), qr/not examined/, 'at first, the game is not examined');
fresh();
$app = install($steam);
new_app();
like(main::describe_game($state), qr/version 1\.143476, Steam build 100\. Steam is ready\./, 'one copy is used automatically');
like(lines('setup'), qr/\[ok\] Hades II: \Q$app\E/, '...and Setup shows its location with [ok]');
like(lines('setup'), qr/Version 1\.143476\. Steam build 100/, '...and shows the version under it');
ok(!-e "$data/game.json", "...but isn't saved as the user's choice");
write_file("$steam/steamapps/appmanifest_1145350.acf", acf(StateFlags => '6'));
new_app();
like(main::describe_game($state), qr/Steam must complete its work/, 'the app says if Steam is busy');

@apps = map { install($_) } fresh(), "$home/two-$number";
my $second = "$home/two-$number";
libraries($steam, $second);
new_app();
is($state->{game}, undef, 'with two copies, the app does not choose');
like(main::describe_game($state), qr/more than one copy/, '...and says so');
is(() = lines('setup') =~ /Use this copy: /g, 2, '...and Setup shows both');
item(qr/Use this copy: \Q$apps[1]\E/)->{run}->();
is($state->{game}{app}, $apps[1], 'the user can choose one');
new_app();
is($state->{game}{app}, $apps[1], '...which is remembered');
rename $second, "$second-gone" or die $!;
new_app();
is($state->{game}, undef, "if it's gone, the app asks again instead of using the other one");
like(lines('setup'), qr/not available: \Q$second\E/, '...and shows the missing library');
like(main::describe_game($state), qr/found a copy, but could not check all/, '...without saying that the game is not there');
ok(!-e $second, '...or making its folder');
rename "$second-gone", $second or die $!;
unlink "$data/game.json", "$data/game.json.backup";
libraries($steam, "$home/never");
new_app();
is($state->{game}, undef, 'if a library is missing, it could have another copy, so the app asks');

# Entering a location
fresh();
new_app();
like(main::describe_game($state), qr/not found\. Open Setup/, 'the app says if it finds nothing');
$app = install("$home/elsewhere \xc3\xa9");
item(qr/Enter the location/)->{run}->();
ok($state->{field}, 'the user can enter a location');
my $typed = $app;
utf8::decode($typed);
main::handle_field($state, \"$typed\r\n");
ok($state->{field}, "a pasted new line isn't Enter");
ok(!grep({ $_->{text} =~ /checking a location/ } @{ $state->{activity} }), '...so nothing starts');
main::handle_field($state, "\r");
finish();
is($state->{game} && $state->{game}{app}, $app, '...but Enter uses the location, with its exact name');
new_app();
is($state->{game} && $state->{game}{app}, $app, "...and it's remembered, even if it isn't in Steam's list");
item(qr/Enter the location/)->{run}->();
main::handle_field($state, \"/none");
main::handle_field($state, "\e");
ok(!grep({ $_->{text} =~ /checking a location/ } @{ $state->{activity} }), 'Esc closes the field without using it');
item(qr/Enter the location/)->{run}->();
main::handle_field($state, $_) for qw(/ n o), "\r";
finish();
like($state->{message}, qr/cannot find the Steam version/, 'a wrong location gives the reason');
is($state->{game}{app}, $app, '...and keeps the current copy');
ok(read_file("$data/game.json") !~ /PRIVATE/, 'nothing private is saved');

done_testing();
