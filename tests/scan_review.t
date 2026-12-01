# open-scan-review: validate and open one review. No publish, merge, or list edit.
use strict;
use warnings;
use Cwd ();
use File::Basename ();
use JSON::PP ();
use Test::More;
use SafeTest qw(setup make_command write_file read_file);

my $root = setup();
my $home = $ENV{HOME};
my $repo = Cwd::realpath(File::Basename::dirname(__FILE__) . '/..');

sub load_review {
    package main;
    no warnings qw(once redefine);
    my $loaded = do "$repo/open-scan-review";
    die $@ || "Can't load open-scan-review: $!\n" unless $loaded;
    $main::COMMANDS{gh} = make_command('gh', q{
        open my $log, '>', "$ENV{HOME}/gh-log" or exit 9;
        print {$log} join(' ', @ARGV), "\n";
        local $/;
        my $body = <STDIN>;
        print {$log} "BODY:$body\n" if defined $body;
        close $log;
        exit 0;
    });
    return 1;
}

load_review();

# Bad formats
ok(!eval { main::review_from_scan({ format => 2, results => [] }); 1 }, 'rejects bad format');
ok(!eval {
    main::review_from_scan({
        format => 1, results => [{ mod => 'A-B', version => '1', status => 'Works', problems => [] }],
    });
    1;
}, 'rejects Works in a scan result');

# Extra / unsafe
ok(!eval {
    main::review_from_scan({
        format => 1,
        results => [{ mod => 'A-B', version => '1', status => 'Not tested', problems => [], hack => 1 }],
    });
    1;
}, 'rejects extra fields');

# Nothing to review
my $none = main::review_from_scan({
    format => 1,
    results => [{ mod => 'A-B', version => '1.0.0', status => 'Not tested', problems => [] }],
});
ok(!defined $none, 'clean Not tested opens no review');

# One review for findings
my $body = main::review_from_scan({
    format => 1,
    results => [{
        mod => 'Author-Mod', version => '2.0.0', status => 'Does not work',
        problems => [{ check => 'windows_native', reason => 'PE found' }],
    }],
});
like($body, qr/Author-Mod/, 'review names the mod');
like($body, qr/windows_native/, '...and the check id');
unlike($body, qr/Status: Works/, '...and does not claim Works as a status');

# Dry run does not call gh publish/merge
my $dry = main::open_review_request(
    data => {
        format => 1,
        results => [{
            mod => 'Author-Mod', version => '2.0.0', status => 'Does not work',
            problems => [{ check => 'windows_native', reason => 'PE found' }],
        }],
    },
    dry_run => 1,
);
ok($dry->{opened} && $dry->{dry_run}, 'dry-run prepares one request');
ok(!-e "$home/gh-log", 'dry-run does not call gh');

# Real open uses issue create only
unlink "$home/gh-log";
my $opened = main::open_review_request(
    data => {
        format => 1,
        results => [{
            mod => 'Author-Mod', version => '2.0.0', status => 'Does not work',
            problems => [{ check => 'windows_native', reason => 'PE found' }],
        }],
    },
);
ok($opened->{opened}, 'opens one review');
my $log = read_file("$home/gh-log");
like($log, qr/issue create/, 'uses gh issue create');
unlike($log, qr/pr create| merge |compatibility\.json/i, 'does not merge or edit the list');

# Workflow stays off by default
my $wf = read_file("$repo/.github/workflows/daily-scan.yml");
like($wf, qr/#\s*schedule:/, 'schedule is commented out');
like($wf, qr/workflow_dispatch/, 'manual start is available');
like($wf, qr/start-scan/, 'requires an explicit confirm input');

done_testing();
