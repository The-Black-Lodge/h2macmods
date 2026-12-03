# Shareable logs: discovery, selection, copy/zip, cleanup. Sample logs only. No game or Steam.
use strict;
use warnings;
use Test::More;
use SafeTest qw(setup load_app make_command make_folder write_file read_file);

my $root = setup();
my $home = "$root/home";
my $data = "$home/data";
my $loader = "$home/Library/Application Support/h2macos";
my $probe = "$home/Library/Logs/Hell2Pomegranate";
load_app(
    pgrep => make_command('pgrep', 'exit 1;'),
    open  => make_command('open', 'open my $f, ">>", "$ENV{HOME}/opened"; print $f "@ARGV\n";'),
);
{
    no warnings qw(redefine once);
    *main::game_running = sub { return -e "$home/game-open" };
}

write_file("$loader/LogOutput.log", "current log\n");
write_file("$loader/lovely.log", "lovely\n");
write_file("$loader/backup/01-01-2026-12-00-00_LogOutput.log", "old1\n");
write_file("$loader/backup/01-02-2026-12-00-00_LogOutput.log", "old2\n");
write_file("$loader/backup/not-a-log.dylib", "lib");
write_file("$probe/probe-20260103-010203-9.log", "startup\n");
symlink "probe-20260103-010203-9.log", "$probe/probe.log" or die $!;

my $logs = main::list_shareable_logs(loader_root => $loader, home => $home);
my %by = map { $_->{id} => $_ } @$logs;
ok($by{'LogOutput.log'}, 'lists current LogOutput');
is($by{'LogOutput.log'}{status}, 'ok', '...as ok');
ok($by{'lovely.log'}, 'lists lovely.log');
ok($by{'01-02-2026-12-00-00_LogOutput.log'}, 'lists older main logs from backup');
ok(!$by{'not-a-log.dylib'}, 'ignores non-log files in backup');
ok($by{'probe-20260103-010203-9.log'}, 'lists dated startup logs');
ok($by{'probe.log'}, 'lists probe.log');

my $default = main::default_log_selection($logs);
is(scalar @$default, 1, 'default selects one log');
is($default->[0]{id}, 'LogOutput.log', '...the newest main log first');

# Missing and empty
unlink "$loader/lovely.log";
write_file("$loader/empty.log", '');
$logs = main::list_shareable_logs(loader_root => $loader, home => $home);
%by = map { $_->{id} => $_ } @$logs;
is($by{'lovely.log'}{status}, 'missing', 'missing lovely is labeled');
write_file("$loader/LogOutput.log", '');
$logs = main::list_shareable_logs(loader_root => $loader, home => $home);
%by = map { $_->{id} => $_ } @$logs;
is($by{'LogOutput.log'}{status}, 'empty', 'empty main log is labeled');
write_file("$loader/LogOutput.log", "current log\n");

# Prepare share: single small file uses finder mode
$logs = main::list_shareable_logs(loader_root => $loader, home => $home);
my $share = main::prepare_log_share(
    data_root => $data, logs => main::default_log_selection($logs),
);
is($share->{mode}, 'finder', 'one small log uses Finder mode');
ok(-f $share->{path}, '...and points at the original');

# Many logs -> zip or folder
my @many = grep { $_->{status} ne 'missing' } @$logs;
$share = main::prepare_log_share(data_root => $data, logs => \@many, ditto => '/usr/bin/ditto');
ok($share->{mode} eq 'zip' || $share->{mode} eq 'folder', 'many logs make a zip or folder');
ok(-e $share->{path}, '...that exists');

# Open game warning
$share = main::prepare_log_share(
    data_root => $data, logs => [ grep { $_->{id} eq 'LogOutput.log' } @$logs ],
    game_open => 1, allow_change => 1,
);
ok((grep { /newest lines|Close Hades/i } @{ $share->{warnings} }), 'open game adds a warning');

# Cleanup old shares
my $temp = main::log_share_temp_root($data);
make_folder("$temp/1-1");
utime time - 2 * 24 * 3600, time - 2 * 24 * 3600, "$temp/1-1";
make_folder("$temp/2-2");
is(main::clean_old_log_shares($data, time), 1, 'removes shares older than one day');
ok(!-d "$temp/1-1", '...the old folder');
ok(-d "$temp/2-2", '...and keeps a new one');

# Large logs force a zip/folder share instead of Finder on the original
my $big = 'x' x (2 * 1024 * 1024);
write_file("$loader/LogOutput.log", $big);
write_file("$loader/lovely.log", $big);
$logs = main::list_shareable_logs(loader_root => $loader, home => $home);
my @pair = grep { $_->{id} =~ /LogOutput|lovely/ && $_->{status} eq 'ok' } @$logs;
$share = main::prepare_log_share(data_root => $data, logs => \@pair, ditto => '/usr/bin/ditto', limit => 1024);
ok($share->{mode} eq 'zip' || $share->{mode} eq 'folder', 'large or many logs do not use Finder-only mode');
ok((grep { /still large|fewer logs|temporary folder/i } @{ $share->{warnings} || [] })
    || ($share->{bytes} || 0) > 1024 || $share->{mode} eq 'folder',
    'large share warns or reports size');

done_testing();
