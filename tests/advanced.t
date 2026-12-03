# The Advanced question on Home, and save backups. No game, Steam, or internet.
use strict;
use warnings;
use Test::More;
use Time::HiRes ();
use SafeTest qw(setup load_app make_command read_file write_file);

my $root = setup();
my $home = "$root/home";
my $data = "$home/data";
load_app(
    pgrep => make_command('pgrep', 'exit(-e "$ENV{HOME}/game-open" ? 0 : 1);'),
    df    => make_command('df', 'print "Disk 1 2 3 4 5\nx 1000 10 100000000 5% /\n";'),
    open  => make_command('open', 'open my $f, ">>", "$ENV{HOME}/opened" or exit 1; print $f "@ARGV\n"; exit 0;'),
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
is_deeply([ids()], [qw(backup backups reinstall uninstall cancel)], '...with these buttons in this order');
is_deeply([map { $_->{label} } main::dialog_buttons($state->{dialog})],
    ['Back up saves', 'View save backups', 'Reinstall mod loader', 'Uninstall mod loader and all mods', 'Cancel'],
    '...and these names');
is(scalar(main::dialog_button_layout($state->{dialog}, 76)), 5, 'each button has its own line');
is((main::dialog_button_layout($state->{dialog}, 76))[4][0][1], 70, '...as wide as the question');
my ($t, $l, @box) = main::render_box($state, 90, 40);
my @edges = grep { /\x{2502} \x{250C}\x{2500}{74}\x{2510} \x{2502}/ } map { s/\e\[[\d;]*m//gr } @box;
is(scalar @edges, 5, 'the drawn buttons fill the question');
main::handle_action($state, 'down', 20);
is($state->{dialog}{choice}, 'backups', 'Down moves to the next button');
main::handle_action($state, 'up', 20);
is($state->{dialog}{choice}, 'backup', 'Up moves back');
main::cancel_dialog($state);

# ---- Back up saves ----
my $saves = "$home/Library/Application Support/Supergiant Games/Hades II";
main::back_up_saves($state);
wait_tasks();
like(message(), qr/did not find the Hades II save folder/, 'without saves, the app says so');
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
like(message(), qr/saved the backup in/, 'the app says where it saved the backup');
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

# ---- View save backups ----
main::view_save_backups($state);
is(read_file("$home/opened"), "$data/save-backups\n", 'View save backups opens the folder of backups');
ok(!$state->{dialog}, '...with no message');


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
    is($line =~ s/\e\[[\d;]*m//gr =~ s/\s+\z//r, main::spinner() . ' Working...', '...and says Working... with a spinner');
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
