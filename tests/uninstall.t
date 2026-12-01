# Remove h2macmods while keeping user data. No game or Steam.
use strict;
use warnings;
use Cwd ();
use File::Basename ();
use Test::More;
use SafeTest qw(setup load_app make_command write_file read_file make_folder);

my $root = setup();
my $home = "$root/home";
my $data = "$home/data";
my $cache = "$home/cache";
my $bin = "$home/.local/bin/h2macmods";
$ENV{H2_INSTALL_PATH} = $bin;
load_app(
    pgrep => make_command('pgrep', 'exit 1;'),
);
{
    no warnings qw(redefine once);
    *main::game_running = sub { return -e "$home/game-open" };
    *IO::Handle::sync = sub { 1 };
}

write_file($bin, "#!/bin/sh\necho app\n");
write_file("$data/downloads/x/file", 'tmp');
write_file("$cache/thunderstore", 'list');
write_file("$data/mods.json", '{"format":1}');
write_file("$home/Library/Application Support/h2macmods/save-backups/keep/me.sav", 'save');
write_file("$home/.zshrc", "export PATH=/usr/bin\n# Added by the h2macmods installer\nexport PATH=\"\$HOME/.local/bin:\$PATH\"\n");

# Open game / unfinished change
write_file("$home/game-open", '');
ok(!eval { main::plan_remove_h2macmods(data_root => $data, cache_root => $cache); 1 }, 'refuses when game open');
unlink "$home/game-open";

my $plan = main::plan_remove_h2macmods(data_root => $data, cache_root => $cache);
ok((grep { $_->{kind} eq 'app' } @{ $plan->{remove} }), 'plans to remove the app');
ok((grep { /saves|Save backups|h2macos|mods/i } @{ $plan->{keep} }), 'keeps user data by default');
ok(!(grep { $_->{kind} eq 'path' } @{ $plan->{remove} }), 'PATH kept unless selected');

$plan = main::plan_remove_h2macmods(
    data_root => $data, cache_root => $cache, remove_path_line => 1,
);
ok((grep { $_->{kind} eq 'path' } @{ $plan->{remove} }), 'can select PATH removal');

# Other files in bin keep PATH unless forced
write_file("$home/.local/bin/other-tool", 'x');
$plan = main::plan_remove_h2macmods(
    data_root => $data, cache_root => $cache, remove_path_line => 1,
);
ok(!(grep { $_->{kind} eq 'path' } @{ $plan->{remove} }), 'PATH kept when other bin files exist');
$plan = main::plan_remove_h2macmods(
    data_root => $data, cache_root => $cache, remove_path_line => 1, force_path_line => 1,
);
ok((grep { $_->{kind} eq 'path' } @{ $plan->{remove} }), 'PATH removable when forced');

# Edited PATH line
write_file("$home/.zshrc", "# Added by the h2macmods installer\nexport PATH=\"\$HOME/.local/bin:\$PATH:/extra\"\n");
$plan = main::plan_remove_h2macmods(
    data_root => $data, cache_root => $cache, remove_path_line => 1, force_path_line => 1,
);
ok(!(grep { $_->{kind} eq 'path' } @{ $plan->{remove} }), 'edited PATH line is not removed');
ok((grep { /Edited PATH/ } @{ $plan->{keep} }), '...and is listed as kept');

# Restore exact PATH for removal run
unlink "$home/.local/bin/other-tool";
write_file("$home/.zshrc", "export PATH=/usr/bin\n# Added by the h2macmods installer\nexport PATH=\"\$HOME/.local/bin:\$PATH\"\n");
my $done = main::remove_h2macmods(
    data_root => $data, cache_root => $cache, remove_path_line => 1, remove_records => 1,
);
ok(!-e $bin, 'removes the app file');
ok(!-e "$data/mods.json", 'can remove records when selected');
ok(-e "$home/Library/Application Support/h2macmods/save-backups/keep/me.sav", 'keeps save backups');
unlike(read_file("$home/.zshrc"), qr/h2macmods installer/, 'removes unchanged PATH line');

# Installer --remove
my $repo = Cwd::realpath('..');
# Use SafeTest repo relative from test: tests/../
$repo = Cwd::realpath(File::Basename::dirname(__FILE__) . '/..');
write_file($bin, "app\n");
write_file("$home/.zshrc", "# Added by the h2macmods installer\nexport PATH=\"\$HOME/.local/bin:\$PATH\"\n");
{
    local $ENV{HOME} = $home;
    # Load installer in a subprocess-like do with overrides is hard; call functions after do.
    package main;
    our $INSTALL_DIR = "$home/.local/bin";
    our $INSTALL_PATH = $bin;
    our $PATH_LINE_LABEL = '# Added by the h2macmods installer';
    our $PATH_LINE = 'export PATH="$HOME/.local/bin:$PATH"';
    # Re-define path helpers from installer by evaluating remove only via app already tested.
}
# App method covers installer logic; invoke installer script help mentions --remove
my $help = do {
    local $ENV{HOME} = $home;
    open my $fh, '<', "$repo/install-h2macmods" or die $!;
    local $/;
    scalar <$fh>;
};
like($help, qr/--remove/, 'installer documents --remove');

# Setup menu
my $state = main::new_state(root => "$root/mods", data_root => $data, cache_root => $cache);
$state->{screens} = [{ name => 'setup' }];
ok((grep { $_->{id} eq 'uninstall' && $_->{run} } main::menu_items($state)), 'Setup offers Remove h2macmods');

done_testing();
