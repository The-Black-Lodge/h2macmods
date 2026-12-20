# The Advanced question on Home, and save backups. No game, Steam, or internet.
use strict;
use warnings;
use Test::More;
use Time::HiRes ();
use Cwd ();
use File::Basename ();
use SafeTest qw(setup load_app make_command make_folder read_file write_file);

my $root = setup();
my $home = "$root/home";
my $data = "$home/data";
load_app(
    pgrep => make_command('pgrep', 'exit(-e "$ENV{HOME}/game-open" ? 0 : 1);'),
    df    => make_command('df', 'print "Disk 1 2 3 4 5\nx 1000 10 100000000 5% /\n";'),
    open  => make_command('open', 'open my $f, ">>", "$ENV{HOME}/opened" or exit 1; print $f "@ARGV\n"; exit 0;'),
    # The app runs osascript with HOME=/var/empty, so the test versions use the full path of the test folder.
    osascript => make_command('osascript', qq{
        my \$icons = "$root/home/icons";
        exit 1 if -e "$root/home/osascript-fails";
        my \$input = do { local \$/; <STDIN> };
        mkdir \$icons;
        open my \$log, '>>', "$root/home/osascript-log" or exit 1;
        print \$log join("|", \@ARGV[0 .. 2], \$ARGV[-1]), "|", length(\$input), "\\n";
        (my \$name = \$ARGV[-1]) =~ s{.*/}{};
        open my \$mark, '>', "\$icons/\$name" or exit 1;
        print \$mark \$input;
        exit 0;
    }),
    xattr => make_command('xattr', qq{
        (my \$name = \$ARGV[-1]) =~ s{.*/}{};
        exit 1 unless -e "$root/home/icons/\$name";
        print "00 00 00 00 00 00 00 00 04 00 00 00 00 00 00 00\\n";
        exit 0;
    }),
);
{
    no warnings qw(redefine once);
    *main::game_running = sub { return -e "$home/game-open" };
}
sub game_open { my ($open) = @_; $open ? write_file("$home/game-open", '') : unlink "$home/game-open" }

my $state = main::new_state(root => "$root/mods", data_root => $data, cache_root => "$home/cache");
sub wait_tasks {
    my $end = Time::HiRes::time() + 15;
    while (@{ $state->{tasks} } && Time::HiRes::time() < $end) { main::check_tasks($state->{tasks}); Time::HiRes::sleep(0.01) }
}
sub message { return $state->{dialog} ? join("\n", $state->{dialog}{title}, @{ $state->{dialog}{text} }) : '' }
sub ids { return map { $_->{id} } main::dialog_buttons($state->{dialog}) }

# ---- The question ----
my ($item) = grep { $_->{id} eq 'advanced' } main::menu_items($state);
ok($item && $item->{run}, 'Home has Advanced');
$item->{run}->();
is($state->{dialog}{title}, 'Advanced options', 'Advanced options opens a question');
is_deeply([ids()], [qw(saves misc reinstall uninstall cancel)], '...with these buttons in this order');
is_deeply([map { $_->{label} } main::dialog_buttons($state->{dialog})],
    ['Saves', 'Misc', 'Reinstall Hell2Pomegranate', 'Remove H2MacMods and Hell2Pomegranate', 'Cancel'],
    '...and these names');
is($state->{dialog}{choice}, 'saves', '...and Saves is selected first');
ok(!(grep { $_ eq 'profiles' } ids()), '...and Profile options is on Home, not here');
is(scalar(main::dialog_button_layout($state->{dialog}, 76)), 5, 'each button has its own line');
is((main::dialog_button_layout($state->{dialog}, 76))[4][0][1], 70, '...as wide as the question');
my ($t, $l, @box) = main::render_box($state, 90, 40);
my @edges = grep { /\x{2502} \x{250C}\x{2500}{74}\x{2510} \x{2502}/ } map { s/\e\[[\d;]*m//gr } @box;
is(scalar @edges, 5, 'the drawn buttons fill the question');
is(scalar(grep { /\e\[38;5;215m\x{250C}/ } @box), 1, 'the top border of the selected button is light orange');
ok((grep { /\e\[38;5;215m\x{2502}\e\[0m\e\[97m/ } @box), '...and its sides');
is(scalar(grep { /\e\[92m\x{250C}/ } @box), 4, '...and the borders of the other buttons stay light green');
main::handle_action($state, 'down', 20);
is($state->{dialog}{choice}, 'misc', 'Down moves to the next button');
main::handle_action($state, 'up', 20);
is($state->{dialog}{choice}, 'saves', 'Up moves back');
main::handle_mouse($state, { kind => 'wheel', way => 'down' }, 90, 40) for 1 .. 2;
is($state->{dialog}{choice}, 'reinstall', 'the mouse wheel moves down the buttons, one for each step');
main::handle_mouse($state, { kind => 'wheel', way => 'up' }, 90, 40);
is($state->{dialog}{choice}, 'misc', '...and up');
main::handle_mouse($state, { kind => 'wheel', way => 'up' }, 90, 40) for 1 .. 3;
is($state->{dialog}{choice}, 'saves', '...and stops at the first button');
main::handle_mouse($state, { kind => 'wheel', way => 'down' }, 90, 40) for 1 .. 20;
is($state->{dialog}{choice}, 'cancel', '...and at the last button');
main::handle_mouse($state, { kind => 'wheel', way => 'up' }, 90, 40) for 1 .. 20;
ok($state->{dialog}, '...and it never uses a button');

# In Terminal's first window size, 80 by 24, all the buttons fit. In a shorter window, they share borders.
main::fit_screen($state, 80, 24);
my ($top24, $left24, @box24) = main::render_box($state, 80, 24);
ok(!$state->{dialog}{hidden} && $top24 + @box24 - 1 <= 24, 'Advanced options fits in an 80 by 24 window');
main::fit_screen($state, 80, 18);
my ($top18, $left18, @box18) = main::render_box($state, 80, 18);
is($state->{dialog}{style}, 'shared', 'in a shorter window, the buttons share borders');
ok($top18 + @box18 - 1 <= 18, '...and the whole box fits');
my @labels18 = grep { /\x{2502} \x{2502}/ } map { s/\e\[[\d;]*m//gr } @box18;
is(scalar @labels18, 5, '...with all the buttons');
my @found = map { main::dialog_button_at($state, $state->{dialog}{button_at}{x} + 3, $state->{dialog}{button_at}{y1} + 1 + 2 * $_) } 0 .. 4;
is_deeply(\@found, [ids()], '...and a click on each one finds it');
$state->{dialog}{choice} = 'misc';
(undef, undef, @box18) = main::render_box($state, 80, 18);
my @orange = grep { /\e\[38;5;215m[\x{251C}\x{250C}\x{2514}]/ } @box18;
is(scalar @orange, 2, 'with shared borders, the borders above and below the selected button are light orange');
ok(!(grep { /\e\[38;5;215m\x{250C}/ } @box18), '...and not the top border of the first button');

# Saves and Misc are questions of the same form.
$state->{deliberate} = 1;
main::use_dialog_button($state, 'saves');
is($state->{dialog}{title}, 'Saves', 'Saves opens a question');
is_deeply([map { $_->{label} } main::dialog_buttons($state->{dialog})], ['Back up saves', 'Open save backups folder', 'Cancel'], '...with the save buttons');
is($state->{dialog}{choice}, 'backup', '...and Back up saves is selected first');
main::open_advanced($state);
main::use_dialog_button($state, 'misc');
is($state->{dialog}{title}, 'Misc', 'Misc opens a question');
is_deeply([map { $_->{label} } main::dialog_buttons($state->{dialog})],
    ['Open mod/log folder', 'Create desktop shortcut', 'Add h2macmods to PATH', '[x] Show mod browser help', 'Cancel'], '...with the other buttons');
is($state->{dialog}{choice}, 'folder', '...and Open mod/log folder is selected first');
main::use_dialog_button($state, 'browse_help');
ok(main::app_flag($state->{data_root}, 'hide_browse_help'), 'Show mod browser help turns the help off');
is($state->{dialog}{title}, 'Misc', '...and Misc stays open');
is((grep { $_->{id} eq 'browse_help' } main::dialog_buttons($state->{dialog}))[0]{label}, '[ ] Show mod browser help', '...with the box clear');
is($state->{dialog}{choice}, 'browse_help', '...and the same button selected');
main::use_dialog_button($state, 'browse_help');
ok(!main::app_flag($state->{data_root}, 'hide_browse_help'), '...and again turns it on');
main::cancel_dialog($state);
main::open_advanced($state);
main::fit_screen($state, 100, 40);
main::render_box($state, 100, 40);
is($state->{dialog}{style}, 'full', 'a tall window has the usual buttons');
main::cancel_dialog($state);

# ---- Desktop shortcut ----
{
    no warnings 'once';
    local $ENV{HOME} = $home;
    my $shortcut = "$home/Desktop/H2MacMods.command";
    my $old = "$home/Desktop/h2macmods.command";
    my $log = "$home/osascript-log";
    sub desktop_names { opendir my $dir, "$home/Desktop" or return (); return sort grep { !/\A\./ } readdir $dir }
    sub styled { return -e $log ? scalar(() = read_file($log) =~ /\n/g) : 0 }
    main::create_shortcut($state);
    like(message(), qr/no Desktop folder/, 'without a Desktop folder, the app says so');
    main::cancel_dialog($state);
    mkdir "$home/Desktop" or die $!;
    main::create_shortcut($state);
    like(message(), qr/The shortcut is at/, 'the app makes the Desktop shortcut');
    main::cancel_dialog($state);
    ok(-x $shortcut, '...and it can run');
    is_deeply([desktop_names()], ['H2MacMods.command'], '...with the name H2MacMods.command');
    like(read_file($log), qr{\A-l\|JavaScript\|-e\|\Q$shortcut\E\|\d+\n\z}, '...and the app sets its icon and hides its ending');
    is(read_file("$home/icons/H2MacMods.command"), $main::SHORTCUT_ICON, '...with the icon');
    main::create_shortcut($state);
    like(message(), qr/already at/, 'a second time, the app says that it is there');
    main::cancel_dialog($state);
    main::open_misc($state);
    my ($button) = grep { $_->{id} eq 'shortcut' } main::dialog_buttons($state->{dialog});
    is($button->{label}, 'Remove desktop shortcut', 'with the shortcut there, Advanced offers to remove it');
    main::cancel_dialog($state);
    main::remove_shortcut($state);
    like(message(), qr/Removed the shortcut/, 'the app removes its shortcut');
    main::cancel_dialog($state);
    ok(!-e $shortcut, '...and the file is gone');
    main::open_misc($state);
    ($button) = grep { $_->{id} eq 'shortcut' } main::dialog_buttons($state->{dialog});
    is($button->{label}, 'Create desktop shortcut', '...and Advanced offers to make it again');
    main::cancel_dialog($state);
    main::remove_shortcut($state);
    like(message(), qr/changed or is not there/, 'with no shortcut, the app says so');
    main::cancel_dialog($state);

    # The installer must know the shortcut that the app makes, so that --remove can delete it.
    my $installer = do { open my $f, '<', Cwd::realpath(File::Basename::dirname(__FILE__) . '/..') . "/install-h2macmods" or die $!; local $/; <$f> };
    ok(defined $installer && index($installer, $main::SHORTCUT_TEXT) >= 0, 'the installer has the same shortcut text');
    ok(defined $installer && index($installer, $main::OLD_SHORTCUT_TEXTS[0]) >= 0, '...and the same earlier shortcut text');
    ok(defined $installer && index($installer, q{our $PATH_LINE = '} . $main::PATH_LINE . q{'}) >= 0, '...and the same PATH line');
    ok(defined $installer && index($installer, "our \$SHORTCUT_NAME = '$main::SHORTCUT_NAME';") >= 0
        && index($installer, "our \$OLD_SHORTCUT_NAME = '$main::OLD_SHORTCUT_NAME';") >= 0, '...and the same shortcut names');
    {
        require MIME::Base64;
        my $repo = Cwd::realpath(File::Basename::dirname(__FILE__) . '/..');
        is(MIME::Base64::decode_base64($main::SHORTCUT_ICON), read_file("$repo/assets/shortcut-icon.png"), 'the icon in the app is assets/shortcut-icon.png');
    }

    # An update: the app gives an old shortcut the new name and the icon when it starts.
    unlink $log;
    unlink glob "$home/icons/*";
    write_file($old, $main::OLD_SHORTCUT_TEXTS[0]);
    chmod 0755, $old;
    main::open_misc($state);
    ($button) = grep { $_->{id} eq 'shortcut' } main::dialog_buttons($state->{dialog});
    is($button->{label}, 'Remove desktop shortcut', 'with the old shortcut there, Advanced offers to remove it');
    main::cancel_dialog($state);
    is(main::update_desktop_shortcut(), $shortcut, 'the app gives the old shortcut the new name');
    is_deeply([desktop_names()], ['H2MacMods.command'], '...exactly, with no other file');
    is(read_file($shortcut), $main::SHORTCUT_TEXT, '...and the current text, which starts the app with --shortcut');
    ok(-x $shortcut, '...and it can run');
    is(styled(), 1, '...and the app sets the icon');
    main::update_desktop_shortcut();
    is(styled(), 1, 'when the shortcut has an icon, the app does not set it again');
    unlink "$home/icons/H2MacMods.command";
    main::update_desktop_shortcut();
    is(styled(), 2, '...and when it has no icon, the app sets it');
    write_file("$home/osascript-fails", '');
    unlink "$home/icons/H2MacMods.command";
    is(main::update_desktop_shortcut(), $shortcut, 'if the icon cannot change, the shortcut stays and works');
    unlink "$home/osascript-fails";
    unlink $shortcut;
    is(main::update_desktop_shortcut(), undef, 'with no shortcut, the app changes nothing');
    write_file($old, "#!/bin/sh\necho mine\n");
    unlink $log;
    is(main::update_desktop_shortcut(), undef, 'a different file with the old name is not the shortcut');
    is_deeply([desktop_names()], ['h2macmods.command'], '...and the app does not rename it');
    is(styled(), 0, '...or change its icon');
    unlink $old;
    write_file($old, $main::OLD_SHORTCUT_TEXTS[0]);
    main::remove_shortcut($state);
    like(message(), qr/Removed the shortcut.*h2macmods\.command/, 'the app removes a shortcut with the old name');
    main::cancel_dialog($state);
    is_deeply([desktop_names()], [], '...and the file is gone');
    write_file($old, $main::SHORTCUT_TEXT);
    main::create_shortcut($state);
    like(message(), qr/already at/, 'with the old shortcut there, Create desktop shortcut says it is there');
    main::cancel_dialog($state);
    is_deeply([desktop_names()], ['H2MacMods.command'], '...and gives it the new name');

    unlink $shortcut;
    write_file($shortcut, "#!/bin/sh\necho mine\n");
    main::create_shortcut($state);
    like(message(), qr/different file/, 'the app does not replace a different file');
    main::cancel_dialog($state);
    main::remove_shortcut($state);
    like(message(), qr/changed or is not there/, '...and does not remove it');
    main::cancel_dialog($state);
    is(read_file($shortcut), "#!/bin/sh\necho mine\n", '...and the file is unchanged');
    unlink $shortcut;
    write_file("$home/target", 'x');
    symlink "$home/target", $shortcut or die $!;
    main::create_shortcut($state);
    like(message(), qr/different file/, 'the app does not write through a link');
    main::cancel_dialog($state);
    is(read_file("$home/target"), 'x', '...and the link target is unchanged');
    unlink $shortcut;
}

# ---- Add to PATH ----
{
    local $ENV{HOME} = $home;
    local $ENV{PATH} = '/usr/bin:/bin';
    local $ENV{SHELL} = '/bin/zsh';
    local $ENV{ZDOTDIR};
    my $rc = "$home/.zshrc";
    write_file($rc, "export EDITOR=vim\n");
    main::add_app_to_path($state);
    like(message(), qr/Added the PATH line to .*\.zshrc.*copy of the earlier file/s, 'the app adds the PATH line and keeps a copy');
    main::cancel_dialog($state);
    like(read_file($rc), qr/EDITOR=vim\n\n# Added by the h2macmods installer\nexport PATH="\$HOME\/\.local\/bin:\$PATH"\n\z/, '...at the end of the file');
    is(read_file("$rc.h2macmods-bak"), "export EDITOR=vim\n", '...and the copy has the earlier text');
    main::add_app_to_path($state);
    like(message(), qr/already on PATH/, 'a second time, the app does not add it again');
    main::cancel_dialog($state);
    main::open_misc($state);
    my ($button) = grep { $_->{id} eq 'path' } main::dialog_buttons($state->{dialog});
    is($button->{label}, 'Remove h2macmods from PATH', 'with the line there, Advanced offers to remove it');
    main::cancel_dialog($state);
    main::remove_app_from_path($state);
    like(message(), qr/Removed the PATH line from .*copy of the earlier file.*new Terminal windows/s, 'the app removes the PATH line');
    main::cancel_dialog($state);
    is(read_file($rc), "export EDITOR=vim\n", '...and the file is the same as before the app added it');
    like(read_file("$rc.h2macmods-bak-2"), qr/Added by the h2macmods installer/, '...and a copy has the line');
    main::open_misc($state);
    ($button) = grep { $_->{id} eq 'path' } main::dialog_buttons($state->{dialog});
    is($button->{label}, 'Add h2macmods to PATH', '...and Advanced offers to add it again');
    main::cancel_dialog($state);

    # Text around the line stays. A changed line is not removed.
    write_file($rc, "a\n# Added by the h2macmods installer\nexport PATH=\"\$HOME/.local/bin:\$PATH\"\nb\n");
    main::remove_app_from_path($state);
    main::cancel_dialog($state);
    is(read_file($rc), "a\nb\n", 'the app removes only the line and its label');
    write_file($rc, "# Added by the h2macmods installer\nexport PATH=\"\$HOME/.local/bin:\$PATH:/x\"\n");
    main::remove_app_from_path($state);
    like(message(), qr/Cannot find the PATH line/, 'the app does not remove a changed line');
    main::cancel_dialog($state);
    is(read_file($rc), "# Added by the h2macmods installer\nexport PATH=\"\$HOME/.local/bin:\$PATH:/x\"\n", '...and the file is unchanged');
    unlink $rc;
    unlink glob("$rc.h2macmods-bak*");
    write_file($rc, "export EDITOR=vim\n");
    main::add_app_to_path($state);
    main::cancel_dialog($state);

    # A line that only runs a program from ~/.local/bin does not put it on PATH.
    unlink $rc;
    unlink glob("$rc.h2macmods-bak*");
    write_file($rc, qq{eval "\$(~/.local/bin/mise activate)"\n# export PATH=\$HOME/.local/bin:\$PATH\n});
    main::add_app_to_path($state);
    like(message(), qr/Added the PATH line/, 'a line that runs a program from the folder, or a comment, does not count');
    main::cancel_dialog($state);
    write_file($rc, "export EDITOR=vim\n");
    unlink glob("$rc.h2macmods-bak*");
    main::add_app_to_path($state);
    main::cancel_dialog($state);

    # An earlier copy is never replaced.
    write_file($rc, "first\n");
    main::add_app_to_path($state);
    main::cancel_dialog($state);
    is(read_file("$rc.h2macmods-bak"), "export EDITOR=vim\n", 'an earlier copy stays');
    is(read_file("$rc.h2macmods-bak-2"), "first\n", '...and the new copy has a different name');

    {
        local $ENV{PATH} = "/usr/bin:$home/.local/bin";
        write_file($rc, "nothing\n");
        main::add_app_to_path($state);
        like(message(), qr/already on PATH. Another setting put it there, so it cannot be removed here/,
            'the app does not change the file when PATH has the folder, and says why it cannot remove it');
        main::cancel_dialog($state);
        main::open_misc($state);
        my ($button) = grep { $_->{id} eq 'path' } main::dialog_buttons($state->{dialog});
        is($button->{label}, 'Add h2macmods to PATH', '...and Advanced does not offer to remove a setting that it did not add');
        main::cancel_dialog($state);
        is(read_file($rc), "nothing\n", '...and the file is unchanged');
    }

    unlink $rc;
    write_file("$home/real-rc", "x\n");
    symlink "$home/real-rc", $rc or die $!;
    main::add_app_to_path($state);
    like(message(), qr/is a link or not a file/, 'the app does not change a linked settings file');
    main::cancel_dialog($state);
    is(read_file("$home/real-rc"), "x\n", '...and the target is unchanged');
    unlink $rc;

    local $ENV{SHELL} = '/opt/homebrew/bin/fish';
    main::add_app_to_path($state);
    like(message(), qr/Only zsh and bash are supported/, 'other shells get the manual step');
    main::cancel_dialog($state);
}

# ---- Back up saves ----
my $saves = "$home/Library/Application Support/Supergiant Games/Hades II";
main::back_up_saves($state);
wait_tasks();
like(message(), qr/Cannot find the Hades II save folder/, 'without saves, the app says so');
main::cancel_dialog($state);

write_file("$saves/Profile1.sav", 'SAVE-ONE');
write_file("$saves/sub/Profile2.sav", 'SAVE-TWO');
game_open(1);
main::back_up_saves($state);
like(message(), qr/Close Hades II/, 'the app does not back up saves while the game is open');
main::cancel_dialog($state);
game_open(0);

main::back_up_saves($state);
wait_tasks();
like(message(), qr/The backup is in/, 'the app says where it saved the backup');
main::cancel_dialog($state);
opendir my $dh, "$data/save-backups" or die $!;
my @made = grep { !/^\./ } readdir $dh;
closedir $dh;
is(scalar @made, 1, 'there is one backup folder');
like($made[0], qr/\A\d{4}-\d\d-\d\d \d\d-\d\d-\d\d\z/, '...with the date and time as its name');
is(read_file("$data/save-backups/$made[0]/Profile1.sav"), 'SAVE-ONE', '...with a copy of each save file');
is(read_file("$data/save-backups/$made[0]/sub/Profile2.sav"), 'SAVE-TWO', '...also in folders');
is(read_file("$saves/Profile1.sav"), 'SAVE-ONE', 'the saves do not change');

# A second backup in the same second gets a different name.
my $first = main::make_save_backup(data_root => $data);
my $second = main::make_save_backup(data_root => $data);
isnt($first->{path}, $second->{path}, 'each backup has its own folder');

# ---- Open save backups folder ----
main::view_save_backups($state);
is(read_file("$home/opened"), "$data/save-backups\n", 'Open save backups folder opens the folder of backups');
ok(!$state->{dialog}, '...with no message');

# ---- Open mod folder ----
my $loader_root = "$home/Library/Application Support/Hell2Pomegranate";
unlink "$home/opened";
main::open_mod_folder($state);
like(message(), qr/not there/, 'Open mod folder says so when the folder is not there');
main::cancel_dialog($state);
ok(!-e "$home/opened", '...and opens nothing');
make_folder($loader_root);
main::open_mod_folder($state);
is(read_file("$home/opened"), "$loader_root\n", 'Open mod folder opens the Hell2Pomegranate folder');
ok(!$state->{dialog}, '...with no message');
unlink "$home/opened";
write_file("$loader_root/LogOutput.log", "log\n");
main::open_mod_folder($state);
is(read_file("$home/opened"), "-R $loader_root/LogOutput.log\n", '...and selects LogOutput.log when it is there');
unlink "$home/opened";


# ---- While the app works ----
sub footer { return main::render_footer($state, 80) }
{
    # A task that waits for a file, so the test can see the app while it works.
    main::start_work($state, busy => 1,
        work   => sub { select undef, undef, undef, 0.05 until -e "$home/go-on"; return 1 },
        done   => sub { },
        failed => sub { },
    );
    ok(main::app_busy($state), 'work that the user starts makes the app busy');
    my $line = footer();
    like($line, qr/\A\e\[38;5;215m/, 'the bottom line is orange');
    like($line =~ s/\e\[[\d;]*m//gr, qr/\A\Q${\ main::spinner()} Working...\E\s+h2mm: \S+ \z/, '...and says Working... with a spinner, and the version');
    ok((grep { $_ eq main::spinner() } map { chr } 0x2800 .. 0x28FF), q{...that is one braille frame});
    $state->{screens} = [{ name => 'landing' }];
    my $before = main::screen($state)->{item} // '';
    main::handle_action($state, 'down', 20);
    main::handle_action($state, 'enter', 20);
    is(main::screen($state)->{item} // '', $before, 'keys do nothing while the app works');
    ok(!$state->{dialog} && @{ $state->{screens} } == 1, '...and open nothing');
    main::handle_mouse($state, { kind => 'click', x => 40, y => 10 }, 80, 30);
    ok(!$state->{dialog} && @{ $state->{screens} } == 1, 'clicks do nothing too');
    main::handle_action($state, 'quit', 20);
    ok(!$state->{quit}, 'q does not close the app before the work ends');
    write_file("$home/go-on", '');
    wait_tasks();
    ok(!main::app_busy($state), 'when the work ends, the app is not busy');
    ok($state->{quit}, '...and q closes the app then');
    unlike(footer(), qr/Working/, '...and the keys come back');
    delete $state->{quit};
}


# ---- Settings that Uninstall moves aside ----
{
    my $linked = "$root/linked-mods";
    mkdir $linked or die $!;
    write_file("$root/elsewhere/keep.cfg", "keep\n");
    symlink "$root/elsewhere", "$linked/config" or die $!;
    ok(!eval { main::move_settings_aside($linked, $data); 1 }, 'a settings folder that is a link is not moved');
    is(read_file("$root/elsewhere/keep.cfg"), "keep\n", '...and the files it points to stay');
    is(main::move_settings_aside("$root/no-mods", $data), undef, 'with no settings folder, nothing moves');
}

done_testing();
