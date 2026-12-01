# TEST-06: special characters in save, mod, line, and log paths.
use strict;
use warnings;
use utf8;
use Encode ();
use Test::More;
use Unicode::Normalize ();
use SafeTest qw(setup load_app make_command make_folder make_mod write_file read_file special_names);

my $root = setup();
my $home = "$root/home";
my $data = "$home/data";
load_app(
    pgrep => make_command('pgrep', 'exit 1;'),
    open  => make_command('open', 'open my $f, ">>", "$ENV{HOME}/opened"; print $f "@ARGV\n";'),
    pbcopy => make_command('pbcopy', 'local $/; my $t = <STDIN>; open my $o, ">", "$ENV{HOME}/clipboard"; print $o $t;'),
    sw_vers => make_command('sw_vers', 'print "15.0\n";'),
    df => make_command('df', 'print "Filesystem 1024-blocks Used Available Capacity Mounted on\nmap 1000 10 100000000 50% /\n";'),
);
{
    no warnings qw(redefine once);
    *IO::Handle::sync = sub { 1 };
    *main::game_running = sub { 0 };
}

my $saves = "$home/Library/Application Support/Supergiant Games/Hades II";
write_file("$saves/Profile1.sav", 'profile');
my $mod_root = "$root/mods";
make_mod($mod_root, 'Author-Base');
my $loader = "$home/Library/Application Support/h2macos";
write_file("$loader/LogOutput.log", "log\n");

# Save backup: one representative special name (same coverage style as save_backups.t)
my $special = (special_names())[0];
write_file("$saves/$special.txt", 'named');
my $backup = main::make_save_backup(data_root => $data, source => $saves, sync_ok => 1);
ok($backup->{files}{"$special.txt"}, 'save backup keeps a special file name');

my $i = 0;
for my $name (special_names()) {
    $i++;
    write_file("$mod_root/plugins/Author-Base/$name.txt", 'mod-file');
    ok(main::inspect_mods($mod_root)->{'Author-Base'}, "mod folder inspects with special file $i");

    my $line_path = "$data/lines/$i/line-$i.txt";
    # Put special bytes in file contents path segment via folder name index; file body is the line.
    write_file("$data/lines/$i/$name/holder.txt", 'x');
    my $built = main::build_troubleshooting_data({
        data_root => $data, all => [], mods => {}, records => {},
        info => { compatibility => { number => '1', data => {} } },
        libraries => { state => 'not_installed' },
        game => { version => '1', depot => '1', manifest => '1' },
    });
    my $encoded = main::encode_troubleshooting_line($built);
    write_file($line_path, $encoded);
    my $decoded = eval { main::read_troubleshooting_line_file($line_path) };
    ok($decoded && $decoded->{data}, "troubleshooting line under nested special folder $i")
        or diag($@ || 'decode failed');

    write_file("$loader/backup/$name.txt", 'not-a-log');
    my $logs = main::list_shareable_logs(loader_root => $loader, home => $home);
    ok((grep { $_->{id} eq 'LogOutput.log' } @$logs), "logs ignore special non-log names $i");
}

my $nfc = Encode::encode('UTF-8', Unicode::Normalize::NFC("caf\x{e9}"));
my $nfd = Encode::encode('UTF-8', Unicode::Normalize::NFD("caf\x{e9}"));
isnt($nfc, $nfd, 'NFC and NFD byte forms differ');
write_file("$mod_root/plugins/Author-Base/form-$nfc.txt", 'nfc');
write_file("$mod_root/plugins/Author-Base/form-$nfd.txt", 'nfd');
ok(-f "$mod_root/plugins/Author-Base/form-$nfc.txt", 'NFC accent file exists');
ok(-f "$mod_root/plugins/Author-Base/form-$nfd.txt", 'NFD accent file exists');

done_testing();
