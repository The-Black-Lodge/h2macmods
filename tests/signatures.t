# Signed release data. The keys are made in this test's temporary folder, and never leave it.
use strict;
use warnings;
use Test::More;
use Digest::SHA ();
use File::Path ();
use JSON::PP ();
use SafeTest qw(setup load_app make_command read_file write_file guard_path tree);

my $root = setup();
my $home = "$root/home";
File::Path::make_path("$home/Library/Application Support");
write_file("$home/.ssh/id_ed25519", 'not a real key');
my $ssh_before = tree("$home/.ssh");
# The real ssh-keygen, but it also records its arguments and environment.
load_app(ssh_keygen => make_command('ssh-keygen', qq{
    open my \$log, '>', '$root/used' or exit 9;
    print {\$log} join(' ', \@ARGV), "\\n", map({ "\$_=\$ENV{\$_}\\n" } sort keys %ENV);
    close \$log;
    exec '/usr/bin/ssh-keygen', \@ARGV;
}));
my $data = "$home/Library/Application Support/h2macmods";

sub run_ok { my (@command) = @_; my $out = "$root/tmp/out"; my $pid = fork; if (!$pid) { open STDOUT, '>', $out; open STDERR, '>&', \*STDOUT; exec @command; } waitpid $pid, 0; return $? == 0 }
my %public;
sub make_key {
    my ($name, @type) = @_;
    my $path = guard_path("$root/keys-$name");
    run_ok('/usr/bin/ssh-keygen', '-q', (@type ? @type : ('-t', 'ed25519')), '-N', '', '-C', '', '-f', $path) or die "Can't make a test key\n";
    ($public{$name}) = read_file("$path.pub") =~ /^(\S+ \S+)/;
}
sub sign {
    my ($json, $key, $namespace) = @_;
    my $path = guard_path("$root/tmp/to-sign");
    unlink $path, "$path.sig";
    write_file($path, $json);
    run_ok('/usr/bin/ssh-keygen', '-q', '-Y', 'sign', '-f', "$root/keys-$key", '-n', $namespace || 'h2macmods-release', $path) or die "Can't sign\n";
    return "H2-SIGNED-1\n" . read_file("$path.sig") . $json;
}
make_key($_) for qw(release backup stranger);
make_key('rsa', '-t', 'rsa', '-b', '2048');

my $encode = JSON::PP->new->utf8->canonical;
sub release {
    my ($version, %extra) = @_;
    my $project = delete $extra{project} || 'h2macmods';
    return { version => $version, type => $version =~ /-/ ? 'test' : 'final', commit => 'a' x 40, sha256 => 'b' x 64, size => 10,
        url => "https://github.com/The-Black-Lodge/$project/releases/download/v$version/$project", %extra };
}
sub list { my (%extra) = @_; return { project => 'h2macmods', format => 1, number => 5, date => '2026-12-31', releases => [release('0.1.0')], %extra } }
sub signed { my ($list, $key) = @_; return sign($encode->encode($list), $key || 'release', "$list->{project}-release") }
sub error { my ($bytes, $project) = @_; return eval { main::read_release_data($bytes, $project || 'h2macmods'); 1 } ? 'no error' : $@ }

# ---- The app as it is now ----
is_deeply(\@main::RELEASE_KEYS, [], 'there are no release keys yet, and no test keys');
my $good = signed(list());
like(error($good), qr/does not have the release keys/, '...so the app rejects all signed data');
{
    local @ENV{qw(H2_RELEASE_KEYS RELEASE_KEYS H2_TEST)} = ($public{release}) x 3;
    like(error($good), qr/does not have the release keys/, "the environment can't add a key");
}
my $source = read_file($INC{'SafeTest.pm'} =~ s{tests/lib/SafeTest\.pm\z}{h2macmods}r);
unlike($source, qr/PRIVATE KEY|H2_TEST/, 'the app has no private key or test option');

# ---- Good signatures ----
@main::RELEASE_KEYS = @public{qw(release backup)};
for my $key (qw(release backup)) {
    my ($found, $number, $date) = main::read_release_data(signed(list(), $key), 'h2macmods');
    is_deeply([$found->{releases}[0]{version}, $number, $date], ['0.1.0', 5, '2026-12-31'], "the $key key works");
}
my ($arguments, @environment) = split /\n/, read_file("$root/used");
like($arguments, qr/^-Y verify -f \Q$data\E\S* -I h2-release -n h2macmods-release -s \Q$data\E/, "ssh-keygen only uses the app's own files") or diag($arguments);
is_deeply([sort grep { !/^(?:__CF|VERSIONER|PERL)/ } @environment], ['HOME=/var/empty', 'PATH=/usr/bin:/bin'], "...without the user's home folder or environment");
is_deeply(tree("$home/.ssh"), $ssh_before, "...and doesn't change the user's keys");
is_deeply([grep { !m{^/downloads/$} } keys %{ tree($data) }], [], '...and its temporary files are deleted');

# ---- Bad signatures ----
my $json = $encode->encode(list());
my %bad = (
    'a different key'        => sign($json, 'stranger'),
    'the wrong kind of key'  => sign($json, 'rsa'),
    'a different project'    => sign($json, 'release', 'h2macos-release'),
    'a different use'        => sign($json, 'release', 'file'),
    'changed data'           => $good =~ s/0\.1\.0/0.1.1/r,
    'a changed number'       => $good =~ s/"number":5/"number":9/r,
    'added data'             => "$good ",
    'missing data'           => substr($good, 0, -1),
    'a changed signature'    => $good =~ s/(SIGNATURE-----\n.{80})(.)/$1 . ($2 eq 'A' ? 'B' : 'A')/ser,
    'a swapped signature'    => do { my ($other) = signed(list(number => 6)) =~ /(-----BEGIN.*END SSH SIGNATURE-----\n)/s; "H2-SIGNED-1\n$other$json" },
);
for my $name (sort keys %bad) {
    like(error($bad{$name}), qr/signature is not correct/, "rejects $name");
}
for my $bytes ('', 'x', $json, "H2-SIGNED-2\n" . substr($good, 12), "H2-SIGNED-1\n$json", "x$good",
    "H2-SIGNED-1\n-----BEGIN SSH SIGNATURE-----\n" . 'A' x 3000 . "\n-----END SSH SIGNATURE-----\n$json") {
    like(error($bytes), qr/not complete/, 'rejects data with no correct signature: ' . substr $bytes =~ s/\s+/ /gr, 0, 20);
}
like(error($good . 'x' x (8 * 1024 * 1024)), qr/too large/, 'rejects data that is too large');
like(error($good, 'other'), qr/project name/, 'rejects an unknown project');
ok(error(sign('{broken', 'stranger')) !~ /damaged/, 'bad signatures stop before the data is read');
for my $key ("ssh-rsa $public{release}", "$public{release}\nh2-release *", '', "cert-authority $public{release}", $public{rsa}) {
    local @main::RELEASE_KEYS = ($public{release}, $key);
    like(error($good), qr/release keys.*not correct/, 'a key in the wrong format stops everything');
}
for my $code ('exit 1;', 'kill "KILL", $$;') {
    local $main::COMMANDS{ssh_keygen} = make_command('broken', $code);
    like(error($good), qr/signature is not correct/, "ssh-keygen must succeed: $code");
}
{
    local $main::COMMANDS{ssh_keygen} = "$root/bin/missing";
    like(error($good), qr/signature is not correct/, '...and it must be there');
}

# ---- The right project ----
my $loader = { %{ list() }, project => 'h2macos', releases => [release('0.2.0', project => 'h2macos',
    dylib_sha256 => 'c' x 64, min_h2macmods => '0.1.0', extra => ['ok'])],
    games => [{ h2macos => '0.2.0', depot => '1145355', manifest => '123', result => 'works', build => '100', game_version => '1.0' }],
    originals => [{ depot => '1145355', manifest => '123', size => 1000, sha256 => 'd' x 64 }],
};
is(error(signed($loader), 'h2macos'), 'no error', 'data for h2macos works, with tested games and originals');
like(error(signed($loader), 'h2macmods'), qr/signature is not correct/, "...but not as h2macmods data");
like(error(sign($encode->encode($loader), 'release', 'h2macmods-release')), qr/different project/, '...even if it was signed for the wrong project');
my $bad_game = { %{ $loader }, games => [{ h2macos => '0.2.0', depot => '1145355', manifest => '123', result => 'does_not_work' }] };
like(error(signed($bad_game), 'h2macos'), qr/reason/, 'a does_not_work game needs a reason');
my $bad_orig = { %{ $loader }, originals => [{ depot => '1', manifest => '2', size => 1, sha256 => 'd' x 64 },
    { depot => '1', manifest => '2', size => 2, sha256 => 'e' x 64 }] };
like(error(signed($bad_orig), 'h2macos'), qr/more than once/, 'duplicate originals are rejected');
my $wrong_dylib = { %{ list() }, project => 'h2macos', releases => [release('0.2.0', project => 'h2macos', dylib_sha256 => 'zz')] };
like(error(signed($wrong_dylib), 'h2macos'), qr/dylib checksum/, 'a bad dylib checksum is rejected');

# ---- Bad data with a good signature ----
for my $test (
    [qr/damaged/, 'x'], [qr/damaged/, '[]'],
    map({ [qr/newer version of h2macmods/, list(format => $_)] } 2, 100),
    map({ [qr/format/, list(format => $_)] } 0, 'x', undef, [1]),
    map({ [qr/number/, list(number => $_)] } 0, -1, 1.5, '01', 'x', undef, {}),
    map({ [qr/date/, list(date => $_)] } '2026', "2026-01-01\n", undef),
    map({ [qr/list of releases/, list(releases => $_)] } undef, {}, 'x', [(release('0.1.0')) x 1001]),
    map({ [qr/a release is damaged/, list(releases => [release('0.1.0'), $_])] } undef, 'x', []),
    map({ [qr/a version is not correct/, list(releases => [{ %{ release('0.1.0') }, version => $_ }])] } '1', '1.0', 'v1.0.0', '1.0.0+1', '01.0.0', "1.0.0\n", undef, []),
    [qr/more than once/, list(releases => [release('0.1.0'), release('0.1.0')])],
    map({ [qr/type/, list(releases => [release(@$_)])] } ['0.1.0', type => 'test'], ['0.1.0-test.1', type => 'final'], ['0.1.0-dev', type => ''], ['0.1.0-test'], ['0.1.0-test.0'], ['0.1.0-beta.1']),
    map({ [qr/commit/, list(releases => [release('0.1.0', commit => $_)])] } 'a' x 39, 'A' x 40, undef),
    map({ [qr/checksum/, list(releases => [release('0.1.0', sha256 => $_)])] } 'b' x 63, 'B' x 64, undef, []),
    map({ [qr/size/, list(releases => [release('0.1.0', size => $_)])] } 0, -1, 1.5, '1e3', 256 * 1024 * 1024 + 1, undef),
    map({ [qr/address/, list(releases => [release('0.1.0', url => $_)])] } undef, 'http://github.com/The-Black-Lodge/h2macmods/releases/download/v0.1.0/x',
        map({ "https://github.com/$_" } 'Other/h2macmods/releases/download/v0.1.0/x', 'The-Black-Lodge/h2macos/releases/download/v0.1.0/x',
            'The-Black-Lodge/h2macmods/releases/download/v0.2.0/x', 'The-Black-Lodge/h2macmods/releases/download/v0.1.0/../x',
            'The-Black-Lodge/h2macmods/releases/download/v0.1.0/', 'The-Black-Lodge/h2macmods/releases/download/v0.1.0/x?y')),
    map({ [qr/problem/, list(releases => [release('0.1.0', bad => $_)])] } undef, '', ' ', [], 'x' x 501),
) {
    my ($pattern, $value) = @$test;
    my $text = ref $value ? $encode->encode($value) : $value;
    like(error(sign($text, 'release')), $pattern, 'rejects signed data: ' . substr $text, 0, 60);
}

# ---- Older data ----
{
    no warnings 'once';
    $main::LISTS{app} = { name => 'release data', max => 8 * 1024 * 1024, old => 1, format => 1, numbered => 1, keep => 1,
        read => sub { main::read_release_data($_[0], 'h2macmods') } };
}
my $state = main::new_state(data_root => $data, cache_root => "$home/cache");
sub save { my ($list) = @_; my $bytes = signed($list); my (undef, $number) = main::read_release_data($bytes, 'h2macmods'); return eval { main::save_list($state, 'app', $bytes, $number, 5); 1 } ? 'saved' : $@ }
is(save(list(number => 5)), 'saved', 'saves the first data');
like(save(list(number => 4)), qr/older/, 'rejects older data, even with a good signature');
like(save(list(number => 5, date => '2027-01-01')), qr/changed, but its number did not/, '...and changed data with the same number');
is(save(list(number => 6, releases => [release('0.1.0', bad => 'It can lose mods.')])), 'saved', 'newer data can mark a release as bad');
my $saved = main::load_saved_list($state, 'app');
is($saved->{data}{releases}[0]{bad}, 'It can lose mods.', 'saved data loads');
{
    local @main::RELEASE_KEYS = ($public{backup});
    ok(!main::load_saved_list($state, 'app'), '...but its signature is checked each time');
}
delete $main::LISTS{app};

# ---- Version order ----
my @order = qw(0.0.1 0.1.0-1 0.1.0-2 0.1.0-11 0.1.0-dev 0.1.0-test 0.1.0-test.1 0.1.0-test.2 0.1.0-test.10 0.1.0-test.10.1 0.1.0-test.x
    0.1.0 0.1.1 0.2.0 0.10.0 1.0.0-alpha 1.0.0 10.0.0);
my @wrong;
for my $x (0 .. $#order) {
    for my $y (0 .. $#order) {
        push @wrong, "$order[$x] $order[$y]" if main::compare_versions($order[$x], $order[$y]) != ($x <=> $y);
    }
}
is_deeply(\@wrong, [], 'versions are in SemVer order');
ok(!main::parse_version($_), 'not a version: ' . ($_ =~ s/\n/ /r)) for '', '1', '1.2', '1.2.3.4', '1.2.3-', '1.2.3-a..b', '1.2.3-01', '01.2.3',
    '1.2.3+1', "1.2.3\n", '1.2.1234567890', '1.2.3-' . 'a' x 100;
is(main::release_type($main::APP_VERSION), '', 'a copy from the repository is not a release');

# ---- What to offer ----
sub offer {
    my ($installed, $app, @versions) = @_;
    my $found = main::release_to_offer({ releases => [map { ref ? $_ : release($_) } @versions] }, $installed, $app);
    return $found ? $found->{version} : 'none';
}
my @all = qw(0.1.0-test.1 0.1.0-test.2 0.1.0 0.2.0-test.1);
my $bad_release = release('0.3.0', bad => 'A problem');
is(offer('0.1.0', '0.1.0', @all), 'none', 'a final build never offers a test build');
is(offer(undef, '0.1.0', @all), '0.1.0', '...even if nothing is installed');
is(offer('0.1.0-test.1', '0.1.0', @all), '0.1.0', '...or if a test build of h2macos is');
is(offer(undef, '0.1.0', '0.1.0-test.1'), 'none', '...or if there is nothing else');
is(offer(undef, '0.1.0-dev', '0.1.0-test.1'), 'none', 'neither does a copy from the repository');
is(offer('0.1.0-test.1', '0.1.0-test.1', @all[0, 1]), '0.1.0-test.2', 'a test build offers a newer test build');
is(offer('0.1.0-test.2', '0.1.0-test.2', @all[0 .. 2]), '0.1.0', '...or the final release');
is(offer('0.1.0', '0.1.0-test.1', @all), '0.2.0-test.1', '...for either project');
is(offer('0.2.0', '0.1.0', @all), 'none', 'an older version is never offered');
is(offer('0.1.0', '0.1.0', '0.1.0'), 'none', 'neither is the same one');
is(offer('0.1.0', '0.1.0', '0.1.0', '0.2.0', $bad_release), '0.2.0', 'a bad release is never offered');
is(offer('0.3.0', '0.3.0', '0.2.0', $bad_release), 'none', '...and nothing goes back to an older version automatically');
is(main::release_problem({ releases => [$bad_release] }, '0.3.0'), 'A problem', 'users of a bad release can be warned');
is(main::release_problem({ releases => [$bad_release] }, '0.2.0'), undef, '...but not users of other versions');

# ---- Downloaded files ----
my $file = write_file("$home/file", '0123456789');
my $right = release('0.1.0', size => 10, sha256 => Digest::SHA::sha256_hex('0123456789'));
ok(main::check_release_file($file, $right), 'the right file is accepted');
symlink $file, "$home/link" or die $!;
for my $test (['different contents', write_file("$home/other", '0123456780')], ['a different size', write_file("$home/long", '01234567890')],
    ['a link', "$home/link"], ['a folder', $home], ['nothing', "$home/missing"]) {
    ok(!eval { main::check_release_file($test->[1], $right); 1 }, "rejects $test->[0]");
}

# ---- The screen ----
for my $version ('0.1.0-test.3', '0.1.0', '0.1.0-dev') {
    local $main::APP_VERSION = $version;
    my ($line) = grep { $_->{id} eq 'version' } main::menu_items(main::new_state(data_root => $data, cache_root => "$home/cache"));
    is($line->{text}, "h2macmods $version" . ($version =~ /test/ ? ' (TEST BUILD)' : ''), "shows the version: $version");
}

done_testing();
