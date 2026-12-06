# Text, and reading and sorting the mod list. tests/toggle.t checks enabling and disabling.
use strict;
use warnings;
use utf8;
use Test::More;
use JSON::PP ();
use SafeTest qw(setup load_app write_file make_command package_data);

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
    package_data('Zed-Zoo_Mod', versions => [{ version_number => '2.0.0', description => 'About Zoo_Mod', downloads => 50, dependencies => [] }]),
    package_data('Amy-Élan', date_updated => '2026-03-01T00:00:00Z'),
    package_data('Bob-eclair', is_deprecated => JSON::PP::true),
    package_data('Bob-MoreDuosMod'),
    package_data('Cat-More_Elemental', has_nsfw_content => JSON::PP::true),
);
write_file($json, JSON::PP->new->utf8->encode(\@packages));
my $fetched = (main::read_packages(main::fetch_list('thunderstore')))[0];
is(scalar @$fetched, 5, 'reads the list from curl');
write_file($json, '{"not": "a list"}');
ok(!eval { main::read_packages(main::fetch_list('thunderstore')); 1 }, 'a list that is not valid stops with an error');

my $rows = main::visible_rows(main::prepare_rows($fetched), { 'Bob-eclair' => 'off' });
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
$state->{sort} = 3;
main::sort_rows($state);
is($state->{rows}[1]{name}, 'Zoo Mod', 'sorts by downloads after installed mods');

# ---- Name and version ----
{
    local $ENV{NO_COLOR} = 1;
    my ($zoo) = grep { $_->{name} eq 'Zoo Mod' } @$rows;
    is(main::format_name($zoo, 16), 'Zoo Mod 2.0.0   ', 'the version comes after the name');
    is(main::format_name({ name => 'Zoo Mod', version => '2.0.0', older => '1.0.0' }, 22), "Zoo Mod 1.0.0 \x{2192} 2.0.0 ",
        'an older installed version comes first, with an arrow');
    is(main::format_name({ name => 'A very long mod name', version => '2.0.0', older => '1.0.0' }, 23), "A very l\x{2026} 1.0.0 \x{2192} 2.0.0",
        '...and the name is shortened before the versions');
    is(main::format_name({ name => 'A very long mod name', version => '1.0.0' }, 16), "A very lo\x{2026} 1.0.0",
        'a long name is shortened before the version');
    is(main::format_name({ name => 'A very long mod name', version => '1.0.0' }, 10), "A very lo\x{2026}",
        'a very small column only has the name');
}

done_testing();
