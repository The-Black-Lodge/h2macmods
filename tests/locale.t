# Language text. The tests use a temporary folder. They do not use the game, Steam, or the internet.
use strict;
use warnings;
use utf8;
use Test::More;
use JSON::PP ();
use SafeTest qw(setup load_app write_file read_file);

my $root = setup();
my $repo = $INC{'SafeTest.pm'} =~ s{/tests/lib/SafeTest\.pm\z}{}r;
load_app();

my $english = main::parse_phrases(read_file("$repo/localization.en.json"), 1);

# The file has groups inside groups. This turns a hash of paths, with dots, into that form.
sub nest {
    my ($flat) = @_;
    my %tree;
    for my $key (keys %$flat) {
        my @path = split /\./, $key;
        my $leaf = pop @path;
        my $node = \%tree;
        $node = $node->{$_} //= {} for @path;
        $node->{$leaf} = $flat->{$key};
    }
    return \%tree;
}
sub language_bytes { return JSON::PP->new->utf8->canonical->encode(nest($_[0])) }
my $code = SafeTest::app_source();

# ---- The English file has groups, not names with dots ----
my $raw = JSON::PP->new->utf8->decode(read_file("$repo/localization.en.json"));
is_deeply(nest($english), $raw, 'the English file is the nested form of its paths');
is_deeply([ grep { /\./ } keys %$raw ], [], 'no top-level name has a dot');

# The same sentence is stored once. A placeholder name does not make a second sentence.
{
    my (%seen, @dups);
    my $walk;
    $walk = sub {
        my ($node) = @_;
        for my $value (values %$node) {
            if (ref $value eq 'HASH' && join(',', sort keys %$value) ne 'one,other') { $walk->($value); next }
            my $text = ref $value ? join("
", @{$value}{qw(one other)}) : $value;
            $text =~ s/\{[A-Za-z0-9_]+\}/{}/g;
            push @dups, $text if $seen{$text}++;
        }
    };
    $walk->($raw);
    is_deeply(\@dups, [], 'no sentence is stored twice');
}


# ---- The code and the English file use the same keys ----
# The groups of the tables. Every other text is named in a phrase(...) call.
my $PREFIX = qr/(?:title|column|list|screen|sort|help|home|mods)/;
for my $key (sort keys %$english) {
    ok(index($code, $key) >= 0, "the app uses $key");
}
my %used;
while ($code =~ /'($PREFIX\.[a-z0-9_.]+)'/g) { $used{$1}++ }
for my $key (sort keys %used) {
    ok(exists $english->{$key}, "the English file has $key");
}

# ---- Each call gives the values that its text needs ----
sub values_in { my ($text) = @_; return map { $_ => 1 } $text =~ /\{([A-Za-z0-9_]+)\}/g }

# The keys and the names of the values in each phrase(...) call.
sub calls_in {
    my ($source) = @_;
    my @calls;
    while ($source =~ /\b(phrase)\(/g) {
        my $kind = $1;
        my $at = pos($source);
        my ($depth, $quote, $first, $name_end, @names) = (1, '', undef);
        my $i = $at;
        my $first_arg = '';
        while ($i < length $source) {
            my $c = substr($source, $i, 1);
            if ($quote) {
                if ($c eq '\\') { $i += 2; next }
                $quote = '' if $c eq $quote;
            }
            elsif ($c eq "'" || $c eq '"') { $quote = $c }
            elsif ($c =~ /[(\[{]/) { $depth++ }
            elsif ($c =~ /[)\]}]/) { $depth--; last if !$depth }
            elsif ($depth == 1 && $c eq ',' && !defined $first) { $first = substr($source, $at, $i - $at) }
            elsif ($depth == 1 && $c eq '=' && substr($source, $i, 2) eq '=>') {
                my $before = substr($source, $at, $i - $at);
                push @names, $1 if $before =~ /(\w+)\s*\z/;
            }
            $i++;
        }
        $first = substr($source, $at, $i - $at) if !defined $first;
        my @keys = $first =~ /'([a-z0-9_]+(?:\.[a-z0-9_]+)+)'/g;
        my $line = 1 + (substr($source, 0, $at) =~ tr/\n//);
        push @calls, { keys => \@keys, names => [ sort @names ], line => $line };
    }
    return @calls;
}

my @calls = calls_in($code);
cmp_ok(scalar(grep { $_->{keys} } @calls), '>', 500, 'the check sees the phrase calls of the app');
for my $call (grep { $_->{keys} } @calls) {
    for my $key (@{ $call->{keys} }) {
        my $text = $english->{$key};
        ok(defined $text, "line $call->{line} uses $key, which is in the English file") or next;
        my %need = ref $text eq 'HASH' ? (count => 1, map { values_in($_) } @$text{qw(one other)}) : values_in($text);
        is_deeply($call->{names}, [ sort keys %need ], "line $call->{line} gives the values of $key") or diag("needs: " . join ', ', sort keys %need);
    }
}

# ---- No app text stays in the code ----
# All text that a user can see is in the language file. Only text for logs, data values, file names, and time
# formats stays in the code, and each one is in this list.
my %KEEP = map { $_ => 1 } (
    'The app cannot start again: $!\n',
    '$ENV{HOME}/Library/Application Support/h2macmods', '$ENV{HOME}/Library/Application Support/Steam',
    '$ENV{HOME}/Library/Application Support/Hell2Pomegranate', 'Library/Application Support/Supergiant Games/Hades II',
    '$library/steamapps/common/$folder/Hades II.app', '$app/Contents/MacOS/Hades II', 'Hades II',
    # The words of the compatibility list and of the library check. They are data values, not text.
    'Not tested', 'Not a game mod', 'No problems found', 'Partly works', 'Does not work', 'No category', 'Needs review', 'cannot tell', 'local build', 'not known',
    'not listed', 'local fixture', 'show deprecated', 'show nsfw', 'needs review', 'rm none',
    'readme local', 'changelog local', 'readme thunderstore', 'changelog thunderstore',
    '@{ $result->{game} }{qw(depot manifest)}', 'h2-release namespaces=\"$project-release\" $_\n',
    '%Y-%m-%d %H:%M UTC', '%.1f MB', 'a4 V Q< V',
    '# Added by the h2macmods installer', 'export PATH="$HOME/.local/bin:$PATH"',
    'h2macmods $version self-check ok\n',
    # The dev mode setting that the app adds to the Hell2Pomegranate config file. It is file text, in the same form as
    # the text that Hell2Pomegranate writes.
    '## Set to true to load mods in development from your own folders.',
    '## The loader searches the folders in AutoImportLocalModsFromPaths for mod projects.',
    '## A change to this setting starts when the game starts again.',
    '## h2macmods reads and changes this setting.',
    '## The folders to search for mod projects. A mod project is a folder with a thunderstore.toml file.',
    "## The search includes all subfolders. Separate the paths with ';'.",
    '## Each path must be absolute or start with ~ (your home folder). The loader skips other paths.',
    '## Example: ~/repos;~/mods', '## The folders that the search skips, with their subfolders.',
    '## Use the same format as AutoImportLocalModsFromPaths.', '## Example: ~/repos/old-mods',
    '# Setting type: Boolean', '# Default value: false', '# Setting type: string', '# Default value: ',
    # These show when the language text cannot be read, so they cannot come from it.
    'The English language text is empty.', 'The English language text is too large.',
    'The English language text is damaged.', 'The English language file is missing.',
    'The English language file is a link. The app did not read it.', 'The English language file is not a file.',
    'The English language file is empty.', 'The English language file is too large.',
    'The app cannot read the English language file.', 'The English language text has no text for $key.\n',
    'The language text for $key needs a count.\n', 'The text has no value for {$1}.\n',
);
my (@left, $number);
for my $line (split /\n/, $code, -1) {
    $number++;
    last if $line eq '__END__';
    next if $line =~ /^\s*#/;
    while ($line =~ /"((?:[^"\\]|\\.)*)"|'((?:[^'\\]|\\.)*)'/g) {
        my $string = defined $1 ? $1 : $2;
        next if $string !~ /[A-Za-z] [A-Za-z]/ || $KEEP{$string};
        push @left, "$number: $string";
    }
}
is_deeply(\@left, [], 'no app text stays in the code') or diag(join "\n", @left);

# ---- No private data in the English file ----
{
    my @private = grep { /\/Users\/|\/home\/|\Q$ENV{HOME}\E/ } map { ref $_ ? @$_{qw(one other)} : $_ } values %$english;
    is_deeply(\@private, [], 'the English file has no home folder path');
}

# ---- Values and counts ----
is(main::phrase('mods.count', count => 1), '1 mod', 'one mod uses the single form');
is(main::phrase('mods.count', count => 2), '2 mods', 'more than one mod uses the other form');
is(main::phrase('mods.count', count => 0), '0 mods', 'no mods uses the other form');
is(main::phrase('screen.browse'), 'Browse mods', 'a screen title comes from the English file');
is(main::phrase('menu_items.search_value', value => 'Ann'), 'Search: Ann', 'a value goes into its place');
ok(!eval { main::phrase('menu_items.search_value'); 1 }, 'a missing value is an error');
like($@, qr/no value for \{value\}/, '...that names the value');
ok(!eval { main::phrase('mods.count'); 1 }, 'a count text without a count is an error');
ok(!eval { main::phrase('text.not_a_real_key'); 1 }, 'an unknown key is an error');

# ---- Another language ----
my $folder = "$root/lang";
mkdir $folder or die $!;
write_file("$folder/localization.en.json", read_file("$repo/localization.en.json"));
my %french = %$english;
$french{'screen.browse'} = 'Modules';
delete $french{'screen.filters'};
write_file("$folder/localization.fr.json", language_bytes(\%french));
local $ENV{H2_LANGUAGE_DIR} = $folder;
local $ENV{H2_LANGUAGE} = 'fr';
main::load_phrases(1);
is(main::phrase('screen.browse'), 'Modules', 'another language file changes the text');
is(main::phrase('screen.filters'), 'Search and filters', 'a missing key uses the English text');
is_deeply(\@main::PHRASE_SKIPPED, [], 'no key was skipped');

$ENV{H2_LANGUAGE} = 'fr_CA';
main::load_phrases(1);
is(main::phrase('screen.browse'), 'Modules', 'a region code uses the language file');

# A translation keeps every value of the English text, and asks for no other value.
{
    my %bad = (
        %french,
        'menu_items.search_value' => 'Chercher',                       # drops {value}
        'shared.cannot_open_path_error' => 'Cannot open {path}: {error} {extra}',           # asks for a value that the app does not give
        'mods.count' => { one => 'un module', other => 'des modules' },    # drops {count} from other
        'screen.browse' => { one => 'module', other => 'modules' },          # a count text where English has none
        'text.not_a_real_key' => 'inconnu',                       # not in English
        'screen.filters' => 'Aide',
    );
    write_file("$folder/localization.fr.json", language_bytes(\%bad));
    main::load_phrases(1);
    is(main::phrase('menu_items.search_value', value => 'Ann'), 'Search: Ann', 'a translation that drops a value uses English');
    is(main::phrase('shared.cannot_open_path_error', path => 'A', error => 'B'), 'Cannot open A: B', 'a translation that asks for another value uses English');
    is(main::phrase('screen.browse'), 'Browse mods', 'a translation with a different shape uses English');
    is(main::phrase('mods.count', count => 2), '2 mods', 'a count translation that drops {count} uses English');
    is(main::phrase('screen.filters'), 'Aide', '...and a good key in the same file is used');
    is_deeply(\@main::PHRASE_SKIPPED, [sort qw(menu_items.search_value shared.cannot_open_path_error mods.count screen.browse text.not_a_real_key)],
        'the skipped keys are recorded');
}
{
    my %good = (%french, 'mods.count' => { one => '{count} module', other => '{count} modules' });
    write_file("$folder/localization.fr.json", language_bytes(\%good));
    main::load_phrases(1);
    is(main::phrase('mods.count', count => 2), '2 modules', 'a good count translation is used');
    is(main::phrase('mods.count', count => 1), '1 module', '...in each form');
}

# The other languages are in the languages folder of the data folder, unless a test sets another folder.
{
    local $ENV{H2_LANGUAGE_DIR} = '';
    like(main::phrase_folder(1), qr{/Library/Application Support/h2macmods/languages\z}, 'other languages are in the data folder');
    like(main::phrase_folder(1), qr{^\Q$ENV{HOME}\E/}, '...under the home folder');
    unlike(main::phrase_folder(0), qr{/languages\z}, 'the English file is beside the app');
}

# ---- English is required ----
$ENV{H2_LANGUAGE} = 'en';
write_file("$folder/localization.en.json", '{');
ok(!eval { main::load_phrases(1); 1 }, 'a damaged English file stops the app');
like($@, qr/damaged/, '...and says the file is damaged');
ok(!-e "$root/changed", '...before the app changes any data');

write_file("$folder/localization.en.json", '');
ok(!eval { main::load_phrases(1); 1 }, 'an empty English file stops the app');
like($@, qr/empty/, '...and says the file is empty');

write_file("$folder/localization.en.json", '{"a": ["b"]}');
ok(!eval { main::load_phrases(1); 1 }, 'English text with a wrong shape stops the app');
for my $bad ('{"a.b": "x"}', '{"A": "x"}', '{"a": {"B": "x"}}', '{"a": null}', '{}', '{"a": {}}', '[]', '{"a": {"one": "x", "other": ["y"]}}') {
    write_file("$folder/localization.en.json", $bad);
    ok(!eval { main::load_phrases(1); 1 }, "English text $bad stops the app");
}

unlink "$folder/localization.en.json" or die $!;
ok(!eval { main::load_phrases(1); 1 }, 'a missing English file stops the app');
like($@, qr/missing/, '...and says the file is missing');

write_file("$folder/real.json", read_file("$repo/localization.en.json"));
symlink "$folder/real.json", "$folder/localization.en.json" or die $!;
ok(!eval { main::load_phrases(1); 1 }, 'a linked English file stops the app');
like($@, qr/link/, '...and says the file is a link');
unlink "$folder/localization.en.json" or die $!;

# A release has the English text inside the app file.
{
    local $main::EMBEDDED_ENGLISH = read_file("$repo/localization.en.json");
    ok(eval { main::load_phrases(1); 1 }, 'the app uses the English text inside it, with no file beside it');
    is(main::phrase('screen.browse'), 'Browse mods', '...and the text is correct');
    write_file("$folder/localization.en.json", '{"screen": {"mods": "Changed"}}');
    main::load_phrases(1);
    is(main::phrase('screen.browse'), 'Browse mods', 'a file beside the app does not replace the text inside it');
    unlink "$folder/localization.en.json" or die $!;
    local $main::EMBEDDED_ENGLISH = '{';
    ok(!eval { main::load_phrases(1); 1 }, 'damaged English text inside the app stops the app');
    like($@, qr/damaged/, '...and says it is damaged');
    $main::EMBEDDED_ENGLISH = '';
    ok(!eval { main::load_phrases(1); 1 }, 'empty English text inside the app stops the app');
}

# ---- A bad other language does not stop the app ----
write_file("$folder/localization.en.json", read_file("$repo/localization.en.json"));
$ENV{H2_LANGUAGE} = 'fr';
unlink "$folder/localization.fr.json" or die $!;
symlink "$folder/real.json", "$folder/localization.fr.json" or die $!;
ok(eval { main::load_phrases(1); 1 }, 'a linked other language does not stop the app');
is(main::phrase('screen.browse'), 'Browse mods', '...and the app uses English');

unlink "$folder/localization.fr.json" or die $!;
write_file("$folder/localization.fr.json", '');
ok(eval { main::load_phrases(1); 1 }, 'an empty other language does not stop the app');
is(main::phrase('screen.browse'), 'Browse mods', '...and the app uses English');

write_file("$folder/localization.fr.json", '{');
ok(eval { main::load_phrases(1); 1 }, 'a damaged other language does not stop the app');
is(main::phrase('screen.browse'), 'Browse mods', '...and the app uses English');

unlink "$folder/localization.fr.json" or die $!;
ok(eval { main::load_phrases(1); 1 }, 'a missing other language does not stop the app');
is(main::phrase('screen.browse'), 'Browse mods', '...and the app uses English');

done_testing();
