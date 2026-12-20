# install-h2macmods: Mac checks, checksum, PATH ask, links, and offline help. No internet, game, or Steam.
use strict;
use warnings;
use Test::More;
use Cwd ();
use Digest::SHA ();
use File::Basename ();
use SafeTest qw(setup make_command write_file read_file);

my $root = setup();
my $home = $ENV{HOME};
my $repo = Cwd::realpath(File::Basename::dirname(__FILE__) . '/..');

sub load_installer {
    my (%commands) = @_;
    package main;
    my $loaded = do "$repo/install-h2macmods";
    die $@ || "Can't load the installer: $!\n" unless $loaded;
    no warnings 'once';
    $main::COMMANDS{$_} = $commands{$_} for keys %commands;
    $main::INSTALL_DIR  = "$home/.local/bin";
    $main::INSTALL_PATH = "$home/.local/bin/h2macmods";
    return 1;
}

# Minimal fake app that passes recognition.
sub fake_app {
    my ($path, $version) = @_;
    $version ||= '0.1.0-test.1';
    write_file($path, <<"APP");
#!/usr/bin/perl
# Manage Hades II mods on a Mac. Uses only what ships with macOS.
use strict;
our \$APP_VERSION = '$version';
print "ok\\n";
APP
    chmod 0755, $path or die $!;
    return Digest::SHA->new(256)->add(read_file($path))->hexdigest;
}

load_installer(
    uname   => make_command('uname', 'print "arm64\\n";'),
    sw_vers => make_command('sw_vers', 'print "14.5\\n";'),
    zsh     => make_command('zsh', <<'CODE'),
# login PATH check: argv is -l -c script
if (@ARGV >= 2 && $ARGV[0] eq '-l' && $ARGV[1] eq '-c') {
    my $script = $ARGV[2] || '';
    if ($script =~ /PATH/) {
        my $path = $ENV{H2_TEST_LOGIN_PATH} // '/usr/bin';
        print "$path\n";
        exit 0;
    }
    if ($script =~ /command -v/) {
        print(($ENV{H2_TEST_WHICH} // '') . "\n");
        exit 0;
    }
}
exit 0;
CODE
    bash => make_command('bash', 'exit 0;'),
);

# ---- Mac check ----
{
    my ($ok, $msg) = main::check_mac();
    ok($ok, 'Apple silicon with macOS 14.5 is accepted');
    like($msg, qr/14\.5/, '...and names the version');
    like($msg, qr/tested|not tested/, '...and labels the test status');
}

{
    $main::COMMANDS{uname} = make_command('uname-x86', 'print "x86_64\\n";');
    my ($ok, $msg) = main::check_mac();
    ok(!$ok, 'Intel Mac is rejected');
    like($msg, qr/Apple silicon/, '...with a clear reason');
    $main::COMMANDS{uname} = make_command('uname', 'print "arm64\\n";');
}

{
    $main::COMMANDS{sw_vers} = make_command('sw_old', 'print "13.2\\n";');
    my ($ok, $msg) = main::check_mac();
    ok(!$ok, 'macOS below 13.3 is rejected');
    like($msg, qr/13\.3/, '...and names the minimum');
    $main::COMMANDS{sw_vers} = make_command('sw_vers', 'print "13.3\\n";');
    ($ok, $msg) = main::check_mac();
    ok($ok, 'macOS 13.3 is accepted');
}

# ---- Recognition and checksum ----
my $pkg = "$root/pkg-h2macmods";
my $sha = fake_app($pkg);
ok(main::is_h2macmods_app($pkg), 'recognizes a h2macmods app');
write_file("$root/other", "#!/bin/sh\necho hi\n");
ok(!main::is_h2macmods_app("$root/other"), 'rejects a different script');
is(main::file_sha256($pkg), $sha, 'SHA-256 matches');

# Bad checksum
eval { main::install_app($pkg, '0' x 64); 1 };
like($@, qr/does not match the checksum/, 'bad checksum stops before install');

# ---- Install into temp home ----
$ENV{H2_TEST_LOGIN_PATH} = '/usr/bin';
my $dest = main::install_app($pkg, $sha);
is($dest, "$home/.local/bin/h2macmods", 'installs under ~/.local/bin');
ok(-f $dest && -x $dest, '...as a runnable file');
ok(main::is_h2macmods_app($dest), '...that is still recognized');

# Do not replace an unknown file
write_file("$home/.local/bin/h2macmods", "not the app\n");
eval { main::install_app($pkg, $sha); 1 };
like($@, qr/different file|will not replace/i, 'does not replace an unknown file');
fake_app("$home/.local/bin/h2macmods", '0.1.0-test.1');
$dest = main::install_app($pkg, $sha);
ok(main::is_h2macmods_app($dest), 'replaces a recognized previous app');

# Link at destination
unlink "$home/.local/bin/h2macmods";
symlink "$pkg", "$home/.local/bin/h2macmods" or die $!;
eval { main::install_app($pkg, $sha); 1 };
like($@, qr/link/i, 'does not replace a link');
unlink "$home/.local/bin/h2macmods";

# ---- PATH already present ----
$ENV{H2_TEST_LOGIN_PATH} = "$home/.local/bin:/usr/bin";
my ($has, $state) = main::path_has_local_bin('zsh');
ok($has, 'detects ~/.local/bin on PATH');
is($state, 'present', '...as present');

$ENV{H2_TEST_LOGIN_PATH} = '/usr/bin';
($has, $state) = main::path_has_local_bin('zsh');
ok(!$has, 'detects when ~/.local/bin is missing');

# ---- Settings files ----
{
    local $ENV{SHELL} = '/bin/zsh';
    delete $ENV{ZDOTDIR};
    my ($file, $reason) = main::path_settings_file();
    is($file, "$home/.zshrc", 'zsh uses .zshrc');
}
{
    local $ENV{SHELL} = '/bin/zsh';
    local $ENV{ZDOTDIR} = "$home/zdot";
    mkdir "$home/zdot" or $!{EEXIST} or die $!;
    my ($file) = main::path_settings_file();
    is($file, "$home/zdot/.zshrc", 'zsh obeys ZDOTDIR');
}
{
    local $ENV{SHELL} = '/bin/bash';
    unlink "$home/.bash_profile", "$home/.bash_login", "$home/.profile";
    my ($file) = main::path_settings_file();
    is($file, "$home/.bash_profile", 'bash creates .bash_profile when none exist');
    write_file("$home/.profile", "# profile\n");
    ($file) = main::path_settings_file();
    is($file, "$home/.profile", 'bash prefers an existing profile file');
}
{
    local $ENV{SHELL} = '/usr/local/bin/fish';
    my ($file, $reason) = main::path_settings_file();
    ok(!$file, 'fish gets manual steps');
    like($reason, qr/zsh and bash/, '...with a clear reason');
}

# ---- Ask PATH: yes, no, none ----
fake_app("$home/.local/bin/h2macmods");
{
    local *STDOUT;
    open STDOUT, '>', "$root/ask-out.txt" or die $!;
    write_file("$root/tty-yes", "yes\n");
    $ENV{H2_INSTALL_TTY} = "$root/tty-yes";
    is(main::ask_yes_no('Add to PATH?'), 1, 'answer yes');
    write_file("$root/tty-no", "no\n");
    $ENV{H2_INSTALL_TTY} = "$root/tty-no";
    is(main::ask_yes_no('Add to PATH?'), 0, 'answer no');
    write_file("$root/tty-blank", "\n");
    $ENV{H2_INSTALL_TTY} = "$root/tty-blank";
    is(main::ask_yes_no('Add to PATH?', 1), 1, 'blank answer gives the default yes');
    write_file("$root/tty-blank-no", "\n");
    $ENV{H2_INSTALL_TTY} = "$root/tty-blank-no";
    is(main::ask_yes_no('Add to PATH?', 0), 0, 'blank answer gives the default no');
    write_file("$root/tty-short", "maybe\nY\nn\n");
    $ENV{H2_INSTALL_TTY} = "$root/tty-short";
    is(main::ask_yes_no('First?'), 1, 'asks again after an unknown answer, and Y is yes');
    is(main::ask_yes_no('Second?'), 0, '...and the next question reads the next answer');
    close STDOUT;
    like(read_file("$root/ask-out.txt"), qr/Add to PATH\? \(Y\/n\) /, 'a default of yes shows (Y/n)');
    like(read_file("$root/ask-out.txt"), qr/Add to PATH\? \(y\/N\) /, 'a default of no shows (y/N)');
    write_file("$root/tty-none", "");
    $ENV{H2_INSTALL_TTY} = "$root/tty-none";    # no answers: the installer does nothing optional
}

# Add line with backup; do not add twice
unlink "$home/.zshrc" if -e "$home/.zshrc";
write_file("$home/.zshrc", "export EDITOR=vim\n");
is(main::add_path_line("$home/.zshrc"), 'added', 'adds the PATH line');
like(read_file("$home/.zshrc"), qr/Added by the h2macmods installer/, '...with the label');
like(read_file("$home/.zshrc.h2macmods-bak"), qr/EDITOR/, '...and keeps a backup');
is(main::add_path_line("$home/.zshrc"), 'exists', 'does not add the line two times');
write_file("$home/.zshrc", qq{eval "\$(~/.local/bin/mise activate)"\n});
ok(!main::settings_has_path_line("$home/.zshrc"), 'a line that only runs a program from ~/.local/bin is not a PATH line');
write_file("$home/.zshrc", qq{export PATH="\$HOME/.local/bin:\$PATH"\n});
ok(main::settings_has_path_line("$home/.zshrc"), '...and a line that sets PATH is');
write_file("$home/.zshrc", "second\n");
is(main::add_path_line("$home/.zshrc"), 'added', 'adds the line to a changed file');
like(read_file("$home/.zshrc.h2macmods-bak"), qr/EDITOR/, '...and keeps the earlier backup');
is(read_file("$home/.zshrc.h2macmods-bak-2"), "second\n", '...and puts the new backup next to it');

# Linked settings file
unlink "$home/.zshrc";
write_file("$home/real-zshrc", "export EDITOR=vim\n");
symlink "$home/real-zshrc", "$home/.zshrc" or die $!;
eval { main::add_path_line("$home/.zshrc"); 1 };
like($@, qr/link/i, 'does not change a linked settings file');

# ---- Special characters in HOME ----
{
    my $special = "$root/home with " . '$pecial';
    mkdir $special or $!{EEXIST} or die "mkdir $special: $!";
    local $ENV{HOME} = $special;
    $main::INSTALL_DIR  = "$special/.local/bin";
    $main::INSTALL_PATH = "$special/.local/bin/h2macmods";
    my $dest2 = main::install_app($pkg, $sha);
    ok(-f $dest2, 'install works when HOME has special characters');
}

# ---- Offline help ----
like(main::offline_help_text(), qr/App Management/, 'offline help has App Management');
like(main::offline_help_text(), qr/Verify integrity/, 'offline help has Steam steps');
like(main::offline_help_text(), qr/Possible malware, Paste blocked/, 'offline help has the first paste warning');
like(main::offline_help_text(), qr/Malware Detected, Paste Blocked/, 'offline help has the second paste warning');
like(main::offline_help_text(), qr/Do not bypass Malware Detected/, 'offline help never bypasses Malware Detected');
like(main::offline_help_text(), qr/13\.3/, 'offline help names the minimum macOS');

# ---- Desktop shortcut ----
{
    my $desktop = "$home/Desktop";
    my $shortcut = "$desktop/H2MacMods.command";
    ok(!-e $desktop, 'test home starts without a Desktop folder');
    like(main::make_shortcut(), qr/no Desktop folder/, 'no Desktop folder makes no shortcut');
    mkdir $desktop or die $!;
    sub desktop_names { opendir my $dir, "$home/Desktop" or return (); return sort grep { !/\A\./ } readdir $dir }
    is(main::make_shortcut(), 'made', 'makes the Desktop shortcut');
    is_deeply([desktop_names()], ['H2MacMods.command'], '...with the name H2MacMods.command');
    is(read_file($shortcut), $main::SHORTCUT_TEXT, '...with the known text');
    ok(-x $shortcut, '...and it can run');
    like(read_file($shortcut), qr{\.local/bin/h2macmods}, '...and it opens the installed app');
    is(main::make_shortcut(), 'exists', 'a second install keeps the same shortcut');

    # A changed shortcut is not replaced and not removed.
    write_file($shortcut, "#!/bin/sh\necho mine\n");
    is(main::make_shortcut(), 'kept', 'does not replace a different file');
    is(read_file($shortcut), "#!/bin/sh\necho mine\n", '...and the file is unchanged');
    {
        local *STDOUT;
        open STDOUT, '>', "$root/rm-short.txt" or die $!;
        main::remove_shortcut();
    }
    ok(-f $shortcut, 'removal keeps a changed shortcut');
    like(read_file("$root/rm-short.txt"), qr/Kept/, '...and says so');
    unlink $shortcut;

    # A link at the shortcut path is never followed or removed.
    write_file("$home/link-target", $main::SHORTCUT_TEXT);
    symlink "$home/link-target", $shortcut or die $!;
    is(main::make_shortcut(), 'kept', 'does not write through a link');
    {
        local *STDOUT;
        open STDOUT, '>', "$root/rm-short.txt" or die $!;
        main::remove_shortcut();
    }
    ok(-l $shortcut, 'removal keeps a link');
    is(read_file("$home/link-target"), $main::SHORTCUT_TEXT, '...and does not change its target');
    unlink $shortcut;

    # Removal deletes the shortcut that the installer made.
    is(main::make_shortcut(), 'made', 'makes the shortcut again');
    {
        local *STDOUT;
        open STDOUT, '>', "$root/rm-short.txt" or die $!;
        main::remove_shortcut();
    }
    ok(!-e $shortcut, 'removal deletes our shortcut');
    like($main::SHORTCUT_TEXT, qr/h2macmods" --shortcut\n\z/, '...which starts the app with --shortcut');
    write_file($shortcut, $main::OLD_SHORTCUT_TEXTS[0]);
    {
        local *STDOUT;
        open STDOUT, '>', "$root/rm-short.txt" or die $!;
        main::remove_shortcut();
    }
    ok(!-e $shortcut, 'removal deletes a shortcut with the earlier text too');

    # An old shortcut, from an earlier version, gets the new name.
    my $old = "$desktop/h2macmods.command";
    write_file($old, $main::SHORTCUT_TEXT);
    is(main::make_shortcut(), 'exists', 'an old shortcut counts as the shortcut');
    is_deeply([desktop_names()], ['H2MacMods.command'], '...and the installer gives it the new name');
    is(read_file($shortcut), $main::SHORTCUT_TEXT, '...with the same text');
    unlink $shortcut;
    write_file($old, "#!/bin/sh\necho mine\n");
    is(main::make_shortcut(), 'kept', 'a different file with the old name is kept');
    is_deeply([desktop_names()], ['h2macmods.command'], '...and not renamed');
    unlink $old;
    write_file($old, $main::SHORTCUT_TEXT);
    {
        local *STDOUT;
        open STDOUT, '>', "$root/rm-short.txt" or die $!;
        main::remove_shortcut();
    }
    is_deeply([desktop_names()], [], 'removal deletes an old shortcut too');
    like(read_file("$root/rm-short.txt"), qr/Removed \Q$old\E/, '...and names it');
}

# ---- Full run with local file URL and PATH already set ----
$main::COMMANDS{uname} = make_command('uname', 'print "arm64\\n";');
$main::COMMANDS{sw_vers} = make_command('sw_vers', 'print "14.5\\n";');
$ENV{HOME} = $home;
$main::INSTALL_DIR  = "$home/.local/bin";
$main::INSTALL_PATH = "$home/.local/bin/h2macmods";
unlink "$home/.local/bin/h2macmods";
$ENV{H2_TEST_LOGIN_PATH} = "$home/.local/bin:/usr/bin";
my $code;
{
    local *STDOUT;
    open STDOUT, '>', "$root/out.txt" or die $!;
    $code = main::run_install(url => "file://$pkg", sha256 => $sha);
}
is($code, 0, 'full install succeeds with a local package');
ok(-f "$home/.local/bin/h2macmods", '...and places the app');
unlike(read_file("$root/out.txt"), qr/Add to PATH/, '...and does not ask about PATH when it is set');
ok(!-e "$home/Desktop/H2MacMods.command", '...and makes no shortcut without a yes');
like(read_file("$root/out.txt"), qr/\AH2MacMods successfully installed at:\n\Q$home\E\/\.local\/bin\/h2macmods\n/,
    '...and starts with the install location');
like(read_file("$root/out.txt"), qr/Setup is complete!\nStart H2MacMods now\? \(Y\/n\) /, '...and ends with the start question');

# Yes to all questions: shortcut, PATH, and start.
unlink "$home/.local/bin/h2macmods";
$ENV{H2_TEST_LOGIN_PATH} = '/usr/bin';
unlink "$home/.zshrc" if -e "$home/.zshrc" || -l "$home/.zshrc";
write_file("$root/tty-all", "y\ny\ny\n");
$ENV{H2_INSTALL_TTY} = "$root/tty-all";
my $started;
{
    no warnings 'once';
    local $main::START_APP = sub { $started = $_[0] };
    local *STDOUT;
    open STDOUT, '>', "$root/out-yes.txt" or die $!;
    $code = main::run_install(url => "file://$pkg", sha256 => $sha);
}
is($code, 0, 'install with yes answers succeeds');
my $said = read_file("$root/out-yes.txt");
like($said, qr/This allows you to start the mod manager without first opening the terminal\.\nCreate desktop shortcut\? \(Y\/n\) /, '...asks about the shortcut');
ok(main::is_our_shortcut("$home/Desktop/H2MacMods.command"), '...and makes it');
like($said, qr/This allows typing h2macmods in the terminal to start the mod manager\.\nAdd to PATH\? \(y\/N\) /,
    '...asks about PATH');
like(read_file("$home/.zshrc"), qr/Added by the h2macmods installer/, '...and adds the line');
is($started, "$home/.local/bin/h2macmods", '...and starts the installed app');

# An install over an old shortcut gives it the new name, and does not ask again.
unlink "$home/.local/bin/h2macmods";
unlink "$home/Desktop/H2MacMods.command";
write_file("$home/Desktop/h2macmods.command", $main::SHORTCUT_TEXT);
write_file("$root/tty-old", "\n\n\n");
$ENV{H2_INSTALL_TTY} = "$root/tty-old";
{
    no warnings 'once';
    local $main::START_APP = sub { };
    local *STDOUT;
    open STDOUT, '>', "$root/out-old.txt" or die $!;
    $code = main::run_install(url => "file://$pkg", sha256 => $sha);
}
is($code, 0, 'install with an old shortcut succeeds');
unlike(read_file("$root/out-old.txt"), qr/Create desktop shortcut/, '...and does not ask about the shortcut');
is_deeply([desktop_names()], ['H2MacMods.command'], '...and gives the shortcut the new name');

# Enter to all questions gives the defaults: a shortcut and a start, but no PATH change.
unlink "$home/.local/bin/h2macmods";
unlink "$home/Desktop/H2MacMods.command";
unlink "$home/.zshrc" if -e "$home/.zshrc" || -l "$home/.zshrc";
write_file("$root/tty-enter", "\n\n\n");
$ENV{H2_INSTALL_TTY} = "$root/tty-enter";
undef $started;
{
    no warnings 'once';
    local $main::START_APP = sub { $started = $_[0] };
    local *STDOUT;
    open STDOUT, '>', "$root/out-enter.txt" or die $!;
    $code = main::run_install(url => "file://$pkg", sha256 => $sha);
}
is($code, 0, 'install with Enter answers succeeds');
ok(main::is_our_shortcut("$home/Desktop/H2MacMods.command"), '...and makes the shortcut');
ok(!-e "$home/.zshrc", '...and does not change PATH');
is($started, "$home/.local/bin/h2macmods", '...and starts the installed app');
$ENV{H2_INSTALL_TTY} = "$root/tty-none";
$ENV{H2_TEST_LOGIN_PATH} = "$home/.local/bin:/usr/bin";

# Removal through the flag removes the app and the shortcut.
{
    local @ARGV = ('--remove');
    local *STDOUT;
    open STDOUT, '>', "$root/out-rm.txt" or die $!;
    $code = main::run_install();
}
is($code, 0, 'remove flag succeeds');
ok(!-e "$home/.local/bin/h2macmods", '...and removes the app');
ok(!-e "$home/Desktop/H2MacMods.command", '...and removes the shortcut');

# Unsupported Mac makes no change
unlink "$home/.local/bin/h2macmods";
$main::COMMANDS{uname} = make_command('uname-bad', 'print "x86_64\\n";');
{
    local *STDOUT;
    open STDOUT, '>', "$root/out2.txt" or die $!;
    $code = main::run_install(url => "file://$pkg", sha256 => $sha);
}
is($code, 2, 'unsupported Mac exits before install');
ok(!-e "$home/.local/bin/h2macmods", '...and does not create the app');

done_testing();
