# Compatibility list: parse results and select a status. No internet, Steam, or game.
use strict;
use warnings;
use Test::More;
use Cwd ();
use File::Basename ();
use JSON::PP ();
use SafeTest qw(setup load_app write_file);

my $root = setup();
load_app();
sub error { my ($code) = @_; return eval { $code->(); 1 } ? 'no error' : $@ }
sub encode { return JSON::PP->new->utf8->canonical->encode($_[0]) }
sub entry {
    my (%extra) = @_;
    return {
        mod => 'A-Mod', version => '1.0.0', status => 'works', reason => 'Main features worked.',
        check => 'tested', date => '2026-01-10', hell2pomegranate => '0.1.0', game => { depot => '1145355', manifest => '100' },
        %extra,
    };
}
sub compat_bytes {
    my (@results) = @_;
    return encode({ format => 1, number => 5, date => '2026-01-15', results => \@results });
}
sub parse_compat { return (main::read_compatibility($_[0]))[0] }
sub status {
    my (%args) = @_;
    return main::compatibility_status(%args);
}

# ---- Reading the list ----
my ($data, $number, $date) = main::read_compatibility(compat_bytes());
is($number, 5, 'reads the list number');
is($date, '2026-01-15', '...and its date');
is_deeply($data->{results}, [], '...and an empty results list');

($data) = main::read_compatibility(compat_bytes(entry()));
is($data->{results}[0]{status}, 'Works', 'maps works to Works');
is($data->{by_mod}{'A-Mod'}[0]{version}, '1.0.0', '...and indexes by mod');

($data) = main::read_compatibility(compat_bytes(entry(status => 'partly_works', problems => ['Dash fails.'])));
is($data->{results}[0]{status}, 'Partly works', 'maps partly_works');
is_deeply($data->{results}[0]{problems}, ['Dash fails.'], '...with known problems');

($data) = main::read_compatibility(compat_bytes(entry(
    status => 'does_not_work', reason => 'Windows library.', game => undef,
)));
is($data->{results}[0]{status}, 'Does not work', 'a tested Does not work can omit the game files');

($data) = main::read_compatibility(compat_bytes({
    mod => 'Tool-App', version => '1.0.0', check => 'scanned', date => '2026-01-10', hell2pomegranate => '0.1.0',
    not_a_game_mod => JSON::PP::true, reason => 'Separate app.',
}));
ok($data->{results}[0]{not_a_game_mod}, 'marks a separate app');

like(error(sub { main::read_compatibility(compat_bytes(entry(status => 'works', hell2pomegranate => undef))) }),
    qr/Cannot read/, 'a result without a Hell2Pomegranate version is rejected');
like(error(sub { main::read_compatibility(compat_bytes(entry(status => 'works', game => undef))) }),
    qr/Cannot read/, 'Works without game files is rejected');
like(error(sub { main::read_compatibility(compat_bytes(entry(), entry())) }),
    qr/duplicate/, 'duplicate entries are rejected');
like(error(sub { main::read_compatibility(encode({ format => 2, number => 1, date => '2026-01-01', results => [] })) }),
    qr/newer version/, 'a too-new format is rejected');
like(error(sub { main::read_compatibility(compat_bytes(entry(links => ['ftp://example.com/x']))) }),
    qr/Cannot read/, 'only http and https links are allowed');
like(error(sub { main::read_compatibility(compat_bytes(entry(mod => '../Evil'))) }),
    qr/Cannot read/, 'a bad mod name is rejected');
like(error(sub { main::read_compatibility(encode({ format => 1, number => 1, date => '2026-01-01', results => ['bad'] })) }),
    qr/Cannot read/, 'a bad entry rejects the full list');
like(error(sub { main::read_compatibility('{') }), qr/Cannot read/, 'damaged JSON is rejected');

# ---- Selecting a status ----
my $game = { depot => '1145355', manifest => '100' };
my $parsed = parse_compat(compat_bytes(
    entry(),
    entry(version => '1.0.0', status => 'partly_works', reason => 'Other test.', problems => ['One feature fails.']),
    entry(version => '0.9.0', status => 'works', reason => 'Older version.'),
    entry(mod => 'Tool-App', version => '1.0.0', status => undef, not_a_game_mod => 1, reason => 'Installer.',
        game => undef),
    entry(mod => 'B-Dep', version => '2.0.0', check => 'scanned', status => 'does_not_work', reason => 'Broken.',
        game => undef),
    entry(mod => 'C-Dep', version => '1.0.0', status => 'partly_works', reason => 'Partial.'),
    entry(
        mod => 'D-Ok', version => '1.0.0', check => 'scanned', status => 'does_not_work', reason => 'Has a replacement.',
        game => undef,
        exceptions => [{ check => 'windows_native', reason => 'h2macos replaces this library.' }],
    ),
    entry(
        mod => 'E-Need', version => '1.0.0', status => 'works', reason => 'Works with a broken need.',
        dependencies => { 'B-Dep' => '2.0.0' },
        exceptions => [{ check => 'dependency', reason => 'Tested without that mod.' }],
    ),
    entry(
        mod => 'G-Fix', version => '1.0.0', status => 'works', reason => 'Replaces the part of C-Dep that fails.',
        dependencies => { 'C-Dep' => '1.0.0' },
        exceptions => [{ check => 'dependency', reason => 'This mod replaces the part that does not work.' }],
    ),
));

my $agree = status(mod => 'A-Mod', version => '1.0.0', list => $parsed, h2macos => '0.1.0', game => $game);
is($agree->{status}, 'Partly works', 'disagreeing matches use the worse status');
like(join(' ', @{ $agree->{warnings} }), qr/two different results/, '...and warn');
is(scalar @{ $agree->{matching} }, 2, '...and keep both matches');

my $exact = status(mod => 'A-Mod', version => '1.0.0', list => $parsed, h2macos => '0.1.0', game => $game);
ok(@{ $exact->{old_results} }, 'older results for other versions are kept for reference');

my $wrong_game = status(
    mod => 'A-Mod', version => '1.0.0', list => $parsed, h2macos => '0.1.0',
    game => { depot => '1145355', manifest => '999' },
);
is($wrong_game->{status}, 'Not tested', 'after a game change, Works and Partly works do not apply');
ok(@{ $wrong_game->{old_results} }, '...and the old results stay for reference');

my $none = status(mod => 'Z-New', version => '1.0.0', list => $parsed, h2macos => '0.1.0', game => $game);
is($none->{status}, 'Not tested', 'a mod with no result is Not tested');

my $no_list = status(mod => 'A-Mod', version => '1.0.0', h2macos => '0.1.0', game => $game);
is($no_list->{status}, 'Not tested', 'with no list, the status is Not tested');

# Automatic checks
my $auto_bad = status(
    mod => 'Z-New', version => '1.0.0', list => $parsed,
    automatic => { does_not_work => [{ check => 'windows_native', reason => 'Found a Windows library.' }] },
);
is($auto_bad->{status}, 'Does not work', 'an automatic check can add Does not work');

my $review = status(
    mod => 'Z-New', version => '1.0.0', list => $parsed,
    automatic => { needs_review => [{ check => 'unclear_lua', reason => 'Could not classify this file.' }] },
);
is($review->{status}, 'Not tested', 'Needs review does not change the status');
ok($review->{needs_review}, '...and is separate');

# Separate apps
my $app = status(mod => 'Tool-App', version => '1.0.0', list => $parsed);
ok($app->{not_a_game_mod}, 'Not a game mod is separate from the four statuses');
is($app->{status}, 'Not tested', '...and does not use Works or Does not work');

# Needed mods
my $need_broken = status(
    mod => 'A-Mod', version => '1.0.0', list => $parsed, h2macos => '0.1.0', game => $game,
    needed => [{
        mod => 'B-Dep', version => '2.0.0',
        result => status(mod => 'B-Dep', version => '2.0.0', list => $parsed),
    }],
);
is($need_broken->{status}, 'Does not work', 'a needed mod that does not work makes this Does not work');
is($need_broken->{caused_by}, 'B-Dep', '...and names that mod');

my $need_part = status(
    mod => 'A-Mod', version => '1.0.0', list => $parsed, h2macos => '0.1.0', game => $game,
    needed => [{
        mod => 'C-Dep', version => '1.0.0',
        result => status(mod => 'C-Dep', version => '1.0.0', list => $parsed, h2macos => '0.1.0', game => $game),
    }],
);
is($need_part->{status}, 'Partly works', 'a needed mod that partly works does not change the status');
like(join(' ', @{ $need_part->{warnings} }), qr/C-Dep partly works/, '...but adds a warning');

my $missing = status(
    mod => 'A-Mod', version => '1.0.0', list => $parsed, h2macos => '0.1.0', game => $game,
    needed => [{ mod => 'Missing-Mod', missing => 1 }],
);
is($missing->{status}, 'Partly works', 'a missing needed mod does not change the status');
like(join(' ', @{ $missing->{setup_problems} }), qr/Missing-Mod/, '...and is a setup problem');

my $hell = status(
    mod => 'A-Mod', version => '1.0.0', list => $parsed, h2macos => '0.1.0', game => $game,
    needed => [{
        mod => 'Hell2Modding-GLOBAL', version => '1.0.0',
        result => { status => 'Does not work' },
    }],
);
is($hell->{status}, 'Partly works', 'Hell2Modding is ignored as a dependency');

my $except_dep = status(
    mod => 'E-Need', version => '1.0.0', list => $parsed, h2macos => '0.1.0', game => $game,
    needed => [{
        mod => 'B-Dep', version => '2.0.0',
        result => status(mod => 'B-Dep', version => '2.0.0', list => $parsed),
    }],
);
is($except_dep->{status}, 'Works', 'an exact dependency exception keeps Works');

my $partly_dep = status(
    mod => 'G-Fix', version => '1.0.0', list => $parsed, h2macos => '0.1.0', game => $game,
    needed => [{
        mod => 'C-Dep', version => '1.0.0',
        result => status(mod => 'C-Dep', version => '1.0.0', list => $parsed, h2macos => '0.1.0', game => $game),
    }],
);
is($partly_dep->{status}, 'Works', 'a dependency exception for a mod that partly works keeps Works');
is_deeply($partly_dep->{warnings}, [], '...and shows no warning for that mod');

my $partly_other = status(
    mod => 'G-Fix', version => '1.0.0', list => $parsed, h2macos => '0.1.0', game => $game,
    needed => [{
        mod => 'C-Dep', version => '1.1.0',
        result => { status => 'Partly works' },
    }],
);
like(join(' ', @{ $partly_other->{warnings} }), qr/C-Dep/, '...but another version of that mod still gets a warning');

# Exception for an automatic check on a Works result
my $with_exception = parse_compat(compat_bytes(entry(
    mod => 'F-Replace', version => '1.0.0', status => 'works', reason => 'Replacement tested.',
    exceptions => [{ check => 'windows_native', reason => 'h2macos replaces this.' }],
)));
my $except_auto = status(
    mod => 'F-Replace', version => '1.0.0', list => $with_exception, h2macos => '0.1.0', game => $game,
    automatic => { does_not_work => [{ check => 'windows_native', reason => 'Windows library.' }] },
);
is($except_auto->{status}, 'Works', 'an exception stops one automatic Does not work');
ok(@{ $except_auto->{exceptions_used} }, '...and records that it was used');
my $other_auto = status(
    mod => 'F-Replace', version => '1.0.0', list => $with_exception, h2macos => '0.1.0', game => $game,
    automatic => {
        does_not_work => [
            { check => 'windows_native', reason => 'Windows library.' },
            { check => 'bytecode', reason => 'Unsupported bytecode.' },
        ],
    },
);
is($other_auto->{status}, 'Does not work', 'an exception does not hide a different automatic problem');

ok(main::is_hell2modding('Hell2Modding-Hell2Modding'), 'detects Hell2Modding packages');
ok(!main::is_hell2modding('Other-Mod'), '...and not other mods');


# ---- How a result was found: scanned or tested ----
sub scanned { return entry(check => 'scanned', status => 'no_problems_found', reason => '', game => undef, hell2pomegranate => '0.1.1', @_) }

($data) = main::read_compatibility(compat_bytes(scanned()));
is($data->{results}[0]{status}, 'No problems found', 'a scan can give No problems found');
is($data->{results}[0]{check}, 'scanned', '...and records that it was scanned');
($data) = main::read_compatibility(compat_bytes(scanned(status => 'partly_works', reason => 'Color presets need Windows.')));
is($data->{results}[0]{status}, 'Partly works', 'a scan can give Partly works with a reason');
like(error(sub { main::read_compatibility(compat_bytes(scanned(status => 'works'))) }),
    qr/Cannot read/, 'a scan cannot give Works');
like(error(sub { main::read_compatibility(compat_bytes(entry(status => 'no_problems_found'))) }),
    qr/Cannot read/, 'a test in the game cannot give No problems found');
like(error(sub { main::read_compatibility(compat_bytes(scanned(game => { depot => '1145355', manifest => '100' }))) }),
    qr/Cannot read/, 'a scan cannot have game files');
like(error(sub { main::read_compatibility(compat_bytes(entry(check => undef))) }),
    qr/Cannot read/, 'a result without a check is rejected');
like(error(sub { main::read_compatibility(compat_bytes(entry(check => 'guessed'))) }),
    qr/Cannot read/, 'an unknown check is rejected');
like(error(sub { main::read_compatibility(compat_bytes(entry(date => undef))) }),
    qr/Cannot read/, 'a result without a date is rejected');
like(error(sub { main::read_compatibility(compat_bytes(scanned(status => 'does_not_work', reason => ''))) }),
    qr/Cannot read/, 'Does not work without a reason is rejected');
like(error(sub { main::read_compatibility(compat_bytes(entry(status => 'partly_works', reason => ' '))) }),
    qr/Cannot read/, 'Partly works without a reason is rejected');
($data) = main::read_compatibility(compat_bytes(scanned(), entry()));
is(scalar @{ $data->{results} }, 2, 'a scanned and a tested result for the same version can both be in the list');

my $both = parse_compat(compat_bytes(
    scanned(mod => 'S-Mod'),
    scanned(mod => 'T-Mod', status => 'does_not_work', reason => 'Windows library.'),
    entry(mod => 'T-Mod', status => 'works', reason => 'Tested in the game.'),
    scanned(mod => 'H-Helper', status => 'partly_works', reason => 'One feature needs a Windows program.',
        exceptions => [{ check => 'windows_native', reason => 'Only that feature uses the Windows program.' }]),
));
my $scan = status(mod => 'S-Mod', version => '1.0.0', list => $both, h2macos => '0.2.0', game => $game);
is($scan->{status}, 'No problems found', 'a scanned result applies with any Hell2Pomegranate version');
is($scan->{check}, 'scanned', '...and says it was scanned');
is($scan->{checked_with}, '0.1.1', '...with the Hell2Pomegranate version of the scan');
is($scan->{checked_on}, '2026-01-10', '...and its date');
my $no_version = status(mod => 'S-Mod', version => '1.0.0', list => $both);
is($no_version->{status}, 'No problems found', '...also when Hell2Pomegranate is not installed');
is(status(mod => 'S-Mod', version => '2.0.0', list => $both)->{status}, 'Not tested', 'a scan applies only to its mod version');

my $tested = status(mod => 'T-Mod', version => '1.0.0', list => $both, h2macos => '0.1.0', game => $game);
is($tested->{status}, 'Works', 'a matching tested result is used before a scanned result');
is($tested->{check}, 'tested', '...and says it was tested');
my $other_setup = status(mod => 'T-Mod', version => '1.0.0', list => $both, h2macos => '0.2.0', game => $game);
is($other_setup->{status}, 'Does not work', 'with another Hell2Pomegranate version, the scanned result is used');
is($other_setup->{check}, 'scanned', '...and says it was scanned');

my $helper = status(
    mod => 'H-Helper', version => '1.0.0', list => $both,
    automatic => { does_not_work => [{ check => 'windows_native', reason => 'Found a Windows program.' }] },
);
is($helper->{status}, 'Partly works', 'a scanned exception keeps Partly works when the app finds the Windows program');
my $uses_helper = status(
    mod => 'S-Mod', version => '1.0.0', list => $both,
    needed => [{ mod => 'H-Helper', version => '1.0.0', result => $helper }],
);
is($uses_helper->{status}, 'No problems found', '...so a mod that needs it is not marked Does not work');

# ---- Tested results that a new Hell2Pomegranate release keeps ----
sub keeps_bytes {
    my ($keeps, @results) = @_;
    return encode({ format => 1, number => 5, date => '2026-01-15', hell2pomegranate_keeps => $keeps, results => \@results });
}
my $kept = parse_compat(keeps_bytes({ '0.1.1' => '0.1.0', '0.1.2' => '0.1.1' },
    scanned(mod => 'K-Mod', status => 'partly_works', reason => 'One feature fails.'),
    entry(mod => 'K-Mod'),
    entry(mod => 'N-Mod'),
    entry(mod => 'N-Mod', hell2pomegranate => '0.1.2', status => 'does_not_work', reason => 'The menu fails.', game => undef),
));
is_deeply($kept->{keeps}, { '0.1.1' => '0.1.0', '0.1.2' => '0.1.1' }, 'reads the releases that keep the tested results of an earlier release');
is_deeply(parse_compat(compat_bytes())->{keeps}, {}, '...and is empty when the list has none');

my $carried = status(mod => 'K-Mod', version => '1.0.0', list => $kept, h2macos => '0.1.2', game => $game);
is($carried->{status}, 'Works', 'a tested result applies with a later release that keeps it, also through more than one release');
is($carried->{check}, 'tested', '...and is used before the scanned result');
is($carried->{checked_with}, '0.1.0', '...and shows the Hell2Pomegranate version of the test');
ok(!@{ $carried->{old_results} } || !grep({ ($_->{check} || '') eq 'tested' } @{ $carried->{old_results} }),
    '...and is not an old result');

my $not_kept = status(mod => 'K-Mod', version => '1.0.0', list => $kept, h2macos => '0.2.0', game => $game);
is($not_kept->{status}, 'Partly works', 'a release that does not keep the results uses the scanned result');
my $earlier = status(mod => 'K-Mod', version => '1.0.0', list => $kept, h2macos => '0.0.9', game => $game);
is($earlier->{status}, 'Partly works', 'a tested result does not apply to an earlier release');

my $newer_test = status(mod => 'N-Mod', version => '1.0.0', list => $kept, h2macos => '0.1.2', game => $game);
is($newer_test->{status}, 'Does not work', 'a test with the nearer release replaces a kept test of an earlier release');
is(scalar @{ $newer_test->{matching} }, 1, '...and the earlier test does not apply');
is(scalar(grep { ($_->{check} || '') eq 'tested' } @{ $newer_test->{old_results} }), 1, '...and stays for reference');
is(status(mod => 'N-Mod', version => '1.0.0', list => $kept, h2macos => '0.1.1', game => $game)->{status}, 'Works',
    '...but it still applies to the releases before that test');

for my $bad (
    ['not a hash', ['0.1.0']],
    ['a bad version', { '0.1.1' => '../0.1.0' }],
    ['a release that keeps itself', { '0.1.1' => '0.1.1' }],
    ['a loop', { '0.1.1' => '0.1.2', '0.1.2' => '0.1.1' }],
) {
    like(error(sub { main::read_compatibility(keeps_bytes($bad->[1])) }), qr/Cannot read/, "hell2pomegranate_keeps with $bad->[0] is rejected");
}

# ---- The list in the repository, which the app downloads ----
{
    my $list = Cwd::realpath(File::Basename::dirname(__FILE__) . '/../data/compatibility.json');
    open my $fh, '<:raw', $list or die $!;
    local $/;
    my $bytes = <$fh>;
    close $fh;
    my ($app_list) = eval { main::read_compatibility($bytes) };
    ok($app_list, 'the app reads every entry of data/compatibility.json') or diag($@);
    no warnings 'once';    # %LISTS comes from the app file.
    is($main::LISTS{compatibility}{url}, 'https://raw.githubusercontent.com/The-Black-Lodge/h2macmods/main/data/compatibility.json',
        'the app downloads the list from the main branch of the repository');
    ok(!defined &main::load_app_compatibility, '...and has no copy of the list inside the app');

    my $state = main::new_state(root => "$root/download");
    $state->{all} = main::prepare_rows([SafeTest::package_data('S-Late')]);
    main::update_lists($state);
    is($state->{all}[0]{compat_result}, undef, 'before the list arrives, a mod is Not tested');
    main::use_list($state, 'compatibility', { data => parse_compat(compat_bytes(scanned(mod => 'S-Late'))), number => 9, date => '2026-02-01', source => 'new' });
    is($state->{all}[0]{compat_result}{status}, 'No problems found', 'a list that arrives after the mod list changes the C column');
}


# ---- Maintainer list check (COMP-07) ----
{
    my $script = Cwd::realpath(File::Basename::dirname(__FILE__) . '/../check-compatibility');
    my $sample = Cwd::realpath(File::Basename::dirname(__FILE__) . '/../data/compatibility.json');
    my $out = `$script \Q$sample\E 2>&1`;
    is($? >> 8, 0, 'check-compatibility accepts the app list') or diag($out);
    like($out, qr/number [0-9]+/, '...and reports its number');

    my $good = "$root/home/compat-good.json";
    write_file($good, encode({ format => 1, number => 2, date => '2026-02-01', results => [entry()] }));
    $out = `$script \Q$good\E --previous-number 1 2>&1`;
    is($? >> 8, 0, 'accepts a higher list number');

    $out = `$script \Q$good\E --previous-number 2 2>&1`;
    isnt($? >> 8, 0, 'rejects an equal list number');
    like($out, qr/higher/, '...with a clear reason');

    my $dup = "$root/home/compat-dup.json";
    write_file($dup, encode({ format => 1, number => 3, date => '2026-02-01', results => [entry(), entry()] }));
    $out = `$script \Q$dup\E --previous-number 2 2>&1`;
    isnt($? >> 8, 0, 'rejects duplicates');
    like($out, qr/duplicate/, '...naming the problem');

    my $bad_link = "$root/home/compat-link.json";
    write_file($bad_link, encode({ format => 1, number => 3, date => '2026-02-01',
        results => [entry(links => ['javascript:alert(1)'])] }));
    $out = `$script \Q$bad_link\E --previous-number 2 2>&1`;
    isnt($? >> 8, 0, 'rejects unsafe links');

    my $bad_date = "$root/home/compat-date.json";
    write_file($bad_date, encode({ format => 1, number => 3, date => '2026-02-01',
        results => [entry(date => '10/01/2026')] }));
    $out = `$script \Q$bad_date\E --previous-number 2 2>&1`;
    isnt($? >> 8, 0, 'rejects bad dates');

    my $bad_exc = "$root/home/compat-exc.json";
    write_file($bad_exc, encode({ format => 1, number => 3, date => '2026-02-01',
        results => [entry(exceptions => [{ check => '', reason => 'x' }])] }));
    $out = `$script \Q$bad_exc\E --previous-number 2 2>&1`;
    isnt($? >> 8, 0, 'rejects bad exceptions');

    my $old = "$root/home/compat-old.json";
    write_file($old, encode({ format => 1, number => 4, date => '2026-01-01', results => [] }));
    my $newer = "$root/home/compat-new.json";
    write_file($newer, encode({ format => 1, number => 5, date => '2026-03-01', results => [] }));
    $out = `$script \Q$newer\E --previous \Q$old\E 2>&1`;
    is($? >> 8, 0, 'compares against a previous file');
}

done_testing();

