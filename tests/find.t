# Search and filters for Installed and Browse (FIND-01..04). No internet, game, or Steam.
use strict;
use warnings;
use utf8;
use Test::More;
use JSON::PP ();
use SafeTest qw(setup load_app make_command make_mod package_data);

my $root = setup();
load_app(pgrep => make_command('pgrep', 'exit 1;'));

sub row_for {
    my ($full, %extra) = @_;
    my ($prepared) = @{ main::prepare_rows([package_data($full, %extra)]) };
    return $prepared;
}

# ---- Defaults ----
my $defaults = main::default_find_state();
is($defaults->{search}, '', 'default search is empty');
is_deeply($defaults->{filters}, { deprecated => 'exclude', nsfw => 'exclude' }, 'deprecated and NSFW start as exclude, and nothing else is set');
sub with { my (%filters) = @_; return { %{ main::default_find_state() }, filters => { %{ main::default_find_state()->{filters} }, %filters } } }

my $state = main::new_state(root => "$root/mods");
is_deeply($state->{lists}{browse}{find}, main::default_find_state(), 'Browse has its own find state');

# ---- Search: typing, accents, spaces, underscores ----
my $elan = row_for('Amy-Élan');
my $zoo  = row_for('Zed-Zoo_Mod');
ok(main::row_matches_search($elan, 'elan'), 'search ignores accents and capitals');
ok(main::row_matches_search($elan, 'ÉLAN'), '...from either side');
ok(main::row_matches_search($zoo, 'zoo mod'), 'spaces match underscores in the name');
ok(main::row_matches_search($zoo, 'zoo_mod'), '...and underscores match spaces');
ok(main::row_matches_search($zoo, 'Zed'), 'search finds the author');
ok(main::row_matches_search($zoo, 'About Zoo'), 'search finds the description');
ok(!main::row_matches_search($zoo, 'nope'), 'no match means hidden');
ok(main::row_matches_search($zoo, ''), 'empty search matches');

# ---- Search: best match first ----
{
    my %rows = (
        exact   => row_for('Ann-Boon'),
        start   => row_for('Ann-Boon_Extra'),
        word    => row_for('Ann-Big_Boon'),
        inside  => row_for('Ann-Baboon'),
        author  => row_for('Boon-Other'),
        about   => row_for('Ann-Thing'),
        nothing => row_for('Ann-Else'),
    );
    $rows{about}{description} = 'Works with boon mods';
    $rows{nothing}{description} = 'Nothing here';
    my $needle = main::fold_search('BOON');
    my %rank = map { $_ => main::search_rank($rows{$_}, $needle) } keys %rows;
    ok($rank{exact} < $rank{start}, 'a name that is the search is better than a name that starts with it');
    ok($rank{start} < $rank{word}, '...which is better than a match at the start of a word');
    ok($rank{word} < $rank{inside}, '...which is better than a match in a word');
    ok($rank{inside} < $rank{author}, 'any name match is better than an author match');
    ok($rank{author} < $rank{about}, 'an author match is better than a description match');
    ok(!defined $rank{nothing}, 'a row with no match has no rank');
    is(main::search_rank($rows{nothing}, ''), 0, 'an empty search gives all rows the same rank');

    # In the list, the best match comes before an installed mod and before the selected sort.
    main::set_status($_, undef) for values %rows;
    main::set_status($rows{about}, 'on');
    my $list = { sort => 3, rows => main::filter_list_rows([values %rows], { %{ main::default_find_state() }, search => 'boon' }) };
    main::order_rows($list);
    is(join(' ', map { $_->{package}{full_name} } @{ $list->{rows} }),
        'Ann-Boon Ann-Boon_Extra Ann-Big_Boon Ann-Baboon Boon-Other Ann-Thing', 'the list shows the best match first');
    $list->{rows} = main::filter_list_rows([values %rows], main::default_find_state());
    main::order_rows($list);
    is($list->{rows}[0]{package}{full_name}, 'Ann-Thing', 'without a search, installed mods come first again');
}

# ---- Search: the matched text ----
is_deeply(main::search_spans('Big Boon boon', main::fold_search('boon')), [[4, 8], [9, 13]], 'finds each match');
is_deeply(main::search_spans("\x{c9}lan", main::fold_search('ela')), [[0, 3]], 'a match ignores accents');
is_deeply(main::search_spans("E\x{301}lan", main::fold_search('e')), [[0, 2]], '...and keeps a separate accent with its letter');
is_deeply(main::search_spans('Zoo_Mod', main::fold_search('zoo mod')), [[0, 7]], 'a space matches an underscore');
is_deeply(main::search_spans('a  b', main::fold_search('a b')), [[0, 4]], 'one space matches more spaces');
is_deeply(main::search_spans('Zoo', main::fold_search('cat')), [], 'no match gives no parts');
{
    local $ENV{NO_COLOR};
    my $row = row_for('Zed-Zoo_Mod');
    main::set_status($row, undef);
    $row->{search} = main::fold_search('zoo');
    my $layout = [main::lay_out(120, 'name')];
    my $line = main::format_row($layout, 120, $row, 1);
    like($line, qr/\e\[30;43mZoo\e\[0m/, 'a row shows the match in the name');
    like($line, qr/About \e\[30;43mZoo\e\[0m/, '...and in the description');
    my $selected = main::format_row($layout, 120, $row);
    like($selected, qr/\e\[30;43mZoo\e\[0m\e\[7m/, 'the selected row starts its style again after a match');
    $row->{search} = '';
    unlike(main::format_row($layout, 120, $row, 1), qr/\e\[30;43m/, 'without a search, nothing is marked');
    local $ENV{NO_COLOR} = 1;
    $row->{search} = main::fold_search('zed');
    like(main::format_row($layout, 120, $row, 1), qr/\e\[4mZed\e\[0m/, 'with NO_COLOR, the match is underlined');
}

# ---- Deprecated / NSFW ----
my $dep = row_for('Bob-Old', is_deprecated => JSON::PP::true);
my $nsfw = row_for('Cat-Adult', has_nsfw_content => JSON::PP::true);
main::set_status($dep, undef);
main::set_status($nsfw, undef);
ok(!main::row_matches_filters($dep, main::default_find_state()), 'deprecated is hidden by default');
ok(!main::row_matches_filters($nsfw, main::default_find_state()), 'NSFW is hidden by default');
ok(main::row_matches_filters($dep, with(deprecated => '')), '...until deprecated is blank');
ok(main::row_matches_filters($nsfw, with(nsfw => '')), '...until NSFW is blank');
ok(main::row_matches_filters($dep, with(deprecated => 'include')), 'include deprecated keeps deprecated mods');
ok(!main::row_matches_filters(row_for('Al-New'), with(deprecated => 'include')), '...and hides the others');
main::set_status($dep, 'on');
main::set_status($nsfw, 'off');
ok(main::row_matches_filters($dep, main::default_find_state()), 'installed deprecated stays visible');
ok(main::row_matches_filters($nsfw, main::default_find_state()), 'installed NSFW stays visible');

# ---- Status filters ----
my $on = row_for('A-On');
my $off = row_for('B-Off');
my $new = row_for('C-New', version => '2.0.0');
main::set_status($on, 'on');
main::set_status($off, 'off');
main::set_status($new, undef);
is_deeply([main::row_statuses($new, {})], ['not_installed'], 'status: not installed');
is_deeply([main::row_statuses($on, {})], ['enabled'], 'status: enabled');
is_deeply([main::row_statuses($off, {})], ['disabled'], 'status: disabled');
my $records = { 'C-New' => { version => '1.0.0', confirmed => 1, source => 'thunderstore' } };
main::set_status($new, 'on');
is_deeply([main::row_statuses($new, $records)], ['enabled', 'update_available'], 'status: enabled, with an update available');
my $unconfirmed = { 'C-New' => { version => '1.0.0', confirmed => 0, source => 'existing', manifest => '1.0.0' } };
is_deeply([main::row_statuses($new, $unconfirmed)], ['enabled', 'update_available'],
    '...also when the app cannot confirm the installed version, the same as the mod card');
main::set_status($new, 'off');
is_deeply([main::row_statuses($new, $records)], ['disabled', 'update_available'], '...and for a disabled mod');
ok(main::row_matches_filters($new, with('status:update_available' => 'include'), $records), '...which the filter keeps');
my $current = { 'C-New' => { version => '2.0.0', confirmed => 1, source => 'thunderstore' } };
is_deeply([main::row_statuses($new, $current)], ['disabled'], 'a current mod has no update');
ok(!main::row_matches_filters($new, with('status:update_available' => 'include'), $current), '...and the filter hides it');
main::set_status($new, 'on');
ok(main::row_matches_filters($on, with('status:enabled' => 'include'), {}), 'include enabled keeps enabled mods');
ok(!main::row_matches_filters($off, with('status:enabled' => 'include'), {}), '...and hides disabled mods');
ok(main::row_matches_filters($off, with('status:enabled' => 'include', 'status:disabled' => 'include'), {}),
    'two included filters in a group keep mods with either');
ok(!main::row_matches_filters($off, with('status:disabled' => 'exclude'), {}), 'exclude disabled hides disabled mods');
ok(main::row_matches_filters($on, with('status:disabled' => 'exclude'), {}), '...and keeps the others');
ok(main::row_matches_filters($new, with('status:update_available' => 'include'), $records), 'update available filter');

# ---- Categories ----
my $tools = row_for('D-Tools', categories => ['Tools', 'Libraries']);
my $mods  = row_for('E-Gameplay', categories => ['Gameplay']);
my $plain = row_for('F-Plain');
main::set_status($_, undef) for $tools, $mods, $plain;
my $include_tools = with('category:Tools' => 'include');
ok(main::row_matches_filters($tools, $include_tools), 'one matching category is enough');
ok(!main::row_matches_filters($mods, $include_tools), '...and mods without it are hidden');
ok(main::row_matches_filters($plain, with('category:No category' => 'include')), 'No category matches packages with none');
ok(!main::row_matches_filters($tools, with('category:Libraries' => 'exclude')), 'an excluded category hides the mod');
ok(main::row_matches_filters($mods, with('category:Libraries' => 'exclude')), '...and keeps mods without it');
ok(!main::row_matches_filters($tools, with('category:Tools' => 'include', 'category:Libraries' => 'exclude')),
    'exclude wins over include');
ok(!main::row_matches_filters($tools, with('category:Tools' => 'include', 'status:enabled' => 'include'), {}),
    'each group with an included filter must match');

# ---- The wheel selects the row under the pointer ----
{
    my $state = main::new_state(root => "$root/wheel");
    $state->{all} = main::prepare_rows([map { package_data(sprintf 'A-Mod%02d', $_) } 1 .. 30]);
    main::update_lists($state);
    main::go_to($state, 'browse');
    my $list = $state->{lists}{browse};
    my $wheel = sub { my ($way, $y) = @_; main::handle_mouse($state, { kind => 'wheel', way => $way, x => 5, y => $y }, 100, 12) };
    $wheel->('down', 6);
    is($list->{top}, 1, 'the wheel scrolls the list');
    is($list->{selected}, 3, '...and selects the row under the pointer');
    $wheel->('down', 6) for 1 .. 3;
    is($list->{selected}, 6, '...and the selection follows each step');
    $wheel->('up', 4);
    is($list->{selected}, $list->{top}, 'on the first row line, it selects the top row');
    my $before = $list->{selected};
    $wheel->('down', 1);
    is($list->{selected}, $before, 'on the title, the selection stays');
    $wheel->('down', 12);
    is($list->{selected}, $before, 'on the key line, the selection stays');
    $state->{all} = main::prepare_rows([map { package_data(sprintf 'B-Mod%02d', $_) } 1 .. 2]);
    main::update_lists($state);
    $list->{selected} = 0;
    $wheel->('down', 8);
    is($list->{selected}, 0, 'below the last row, the selection stays');
}

# ---- Packages that are not mods ----
{
    my $state = main::new_state(root => "$root/not-mods");
    $state->{all} = main::prepare_rows([
        package_data('Hell2Modding-Hell2Modding'),
        package_data('ebkr-r2modman', categories => ['Tools']),
        package_data('Enderclem-Hell2ModdingCG3H', categories => ['Libraries']),
        package_data('A-Mod'),
    ]);
    main::update_lists($state);
    my @names = map { $_->{package}{full_name} } @{ $state->{lists}{browse}{rows} };
    is_deeply([sort @names], ['A-Mod', 'Enderclem-Hell2ModdingCG3H'], 'Browse mods does not show Hell2Modding or r2modman, but a mod with Hell2Modding in its name stays');
    is($state->{hidden}, 0, '...and they are not in the hidden count');
    ok(!grep({ $_ eq 'Tools' } main::all_list_categories($state)), '...and their categories are not filters');
    $state->{lists}{browse}{find}{search} = 'r2modman';
    main::update_lists($state);
    is(scalar @{ $state->{lists}{browse}{rows} }, 0, '...and a search does not find them');
    $state->{lists}{browse}{find}{search} = '';
    $state->{mods} = { 'ebkr-r2modman' => 'on' };
    main::update_lists($state);
    ok(grep({ $_->{package}{full_name} eq 'ebkr-r2modman' } @{ $state->{lists}{browse}{rows} }), 'an installed copy still shows, so it can be removed');
}

# ---- Lists: separate find, empty results, restore, sort ----
make_mod("$root/mods", 'A-On');
make_mod("$root/mods/disabled", 'B-Off');
$state = main::new_state(root => "$root/mods");
$state->{all} = main::prepare_rows([
    package_data('A-On'),
    package_data('B-Off'),
    package_data('C-New', version => '2.0.0'),
    package_data('Bob-Old', is_deprecated => JSON::PP::true),
    package_data('Cat-Adult', has_nsfw_content => JSON::PP::true, categories => ['Audio']),
    package_data('Zed-Zoo_Mod'),
]);
$state->{mods} = main::inspect_mods($state->{root});
$state->{records} = {
    'A-On'  => { version => '1.0.0', confirmed => 1, source => 'thunderstore' },
    'B-Off' => { version => '1.0.0', confirmed => 1, source => 'thunderstore' },
};
main::update_lists($state);
my $browse_names = sub { join ' ', map { $_->{package}{full_name} } @{ $state->{lists}{browse}{rows} } };
like($browse_names->(), qr/A-On/, 'browse includes installed');
unlike($browse_names->(), qr/Bob-Old/, 'browse hides deprecated by default');
unlike($browse_names->(), qr/Cat-Adult/, 'browse hides NSFW by default');
is($state->{hidden}, 2, 'hidden counts deprecated and NSFW');

$state->{lists}{browse}{find}{search} = 'zoo';
main::update_lists($state);
is($browse_names->(), 'Zed-Zoo_Mod', 'browse search updates the list');

$state->{lists}{browse}{find}{search} = 'nothing-matches';
main::update_lists($state);
is($browse_names->(), '', 'empty browse results are allowed');
is($state->{lists}{browse}{selected}, 0, '...and selection stays valid');

main::restore_find_defaults($state->{lists}{browse});
main::update_lists($state);
is(main::describe_find($state->{lists}{browse}{find}), 'defaults', 'restore clears browse filters');
like($browse_names->(), qr/Zed-Zoo_Mod/, 'browse shows mods again after restore');

# Sort still puts installed first (FIND-01)
my $list = $state->{lists}{browse};
$list->{sort} = 0;
main::sort_rows($list);
my @order = map { $_->{package}{full_name} } @{ $list->{rows} };
ok((grep { $order[$_] eq 'A-On' || $order[$_] eq 'B-Off' } 0 .. 1) == 2
    || ($order[0] eq 'A-On' || $order[0] eq 'B-Off'),
    'installed mods sort before others');
is($list->{rows}[0]{installed}, 1, 'first row after sort is installed');

# ---- UI: search field and filters screen ----
main::go_to($state, 'browse');
$state->{lists}{browse}{selected} = $#{ $state->{lists}{browse}{rows} };
cmp_ok($state->{lists}{browse}{selected}, '>', 0, 'test setup: a row below the top is selected');
main::start_list_search($state);
ok($state->{field}, 'slash opens the search field');
is($state->{dialog}{title}, 'Search', '...in a search box');
is_deeply([map { $_->{label} } main::dialog_buttons($state->{dialog})], ['OK', 'Clear'], '...with OK and Clear');
main::handle_field($state, 'z');
main::handle_field($state, 'o');
main::handle_field($state, 'o');
like($browse_names->(), qr/Zed-Zoo_Mod/, 'search updates as the user types');
is(scalar @{ $state->{lists}{browse}{rows} }, 1, '...to the matching mods');
is($state->{lists}{browse}{selected}, 0, '...and selects the best match at the top');
main::handle_field($state, "\r");
ok(!$state->{field} && !$state->{dialog}, 'Enter closes the search box');
is($state->{lists}{browse}{find}{search}, 'zoo', '...and keeps the text');
main::handle_action($state, 'escape', 20);
is($state->{lists}{browse}{find}{search}, '', 'Esc on the list clears the search');
is(main::screen($state)->{name}, 'browse', '...and stays on the list');
my $all_rows = scalar @{ $state->{lists}{browse}{rows} };
ok($all_rows > 1, '...and shows all the mods again');
main::start_list_search($state);
like(join(' ', main::render_footer($state, 120)), qr/Esc: clear the search/, 'the key line says that Esc clears the search');
main::handle_field($state, $_) for qw(z o o);
is(scalar @{ $state->{lists}{browse}{rows} }, 1, 'a new search filters the list');
main::handle_field($state, "\e");
ok(!$state->{field} && !$state->{dialog}, 'Esc closes the search box');
is($state->{lists}{browse}{find}{search}, '', '...and clears the text');
main::start_list_search($state);
main::handle_field($state, 'e');
my $e_rows = scalar @{ $state->{lists}{browse}{rows} };
ok($e_rows > 1, 'a search can match more than one mod');
main::handle_field($state, "\e[B");
ok(!$state->{field}, 'Down goes from the text to the buttons');
is($state->{dialog}{choice}, 'ok', '...and selects OK');
is($state->{lists}{browse}{find}{search}, 'e', '...and keeps the text');
main::handle_action($state, 'up', 20);
ok($state->{field}, 'Up on the buttons goes back to the text');
main::handle_field($state, "\e[B");
$state->{deliberate} = 1;
main::use_dialog_button($state, 'ok');
ok(!$state->{dialog}, 'OK closes the search box');
is($state->{lists}{browse}{find}{search}, 'e', '...and keeps the text');
is(scalar @{ $state->{lists}{browse}{rows} }, $e_rows, '...and the matching mods');
main::start_list_search($state);
main::handle_field($state, "\e[B");
$state->{deliberate} = 1;
main::use_dialog_button($state, 'clear');
ok(!$state->{dialog}, 'Clear closes the search box');
is($state->{lists}{browse}{find}{search}, '', '...and clears the text');
is(scalar @{ $state->{lists}{browse}{rows} }, $all_rows, '...and shows all the mods again');
main::start_list_search($state);
main::handle_field($state, $_) for qw(z o o);
main::handle_mouse($state, { kind => 'hover', x => 5, y => 5 }, 100, 30);
ok($state->{field}, 'moving the pointer does not close search');
main::handle_mouse($state, { kind => 'wheel', way => 'down', x => 5, y => 5 }, 100, 30);
ok($state->{field}, 'the mouse wheel does not close search');
main::handle_mouse($state, { kind => 'click', x => 1, y => 1 }, 100, 30);
ok($state->{field}, 'a click outside the buttons does not close search');
main::render_box($state, 100, 30);
{
    my $at = $state->{dialog}{button_at};
    my ($row, $from) = @{ $at->{spans}{clear} };
    my $y = $at->{y1} + ($row - ($at->{first} || 0)) * ($at->{per_row} || 3) + 1;
    $state->{deliberate} = 1;
    main::handle_mouse($state, { kind => 'click', x => $at->{x} + $from + 1, y => $y }, 100, 30);
}
ok(!$state->{field} && !$state->{dialog}, 'a click on Clear closes the search box');
is($state->{lists}{browse}{find}{search}, '', '...and clears the text');
$state->{field} = undef;
main::open_field($state, 'name', sub {}, prompt => 'Name');
main::handle_mouse($state, { kind => 'click', x => 5, y => 5 }, 100, 30);
ok($state->{field}, 'a click does not close a text field that is not a search');
$state->{field} = undef;
main::go_to($state, 'browse');

main::handle_action($state, 'filters', 20);
is(main::screen($state)->{name}, 'filters', 'f opens the filters screen');
is(main::screen($state)->{list}, 'browse', '...for the current list');
my @buttons = grep { $_->{run} } main::menu_items($state);
my @filters = map { $_->{id} } grep { defined $_->{tri} } @buttons;
ok((grep { $_->{id} eq 'restore' } @buttons), 'filters screen has restore defaults');
is_deeply([@filters[0 .. 3]], [map { "status:$_" } qw(not_installed enabled disabled update_available)], 'the status filters come first');
ok((grep { $_ eq 'category:Audio' } @filters), '...then the categories');
is_deeply([@filters[-2, -1]], [qw(deprecated nsfw)], 'deprecated comes before NSFW, and NSFW is last');
ok(!(grep { /mac|review/ } map { $_->{id} } main::menu_items($state)), 'there are no Mac status filters');
my %tri = map { $_->{id} => $_->{tri} } grep { defined $_->{tri} } @buttons;
is($tri{'status:enabled'}, '', 'a filter starts blank');
is($tri{deprecated}, 'exclude', '...but deprecated starts as exclude');
is($tri{nsfw}, 'exclude', '...and NSFW too');
ok((grep { $_->{id} eq 'nsfw' && $_->{nsfw} } @buttons), 'the NSFW button has its own color');

# Select a filter: blank, include, exclude, then blank again
$state->{lists}{browse}{find}{search} = '';
my $select = sub { my ($id) = @_; my ($item) = grep { $_->{id} eq $id } main::menu_items($state); $item->{run}->() };
$select->('deprecated');
is($state->{lists}{browse}{find}{filters}{deprecated}, undef, 'select changes exclude to blank');
like($browse_names->(), qr/Bob-Old/, '...and shows deprecated mods');
$select->('deprecated');
is($state->{lists}{browse}{find}{filters}{deprecated}, 'include', 'select again changes blank to include');
is($browse_names->(), 'Bob-Old', '...and shows only deprecated mods');
$select->('deprecated');
is($state->{lists}{browse}{find}{filters}{deprecated}, 'exclude', 'select again changes include to exclude');
$select->('status:enabled');
is($state->{lists}{browse}{find}{filters}{'status:enabled'}, 'include', 'a blank filter changes to include');
my ($restore) = grep { $_->{id} eq 'restore' } main::menu_items($state);
$restore->{run}->();
is_deeply($state->{lists}{browse}{find}{filters}, main::default_find_state()->{filters}, 'restore puts the defaults back');

# The screen: each filter is a button with its mark
$state->{width} = 100;
my @drawn = main::render_screen($state, 100, 40);
my $plain = join "\n", map { s/\e\[[\d;]*m//gr } @drawn;
like($plain, qr/\x{2502} \x{2192} Search/, 'the first button is selected first');
like($plain, qr/\x{2502}   \x{2717} Deprecated \x{2502}/, 'an excluded filter has an X');
like($plain, qr/\x{2502}     Enabled \x{2502}/, 'a blank filter has no mark');
ok((grep { /\e\[38;5;204m\x{250C}/ } @drawn), 'the NSFW border is pink red');
ok((grep { /\e\[38;5;204mNSFW/ } @drawn), '...and so is its text');
ok((grep { /\e\[38;5;215m\x{2717} / } @drawn), 'the X is orange');
$select->('status:enabled');
@drawn = main::render_screen($state, 100, 40);
ok((grep { /\e\[1;92m\x{2713} / } @drawn), 'an included filter has a green check');
$restore->{run}->();

# Keys move between buttons. Enter selects.
main::handle_action($state, 'top', 20);
main::render_screen($state, 100, 40);
main::handle_action($state, 'right', 20);
is(main::screen($state)->{item}, 'restore', 'Right moves to the next button');
main::handle_action($state, 'down', 20);
like(main::screen($state)->{item}, qr/\Astatus:/, 'Down moves to the row below');
main::handle_action($state, 'bottom', 20);
is(main::screen($state)->{item}, 'nsfw', 'End moves to the last button');
main::handle_action($state, 'enter', 20);
is($state->{lists}{browse}{find}{filters}{nsfw}, undef, 'Enter selects the button');
main::render_screen($state, 100, 40);
my ($hit) = grep { $_->{index} == main::screen($state)->{at} } @{ main::screen($state)->{hits} };
main::handle_mouse($state, { kind => 'click', x => $hit->{x1} + 1, y => $hit->{y1} }, 100, 40);
is($state->{lists}{browse}{find}{filters}{nsfw}, 'include', 'a click selects the button');
$restore->{run}->();

# Changed lists: selection message when the selected mod leaves
$state->{lists}{browse}{find} = main::default_find_state();
main::update_lists($state);
main::go_back($state) while @{ $state->{screens} } > 1;
main::go_to($state, 'browse');
my ($zoo_at) = grep { $state->{lists}{browse}{rows}[$_]{package}{full_name} eq 'Zed-Zoo_Mod' }
    0 .. $#{ $state->{lists}{browse}{rows} };
$state->{lists}{browse}{selected} = $zoo_at;
$state->{lists}{browse}{find}{search} = 'On';
main::update_lists($state);
unlike(join(' ', map { $_->{package}{full_name} } @{ $state->{lists}{browse}{rows} }), qr/Zed-Zoo_Mod/,
    'a mod that the filter hides is not in the list for actions');

done_testing();
