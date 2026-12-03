# TEST-06: special characters in mod paths.
use strict;
use warnings;
use utf8;
use Encode ();
use Test::More;
use Unicode::Normalize ();
use SafeTest qw(setup load_app make_command make_mod write_file special_names);

my $root = setup();
load_app(pgrep => make_command('pgrep', 'exit 1;'));
{
    no warnings qw(redefine once);
    *main::game_running = sub { 0 };
}

my $mod_root = "$root/mods";
make_mod($mod_root, 'Author-Base');

my $i = 0;
for my $name (special_names()) {
    $i++;
    write_file("$mod_root/plugins/Author-Base/$name.txt", 'mod-file');
    ok(main::inspect_mods($mod_root)->{'Author-Base'}, "mod folder inspects with special file $i");
}

my $nfc = Encode::encode('UTF-8', Unicode::Normalize::NFC("caf\x{e9}"));
my $nfd = Encode::encode('UTF-8', Unicode::Normalize::NFD("caf\x{e9}"));
isnt($nfc, $nfd, 'NFC and NFD byte forms differ');
write_file("$mod_root/plugins/Author-Base/form-$nfc.txt", 'nfc');
write_file("$mod_root/plugins/Author-Base/form-$nfd.txt", 'nfd');
ok(-f "$mod_root/plugins/Author-Base/form-$nfc.txt", 'NFC accent file exists');
ok(-f "$mod_root/plugins/Author-Base/form-$nfd.txt", 'NFD accent file exists');

done_testing();
