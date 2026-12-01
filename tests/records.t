# Mod records. They must never change a mod's files, and existing mods must never cause a request.
use strict;
use warnings;
use Test::More;
use Digest::SHA ();
use JSON::PP ();
use Time::HiRes ();
use SafeTest qw(setup load_app make_command make_mod package_data read_file write_file special_names tree);

my $root = setup();
my ($mods, $data) = ("$root/mods", "$root/home/data");
load_app(
    pgrep => make_command('pgrep', 'exit 1;'),
    curl  => make_command('curl', 'open my $f, ">>", "$ENV{HOME}/requests"; print {$f} "@ARGV\n"; exit 22;'),
);

my $state;
sub new_app { $state = main::new_state(root => $mods, data_root => $data, cache_root => "$root/home/cache") }
sub finish {
    my $end = Time::HiRes::time() + 10;
    while (@{ $state->{tasks} } && Time::HiRes::time() < $end) { main::check_tasks($state->{tasks}); Time::HiRes::sleep(0.01) }
}
sub check { my $ok = main::check_mods($state); finish(); return $ok }
sub record { return $state->{records}{ $_[0] } }
sub manifest { my ($folder, $version, @needs) = @_; write_file("$folder/manifest.json", JSON::PP->new->utf8->encode({ name => 'x', version_number => $version, dependencies => \@needs })) }
sub row { my ($name) = @_; my ($row) = grep { $_->{package}{full_name} eq $name } @{ $state->{lists}{installed}{rows} }; return $row }
sub details { my ($name) = @_; $state->{screens} = [{ name => 'details', mod => $name }]; return join "\n", map { $_->{text} } main::menu_items($state) }
sub list { my (@packages) = @_; $state->{info}{thunderstore}{checked} = time; $state->{all} = main::prepare_rows(\@packages); main::update_lists($state) }
# Runs some code, and checks that no mod file changed.
sub same_files { my ($name, $code) = @_; my $before = tree($mods); $code->(); is_deeply(tree($mods), $before, "$name: no mod files changed") }

# ---- No mods, then existing mods ----
new_app();
ok(check(), 'an empty mod folder is fine');
is_deeply($state->{records}, {}, '...with no records');

make_mod($mods, 'A-On', 'B-Off-1.0.0');
make_mod("$mods/disabled", 'B-Off');
write_file("$mods/plugins/Hell2Modding-GLOBAL/main.lua", 'loader');
write_file("$mods/plugins_data/Only-Data/file", 'data');
write_file("$mods/plugins/.hidden/file", 'x');
write_file("$mods/config/A-On.cfg", 'settings');
same_files('first check', sub { check() });
is_deeply([sort keys %{ $state->{records} }], ['A-On', 'B-Off'], 'finds mods, but not the loader, hidden folders or data alone');
my $on = record('A-On');
is_deeply([@$on{qw(source chosen version confirmed manifest mod_id)}], ['existing', 1, '1.0.0', 0, '1.0.0', 'A-On'],
    'an existing mod is chosen, with a version that is not confirmed');
is_deeply($on->{needs}, ['B-Off-1.0.0'], '...and what it needs');
is_deeply($on->{files}{'plugins/main.lua'}, { size => 8, sha256 => Digest::SHA::sha256_hex("-- A-On\n") }, 'its files are recorded');
is_deeply([sort keys %{ $on->{files} }], ['plugins/main.lua', 'plugins/manifest.json', 'plugins_data/data.txt'], '...in both folders, but not its settings');
is_deeply([sort keys %{ record('B-Off')->{files} }], [sort keys %{ $on->{files} }], 'a disabled mod has the same names');
ok(!-e "$root/home/requests", 'nothing is requested for existing mods');
is((stat "$data/mods.json")[2] & 07777, 0600, 'the records are private');
ok(!grep({ m{mods\.json|h2macmods} } keys %{ tree($mods) }), '...and not in the mod folder');

my $saved = read_file("$data/mods.json");
new_app();
check();
is(read_file("$data/mods.json"), $saved, 'another check changes nothing');
is($state->{activity}[0], undef, '...and the files are not checked again');

# Many mods only have a plugins folder.
for my $place ('', '/disabled') {
    my $name = $place ? 'P-Off' : 'P-On';
    make_mod("$mods$place", $name);
    main::remove_folder($mods, "$mods$place/plugins_data/$name");
    same_files("only plugins$place", sub { ok(check(), 'a mod without a data folder can be checked') });
    is_deeply([sort keys %{ record($name)->{files} }], ['plugins/main.lua', 'plugins/manifest.json'], '...and recorded');
    main::remove_folder($mods, "$mods$place/plugins/$name");
}
new_app();
unlink "$data/mods.json", "$data/mods.json.backup";
check();
$on = record('A-On');

# ---- Changed files and settings ----
write_file("$mods/plugins/A-On/main.lua", 'changed');
write_file("$mods/plugins/A-On/added.lua", 'added');
write_file("$mods/config/A-On.cfg", 'changed settings');
check();
is_deeply(record('A-On'), $on, 'a quick check keeps the first record of the files');
unlink "$mods/plugins/A-On/added.lua" or die $!;
write_file("$mods/plugins/A-On/main.lua", "-- A-On\n");

# ---- Versions and what's shown ----
list(package_data('A-On', version => '2.0.0'));
is(row('A-On')->{version}, '2.0.0', 'mods on Thunderstore use its data');
my $local = row('B-Off');
is_deeply([@$local{qw(name author version local off)}], ['Off', 'B', '1.0.0', 1, 1], 'a mod that is not on Thunderstore is in the list');
ok((grep { $_->{package}{full_name} eq 'B-Off' } @{ $state->{lists}{browse}{rows} }), '...and in Browse mods');
like(details('A-On'), qr/enabled, your choice.*1\.0\.0 \(version not confirmed\)\. An update may be available/s, 'a newer version may be an update for an existing mod');
like(details('B-Off'), qr/disabled, your choice.*not on Thunderstore, so the app does not check for updates/s, '...but not if it is not on Thunderstore');
unlike(details('B-Off'), qr/Latest version/, '...which has no latest version');
list(package_data('A-On', version => '1.0.0'));
like(details('A-On'), qr/1\.0\.0 \(version not confirmed\)$/m, 'the same version number is still not confirmed');
$state->{info}{thunderstore}{checked} = undef;
like(details('B-Off'), qr/The mod list is not available/, 'without a list, the app does not say a mod is not on Thunderstore');

my %existing = (version => '1.0.0', confirmed => 0);
my %known    = (version => '1.0.0', confirmed => 1);
for my $test (
    [\%known, '1.0.0', 'current'], [\%known, '1.0.1', 'update'], [\%known, '0.9.0', 'current'], [\%known, undef, 'not listed'],
    [\%known, 'x', 'not confirmed'], [{ %known, version => '1.10.0' }, '1.9.0', 'current'],
    [\%existing, '1.0.0', 'not confirmed'], [\%existing, '1.0.1', 'maybe'], [\%existing, '0.9.0', 'not confirmed'], [{ %existing, version => '' }, '1.0.0', 'not confirmed'],
    [{ %known, returned => 1 }, '1.0.0', 'not confirmed'], [{ %known, found => { manifest => '1.5.0' } }, '1.0.1', 'not confirmed'],
    [{ %known, found => { manifest => '1.5.0' } }, '1.6.0', 'maybe'], [undef, '1.0.0', 'not confirmed'],
) {
    my ($record, $latest, $expected) = @$test;
    is(main::update_status($record, $latest), $expected, "update status: $expected");
}

# ---- Mods the app installed, even with a wrong manifest ----
make_mod($mods, 'C-New');
manifest("$mods/plugins/C-New", '0.5.0');
my %paths = main::mod_paths($mods, 'C-New', 'on');
my $new = main::installed_record(version => '1.2.2', needs => ['A-On-1.0.0'], chosen => 0, manifest => '0.5.0',
    package => { version_number => '1.2.2' }, mod_id => 'C-New', files => main::hash_files(\%paths));
ok(main::save_mod_records($state, { %{ $state->{records} }, 'C-New' => $new }), 'saves the record of an installed mod');
same_files('installed mod', sub { check() });
is_deeply(record('C-New'), $new, "a wrong version in the installed manifest doesn't change the record");
is_deeply([main::record_version(record('C-New'))], ['1.2.2', 1], '...so the version stays confirmed');
list(package_data('C-New', version => '1.2.2'));
like(details('C-New'), qr/because a different mod needs it.*Installed version: 1\.2\.2$/ms, 'the app shows why it is there, and its version');
list(package_data('C-New', version => '1.3.0'));
like(details('C-New'), qr/1\.2\.2\. An update is available/, '...and a real update');

# ---- A different version from outside the app ----
manifest("$mods/plugins/C-New", '0.6.0');
same_files('a different version', sub { check() });
is_deeply(record('C-New')->{found}, { manifest => '0.6.0', mod_id => 'C-New' }, 'a different version is noticed');
is_deeply({ %{ record('C-New') }, found => undef }, { %$new, found => undef }, '...and the old record stays');
like(details('C-New'), qr/0\.6\.0 \(version not confirmed\)/, '...but its version is not confirmed');
manifest("$mods/plugins/C-New", '0.5.0');
check();
is_deeply(record('C-New'), $new, 'putting it back goes back to the old record');

# ---- Removed and returned mods ----
rename "$mods/plugins/C-New", "$root/home/plugins-C" or die $!;
rename "$mods/plugins_data/C-New", "$root/home/data-C" or die $!;
write_file("$mods/config/C-New.cfg", 'keep');
same_files('a removed mod', sub { check() });
is_deeply(record('C-New'), { %$new, removed => 'outside' }, 'a removed mod keeps its record');
is(row('C-New')->{status}, 'removed', '...and is shown as removed');
ok(!row('C-New')->{installed} && row('C-New')->{mark} eq '-', '...not as installed');
main::handle_action({ %$state, screens => [{ name => 'landing' }, { name => 'installed' }] }, 'toggle', 20);
like(join(' ', map { $_->{text} } main::menu_items({ %$state, screens => [{ name => 'landing' }] })), qr/Installed mods \(2\)/, '...and not counted');
rename "$root/home/plugins-C", "$mods/plugins/C-New" or die $!;
rename "$root/home/data-C", "$mods/plugins_data/C-New" or die $!;
check();
is_deeply(record('C-New'), { %$new, returned => 1 }, 'if it comes back, its record stays');
is_deeply([main::record_version(record('C-New'))], ['1.2.2', 0], "...but isn't trusted until its files are checked");
check();
is(record('C-New')->{returned}, 1, '...even after another quick check');

# ---- Folders in two places ----
for my $test (
    ['both',    sub { make_mod("$mods/disabled", 'A-On') }, 'enabled copy and a disabled copy', 'disabled/plugins/A-On', 'disabled/plugins_data/A-On'],
    ['split',   sub { write_file("$mods/disabled/plugins_data/A-On/file", 'x') }, 'Some folders', 'disabled/plugins_data/A-On'],
) {
    my ($status, $make, $text, @made) = @$test;
    $make->();
    my $before = record('A-On');
    same_files($status, sub { check() });
    is($state->{mods}{'A-On'}, $status, "finds $status");
    is_deeply(record('A-On'), $before, '...and keeps its record');
    is(row('A-On')->{mark}, '!', '...and marks it');
    like(details('A-On'), qr/needs attention\. .*$text/, '...and says why');
    like(join(' ', map { $_->{text} } main::menu_items({ %$state, screens => [{ name => 'landing' }] })),
        qr/Problems: \d+ need attention/, '...on Landing too');
    same_files("toggling $status", sub { main::toggle_selected($state) });
    like($state->{message}, qr/did not change this mod/, '...and the app never picks a copy');
    main::remove_folder($mods, "$mods/$_") for @made;
}
make_mod("$mods/disabled", 'A-On');
main::remove_folder($mods, "$mods/disabled/plugins_data/A-On");
rename "$mods/plugins/A-On", "$root/home/plugins-A" or die $!;
rename "$mods/disabled/plugins/A-On", "$root/home/other-A" or die $!;
same_files('partial', sub { check() });
is($state->{mods}{'A-On'}, 'partial', 'finds a known mod with only its data folder');
ok(!record('A-On')->{removed}, "...which isn't called removed");
ok(!$state->{mods}{'Only-Data'}, 'but other data folders are ignored');
rename "$root/home/plugins-A", "$mods/plugins/A-On" or die $!;
check();
is($state->{mods}{'A-On'}, 'on', 'the status is right again once it is fixed');
is(scalar(grep { main::status_problem($_) } values %{ $state->{mods} }), 0, '...with no problems left');

# A mod that moves between enabled and disabled keeps its record.
SafeTest::move_mod($mods, 'A-On', 'off');
my $before = record('A-On');
check();
is_deeply([$state->{mods}{'A-On'}, record('A-On')], ['off', $before], 'a disabled mod keeps its record');
SafeTest::move_mod($mods, 'A-On', 'on');
check();

# ---- Folders that can't be read ----
for my $test (
    ['a folder that cannot be read', sub { chmod 0000, "$mods/plugins" or die $! }, sub { chmod 0755, "$mods/plugins" or die $! }],
    ['a missing mod folder', sub { rename $mods, "$root/home/moved" or die $! }, sub { rename "$root/home/moved", $mods or die $! }],
) {
    my ($name, $break, $fix) = @$test;
    my ($records, $statuses, $bytes) = ($state->{records}, $state->{mods}, read_file("$data/mods.json"));
    $break->();
    ok(!check(), "$name can't be checked");
    is_deeply([$state->{records}, $state->{mods}], [$records, $statuses], '...so nothing is called removed');
    is(read_file("$data/mods.json"), $bytes, '...and the saved records stay');
    like(details('A-On'), qr/cannot check the installed mods/, '...and the app says so');
    ok(!-e $mods, '...without making the folder') if $name =~ /missing/;
    new_app();
    ok(!check(), '...also when the app starts');
    ok(!grep({ $_->{removed} } values %{ $state->{records} }), '...and nothing is called removed then either');
    $fix->();
    ok(check(), '...and it works again afterward');
}

# ---- Files that change or can't be read while they're recorded ----
ok(!eval { main::hash_file("$mods/plugins/A-On/main.lua", 8, sub { write_file("$mods/plugins/A-On/main.lua", "-- B-On\n") }); 1 }
    && $@ =~ /changed during the check/, 'a file that changes while it is read is an error');
write_file("$mods/plugins/A-On/main.lua", "-- A-On\n");
ok(!eval { main::hash_file("$mods/plugins/A-On/main.lua", 9); 1 }, '...and so is a different size');
make_mod($mods, $_) for qw(D-Bad E-Good);
chmod 0000, "$mods/plugins/D-Bad/main.lua" or die $!;
check();
ok(!record('D-Bad')->{files}, "a mod that can't be read isn't recorded");
like(details('D-Bad'), qr/not tracked yet/, '...so it is not tracked yet');
like($state->{message}, qr/cannot record the files of D-Bad/, '...and the app says so');
ok(record('E-Good')->{files}, '...but other mods still are');
my $tasks = @{ $state->{activity} };
check();
is(scalar @{ $state->{activity} }, $tasks, "the app doesn't keep trying");
chmod 0644, "$mods/plugins/D-Bad/main.lua" or die $!;
new_app();
main::check_mods($state);
is($state->{activity}[0]{status}, 'working', 'it tries again the next time it starts');
make_mod($mods, 'F-Later');
rename "$mods/plugins/D-Bad", "$mods/disabled/plugins/D-Bad" or die $!;
rename "$mods/plugins_data/D-Bad", "$mods/disabled/plugins_data/D-Bad" or die $!;
main::check_mods($state);
finish();
ok(!record('D-Bad')->{files}, 'a mod that moves while it is being recorded is not recorded from its old place');

# Links are recorded, not followed.
write_file("$root/home/private", 'private');
make_mod($mods, 'G-Link');
symlink "$root/home/private", "$mods/plugins/G-Link/link" or die $!;
new_app();
check();
is_deeply(record('G-Link')->{files}{'plugins/link'}, { link => "$root/home/private" }, 'a link is recorded, not its file');
is(record('G-Link')->{mod_id}, undef, '...and the mod ID is not confirmed, because the loader follows links');

# ---- Mod IDs ----
my $number = 0;
sub mod_id { my ($name, $make) = @_; my $folder = "$root/home/ids/" . ++$number . "/$name"; $make->($folder); return main::read_mod($folder)->{mod_id} }
is(mod_id('A-B', sub { manifest($_[0], 1); write_file("$_[0]/main.lua", '') }), 'A-B', 'the usual mod ID');
is(mod_id('A-B-C', sub { manifest($_[0], 1); write_file("$_[0]/main.lua", '') }), 'A-B', 'it stops at a second hyphen');
is(mod_id('A-B', sub { manifest($_[0], 1); write_file("$_[0]/x/main.lua", '') }), 'A-B', 'main.lua can be in a lower folder');
is(mod_id('A-B', sub { manifest($_[0], 1); manifest("$_[0]/C-D", 1); write_file("$_[0]/C-D/main.lua", '') }), 'C-D', 'the nearest manifest gives the ID');
is(mod_id('A-B', sub { manifest($_[0], 1); manifest("$_[0]/C-D", 1); write_file("$_[0]/$_", '') for 'main.lua', 'C-D/main.lua' }), undef, 'two IDs are not clear');
is(mod_id('A-B', sub { write_file("$_[0]/main.lua", '') }), undef, 'it needs a manifest');
is(mod_id('A-B', sub { manifest($_[0], 1) }), undef, '...and main.lua');
for my $bad ('', '{broken', '[]', '{"version_number":{}}', '{"dependencies":"x"}', '{"dependencies":[{}]}') {
    my $folder = "$root/home/bad/" . ++$number;
    write_file("$folder/manifest.json", $bad);
    my $found = main::read_mod($folder);
    is_deeply([@$found{qw(version needs)}], ['', []], "a bad manifest gives no data: $bad");
}

# ---- Damaged, newer and unreadable records ----
new_app();
check();
$before = $state->{records};
write_file("$data/mods.json", 'damaged');
new_app();
same_files('one damaged record', sub { check() });
ok(record('C-New') && !$state->{records_error}, 'if one copy is damaged, the backup is used');

write_file("$data/mods.json$_", "damaged$_") for '', '.backup';
new_app();
same_files('two damaged records', sub { main::check_mods($state) });
like(details('A-On'), qr/not tracked yet/, 'with two damaged copies, mods are not tracked yet');
is_deeply([@{ record('C-New') }{qw(source chosen confirmed)}], ['existing', 1, 0], '...and start again as existing mods');
my $files = tree($data);
is_deeply([sort map { $files->{$_} } grep { /\.damaged-\d+$/ } keys %$files], ['damaged', 'damaged.backup'], 'both damaged copies are kept');
finish();
ok(record('A-On')->{files}, '...and the mods are then tracked');

for my $test (['too new', sub { write_file("$data/mods.json", '{"kind":"mods","format":9,"reader":9}') }, qr/newer version of h2macmods/],
    ['unreadable', sub { chmod 0000, "$data/mods.json" or die $! }, qr/cannot open the mod records/]) {
    my ($name, $break, $error) = @$test;
    new_app();
    check();
    my $good = read_file("$data/mods.json");
    $break->();
    my $mode = (stat "$data/mods.json")[2] & 07777;
    new_app();
    same_files("$name records", sub { check() });
    like($state->{records_error}, $error, "$name records: the app says why");
    is_deeply([$state->{records}, scalar @{ $state->{activity} }], [{}, 0], '...and changes no records');
    like(details('A-On'), qr/enabled, not tracked yet/, '...but still shows the mods');
    is((stat "$data/mods.json")[2] & 07777, $mode, '...and the file stays the same');
    chmod 0600, "$data/mods.json" or die $!;
    write_file("$data/mods.json", $good);
}
{
    no warnings qw(redefine once);
    new_app();
    check();
    my $old = $state->{records};
    make_mod($mods, 'H-Full');
    local *main::write_all = sub { $! = 28; die "$!\n" };
    check();
    is_deeply($state->{records}, $old, "records that can't be saved aren't used");
    like($state->{message}, qr/No space left/, '...and the app says why');
}

# ---- Names that cause problems ----
for my $name (special_names()) {
    my $folder = "Author-$name";
    next if length $folder > 200;
    write_file("$mods/plugins/$folder/$name/main.lua", 'x');
    manifest("$mods/plugins/$folder", '1.0.0');
    new_app();
    same_files('special name', sub { check() });
    my $label = substr $name, 0, 20;
    new_app();
    check();
    my ($found) = grep { $_ eq $folder } keys %{ $state->{records} };
    ok(defined $found, "keeps the exact name: $label");
    ok($found && record($found)->{files}{"plugins/$name/main.lua"}, "...and its files' names: $label");
    ok(row($folder) && main::render_screen($state, 80, 24), "...and shows it: $label");
}
ok(!-e "$root/home/requests", 'nothing was requested in any of these tests');

done_testing();
