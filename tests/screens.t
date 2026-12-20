# Moving between screens, keeping each list's place, and tasks.
use strict;
use warnings;
use utf8;
use Test::More;
use Time::HiRes ();
use SafeTest qw(setup load_app make_mod make_command package_data read_file write_file tree);

my $root = setup();
my $mods = "$root/mods";
load_app(
    pgrep => make_command('pgrep', 'exit 1;'),
    open  => make_command('open', 'open my $f, ">>", "$ENV{HOME}/opened"; print $f "@ARGV\n"; exit(-e "$ENV{HOME}/fail" ? 1 : 0);'),
);

my $state;
sub press { for my $action (@_) { main::handle_action($state, $action, 20) } }
sub name { return main::screen($state)->{name} }
sub shown { my ($width, $height) = @_; local $ENV{NO_COLOR} = 1; return join("\n", main::render_screen($state, $width || 100, $height || 30)) =~ s/\e\[[\d;]*m//gr }

# Selects a line by its id, using only movement keys.
# On Home, Left and Right move across a row. Down moves to the next row.
sub select_item {
    my ($id) = @_;
    press('top');
    for (0 .. 300) {
        # Go to the start of the row, then look along it.
        for (0 .. 20) { my $at = current_id(); press('left'); last if current_id() eq $at }
        for (0 .. 20) {
            return 1 if current_id() eq $id;
            my $at = current_id();
            press('right');
            last if current_id() eq $at;
        }
        my $before = current_id();
        press('down');
        return 0 if current_id() eq $before;
    }
    return 0;
}
sub current_id {
    my $screen = main::screen($state);
    my @lines = main::menu_lines($state, $state->{width} || 80);
    return $lines[main::menu_position($screen, @lines)]{item}{id};
}
sub choose { my ($id) = @_; return select_item($id) && do { press('enter'); 1 } }
sub ids { return map { $_->{id} } main::menu_items($state) }

sub set_packages {
    my (@names) = @_;
    $state->{all}   = main::prepare_rows([map { package_data($_) } @names]);
    $state->{total} = @names;
    $state->{info}{thunderstore}{checked} = time;
    my $found = main::inspect_mods($mods);
    $state->{mods} = { map { $_ => $found->{$_} } grep { $found->{$_} } @names };
    main::update_lists($state);
}

# ---- Every route ----
$state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
is(name(), 'landing', 'the app opens on Landing, before there is a mod list');
sub open_area {
    my ($to) = @_;
    $state->{screens} = [{ name => 'landing' }];
    return 0 unless choose('mods') && name() eq 'browse';
    return 1 if $to eq 'browse';
    press('filters');
    return name() eq $to;
}
for my $to (qw(browse filters)) {
    ok(open_area($to), "can open $to");
    is(name(), $to, '...which opens it');
    unlike(shown(), qr/Activity|\?: help/, '...with no Activity or help in the key line');
    press('escape') while name() ne 'landing';
    is(name(), 'landing', '...and Esc goes back to Home');
    open_area($to);
    press('quit');
    my $back = $to eq 'filters' ? 'browse' : 'landing';
    is(name(), $back, '...and q goes back one screen');
    press('escape') while name() ne 'landing';
}
ok(!$state->{quit}, 'Home is still open');
press('escape');
ok($state->{quit}, 'Esc quits from Home, the same as q');

# ---- Unavailable functions and the game location ----
$state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
for my $screen (qw(landing filters)) {
    $state->{screens} = [{ name => $screen }];
    for my $item (grep { $_->{error} } main::menu_items($state)) {
        choose($item->{id});
        is(name(), $screen, "$screen: $item->{id} does nothing and stays here");
    }
}
$state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
is_deeply([ids()], [qw(modded unmodded mods profiles developer advanced discord repo quit why find location)],
    q{without the game, Home has both starts, the links, and the find step});
my %first = map { $_->{id} => $_ } main::menu_items($state);
like($first{modded}{error}, qr/needs the Hades II location/, q{...and Start modded is dimmed with the reason});
ok(!$first{modded}{run}, q{...and does not start});
like(shown(), qr/Find Hades II/, q{...and the find step shows on Home});
$state->{game} = { app => q{/tmp/Hades II.app}, version => q{1}, build => q{1}, flags => q{4} };
is_deeply([ids()], [qw(modded unmodded mods profiles developer advanced discord repo quit)], q{when the game is found, the find step goes});
ok(!$state->{dialog}, q{...and the app does not ask to scan});
delete $state->{game};
press(q{top});
ok(choose(q{mods}), q{Mods is on Home without the game});
is(name(), q{browse}, q{...and opens the mod list});
is($state->{dialog}{title}, q{Mod browser}, q{...and shows the mod browser help the first time});
press(q{escape});
ok(!$state->{dialog}, q{...and Esc closes the help});
press(q{escape});
is(name(), q{landing}, q{...and Esc returns});
ok(choose(q{mods}), q{Mods opens again});
ok(!$state->{dialog}, q{...and the help does not show again in the same run});
press(q{escape});

# ---- Home and links ----
$state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
$state->{width} = 100;
my @home = main::render_screen($state, 100, 30);
is(main::landing_default_id(
    { item => { id => 'recover' }, part => 0 },
    { item => { id => 'modded' }, part => 0 },
    { item => { id => 'unmodded' }, part => 0 },
    { item => { id => 'mods' }, part => 0 },
), 'modded', 'Home marks Start modded when it is shown');
is(main::landing_default_id(
    { item => { id => q{modded}, error => q{no} }, part => 0 },
    { item => { id => q{unmodded} }, part => 0 },
), q{unmodded}, q{...but not when Start modded is dimmed});
{
    # Browse mods and Profile options are on one row. Developer options and Advanced options are on the row below.
    local $state->{profile} = { %{ $state->{profile} || {} }, dev_mode => 1 };
    my @lines = split /\n/, shown(100, 40);
    my ($browse) = grep { $lines[$_] =~ /Browse.*\x{2502}.*\x{2502} *Profile options *\x{2502}/ } 0 .. $#lines;
    ok(defined $browse, 'Home shows Browse mods and Profile options on one row');
    my ($at) = grep { $lines[$_] =~ /\x{2502} *Developer options *\x{2502}.*\x{2502} *Advanced options *\x{2502}/ } 0 .. $#lines;
    ok(defined $at && defined $browse && $at > $browse, '...and Developer options and Advanced options on the row below');
    my @raw = main::render_screen($state, 100, 40);
    ok(!(grep { /Developer options/ && /\e\[2m/ } @raw), '...and with dev mode on, Developer options is not gray');
    $state->{profile}{dev_mode} = 0;
    ok((grep { /Developer options/ && /\e\[2m/ } main::render_screen($state, 100, 40)), 'with dev mode off, Developer options is gray');
}
like($home[0], qr/\e\[92m/, 'the Home mark is light green');
like($home[0], qr/\e\[38;5;215m\x{250C}\x{2500}\x{2510}/, 'the 2 in the Home mark is light orange');
like($home[0], qr/\x{2510}\e\[0m \z/, 'the Home mark stays at the top right, with one empty column after it');
ok((grep { (my $plain = $_) =~ s/\e\[[\d;]*m//g; $plain =~ /\x{2502}/ && $plain =~ /\x{2192}/ && /\e\[97m/ && /\e\[38;5;215m\x{2502}/ } @home),
    'the selected button text is white and its border is light orange');
{
    # The top border of the selected button is orange, and the others stay green.
    my @tops = grep { (my $plain = $_) =~ s/\e\[[\d;]*m//g; $plain =~ /\x{250C}/ } @home;
    ok((grep { /\e\[38;5;215m\x{250C}/ } @tops) && (grep { /\e\[92m\x{250C}/ } @tops), '...and only its top border is orange');
}
my @bare = map { s/\e\[[\d;]*m//gr } @home;
my ($box) = grep { /\A *\x{250C}\x{2500}+\x{2510}/ } @bare;
like($box, qr/\A *\x{250C}/, 'a Home button uses the question border');
my ($lead) = $box =~ /\A( *)/;
my ($trail) = $box =~ /( *)\z/;
ok(abs(length($lead) - length($trail)) <= 1, 'the Home button is centered');
ok((grep { /\x{2502} \x{2192} Start unmodded/ } @bare), q{the selected button leaves a space before the right arrow});
my $strip = sub { $_[0] =~ s/\e\[[\d;]*m//gr };
like($home[-4], qr/\e\[92m/, 'the line above Discord and GitHub is light green');
like($strip->($home[-4]), qr/\A\x{2500}+\z/, 'that line crosses the whole window');
like($home[-3], qr/\e\[92m {2}Discord/, 'Discord and GitHub text is light green');
like($strip->($home[-3]), qr/\A {2}Discord {4}GitHub/, 'Discord and GitHub sit at the bottom left');
like($strip->($home[-2]), qr/\A\x{2500}+\z/, 'a line crosses below Discord and GitHub');
like($home[-2], qr/\e\[92m/, 'the line below Discord and GitHub is light green');
unlike($home[-1], qr/Hades II is open/, 'Home does not show the status line');
is(current_id(), q{unmodded}, q{without the game, Home starts on Start unmodded});
ok((grep { /Start modded/ && /\e\[2m/ } @home), q{...and Start modded is gray});
# With the game location, the find lines go, so Down from Browse reaches the links.
$state->{game} = { app => q{/tmp/Hades II.app}, version => q{1}, build => q{1}, flags => q{4} };
press(q{down});
is(current_id(), q{profiles}, q{Down keeps the column of Start unmodded and moves to Profile options});
press(q{left});
is(current_id(), q{mods}, q{Left moves from Profile options to Browse});
press(q{right});
press(q{down});
is(current_id(), q{advanced}, q{Down keeps the column and moves to Advanced});
press(q{down});
is(current_id(), q{repo}, q{Down keeps the column and lands on GitHub});
press(q{left});
is(current_id(), q{discord}, q{Left moves from GitHub to Discord});
press(q{up});
is(current_id(), q{developer}, q{Up keeps the column and moves to Developer options, also when it is gray});
press(q{up});
is(current_id(), q{mods}, q{...and then to Browse});
press(q{down});
press(q{down});
is(current_id(), q{discord}, q{Down keeps the column and lands on Discord});
press(q{right});
{
    my $libs = {
        status => 'intact', state => 'installed', can_change => 1,
        h2macos_version => '0.1.0',
        active => { kind => 'known_h2macos', version => '0.1.0' },
        orig => { kind => 'original' },
    };
    my $waiting = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
    $waiting->{width} = 100;
    main::render_screen($waiting, 100, 30);
    is(main::screen($waiting)->{item}, q{unmodded}, q{Home waits on Start unmodded until Start modded is allowed});
    $waiting->{libraries} = $libs;
    main::render_screen($waiting, 100, 30);
    is(main::screen($waiting)->{item}, 'modded', 'Home marks Start modded when that start becomes allowed');
    my $held = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
    $held->{width} = 100;
    main::render_screen($held, 100, 30);
    main::handle_action($held, 'down', 20);
    $held->{libraries} = { %$libs };
    main::render_screen($held, 100, 30);
    is(main::screen($held)->{item}, q{profiles}, q{a chosen Home line stays put when Start modded is allowed});
}
my $top = qr/\A *\x{250C}\x{2500}+\x{2510}/;
my @wide_raw = main::render_screen($state, 80, 30);
ok((grep { (my $plain = $_) =~ s/\e\[[\d;]*m//g; $plain =~ /\A *\x{250C}\x{2500}+\x{2510}/ && /\e\[92m/ && !/\e\[1;92m/ } @wide_raw),
    'an unselected button keeps a light green border');
ok((grep { (my $plain = $_) =~ s/\e\[[\d;]*m//g; $plain =~ /\x{2502}/ && $plain !~ /\x{2192}/ } @wide_raw),
    'an unselected button leaves the arrow slot empty');
is(scalar(grep { /$top/ } map { s/\e\[[\d;]*m//gr } @wide_raw), 3, q{Home shows the starts on one row, then Browse and Profile options, then Developer and Advanced});
ok(!(grep { /\x{2502}.*Browse/ } map { s/\e\[[\d;]*m//gr } main::render_screen($state, 20, 30)), q{a narrow window keeps a long label as text});
my $narrow_text = join "\n", map { s/\e\[[\d;]*m//gr } main::render_screen($state, 20, 30);
like($narrow_text, qr/Browse and manage/, 'a narrow window shows the full Browse label');
ok((grep { /\e\[92m {2}Browse/ } main::render_screen($state, 20, 30)), '...in light green when it is not selected');
$state->{width} = 80;
main::render_screen($state, 80, 30);
my @menu = main::menu_lines($state, 80);
my ($hit) = grep { $menu[$_->{index}]{item}{id} eq 'discord' } @{ main::screen($state)->{hits} };
ok($hit, 'Discord has a click area');
my $white = sub { my ($name) = @_; scalar grep { /\e\[97m(?: {2}|\x{2192} )\Q$name\E/ } main::render_screen($state, 80, 30) };
press('up');
my $keyed = $menu[ main::screen($state)->{at} ]{item}{id};
isnt($keyed, 'discord', 'a key selects a button that is not Discord');
main::handle_mouse($state, { kind => 'hover', x => $hit->{x1}, y => $hit->{y1} }, 80, 30);
is(main::screen($state)->{at}, $hit->{index}, 'the pointer on Discord selects it');
ok($white->('Discord'), '...so Discord text turns white');
main::handle_mouse($state, { kind => 'hover', x => 1, y => 1 }, 80, 30);
is(main::screen($state)->{at}, $hit->{index}, 'the pointer off a button keeps the selection');
press('up');
isnt(main::screen($state)->{at}, $hit->{index}, 'a movement key moves the selection from the pointer');
ok(!$white->('Discord'), '...so Discord text is not white');
main::handle_mouse($state, { kind => 'click', x => int(($hit->{x1} + $hit->{x2}) / 2), y => $hit->{y1} }, 80, 30);
ok($state->{dialog}, 'a click on Discord asks before opening');
is($state->{dialog}{choice}, 'cancel', '...and Cancel is selected first');
main::render_box($state, 80, 30);
{
    my $at = $state->{dialog}{button_at};
    my ($other) = grep { $_ ne 'cancel' } sort keys %{ $at->{spans} };
    my ($row, $from) = @{ $at->{spans}{$other} };
    my $y = $at->{y1} + ($row - ($at->{first} || 0)) * ($at->{per_row} || 3) + 1;
    main::handle_mouse($state, { kind => 'hover', x => $at->{x} + $from + 1, y => $y }, 80, 30);
    is($state->{dialog}{choice}, $other, 'the pointer on a question button selects it');
    main::handle_mouse($state, { kind => 'hover', x => 1, y => 1 }, 80, 30);
    is($state->{dialog}{choice}, $other, '...and off the buttons, the selection stays');
}
press('escape');
ok(!$state->{dialog}, 'Esc closes the question');

ok(!-e "$root/home/opened", 'drawing the screen opens no links');
sub confirm_open {
    ok($state->{dialog}, 'a link asks before opening');
    is($state->{dialog}{choice}, 'cancel', '...and Cancel is selected first');
    is($state->{dialog}{action}, 'Open', '...with Open as the action');
    is($state->{dialog}{title}, 'Open browser?', '...with the Open browser header');
    like(join("\n", @{ $state->{dialog}{text} }), qr{\Ahttps?://}, '...and shows only the address');
    $state->{dialog}{choice} = 'confirm';
    $state->{deliberate} = 1;
    press('enter');
}
$state->{screens} = [{ name => 'landing' }];
choose('discord');
ok(!-e "$root/home/opened", 'Enter on a link does not open until confirmed');
confirm_open();
my @expected = (
    'https://discord.gg/KuMbyrN',
    'https://github.com/The-Black-Lodge/h2macmods',
);
is(read_file("$root/home/opened"), "$expected[0]\n", 'Discord opens only after Open');
choose('repo');
confirm_open();
is(read_file("$root/home/opened"), join('', map { "$_\n" } @expected), 'each link opens only its own page');
write_file("$root/home/fail", '');
choose('repo');
confirm_open();
for my $bad ('file:///etc/hosts', 'steam://run/1145350', 'javascript:x', "https://a b", "https://a\nb", '-a Calculator', '', 'xhttps://a') {
    ok(!eval { main::open_link($bad); 1 } && $@ =~ /Only http/, 'does not open: ' . ($bad =~ s/\n/ /gr));
    ok(!eval { main::ask_to_open_link($state, $bad); 1 } && $@ =~ /Only http/, 'does not ask for: ' . ($bad =~ s/\n/ /gr));
}

# ---- Each list keeps its place ----
make_mod($mods, $_) for qw(A-One B-Two C-Three);
$state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
set_packages(qw(A-One B-Two C-Three D-Four E-Five));
my $browse = $state->{lists}{browse};
is(scalar @{ $browse->{rows} }, 5, 'Browse shows all mods');
choose('mods');
is(name(), 'browse', 'Browse and manage mods opens Browse mods');
press('escape');    # the mod browser help
press(qw(next_sort down));
is("$browse->{selected} $browse->{sort}", '1 1', 'Browse keeps its place and sort order');
press('escape');
choose('mods');
is("$browse->{selected} $browse->{sort}", '1 1', '...which stay the same between screens');

# A mod opens in a card over its list, and closing the card keeps the place in the list.
my $mod = main::current_row($state)->{package}{full_name};
press('enter');
ok($state->{dialog}, 'Enter opens the card of the selected mod');
like($state->{dialog}{title}, qr/ by /, '...with its header');
ok((grep { $_->{id} eq 'uninstall' } main::dialog_buttons($state->{dialog})), '...and its buttons');
is(name(), 'browse', '...and the screen does not change');
press('escape');
ok(!$state->{dialog}, 'Esc closes the card');
is(name() . " $browse->{selected}", 'browse 1', '...at the same place in the list');

# ---- Lists that change ----
$browse->{sort} = 0;
main::sort_rows($browse);
$state->{screens} = [{ name => 'landing' }, { name => 'browse' }];
$browse->{selected} = 2;
$mod = main::current_row($state)->{package}{full_name};
set_packages(qw(A-New A-One B-Two C-Three D-Four E-Five));
is(main::current_row($state)->{package}{full_name}, $mod, 'new mods do not change the selected one');
set_packages(grep { $_ ne $mod } qw(A-New A-One B-Two C-Three D-Four E-Five));
is($browse->{selected}, 2, 'if the selected mod is gone, the app selects the nearest one');
press('bottom');
set_packages('A-One');
is($browse->{selected}, 0, '...even at the end of the list');
set_packages();
is($browse->{selected}, 0, '...or if the list is empty');
press(qw(down up enter bottom));
is(name(), 'browse', 'an empty list does nothing');
like(shown(), qr{0/0}, '...and still draws');

# An open question keeps its own mod.
make_mod($mods, 'D-Needs', 'A-One-1.0.0');
set_packages(qw(A-One B-Two D-Needs));
$browse->{selected} = 0;
$mod = main::current_row($state)->{package}{full_name};
($browse->{selected}) = grep { $browse->{rows}[$_]{package}{full_name} eq 'A-One' } 0 .. 2;
main::ask_to_toggle($state, main::current_row($state)->{package}{full_name}, 'disable');
like($state->{dialog}{title}, qr/A-One/, 'asks about the selected mod');
set_packages(qw(B-Two D-Needs));
like($state->{dialog}{title}, qr/A-One/, 'the question is still about the same mod if the list changes');
press('escape');

# A selected line that goes away is never used by accident.
{
    my $ran = 0;
    my @items = ({ id => 'one', text => 'One', run => sub { $ran++ } }, { id => 'two', text => 'Two', run => sub { $ran++ } });
    no warnings 'redefine';
    local *main::menu_items = sub { return @items };
    $state->{screens} = [{ name => 'landing' }, { name => 'filters' }];
    select_item('two');
    @items = ($items[0]);
    press('enter');
    is($ran, 0, 'Enter does nothing if the selected line is gone');
}

# ---- Tasks ----
sub wait_until {
    my ($check) = @_;
    my $end = Time::HiRes::time() + 10;
    until ($check->()) {
        return 0 if Time::HiRes::time() > $end;
        main::check_tasks($state->{tasks});
        Time::HiRes::sleep(0.01);
    }
    return 1;
}
$state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
my $finish = "$root/home/finish";
my %called;
my %common = (failed => sub { $called{failed}++ });
my $good = main::start_work($state, %common, work => sub { Time::HiRes::sleep(0.05) until -e $finish; 1 }, done => sub { $called{done}++ });
my $bad = main::start_work($state, %common, work => sub { die "The cause.\n" }, done => sub { });
my $bad_result = main::start_work($state, %common, work => sub { 1 }, done => sub { die "Cannot use it.\n" });
main::start_work($state, %common, work => sub { sleep 30 }, done => sub { });
my $kept = main::start_work($state, %common, keep => 1, work => sub { sleep 30 }, done => sub { });
ok(wait_until(sub { @{ $state->{tasks} } == 3 }), 'two tasks end');
is_deeply([$bad->{status}, $bad->{error}], ['failed', "The cause.\n"], 'a failed task keeps its cause');
is_deeply([$bad_result->{status}, $bad_result->{error}], ['failed', "Cannot use it.\n"], '...including a result that cannot be used');
is($called{failed}, 2, '...and runs its failed code');
is($good->{status}, 'working', 'a task in progress is working');
# There is no status line or Activity. No screen shows the tasks.
for my $screen (qw(landing browse filters)) {
    $state->{screens} = [{ name => 'landing' }, { name => $screen }];
    unlike(shown(), qr{The cause|working}, "$screen does not show the tasks");
    my @footer = main::render_footer($state, 100);
    is(scalar @footer, 1, '...and has only the key line at the bottom');
    my @all = main::render_screen($state, 100, 30);
    is(scalar @all, 30, '...and fills the window, with no extra line');
}

# Results don't move the user or answer a question.
$state->{screens} = [{ name => 'landing' }, { name => 'filters' }];
main::ask_to_quit($state);
$state->{dialog}{choice} = 'confirm';
my $dialog = $state->{dialog};
write_file($finish, '');
ok(wait_until(sub { $called{done} }), 'the task finishes');
is(name(), 'filters', '...without changing the screen');
ok($state->{dialog} == $dialog && !$state->{quit}, '...or the open question');
press('escape');
main::stop_tasks($state->{tasks});
is_deeply([map { $_ == $kept->{task} ? 1 : 0 } @{ $state->{tasks} }], [1], 'a task that must finish is not stopped');
kill 'KILL', $kept->{task}{pid};
wait_until(sub { !@{ $state->{tasks} } });

# ---- Ctrl-C ----
$state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
main::ask_to_quit($state);
is($state->{dialog}{choice}, 'cancel', 'Ctrl-C asks with Cancel selected');
press('enter');
ok(!$state->{quit} && !$state->{dialog}, '...and Cancel keeps the app open');
my $runs = 0;
main::ask($state, plan => sub { ['first'] }, question => sub { return { title => 'First', text => [], action => 'Go' } },
    run => sub { $runs++ }, canceled => 'x');
press('right');
main::ask_to_quit($state);
main::ask_to_quit($state);
like($state->{dialog}{title}, qr/Close/, 'it can ask over another question');
press('escape');
is("$state->{dialog}{title} $state->{dialog}{choice}", 'First cancel', '...then goes back to it, with Cancel selected');
press('escape');
ok(!$state->{dialog} && !$runs, '...and nothing was confirmed');
main::ask_to_quit($state);
press('right');
$state->{deliberate} = 1;
press('enter');
ok($state->{quit}, 'the app closes when this is confirmed');

# ---- Text fields ----
$state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
my $typed = '';
main::open_field($state, '', sub { $typed = $_[0] });
main::handle_field($state, $_) for 'q', 'a', '?', ' ', "\x{65e5}", "e\x{301}", "\x07", "\e[A";
is($typed, "qa? \x{65e5}e\x{301}", 'letters are typed, including q, but keys are not');
ok(!$state->{quit} && name() eq 'landing', '...and they do nothing else');
main::handle_field($state, "\x7f");
is($typed, "qa? \x{65e5}", 'Delete removes a whole letter');
like(shown(), qr/Esc: close  Text: qa\?/, 'the key line shows the typed text and how to close the field');
main::handle_field($state, "\e");
ok(!$state->{field}, 'Esc closes the field');
is($typed, "qa? \x{65e5}", '...and keeps the text');
is(name(), 'landing', '...without going back');

# ---- The status line under a list ----
$state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
set_packages(qw(A-One B-Two C-Three));
main::go_to($state, 'browse');
{
    my @drawn = map { s/\e\[[\d;]*m//gr } main::render_screen($state, 100, 30);
    unlike($drawn[0], qr/Sort:/, 'the list has no title line');
    like($drawn[-3], qr/\A1\/3  Sort: Name  Filters: .* {2,}Back\z/, 'the status line has the place, the sort, the filters, and Back');
    like($drawn[-4], qr/\A\x{2500}+\z/, '...with a rule above it');
    like($drawn[-2], qr/\A\x{2500}+\z/, '...and below it');
    unlike($drawn[-1], qr/1\/3/, 'the key line does not repeat the place');
    like($drawn[-3], qr/ Sort  Filters  Back\z/, '...with Sort and Filters to the left of Back');
    my $sort = main::screen($state)->{sort_at};
    main::handle_mouse($state, { kind => 'click', x => $sort->{x1}, y => $sort->{y} }, 100, 30);
    like(join("\n", map { s/\e\[[\d;]*m//gr } main::render_screen($state, 100, 30)), qr/Sort: Author/, 'a click on Sort changes the sort');
    press('next_sort') for 1 .. 3;
    my $filters = main::screen($state)->{filters_at};
    main::handle_mouse($state, { kind => 'click', x => $filters->{x1}, y => $filters->{y} }, 100, 30);
    is(name(), 'filters', 'a click on Filters opens the filters screen');
    press('escape');
    main::render_screen($state, 100, 30);
    my $back = main::screen($state)->{back_at};
    main::handle_mouse($state, { kind => 'click', x => $back->{x1}, y => $back->{y} }, 100, 30);
    is(name(), 'landing', 'a click on Back goes back');
}

# ---- Quit on Home ----
$state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
$state->{width} = 80;
my ($link_line) = grep { /Discord/ } map { s/\e\[[\d;]*m//gr } main::render_screen($state, 80, 30);
like($link_line, qr/Discord.*GitHub {2,}Quit\z/, 'Quit is at the right end of the Discord and GitHub line');
is(main::text_width($link_line), 80, '...at the last column');
ok(choose('quit'), 'Quit can be selected');
ok($state->{quit}, '...and closes the app');
$state->{quit} = 0;

# ---- Small windows ----
for my $size ([20, 5], [40, 9], [200, 60]) {
    for my $screen (qw(landing filters)) {
        $state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache", screens => [{ name => $screen }]);
        main::fit_screen($state, @$size);
        my $page = main::page_size($size->[1]);
        my $seen = '';
        my @all  = main::menu_lines($state, $size->[0]);
        main::handle_action($state, q{top}, $page);
        for (0 .. @all) {
            my $now = shown(@$size);
            $seen .= "$now\n";
            main::handle_action($state, 'down', $page);
        }
        # Links on one line are reached with Right.
        for (0 .. 3) {
            main::handle_action($state, 'right', $page);
            $seen .= shown(@$size) . "\n";
        }
        my @missing = grep { index($seen, $_->{text}) < 0 } @all;
        my @drawn   = main::render_screen($state, @$size);
        my @wide    = grep { main::text_width(s/\e\[[\d;]*m//gr) > $size->[0] } @drawn;
        is_deeply([scalar @missing, scalar @wide, scalar @drawn], [0, 0, $size->[1]], "$screen: all the text can be reached at $size->[0]x$size->[1]");
    }
}

# ---- The last column ----
is(main::usable_width(100, q{Apple_Terminal}), 99, q{in the macOS Terminal app, the app does not use the last column});
is(main::usable_width(100, q{iTerm.app}), 100, q{...and in other terminal apps, it uses all the columns});
is(main::usable_width(100, undef), 100, q{...also when the terminal app is not known});

done_testing();
