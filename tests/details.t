# Mod details: VIEW-01..04 fields, actions, safe links, and return position. No internet, game, or Steam.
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

my $pkg_on = package_data('A-On',
    categories => ['Tools'], rating_score => 3,
    versions => [{
        version_number => '2.0.0', description => "About On", downloads => 9, file_size => 1024,
        date_created => '2026-02-01T00:00:00Z', website_url => 'https://example.com/on',
        dependencies => ['Hell2Modding-Hell2Modding', 'C-Need'],
    }],
);
my $pkg_dep = package_data('D-Old', is_deprecated => JSON::PP::true);
my $pkg_new = package_data('E-New', has_nsfw_content => JSON::PP::true, categories => []);

sub load_list {
    my (@packages) = @_;
    $state->{all} = main::prepare_rows(\@packages);
    $state->{mods} = main::inspect_mods($mods);
    $state->{info}{thunderstore}{checked} = time;
    main::update_lists($state);
}

$state->{records} = {
    'A-On' => { version => '1.0.0', confirmed => 1, source => 'thunderstore', chosen => 1, files => { 'main.lua' => {} } },
};
load_list($pkg_on, package_data('B-Off'), $pkg_dep, $pkg_new, package_data('C-Need'));

sub open_details { main::go_to($state, 'details', mod => $_[0]) }
sub item {
    my ($id) = @_;
    my ($found) = grep { $_->{id} eq $id } main::menu_items($state);
    return $found;
}
sub text_for { my $i = item($_[0]); return $i ? $i->{text} : '' }

# ---- Installed enabled mod ----
open_details('A-On');
like(text_for('name'), qr/On/, 'shows the name');
like(text_for('author'), qr/A/, 'shows the author');
like(text_for('description'), qr/About On/, 'shows the description');
like(text_for('categories'), qr/Tools/, 'shows categories');
like(text_for('labels'), qr/none/, 'no special labels');
like(text_for('downloads'), qr/9/, 'shows downloads');
like(text_for('rating'), qr/3/, 'shows rating');
like(text_for('latest'), qr/2\.0\.0/, 'shows latest version');
like(text_for('installed_version'), qr/1\.0\.0/, 'shows installed version');
like(text_for('installed_version'), qr/update/i, '...and that an update is available');
like(text_for('status'), qr/enabled/, 'shows enabled state');
like(text_for('status'), qr/your choice/, '...and that the user chose it');
ok(item('version 2.0.0'), 'lists the latest version row');
like(text_for('need Hell2Modding-Hell2Modding'), qr/Provided by h2macos/, 'Hell2Modding is labeled');
like(text_for('need C-Need'), qr/missing/, 'missing dependency is marked');
ok(item('toggle') && item('toggle')->{run}, 'enabled mod can be disabled');
ok(item('update')->{run}, 'update opens the update flow');
ok(item('remove')->{run}, 'remove opens the remove flow');
like(text_for('page'), qr/thunderstore\.io/, 'shows the package page address');
like(text_for('website'), qr/example\.com/, 'shows the website address');
ok(item('folder')->{run}, 'can open the mod folder');

# Unsafe website is rejected
$pkg_on->{versions}[0]{website_url} = 'javascript:alert(1)';
load_list($pkg_on, package_data('B-Off'), $pkg_dep, $pkg_new, package_data('C-Need'));
open_details('A-On');
ok(item('website')->{error}, 'unsafe website is not opened');

# Open safe page (asks first; Cancel is selected)
unlink "$ENV{HOME}/opened";
$pkg_on->{versions}[0]{website_url} = 'https://example.com/on';
load_list($pkg_on, package_data('B-Off'), $pkg_dep, $pkg_new, package_data('C-Need'));
open_details('A-On');
item('page')->{run}->();
ok($state->{dialog}, 'opening the page asks first');
is($state->{dialog}{choice}, 'cancel', '...with Cancel selected');
is($state->{dialog}{title}, 'Open browser?', '...with the Open browser header');
is(join("\n", @{ $state->{dialog}{text} }), 'https://thunderstore.io/c/hades-ii/p/A/On/', '...and shows only the address');
ok(!-e "$ENV{HOME}/opened", '...and does not open until confirmed');
$state->{dialog}{choice} = 'confirm';
$state->{deliberate} = 1;
main::handle_action($state, 'enter', 20);
like(read_file("$ENV{HOME}/opened"), qr/https:\/\/thunderstore\.io/, 'confirming Open uses open');

# ---- Disabled ----
open_details('B-Off');
like(text_for('status'), qr/disabled/, 'shows disabled');
like(item('toggle')->{text}, qr/Enable/, 'disabled mod can be enabled');

# ---- Not installed / deprecated ----
open_details('D-Old');
like(text_for('labels'), qr/deprecated/, 'shows deprecated label');
like(item('install')->{error}, qr/deprecated|not available/i, 'deprecated install warns or waits');
like(text_for('status'), qr/not installed/, 'not installed status');

# ---- NSFW ----
$state->{lists}{browse}{find}{show_nsfw} = 1;
main::update_lists($state);
open_details('E-New');
like(text_for('labels'), qr/NSFW/, 'shows NSFW label');
like(text_for('categories'), qr/No category/, 'No category when empty');

# ---- Hell2Modding ----
load_list($pkg_on, package_data('Hell2Modding-Hell2Modding'));
open_details('Hell2Modding-Hell2Modding');
like(item('install')->{error}, qr/h2macos|not installed as a mod/i, 'Hell2Modding cannot install as a mod');

# ---- Missing package data uses unknown ----
is(main::package_page_url({}), '', 'missing owner has no page');
is(main::detail_labels_text({}), 'none', 'empty labels');
is(main::detail_categories_text({ categories => [] }), 'No category', 'empty categories');

# ---- Return position ----
$state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
load_list(package_data('A-On'), package_data('B-Off'));
main::go_to($state, 'browse');
my $list = $state->{lists}{browse};
my ($at) = grep { $list->{rows}[$_]{package}{full_name} eq 'B-Off' } 0 .. $#{ $list->{rows} };
$list->{selected} = $at;
main::go_to($state, 'details', mod => 'B-Off');
main::go_back($state);
is(main::screen($state)->{name}, 'browse', 'back returns to the list');
is($state->{lists}{browse}{selected}, $at, '...at the same position');

done_testing();
