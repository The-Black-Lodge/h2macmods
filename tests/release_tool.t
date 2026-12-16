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
our $EMBEDDED_ENGLISH = undef;
print "ok\n";
APP
chmod 0755, "$root/repo/h2macmods" or die $!;
write_file("$root/repo/install-h2macmods", <<'INST');
#!/usr/bin/perl
our $RELEASE_URL    = '';
our $RELEASE_SHA256 = '';
print "installer\n";
INST
write_file("$root/repo/localization.en.json", qq({\n  "mods": {"count": {"one": "1 mod", "other": "{count} mods"}},\n  "screen": {"mods": "Mods"}\n}\n));
File::Path::make_path("$root/repo/data");
write_file("$root/repo/data/compatibility.json", qq({"date": "2026-01-15", "format": 1, "number": 1, "results": []}\n));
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

# The English text is inside the app file, so a release is still one file
{
    my $app = read_file("$out/h2macmods");
    unlike($app, qr/^our \$EMBEDDED_ENGLISH = undef;$/m, 'the app file no longer has the empty text slot');
    is(main::app_language($app), read_file("$root/repo/localization.en.json"), '...and has the English text from the file');
    ok(!defined main::app_language(read_file("$root/repo/h2macmods")), 'the checkout copy has no embedded text');
    my $bad = read_file("$root/repo/h2macmods");
    unlike($app, qr/EMBEDDED_COMPATIBILITY|"results"/, q{the app file has no compatibility list inside, because the app downloads it});
    ok(!eval { main::set_app_language($bad, '{') ; 1 }, 'damaged English text is refused');
    like($@, qr/not correct JSON/, '...with a clear message');
    ok(!eval { main::set_app_language($bad, '{}'); 1 }, 'empty English text is refused');
    ok(!eval { main::set_app_language($bad, qq({"a": "b"}\nH2MACMODS_ENGLISH\n)); 1 }, 'text that ends the block early is refused');
    (my $no_slot = $bad) =~ s/^our \$EMBEDDED_ENGLISH = undef;\n//m;
    ok(!eval { main::set_app_language($no_slot, '{"a": "b"}'); 1 }, 'an app file with no text slot is refused');
    like($@, qr/Cannot set EMBEDDED_ENGLISH/, '...with a clear message');
    write_file("$out/h2macmods.keep", $app);
    (my $stripped = $app) =~ s/^our \$EMBEDDED_ENGLISH = <<.*?^H2MACMODS_ENGLISH\n/our \$EMBEDDED_ENGLISH = undef;\n/ms;
    write_file("$out/h2macmods", $stripped);
    my $sum = Digest::SHA->new(256)->add($stripped)->hexdigest;
    write_file("$out/h2macmods.sha256", "$sum  h2macmods\n");
    my $installer = read_file("$out/install-h2macmods");
    (my $changed = $installer) =~ s/(RELEASE_SHA256\s*=\s*')[0-9a-f]{64}'/$1$sum'/;
    write_file("$out/install-h2macmods", $changed);
    ok(!eval { main::verify_release_files($out, '0.1.0-test.1'); 1 }, 'a release without the English text fails verify');
    like($@, qr/English language text/, '...and says why');
    (my $with_list = $app) =~ s/^print "ok\\n";$/our \$EMBEDDED_COMPATIBILITY = undef;\nprint "ok\\n";/m;
    write_file("$out/h2macmods", $with_list);
    $sum = Digest::SHA->new(256)->add($with_list)->hexdigest;
    write_file("$out/h2macmods.sha256", "$sum  h2macmods\n");
    ($changed = $installer) =~ s/(RELEASE_SHA256\s*=\s*')[0-9a-f]{64}'/$1$sum'/;
    write_file("$out/install-h2macmods", $changed);
    ok(!eval { main::verify_release_files($out, '0.1.0-test.1'); 1 }, 'a release with a compatibility list inside fails verify');
    like($@, qr/compatibility list inside/, '...and says why');
    write_file("$out/h2macmods", $app);
    write_file("$out/h2macmods.sha256", "$sha  h2macmods\n");
    write_file("$out/install-h2macmods", $installer);
    unlink "$out/h2macmods.keep";
}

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

# ---- A rebuild without the key gives the same app and installer ----
{
    unlink "$ENV{HOME}/ssh-log";
    my $again = "$root/rebuilt";
    my $rebuilt = main::rebuild_release(version => '0.2.0', outdir => $again, repo => "$root/repo");
    for my $name (qw(h2macmods install-h2macmods h2macmods.sha256 LICENSE)) {
        is(read_file("$again/$name"), read_file("$final_out/$name"), "a rebuild writes the same $name");
    }
    ok(!-e "$again/release-data.json" && !-e "$again/release-data.signed", '...and writes no release data');
    ok(!-e "$ENV{HOME}/ssh-log", '...and does not use ssh-keygen');
    is($rebuilt->{installer_sha256}, Digest::SHA->new(256)->add(read_file("$final_out/install-h2macmods"))->hexdigest,
        '...and gives the SHA-256 of the installer');
    ok(!eval { main::rebuild_release(version => '0.2.0', outdir => $again, repo => "$root/repo"); 1 }, 'a folder that is not empty is refused');
    like($@, qr/must be empty/, '...and says why');
    write_file("$root/rebuild-file", "x\n");
    ok(!eval { main::rebuild_release(version => '0.2.0', outdir => "$root/rebuild-file", repo => "$root/repo"); 1 }, 'a file in place of the folder is refused');
    ok(!eval { main::rebuild_release(version => '0.2.0-dev', outdir => "$root/rebuild-dev", repo => "$root/repo"); 1 }, 'a version that is not a release is refused');
    ok(!-e "$root/rebuild-dev", '...before it makes the folder');
    {
        local *STDOUT;
        open STDOUT, '>', "$root/rebuild-out" or die $!;
        is(main::main('--rebuild', '0.2.0', '--outdir', "$root/rebuild-cli", '--repo', "$root/repo"), 0, 'the --rebuild option needs no key');
    }
    is(read_file("$root/rebuild-cli/install-h2macmods"), read_file("$final_out/install-h2macmods"), '...and writes the same installer');
    like(read_file("$root/rebuild-out"), qr/Installer SHA-256: [0-9a-f]{64}/, '...and shows its SHA-256');
    ok(!eval { main::main('--rebuild', '0.2.0'); 1 }, '--rebuild without --outdir is refused');
}

# ---- Earlier releases stay in the list, with a higher number ----
{
    my ($public) = read_file("$key.pub") =~ /\A(ssh-ed25519 \S+)/;
    my $app = read_file("$root/repo/h2macmods");
    write_file("$root/repo/h2macmods", $app . "our \@RELEASE_KEYS = (\n    '$public',\n);\n") unless $app =~ /RELEASE_KEYS/;
    my $earlier = main::read_previous_list("$final_out/release-data.signed", "$root/repo");
    is($earlier->{releases}[0]{version}, '0.2.0', 'reads the signed list of an earlier release');
    my $next_out = "$root/next";
    main::build_release(
        version => '0.2.1', outdir => $next_out, key => $key, skip_tests => 1,
        previous => [$earlier, main::read_previous_list("$out/release-data.signed", "$root/repo")],
        base_url => 'https://github.com/The-Black-Lodge/h2macmods/releases/download/v0.2.1',
    );
    my $next = JSON::PP->new->utf8->decode(read_file("$next_out/release-data.json"));
    is_deeply([map { $_->{version} } @{ $next->{releases} }], ['0.1.0-test.1', '0.2.0', '0.2.1'], 'the new list keeps all earlier releases');
    is($next->{number}, $earlier->{number} + 1, '...and has a higher number');
    ok(!eval { main::build_release(version => '0.2.0', outdir => "$root/again", key => $key, skip_tests => 1, previous => [$earlier],
        base_url => 'https://github.com/The-Black-Lodge/h2macmods/releases/download/v0.2.0'); 1 }, 'a published version cannot be built again');
    like($@, qr/already published/, '...and says why');
    ok(!eval { main::build_release(version => '0.2.2', outdir => "$root/low", key => $key, skip_tests => 1, previous => [$next], number => 1,
        base_url => 'https://github.com/The-Black-Lodge/h2macmods/releases/download/v0.2.2'); 1 }, 'a list number that is not higher is refused');

    my $changed = read_file("$final_out/release-data.signed");
    $changed =~ s/"0\.2\.0"/"0.2.9"/;
    write_file("$root/changed.signed", $changed);
    ok(!eval { main::read_previous_list("$root/changed.signed", "$root/repo"); 1 }, 'a changed earlier list is refused');
    like($@, qr/signature/, '...because of its signature');

    # Without --previous, the tool downloads the newest list. A test version of curl serves the 0.2.1 list.
    local $main::COMMANDS{curl} = make_command('curl', q{
        my ($out) = map { $ARGV[$_ + 1] } grep { $ARGV[$_] eq '-o' } 0 .. $#ARGV;
        exit 22 unless -e "$ENV{HOME}/serve-list" && $ARGV[-1] eq 'https://github.com/The-Black-Lodge/h2macmods/releases/latest/download/release-data.signed';
        open my $in, '<:raw', "$ENV{HOME}/serve-list" or exit 22;
        open my $to, '>:raw', $out or exit 23;
        local $/;
        print {$to} <$in>;
        exit 0;
    });
    ok(!eval { main::main('--version', '0.2.2', '--outdir', "$root/x", '--key', $key, '--skip-tests', '--no-publish'); 1 },
        'if the newest list cannot be downloaded, the tool stops');
    like($@, qr/--previous/, '...and says how to give the list');
    ok(!-e "$root/x/h2macmods", '...before it builds');
    write_file("$home/serve-list", read_file("$next_out/release-data.signed"));
    my $printed = '';
    {
        open my $capture, '>', \$printed or die;
        local *STDOUT = $capture;
        main::main('--version', '0.2.2', '--key', $key, '--skip-tests', '--no-publish');
    }
    my ($auto_out) = $printed =~ /^Built h2macmods 0\.2\.2 \(final\) in (.+)$/m;
    ok($auto_out && -d $auto_out, 'without --outdir, the tool makes a new folder and shows where it is');
    like($auto_out // '', qr{/h2macmods-release-0\.2\.2-[^/]+\z}, '...with the version in its name');
    my $auto = JSON::PP->new->utf8->decode(read_file("$auto_out/release-data.json"));
    is_deeply([map { $_->{version} } @{ $auto->{releases} }], ['0.1.0-test.1', '0.2.0', '0.2.1', '0.2.2'],
        'the downloaded list gives all earlier releases');
    is($auto->{number}, $next->{number} + 1, '...and the next number');
    $changed = read_file("$next_out/release-data.signed");
    $changed =~ s/"0\.2\.1"/"0.2.8"/;
    write_file("$home/serve-list", $changed);
    ok(!eval { main::main('--version', '0.2.3', '--outdir', "$root/y", '--key', $key, '--skip-tests', '--no-publish'); 1 },
        'a downloaded list with a wrong signature is refused');
    like($@, qr/signature/, '...and the tool says why');
    ok(!eval { main::main('--version', '0.2.3', '--outdir', "$root/y", '--key', $key, '--first', '--previous', "$out/release-data.signed", '--no-publish'); 1 },
        '--first and --previous together are refused');
}

# ---- The settings file ----
{
    my $conf = "$root/conf/make-release.conf";
    is_deeply(main::read_config($conf), {}, 'without a settings file, there are no settings');
    write_file($conf, "# The release key\nkey = ~/keys/release\n\n");
    is(main::read_config($conf)->{key}, "$ENV{HOME}/keys/release", 'the settings file gives the key, and ~/ is the home folder');
    write_file($conf, "key = /a\nsomething = b\n");
    ok(!eval { main::read_config($conf); 1 }, 'a setting that the tool does not know is refused');
    like($@, qr/does not know: something/, '...and named');
    write_file($conf, "key /a\n");
    ok(!eval { main::read_config($conf); 1 }, 'a line that is not "name = value" is refused');
    unlink $conf;
    symlink "$root/elsewhere", $conf or die $!;
    ok(!eval { main::read_config($conf); 1 }, 'a link is refused');
    unlink $conf;
}

# ---- Release notes, the question, publish, and the check ----
{
    my $installer_sha = 'a' x 64;
    my $notes = main::release_notes('0.3.0', $installer_sha, 'Add a button', 'Download the newest release data in make-release', 'Set the repository version to 0.2.9-dev', 'Fix a crash');
    like($notes, qr/\Ah2macmods 0\.3\.0\. Created by Jowday\./, 'the notes start with the version and the credit');
    like($notes, qr/## Changes\n\n- Add a button\n- Fix a crash\n/, '...and list the changes that users see');
    unlike($notes, qr/make-release|repository version/, '...without the changes to the release tool or the dev version');
    like($notes, qr{releases/latest/download/install-h2macmods \| /usr/bin/perl}, '...and give the install command');
    like($notes, qr{releases/download/v0\.3\.0/install-h2macmods\n}, '...and a download command for the installer of this version');
    like($notes, qr/^$installer_sha$/m, '...and the SHA-256 of the installer');
    like($notes, qr{gh attestation verify install-h2macmods --repo The-Black-Lodge/h2macmods}, '...and the attestation check');
    like(main::release_notes('0.3.0', $installer_sha), qr/- Small changes\./, 'with no changes that users see, the notes say so');
    ok(!eval { main::release_notes('0.3.0', 'abc'); 1 }, 'notes without a correct installer SHA-256 are refused');

    my $path = "$root/notes.md";
    write_file($path, "Notes\n");
    my $ask = sub {
        my ($typed) = @_;
        open my $in, '<', \$typed or die;
        my $shown = '';
        open my $out, '>', \$shown or die;
        return (main::confirm_publish('0.3.0', $path, $in, $out), $shown);
    };
    my ($yes, $shown) = $ask->("y\n");
    ok($yes, 'y publishes');
    like($shown, qr/Notes.*Publish h2macmods 0\.3\.0 on GitHub as the latest release\? Published files can never be replaced\./s, '...after the notes and the question');
    ok(!($ask->("n\n"))[0], 'n does not publish');
    ok(!($ask->("\n"))[0], 'Enter does not publish');
    ok(!($ask->(''))[0], 'the end of the input does not publish');
    local $ENV{VISUAL} = make_command('editor', 'open my $f, ">>", $ARGV[0] or exit 1; print {$f} "Added\n"; exit 0;');
    ($yes, $shown) = $ask->("e\ny\n");
    ok($yes, 'e opens the editor, and then the tool asks again');
    like($shown, qr/Notes\nAdded/, '...and shows the changed notes');

    my $built = "$root/built";
    write_file("$built/$_", "bytes of $_\n") for qw(h2macmods install-h2macmods h2macmods.sha256 LICENSE release-data.json release-data.signed);
    local $main::COMMANDS{gh} = make_command('gh', 'open my $log, ">", "$ENV{HOME}/gh-args" or exit 9; print {$log} join("\n", @ARGV), "\n"; exit 0;');
    main::publish_release(outdir => $built, version => '0.3.0', commit => 'c' x 40, notes => $path);
    my @args = split /\n/, read_file("$home/gh-args");
    is_deeply([@args[0 .. 9]], ['release', 'create', 'v0.3.0', '-R', 'The-Black-Lodge/h2macmods', '--target', 'c' x 40, '--title', 'h2macmods 0.3.0', '--notes-file'],
        'publish makes the tag on the commit, with the title and the notes');
    ok((grep { $_ eq '--latest' } @args), '...as the latest release');
    is(scalar(grep { m{/built/} } @args), 6, '...with the six release files');
    unlink "$built/LICENSE";
    ok(!eval { main::publish_release(outdir => $built, version => '0.3.0', commit => 'c' x 40, notes => $path); 1 }, 'a missing file stops publish');
    write_file("$built/LICENSE", "bytes of LICENSE\n");

    local $main::COMMANDS{curl} = make_command('curl', q{
        my ($out) = map { $ARGV[$_ + 1] } grep { $ARGV[$_] eq '-o' } 0 .. $#ARGV;
        my ($name) = $ARGV[-1] =~ m{/([^/]+)\z} or exit 22;
        open my $in, '<:raw', "$ENV{HOME}/served/$name" or exit 22;
        open my $to, '>:raw', $out or exit 23;
        local $/;
        print {$to} <$in>;
        exit 0;
    });
    write_file("$home/served/$_", "bytes of $_\n") for qw(h2macmods install-h2macmods release-data.signed);
    is(main::check_published($built, '0.3.0'), 4, 'the check downloads the app, the installer, and the release data, also from the latest address');
    write_file("$home/served/h2macmods", "something else\n");
    ok(!eval { main::check_published($built, '0.3.0'); 1 }, 'a published file that is not the built file is found');
    like($@, qr/not the same/, '...and the tool says so');
}

# ---- The repository must be committed and pushed ----
{
    local $ENV{GIT_AUTHOR_NAME} = local $ENV{GIT_COMMITTER_NAME} = 'Test';
    local $ENV{GIT_AUTHOR_EMAIL} = local $ENV{GIT_COMMITTER_EMAIL} = 'test@example.invalid';
    my $git = sub { system('/usr/bin/git', @_) == 0 or die "git @_ failed\n" };
    $git->('init', '--quiet', '--bare', "$root/remote.git");
    $git->('init', '--quiet', "$root/work");
    write_file("$root/work/h2macmods", "our \$APP_VERSION = '0.3.0-dev';\n");
    $git->('-C', "$root/work", 'add', 'h2macmods');
    $git->('-C', "$root/work", 'commit', '--quiet', '-m', 'Start');
    $git->('-C', "$root/work", 'remote', 'add', 'origin', "$root/remote.git");
    $git->('-C', "$root/work", 'push', '--quiet', '-u', 'origin', 'HEAD');
    like(main::check_repo_ready("$root/work"), qr/\A[0-9a-f]{40}\z/, 'a committed and pushed repository is ready, and the tool gets its commit');
    write_file("$root/work/notes.txt", "not tracked\n");
    ok(main::check_repo_ready("$root/work"), '...also with a file that git does not track');
    write_file("$root/work/h2macmods", "our \$APP_VERSION = '0.3.1-dev';\n");
    ok(!eval { main::check_repo_ready("$root/work"); 1 }, 'a change that is not committed stops the tool');
    like($@, qr/not committed/, '...and says so');
    $git->('-C', "$root/work", 'commit', '--quiet', '-am', 'Change');
    ok(!eval { main::check_repo_ready("$root/work"); 1 }, 'a commit that is not pushed stops the tool');
    like($@, qr/not on GitHub/, '...and says so');
}

# ---- Choose the next version ----
is(main::newest_final_version({ releases => [{ version => '0.1.9' }, { version => '0.1.10' }, { version => '0.2.0-test.1' }] }, { releases => [{ version => '0.1.2' }] }),
    '0.1.10', 'the newest final version is found in all lists, by number, without test versions');
is_deeply([map { $_->[1] } main::next_versions('0.1.9')], ['0.1.10', '0.2.0', '1.0.0'], 'the next patch, minor, and major versions');
sub choose {
    my ($typed) = @_;
    open my $in, '<', \$typed or die;
    my $shown = '';
    open my $out, '>', \$shown or die;
    my $version = eval { main::choose_version('0.1.5', $in, $out) };
    return ($version, $shown, $@);
}
my ($chosen, $shown) = choose("\ny\n");
is($chosen, '0.1.6', 'Enter chooses the patch version');
like($shown, qr/newest release is 0\.1\.5.*1\. Patch: +0\.1\.6.*2\. Minor: +0\.2\.0.*3\. Major: +1\.0\.0/s, '...after it shows all three');
like($shown, qr/Build h2macmods 0\.1\.6\? Type y to build/, '...and asks to confirm the version');
is((choose("2\ny\n"))[0], '0.2.0', '2 chooses the minor version');
is((choose("3\nY\n"))[0], '1.0.0', '3 chooses the major version');
($chosen, $shown) = choose("4\n1\nyes\n");
is($chosen, '0.1.6', 'a wrong choice asks again');
like($shown, qr/Type 1, 2, or 3/, '...and says what to type');
my $error;
($chosen, $shown, $error) = choose("1\nn\n");
ok(!defined $chosen, 'no confirmation stops the tool');
like($error, qr/Nothing was built/, '...and says that nothing was built');
ok(!defined((choose("1\n"))[0]), 'the end of the input also stops it');

# ---- The version of the repository copy ----
chmod 0755, "$root/repo/h2macmods";
is(main::set_dev_version("$root/repo", '0.2.0'), '0.2.0-dev', 'after a final release, the repository copy gets its version with -dev');
like(read_file("$root/repo/h2macmods"), qr/our \$APP_VERSION = '0\.2\.0-dev';/, '...in the app file');
is((stat "$root/repo/h2macmods")[2] & 07777, 0755, '...which keeps its permissions');
is(main::set_dev_version("$root/repo", '0.2.0'), '', '...and the same version again changes nothing');
is(main::set_dev_version("$root/repo", '0.3.0-test.1'), '', 'a test release does not change the repository copy');
like(read_file("$root/repo/h2macmods"), qr/'0\.2\.0-dev'/, '...which keeps the last final version');
opendir my $dir, "$root/repo" or die $!;
is_deeply([grep { /dev-version/ } readdir $dir], [], 'no temporary file stays');
closedir $dir;

# ---- The parts of the app ----
{
    my $parts = "$root/parts";
    File::Path::make_path("$parts/lib");
    my $block = "# ---- App parts ----\nour \@APP_PARTS = qw(\n    one two\n);\nload();\n# ---- End of app parts ----\n\n";
    my $app = "top\n\n${block}main();\n";
    write_file("$parts/lib/one.pl", "my \$one = 1;\n");
    write_file("$parts/lib/two.pl", "sub two { \$one }\n\n");
    is(main::join_app_parts($app, $parts), "top\n\nmy \$one = 1;\nsub two { \$one }\n\nmain();\n",
        'the parts take the place of the block, in the order of the list');
    is(main::join_app_parts("no parts\n", $parts), "no parts\n", 'an app file with no parts block does not change');
    my $fails = sub { my ($bytes) = @_; return eval { main::join_app_parts($bytes, $parts); 1 } ? 'no error' : $@ };
    write_file("$parts/lib/three.pl", "1;\n");
    like($fails->($app), qr/lib\/three\.pl is not in the list/, 'a file in lib/ that is not in the list stops the build');
    unlink "$parts/lib/three.pl";
    like($fails->($app =~ s/one two/one two one/r), qr/two times/, 'a part in the list two times stops the build');
    like($fails->($app =~ s/one two/one two four/r), qr/lib\/four\.pl is missing/, 'a missing part stops the build');
    like($fails->($app =~ s/# ---- End of app parts ----\n//r), qr/end of the parts block/, 'a block with no end line stops the build');
    write_file("$parts/lib/two.pl", "sub two { 2 }");
    like($fails->($app), qr/does not end with a new line/, 'a part with no new line at the end stops the build');
}

done_testing();
