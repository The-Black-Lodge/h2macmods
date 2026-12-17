# Mod profiles: the list, names, switches, recovery, and the questions. No game, Steam, or internet.
use strict;
use warnings;
use Test::More;
use POSIX ();
use Time::HiRes ();
use SafeTest qw(setup load_app make_command make_folder make_mod read_file write_file tree special_names);

my $root  = setup();
my $where = { root => "$root/mods", data_root => "$root/home/data" };
my ($mods, $data) = @$where{qw(root data_root)};
load_app(
    pgrep => make_command('pgrep', 'exit(-e "$ENV{HOME}/game-open" ? 0 : 1);'),
    df    => make_command('df', 'print "Disk 1 2 3 4 5\nx 1000 10 100000000 5% /\n";'),
    open  => make_command('open', 'exit 0;'),
);
sub game { my ($open) = @_; $open ? write_file("$root/home/game-open", '') : unlink "$root/home/game-open" }
main::private_folder($data);

my $state = main::new_state(%$where, cache_root => "$root/home/cache");
sub finish {
    my $end = Time::HiRes::time() + 15;
    while (@{ $state->{tasks} } && Time::HiRes::time() < $end) { main::check_tasks($state->{tasks}); Time::HiRes::sleep(0.01) }
}
sub files { my $tree = tree($mods); return { map { $_ => $tree->{$_} } grep { !m{/\z} } keys %$tree } }
sub status { return main::profile_status($data, $mods) }
sub current { return status()->{current} // 'none' }
sub records { return main::open_safe_records($data) }
sub error_of { my ($code) = @_; return eval { $code->(); 1 } ? 'no error' : $@ }
sub store { return main::profiles_folder($data, $mods, 1) }
# The same as the change queue: the plan gives the profile store.
sub switch_to {
    my ($id) = @_;
    my $plan = main::plan_profile_switch($where, $id);
    my %options = main::profile_switch_options($where, $plan);
    my $run_where = { %$where, %{ delete $options{where} } };
    return main::run_change($run_where, %options);
}
sub question { my $dialog = $state->{dialog} or return ''; return join "\n", $dialog->{title}, @{ $dialog->{text} } }
sub ids { return map { $_->{id} } main::dialog_buttons($state->{dialog}) }
sub press { my ($id) = @_; $state->{deliberate} = 1; main::use_dialog_button($state, $id) }

# ---- The default profile ----
is(current(), '1', 'with no profiles record, one profile is in use');
is(main::profile_name(status()), 'default', '...and its name is default');
ok(!-e "$data/profiles.json", '...and nothing is saved yet');
ok(!-e "$data/profiles", '...and no profile folder is made only to look');
main::check_mods($state);
is(main::profile_label($state), 'Profile: default', 'Home shows the profile in use');
my ($first) = map { s/\e\[[\d;]*m//gr } main::render_landing($state, 100, 30);
like($first, qr/\AProfile: default /, '...at the top left');
my ($narrow) = map { s/\e\[[\d;]*m//gr } main::render_landing($state, 12, 30);
like($narrow, qr/\AProfile: d/, '...also in a narrow window');

# ---- Names ----
my $profiles = main::load_profiles($data);
like(error_of(sub { main::check_profile_name($profiles, '   ') }), qr/Type a name/, 'a name cannot be empty');
like(error_of(sub { main::check_profile_name($profiles, "a\tb") }), qr/not permitted/, '...or have control characters');
like(error_of(sub { main::check_profile_name($profiles, "a\x{200B}b") }), qr/not permitted/, '...or characters that do not show');
like(error_of(sub { main::check_profile_name($profiles, 'x' x 33) }), qr/maximum is 32/, '...or be too long');
is(main::check_profile_name($profiles, 'x' x 32), 'x' x 32, '...but 32 characters is permitted');
like(error_of(sub { main::check_profile_name($profiles, 'DEFAULT') }), qr/already there/, 'names are unique, with no difference for case');
is(main::check_profile_name($profiles, '  Speedrun  '), 'Speedrun', 'spaces at the ends are removed');
is(main::check_profile_name($profiles, "Cafe\x{301}"), "Caf\x{E9}", 'a name is saved in one Unicode form');
for my $name (grep { length($_) <= 32 } special_names()) {
    utf8::decode(my $text = $name);
    next if !length $text || $text =~ /[\p{Cc}\p{Cf}]/ || $text =~ /\A\s|\s\z/;
    is(main::check_profile_name($profiles, $text), Unicode::Normalize::NFC($text), "a special name is permitted: $name");
}

# ---- New profiles ----
is(main::create_profile($data, $mods, 'Second'), '2', 'a new profile gets the next ID');
is(current(), '1', '...and it is not in use');
ok(-f store() . '/2/records.json', '...and it has its own records');
is((stat store())[2] & 0777, 0700, 'the profile folder is private');
is((stat store() . '/2')[2] & 0777, 0700, '...and so is the folder of each profile');
is_deeply(main::read_profile_records(store() . '/2/records.json'), {}, '...and a new profile has no mods');
like(error_of(sub { main::create_profile($data, $mods, 'second') }), qr/already there/, 'a second profile with the same name is refused');
is_deeply(main::load_profiles($data)->{order}, ['1', '2'], '...and the list does not change');

# ---- Switch profiles ----
make_mod($mods, 'A-One');
make_mod("$mods/disabled", 'B-Off');
write_file("$mods/config/A-One.cfg", 'one settings');
main::check_mods($state);
my $default_files = files();
ok(records()->{'A-One'} && records()->{'B-Off'}, 'the default profile has mod records');

game(1);
like(error_of(sub { main::plan_profile_switch($where, '2') }), qr/Close it|Hades II is open/i, 'a switch is refused while the game is open');
main::refresh_profile($state);
main::switch_profile($state, '2');
like(question(), qr/Hades II is open/i, '...and selecting the profile shows the reason');
ok(!@{ $state->{change_queue} } && !$state->{changing}, '...and starts no change');
$state->{dialog} = undef;
game(0);
like(error_of(sub { main::plan_profile_switch($where, '1') }), qr/already in use/, 'the profile in use cannot be used again');
like(error_of(sub { main::plan_profile_switch($where, '9') }), qr/not there/, 'a profile that is not there cannot be used');
my $plan = main::plan_profile_switch($where, '2');
is_deeply($plan->{out_parts}, [qw(plugins plugins_data config disabled)], 'the plan moves each folder of the profile in use');
is_deeply(files(), $default_files, '...and a plan changes nothing');

my $switched = switch_to('2');
is($switched->{status}, 'complete', 'a switch is complete');
is_deeply($switched->{kept}, [], '...and nothing is kept in staging');
is(current(), '2', '...and the new profile is in use');
is_deeply(files(), {}, '...and its mod folder is empty');
is_deeply(records(), {}, '...and it has no mod records');
my $kept = store() . '/1';
is(read_file("$kept/config/A-One.cfg"), 'one settings', 'the old profile keeps its config files');
ok(-f "$kept/plugins/A-One/main.lua" && -f "$kept/disabled/plugins/B-Off/main.lua", '...and its enabled and disabled mods');
ok(main::read_profile_records("$kept/records.json")->{'A-One'}, '...and its mod records');
ok(!-e store() . '/2/records.json', 'the profile in use has no records in the store');
ok(!-e "$data/staging" || !glob("$data/staging/*"), 'nothing is left in staging');
main::check_mods($state);
is(main::profile_label($state), 'Profile: Second', 'Home shows the new profile');

make_mod($mods, 'C-Two');
write_file("$mods/config/C-Two.cfg", 'two settings');
main::check_mods($state);
my $second_files = files();
ok(records()->{'C-Two'}, 'the second profile has its own mod records');

is(switch_to('1')->{status}, 'complete', 'a switch back is complete');
is(current(), '1', '...and the first profile is in use again');
is_deeply(files(), $default_files, '...with every file as it was');
is_deeply([sort keys %{ records() }], ['A-One', 'B-Off'], '...and its mod records');
is(read_file(store() . '/2/config/C-Two.cfg'), 'two settings', 'the second profile keeps its own files');

# ---- A switch that fails is undone ----
{
    my $plan = main::plan_profile_switch($where, '2');
    my %options = main::profile_switch_options($where, $plan);
    my $run_where = { %$where, %{ delete $options{where} } };
    $options{verify} = sub { die "A test failure.\n" };
    my $result = main::run_change($run_where, %options);
    is($result->{status}, 'undone', 'a switch that fails its check is undone');
    is_deeply($result->{kept}, [], '...and the app removes its temporary records file');
}
is(current(), '1', '...and the same profile is in use');
is_deeply(files(), $default_files, '...with every file as it was');
is_deeply([sort keys %{ records() }], ['A-One', 'B-Off'], '...and the same mod records');
ok(-f store() . '/2/records.json' && -f store() . '/2/plugins/C-Two/main.lua', '...and the other profile is as it was');

# ---- A switch that stops is undone when the app starts again ----
# Steps: four folders out, the saved records, three folders in, then the old records.
for my $steps (1, 5, 8) {
    my $pid = fork;
    die "Cannot fork: $!\n" unless defined $pid;
    if (!$pid) {
        no warnings qw(redefine once);
        my $real = \&main::do_step;
        my $count = 0;
        local *main::do_step = sub { $real->(@_); POSIX::_exit(9) if ++$count == $steps };
        eval { switch_to('2') };
        POSIX::_exit(1);
    }
    waitpid $pid, 0;
    is($? >> 8, 9, "the switch stopped after step $steps");
    is(current(), 'none', '...and until it is undone, Home does not show a profile') if $steps == 5;
    my $result = main::recover_change({ %$where, profile_root => store() });
    is($result->{status}, 'undone', '...and the next start undoes it');
    is(current(), '1', '...and the same profile is in use');
    is_deeply(files(), $default_files, '...with every file as it was');
    is_deeply([sort keys %{ records() }], ['A-One', 'B-Off'], '...and the same mod records');
}

# ---- Things in the way ----
make_folder(store() . '/1/plugins');
like(error_of(sub { main::plan_profile_switch($where, '2') }), qr/in the way/, 'a switch stops if something is in the way');
rmdir store() . '/1/plugins';
write_file(store() . '/2/notes.txt', 'mine');
like(error_of(sub { main::plan_profile_switch($where, '2') }), qr/did not put there/, '...or if a profile folder has an unknown item');
unlink store() . '/2/notes.txt';
rename "$mods/config", "$root/config-real" or die $!;
symlink "$root/config-real", "$mods/config" or die $!;
like(error_of(sub { main::plan_profile_switch($where, '2') }), qr/it is a link/, '...or if a mod folder is a link');
unlink "$mods/config";
rename "$root/config-real", "$mods/config" or die $!;
ok(eval { main::plan_profile_switch($where, '2') }, 'with the problems gone, the switch is possible');

# ---- Rename, dev mode, and removal ----
is(main::rename_profile($data, '2', ' Practice '), 'Practice', 'a profile can be renamed');
like(error_of(sub { main::rename_profile($data, '2', 'Default') }), qr/already there/, '...but not to the name of a different profile');
is(main::rename_profile($data, '1', 'Main'), 'Main', 'the profile in use can be renamed');
my $general = "$mods/config/Hell2Pomegranate-General.cfg";
is(main::dev_mode_status($mods), 0, 'with no Hell2Pomegranate config file, dev mode is off');
game(1);
like(error_of(sub { main::set_dev_mode($mods, 1) }), qr/Close Hades II/, 'dev mode cannot change while the game is open');
game(0);
is(main::set_dev_mode($mods, 1), 1, 'dev mode can be turned on');
like(read_file($general), qr/\A\[Developer\]\n.*^# Default value: false\nEnabled = true\n/ms, '...as Enabled in the [Developer] section of the Hell2Pomegranate config');
is(main::dev_mode_status($mods), 1, '...and it is read again');
is(main::set_dev_mode($mods, 0), 0, '...and turned off');
like(read_file($general), qr/^Enabled = false\n/m, '...in the same line');
write_file($general, "[Logging]\nConsole Enabled = true\n");
main::set_dev_mode($mods, 1);
my $dev_mode_text = join "\n", '[Developer]', '',
    '## Set to true to load mods in development from your own folders.',
    '## The loader searches the folders in IncludePaths for mod projects.',
    '## A change to this setting starts when the game starts again.',
    '## h2macmods reads and changes this setting.',
    '# Setting type: Boolean', '# Default value: false', 'Enabled = true', '',
    '## The folders that the search skips, with their subfolders.',
    '## Use the same format as IncludePaths.',
    '## Example: ~/repos/old-mods',
    '# Setting type: string', '# Default value: ', 'ExcludePaths = ', '',
    '## The folders to search for mod projects. A mod project is a folder with a thunderstore.toml file.',
    "## The search includes all subfolders. Separate the paths with ';'.",
    '## Each path must be absolute or start with ~ (your home folder). The loader skips other paths.',
    '## Example: ~/repos;~/mods',
    '# Setting type: string', '# Default value: ', 'IncludePaths = ', '';
is(read_file($general), "[Logging]\nConsole Enabled = true\n\n$dev_mode_text",
    'other settings in the file do not change, and the app adds the dev mode path settings with their comments');
is((stat $general)[2] & 0777, 0644, '...and the file keeps its permissions');
is_deeply([ map { $_->{key} } grep { $_->{section} eq 'Developer' } @{ main::read_mod_config($mods, 'Hell2Pomegranate-General')->{settings} } ],
    [qw(Enabled ExcludePaths IncludePaths)], '...and it reads all three settings again, in the order that the loader writes them');
is(switch_to('2')->{status}, 'complete', 'the config file moves with its profile');
is(main::dev_mode_status($mods), 0, '...so each profile has its own dev mode');
is(switch_to('1')->{status}, 'complete', 'a switch back');
is(main::dev_mode_status($mods), 1, '...uses the dev mode of that profile again');
main::set_dev_mode($mods, 0);
write_file($general, "[Developer]\nIncludePaths = ~/repos\n\n[Logging]\nConsole Enabled = true\n");
main::set_dev_mode($mods, 1);
my $kept_paths = read_file($general);
like($kept_paths, qr/\A\[Developer\]\nIncludePaths = ~\/repos\n\n## Set to true/, 'a path setting that is there keeps its value');
is(() = $kept_paths =~ /^IncludePaths =/mg, 1, '...and the app does not add it again');
like($kept_paths, qr/^ExcludePaths = \n/m, '...but it adds the path setting that is not there');
like($kept_paths, qr/^Enabled = true\n.*^ExcludePaths = \n\n\[Logging\]\nConsole Enabled = true\n\z/ms, '...and Enabled, in the [Developer] section');

# ---- The 0.2.0 dev mode settings ----
my $old_settings = join "\n", '[General]', '', '## Old comment', '# Setting type: Boolean', 'DevMode = true', '',
    '## Old comment', 'AutoImportLocalModsFromPaths = ~/repos;/Volumes/mods', '',
    'AutoImportLocalModsExcludePaths = ~/repos/old', '', 'Other = kept', '';
write_file($general, $old_settings);
is(main::dev_mode_status($mods), 1, 'the app reads the 0.2.0 DevMode setting when Enabled is not there');
is_deeply([main::dev_folders($mods, 'IncludePaths')], ['~/repos', '/Volumes/mods'], '...and the 0.2.0 folder lists');
is_deeply([main::dev_folders($mods, 'ExcludePaths')], ['~/repos/old'], '...both of them');
is(read_file($general), $old_settings, '...and reading changes nothing');
main::set_dev_mode($mods, 0);
my $moved = read_file($general);
unlike($moved, qr/DevMode|AutoImportLocalMods|Old comment/, 'a save removes the old settings and their comments');
like($moved, qr/\A\[General\]\n\nOther = kept\n\n\[Developer\]\n/, '...keeps the other settings');
like($moved, qr/^Enabled = false\n/m, '...saves the new value');
like($moved, qr/^IncludePaths = ~\/repos;\/Volumes\/mods\n/m, '...and moves the old values to the new settings');
like($moved, qr/^ExcludePaths = ~\/repos\/old\n/m, '...all of them');
write_file($general, "[Developer]\nEnabled = false\n\n[General]\nDevMode = true\n");
is(main::dev_mode_status($mods), 0, 'when both are there, the [Developer] setting is used');
main::set_dev_mode($mods, 0);
unlike(read_file($general), qr/DevMode/, '...and a save removes the old setting');

# ---- The folder lists ----
write_file($general, "[Developer]\nEnabled = true\nIncludePaths =  ~/a ; ;/b;\n");
is_deeply([main::dev_folders($mods, 'IncludePaths')], ['~/a', '/b'], 'a folder list skips empty paths and spaces, as the loader does');
is_deeply([main::dev_folders($mods, 'ExcludePaths')], [], 'a list that is not there is empty');
is_deeply([main::set_dev_folders($mods, 'ExcludePaths', '~/a/old', '/b/old')], ['~/a/old', '/b/old'], 'a folder list can be saved');
like(read_file($general), qr/^ExcludePaths = ~\/a\/old;\/b\/old\n/m, '...with a semicolon between the folders');
like(read_file($general), qr/^IncludePaths =  ~\/a ; ;\/b;\n/m, '...and the other list does not change');
for my $bad (['', qr/Type a folder/], ['repos', qr/must start with/], ['~user/x', qr/must start with/], ['/a;/b', qr/';'/],
    ["/a\tb", qr/line breaks/]) {
    my ($folder, $why) = @$bad;
    like(error_of(sub { main::set_dev_folders($mods, 'IncludePaths', $folder) }), $why, "the folder '$folder' cannot be saved");
}
like(error_of(sub { main::set_dev_folders($mods, 'IncludePaths', '~/a', '~/a') }), qr/already in the list/, 'a folder cannot be in the list two times');
ok(main::set_dev_folders($mods, 'IncludePaths', '~'), 'the home folder can be in the list');
game(1);
like(error_of(sub { main::set_dev_folders($mods, 'IncludePaths', '/c') }), qr/Close Hades II/, 'a folder list cannot change while the game is open');
game(0);
unlink $general;
like(error_of(sub { main::remove_profile($data, $mods, '1') }), qr/profile in use/, 'the profile in use cannot be removed');
my $before = files();
my $removed = main::remove_profile($data, $mods, '2');
like($removed, qr{/removed-2-[0-9-]+\z}, 'a removed profile keeps its folder under a new name');
is(read_file("$removed/config/C-Two.cfg"), 'two settings', '...and no file is deleted');
is_deeply(main::load_profiles($data)->{order}, ['1'], '...and it is not in the list');
is_deeply(files(), $before, '...and the profile in use does not change');
like(error_of(sub { main::remove_profile($data, $mods, '1') }), qr/profile in use|last profile/, 'the last profile cannot be removed');
is(main::create_profile($data, $mods, 'Third'), '3', 'a new profile never uses the ID of a removed one');

# ---- Damaged data ----
my %good = map { $_ => read_file("$data/$_") } 'profiles.json', 'profiles.json.backup';
write_file("$data/profiles.json", '{}');
is(current(), '1', 'if the profiles record is damaged, the backup copy is used');
write_file("$data/profiles.json.backup", '{}');
like(error_of(sub { status() }), qr/damaged/, 'if both copies are damaged, it is found');
main::check_mods($state);
is(main::profile_label($state), 'Profile: needs attention', '...and Home says so');
write_file("$data/$_", $good{$_}) for keys %good;
is(current(), '1', 'good copies can be used again');

# ---- The questions ----
main::check_mods($state);
my ($profiles_button) = grep { $_->{id} eq q{profiles} } main::menu_items($state);
$profiles_button->{run}->();
is($state->{dialog}{title}, 'Profile options', 'Home has Profile options');
like(question(), qr/Profile in use: Main/, '...which shows the profile in use');
like(question(), qr/Dev mode: off\..*Dev mode loads the mods in your project folders/s, '...and the dev mode setting, and what it does');
is_deeply([ids()], [qw(switch new rename remove dev cancel)], '...and these buttons');
is((grep { $_->{id} eq 'dev' } main::dialog_buttons($state->{dialog}))[0]{label}, 'Toggle dev mode for this profile', 'the dev mode button is for the profile in use');

press('dev');
like(question(), qr/Dev mode: on\./, 'the dev mode button turns it on');
is(main::profile_label($state), 'Profile: (DEV) Main', '...and Home shows (DEV) before the name');

# ---- Developer options ----
sub home_ids { return map { $_->{id} } main::menu_items($state) }
sub type { my ($text) = @_; main::handle_field($state, $_) for split //, $text; main::handle_field($state, "\r") }
# Selects Back or Close and pushes Enter, as the user does.
sub back { $state->{dialog}{choice} = 'cancel'; main::handle_dialog($state, 'enter', 20) }
my @home = home_ids();
ok((grep { $_ eq 'developer' } @home), 'with dev mode on, Home has Developer options');
is_deeply([grep { /\A(?:mods|profiles|developer|advanced)\z/ } @home], [qw(mods profiles developer advanced)], '...after Browse mods and Profile options, and before Advanced options');
my ($developer) = grep { $_->{id} eq 'developer' } main::menu_items($state);
is($developer->{text}, 'Developer options', '...with this label');
ok($developer->{run} && !$developer->{error}, '...and it is not gray');
$state->{dialog} = undef;
$developer->{run}->();
is($state->{dialog}{title}, 'Developer options', 'the button opens Developer options');
like(question(), qr/for the profile Main\..*Changes apply on game restart\./s, '...which names the profile and says when a change starts');
is_deeply([ids()], [qw(IncludePaths ExcludePaths source folder cancel)], '...and has the two folder lists, Install a mod from a file or address, then Open mod/log folder');
is((grep { $_->{id} eq 'folder' } main::dialog_buttons($state->{dialog}))[0]{label}, 'Open mod/log folder', '...with the label of the Misc button');
press('folder');
like(question(), qr/\AOpen mod\/log folder\nThe folder is not there/, '...which opens the folder, or says why it cannot');
back();
is($state->{dialog}{title}, 'Developer options', '...and then Developer options is still open');
press('IncludePaths');
is($state->{dialog}{title}, 'Include folders', 'Include folders opens its list');
like(question(), qr/There are no folders in the list/, '...which is empty');
is_deeply([ids()], [qw(add cancel)], '...and has Add a folder and Back');
press('add');
{
    # The box for the folder: the label is in the top border, and the border is light orange while the user types.
    main::handle_field($state, $_) for split //, '~/rep';
    my (undef, undef, @box) = main::render_box($state, 80, 24);
    my ($top) = grep { /\x{250C}\x{2500} Folder \x{2500}/ } @box;
    ok($top, 'Add a folder shows a box with Folder in its top border');
    like($top // '', qr/\e\[38;5;215m/, '...which is light orange while the user types');
    ok((grep { /~\/rep\e\[7m \e\[0m/ } @box), '...with a block after the text');
    {
        local $ENV{NO_COLOR} = 1;
        my (undef, undef, @plain) = main::render_box($state, 80, 24);
        ok(!(grep { /38;5;215/ } @plain) && (grep { /~\/rep\e\[7m \e\[0m/ } @plain), '...and with NO_COLOR, the border has no color but the block stays');
    }
    main::handle_field($state, $_) for split //, '/' . ('x' x 100);
    my (undef, undef, @long) = main::render_box($state, 80, 24);
    ok((grep { /x\e\[7m \e\[0m/ } @long) && !(grep { /~\/rep\/x/ } @long), '...and a long path shows its end');
    my $field = $state->{field};
    $state->{field} = undef;
    my (undef, undef, @idle) = main::render_box($state, 80, 24);
    my ($idle_top) = grep { /Folder/ } @idle;
    unlike($idle_top // '', qr/38;5;215/, 'when the user does not type in it, the border is not orange');
    ok(!(grep { /\e\[7m \e\[0m/ } @idle), '...and there is no block');
    $state->{field} = $field;
    main::handle_field($state, "\x7f") for 1 .. 106;
}
type('repos');
like(question(), qr/must start with/, 'a folder that the loader cannot use shows the reason');
main::cancel_dialog($state);
is($state->{dialog}{title}, 'Include folders', '...and the list shows again');
press('add');
type(' ~/repos ');
is_deeply([main::dev_folders($mods, 'IncludePaths')], ['~/repos'], 'Add a folder saves the folder, without the spaces');
press('add');
type('/Volumes/mods');
is_deeply([ids()], [qw(folder-0 folder-1 add cancel)], '...and each folder has its own line');
is((main::dialog_buttons($state->{dialog}))[1]{label}, '/Volumes/mods', '...that shows the folder');
press('folder-0');
like(question(), qr/Folder: ~\/repos/, 'a folder opens a question about it');
is_deeply([ids()], [qw(change remove cancel)], '...with Change and Remove');
back();
is($state->{dialog}{title}, 'Include folders', '...and Back goes to the list');
is_deeply([ids()], [qw(folder-0 folder-1 add cancel)], '...which shows the folders');
press('folder-0');
press('change');
main::handle_field($state, "\x7f") for 1 .. 5;
type('mods');
is_deeply([main::dev_folders($mods, 'IncludePaths')], ['~/mods', '/Volumes/mods'], 'Change the folder saves the new path in the same place');
press('folder-0');
press('change');
main::handle_field($state, "\x7f") for 1 .. 6;
type('/Volumes/mods');
like(question(), qr/already in the list/, 'a folder that is already in the list shows the reason');
main::cancel_dialog($state);
press('folder-1');
press('remove');
is_deeply([main::dev_folders($mods, 'IncludePaths')], ['~/mods'], 'Remove the folder removes it from the list');
is($state->{dialog}{title}, 'Include folders', '...and the list shows again');
back();
is($state->{dialog}{title}, 'Developer options', 'Back on a list goes to Developer options');
press('ExcludePaths');
main::handle_dialog($state, 'escape', 20);
is($state->{dialog}{title}, 'Developer options', '...and Esc does too');
back();
is($state->{dialog}, undef, 'Close on Developer options closes it');
$developer->{run}->();
press('ExcludePaths');
is($state->{dialog}{title}, 'Exclude folders', 'Exclude folders opens its list');
press('add');
type('~/mods/old');
is_deeply([main::dev_folders($mods, 'ExcludePaths')], ['~/mods/old'], '...which saves to ExcludePaths');
is_deeply([main::dev_folders($mods, 'IncludePaths')], ['~/mods'], '...and not to IncludePaths');
game(1);
press('add');
type('/other');
like(question(), qr/Close Hades II/, 'a folder cannot change while the game is open');
main::cancel_dialog($state);
game(0);
$state->{dialog} = undef;

main::open_profiles($state);
press('dev');
like(question(), qr/Dev mode: off\./, '...and off');
is(main::profile_label($state), 'Profile: Main', '...and Home shows the name only');
{
    my ($off) = grep { $_->{id} eq 'developer' } main::menu_items($state);
    ok($off && !$off->{run}, 'with dev mode off, Developer options is on Home but does nothing');
    like($off->{error} // '', qr/Turn on dev mode in Profile options/, '...and it is gray, with the reason');
}
like(read_file($general), qr/^IncludePaths = ~\/mods\n/m, '...and the folder lists stay');
unlink $general;

press('new');
sub save_button { return (grep { $_->{id} eq 'save' } main::dialog_buttons($state->{dialog}))[0] }
ok(save_button()->{off}, 'with no name, save is gray');
like(question(), qr/Type a name for the profile/, '...and the question says why');
{
    my (undef, undef, @box) = main::render_box($state, 80, 30);
    ok((grep { /Enter: save/ && /\e\[2m/ } @box), '...and it is drawn gray');
    local $ENV{NO_COLOR} = 1;
    (undef, undef, @box) = main::render_box($state, 80, 30);
    ok((grep { /Enter: save \(not available\)/ } @box), '...and without color, its label says not available');
}
main::handle_field($state, $_) for split //, 'main';
like(question(), qr/already there/, 'a name that is used shows the reason while the user types');
ok(save_button()->{off}, '...and save stays gray');
main::handle_field($state, "\r");
ok($state->{field} && $state->{field}{text} eq 'main', '...and Enter does nothing: the typing goes on, with the name');
is($state->{dialog}{title}, 'Make a new profile', '...in the same question');
main::handle_field($state, "\e[B");
$state->{dialog}{choice} = 'save';
$state->{deliberate} = 1;
main::handle_dialog($state, 'enter', 20);
is($state->{dialog}{title}, 'Make a new profile', '...and Enter on the gray save button does nothing');
main::handle_dialog($state, 'up', 20);
main::handle_dialog($state, 'up', 20);
main::handle_field($state, $_) for split //, 'X';
ok(!save_button()->{off}, 'a name that can be used makes save available');
unlike(question(), qr/already there/, '...and the reason goes');
main::cancel_dialog($state) if !$state->{field};
main::handle_field($state, "\e") if $state->{field};
$state->{dialog} = undef;

main::open_profiles($state);
is((grep { $_->{id} eq 'rename' } main::dialog_buttons($state->{dialog}))[0]{label}, 'Rename this profile', 'the profiles question has Rename this profile');
press('rename');
is($state->{dialog}{title}, 'Rename this profile', '...which opens the name box immediately');
is($state->{dialog}{input}{text}, 'Main', '...with the name of the profile in use');
main::handle_field($state, "\x7f") for 1 .. 4;
main::handle_field($state, $_) for split //, 'Home';
main::handle_field($state, "\r");
is(main::profile_name(status(), status()->{current}), 'Home', '...and Enter renames the profile in use');
is($state->{dialog}{title}, 'Profile options', '...and the profiles question shows again');
press('rename');
main::handle_field($state, "\x7f") for 1 .. 4;
main::handle_field($state, $_) for split //, 'Main';
main::handle_field($state, "\r");
is(main::profile_name(status(), status()->{current}), 'Main', '...and it can be renamed again');
$state->{dialog} = undef;

main::open_profiles($state);
press('new');
like($state->{field}{prompt}, qr/name of the profile/, 'a new profile asks for a name');
main::handle_field($state, $_) for split //, 'Co-op';
main::handle_field($state, "\r");
is(main::profile_name(status(), '4'), 'Co-op', '...and makes the profile');
ok(!$state->{dialog}, '...then closes the question');
like(join('', map { s/\e\[[\d;]*m//gr } main::render_footer($state, 100)), qr/Switching profile to Co-op/, '...and switches to it immediately');
ok(!grep({ $_->{id} eq 'change' } main::menu_items($state)), '...and Home does not show the switch a second time');
finish();
is(current(), '4', '...then uses the new profile');
is(main::profile_label($state), 'Profile: Co-op', '...and Home shows it');
is_deeply(files(), {}, '...with its own empty mod folder');

main::open_profiles($state);
press('switch');
is_deeply([ids()], [qw(profile-1 profile-3 cancel)], 'the switch question lists the other profiles');
press('profile-1');
ok(!$state->{dialog}, 'selecting a profile closes the question, with no other question');
like(join('', map { s/\e\[[\d;]*m//gr } main::render_footer($state, 100)), qr/Switching profile to Main/, '...and the key line shows the switch');
finish();
is(current(), '1', '...then uses the profile');
is(main::profile_label($state), 'Profile: Main', '...and Home shows it');
is_deeply(files(), $default_files, '...with its own files');

main::open_profiles($state);
press('remove');
is_deeply([ids()], [qw(profile-3 profile-4 cancel)], 'the remove question lists only profiles that are not in use');
press('profile-3');
like(question(), qr/Remove the profile Third\?.*does not delete them/s, '...and says that no file is deleted');
press('confirm');
like(question(), qr/The files of Third are in /, '...then shows where the files are');
is_deeply(main::load_profiles($data)->{order}, ['1', '4'], '...and the list does not have it');

# A new profile can have dev mode on from the start.
main::open_profiles($state);
press('new');
main::handle_field($state, "\e");
is($state->{dialog}{title}, 'Profile options', 'Esc in the name box goes back to the profiles question');
press('new');
is_deeply([ids()], [qw(dev save cancel)], 'a new profile has a Dev mode check box, then save and cancel');
is((main::dialog_buttons($state->{dialog}))[0]{label}, '[ ] Dev mode', '...which is not checked');
like(question(), qr/Push Down to go to Dev mode/, '...and the question says how to go to it');
main::handle_field($state, $_) for split //, 'Dev';
main::handle_field($state, "\e[B");
ok(!$state->{field}, 'Down goes from the box to the buttons');
is($state->{dialog}{choice}, 'dev', '...and selects Dev mode');
is($state->{dialog}{input}{text}, 'Dev', '...and the name stays');
main::handle_dialog($state, 'up', 20);
ok($state->{field} && $state->{field}{text} eq 'Dev', 'Up on Dev mode goes back to the box, with the name');
main::handle_field($state, "\e[B");
$state->{deliberate} = 1;
main::handle_dialog($state, 'enter', 20);
is((main::dialog_buttons($state->{dialog}))[0]{label}, '[x] Dev mode', 'Enter on Dev mode checks it');
is($state->{dialog}{choice}, 'dev', '...and Dev mode stays selected');
$state->{deliberate} = 1;
main::handle_dialog($state, 'enter', 20);
is((main::dialog_buttons($state->{dialog}))[0]{label}, '[ ] Dev mode', '...and Enter again clears it');
$state->{deliberate} = 1;
main::handle_dialog($state, 'enter', 20);
press('save');
finish();
is(main::profile_name(status(), current()), 'Dev', 'save makes the profile and switches to it');
is(main::dev_mode_status($mods), 1, '...with dev mode on');
is(main::profile_label($state), 'Profile: (DEV) Dev', '...and Home shows (DEV)');

main::open_profiles($state);
press('new');
main::handle_field($state, $_) for split //, 'Plain';
main::handle_field($state, "\r");
finish();
is(main::profile_name(status(), current()), 'Plain', 'Enter in the box makes the profile');
is(main::dev_mode_status($mods), 0, '...with dev mode off if it is not checked');

# The mouse works in the question while the user types.
sub click_at { my ($x, $y) = @_; $state->{deliberate} = 1; main::handle_mouse($state, { kind => 'click', x => $x, y => $y }, 80, 30) }
sub click_button {
    my ($id) = @_;
    main::render_box($state, 80, 30);
    my $at = $state->{dialog}{button_at};
    my ($row, $from) = @{ $at->{spans}{$id} };
    click_at($at->{x} + $from + 2, $at->{y1} + ($row - ($at->{first} || 0)) * $at->{per_row} + 1);
}
main::open_profiles($state);
press('new');
main::handle_field($state, $_) for split //, 'Mouse';
click_button('dev');
is((main::dialog_buttons($state->{dialog}))[0]{label}, '[x] Dev mode', 'a click on Dev mode checks it while the user types');
ok(!$state->{field}, '...and the typing stops');
is($state->{dialog}{input}{text}, 'Mouse', '...and the name stays');
main::render_box($state, 80, 30);
click_at(40, $state->{dialog}{input_at}{y1} + 1);
ok($state->{field} && $state->{field}{text} eq 'Mouse', 'a click on the box starts the typing again');
click_button('dev');
click_button('dev');
is((main::dialog_buttons($state->{dialog}))[0]{label}, '[x] Dev mode', 'a second click clears it, and a third checks it again');
main::render_box($state, 80, 30);
click_at(40, $state->{dialog}{input_at}{y1} + 1);
click_button('cancel');
is($state->{dialog}{title}, 'Profile options', 'a click on cancel while the user types goes back to the profiles question');
press('new');
main::handle_field($state, $_) for split //, 'Mouse';
click_button('dev');
click_button('save');
finish();
is(main::profile_name(status(), current()), 'Mouse', 'a click on save makes the profile');
is(main::dev_mode_status($mods), 1, '...with dev mode on');
main::open_profiles($state);
press('new');
click_button('save');
ok($state->{field} && $state->{dialog}{title} eq 'Make a new profile', 'a click on the gray save button does nothing');
main::handle_field($state, "\e");
main::open_profiles($state);
press('rename');
main::handle_field($state, $_) for split //, '2';
click_button('save');
is(main::profile_name(status(), current()), 'Mouse2', 'a click on save while the user types does the same as Enter');
$state->{dialog} = undef;

done_testing();
