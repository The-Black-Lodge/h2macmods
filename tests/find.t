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
is($defaults->{show_deprecated}, 0, 'deprecated starts off');
is($defaults->{show_nsfw}, 0, 'NSFW starts off');
is($defaults->{needs_review_only}, 0, 'Needs review starts off');
is($defaults->{mac}, '', 'Mac filter starts as all');
ok(!%{ $defaults->{status} }, 'no status filter by default');
ok(!%{ $defaults->{categories} }, 'no category include by default');
ok(!%{ $defaults->{hide_categories} }, 'no category hide by default');

my $state = main::new_state(root => "$root/mods");
is_deeply($state->{lists}{browse}{find}, main::default_find_state(), 'Browse has its own find state');
is_deeply($state->{lists}{installed}{find}, main::default_find_state(), 'Installed has its own find state');
isnt($state->{lists}{browse}{find}, $state->{lists}{installed}{find}, '...as separate hashes');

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

# ---- Deprecated / NSFW ----
my $dep = row_for('Bob-Old', is_deprecated => JSON::PP::true);
my $nsfw = row_for('Cat-Adult', has_nsfw_content => JSON::PP::true);
main::set_status($dep, undef);
main::set_status($nsfw, undef);
ok(!main::row_matches_filters($dep, main::default_find_state()), 'deprecated is hidden by default');
ok(!main::row_matches_filters($nsfw, main::default_find_state()), 'NSFW is hidden by default');
ok(main::row_matches_filters($dep, { %{ main::default_find_state() }, show_deprecated => 1 }),
    '...until show deprecated is on');
ok(main::row_matches_filters($nsfw, { %{ main::default_find_state() }, show_nsfw => 1 }),
    '...until show NSFW is on');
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
is(main::row_status_filter($new, {}), 'not_installed', 'status: not installed');
is(main::row_status_filter($on, {}), 'enabled', 'status: enabled');
is(main::row_status_filter($off, {}), 'disabled', 'status: disabled');
my $records = { 'C-New' => { version => '1.0.0', confirmed => 1, source => 'thunderstore' } };
main::set_status($new, 'on');
is(main::row_status_filter($new, $records), 'update_available', 'status: update available');
ok(main::row_matches_filters($on, { %{ main::default_find_state() }, status => { enabled => 1 } }, undef, {}),
    'enabled filter keeps enabled mods');
ok(!main::row_matches_filters($off, { %{ main::default_find_state() }, status => { enabled => 1 } }, undef, {}),
    '...and hides disabled mods');
ok(main::row_matches_filters($new, { %{ main::default_find_state() }, status => { update_available => 1 } }, undef, $records),
    'update available filter');

# ---- Categories ----
my $tools = row_for('D-Tools', categories => ['Tools', 'Libraries']);
my $mods  = row_for('E-Gameplay', categories => ['Gameplay']);
my $plain = row_for('F-Plain');
main::set_status($_, undef) for $tools, $mods, $plain;
my $include_tools = { %{ main::default_find_state() }, categories => { Tools => 1 } };
ok(main::row_matches_filters($tools, $include_tools), 'one matching category is enough');
ok(!main::row_matches_filters($mods, $include_tools), '...and mods without it are hidden');
ok(main::row_matches_filters($plain, { %{ main::default_find_state() }, categories => { 'No category' => 1 } }),
    'No category matches packages with none');
ok(!main::row_matches_filters($tools, { %{ main::default_find_state() }, hide_categories => { Libraries => 1 } }),
    'a hidden category always hides the mod');
ok(main::row_matches_filters($mods, { %{ main::default_find_state() }, hide_categories => { Libraries => 1 } }),
    '...even when another filter would keep a different mod');

# ---- Needs review and Mac ----
my $review_compat = { status => 'Works', needs_review => 1 };
my $ok_compat = { status => 'Works', needs_review => 0 };
ok(main::row_matches_filters($on, { %{ main::default_find_state() }, needs_review_only => 1 }, $review_compat),
    'Needs review filter keeps flagged mods');
ok(!main::row_matches_filters($on, { %{ main::default_find_state() }, needs_review_only => 1 }, $ok_compat),
    '...and hides others');
ok(main::row_matches_filters($on, { %{ main::default_find_state() }, mac => 'works' }, $ok_compat),
    'Mac Works filter');
ok(!main::row_matches_filters($on, { %{ main::default_find_state() }, mac => 'does_not_work' }, $ok_compat),
    '...hides other Mac statuses');
ok(main::row_matches_filters($on, { %{ main::default_find_state() }, mac => 'not_tested' }, undef),
    'missing compatibility counts as Not tested');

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
my $installed_names = sub { join ' ', map { $_->{package}{full_name} } @{ $state->{lists}{installed}{rows} } };
like($browse_names->(), qr/A-On/, 'browse includes installed');
unlike($browse_names->(), qr/Bob-Old/, 'browse hides deprecated by default');
unlike($browse_names->(), qr/Cat-Adult/, 'browse hides NSFW by default');
is($state->{hidden}, 2, 'hidden counts deprecated and NSFW');

$state->{lists}{browse}{find}{search} = 'zoo';
main::update_lists($state);
is($browse_names->(), 'Zed-Zoo_Mod', 'browse search updates the list');
isnt($installed_names->(), 'Zed-Zoo_Mod', 'Installed keeps its own search');
like($installed_names->(), qr/A-On/, '...and still shows installed mods');

$state->{lists}{browse}{find}{search} = 'nothing-matches';
main::update_lists($state);
is($browse_names->(), '', 'empty browse results are allowed');
is($state->{lists}{browse}{selected}, 0, '...and selection stays valid');

$state->{lists}{installed}{find}{status} = { disabled => 1 };
main::update_lists($state);
is($installed_names->(), 'B-Off', 'Installed status filter works alone');

main::restore_find_defaults($state->{lists}{browse});
main::restore_find_defaults($state->{lists}{installed});
main::update_lists($state);
is(main::describe_find($state->{lists}{browse}{find}), 'defaults', 'restore clears browse filters');
is(main::describe_find($state->{lists}{installed}{find}), 'defaults', 'restore clears installed filters');
like($browse_names->(), qr/Zed-Zoo_Mod/, 'browse shows mods again after restore');
like($installed_names->(), qr/A-On/, 'installed shows enabled after restore');
like($installed_names->(), qr/B-Off/, '...and disabled');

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
main::start_list_search($state);
ok($state->{field}, 'slash opens the search field');
main::handle_field($state, 'z');
main::handle_field($state, 'o');
main::handle_field($state, 'o');
like($browse_names->(), qr/Zed-Zoo_Mod/, 'search updates as the user types');
is(scalar @{ $state->{lists}{browse}{rows} }, 1, '...to the matching mods');
main::handle_field($state, "\e");
ok(!$state->{field}, 'Esc closes search');
is($state->{lists}{browse}{find}{search}, 'zoo', '...and keeps the text');

main::handle_action($state, 'filters', 20);
is(main::screen($state)->{name}, 'filters', 'f opens the filters screen');
is(main::screen($state)->{list}, 'browse', '...for the current list');
my %ids = map { $_->{id} => 1 } main::menu_items($state);
ok($ids{restore}, 'filters screen has restore defaults');
ok($ids{'show deprecated'}, 'filters screen has deprecated');
ok($ids{'show nsfw'}, 'filters screen has NSFW');
ok($ids{'status enabled'}, 'filters screen has status toggles');
ok($ids{'mac works'}, 'filters screen has Mac filters');
ok($ids{'needs review'}, 'filters screen has Needs review');

# Change a filter from the menu, then restore
$state->{lists}{browse}{find}{search} = '';
$state->{lists}{browse}{find}{show_deprecated} = 1;
main::update_lists($state);
like($browse_names->(), qr/Bob-Old/, 'show deprecated reveals the mod');
# Run restore via menu item
my ($restore) = grep { $_->{id} eq 'restore' } main::menu_items($state);
$restore->{run}->();
is($state->{lists}{browse}{find}{show_deprecated}, 0, 'restore turns deprecated off');
unlike($browse_names->(), qr/Bob-Old/, '...and hides it again');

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
like($state->{message}, qr/not in this list now/, 'message when the selected mod leaves the filtered list');
unlike(join(' ', map { $_->{package}{full_name} } @{ $state->{lists}{browse}{rows} }), qr/Zed-Zoo_Mod/,
    '...and the hidden mod is not in the list for actions');

done_testing();
