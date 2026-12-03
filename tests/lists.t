# Saved lists: offline use, dates, damage, older lists, and which actions need a new list. Nothing here uses the
# internet, and all the lists are made up.
use strict;
use warnings;
use Test::More;
use Errno ();
use JSON::PP ();
use Time::HiRes ();
use SafeTest qw(setup load_app make_command make_mod package_data read_file write_file special_names tree);

my $root = setup();
my $home = "$root/home";
# Each list's test website is a file. With no file, the download fails.
load_app(
    pgrep => make_command('pgrep', 'exit 1;'),
    curl  => make_command('curl', <<'CODE'));
my ($name) = $ARGV[-1] =~ m{/(\w+)$};
$name = 'thunderstore' if $ARGV[-1] =~ /thunderstore/;
sleep 30 if -e "$ENV{HOME}/slow";
open my $log, '>>', "$ENV{HOME}/requests" or die;
print {$log} "$name\n";
open my $file, '<:raw', "$ENV{HOME}/site-$name" or exit 22;
print <$file>;
CODE

# Small numbered lists stand in for the two that aren't connected yet.
sub read_test_list {
    my ($bytes) = @_;
    my $list = eval { JSON::PP->new->utf8->decode($bytes) };
    die "The list is damaged.\n" unless ref $list eq 'HASH' && defined $list->{format} && defined $list->{data};
    die "This list needs a newer version of h2macmods.\n" if $list->{format} > 1;
    return ($list->{data}, $list->{number}, '2026-01-02');
}
{
    no warnings 'once';
    @{ $main::LISTS{$_} }{qw(url read)} = ("https://example.com/$_", \&read_test_list) for qw(compatibility tested);
}

my ($state, $now);
my ($data, $cache) = ("$home/data", "$home/cache");
sub new_app { $state = main::new_state(root => "$root/mods", data_root => $data, cache_root => $cache) }
sub site { my ($name, $value) = @_; my $path = "$home/site-$name"; defined $value ? write_file($path, $value) : unlink $path }
sub numbered { my ($number, $value, $format) = @_; return JSON::PP->new->utf8->canonical->encode({ format => $format || 1, number => $number, data => $value }) }
sub packages { return JSON::PP->new->utf8->canonical->encode([map { package_data($_) } @_]) }
sub finish {
    my $end = Time::HiRes::time() + 10;
    while (@{ $state->{tasks} } && Time::HiRes::time() < $end) { main::check_tasks($state->{tasks}); Time::HiRes::sleep(0.01) }
    return !@{ $state->{tasks} };
}
sub refresh { my ($name) = @_; my $error = 'not called'; main::refresh_list($state, $name, sub { $error = $_[0] }); finish(); return $error }
sub saved { my ($name) = @_; return main::load_saved_list($state, $name) }
sub describe { return main::describe_list($state, $_[0], $_[1] || time) }
sub mods { return join ' ', map { $_->{package}{full_name} } @{ $state->{lists}{browse}{rows} } }

# ---- First use, then offline ----
new_app();
main::load_lists($state);
finish();
like(describe('thunderstore'), qr/not available.*push r/, 'with no list, the app says how to try again');
is(mods(), '', '...and stays open with no mods');
like($state->{message}, qr/did not supply|push r/, '...and gives the cause');
unlike(join(' ', map { $_->{text} } main::menu_items($state)), qr/up to date/i, 'a failed check never says everything is up to date');

site('thunderstore', packages('A-One', 'B-Two'));
main::handle_action($state, 'refresh', 20);
finish();
is(mods(), 'A-One B-Two', 'Refresh gets the list');
like(describe('thunderstore'), qr/last good check \d{4}-\d\d-\d\d \d\d:\d\d UTC\.$/, '...and shows when');
is((stat main::list_path($state, 'thunderstore'))[2] & 07777, 0600, 'the saved list is private');
is((stat $cache)[2] & 07777, 0700, '...in a private folder');

site('thunderstore', undef);
new_app();
main::load_lists($state);
finish();
is(mods(), 'A-One B-Two', 'the saved list works offline');
like(describe('thunderstore'), qr/last good check.*The last check failed\. There may be newer data/, '...and the app says the check failed');
like($state->{message}, qr/uses the last good list/, '...and that it uses the last good list');
like(join(' ', main::render_screen({ %$state, screens => [{ name => 'browse' }] }, 200, 10)), qr/Last good check/, 'the list shows its date');
like(join(' ', main::render_screen({ %$state, screens => [{ name => 'browse' }] }, 200, 10)), qr/\e\[38;5;215mName/, 'the sorted heading is light orange');

# The saved list never replaces a new one that arrives first.
new_app();
$state->{info}{thunderstore}{new} = 1;
site('thunderstore', undef);
main::load_lists($state);
finish();
is(mods(), '', 'the saved list does not replace a newer one');

# ---- Dates and the clock ----
new_app();
$now = 2_000_000_000;
my $info = $state->{info}{thunderstore};
for my $test ([thunderstore => 24 * 3600], [compatibility => 7 * 24 * 3600], [tested => 7 * 24 * 3600]) {
    my ($name, $limit) = @$test;
    $state->{info}{$name}{checked} = $now;
    unlike(describe($name, $now + $limit - 1), qr/out of date/, "$name isn't out of date just before its limit");
    like(describe($name, $now + $limit), qr/out of date\. It may not include newer/, '...but is at its limit');
    like(describe($name, $now - 1), qr/cannot tell how old/, '...and a date in the future means the age is not known');
    unlike(describe($name, $now - 1), qr/out of date/, '......not that it is out of date');
}
main::check_clock($state, $now + 100);
main::check_clock($state, $now + 101);
ok(defined main::list_age($info, $now + 101), 'a clock that moves forward is fine');
main::check_clock($state, $now + 50);
ok(!defined main::list_age($info, $now + 50), 'if it moves backward, the age is not known, even if the date looks fine');
main::check_clock($state, $now + 500);
ok(!defined main::list_age($info, $now + 500), '...until the next good check');
site('thunderstore', packages('A-One'));
refresh('thunderstore');
ok(defined main::list_age($info, time), '...which fixes it');

# A check that finds the same list still updates its date, without using up the earlier copy.
site('thunderstore', packages('A-One', 'B-Two'));
refresh('thunderstore');
my $path = main::list_path($state, 'thunderstore');
my $previous = read_file("$path.previous");
main::save_list($state, 'thunderstore', packages('A-One', 'B-Two'), undef, $now);
is(saved('thunderstore')->{checked}, $now, 'the same list gets a new date');
is(read_file("$path.previous"), $previous, '...and the earlier list stays');

# ---- Bad lists ----
my $good = read_file($path);
for my $bad ('', 'x', '{}', '[]', '[1]', '[{"full_name":"A-B"}]', substr(packages('A-One'), 0, 50),
    packages('A-One', 'A-../bad'), packages('A-One') =~ s/"versions":\[.*?\]/"versions":{}/r) {
    site('thunderstore', $bad);
    like(refresh('thunderstore'), qr/cannot read the mod list/, 'rejects: ' . substr $bad, 0, 25);
    is(read_file($path), $good, '...and keeps the saved list');
    is(mods(), 'A-One B-Two', '...and keeps using it');
}
{
    local $main::LISTS{thunderstore}{max} = 100;
    site('thunderstore', packages('A-One', 'B-Two'));
    like(refresh('thunderstore'), qr/too large/, 'rejects a list that is too large');
    ok(!eval { main::save_list($state, 'thunderstore', 'x' x 101, undef, 1); 1 }, '...and never saves one');
}
is(read_file($path), $good, '...and keeps the saved list');

# ---- Damaged copies ----
for my $damage ('', 'x', $good =~ s/A-One/A-Two/r, $good =~ s/"checked":\d+/"checked":5/r, $good =~ s/"thunderstore"/"tested"/r, substr $good, 0, -5) {
    write_file($path, $damage);
    my $found = saved('thunderstore');
    is($found->{source}, 'previous', 'uses the earlier copy if the current one is damaged');
}
new_app();
site('thunderstore', undef);
main::load_lists($state);
finish();
is(mods(), 'A-One', 'the app shows the earlier copy');
like(describe('thunderstore'), qr/earlier saved copy/, '...says so, and shows its date');
write_file("$path.previous", 'x');
new_app();
main::load_lists($state);
finish();
like(describe('thunderstore'), qr/not available/, 'two damaged copies are not available');
main::go_to($state, 'setup');
ok(main::render_screen($state, 80, 24), '...but the rest of the app works');
site('thunderstore', packages('A-One'));
is(refresh('thunderstore'), undef, '...and a new list fixes it');
is(saved('thunderstore')->{source}, 'current', '...and is saved');
is(read_file("$path.previous"), 'x', 'a damaged copy never replaces the earlier one');

# ---- List numbers ----
for my $name (qw(compatibility tested)) {
    new_app();
    site($name, numbered(5, 'five'));
    is(refresh($name), undef, "$name: a first list works");
    like(describe($name), qr/List date: 2026-01-02\. List number: 5\./, '...and shows its own date and number');
    site($name, numbered(4, 'four'));
    like(refresh($name), qr/older than the saved list/, '...but an older list is rejected');
    site($name, numbered(5, 'changed'));
    like(refresh($name), qr/changed, but its number did not/, '...and so is a different list with the same number');
    for my $number (0, -1, '06', 'x', 1.5, undef) {
        site($name, numbered($number, 'bad'));
        like(refresh($name), qr/correct number/, '...and a bad number: ' . (defined $number ? $number : 'none'));
    }
    is($state->{info}{$name}{data}, 'five', '...and the app keeps using the good list');
    is(saved($name)->{data}, 'five', '...which stays saved');
    site($name, numbered(5, 'five'));
    is(refresh($name), undef, '...but the same list is fine');

    # Nothing in the cache is needed to reject an older list.
    unlink main::list_path($state, $name) or die $!;
    new_app();
    site($name, numbered(4, 'four'));
    like(refresh($name), qr/older/, '...and older lists are rejected even if the saved list is gone');
    site($name, numbered(6, 'six'));
    is(refresh($name), undef, '...while a newer one works');
}
is(main::load_record($data, 'list-numbers', 1)->{data}{compatibility}{number}, 6, 'each list has its own number');

# Damaged numbers
my $numbers = "$data/list-numbers.json";
my ($current, $backup) = map { read_file($_) } $numbers, "$numbers.backup";
write_file($numbers, 'x');
write_file("$numbers.backup", $backup =~ s/x/x/r);
site('tested', numbered(5, 'five'));
like(refresh('tested'), qr/older/, 'if the number record is damaged, the saved list still has its number');
write_file($_, 'x') for $numbers, "$numbers.backup";
site('tested', numbered(7, 'seven'));
like(refresh('tested'), qr/cannot check if/, "if both records are damaged, the app doesn't guess");
is(saved('tested')->{data}, 'six', '...and keeps the saved list');
write_file($numbers, $current);
write_file("$numbers.backup", $backup);

# ---- Newer formats ----
site('tested', numbered(9, 'new', 2));
like(refresh('tested'), qr/newer version of h2macmods/, 'a format that is too new is rejected');
is(saved('tested')->{data}, 'six', '...and the good list stays');
my $newer = main::list_path($state, 'tested') =~ s/format-1/format-2/r;
write_file($newer, 'from a newer version');
site('tested', numbered(10, 'ten'));
refresh('tested');
is(read_file($newer), 'from a newer version', "a newer version's copy is never replaced");
is(saved('tested')->{data}, 'ten', '...because each format has its own copy');

# ---- Full disk ----
{
    no warnings qw(redefine once);
    local *main::write_all = sub { syswrite $_[0], 'x'; $! = Errno::ENOSPC(); die "$!\n" };
    my $before = tree($data);
    site('tested', numbered(11, 'eleven'));
    like(refresh('tested'), qr/No space left/, "a numbered list that can't be saved isn't used");
    is($state->{info}{tested}{data}, 'ten', '...so the app keeps the last good one');
    is_deeply(tree($data), $before, '...and no files change');
    $good = read_file($path);
    site('thunderstore', packages('C-Three'));
    is(refresh('thunderstore'), undef, "the mod list still works if it can't be saved");
    like($state->{message}, qr/cannot save the mod list.*No space left/, '...and the app says so');
    is(read_file($path), $good, '...and the saved one stays');
}

# ---- Checks before actions ----
sub check_action {
    my ($action) = @_;
    my @result = ('nothing');
    write_file("$home/requests", '');
    main::check_lists_for($state, $action, sub { @result = ('ready', @_) }, sub { @result = ('stop', @_) });
    finish();
    return @result;
}
new_app();
site('thunderstore', packages('A-One'));
site('compatibility', numbered(20, 'good'));
site('tested', numbered(20, 'good'));
for my $action (qw(install_mods update_mods)) {
    is_deeply([check_action($action)], ['ready'], "$action works with new lists");
    is(join(' ', sort split ' ', read_file("$home/requests")), 'compatibility thunderstore', '...which are checked each time');
}
is_deeply([check_action('change_h2macos')], ['ready'], 'h2macos changes work with a new list');
is(read_file("$home/requests"), "tested\n", '...and only need that one');
site($_, undef) for qw(thunderstore compatibility tested);
for my $action (qw(install_mods update_mods)) {
    my ($result, $reason) = check_action($action);
    is($result, 'stop', "$action stops if there is no new mod list, even with a saved one");
    like($reason, qr/needs a new mod list\. .*did not supply/, '...and gives the reason');
}
for my $action (qw(enable_mods disable_mods remove_mods)) {
    is_deeply([check_action($action)], ['ready'], "$action works offline");
    is(read_file("$home/requests"), '', '...with no requests');
}
site('thunderstore', packages('A-One'));
my ($result, @warnings) = check_action('install_mods');
is($result, 'ready', 'an old compatibility list only gives a warning');
like("@warnings", qr/^The app cannot check for a new compatibility list\. It uses the list from \d{4}/, '...with its date');
($result, @warnings) = check_action('change_h2macos');
like("$result @warnings", qr/^ready.*uses the list from/, 'so does the list of tested versions');
$_->{checked} = undef for @{ $state->{info} }{qw(compatibility tested)};
like(join(' ', check_action('install_mods')), qr/Mods are Not tested, unless an automatic check/, 'with no compatibility list, mods are Not tested');
like(join(' ', check_action('change_h2macos')), qr/the game version is Not tested/, 'with no tested list, so is the game version');
{
    local $main::LISTS{compatibility}{url};
    like(join(' ', check_action('install_mods')), qr/^ready.*Not tested/, 'a list that is not connected gives the same warning');
}

# Two checks share one request, and canceling it stops the action.
write_file("$home/slow", '');
my @results;
main::check_lists_for($state, 'install_mods', sub { push @results, 'ready' }, sub { push @results, $_[0] }) for 1, 2;
main::refresh_lists($state);
is(scalar @{ $state->{tasks} }, 3, 'each list is only checked once at a time');
main::cancel_activity($state, $_) for grep { $_->{status} eq 'working' } @{ $state->{activity} };
is(scalar @results, 2, 'both actions get an answer');
like($results[0], qr/check was canceled/, '...and stop if the check is canceled');
ok(!$state->{info}{thunderstore}{working}, '...so it can be checked again');
unlink "$home/slow" or die $!;
is(refresh('thunderstore'), undef, '...and that works');

# ---- Clearing ----
write_file("$cache/theirs", 'keep');
write_file("$cache/thunderstore.format-9.list", 'newer version');
make_mod("$root/mods", 'A-One');
write_file("$data/save-backups/backup", 'keep');
site($_, numbered(30, 'good')) for qw(compatibility tested);
refresh($_) for qw(compatibility tested);
my ($mods, $private) = (tree("$root/mods"), tree($data));
cmp_ok(main::saved_lists_size($state), '>', 100, 'shows how much space the lists use');
main::go_to($state, 'troubleshooting');
like(join(' ', map { $_->{text} } main::menu_items($state)), qr/Clear saved lists \(\d+ KB in use\)/, '...in Troubleshooting');
main::ask_to_clear_lists($state);
is($state->{dialog}{choice}, 'cancel', 'clearing asks first, with Cancel selected');
main::handle_action($state, 'enter', 20);
ok(saved('thunderstore'), '...and Cancel keeps the lists');
main::ask_to_clear_lists($state);
main::handle_action($state, 'right', 20);
$state->{deliberate} = 1;
main::handle_action($state, 'enter', 20);
ok(!saved('thunderstore') && !saved('compatibility'), 'it clears the lists that are safe to clear');
is_deeply(tree($cache), { '/theirs' => 'keep', '/thunderstore.format-9.list' => 'newer version' }, "...but not other files, or a newer version's");
is_deeply(tree($data), $private, '...or signed lists, numbers, records and backups');
is_deeply(tree("$root/mods"), $mods, '...or mods');
site('compatibility', numbered(29, 'old'));
like(refresh('compatibility'), qr/older/, 'after clearing, older lists are still rejected');

# ---- Links and special names ----
new_app();
main::save_list($state, 'thunderstore', packages('A-One'), undef, 5);
$path = main::list_path($state, 'thunderstore');
write_file("$root/mods/theirs", 'keep');
unlink $path or die $!;
symlink "$root/mods/theirs", $path or die $!;
ok(!saved('thunderstore'), 'a link is never read as a saved list');
main::clear_lists($state);
is(read_file("$root/mods/theirs"), 'keep', 'clearing removes the link, not its file');

for my $name (special_names()) {
    main::private_folder("$home/$name");
    my $special = main::new_state(root => "$root/mods", data_root => "$home/$name/data", cache_root => "$home/$name/cache");
    main::save_list($special, 'thunderstore', packages('A-One'), undef, 5);
    main::save_list($special, 'tested', numbered(1, 'x'), 1, 5);
    is(main::load_saved_list($special, $_)->{source}, 'current', "saves the $_ list in: " . substr $name, 0, 20) for qw(thunderstore tested);
}

done_testing();
