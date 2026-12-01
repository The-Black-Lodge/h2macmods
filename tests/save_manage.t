# Save backup suggestions, destination warnings, and safe deletion. Invented backups only.
use strict;
use warnings;
use Test::More;
use SafeTest qw(setup load_app make_command make_folder read_file write_file);

my $root = setup();
my $home = "$root/home";
my $data = "$home/data";
load_app(
    pgrep => make_command('pgrep', 'exit 1;'),
    df    => make_command('df', 'open my $f, "<", "$ENV{HOME}/df" or exit 1; print <$f>;'),
    open  => make_command('open', 'open my $f, ">>", "$ENV{HOME}/opened"; print $f "@ARGV\n";'),
);
{
    no warnings qw(redefine once);
    *IO::Handle::sync = sub { 1 };
    *main::game_running = sub { 0 };
}
write_file("$home/df", "Filesystem 1024-blocks Used Available Capacity Mounted on\nmap 1000 10 10000000 50% /\n");

my $saves = "$home/Library/Application Support/Supergiant Games/Hades II";
write_file("$saves/Profile1.sav", 'profile-one');
write_file("$saves/steam_autocloud.vdf", "cloud\n");

sub backup {
    return main::make_save_backup(data_root => $data, source => $saves, sync_ok => 1);
}

# ---- Suggestions ----
my $none = main::suggest_save_backup(mod_change => 1, data_root => $data);
ok($none->{needed}, 'suggests a backup before a mod change with no prior backup');
like($none->{message}, qr/does not make mod changes safe/, '...and explains the limit');
like($none->{message}, qr/no complete backup/i, '...and says none exist');

my $one = backup();
my $again = main::suggest_save_backup(mod_change => 1, data_root => $data);
ok($again->{needed}, 'still suggests when there is no fresh-session proof');
like($again->{message}, qr/last complete backup/i, '...and names the earlier backup');

my $fresh = main::suggest_save_backup(
    mod_change => 1, data_root => $data,
    saves_unchanged_since_backup => 1, backed_up_since_last_session => 1,
);
ok(!$fresh->{needed}, 'skips the suggestion when the backup is still fresh');

for my $key (qw(after_update untested game_files first_start)) {
    my $s = main::suggest_save_backup($key => 1, data_root => $data);
    ok($s->{needed}, "suggests for $key");
}

# ---- Destination warnings ----
my @w = main::backup_destination_warnings(dest => $saves, source => $saves, home => $home);
ok((grep { /save folder itself/ } @w), 'warns when dest is the save folder');
@w = main::backup_destination_warnings(
    dest => "$home/Library/Application Support/Steam/backup", source => $saves,
    home => $home, steam => "$home/Library/Application Support/Steam",
);
ok((grep { /Steam/ } @w), 'warns for a Steam folder');
@w = main::backup_destination_warnings(
    dest => "$home/Library/CloudStorage/iCloud Drive/backups", source => $saves, home => $home,
);
# folder may not exist; warning uses realpath of CloudStorage parent if present
make_folder("$home/Library/CloudStorage");
make_folder("$home/Library/CloudStorage/iCloud Drive");
make_folder("$home/Library/CloudStorage/iCloud Drive/backups");
@w = main::backup_destination_warnings(
    dest => "$home/Library/CloudStorage/iCloud Drive/backups", source => $saves, home => $home,
);
ok((grep { /sync online/ } @w), 'warns for a sync folder');
@w = main::backup_destination_warnings(
    dest => main::save_backups_root($data), source => $saves, home => $home,
);
ok((grep { /same disk/ } @w), 'warns when backup is on the same disk');

# ---- List and delete ----
my ($list) = main::list_save_backups($data);
ok(@$list >= 1, 'lists recognized backups');
is($list->[0]{label}, 'complete', '...with complete first');

ok(main::save_backup_unchanged($one), 'complete backup is unchanged');
ok(main::delete_save_backup($data, $one->{path}), 'deletes an unchanged complete backup');
ok(!-e $one->{path}, '...and removes the folder');

my $two = backup();
write_file("$two->{path}/files/extra.sav", 'extra');
ok(!eval { main::delete_save_backup($data, $two->{path}); 1 }, 'refuses to delete when files were added');
like($@, qr/extra file|changed/i, '...with a clear reason');
ok(-d $two->{path}, '...and keeps the folder');

# Damaged record
my $three = backup();
write_file("$three->{path}/backup.json", '{bad');
ok(!eval { main::delete_save_backup($data, $three->{path}); 1 }, 'refuses a damaged backup');

done_testing();
