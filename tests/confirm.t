# The confirmation and small window rules.
use strict;
use warnings;
use utf8;
use Test::More;
use SafeTest qw(setup load_app make_mod make_command write_file tree);

binmode Test::More->builder->$_, ':encoding(UTF-8)' for qw(output failure_output todo_output);

my $root = setup();
load_app(
    pgrep => make_command('pgrep', 'exit(-e "$ENV{HOME}/game-open" ? 0 : 1);'),
    df    => make_command('df', 'print "Disk 1 2 3 4 5\nx 1000 10 100000000 5% /\n";'),
);

my ($plan, @ran, $state);
sub open_question {
    my (@text) = @_;
    @ran   = ();
    $plan  = ['A'];
    $state = main::new_state(root => "$root/mods", data_root => "$root/home/data", cache_root => "$root/home/cache", screens => [{ name => 'landing' }, { name => 'browse' }]);
    main::ask($state,
        plan     => sub { ref $plan ? [@$plan] : die "Not possible now.\n" },
        question => sub { return { title => 'Change these?', text => [@text ? @text : "Mods: @{ $_[0] }"], action => 'Change' } },
        run      => sub { push @ran, $_[0] },
        canceled => 'Canceled.',
    );
    main::fit_screen($state, 80, 24);
}
sub press { my ($action, $deliberate) = @_; $state->{deliberate} = $deliberate; main::handle_action($state, $action, 20) }
sub choice { return $state->{dialog} ? $state->{dialog}{choice} : 'closed' }
sub shown {
    my ($width, $height) = @_;
    local $ENV{NO_COLOR} = 1;
    my (undef, undef, @lines) = main::render_box($state, $width || 80, $height || 24);
    return join "\n", @lines;
}

# ---- Choosing ----
open_question();
is(choice(), 'cancel', 'Cancel is selected first');
press('enter', 1);
is(choice(), 'closed', 'Enter cancels');
for my $key (qw(escape quit)) {
    open_question();
    press('right', 1);
    press($key, 1);
    is(choice(), 'closed', "$key cancels, even with the change selected");
    ok(!$state->{quit}, '...without closing the app');
}
open_question();
press($_, 1) for qw(toggle toggle);
is(choice(), 'cancel', 'Space does nothing');
press('next_sort', 1);
press('enter', 0) for 1 .. 5;
is_deeply(\@ran, [], 'Enter that was pasted, repeated or too quick never confirms');
is(choice(), 'confirm', '...and the question stays open');
press('enter', 1);
is_deeply(\@ran, [['A']], 'one deliberate Enter makes the change, with the plan that was shown');
is(choice(), 'closed', '...and closes the question');
press('enter', 1);
is(scalar @ran, 1, '...so another Enter does nothing');

# ---- Changed data ----
open_question();
press('right', 1);
$plan = ['A', 'B'];
press('enter', 1);
is_deeply(\@ran, [], "a plan that changed doesn't run");
is(choice(), 'cancel', '...and Cancel is selected again');
like(shown(), qr/The list of changes is different now.*Mods: A B/s, '...with the new plan shown');
press('right', 1);
press('enter', 1);
is_deeply(\@ran, [['A', 'B']], 'it can then be confirmed');
open_question();
press('right', 1);
$plan = undef;
press('enter', 1);
is_deeply([choice(), scalar @ran], ['closed', 0], 'a change that is no longer possible stops');

# ---- Long text ----
my @long = (map({ "Line number $_ end" } 1 .. 40), '  ' . 'x' x 300 . 'LAST', "caf\x{e9} " . '日本語' x 30);
for my $size ([80, 24], [40, 9]) {
    open_question(@long);
    main::fit_screen($state, @$size);
    my $all = '';
    my $page = main::page_size($size->[1]);
    for (1 .. 300) {
        $all .= shown(@$size) . "\n";
        $state->{deliberate} = 1;
        main::handle_action($state, 'down', $page);
    }
    my @missing = grep { my $n = $_; $all !~ /Line number $n end/ } 1 .. 40;
    is_deeply(\@missing, [], "all the text can be reached at $size->[0]x$size->[1]");
    (my $letters = $all) =~ s/[^A-Z]//g;
    like($letters, qr/LAST/, '...including the end of a long name');
    unlike($all, qr/\x{2026}/, '...and nothing is cut off');
    my @widths = grep { $_ > $size->[0] } map { main::text_width(s/\e\[[\d;]*m//gr) } split /\n/, $all;
    is_deeply(\@widths, [], '...or too wide');
    like($all, qr/\x{2502} \x{2192} Cancel.*\x{2502} {3}Change /, '...with both buttons shown');
    main::handle_action($state, 'top', $page);
    like(shown(@$size), qr/Change these\?/, '...and Home goes back to the title');
}
is(join('', main::wrap('a' x 25, 10)), 'a' x 25, 'wrapping keeps all of a long word');
is_deeply([main::wrap("e\x{301}" x 4, 2)], ["e\x{301}" x 2, "e\x{301}" x 2], 'wrapping keeps accents with their letters');

# ---- Small windows ----
# A question never hides (UI-10). Its buttons get smaller, and they scroll if necessary.
for my $size ([39, 24], [80, 8], [40, 6], [20, 5]) {
    open_question();
    press('right', 1);
    main::fit_screen($state, @$size);
    ok(!main::render_too_small($state, @$size), "@$size shows the question");
    is(choice(), 'cancel', '...with Cancel selected after the change of size');
    my (undef, undef, @box) = main::render_box($state, @$size);
    ok(@box <= $size->[1], '...and the box fits in the window');
    my @wide = grep { main::text_width(s/\e\[[\d;]*m//gr) > $size->[0] } @box;
    is_deeply(\@wide, [], '...and is not too wide');
    my $all = shown(@$size);
    press('right', 1);
    $all .= shown(@$size);
    like($all, qr/Cancel/, '...and Cancel can be seen');
    like($all, qr/Chan/, '...and the action can be seen');
    press('enter', 1);
    is_deeply(\@ran, [['A']], '...and it can be confirmed');
}

# Only a window that is too small for the app hides the question.
open_question();
press('right', 1);
main::fit_screen($state, 10, 3);
ok(join(' ', main::render_too_small($state, 10, 3)) =~ /quit|cancel/, '10 3 says how to leave');
press($_, 1) for qw(right enter);
is_deeply(\@ran, [], '...and nothing can be confirmed');
is(choice(), 'cancel', '...with Cancel selected');
$plan = [@$plan, 'C'];
main::fit_screen($state, 80, 24);
is(choice(), 'cancel', '...even when the window is larger');
like(shown(), qr/The list of changes is different now/, '...and the plan is checked again');

open_question();
press('right', 1);
main::fit_screen($state, 81, 24);
is(choice(), 'cancel', 'any change of size selects Cancel');
main::fit_screen($state, 10, 3);
press('escape', 1);
is_deeply(\@ran, [], 'in a window too small for the app, Esc does not confirm the question');
$state->{lists}{browse}{selected} = 2;
main::fit_screen($state, 10, 3);
press('down', 1);
main::fit_screen($state, 80, 24);
is($state->{lists}{browse}{selected}, 2, "a very small window doesn't lose the place in the list");

# ---- Colors ----
open_question();
{
    my (undef, undef, @lines) = main::render_box($state, 80, 24);
    my $box = join "\n", @lines;
    like($box, qr/\e\[38;5;215mChange these\?/, 'the question title is light orange');
    like($box, qr/\e\[97m \x{2192} Cancel/, 'the selected question button text is white');
    like($box, qr/\e\[92m {3}Change/, 'the other question button text is light green');
}
{
    local $ENV{NO_COLOR} = 1;
    my $cancel = shown();
    press('right', 1);
    my $change = shown();
    s/\e\[[\d;]*m//g for $cancel, $change;
    isnt($cancel, $change, 'the selected button is clear without any color');
}
press('escape', 1);

# ---- Disabling mods ----
my $mods = "$root/mods";
make_mod($mods, 'A-Base');
make_mod($mods, 'B-Needs', 'A-Base-1.0.0');
$state->{dialog} = undef;
main::ask_to_toggle($state, 'A-Base', 'disable');
main::fit_screen($state, 80, 24);
like(shown(), qr/Disable A-Base\?.*B-Needs.*Warning:.*backup/s, 'the question lists the other mods and warns about saves');
press('right', 1);
make_mod($mods, 'C-New', 'B-Needs-1.0.0');
my $before = tree($mods);
press('enter', 1);
is_deeply(tree($mods), $before, 'nothing moves if another mod needs it by now');
like(shown(), qr/C-New/, '...and the question lists the new mod');
press('right', 1);
write_file("$root/home/game-open", '');
press('enter', 1);
is_deeply(tree($mods), $before, 'nothing moves if the game opened');
unlink "$root/home/game-open" or die $!;
main::ask_to_toggle($state, 'A-Base', 'disable');
press('right', 1);
press('enter', 1);
{
    my $end = time + 10;
    while (@{ $state->{tasks} } && time < $end) { main::check_tasks($state->{tasks}); select undef, undef, undef, 0.01 }
}
is_deeply(main::inspect_mods($mods), { map { $_ => 'off' } qw(A-Base B-Needs C-New) }, 'the approved change disables them all');

done_testing();
