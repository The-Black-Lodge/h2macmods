# The mods that local mods need (issue #122): the thunderstore.toml reading, the scan of the Include folders, the
# needed mods, the install plan, and the question. No game, Steam, or internet.
use strict;
use warnings;
use Test::More;
use Time::HiRes ();
use SafeTest qw(setup load_app make_command make_mod package_data write_file make_folder);

my $root  = setup();
my $where = { root => "$root/mods", data_root => "$root/home/data" };
my ($mods, $data) = @$where{qw(root data_root)};
my $home = "$root/home";
load_app(pgrep => make_command('pgrep', 'exit(-e "$ENV{HOME}/game-open" ? 0 : 1);'));
main::private_folder($data);

sub toml {
    my ($mod, %needs) = @_;
    my ($namespace, $name) = split /-/, $mod;
    return join "\n", '[config]', 'schemaVersion = "0.0.1"', '', '[package]', qq{namespace = "$namespace"}, qq{name = "$name"},
        'versionNumber = "1.0.0"', '', '[package.dependencies]', (map { qq{$_ = "$needs{$_}"} } sort keys %needs), '',
        '[[build.copy]]', 'source = "./src"', 'target = "./plugins"', '';
}

# ---- Reading thunderstore.toml ----

my $text = <<'TOML';
# A comment
[config]
schemaVersion = "0.0.1"
name = "Not-This"

[package]  # the package
namespace = "Jowday"
name = 'Perfectoinist'   # a literal string
versionNumber = "0.2.3"
description = """
[package.dependencies]
Fake-Mod = "9.9.9"
"""
websiteUrl = "https://example.com/#not-a-comment"

[ package . dependencies ]
SGG_Modding-ENVY = "1.0.0"  # a comment after the value
"Jowday-BoonBuddy" = "0.6.9"
# Old-Mod = "1.0.0"
Not a key line
Bad-Version = 1.0
Three-Part-Name = "1.0.0"

[build]
Other-Mod = "1.0.0"

[[build.copy]]
source = "./src"
TOML
is_deeply(main::read_package_toml($text), {
    mod => 'Jowday-Perfectoinist', version => '0.2.3',
    needs => { 'SGG_Modding-ENVY' => '1.0.0', 'Jowday-BoonBuddy' => '0.6.9' },
}, 'thunderstore.toml: the app reads the package and its dependencies, and skips comments, other tables, and long strings');
is(main::read_package_toml("[package]\nname = \"A\"\n"), undef, '...and a file with no namespace gives no project');
is(main::read_package_toml(qq{[package]\nnamespace = "A\\u0042"\nname = "C"\n})->{mod}, 'AB-C', '...and it reads escapes in a string');
is_deeply(main::read_package_toml(qq{[package]\nnamespace = "A"\nname = "B"\n})->{needs}, {}, '...and a file with no dependencies needs no mods');

# ---- The scan ----

my $dev = "$home/dev";
write_file("$dev/One/thunderstore.toml", toml('A-One', 'X-Need' => '1.0.0', 'A-Two' => '1.0.0'));
write_file("$dev/One/inner/thunderstore.toml", toml('A-Inner', 'X-Inner' => '1.0.0'));
write_file("$dev/group/Two/thunderstore.toml", toml('A-Two', 'X-Need' => '2.0.0', 'Hell2Modding-Hell2Modding' => '1.0.0'));
write_file("$dev/group/Copy/thunderstore.toml", toml('A-Two', 'X-Copy' => '1.0.0'));
write_file("$dev/old/Old/thunderstore.toml", toml('A-Old', 'X-Old' => '1.0.0'));
write_file("$dev/bad/thunderstore.toml", "[package]\nname = \"B\"\n");
write_file("$home/elsewhere/Far/thunderstore.toml", toml('A-Far', 'X-Far' => '1.0.0'));
symlink "$home/elsewhere/Far", "$dev/linked" or die $!;
make_folder("$dev/toml-link");
symlink "$home/elsewhere/Far/thunderstore.toml", "$dev/toml-link/thunderstore.toml" or die $!;
symlink "$home/elsewhere", "$home/link-to-elsewhere" or die $!;

my @projects = main::scan_dev_projects(['~/dev', '~/link-to-elsewhere', '~/missing', 'relative/path'], ['~/dev/x/../old']);
is_deeply([map { $_->{mod} } @projects], ['A-One', 'A-Two'],
    'the scan finds the projects in the folder and its subfolders, with the loader rules');
is((grep { $_->{mod} eq 'A-Two' } @projects)[0]{folder}, "$dev/group/Copy", '...and the first project with a mod ID wins, in name order');
is((grep { $_->{mod} eq 'A-One' } @projects)[0]{folder}, "$dev/One", '...and ~ is the home folder');
# A-Inner is in a project. A-Old is in an Exclude folder. A-Far is behind links. bad has no namespace.
is_deeply([map { $_->{mod} } main::scan_dev_projects(['~/dev/old/Old'], ['~/dev/old'])], [], 'an Include folder in an Exclude folder is skipped');
is_deeply([map { $_->{mod} } main::scan_dev_projects(['~/dev/old/Old/'], [])], ['A-Old'], 'a project folder can be an Include folder');
is_deeply([map { $_->{mod} } main::scan_dev_projects(["$home/elsewhere"], ['/'])], [], 'an Exclude folder of / skips all');

# ---- The needed mods ----

my $needs = main::dev_project_needs([
    { mod => 'A-One', folder => "$dev/One", needs => { 'X-Need' => '1.0.0', 'A-Two' => '1.0.0' } },
    { mod => 'A-Two', folder => "$dev/group/Two", needs => { 'X-Need' => '2.0.0', 'X-Two' => '1.0.0', 'Hell2Modding-Hell2Modding' => '1.0.0' } },
]);
is_deeply($needs, { 'X-Need' => '2.0.0', 'X-Two' => '1.0.0' },
    'the needed mods do not include a local mod or Hell2Modding, and each has the newest version that a project asks for');
is_deeply(main::dev_project_needs([
    { mod => 'A-One', folder => "$dev/One", needs => { 'X-One' => '1.0.0', 'A-Two' => '1.0.0' } },
    { mod => 'A-Two', folder => "$dev/group/Two", needs => { 'X-Two' => '1.0.0' } },
], '~/dev/One'), { 'X-One' => '1.0.0' }, '...and with a folder, only the projects in that folder count');
is_deeply(main::dev_project_needs([{ mod => 'A-One', folder => "$dev/One", needs => { 'X-One' => '1.0.0' } }], '~/dev/On'), {},
    '...and a folder with the same start is a different folder');

# ---- The install plan ----

sub pkg {
    my ($name, %extra) = @_;
    my $deps = delete $extra{deps} || [];
    my $p = package_data($name, %extra);
    $p->{versions}[0]{dependencies} = $deps;
    $p->{versions}[0]{file_size} = 1000;
    return $p;
}
my @packages = (
    pkg('X-New', deps => ['X-Base-1.0.0']), pkg('X-Base'), pkg('X-Old', version => '2.0.0'), pkg('X-Off'), pkg('X-Ready'),
);
make_mod($mods, 'X-Old');
make_mod($mods, 'X-Ready');
make_mod("$mods/disabled", 'X-Off');
my %records = map { $_ => { version => '1.0.0', confirmed => 1 } } qw(X-Old X-Ready X-Off);
my $plan = main::plan_install_mods(
    needs => { 'X-New' => '1.0.0', 'X-Old' => '2.0.0', 'X-Off' => '1.0.0', 'X-Ready' => '1.0.0', 'Z-Gone' => '1.0.0',
        'Hell2Modding-Hell2Modding' => '1.0.0' },
    packages => \@packages, mods => main::inspect_mods($mods), records => \%records,
);
is_deeply([map { "$_->{mod} $_->{action}" } @{ $plan->{steps} }], ['X-Base install', 'X-New install', 'X-Off enable', 'X-Old update'],
    'the plan installs the missing mods and what they need, enables a disabled mod, and updates an old mod');
is_deeply($plan->{missing}, ['Z-Gone'], '...and lists a mod that is not on Thunderstore');
is_deeply($plan->{chosen}, [qw(X-New X-Off X-Old)], '...and the mods that the local mods need are chosen, not what they need');
is_deeply($plan->{ask_enable}, ['X-Off'], '...and it says that a disabled mod will be enabled');
ok($plan->{needs_loader}, '...and it knows that the local mods need Hell2Pomegranate');
$plan = main::plan_install_mods(needs => { 'X-Ready' => '1.0.0', 'X-Gone' => '1.0.0' }, packages => [], mods => main::inspect_mods($mods), records => \%records);
is_deeply([$plan->{steps}, $plan->{missing}], [[], ['X-Gone']], 'without the list, an installed mod is not missing, and an other mod is');

# ---- The question ----

my $state = main::new_state(%$where, cache_root => "$home/cache");
$state->{all} = main::prepare_rows(\@packages);
$state->{libraries} = { state => 'installed' };
main::check_mods($state);
sub finish {
    my $end = Time::HiRes::time() + 15;
    while (@{ $state->{tasks} } && Time::HiRes::time() < $end) { main::check_tasks($state->{tasks}); Time::HiRes::sleep(0.01) }
}
sub question { my $dialog = $state->{dialog} or return ''; return join "\n", $dialog->{title}, @{ $dialog->{text} } }
sub ids { return map { $_->{id} } main::dialog_buttons($state->{dialog}) }
sub press { my ($id) = @_; $state->{deliberate} = 1; main::use_dialog_button($state, $id) }
sub type { my ($text) = @_; main::handle_field($state, $_) for split //, $text; main::handle_field($state, "\r") }
my @installs;
{
    no warnings qw(redefine once);
    *main::run_install_mod = sub { push @installs, $_[1] };
}

write_file("$home/local/Mine/thunderstore.toml", toml('Me-Mine', 'X-New' => '1.0.0', 'X-Ready' => '1.0.0', 'Me-Lib' => '1.0.0'));
write_file("$home/local/Lib/thunderstore.toml", toml('Me-Lib', 'X-Ready' => '1.0.0'));
main::set_dev_mode($mods, 0);
main::set_dev_folders($mods, 'IncludePaths', '~/local');
main::refresh_profile($state);
main::open_profiles($state);
press('dev');
finish();
is($state->{dialog}{title}, 'Install the needed mods', 'when dev mode turns on, the app offers the mods that the local mods need');
like(question(), qr/Your local mods need these mods\..*\n- X-Base: install 1\.0\.0\n- X-New: install 1\.0\.0\n/s,
    '...with each step, and without installed mods or local mods');
is_deeply([ids()], [qw(cancel install)], '...with Not now and Install');
is((main::dialog_buttons($state->{dialog}))[0]{label}, 'Not now', '...and the first is Not now');
is($state->{dialog}{choice}, 'install', '...and Install is selected');
$state->{dialog}{choice} = 'cancel';
main::handle_dialog($state, 'enter', 20);
like(question(), qr/Dev mode: on/, 'Not now goes back to the question before it');
is(scalar @installs, 0, '...and installs nothing');

main::set_dev_mode($mods, 0);
main::open_profiles($state);
press('dev');
finish();
press('install');
is(scalar @installs, 1, 'Install installs the mods');
is_deeply([map { $_->{mod} } @{ $installs[0]{steps} }], [qw(X-Base X-New)], '...in the plan');

# Adding a folder offers only the mods that the local mods in that folder need.
write_file("$home/more/Other/thunderstore.toml", toml('Me-Other', 'X-Old' => '2.0.0', 'Z-Gone' => '1.0.0'));
$state->{dialog} = undef;
main::open_dev_folders($state, 'IncludePaths');
press('add');
type('~/more');
finish();
like(question(), qr/- X-Old: update 2\.0\.0\n/, 'an added Include folder offers the mods that its local mods need');
unlike(question(), qr/X-New/, '...and not the mods that the other local mods need');
like(question(), qr/they are not on Thunderstore:\n- Z-Gone/, '...and it names a mod that is not on Thunderstore');
$state->{dialog}{choice} = 'cancel';
main::handle_dialog($state, 'enter', 20);
is($state->{dialog}{title}, 'Include folders', '...and Not now goes back to the list');

# When nothing can be installed, the app only says why.
write_file("$home/gone/Gone/thunderstore.toml", toml('Me-Gone', 'Z-Gone' => '1.0.0', 'X-Ready' => '1.0.0'));
$state->{all} = [];
main::open_dev_folders($state, 'IncludePaths');
press('add');
type('~/gone');
finish();
like(question(), qr/\AInstall the needed mods\nThe Thunderstore list is not loaded\. Your local mods need these mods:\n- Z-Gone\z/,
    'without the list, the app gives the names of the mods that are not installed');
is_deeply([ids()], ['cancel'], '...with OK only');
$state->{all} = main::prepare_rows(\@packages);
main::set_dev_folders($mods, 'IncludePaths', '~/local');
main::open_dev_folders($state, 'IncludePaths');
press('add');
type('~/gone');
finish();
like(question(), qr/\AInstall the needed mods\nYour local mods need these mods, but they are not on Thunderstore:\n- Z-Gone\z/,
    '...and with the list, it names the mods that are not on it') or diag question();

# When nothing is missing, no question shows.
main::set_dev_folders($mods, 'IncludePaths');
main::open_dev_folders($state, 'IncludePaths');
press('add');
type('~/local/Lib');
finish();
is($state->{dialog}{title}, 'Include folders', 'when the local mods need no other mods, the list stays with no question');

done_testing();
