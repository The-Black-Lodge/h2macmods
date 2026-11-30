# Reading, sorting, enabling and disabling mods.
use strict;
use warnings;
use utf8;
use Test::More;
use JSON::PP ();
use SafeTest qw(setup load_app write_file make_mod make_command package_data special_names tree);

my $root = setup();
my $json = "$root/list.json";
load_app(
    pgrep => make_command('pgrep', 'exit(-e "$ENV{HOME}/game-open" ? 0 : 1);'),
    curl  => make_command('curl', 'open my $f, "<", "$ENV{HOME}/../list.json" or exit 22; print <$f>;'),
);

# ---- Text ----
is(main::clean("a\e[31mred\x{07}\n b\x{202e} \x{FE0F}"), 'a [31mred b', 'clean removes control characters');
is(main::clean(undef), '', 'clean allows missing text');
is(main::text_width("日本e\x{301}"), 5, 'text_width counts wide letters and separate accents');
is(main::fit('abcdef', 4), "abc\x{2026}", 'fit shortens text');
is(main::fit('日本語', 4), "日\x{2026} ", 'fit never splits a wide letter');
is(main::format_number(1234567), '1,234,567', 'numbers have commas');

# ---- Thunderstore list ----
my @packages = (
    package_data('Zed-Zoo_Mod', version => '2.0.0', rating_score => 5),
    package_data('Amy-Élan', date_updated => '2026-03-01T00:00:00Z'),
    package_data('Bob-eclair', is_deprecated => JSON::PP::true),
    package_data('Bob-MoreDuosMod'),
    package_data('Cat-More_Elemental', has_nsfw_content => JSON::PP::true),
);
write_file($json, JSON::PP->new->utf8->encode(\@packages));
my $fetched = main::fetch_packages();
is(scalar @$fetched, 5, 'reads the list from curl');
write_file($json, '{"not": "a list"}');
ok(!eval { main::fetch_packages(); 1 }, 'a list that is not valid stops with an error');

my $rows = main::make_rows($fetched, { 'Bob-eclair' => 'off' });
is_deeply([sort map { $_->{package}{full_name} } @$rows], [sort 'Zed-Zoo_Mod', 'Amy-Élan', 'Bob-eclair', 'Bob-MoreDuosMod'],
    'hides deprecated and NSFW mods unless they are installed');

my $state = { rows => $rows, sort => 0, selected => 3, top => 2 };
my $names = sub { [map { $_->{name} } @{ $state->{rows} }] };
main::sort_rows($state);
is_deeply($names->(), ['eclair', 'Élan', 'MoreDuosMod', 'Zoo Mod'], 'installed first, then names without accents');
is_deeply([@$state{qw(selected top)}], [0, 0], 'sorting goes back to the top');
$state->{sort} = 1;
main::sort_rows($state);
is_deeply($names->(), ['eclair', 'Élan', 'MoreDuosMod', 'Zoo Mod'], 'sorts by author');
$state->{sort} = 4;
main::sort_rows($state);
is($state->{rows}[1]{name}, 'Zoo Mod', 'sorts by rating after installed mods');

# ---- Name and version ----
{
    local $ENV{NO_COLOR} = 1;
    my ($zoo) = grep { $_->{name} eq 'Zoo Mod' } @$rows;
    is(main::format_name($zoo, 16), 'Zoo Mod 2.0.0   ', 'the version comes after the name');
    is(main::format_name({ name => 'A very long mod name', version => '1.0.0' }, 16), "A very lo\x{2026} 1.0.0",
        'a long name is shortened before the version');
    is(main::format_name({ name => 'A very long mod name', version => '1.0.0' }, 10), "A very lo\x{2026}",
        'a very small column only has the name');
}

# ---- Dependencies ----
my $mods = "$root/mods";
make_mod($mods, 'A-Base');
make_mod($mods, 'B-Middle', 'A-Base-1.0.0', 'Hell2Modding-Hell2Modding-1.0.0');
make_mod($mods, 'C-Top', 'B-Middle-1.2.3');
make_mod($mods, 'D-Alone');
is_deeply([main::dependencies("$mods/plugins/B-Middle")], ['A-Base', 'Hell2Modding-Hell2Modding'], 'reads dependencies');
is_deeply([main::dependencies("$mods/plugins/missing")], [], 'no manifest means no dependencies');
write_file("$mods/plugins/Bad-Mod/manifest.json", '{broken');
ok(!eval { main::dependencies("$mods/plugins/Bad-Mod"); 1 }, 'a broken manifest is an error');
unlink "$mods/plugins/Bad-Mod/manifest.json" or die $!;
rmdir "$mods/plugins/Bad-Mod" or die $!;

# ---- Disable and enable ----
my $start = tree($mods);
my ($message, $others) = main::disable_mod($mods, 'A-Base');
is_deeply($others, ['B-Middle', 'C-Top'], 'asks first when other mods need the mod, directly or not');
is_deeply(tree($mods), $start, '...without changing anything');

($message, $others) = main::disable_mod($mods, 'A-Base', 'B-Middle', 'C-Top');
is($others, undef, 'disables approved mods');
is_deeply(main::find_installed($mods), { 'A-Base' => 'off', 'B-Middle' => 'off', 'C-Top' => 'off', 'D-Alone' => 'on' },
    '...but not mods that are not related');
ok(-e "$mods/disabled/plugins_data/A-Base/data.txt" && !-e "$mods/plugins_data/A-Base", 'the data moves too');

like(main::enable_mod($mods, 'B-Middle'), qr/A-Base/, 'enabling a mod says which needed mods it enables');
is(main::find_installed($mods)->{'C-Top'}, 'off', '...but leaves other mods off');
main::enable_mod($mods, 'C-Top');
my $end = tree($mods);
delete @$end{ grep { m{^/disabled/} } keys %$end };
is_deeply($end, $start, 'disabling then enabling puts every file back');

write_file("$root/home/game-open", '');
ok(!eval { main::disable_mod($mods, 'D-Alone'); 1 }, 'no changes while the game is open');
ok(!eval { main::enable_mod($mods, 'D-Alone'); 1 }, '...in either direction');
unlink "$root/home/game-open" or die $!;

write_file("$mods/disabled/plugins_data/D-Alone/theirs.txt", 'keep');
my $before = tree($mods);
ok(!eval { main::disable_mod($mods, 'D-Alone'); 1 }, 'stops if a folder is already there');
is_deeply(tree($mods), $before, '...without replacing it or moving anything');

# ---- Names that cause problems ----
for my $name (special_names()) {
    my $label = substr $name, 0, 20;    # a copy, already in bytes
    my $base = "$root/home/$name/mods";
    ok(length $name && !-e $base, "a new folder for: $label");
    make_mod($base, 'E-Mod');
    make_mod($base, $name) if length $name < 100;
    my $first = tree($base);
    main::disable_mod($base, 'E-Mod');
    is(main::find_installed($base)->{'E-Mod'}, 'off', '...disables a mod there');
    main::enable_mod($base, 'E-Mod');
    my $last = tree($base);
    delete @$last{ grep { m{^/disabled/} } keys %$last };
    is_deeply($last, $first, '...and puts every file back');
}

done_testing();
