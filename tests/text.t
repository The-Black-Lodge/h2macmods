# Checks for the text rules, then uses them on all the project's text.
use strict;
use warnings;
use utf8;
use Test::More;
use Encode ();
use JSON::PP ();
use SafeTest qw(setup write_file read_file);
use TextCheck qw(check_markdown check_code);

binmode Test::More->builder->$_, ':encoding(UTF-8)' for qw(output failure_output todo_output);

my $root = setup();
my $repo = $INC{'TextCheck.pm'} =~ s{/tests/lib/TextCheck\.pm\z}{}r;
my $long = join(' ', ('word') x 26) . '.';
my $step = '1. ' . join(' ', ('word') x 21) . '.';

# ---- Each kind of problem ----
sub finds { my ($text, $pattern, $name, @options) = @_; like(join("\n", check_markdown($text, @options)), $pattern, $name) }
sub allows { my ($text, $name, @options) = @_; is_deeply([check_markdown($text, @options)], [], $name) }

finds("One \x{2014} two.", qr/^1: a long dash/, 'finds em dashes');
finds("Good.\n\nDo not. You can't.", qr/^3: a contraction: can't/, 'finds contractions and their line');
finds("It\x{2019}s here.", qr/contraction/, 'finds contractions with curly marks');
finds($long, qr/long sentence \(26 words/, 'finds long sentences');
finds($step, qr/long sentence \(21 words/, 'steps have a shorter limit');
finds("| Good | $long |", qr/long sentence/, 'checks each table cell');
finds('See [this](missing.md).', qr/broken link: missing\.md/, 'finds broken links', folder => $root);
finds("```sh\n./missing --now\n```", qr/^2: a command that does not exist/, 'finds bad commands', root => $root);
finds('Other text.', qr/missing warning/, 'finds missing warnings', warnings => ['Make a backup']);
finds("```sh\nls", qr/no end/, 'finds a code block with no end');

# ---- Text it must leave alone ----
write_file("$root/there.md", '');
write_file("$root/run", '');
chmod 0755, "$root/run";
allows("Run `don't \x{2014} stop`. The mod's name.", 'code and possessives');
allows("```\nIt's fine \x{2014} $long\n```", 'code blocks');
allows("[there](there.md#part), [site](https://example.com/a), [part](#part)", 'good links', folder => $root);
allows("```sh\nNO_COLOR=1 ./run\n```", 'good commands', root => $root);
allows("Select \"Don't Open\" now.", 'allowed text', allowed => [q{Don't Open}]);
allows("Make a\nbackup now.", 'a warning on two lines', warnings => ['Make a backup']);

like(join("\n", check_code(qq{my \$x = 1;\ndie "It can't start";})), qr/^2: a contraction/, 'finds contractions in app text');
like(join("\n", check_code(qq{print '$long';})), qr/long sentence/, 'finds long sentences in app text');
is_deeply([check_code(qq{# It can't \x{2014} a comment\nprint "It cannot start.";})], [], 'comments are not app text');

# ---- The project's text ----
my %warnings = (
    'SECURITY.md' => ['Warning: do not put a security problem in a public issue or on Discord.'],
    'docs/reference.md' => ['Warning: make a backup of your saves before you disable a mod.'],
    'docs/release-data.md' => ['Before you use the installer, make sure that you trust its source.'],
    'docs/draft-guide.md' => [
        'Warning: make a backup of your saves before you disable a mod.',
        'Do not put it on the wiki before Jowday approves it.',
        'Before you use the installer, make sure that you trust its source.',
    ],
    'docs/volunteer-instructions.md' => [
        'Do not bypass **Malware Detected**.',
        'Turn **Steam Cloud off** for that profile before you install mods.',
    ],
);
my %allowed = (
    # These are examples of text that breaks the rules.
    'docs/writing-style.md' => [q{not "don't"}],
);
for my $path ('README.md', 'SECURITY.md', 'CLAUDE.md', 'CONTEXT.md', map { s{^\Q$repo\E/}{}r } glob(qq{"$repo/docs/*.md"}), glob(qq{"$repo/docs/agents/*.md"})) {
    my $text = Encode::decode('UTF-8', read_file("$repo/$path"), Encode::FB_CROAK());
    my ($folder) = "$repo/$path" =~ m{^(.*)/};
    my @problems = check_markdown($text, folder => $folder, root => $repo,
        warnings => $warnings{$path}, allowed => $allowed{$path});
    is_deeply(\@problems, [], $path) or diag(join "\n", map { "$path:$_" } @problems);
}
for my $path (qw(h2macmods run-tests), map { s{^\Q$repo\E/}{}r } glob(qq{"$repo/lib/*.pl"})) {
    my @problems = check_code(Encode::decode('UTF-8', read_file("$repo/$path"), Encode::FB_CROAK()));
    is_deeply(\@problems, [], $path) or diag(join "\n", map { "$path:$_" } @problems);
}
{
    my $phrases = JSON::PP->new->utf8->decode(read_file("$repo/localization.en.json"));
    my @problems;
    my $count = 0;
    # A group holds texts and other groups. A count text is a group with only "one" and "other".
    my $walk;
    $walk = sub {
        my ($node, $path) = @_;
        for my $name (sort keys %$node) {
            my $value = $node->{$name};
            my $key = length $path ? "$path.$name" : $name;
            if (ref $value eq 'HASH' && join(',', sort keys %$value) ne 'one,other') { $walk->($value, $key); next }
            for my $text (ref $value eq 'HASH' ? @{$value}{qw(one other)} : ($value)) {
                $count++;
                push @problems, map { "$key: $_" } check_markdown($text);
            }
        }
    };
    $walk->($phrases, '');
    cmp_ok($count, '>', 500, 'the style check reads every text in the language file');
    is_deeply(\@problems, [], 'localization.en.json') or diag(join "\n", @problems);
}

done_testing();
