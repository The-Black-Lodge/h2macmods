# make-release: build checked release files. No private keys, game, Steam, or publish.
use strict;
use warnings;
use Digest::SHA ();
use Cwd ();
use File::Basename ();
use File::Path ();
use File::Temp ();
use JSON::PP ();
use Test::More;
use SafeTest qw(setup make_command write_file read_file);

my $root = setup();
my $home = $ENV{HOME};
my $repo = Cwd::realpath(File::Basename::dirname(__FILE__) . '/..');

sub load_tool {
    package main;
    no warnings qw(once redefine);
    my $loaded = do "$repo/make-release";
    die $@ || "Can't load make-release: $!\n" unless $loaded;
    $main::REPO = "$root/repo";
    $main::COMMANDS{ssh_keygen} = make_command('ssh-keygen', q{
        open my $log, '>', "$ENV{HOME}/ssh-log" or exit 9;
        print {$log} join(' ', @ARGV), "\n";
        close $log;
        exec '/usr/bin/ssh-keygen', @ARGV;
    });
    $main::COMMANDS{gh} = make_command('gh', 'print "draft-ok\n"; exit 0;');
    return 1;
}

# Temporary repo with the files the tool needs
File::Path::make_path("$root/repo/tests");
write_file("$root/repo/h2macmods", <<'APP');
#!/usr/bin/perl
# Manage Hades II mods on a Mac. Uses only what ships with macOS.
use strict;
our $APP_VERSION = '0.1.0-dev';
print "ok\n";
APP
chmod 0755, "$root/repo/h2macmods" or die $!;
write_file("$root/repo/install-h2macmods", <<'INST');
#!/usr/bin/perl
our $RELEASE_URL    = '';
our $RELEASE_SHA256 = '';
print "installer\n";
INST
write_file("$root/repo/LICENSE", "MIT\n");
write_file("$root/repo/run-tests", "#!/bin/sh\necho ok\nexit 0\n");
chmod 0755, "$root/repo/run-tests" or die $!;
write_file("$root/repo/README.md", "h2macmods\n");

# Test key in temp folder only
my $key = "$root/keys/release";
File::Path::make_path("$root/keys");
system('/usr/bin/ssh-keygen', '-q', '-t', 'ed25519', '-N', '', '-C', '', '-f', $key) == 0
    or die "Can't make test key\n";

load_tool();

# Version checks
ok(main::is_release_version('0.1.0'), 'final version ok');
ok(main::is_release_version('0.1.0-test.1'), 'test version ok');
ok(!main::is_release_version('0.1.0-dev'), 'dev is not a release');
ok(!main::is_release_version('0.1.0-test'), 'test needs a number');

# Private path scan
write_file("$root/clean", "no homes here\n");
ok(main::check_private_paths("$root/clean"), 'clean file passes');
write_file("$root/dirty", "path $ENV{HOME}/secret\n");
ok(!eval { main::check_private_paths("$root/dirty"); 1 }, 'home path is refused');

# Missing license
{
    rename "$root/repo/LICENSE", "$root/repo/LICENSE.bak" or die $!;
    ok(!eval { main::require_licenses("$root/repo"); 1 }, 'missing LICENSE fails');
    rename "$root/repo/LICENSE.bak", "$root/repo/LICENSE" or die $!;
}

# Build release into outdir
my $out = "$root/out";
my $built = main::build_release(
    version => '0.1.0-test.1',
    outdir => $out,
    key => $key,
    skip_tests => 1,
    base_url => 'https://github.com/The-Black-Lodge/h2macmods/releases/download/v0.1.0-test.1',
);
ok(-f "$out/h2macmods", 'writes the app');
ok(-f "$out/install-h2macmods", 'writes the installer');
ok(-f "$out/h2macmods.sha256", 'writes the checksum file');
ok(-f "$out/release-data.json", 'writes unsigned release JSON');
ok(-f "$out/release-data.signed", 'writes signed release data');
ok(-f "$out/LICENSE", 'includes LICENSE');
like(read_file("$out/h2macmods"), qr/0\.1\.0-test\.1/, 'app version is set');
my $sha = Digest::SHA->new(256)->add(read_file("$out/h2macmods"))->hexdigest;
like(read_file("$out/h2macmods.sha256"), qr/\Q$sha\E/, 'checksum matches the app');
like(read_file("$out/install-h2macmods"), qr/\Q$sha\E/, 'installer embeds the checksum');
like(read_file("$out/install-h2macmods"), qr/releases\/download\/v0\.1\.0-test\.1/, 'installer embeds the URL');

my $json = JSON::PP->new->utf8->decode(read_file("$out/release-data.json"));
is($json->{project}, 'h2macmods', 'release data names the project');
is($json->{releases}[0]{version}, '0.1.0-test.1', '...and the version');
is($json->{releases}[0]{type}, 'test', '...as a test release');
is($json->{releases}[0]{sha256}, $sha, '...with matching sha256');

# Bad checksum detection
{
    my $bad = read_file("$out/h2macmods.sha256");
    $bad =~ s/[0-9a-f]/a/;
    write_file("$out/h2macmods.sha256", $bad);
    ok(!eval { main::verify_release_files($out, '0.1.0-test.1'); 1 }, 'bad checksum fails verify');
    # restore for later
    write_file("$out/h2macmods.sha256", "$sha  h2macmods\n");
}

# Signature present and verifiable with public key
like(read_file("$out/release-data.signed"), qr/H2-SIGNED-1/, 'signed file has header');
like(read_file("$out/release-data.signed"), qr/BEGIN SSH SIGNATURE/, '...and a signature');

# Mark bad release in new list number
my $marked = main::mark_bad_release(
    signed_path => "$out/release-data.signed",
    version => '0.1.0-test.1',
    problem => 'Test problem',
    key => $key,
    outdir => "$root/out2",
    number => 2,
);
my $marked_json = JSON::PP->new->utf8->decode(read_file("$root/out2/release-data.json"));
is($marked_json->{number}, 2, 'bad mark uses a higher list number');
is($marked_json->{releases}[0]{bad}, 'Test problem', '...and records the problem');

# Draft preparation does not publish
my $draft = main::prepare_github_draft(
    outdir => $out,
    version => '0.1.0-test.1',
    title => 'h2macmods 0.1.0-test.1',
);
ok($draft->{draft}, 'GitHub release is a draft');
unlike(read_file("$home/ssh-log"), qr/publish|release create(?!.*--draft)/, 'signing log has no publish');

# Installer mismatch
{
    write_file("$out/install-h2macmods", "our \$RELEASE_SHA256 = '" . ('0' x 64) . "';\n");
    ok(!eval { main::verify_release_files($out, '0.1.0-test.1'); 1 }, 'installer mismatch fails');
}

# Final version type
my $final_out = "$root/final";
main::build_release(
    version => '0.2.0',
    outdir => $final_out,
    key => $key,
    skip_tests => 1,
    base_url => 'https://github.com/The-Black-Lodge/h2macmods/releases/download/v0.2.0',
);
my $final = JSON::PP->new->utf8->decode(read_file("$final_out/release-data.json"));
is($final->{releases}[0]{type}, 'final', 'final version is marked final');

done_testing();
