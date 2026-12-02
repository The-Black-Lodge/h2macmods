# Language files. The tests use a temporary folder. They do not use the game, Steam, or the internet.
use strict;
use warnings;
use utf8;
use Test::More;
use JSON::PP ();
use SafeTest qw(setup load_app write_file read_file);

my $root = setup();
my $repo = $INC{'SafeTest.pm'} =~ s{/tests/lib/SafeTest\.pm\z}{}r;
load_app();

my $english = JSON::PP->new->utf8->decode(read_file("$repo/localization.en.json"));
my $code = read_file("$repo/h2macmods");

for my $key (sort keys %$english) {
    ok(index($code, $key) >= 0, "the app uses $key");
}
while ($code =~ /phrase\('([^']+)'\)/g) {
    ok(exists $english->{$1}, "the English file has $1");
}

is(main::phrase('mods.count', count => 1), '1 mod', 'one mod uses the single form');
is(main::phrase('mods.count', count => 2), '2 mods', 'more than one mod uses the other form');
is(main::phrase('screen.mods'), 'Mods', 'a screen title comes from the English file');

my $folder = "$root/lang";
mkdir $folder or die $!;
write_file("$folder/localization.en.json", read_file("$repo/localization.en.json"));
my %french = %$english;
$french{'screen.mods'} = 'Modules';
delete $french{'screen.help'};
write_file("$folder/localization.fr.json", JSON::PP->new->utf8->canonical->encode(\%french));
local $ENV{H2_LANGUAGE_DIR} = $folder;
local $ENV{H2_LANGUAGE} = 'fr';
main::load_phrases(1);
is(main::phrase('screen.mods'), 'Modules', 'another language file changes the text');
is(main::phrase('screen.help'), 'Help', 'a missing key uses the English text');

$ENV{H2_LANGUAGE} = 'en';
write_file("$folder/localization.en.json", '{');
ok(!eval { main::load_phrases(1); 1 }, 'a damaged English file stops the app');
like($@, qr/damaged/, '...and says the file is damaged');
ok(!-e "$root/changed", '...before the app changes any data');

write_file("$folder/localization.en.json", '');
ok(!eval { main::load_phrases(1); 1 }, 'an empty English file stops the app');
like($@, qr/empty/, '...and says the file is empty');

unlink "$folder/localization.en.json" or die $!;
ok(!eval { main::load_phrases(1); 1 }, 'a missing English file stops the app');
like($@, qr/missing/, '...and says the file is missing');

write_file("$folder/real.json", read_file("$repo/localization.en.json"));
symlink "$folder/real.json", "$folder/localization.en.json" or die $!;
ok(!eval { main::load_phrases(1); 1 }, 'a linked English file stops the app');
like($@, qr/link/, '...and says the file is a link');
unlink "$folder/localization.en.json" or die $!;

write_file("$folder/localization.en.json", read_file("$repo/localization.en.json"));
unlink "$folder/localization.fr.json";
symlink "$folder/real.json", "$folder/localization.fr.json" or die $!;
$ENV{H2_LANGUAGE} = 'fr';
ok(eval { main::load_phrases(1); 1 }, 'a linked other language does not stop the app');
is(main::phrase('screen.mods'), 'Mods', '...and the app uses English');

unlink "$folder/localization.fr.json" or die $!;
write_file("$folder/localization.fr.json", '');
ok(eval { main::load_phrases(1); 1 }, 'an empty other language does not stop the app');
is(main::phrase('screen.mods'), 'Mods', '...and the app uses English');

write_file("$folder/localization.fr.json", '{');
ok(eval { main::load_phrases(1); 1 }, 'a damaged other language does not stop the app');
is(main::phrase('screen.mods'), 'Mods', '...and the app uses English');

done_testing();
