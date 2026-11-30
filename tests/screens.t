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
sub select_item {
    my ($id) = @_;
    press('top');
    for (0 .. 200) {
        my $screen = main::screen($state);
        my @lines  = main::menu_lines($state, 80);
        return 1 if $lines[main::menu_position($screen, @lines)]{item}{id} eq $id;
        press('down');
    }
    return 0;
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
for my $to (qw(installed browse updates setup troubleshooting activity)) {
    ok(choose($to), "Landing has $to");
    is(name(), $to, '...which opens it');
    like(shown(), qr/a: Activity/, '...with a way to open Activity');
    press('escape');
    is(name(), 'landing', '...and Esc goes back');
    choose($to);
    press('quit');
    is(name(), 'landing', '...and so does q');
    choose($to);
    press('activity');
    is(name(), 'activity', '...and Activity opens from there');
    press('activity');
    press('escape') for 1 .. ($to eq 'activity' ? 1 : 2);
    is(name(), 'landing', '...only once, then back goes the same way');
}
press('escape') for 1 .. 3;
ok(!$state->{quit}, 'Esc never quits from Landing');
press('quit');
ok($state->{quit}, '...but q does');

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
is((ids())[0], 'first', 'the first time, Set up h2macos comes first');
press('enter');
is(name(), 'setup', '...and opens Setup');
press('escape');
choose('browse');
is(name(), 'browse', '...but it can be skipped');

my $data = "$root/home/data";
ok(main::first_start($data), 'the first start is recorded');
ok(!main::first_start($data), '...so the next one is not the first');
write_file("$data/app.json", 'damaged');
my $before = tree($data);
ok(!main::first_start($data), 'a damaged record is not a first start');
is_deeply(tree($data), $before, '...and is not changed');

# ---- Author and links ----
$state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
my $landing = shown();
like($landing, qr/Created by Jowday/, 'shows the author');
like($landing, qr{https://github\.com/The-Black-Lodge/h2macmods}, '...and the address of the repository');
ok(!-e "$root/home/opened", 'drawing the screen opens no links');
choose($_) for qw(discord wiki repo);
is(read_file("$root/home/opened"), join('', map { "$_\n" } 'https://discord.gg/KuMbyrN',
    'https://sgg-modding.github.io/Hades2ModWiki/', 'https://github.com/The-Black-Lodge/h2macmods'), 'each link opens only its own page');
write_file("$root/home/fail", '');
choose('wiki');
like($state->{message}, qr/Cannot open/, 'a link that does not open says so');
for my $bad ('file:///etc/hosts', 'steam://run/1145350', 'javascript:x', "https://a b", "https://a\nb", '-a Calculator', '', 'xhttps://a') {
    ok(!eval { main::open_link($bad); 1 } && $@ =~ /only http/, 'does not open: ' . ($bad =~ s/\n/ /gr));
}

# ---- Each list keeps its place ----
make_mod($mods, $_) for qw(A-One B-Two C-Three);
$state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
set_packages(qw(A-One B-Two C-Three D-Four E-Five));
my ($installed, $browse) = @{ $state->{lists} }{qw(installed browse)};
is(@{ $installed->{rows} } . ' ' . @{ $browse->{rows} }, '3 5', 'Installed shows only installed mods');
choose('installed');
press(qw(down down));
press('escape');
choose('browse');
is($browse->{selected}, 0, 'the lists have separate places');
press(qw(next_sort down));
is("$installed->{selected} $installed->{sort} $browse->{selected} $browse->{sort}", '2 0 1 1', '...and separate sort orders');
press('escape');
choose('installed');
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
    like(shown(), qr{[-/\\|] (?:Good|Long|Kept) task}, "$screen shows the task");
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
like(shown(), qr/Text: qa\?/, 'the text is shown');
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
