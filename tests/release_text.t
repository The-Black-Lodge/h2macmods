# A release app file has its English text inside it. These tests build one from the real files and run its
# self-check from a folder with no language file. No game, Steam, or internet.
use strict;
use warnings;
use Cwd ();
use File::Basename ();
use File::Copy ();
use File::Path ();
use IPC::Open3 ();
use Symbol ();
use Test::More;
use SafeTest qw(setup write_file read_file);

my $root = setup();
my $repo = Cwd::realpath(File::Basename::dirname(__FILE__) . '/..');

{
    package main;
    no warnings qw(once redefine);
    my $loaded = do "$repo/make-release";
    die $@ || "Can't load make-release: $!\n" unless $loaded;
}

# Runs the self-check of an app file in a clean environment. Returns the exit code and the text it printed.
sub self_check {
    my ($app) = @_;
    my $err = Symbol::gensym();
    my $pid = IPC::Open3::open3(my $in, my $out, $err, '/usr/bin/env', '-i', "HOME=$root/home", '/usr/bin/perl', $app, '--self-check');
    close $in;
    my $text = do { local $/; (<$out> // '') . (<$err> // '') };
    waitpid $pid, 0;
    return ($? >> 8, $text);
}

my $app = read_file("$repo/h2macmods");
my $english = read_file("$repo/localization.en.json");
my $release = main::set_app_language(main::set_app_version(main::join_app_parts($app, $repo), '0.1.0-test.1'), $english);
is(main::join_app_parts($app, $repo), SafeTest::app_source(), 'make-release joins the parts the same way as the tests');
unlike($release, qr/\@APP_PARTS|^# ---- App parts/m, '...and the release does not read code from other files');

# A release works with nothing beside it.
File::Path::make_path("$root/release", "$root/checkout");
write_file("$root/release/h2macmods", $release);
chmod 0755, "$root/release/h2macmods" or die $!;
my ($code, $text) = self_check("$root/release/h2macmods");
is($code, 0, 'a release app passes its self-check with no language file beside it');
like($text, qr/h2macmods 0\.1\.0-test\.1 self-check ok/, '...and prints its version');
is(main::app_language($release), $english, 'the text inside the release is the English file');

# The text inside the app is used, not a file beside it.
write_file("$root/release/localization.en.json", '{');
($code, $text) = self_check("$root/release/h2macmods");
is($code, 0, 'a damaged file beside a release app does not matter');

# A checkout reads the file beside it.
write_file("$root/checkout/h2macmods", $app);
chmod 0755, "$root/checkout/h2macmods" or die $!;
($code, $text) = self_check("$root/checkout/h2macmods");
isnt($code, 0, 'a checkout copy with no parts beside it stops');
like($text, qr/The app part lib\/constants\.pl is missing\./, '...and names the missing part');
File::Path::make_path("$root/checkout/lib");
File::Copy::copy($_, "$root/checkout/lib/" . File::Basename::basename($_)) or die $! for glob qq{"$repo/lib/*.pl"};
($code, $text) = self_check("$root/checkout/h2macmods");
isnt($code, 0, 'a checkout copy with no language file stops');
like($text, qr/The English language file is missing\./, '...and says the file is missing');
unlike($text, qr/self-check ok/, '...and does not say that it is ok');
write_file("$root/checkout/localization.en.json", $english);
($code, $text) = self_check("$root/checkout/h2macmods");
is($code, 0, 'a checkout copy passes with the file beside it');
write_file("$root/checkout/localization.en.json", '{');
($code, $text) = self_check("$root/checkout/h2macmods");
isnt($code, 0, 'a checkout copy with a damaged file stops');
like($text, qr/damaged/, '...and says the file is damaged');

# A release build must have its parts inside it. A file with the version of a release never reads them from lib/.
{
    my $unjoined = main::set_app_version($app, '0.1.0-test.1');
    File::Path::make_path("$root/release/lib");
    File::Copy::copy($_, "$root/release/lib/" . File::Basename::basename($_)) or die $! for glob qq{"$repo/lib/*.pl"};
    write_file("$root/release/h2macmods", $unjoined);
    ($code, $text) = self_check("$root/release/h2macmods");
    isnt($code, 0, 'a release version without its parts inside it stops, even with lib/ beside it');
    like($text, qr/does not have its parts/, '...and says why');
}

# A release with damaged text inside it fails its self-check, so an update does not replace the old app.
{
    (my $bad = $release) =~ s/(<<'H2MACMODS_ENGLISH';\n).*?(^H2MACMODS_ENGLISH$)/$1\{\n$2/ms or die "The test cannot change the text.\n";
    write_file("$root/release/h2macmods", $bad);
    ($code, $text) = self_check("$root/release/h2macmods");
    isnt($code, 0, 'a release with damaged English text fails its self-check');
    like($text, qr/damaged/, '...and says the text is damaged');
}

done_testing();
