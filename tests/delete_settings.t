# Delete exact mod settings by confirmed mod ID. No game or Thunderstore.
use strict;
use warnings;
use Test::More;
use Digest::SHA ();
use SafeTest qw(setup load_app make_command make_mod write_file make_folder read_file);

my $root = setup();
my $mods = "$root/mods";
my $data = "$root/home/data";
load_app(
    pgrep => make_command('pgrep', 'exit 1;'),
    open => make_command('open', 'print "@ARGV\n";'),
    df => make_command('df', 'print "Filesystem 1024-blocks Used Available Capacity Mounted\n"; print "/dev/disk 1000000 1 999999 1% /\n";'),
);
{
    no warnings qw(redefine once);
    *main::game_running = sub { return -e "$root/home/game-open" };
}
main::private_folder($data);

make_folder("$mods/config");
write_file("$mods/config/Exact-Id.cfg", "cfg\n");
write_file("$mods/config/Exact-Id/settings.txt", "folder\n");
write_file("$mods/config/Exact-Id-Extra.cfg", "not-a-match\n");
write_file("$mods/config/recorded.txt", "from-record\n");
write_file("$mods/config/other.txt", "leave\n");

my $record = {
    version => '1.0.0', confirmed => 1, mod_id => 'Exact-Id', source => 'thunderstore',
    files => {
        'config/recorded.txt' => {
            size => length("from-record\n"),
            sha256 => Digest::SHA::sha256_hex("from-record\n"),
        },
    },
};

my $listed = main::list_exact_settings(
    root => $mods,
    package => 'Pkg-Exact',
    mod_id => 'Exact-Id',
    record => $record,
    mods => {},
    records => { 'Pkg-Exact' => $record },
);
my %by = map { $_->{path} => $_ } @{ $listed->{items} };
ok($by{"$mods/config/Exact-Id.cfg"}, 'offers exact .cfg');
ok($by{"$mods/config/Exact-Id"}, 'offers exact mod ID folder');
ok($by{"$mods/config/recorded.txt"}, 'offers recorded config file');
ok(!$by{"$mods/config/Exact-Id-Extra.cfg"}, 'does not use a name that only starts the same');
ok(!$by{"$mods/config/other.txt"}, 'does not offer unrelated files');
ok(!(grep { $_->{selected} } @{ $listed->{items} }), 'nothing selected automatically');

# Unknown ID: only recorded files
$listed = main::list_exact_settings(
    root => $mods, package => 'Pkg-Exact', mod_id => undef, record => $record, mods => {}, records => {},
);
is_deeply([sort map { $_->{kind} } @{ $listed->{items} }], ['recorded'], 'unknown ID offers only recorded files');

# Duplicate ID on another installed mod hides folder and cfg
make_mod($mods, 'Other-Mod');
my $dup = {
    version => '1.0.0', confirmed => 1, mod_id => 'Exact-Id', source => 'thunderstore', files => {},
};
$listed = main::list_exact_settings(
    root => $mods,
    package => 'Pkg-Exact',
    mod_id => 'Exact-Id',
    record => $record,
    mods => { 'Other-Mod' => 'on' },
    records => { 'Pkg-Exact' => $record, 'Other-Mod' => $dup },
);
%by = map { $_->{path} => $_ } @{ $listed->{items} };
ok(!$by{"$mods/config/Exact-Id.cfg"}, 'duplicate ID hides .cfg');
ok(!$by{"$mods/config/Exact-Id"}, 'duplicate ID hides folder');
ok($by{"$mods/config/recorded.txt"}, '...but recorded files for this mod remain');

# Apply selected only, with copy; leave unselected
$listed = main::list_exact_settings(
    root => $mods, package => 'Pkg-Exact', mod_id => 'Exact-Id', record => $record,
    mods => {}, records => { 'Pkg-Exact' => $record },
);
my ($cfg) = grep { $_->{path} eq "$mods/config/Exact-Id.cfg" } @{ $listed->{items} };
$cfg->{selected} = 1;
main::apply_delete_settings(
    root => $mods,
    data_root => $data,
    items => [grep { $_->{selected} } @{ $listed->{items} }],
);
ok(!-e "$mods/config/Exact-Id.cfg", 'deletes selected .cfg');
ok(-d "$mods/config/Exact-Id", 'leaves unselected folder');
ok(-f "$mods/config/Exact-Id-Extra.cfg", 'leaves non-exact names');

# Link refused
write_file("$mods/config/Link-Id.cfg", "x\n");
unlink "$mods/config/Link-Id.cfg";
symlink "$mods/config/other.txt", "$mods/config/Link-Id.cfg" or die $!;
ok(!eval {
    main::apply_delete_settings(
        root => $mods, data_root => $data,
        items => [{ path => "$mods/config/Link-Id.cfg", kind => 'cfg', selected => 1 }],
    );
    1;
}, 'refuses linked settings');
ok(-l "$mods/config/Link-Id.cfg", 'link stays on failure');

# Full disk stops before delete
$main::COMMANDS{df} = make_command('df-full',
    'print "Filesystem 1024-blocks Used Available Capacity Mounted\n"; print "/dev/disk 100 90 10 90% /\n";');
write_file("$mods/config/Full-Id.cfg", "full\n");
ok(!eval {
    main::apply_delete_settings(
        root => $mods, data_root => $data,
        items => [{ path => "$mods/config/Full-Id.cfg", kind => 'cfg', selected => 1 }],
    );
    1;
}, 'full disk stops deletion');
ok(-f "$mods/config/Full-Id.cfg", 'original stays when copy cannot be made');

# UI: delete settings screen after remove keeps Cancel-first ask
$main::COMMANDS{df} = make_command('df-ok2',
    'print "Filesystem 1024-blocks Used Available Capacity Mounted\n"; print "/dev/disk 1000000 1 999999 1% /\n";');
my $state = main::new_state(root => $mods, data_root => $data, cache_root => "$root/home/cache");
main::go_to($state, 'delete_settings', options => {
    package => 'Pkg-Exact',
    mod_id => 'Exact-Id',
    record => $record,
});
my @ids = map { $_->{id} } main::menu_items($state);
ok((grep { $_ eq 'open' } @ids), 'can open the settings folder');
ok((grep { /^item / } @ids), 'lists setting files');
ok((grep { $_ eq 'delete' } @ids), 'delete action present');

done_testing();
