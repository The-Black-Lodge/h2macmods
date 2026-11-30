# Downloads, with a test version of curl. Nothing here uses the internet.
use strict;
use warnings;
use Test::More;
use Errno ();
use Time::HiRes ();
use SafeTest qw(setup load_app make_command read_file write_file special_names tree);

my $root = setup();
my $home = "$root/home";
# The last part of the address says what this curl should do.
load_app(curl => make_command('curl', <<'CODE'));
$| = 1;
open my $log, '>', "$ENV{HOME}/args" or die;
print {$log} map { "$_\n" } @ARGV;
close $log;
my ($what, $number) = $ARGV[-1] =~ m{/(\w+?)-?(\d*)$};
if ($what eq 'good')    { print 'x' x $number; exit 0 }
if ($what eq 'exit')    { print 'part'; exit $number }
if ($what eq 'endless') { print 'x' x 10_000 while 1 }
if ($what eq 'stuck')   { print 'part'; open my $f, '>', "$ENV{HOME}/pid"; print {$f} $$; close $f; sleep 60 }
if ($what eq 'killed')  { print 'part'; kill 'KILL', $$ }
CODE

my $data = main::private_folder("$home/data");
my %limits = (what => 'the test file', max => 100_000, seconds => 5);
my $site = 'https://example.com';
sub error { my ($code) = @_; return eval { $code->(); 1 } ? 'no error' : $@ }

# ---- What curl is told ----
is(main::fetch_text("$site/good-500", %limits), 'x' x 500, 'downloads text');
my @args = split /\n/, read_file("$home/args");
my $args = join ' ', @args;
is($args[0], '-q', 'curl ignores the settings of the user, which only works if -q is first');
like($args, qr/--proto =https --proto-redir =https/, 'only HTTPS works, including redirects');
like($args, qr/--max-redirs 5\b.*--max-time 5\b.*--max-filesize 100000\b/, 'there are limits');
like($args, qr/-A mod-browser\b/, 'the User-Agent is general');
unlike($args, qr/-[kbHuEn]\s|--(?:insecure|cookie|header|netrc|user\s|cert)/, 'no accounts, cookies or other data');
unlike($args, qr/\Q$home\E/, 'and nothing about this Mac');

# ---- Addresses ----
unlink "$home/args" or die $!;
for my $bad ('http://example.com/good-1', 'HTTP://example.com', 'ftp://example.com/good-1', 'file:///etc/hosts', '-o/tmp/x',
    'https://', 'https://user:pass@example.com/good-1', "https://example.com/a b", "https://example.com/a\nb", "https://example.com/\x{e9}", '') {
    like(error(sub { main::fetch_text($bad, %limits) }), qr/not a safe HTTPS address/, 'stops: ' . ($bad =~ s/[^ -~]/?/gr));
}
for my $missing (qw(max seconds)) {
    like(error(sub { main::fetch_text("$site/good-1", %limits, $missing => undef) }), qr/limits are not set/, "needs a limit: $missing");
}
ok(!-e "$home/args", 'curl never starts for any of these');

# ---- Errors ----
my $path = "$data/file";
my %errors = (6 => 'internet connection', 22 => 'did not supply', 28 => 'too much time', 47 => 'too many addresses',
    60 => 'secure connection', 63 => 'too large', 1 => 'error 1\b', 99 => 'error 99\b');
for my $code (sort { $a <=> $b } keys %errors) {
    like(error(sub { main::fetch_file("$site/exit-$code", $path, %limits) }), qr/the test file.*$errors{$code}/, "curl error $code gives a cause");
    ok(!-e $path, '...and leaves no file');
}
like(error(sub { main::fetch_file("$site/killed", $path, %limits) }), qr/stopped with error/, 'curl can be stopped by something else');
like(error(sub { main::fetch_file("$site/good-10", $path, %limits, size => 11) }), qr/not complete/, 'a file that is too small is an error');
like(error(sub { main::fetch_file("$site/good-12", $path, %limits, size => 11) }), qr/too large/, 'so is one larger than its known size');
like(error(sub { main::fetch_file("$site/good-1", $path, %limits, size => 100_001) }), qr/too large/, 'a known size over the limit never starts');
my $began = Time::HiRes::time();
like(error(sub { main::fetch_file("$site/endless", $path, %limits) }), qr/too large/, 'a download with no end stops at the limit');
cmp_ok(Time::HiRes::time() - $began, '<', 4, '...without waiting for curl');
$began = Time::HiRes::time();
like(error(sub { main::fetch_file("$site/stuck", $path, %limits, seconds => -4) }), qr/too much time/, 'a curl that stops responding is stopped');
cmp_ok(Time::HiRes::time() - $began, '<', 4, '...in time');
ok(!-e $path, 'none of these leave a file');
{
    no warnings 'redefine';
    my $real = \&main::write_all;
    local *main::write_all = sub { $real->($_[0], 'x'); $! = Errno::ENOSPC(); die "$!\n" };
    like(error(sub { main::fetch_file("$site/good-10", $path, %limits) }), qr/Cannot save.*No space left/, 'a full disk gives its cause');
    ok(!-e $path, '...and leaves no file');
}

# ---- Saved files ----
my @progress;
main::fetch_file("$site/good-70000", $path, %limits, size => 70_000, report => sub { push @progress, [@_] });
is(-s $path, 70_000, 'saves the whole file');
is((stat $path)[2] & 07777, 0600, '...privately');
is_deeply($progress[-1], [70_000, 70_000], '...and reports progress with the real total');
@progress = ();
main::fetch_text("$site/good-10", %limits, report => sub { push @progress, [@_] });
is_deeply(\@progress, [], 'there is no percentage if the size is not known');
write_file("$data/theirs", 'keep');
like(error(sub { main::fetch_file("$site/good-10", "$data/theirs", %limits) }), qr/File exists/, 'never replaces a file');
is(read_file("$data/theirs"), 'keep', '...or deletes it');
symlink "$data/theirs", "$data/link" or die $!;
ok(!eval { main::fetch_file("$site/good-10", "$data/link", %limits); 1 }, 'never writes through a link');
is(read_file("$data/theirs"), 'keep', '...so its file stays the same');

# ---- Download folders ----
write_file("$root/mods/plugins/A-Mod/main.lua", 'mod');
my $mods = tree("$root/mods");
my $folder = main::new_download_folder($data);
is((stat $folder)[2] & 07777, 0700, 'a download folder is private');
write_file("$folder/a/b/file", 'x');
symlink "$root/mods", "$folder/a/link" or die $!;
main::remove_download_folder($data, $folder);
ok(!-e $folder, 'the app can delete its own download folder');
is_deeply(tree("$root/mods"), $mods, '...without following links in it');
main::remove_download_folder($data, $folder);
pass('it can already be gone');

for my $bad ($data, "$data/downloads", "$data/downloads/", "$data/downloads/1-1/..", "$data/downloads/../1-1", "$data/downloads/theirs",
    "$root/mods", "$data/downloads/1-1\n") {
    like(error(sub { main::remove_download_folder($data, $bad) }), qr/did not make/, 'never deletes: ' . substr($bad, length $root) =~ s/\n/ /gr);
}

# remove_folder needs a known limit folder, and never follows links or leaves the limit.
write_file("$home/outside/keep", 'keep');
my $made = main::new_download_folder($data);
write_file("$made/file", 'x');
like(error(sub { main::remove_folder($data, "$home/outside") }), qr/did not make/, 'remove_folder needs a path inside its limit');
like(error(sub { main::remove_folder("$data/downloads", $data) }), qr/did not make/, '...and the path must be inside the limit, not the limit itself');
symlink "$home/outside", "$made/escape" or die $!;
main::remove_folder($data, $made);
ok(!-e $made, 'remove_folder deletes a folder under its limit');
is(read_file("$home/outside/keep"), 'keep', '...without following a link out of it');
my $again = main::new_download_folder($data);
write_file("$again/file", 'x');
symlink "$again", "$data/downloads/link-dir" or die $!;
like(error(sub { main::remove_folder($data, "$data/downloads/link-dir") }), qr/not a folder|kept/, 'remove_folder refuses a link');
ok(-e "$again/file", '...and keeps the real folder');
main::remove_folder($data, $again);
unlink "$data/downloads/link-dir";

symlink "$root/mods", "$data/downloads/1-1" or die $!;
like(error(sub { main::remove_download_folder($data, "$data/downloads/1-1") }), qr/did not make/, 'never deletes through a link');
unlink "$data/downloads/1-1" or die $!;
my $other = main::private_folder("$home/other");
main::private_folder("$root/mods/1-1");
symlink "$root/mods", "$other/downloads" or die $!;
like(error(sub { main::remove_download_folder($other, "$other/downloads/1-1") }), qr/did not make/, '...even if a folder above it is the link');
ok(-d "$root/mods/1-1", '...so the folder stays');
rmdir "$root/mods/1-1" or die $!;

# Cleaning up
my $gone = fork;
die $! unless defined $gone;
POSIX::_exit(0) if !$gone;
waitpid $gone, 0;
my $running = getppid;
write_file("$data/downloads/$_/file", 'x') for "$gone-1", "$$-2", "$running-3", 'theirs', "$gone-x";
main::clean_downloads($data);
is_deeply([sort grep { m{^/[^/]+/$} } keys %{ tree("$data/downloads") }], [sort map { "/$_/" } "$$-2", "$running-3", 'theirs', "$gone-x"],
    'at the start, only folders from copies that are not running are deleted');
main::clean_downloads($data, $$);
ok(!-e "$data/downloads/$$-2" && -e "$data/downloads/$running-3", 'at the end, only its own are');
main::clean_downloads("$home/missing");
ok(!-e "$home/missing", "cleaning doesn't make folders");

# ---- In the background ----
my $state = main::new_state(data_root => $data, root => "$root/mods");
my @result;
sub download {
    my ($what, %options) = @_;
    @result = ();
    return main::start_download($state, %limits, text => 'Getting a file', url => "$site/$what", name => 'file.zip',
        done => sub { push @result, 'done', @_ }, failed => sub { push @result, 'failed', @_ }, %options);
}
sub wait_until {
    my ($check) = @_;
    my $end = Time::HiRes::time() + 10;
    until ($check->()) {
        return 0 if Time::HiRes::time() > $end;
        main::check_tasks($state->{tasks});
        Time::HiRes::sleep(0.01);
    }
    return 1;
}
sub folders { return grep { m{^/\Q$$\E-\d+/$} } keys %{ tree("$data/downloads") } }

my $entry = download('good-5000', size => 5000);
wait_until(sub { @result });
is($result[0], 'done', 'a background download finishes');
is(-s $result[1], 5000, '...with the whole file');
is(main::task_percent($entry->{task}), 100, '...and progress for Activity');
main::remove_download_folder($data, $result[2]);

download('exit-22');
wait_until(sub { @result });
like("@result", qr/^failed.*did not supply/, 'a failed download gives its cause');
is(scalar(folders()), 0, '...and its folder is deleted');

$entry = download('stuck', seconds => 60);
ok(wait_until(sub { -s "$home/pid" }), 'a download is in progress');
like(main::format_activity($entry), qr/In progress: Getting a file/, '...and shown in Activity');
my $curl = read_file("$home/pid");
main::handle_action($state, 'activity', 20);
main::handle_action($state, 'enter', 20);
is($entry->{status}, 'canceled', 'it can be canceled');
ok(wait_until(sub { !kill 0, $curl }), '...which stops curl');
is(scalar(folders()), 0, '...and deletes its folder');
is_deeply(\@result, [], '...with no other result');
is_deeply(tree("$root/mods"), $mods, 'no download changed a mod');
ok(!eval { download('good-1', name => $_); 1 }, "a file can't be saved as: $_") for '../file', '.hidden', 'a/b', '';
is(scalar(folders()), 0, '...and no folder is left');

for my $name (special_names()) {
    my $special = main::private_folder("$home/$name");
    my $new = main::new_download_folder($special);
    main::fetch_file("$site/good-10", "$new/file", %limits);
    my $size = -s "$new/file";
    main::clean_downloads($special, $$);
    is($size . (-e $new ? ' left' : ' deleted'), '10 deleted', 'downloads and cleans in: ' . substr $name, 0, 20);
}

done_testing();
