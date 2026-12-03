# Moving between screens, keeping each list's place, and Activity.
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
# On Home, Right moves across a row. Down moves to the next row.
sub select_item {
    my ($id) = @_;
    press('top');
    my %tried_right;
    for (0 .. 300) {
        my $here = current_id();
        return 1 if $here eq $id;
        if (!$tried_right{$here}) {
            $tried_right{$here} = 1;
            press('right');
            next if current_id() ne $here;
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
    if ($to eq 'browse') {
        return choose('mods') && name() eq 'browse';
    }
    if ($to eq 'installed') {
        main::go_to($state, 'installed');
        return name() eq 'installed';
    }
    if ($to eq 'updates' || $to eq 'activity') {
        main::go_to($state, $to);
        return name() eq $to;
    }
    main::go_to($state, 'advanced');
    return choose($to);
}
for my $to (qw(installed browse updates setup troubleshooting activity)) {
    ok(open_area($to), "can open $to");
    is(name(), $to, '...which opens it');
    like(shown(), qr/a: Activity/, '...with a way to open Activity');
    press('escape') while name() ne 'landing';
    is(name(), 'landing', '...and Esc goes back to Home');
    open_area($to);
    press('quit');
    my $back = $to eq 'setup' || $to eq 'troubleshooting' ? 'advanced' : 'landing';
    is(name(), $back, '...and q goes back one screen');
    press('escape') while name() ne 'landing';
    open_area($to);
    press('activity');
    is(name(), 'activity', '...and Activity opens from there');
    press('activity');
    press('escape') while name() ne 'landing';
    is(name(), 'landing', '...and back returns to Home');
}
ok(!$state->{quit}, 'Home is still open');
press('escape');
ok($state->{quit}, 'Esc quits from Home, the same as q');

# ---- Unavailable functions and the first start ----
$state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
for my $screen (qw(landing updates setup troubleshooting)) {
    $state->{screens} = [{ name => $screen }];
    for my $item (grep { $_->{error} } main::menu_items($state)) {
        $state->{message} = '';
        choose($item->{id});
        is($state->{message}, $item->{error}, "$screen: $item->{id} gives its reason");
        is(name(), $screen, '...and stays here');
    }
}
$state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache", first_start => 1);
is_deeply([ids()], [qw(game_status why find location help)], 'before setup, Landing shows the find step and Help');
like((grep { $_->{id} eq 'why' } main::menu_items($state))[0]{text}, qr/needs the Hades II location/, '...and says why');
like(shown(), qr/Set up h2macos/, '...and the title says this is setup');
$state->{game} = { app => '/tmp/Hades II.app', version => '1', build => '1', flags => '4' };
is_deeply([ids()], [qw(game_status game why scan help)], 'when the game is found, the next step is the scan');
like((grep { $_->{id} eq 'why' } main::menu_items($state))[0]{text}, qr/read the game files before it can install/, '...and says the scan is for install');
ok(main::offer_setup_scan($state), 'a found game asks to scan immediately');
is($state->{dialog}{choice}, 'cancel', '...with Cancel selected');
is($state->{dialog}{action}, 'Scan', '...and Scan as the action');
like(join("\n", @{ $state->{dialog}{text} }), qr{\A/tmp/Hades II\.app\n}, '...and the question starts with that location');
$state->{dialog} = undef;
ok(!main::offer_setup_scan($state), 'Cancel does not ask again during this open');
delete $state->{game};
$state->{scan_offered} = 0;
press('top');
ok(choose('help'), 'Help is on the first-run screen');
is(name(), 'help', '...and opens Help');
ok((grep { $_ eq 'discord' } ids()), '...with Discord');
press('escape');
is(name(), 'landing', '...and Esc returns');
ok(!select_item('browse'), '...and Browse is not on Landing yet');

my $data = "$root/home/data";
ok(main::first_start($data), 'setup is not complete on the first open');
ok(main::first_start($data), '...and Set up h2macos stays after another open');
ok(main::set_setup_complete($data, 1), 'setup can be marked complete');
ok(!main::first_start($data), '...and then the prompt stops');
ok(!main::set_setup_complete($data, 0), 'setup can be cleared again');
ok(main::first_start($data), '...and the prompt returns');
$state = main::new_state(root => $mods, data_root => $data, cache_root => "$root/home/cache", first_start => 1);
main::update_setup_prompt($state, { state => 'installed' });
ok(!$state->{first_start}, 'an installed library clears the prompt in the session');
ok(!main::first_start($data), '...and records setup complete');
main::update_setup_prompt($state, { state => 'not_installed' });
ok($state->{first_start}, 'removing h2macos brings the prompt back');
ok(main::first_start($data), '...and clears setup complete');
write_file("$data/app.json", 'damaged');
my $before = tree($data);
ok(!main::first_start($data), 'a damaged record is not a first start');
is_deeply(tree($data), $before, '...and is not changed');

# ---- Author and links ----
$state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
$state->{width} = 100;
my @home = main::render_screen($state, 100, 30);
is(main::landing_default_id(
    { item => { id => 'recover' }, part => 0 },
    { item => { id => 'modded' }, part => 0 },
    { item => { id => 'unmodded' }, part => 0 },
    { item => { id => 'mods' }, part => 0 },
), 'modded', 'Home marks Start modded when it is shown');
like($home[0], qr/\e\[92m/, 'the Home mark is light green');
like($home[0], qr/\e\[38;5;215m\x{250C}\x{2500}\x{2510}/, 'the 2 in the Home mark is light orange');
like($home[0], qr/\x{2510}\e\[0m\z/, 'the Home mark stays at the top right');
ok((grep { (my $plain = $_) =~ s/\e\[[\d;]*m//g; $plain =~ /\x{2502}/ && $plain =~ /\x{2192}/ && /\e\[97m/ && /\e\[92m/ } @home),
    'the selected button text is white and its border stays light green');
my @bare = map { s/\e\[[\d;]*m//gr } @home;
my ($box) = grep { /\A *\x{250C}\x{2500}+\x{2510}/ } @bare;
like($box, qr/\A *\x{250C}/, 'a Home button uses the question border');
my ($lead) = $box =~ /\A( *)/;
my ($trail) = $box =~ /( *)\z/;
ok(abs(length($lead) - length($trail)) <= 1, 'the Home button is centered');
ok((grep { /\x{2502} \x{2192} Browse and manage mods/ } @bare), 'the selected button leaves a space before the right arrow');
my $strip = sub { $_[0] =~ s/\e\[[\d;]*m//gr };
like($home[-4], qr/\e\[92m/, 'the line above Discord and GitHub is light green');
like($strip->($home[-4]), qr/\A\x{2500}+\z/, 'that line crosses the whole window');
like($home[-3], qr/\e\[92m {2}Discord/, 'Discord and GitHub text is light green');
like($strip->($home[-3]), qr/\A {2}Discord {4}GitHub/, 'Discord and GitHub sit at the bottom left');
like($strip->($home[-2]), qr/\A\x{2500}+\z/, 'a line crosses below Discord and GitHub');
like($home[-2], qr/\e\[92m/, 'the line below Discord and GitHub is light green');
unlike($home[-1], qr/Hades II is open/, 'Home does not show the status line');
is(current_id(), 'mods', 'Home starts on Browse when the starts are hidden');
press('down');
is(current_id(), 'discord', 'Down moves from Browse to Discord');
press('right');
is(current_id(), 'repo', 'Right moves from Discord to GitHub');
press('up');
is(current_id(), 'mods', 'Up returns to Browse');
press('down');
is(current_id(), 'repo', 'Down keeps the column and lands on GitHub');
{
    my $libs = {
        status => 'intact', state => 'installed', can_change => 1,
        h2macos_version => '0.1.0',
        active => { kind => 'known_h2macos', version => '0.1.0' },
        orig => { kind => 'right_original' },
    };
    my $waiting = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
    $waiting->{width} = 100;
    main::render_screen($waiting, 100, 30);
    is(main::screen($waiting)->{item}, 'mods', 'Home waits on Browse until a start is allowed');
    $waiting->{libraries} = $libs;
    main::render_screen($waiting, 100, 30);
    is(main::screen($waiting)->{item}, 'modded', 'Home marks Start modded when that start becomes allowed');
    my $held = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
    $held->{width} = 100;
    main::render_screen($held, 100, 30);
    main::handle_action($held, 'down', 20);
    $held->{libraries} = { %$libs };
    main::render_screen($held, 100, 30);
    is(main::screen($held)->{item}, 'discord', 'a chosen Home line stays put when Start modded appears');
}
my $top = qr/\A *\x{250C}\x{2500}+\x{2510}/;
my @wide_raw = main::render_screen($state, 80, 30);
ok((grep { (my $plain = $_) =~ s/\e\[[\d;]*m//g; $plain =~ /\A *\x{250C}\x{2500}+\x{2510}/ && /\e\[92m/ && !/\e\[1;92m/ } @wide_raw),
    'an unselected button keeps a light green border');
ok((grep { (my $plain = $_) =~ s/\e\[[\d;]*m//g; $plain =~ /\x{2502}/ && $plain !~ /\x{2192}/ } @wide_raw),
    'an unselected button leaves the arrow slot empty');
my @narrow = grep { /$top/ } map { s/\e\[[\d;]*m//gr } main::render_screen($state, 20, 30);
is(scalar(grep { /$top/ } map { s/\e\[[\d;]*m//gr } @wide_raw), 1, 'Home shows the Browse button on its own row');
is(scalar @narrow, 0, 'a narrow window keeps a long label as text');
my $narrow_text = join "\n", map { s/\e\[[\d;]*m//gr } main::render_screen($state, 20, 30);
like($narrow_text, qr/Browse and manage/, 'a narrow window shows the full Browse label');
$state->{width} = 80;
main::render_screen($state, 80, 30);
my @menu = main::menu_lines($state, 80);
my ($hit) = grep { $menu[$_->{index}]{item}{id} eq 'discord' } @{ main::screen($state)->{hits} };
ok($hit, 'Discord has a click area');
main::handle_mouse($state, { kind => 'hover', x => $hit->{x1}, y => $hit->{y1} }, 80, 30);
is(main::screen($state)->{hover}, $hit->{index}, 'the pointer can rest on Discord');
my ($hovered) = grep { /\e\[97m {2}Discord/ } main::render_screen($state, 80, 30);
ok($hovered, 'Discord text turns white under the pointer');
main::handle_mouse($state, { kind => 'click', x => int(($hit->{x1} + $hit->{x2}) / 2), y => $hit->{y1} }, 80, 30);
ok($state->{dialog}, 'a click on Discord asks before opening');
is($state->{dialog}{choice}, 'cancel', '...and Cancel is selected first');
press('escape');
ok(!$state->{dialog}, 'Esc closes the question');

main::go_to($state, 'help');
is(name(), 'help', 'Help still opens');
my $landing = shown();
like($landing, qr/Created by Jowday/, 'shows the author');
like($landing, qr{https://github\.com/The-Black-Lodge/h2macmods}, '...and the address of the repository');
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
choose('discord');
ok(!-e "$root/home/opened", 'Enter on a link does not open until confirmed');
confirm_open();
my @expected = (
    'https://discord.gg/KuMbyrN',
    'https://sgg-modding.github.io/Hades2ModWiki/',
    'https://github.com/The-Black-Lodge/h2macmods',
);
is(read_file("$root/home/opened"), "$expected[0]\n", 'Discord opens only after Open');
for my $id (qw(wiki repo)) {
    choose($id);
    confirm_open();
}
is(read_file("$root/home/opened"), join('', map { "$_\n" } @expected), 'each link opens only its own page');
write_file("$root/home/fail", '');
choose('wiki');
confirm_open();
like($state->{message}, qr/Cannot open/, 'a link that does not open says so');
for my $bad ('file:///etc/hosts', 'steam://run/1145350', 'javascript:x', "https://a b", "https://a\nb", '-a Calculator', '', 'xhttps://a') {
    ok(!eval { main::open_link($bad); 1 } && $@ =~ /only http/, 'does not open: ' . ($bad =~ s/\n/ /gr));
    ok(!eval { main::ask_to_open_link($state, $bad); 1 } && $@ =~ /only http/, 'does not ask for: ' . ($bad =~ s/\n/ /gr));
}

# ---- Each list keeps its place ----
make_mod($mods, $_) for qw(A-One B-Two C-Three);
$state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
set_packages(qw(A-One B-Two C-Three D-Four E-Five));
my ($installed, $browse) = @{ $state->{lists} }{qw(installed browse)};
is(@{ $installed->{rows} } . ' ' . @{ $browse->{rows} }, '3 5', 'Installed shows only installed mods');
main::go_to($state, 'installed');
press(qw(down down));
press('escape');
choose('mods');
is(name(), 'browse', 'Browse and manage mods opens Browse mods');
is($browse->{selected}, 0, 'the lists have separate places');
press(qw(next_sort down));
is("$installed->{selected} $installed->{sort} $browse->{selected} $browse->{sort}", '2 0 1 1', '...and separate sort orders');
press('escape');
main::go_to($state, 'installed');
is($installed->{selected}, 2, '...which stay the same between screens');

# Details open from either list, and back returns the same way.
my $mod = main::current_row($state)->{package}{full_name};
press('enter');
is(main::screen($state)->{mod}, $mod, 'Enter opens the details of the selected mod');
like(shown(), qr/Author: \w.*enabled/s, '...and shows them');
main::go_to($state, 'details', mod => 'A-One');
main::go_to($state, 'details', mod => 'D-Four');
like(shown(), qr/not installed/, 'details can open other details');
press('escape');
is(main::screen($state)->{mod}, 'A-One', 'back returns in the order they were opened');
press('escape');
is(main::screen($state)->{mod}, $mod, '...one at a time');
press('escape');
is(name() . " $installed->{selected}", 'installed 2', '...then to the same place in the list');

# ---- Lists that change ----
$browse->{sort} = 0;
main::sort_rows($browse);
$state->{screens} = [{ name => 'landing' }, { name => 'browse' }];
$browse->{selected} = 2;
$mod = main::current_row($state)->{package}{full_name};
$state->{message} = '';
set_packages(qw(A-New A-One B-Two C-Three D-Four E-Five));
is(main::current_row($state)->{package}{full_name}, $mod, 'new mods do not change the selected one');
is($state->{message}, '', '...with no message');
set_packages(grep { $_ ne $mod } qw(A-New A-One B-Two C-Three D-Four E-Five));
like($state->{message}, qr/\Q$mod\E is not in this list now/, 'the app says if the selected mod is gone');
is($browse->{selected}, 2, '...and selects the nearest one');
press('bottom');
set_packages('A-One');
is($browse->{selected}, 0, '...even at the end of the list');
set_packages();
is($browse->{selected}, 0, '...or if the list is empty');
press(qw(down up enter toggle bottom));
is(name(), 'browse', 'an empty list does nothing');
like(shown(), qr{0/0}, '...and still draws');

# An open question keeps its own mod.
make_mod($mods, 'D-Needs', 'A-One-1.0.0');
set_packages(qw(A-One B-Two D-Needs));
$browse->{selected} = 0;
$mod = main::current_row($state)->{package}{full_name};
($browse->{selected}) = grep { $browse->{rows}[$_]{package}{full_name} eq 'A-One' } 0 .. 2;
press('toggle');
like($state->{dialog}{title}, qr/A-One/, 'asks about the selected mod');
set_packages(qw(B-Two D-Needs));
like($state->{dialog}{title}, qr/A-One/, 'the question is still about the same mod if the list changes');
press('escape');

# A selected line that goes away is never used by accident.
$state->{screens} = [{ name => 'details', mod => 'B-Two' }];
select_item('toggle');
$state->{all} = [];
$before = tree($mods);
press('enter');
like($state->{message}, qr/Make your selection again/, 'Enter does nothing if the selected line is gone');
is_deeply(tree($mods), $before, '...and no mods change');

# ---- Tasks and Activity ----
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
press('activity');
like(shown(), qr/no tasks/, 'Activity is empty at first');
my $finish = "$root/home/finish";
my %called;
my %common = (failed => sub { $called{failed}++ }, canceled => sub { $called{canceled}++ });
main::start_activity($state, %common, text => 'Good task', work => sub { Time::HiRes::sleep(0.05) until -e $finish; 1 }, done => sub { $called{done}++ });
main::start_activity($state, %common, text => 'Bad task', work => sub { die "The cause.\n" }, done => sub { });
main::start_activity($state, %common, text => 'Bad result', work => sub { 1 }, done => sub { die "Cannot use it.\n" });
main::start_activity($state, %common, text => 'Long task', work => sub { sleep 30 }, done => sub { });
my $kept = main::start_activity($state, %common, text => 'Kept task', keep => 'It must finish first.', work => sub { sleep 30 }, done => sub { });
ok(wait_until(sub { @{ $state->{tasks} } == 3 }), 'two tasks end');
like(shown(), qr/Failed: Bad task. The cause/, 'Activity gives the cause of a failure');
like(shown(), qr/Failed: Bad result. Cannot use it/, '...including a result that cannot be used');
like(shown(), qr/In progress: Good task/, '...and shows what is in progress');
for my $screen (qw(landing browse installed updates setup troubleshooting)) {
    $state->{screens} = [{ name => 'landing' }, { name => $screen }];
    $state->{message} = '';
    if ($screen eq 'landing') {
        unlike(shown(), qr{[-/\\|] (?:Good|Long|Kept) task}, 'Home does not show the task');
    }
    else {
        like(shown(), qr{[-/\\|] (?:Good|Long|Kept) task}, "$screen shows the task");
    }
}

# Results don't move the user or answer a question.
$state->{screens} = [{ name => 'landing' }, { name => 'setup' }];
main::ask_to_quit($state);
$state->{dialog}{choice} = 'confirm';
my $dialog = $state->{dialog};
write_file($finish, '');
ok(wait_until(sub { $called{done} }), 'the task finishes');
is(name(), 'setup', '...without changing the screen');
ok($state->{dialog} == $dialog && !$state->{quit}, '...or the open question');
press('escape');

press('activity');
my ($long) = grep { $_->{text} eq 'Long task' } @{ $state->{activity} };
choose("task $long->{id}");
is($long->{status}, 'canceled', 'a task can be canceled from Activity');
is_deeply(\%called, { done => 1, failed => 2, canceled => 1 }, '...and only its canceled code runs');
choose("task $kept->{id}");
is($kept->{status}, 'working', 'a task that must finish keeps going');
is($state->{message}, 'It must finish first.', '...and gives the reason');
like(shown(), qr/Canceled: Long task/, 'Activity keeps earlier results');
my $number = $kept->{id};
select_item("task $number");
main::start_activity($state, %common, text => 'New task', work => sub { 1 }, done => sub { });
my @lines = main::menu_lines($state, 80);
is($lines[main::menu_position(main::screen($state), @lines)]{item}{id}, "task $number", "a new task doesn't change the selected line");
main::stop_tasks($state->{tasks});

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
unlike(shown(), qr/Text: qa\?/, 'Home does not show the typed text');
like(shown(), qr/Type the text/, 'the key line says how to close the field');
main::handle_field($state, "\e");
ok(!$state->{field}, 'Esc closes the field');
is($typed, "qa? \x{65e5}", '...and keeps the text');
is(name(), 'landing', '...without going back');

# ---- Small windows ----
for my $size ([20, 5], [40, 9], [200, 60]) {
    for my $screen (qw(landing updates setup troubleshooting activity)) {
        $state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache", screens => [{ name => $screen }]);
        main::fit_screen($state, @$size);
        my $page = main::page_size($size->[1]);
        my $seen = '';
        my @all  = main::menu_lines($state, $size->[0]);
        for (0 .. @all) {
            my $now = shown(@$size);
            $seen .= "$now\n";
            main::handle_action($state, 'down', $page);
        }
        my @missing = grep { index($seen, $_->{text}) < 0 } @all;
        my @drawn   = main::render_screen($state, @$size);
        my @wide    = grep { main::text_width(s/\e\[[\d;]*m//gr) > $size->[0] } @drawn;
        is_deeply([scalar @missing, scalar @wide, scalar @drawn], [0, 0, $size->[1]], "$screen: all the text can be reached at $size->[0]x$size->[1]");
    }
}

done_testing();
