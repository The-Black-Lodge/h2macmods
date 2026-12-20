# The safety rules for the tests themselves.
use strict;
use warnings;
use Test::More;
use SafeTest qw(setup load_app guard_path write_file read_file tree);

ok(!eval { guard_path('/tmp/file'); 1 }, 'no path is safe before setup');
my $root = setup();
my $real_home = (getpwuid $<)[7];

is(guard_path("$root/home/new/file"), "$root/home/new/file", 'a path in the test folder is safe');
for my $path (
    "$real_home/Library/Application Support/h2macos/plugins",
    "$real_home/Library/Application Support/Steam/steamapps",
    "$real_home/Library/Application Support/Supergiant Games/Hades II",
    "$root/../outside", "$root-other/file", 'relative/file', '', undef,
) {
    ok(!eval { guard_path($path); 1 }, 'unsafe: ' . (defined $path ? $path =~ s/^\Q$real_home\E/~/r : 'undef'));
}

# Links out of the test folder, pointing at a second test folder instead of anything real.
my $outside = File::Temp::tempdir('outside-XXXXXXXX', DIR => $ENV{H2_TEST_RUN});
symlink $outside, "$root/escape" or die $!;
ok(!eval { write_file("$root/escape/file", 'bad'); 1 }, "can't write through a link out of the test folder");
is_deeply(tree($outside), {}, 'nothing was written there');

# A bad starting path stops everything before the app loads.
for my $name (qw(HOME TMPDIR H2_MOD_ROOT)) {
    local $ENV{$name} = $name eq 'HOME' ? $real_home : $name eq 'TMPDIR' ? $outside : "$root/escape";
    ok(!eval { load_app(); 1 }, "a bad $name stops the test");
    like($@, qr/Unsafe test path/, '...with the right error');
    ok(!main->can('read_packages'), '...before the app loads');
}
is_deeply(tree($outside), {}, '...and before any file changes');

load_app();
ok(main->can('read_packages'), 'the app loads with safe paths');

# Once it's loaded, the app's own file changes are checked too.
write_file("$root/mods/plugins/A-Mod/main.lua", 'mod');
ok(!eval { main::do_step({ type => 'folder', path => "$outside/made" }); 1 }, "the app can't make a folder outside");
ok(!eval { main::move_item("$root/mods/plugins/A-Mod", "$outside/A-Mod", main::file_id("$root/mods/plugins/A-Mod")); 1 }, "the app can't move a mod outside");
ok(!eval { main::replace_private_file("$outside/saved", 'x'); 1 }, "the app can't save a file outside");
ok(!eval { main::private_folder($outside . '/private'); 1 }, "the app can't make a private folder outside");
is(read_file("$root/mods/plugins/A-Mod/main.lua"), 'mod', '...and the mod is still there');
is_deeply(tree($outside), {}, '...with nothing made outside');

# Plain open can't be checked, so the app only uses it to read, or for its own pipes and /dev/null.
my $plain_write = qr{\bopen\b[^;\n]*?['"](?:>|\+<)[^'"\n]*['"]\s*+,\s*+(?!'/dev/null')};
like(q{open my $file, '>:raw', $path or die;}, $plain_write, 'a plain write can be found');
unlike(SafeTest::app_source(), $plain_write,
    'the app never writes a file with plain open');

# Programs can only run through %COMMANDS, and the tests replace all of them except stty.
my $source = SafeTest::app_source();
my ($table) = $source =~ /^our %COMMANDS = \((.*?)^\);/ms;
ok($table, 'found the list of programs');
(my $rest = $source) =~ s/^our %COMMANDS = \(.*?^\);//ms;
$rest =~ s/\A#!.*\n//;
$rest =~ s{exec '/usr/bin/perl', \$0, \@ARGV}{};
$rest =~ s/no warnings 'exec';//g;    # this only turns off a message
$rest =~ s/^our \$SHORTCUT_TEXT = <<'SHORTCUT';\n.*?^SHORTCUT\n//ms;    # text that the app writes, not a program that it runs
$rest =~ s/^our \@OLD_SHORTCUT_TEXTS = \(<<'SHORTCUT'\);\n.*?^SHORTCUT\n//ms;    # earlier texts of the shortcut, the same
$rest =~ s/^our \$SHORTCUT_ICON = <<'ICON';\n[A-Za-z0-9+\/=\n]*?^ICON\n//ms;    # the icon in base64, only letters and numbers
unlike($rest, qr{['"`/ ](?:/usr)?/s?bin/}, 'no other program paths in the app');
unlike($rest, qr/(?:\bsystem|\bexec)\s*\(?\s*['"]|\bqx\b|`(?!\$COMMANDS)[^`\n]*`(?=[;,)])/, 'nothing runs a program by name');
for my $name (grep { $_ ne 'stty' && $_ ne 'perl' } keys %main::COMMANDS) {
    like($main::COMMANDS{$name}, qr{^\Q$root\E/bin/}, "$name is a test version");
}
is($main::COMMANDS{perl}, '/usr/bin/perl', 'perl stays the system interpreter for self-check');
ok(!eval { main::fetch_packages(); 1 }, 'a download fails unless the test has its own curl');

done_testing();
