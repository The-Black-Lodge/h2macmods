# The GitHub report form and the security instructions.
use strict;
use warnings;
use Test::More;
use CPAN::Meta::YAML ();
use SafeTest qw(setup read_file);
use TextCheck qw(check_markdown);

setup();
my $repo = $INC{'TextCheck.pm'} =~ s{/tests/lib/TextCheck\.pm\z}{}r;
sub load { my ($path) = @_; my $yaml = CPAN::Meta::YAML->read_string(read_file("$repo/.github/ISSUE_TEMPLATE/$path")); ok($yaml && @$yaml == 1, "$path can be read"); return $yaml->[0] }
my ($form, $config) = map { load($_) } 'report.yml', 'config.yml';
my $app = read_file("$repo/h2macmods");

# ---- Fields ----
my @fields = grep { $_->{id} } @{ $form->{body} };
my %field  = map { $_->{id} => $_ } @fields;
is(scalar keys %field, scalar @fields, 'every field has its own ID');
sub required { my ($field) = @_; return $field->{type} eq 'checkboxes' ? $field->{attributes}{options}[0]{required} eq 'true' : $field->{validations}{required} eq 'true' }
is(join(' ', sort map { $_->{id} } grep { required($_) } @fields), 'again error minimum project public result steps type versions', 'asks for everything that is needed');
is(join(' ', sort map { $_->{id} } grep { !required($_) } @fields), 'line tester', 'the troubleshooting line and tester name are optional');
is_deeply($field{project}{attributes}{options}, ['h2macmods', 'h2macos', 'I do not know'], 'has all three project choices');
ok((grep { $_ eq 'Accessibility request' } @{ $field{type}{attributes}{options} }), 'people can ask for accessibility features');
ok(!grep({ $_->{type} !~ /^(?:markdown|dropdown|textarea|input|checkboxes)$/ } @{ $form->{body} }), 'every field has a type that GitHub knows');
ok(!grep({ !$_->{attributes}{label} } @fields), 'every field has a label');
for my $field (grep { $_->{type} eq 'dropdown' } @fields) {
    my %seen;
    ok(!grep({ ref || !length || $seen{$_}++ || /^none$/i } @{ $field->{attributes}{options} }), "$field->{id}: the choices are different, and GitHub allows them");
}

# ---- Sample reports ----
my %sample = (type => 'Problem with a mod', project => 'I do not know', versions => 'h2macmods 0.1.0', steps => '1. Start the game.', result => 'The menu did not open.',
    error => 'None', again => 'Always', minimum => 'I did not do this test', public => 1);
sub accepts {
    my (%report) = @_;
    for my $field (@fields) {
        my $answer = $report{ $field->{id} };
        return 0 if required($field) && !length($answer // '');
        return 0 if length($answer // '') && $field->{type} eq 'dropdown' && !grep { $_ eq $answer } @{ $field->{attributes}{options} };
    }
    return 1;
}
ok(accepts(%sample), 'a report works without a troubleshooting line or tester name');
ok(accepts(%sample, line => 'H2M1.sample', tester => 'A tester'), '...and with them');
ok(accepts(%sample, project => $_), "...for $_") for @{ $field{project}{attributes}{options} };
ok(accepts(%sample, type => 'Accessibility request', again => 'This does not apply', minimum => 'This is not about a mod'), 'an accessibility request works');
ok(!accepts(%sample, $_ => ''), "a report needs: $_") for sort keys %sample;

# ---- Warnings and links ----
my $start = $form->{body}[0]{attributes}{value};
like($start, qr/\A\*\*Warning: this report is public\. Do not include private data\./, 'the warning about public data comes first');
like($start, qr/Do not add logs, saves/, '...and says not to add logs or saves');
like($start, qr/Do not use this form for a security problem/, '...or security problems');
like($field{line}{attributes}{description}, qr/Examine all its data.*do not have to/, 'the troubleshooting line has its own warning');
like($field{public}{attributes}{options}[0]{label}, qr/is public\. I examined it/, 'people have to confirm this');
my $all = join "\n", map { $_->{attributes}{value} || '' } @{ $form->{body} };
like($all, qr/One report or vote cannot change the status/, 'one report cannot change a status');
like($all, qr/not tested with screen readers/, 'it says that screen readers were not tested');
is($config->{blank_issues_enabled}, 'false', 'the website always uses the form');
my ($discord) = $app =~ /discord\s*=> '([^']+)'/;
is($config->{contact_links}[0]{url}, $discord, 'Discord is for help, with the same link as the app');

my $security = read_file("$repo/SECURITY.md");
like($security, qr{https://github\.com/The-Black-Lodge/h2macmods/security/advisories/new}, 'security reports have a private page');
like($security, qr/\Q$discord\E.*Do not include the details/s, '...and a safe choice if it is not available');
for my $text ($all, $security, map({ $_->{attributes}{description} || '' } @fields)) {
    my @bad = grep { !m{\Ahttps://(?:discord\.gg/KuMbyrN|github\.com/The-Black-Lodge/h2macmods/(?:blob/main/SECURITY\.md|security/advisories/new|issues/new\?template=report\.yml))\z} } $text =~ m{(https?://[^\s)]+)}g;
    is_deeply(\@bad, [], 'every link is one of ours');
}

# ---- Text ----
my @text = ($form->{name}, $form->{description}, map({ @$_{qw(name about)} } @{ $config->{contact_links} }));
for my $item (map { $_->{attributes} } @{ $form->{body} }) {
    push @text, grep { defined && !ref } @$item{qw(value label description)};
    push @text, map { ref ? $_->{label} : $_ } @{ $item->{options} || [] };
}
my @problems = map { check_markdown($_) } @text;
is_deeply(\@problems, [], 'the text follows the writing style') or diag(join "\n", @problems);

done_testing();
