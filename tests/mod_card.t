# The mod card: what it shows, which buttons it has, and how they work. No internet, game, or Steam.
use strict;
use warnings;
use utf8;
use Test::More;
use JSON::PP ();
use SafeTest qw(setup load_app make_mod make_command package_data read_file write_file);

my $root = setup();
my $mods = "$root/mods";
load_app(
    pgrep => make_command('pgrep', 'exit 1;'),
    open  => make_command('open', 'open my $f, ">>", "$ENV{HOME}/opened"; print $f "@ARGV\n";'),
);

my $state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
make_mod($mods, 'A-On');
make_mod("$mods/disabled", 'B-Off');
make_mod($mods, 'F-Both');
make_mod("$mods/disabled", 'F-Both');
make_mod($mods, 'G-Local');

my $pkg_on = package_data('A-On',
    categories => ['Tools'],
    versions => [{ version_number => '2.0.0', description => 'About On', downloads => 9, file_size => 1024 }],
);
my $pkg_dep = package_data('D-Old', is_deprecated => JSON::PP::true);

sub load_list {
    $state->{all} = main::prepare_rows([@_]);
    $state->{mods} = main::inspect_mods($mods);
    $state->{info}{thunderstore}{checked} = time;
    main::update_lists($state);
}
$state->{records} = {
    'A-On' => { version => '1.0.0', confirmed => 1, source => 'thunderstore', chosen => 1, files => { 'main.lua' => {} } },
};
my @all = ($pkg_on, package_data('B-Off'), $pkg_dep, package_data('E-New'), package_data('F-Both'),
    package_data('Hell2Modding-Hell2Modding'));
load_list(@all);

is(main::mod_row($state, 'A-On')->{older}, '1.0.0', 'the list row knows the older installed version');
is(main::mod_row($state, 'E-New')->{older}, undef, '...and a mod that is not installed has none');

sub card { main::open_mod_card($state, main::mod_row($state, $_[0])) }
sub dialog { $state->{dialog} }
sub ids { return map { $_->{id} } main::dialog_buttons(dialog()) }
sub labels { return map { $_->{label} } main::dialog_buttons(dialog()) }
sub press { main::handle_action($state, $_, 20) for @_ }
sub use_choice { local $state->{deliberate} = 1; main::handle_action($state, 'enter', 20) }
sub drawn {
    my ($width, $height) = @_;
    local $ENV{NO_COLOR} = 1;
    main::fit_screen($state, $width, $height);
    my ($top, $left, @lines) = main::render_box($state, $width, $height);
    return ($top, $left, map { s/\e\[[\d;]*m//gr } @lines);
}

# ---- An installed, enabled mod with a newer version ----
card('A-On');
ok(dialog(), 'the card is a question');
is(dialog()->{title}, 'On 1.0.0 by A', 'the header has the name, the installed version and the author');
is_deeply(dialog()->{text}, ['Downloads: 9', 'Mac compatibility: Not tested.', '', 'About On'],
    'the text has the downloads, the Mac compatibility, then the description');
is_deeply([ids()], [qw(uninstall update toggle page cancel)], 'an installed mod has these buttons');
is_deeply([labels()], ['Uninstall', 'Update', 'Disable', 'Link', 'Cancel'], '...with these labels');
is(dialog()->{choice}, 'cancel', 'Cancel is selected first');

# Moving between the buttons.
press('left');
is(dialog()->{choice}, 'page', 'Left selects the button before');
press('right', 'right');
is(dialog()->{choice}, 'cancel', 'Right stops at the last button');
press('next_sort');
is(dialog()->{choice}, 'uninstall', 'Tab goes around to the first button');
press('left');
is(dialog()->{choice}, 'uninstall', 'Left stops at the first button');

# Enter does nothing unless it comes after a pause.
press('enter');
is(dialog()->{title}, 'On 1.0.0 by A', 'a quick Enter does not use the button');

# Each button leads to its own question.
use_choice();
is(dialog()->{title}, 'Remove A-On?', 'Uninstall asks to remove the mod');
is(dialog()->{choice}, 'cancel', '...with Cancel selected');
main::cancel_dialog($state);
ok(!dialog(), 'canceling that question leaves the list');

card('A-On');
press('left', 'left');
is(dialog()->{choice}, 'toggle', 'the third button is selected');
use_choice();
is(dialog()->{title}, 'Disable A-On?', 'Disable asks to disable the mod');
main::cancel_dialog($state);

card('A-On');
press('left');
use_choice();
is(dialog()->{title}, 'Open browser?', 'Thunderstore asks before it opens the page');
is(join("\n", @{ dialog()->{text} }), 'https://thunderstore.io/c/hades-ii/p/A/On/', '...and shows only the address');
ok(!-e "$ENV{HOME}/opened", '...and opens nothing until the user agrees');
main::cancel_dialog($state);

card('A-On');
press('left', 'left', 'left');
is(dialog()->{choice}, 'update', 'the second button is Update');
use_choice();
like(dialog()->{title}, qr/Update A-On/, 'Update asks to update the mod');
main::cancel_dialog($state);

card('A-On');
use_choice();
ok(!dialog(), 'Cancel closes the card');

# ---- A disabled mod ----
card('B-Off');
is_deeply([labels()], ['Uninstall', 'Enable', 'Link', 'Cancel'], 'a disabled mod can be enabled');
press('left', 'left');
use_choice();
is(dialog()->{title}, 'Enable B-Off?', '...and the button asks to enable it');
main::cancel_dialog($state);

# ---- A mod that is not installed ----
card('E-New');
is_deeply([ids()], [qw(install page cancel)], 'a mod that is not installed has Install, not Uninstall or Disable');
like(dialog()->{title}, qr/\ANew 1\.0\.0 by E\z/, 'the header shows the latest version when it is not installed');
is(dialog()->{choice}, 'install', 'Install is selected first');
{
    # The install itself is replaced here, so no download starts.
    my @ran;
    no warnings qw(redefine once);
    local *main::run_install_mod = sub { push @ran, $_[1] };
    local *main::install_mod_plan = sub { return { mod => 'E-New', steps => [], warnings => [], ask_enable => [] } };
    use_choice();
    ok(!dialog(), 'Install with no warnings does not ask a second question');
    is(scalar @ran, 1, '...and starts the install one time');
    is($ran[0]{mod}, 'E-New', '...for this mod');

    @ran = ();
    local *main::install_mod_plan = sub {
        return { mod => 'E-New', steps => [], bytes => 0, warnings => ['A warning'], ask_enable => [] };
    };
    card('E-New');
    use_choice();
    like(dialog()->{title}, qr/Install/, 'Install with a warning asks first');
    is(dialog()->{choice}, 'confirm', '...with Install selected first');
    is(scalar @ran, 0, '...and does not start yet');
    use_choice();
    ok(!dialog(), 'Enter on the question installs');
    is(scalar @ran, 1, '...one time');
}

# ---- A mod that cannot be installed ----
card('D-Old');
is_deeply([ids()], [qw(page cancel)], 'a deprecated mod has no Install button');
like(join("\n", @{ dialog()->{text} }), qr/deprecated/i, '...and the card says why');
is(dialog()->{choice}, 'cancel', '...and Cancel is selected first');
main::cancel_dialog($state);

card('Hell2Modding-Hell2Modding');
ok(!(grep { $_ eq 'install' } ids()), 'Hell2Modding cannot be installed as a mod');
like(join("\n", @{ dialog()->{text} }), qr/Hell2Pomegranate/, '...and the card says why');
main::cancel_dialog($state);

# ---- A mod that is not on Thunderstore ----
card('G-Local');
is_deeply([ids()], [qw(uninstall toggle cancel)], 'a mod that is not on Thunderstore has no page button');
is_deeply(dialog()->{text}, ['Mac compatibility: Not tested.'], '...and no downloads line');

# ---- A mod with a problem ----
card('F-Both');
is_deeply([ids()], [qw(page cancel)], 'a mod with a problem has only the page and Cancel');
like(join("\n", @{ dialog()->{text} }), qr/enabled copy and a disabled copy/i, '...and the text says what the problem is');
main::cancel_dialog($state);

# ---- The mod goes away ----
card('A-On');
$state->{all} = [];
$state->{local} = [];
ok(!main::check_dialog($state), 'a card for a mod that is gone cannot be used');
ok(!dialog(), '...and it closes');
load_list(@all);

# ---- The mod changes while the card is open ----
card('E-New');
$state->{records}{'E-New'} = { version => '1.0.0', confirmed => 1, source => 'thunderstore', chosen => 1, files => { 'main.lua' => {} } };
make_mod($mods, 'E-New');
$state->{mods} = main::inspect_mods($mods);
main::update_lists($state);
dialog()->{choice} = 'install';
ok(!main::check_dialog($state), 'a changed card is not used');
is(dialog()->{choice}, 'cancel', '...and Cancel is selected again');
is_deeply([ids()], [qw(uninstall toggle page cancel)], '...and the buttons are new');
like(dialog()->{text}[0], qr/changed/i, '...and the text says it changed');
main::cancel_dialog($state);

# ---- Drawing and clicks ----
load_list(@all);
card('A-On');
my ($top, $left, @lines) = drawn(100, 30);
is(scalar(grep { /Uninstall/ } @lines), 1, 'the box shows the Uninstall button');
is(dialog()->{style}, 'line', 'the card buttons have no boxes');
is(dialog()->{button_lines}, 1, '...so all five are on one line');

sub click_button {
    my ($id) = @_;
    my $span = dialog()->{button_at}{spans}{$id};
    my $per_row = dialog()->{button_at}{per_row};
    my $y = dialog()->{button_at}{y1} + $per_row * $span->[0] + ($per_row == 3 ? 1 : 0);
    my $x = dialog()->{button_at}{x} + $span->[1] + 3;
    local $state->{deliberate} = 1;
    main::handle_mouse($state, { kind => 'click', x => $x, y => $y }, 100, 30);
}
click_button('toggle');
is(dialog()->{title}, 'Disable A-On?', 'a click on a button uses it');
drawn(100, 30);
is(dialog()->{style}, 'full', '...and other questions still have boxes');
main::cancel_dialog($state);
card('A-On');
drawn(100, 30);
click_button('cancel');
ok(!dialog(), 'a click on Cancel closes the card');

# In a narrow window, the buttons move to a second row.
card('A-On');
($top, $left, @lines) = drawn(50, 30);
is(dialog()->{button_lines}, 2, 'five buttons need two rows in a narrow window');
ok(!grep({ length($_) > 50 } @lines), '...and no line is wider than the window');
ok(!dialog()->{hidden}, '...and the card can still be read');
click_button('page');
is(dialog()->{title}, 'Open browser?', 'a click on a button in the second row uses it');
main::cancel_dialog($state);

# With Config, all six buttons of an installed mod with an update fit on one row in an 80-column window.
write_file("$mods/config/A-On.cfg", "[s]\nKey = 1\n");
card('A-On');
is_deeply([labels()], ['Uninstall', 'Update', 'Disable', 'Config', 'Link', 'Cancel'], 'an installed mod with an update and settings has six buttons');
($top, $left, @lines) = drawn(80, 24);
is(dialog()->{button_lines}, 1, '...on one row in an 80-column window');
ok(!grep({ length($_) > 80 } @lines), '...and no line is wider than the window');
click_button('config');
like(dialog()->{title}, qr/\ASettings for On\z/, '...and a click on Config opens the settings');
main::cancel_dialog($state);
unlink "$mods/config/A-On.cfg" or die $!;

# A window that is too short for two rows of boxes shows the buttons as lines (UI-10).
card('A-On');
($top, $left, @lines) = drawn(50, 11);
ok(!dialog()->{hidden}, 'a short window still shows the card');
is(dialog()->{style}, 'line', '...with a line for each row of buttons');
ok($top + @lines - 1 <= 11, '...and the card fits');
my $before_choice = dialog()->{choice};
press('left');
isnt(dialog()->{choice}, $before_choice, '...and the keys move the selection');
main::cancel_dialog($state);

# ---- Opening the card from a list ----
$state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
$state->{records} = { 'A-On' => { version => '1.0.0', confirmed => 1, source => 'thunderstore', chosen => 1, files => {} } };
load_list(@all);
main::go_to($state, 'browse');
my $list = $state->{lists}{browse};
my ($first) = grep { $list->{rows}[$_]{package}{full_name} eq 'B-Off' } 0 .. $#{ $list->{rows} };
$list->{selected} = $first;
press('enter');
ok(dialog(), 'Enter on a mod opens its card');
like(dialog()->{title}, qr/\AOff /, '...for the selected mod');
is(main::screen($state)->{name}, 'browse', '...and the screen does not change');
main::cancel_dialog($state);
is($state->{lists}{browse}{selected}, $first, 'closing the card keeps the place in the list');

$list->{selected} = 0;
$list->{top} = 0;
my $y = 4 + $first;    # the title, the key to the columns, and the headings come first
main::handle_mouse($state, { kind => 'click', x => 10, y => $y }, 100, 30);
ok(dialog(), 'a click on a mod opens its card');
like(dialog()->{title}, qr/\AOff /, '...for the mod that was clicked');
main::cancel_dialog($state);

# ---- Mac compatibility: the C column and the card ----
sub compat_result {
    my (%extra) = @_;
    return { check => 'scanned', date => '2026-12-06', hell2pomegranate => '0.1.1', %extra };
}
sub load_compat {
    my (@results) = @_;
    my $bytes = JSON::PP->new->utf8->encode({ format => 1, number => 2, date => '2026-12-06', results => \@results });
    my ($list) = main::read_compatibility($bytes);
    $state->{info}{compatibility}{data} = $list;
    main::update_lists($state);
}
sub mark { my $row = main::mod_row($state, $_[0]); return ($row->{compat}, $row->{compat_color}) }

is((grep { $_->[0]{key} eq 'compat' } main::lay_out(20, 'name')), 1, 'the C column shows in a narrow window');
like(do { local $ENV{NO_COLOR} = 1; main::format_headings([main::lay_out(100, 'name')], 100, 'name') }, qr/\AC {2}I {2}Name/, 'C is the first column, then I');

$state->{libraries} = { h2macos_version => '0.1.1' };
$state->{game} = { depot => '1145355', manifest => '100' };
load_compat(
    compat_result(mod => 'A-On', version => '1.0.0', status => 'partly_works', reason => 'The menu does not open.'),
    compat_result(mod => 'A-On', version => '2.0.0', status => 'does_not_work', reason => 'It starts a Windows program.'),
    compat_result(mod => 'E-New', version => '1.0.0', status => 'no_problems_found'),
    compat_result(mod => 'B-Off', version => '1.0.0', status => 'works', check => 'tested', reason => 'Played a full run.',
        game => { depot => '1145355', manifest => '100' }),
    compat_result(mod => 'D-Old', version => '1.0.0', not_a_game_mod => JSON::PP::true, reason => 'This is a separate app.'),
);
is_deeply([mark('B-Off')], ["\x{2605}", 'compat_good'], 'Works is a green star');
is_deeply([mark('E-New')], ["\x{25CF}", 'compat_good'], 'No problems found is a green circle');
is_deeply([mark('A-On')], ["\x{25D0}", 'compat_partly'], 'Partly works is an orange half circle');
is_deeply([mark('D-Old')], ["\x{2298}", 'disabled'], 'Not a game mod is a dim circle with a line');
is_deeply([mark('Hell2Modding-Hell2Modding')], ['', undef], 'Not tested has no mark');
is(main::text_width(join '', map { (mark($_))[0] } qw(A-On B-Off E-New D-Old)), 4, 'each mark is one column wide');

card('A-On');
is_deeply(dialog()->{text}, ['Downloads: 9',
    'Mac compatibility: Partly works.',
    'The menu does not open.', '', 'About On'],
    'the card uses the result for the installed version, and shows the reason');
main::cancel_dialog($state);

card('B-Off');
like(join("\n", @{ dialog()->{text} }),
    qr/\ADownloads: 1\nMac compatibility: Works\.\nPlayed a full run\.\n/,
    'a tested result shows its status and reason');
main::cancel_dialog($state);

card('E-New');
is_deeply(dialog()->{text}, ['Downloads: 1',
    'Mac compatibility: No problems found.', '', 'About New'],
    'a result with no reason has only the status line');
main::cancel_dialog($state);

$state->{libraries} = { h2macos_version => '0.2.0' };
main::update_lists($state);
is_deeply([mark('B-Off')], ['', undef], 'a tested result does not apply with a different Hell2Pomegranate');
is_deeply([mark('E-New')], ["\x{25CF}", 'compat_good'], '...but a scanned result applies with any version');

load_compat(
    compat_result(mod => 'E-New', version => '1.0.0', status => 'no_problems_found'),
    compat_result(mod => 'B-Off', version => '1.0.0', status => 'does_not_work', reason => 'It ships a Windows program.'),
);
$state->{all} = main::prepare_rows([@all, package_data('H-Needs', versions => [{ version_number => '1.0.0',
    description => 'About Needs', downloads => 1, dependencies => ['B-Off-1.0.0'] }])]);
main::update_lists($state);
is_deeply([mark('H-Needs')], ["\x{2717}", 'compat_bad'], 'a mod that needs a mod that does not work gets a red X');
card('H-Needs');
like(join("\n", @{ dialog()->{text} }), qr/Mac compatibility: Does not work\.\nDoes not work, because B-Off does not work\./,
    '...and the card says which mod causes it');
main::cancel_dialog($state);
delete $state->{info}{compatibility};
delete @$state{qw(libraries game)};
load_list(@all);

done_testing();
