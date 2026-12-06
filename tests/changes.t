# The change system: all or nothing, with nothing replaced or lost. Everything here is made up.
use strict;
use warnings;
use Test::More;
use Errno ();
use Fcntl ();
use POSIX ();
use SafeTest qw(setup load_app make_command make_mod read_file write_file special_names tree);

my $root  = setup();
my $where = { root => "$root/mods", data_root => "$root/home/data" };
my ($mods, $data) = @$where{qw(root data_root)};
load_app(
    pgrep => make_command('pgrep', 'exit(-e "$ENV{HOME}/game-open" ? 0 : 1);'),
    df    => make_command('df', 'open my $f, "<", "$ENV{HOME}/df" or exit 1; print <$f>;'),
);
sub disk { my ($kb) = @_; write_file("$root/home/df", "Filesystem 1024-blocks Used Available Capacity Mounted on\nmap my disk 1000 10 $kb 50% /My Disk 5%\n") }
sub game { my ($open) = @_; $open ? write_file("$root/home/game-open", '') : unlink "$root/home/game-open" }
disk(10_000_000);

# The app saves its records thousands of times here. Don't wait for the disk each time, or start a program to check
# for the game. tests/data.t checks how records are saved, and the checks below use both programs.
{
    no warnings qw(redefine once);
    *IO::Handle::sync = sub { 1 };
    my $real = \&main::game_running;
    ok(!$real->(), 'the test game is closed');
    game(1);
    ok($real->(), '...and open');
    game(0);
    *main::game_running = sub { return -e "$root/home/game-open" };
}

# Starts again with one mod to update, one to remove and one to disable. The new version of A-Update is in staging.
my ($staging, %plan);
sub fresh {
    for my $path ($mods, $data) {
        next unless -e $path;
        main::remove_folder($root, $path);
    }
    SafeTest::make_folder($mods);
    game(0);
    make_mod($mods, $_) for qw(A-Update B-Remove C-Disable D-Other);
    write_file("$mods/config/A-Update.cfg", 'settings');
    main::private_folder($data);
    main::save_record($data, 'mods', 1, { map { $_ => { name => $_, version => '1' } } qw(A-Update B-Remove C-Disable D-Other) });
    $staging = main::new_staging($where);
    write_file("$staging/new/plugins/A-Update/main.lua", 'new version');
    my $files = sub { my ($path) = @_; return main::hash_files({ item => $path }) };
    %plan = (
        staging => $staging,
        moves   => [
            (map { ["$mods/$_/A-Update", "$staging/old/$_/A-Update", $files->("$mods/$_/A-Update")] } qw(plugins plugins_data)),
            ["$staging/new/plugins/A-Update", "$mods/plugins/A-Update", $files->("$staging/new/plugins/A-Update")],
            (map { ["$mods/$_/B-Remove", "$staging/old/$_/B-Remove", $files->("$mods/$_/B-Remove")] } qw(plugins plugins_data)),
            (map { ["$mods/$_/C-Disable", "$mods/disabled/$_/C-Disable"] } qw(plugins plugins_data)),
        ],
        records => { 'A-Update' => { name => 'A-Update', version => '2' }, 'B-Remove' => { removed => 'app' }, 'E-New' => { name => 'E-New' } },
    );
}
sub records { return main::open_safe_records($data) }
sub state { my $change = eval { main::open_change($data) }; return $@ ? 'error' : $change ? $change->{state} : 'none' }
# A folder's files, without empty folders.
sub files { my ($path) = @_; my $tree = tree($path); return { map { $_ => $tree->{$_} } grep { !m{/\z} } keys %$tree } }
sub result { my ($result) = @_; return join ' ', $result->{status}, scalar @{ $result->{kept} } }

fresh();
my ($old_files, $old_records) = (files($mods), records());
my %new_files = %$old_files;
delete @new_files{ grep { m{/(?:A-Update|B-Remove|C-Disable)/} } keys %new_files };
$new_files{'/plugins/A-Update/main.lua'} = 'new version';
$new_files{"/disabled$_"} = $old_files->{$_} for grep { m{/C-Disable/} } keys %$old_files;
my $new_records = { %$old_records, %{ $plan{records} } };

sub is_old { my ($name) = @_; is_deeply([files($mods), records()], [$old_files, $old_records], "$name: all the old files and records") }
sub is_new { my ($name) = @_; is_deeply([files($mods), records()], [\%new_files, $new_records], "$name: all the new files and records") }
sub no_staging { my ($name) = @_; ok(!-e $staging, "$name: no temporary files are left"); is(state(), 'none', "$name: no change is left") }

# ---- A complete change ----
my $verified = 0;
is(result(main::run_change($where, %plan, verify => sub { $verified++; ok(-e "$mods/disabled/plugins/C-Disable", 'the moves are done before the last check'); is_deeply(records(), $old_records, '...but not the records') })),
    'complete 0', 'a change can be complete');
is($verified, 1, 'the new files are checked once');
is_new('complete');
no_staging('complete');
is(main::recover_change($where), undef, 'there is nothing to recover');
is_deeply($new_files{'/config/A-Update.cfg'}, 'settings', 'settings stay');

# ---- Changes that never start ----
sub refuses {
    my ($name, $pattern, $change, %extra) = @_;
    fresh();
    my $before = $change ? $change->() : undef;
    my $staged = files($staging);
    my %now    = (%plan, %extra);
    ok(!eval { main::run_change($where, %now); 1 }, "$name: doesn't start");
    like($@, $pattern, "$name: says why");
    is_deeply(files($staging), $staged, "$name: the new files stay in staging") if -d $staging;
    return $before;
}
refuses('the game is open', qr/Hades II is open/, sub { game(1) });
is_old('the game is open');
refuses('a plan that changed', qr/The plan changed/, undef, check => sub { die "The plan changed.\n" });
is_old('a plan that changed');
refuses('a full disk', qr/not sufficient disk space.*can need up to 1065\.\d MB, but only 512 KB/s, sub { disk(500) }, space => 1_000_000_000 - 2_000_000);
is_old('a full disk');
disk(10_000_000);
for my $output ('', "Filesystem\n", "a\nb 1 2 x 5% /\n") {
    refuses('disk space that is not known', qr/Cannot check the disk space/, sub { write_file("$root/home/df", $output) });
}
disk(10_000_000);
refuses('an empty plan', qr/nothing to change/, undef, moves => []);
refuses('records that cannot be used', qr/Cannot use the mod records/, sub { write_file("$data/mods.json$_", 'x') for '', '.backup' });
refuses('a damaged change record', qr/Cannot tell if an earlier change is complete/, sub { write_file("$data/change.json$_", 'x') for '', '.backup' });
is_old('a damaged change record');
refuses('a newer change record', qr/Cannot (?:tell|identify)/, sub { write_file("$data/change.json", '{"kind":"change","format":9,"reader":9}') });
refuses('a change record with no steps', qr/Cannot read the steps/, sub { main::save_change($data, { state => 'working' }) });

write_file("$root/home/outside/file", 'outside');
my @bad_moves = (
    ['a file outside', qr/not in a safe location/, sub { ["$root/home/outside/file", "$mods/plugins/x"] }],
    ['a place outside', qr/not in a safe location/, sub { ["$mods/plugins/D-Other", "$root/home/x"] }],
    ['a path with ..', qr/not in a safe location/, sub { ["$mods/plugins/../plugins/D-Other", "$staging/x"] }],
    ['a path with //', qr/not in a safe location/, sub { ["$mods/plugins//D-Other", "$staging/x"] }],
    ['the whole mod folder', qr/not in a safe location/, sub { [$mods, "$staging/x"] }],
    ['a missing file', qr/not there/, sub { ["$mods/plugins/Z-None", "$staging/x"] }],
    ['a missing folder', qr/not there/, sub { ["$mods/none/Z-None", "$staging/x"] }],
    ['a place that is used', qr/already there/, sub { ["$mods/plugins/D-Other", "$mods/plugins_data/D-Other"] }],
    ['a file used as a folder', qr/not a folder/, sub { ["$mods/plugins/D-Other", "$mods/config/A-Update.cfg/x"] }],
);
for my $test (@bad_moves) {
    my ($name, $error, $move) = @$test;
    fresh();
    ok(!eval { main::run_change($where, %plan, moves => [@{ $plan{moves} }, $move->()]); 1 }, "$name: doesn't start");
    like($@, $error, "$name: says why");
    is_old($name);
}
for my $test (['the same file twice', qr/not there|more than one time/, sub { ["$mods/plugins/D-Other", "$staging/x"], ["$mods/plugins/D-Other", "$staging/y"] }],
    ['the same place twice', qr/already there/, sub { ["$mods/plugins/D-Other", "$staging/x"], ["$mods/plugins_data/D-Other", "$staging/x"] }],
    ['a file that moves twice', qr/not there/, sub { ["$mods/plugins/D-Other", "$staging/x"], ["$staging/x", "$staging/y"] }],
    ['two names for one file', qr/more than one time/, sub { link "$mods/plugins/D-Other/main.lua", "$mods/plugins/D-Other/same" or die $!; map { ["$mods/plugins/D-Other/$_", "$staging/$_"] } qw(main.lua same) }],
    ['a file in a folder that moves', qr/changed location/, sub { ["$mods/plugins/D-Other", "$staging/x"], ["$mods/plugins_data/D-Other/data.txt", "$mods/plugins/D-Other/data.txt"] }]) {
    my ($name, $error, $moves) = @$test;
    fresh();
    my @moves  = $moves->();
    my $before = files($mods);
    ok(!eval { main::run_change($where, %plan, moves => \@moves); 1 }, "$name: doesn't start");
    like($@, $error, "$name: says why");
    is_deeply(files($mods), $before, "$name: nothing changed");
}
fresh();
symlink "$root/home/outside", "$mods/plugins_data/link" or die $!;
ok(!eval { main::run_change($where, %plan, moves => [["$mods/plugins_data/link/file", "$staging/x"]]); 1 } && $@ =~ /not a folder/, 'a link in a path stops the change');
ok(!eval { main::run_change($where, %plan, moves => [["$mods/plugins/D-Other", "$mods/plugins_data/link/x"]]); 1 } && $@ =~ /not a folder/, '...in either direction');
is(read_file("$root/home/outside/file"), 'outside', '...so files outside stay');
for my $bad ("$data/staging", "$data/staging/x", "$data/staging/1-1/..", "$mods/1-1", "$data/staging/1-1", undef) {
    ok(!eval { main::run_change($where, %plan, staging => $bad); 1 } && $@ =~ /temporary folder for this change is not/, 'only its own staging folder: ' . (defined $bad ? $bad =~ s/^\Q$root\E//r : 'none'));
}
chmod 0755, $staging or die $!;
ok(!eval { main::run_change($where, %plan); 1 } && $@ =~ /temporary folder for this change is not/, '...which has to be private');
{
    fresh();
    no warnings qw(redefine once);
    my $real = \&main::staging_folder;
    my $disk = (stat $mods)[0];
    # Pretend that the mod folder is on a different disk, by changing what the app sees for it.
    local *main::staging_folder = sub { die "The app cannot prepare files on the same disk as the mod folder.\n" };
    ok(!eval { main::run_change($where, %plan); 1 } && $@ =~ /same disk/, "a change doesn't start on different disks");
    is_old('different disks');
}

# ---- Two copies of the app ----
fresh();
pipe my $ready, my $tell or die $!;
pipe my $wait, my $go or die $!;
my $other = fork;
die $! unless defined $other;
if (!$other) {
    close $_ for $ready, $go;
    my $lock = main::lock_changes($data);
    syswrite $tell, 'x';
    sysread $wait, my $done, 1;
    POSIX::_exit(0);
}
close $_ for $tell, $wait;
sysread $ready, my $byte, 1;
ok(!eval { main::run_change($where, %plan); 1 } && $@ =~ /different copy of h2macmods/, 'only one copy of the app can change mods');
ok(!eval { main::recover_change($where); 1 } && $@ =~ /different copy of h2macmods/, '...or recover a change');
is_deeply([sort keys %{ main::inspect_mods($mods) }], [qw(A-Update B-Remove C-Disable D-Other)], '...but others can still show mods');
is_old('two copies');
kill 'KILL', $other;
waitpid $other, 0;
is(result(main::run_change($where, %plan)), 'complete 0', 'the lock ends if the other copy stops');
is_new('after the other copy stops');
main::remove_folder($root, $data);
main::private_folder($data);
symlink "$root/home/outside/file", "$data/change.lock" or die $!;
ok(!eval { main::lock_changes($data); 1 }, "the lock can't be a link");
is(read_file("$root/home/outside/file"), 'outside', '...so its file stays');

# ---- A failure at every step ----
# Runs the change with one function failing or stopping the process the Nth time it's called, before or after it
# does its work.
# Between them, these are before and after everything that's saved, moved or deleted. Adding the functions that call
# them would only stop in the same places again.
my @functions = qw(save_change move_item put_records discard remove_empty_folders);
sub with_failure {
    my ($function, $number, $when, $how, $code) = @_;
    no strict 'refs';
    no warnings 'redefine';
    my ($real, $count) = (\&{"main::$function"}, 0);
    local *{"main::$function"} = sub {
        my $now = ++$count == $number;
        $how->() if $now && $when eq 'before';
        my @result = wantarray ? $real->(@_) : scalar $real->(@_);
        $how->() if $now && $when eq 'after';
        return wantarray ? @result : $result[0];
    };
    my $result = $code->();
    return ($result, $count >= $number);
}

my %seen;
for my $function (qw(save_change do_step check_steps put_records)) {
    for my $when (qw(before after)) {
        for my $number (1 .. 100) {
            fresh();
            my ($result, $reached) = with_failure($function, $number, $when, sub { die "A test failure.\n" }, sub { eval { main::run_change($where, %plan) } });
            last if !$reached;
            my $name   = "$function $number fails $when";
            my $status = $result ? $result->{status} : 'never started';
            # A failure after the change is complete can only affect cleanup.
            my $recovered = $status eq 'never started' ? undef : main::recover_change($where);
            $status eq 'complete' ? is_new($name) : is_old($name);
            $seen{$status}++;
            if ($status eq 'never started') { is(state(), 'none', "$name: no change is left") }
            else { like($result->{message}, qr/A test failure|^\z/, "$name: says why"); no_staging($name) }
        }
    }
}
ok($seen{complete} && $seen{undone} && $seen{'never started'}, 'failures happened at every stage') or diag(join ' ', %seen);

# A failed final check undoes everything.
fresh();
my $result = main::run_change($where, %plan, verify => sub { die "The new files are wrong.\n" });
is(result($result) . " $result->{message}", "undone 0 The new files are wrong.\n", 'if the new files are wrong, the change is undone');
is_old('wrong files');
no_staging('wrong files');

# ---- The app stops at every step ----
# Stops the process, then recovers, and stops during that too. In the end, it's all old or all new.
sub run_and_stop {
    my ($function, $number, $when, $code) = @_;
    my $pid = fork;
    die $! unless defined $pid;
    if (!$pid) {
        my (undef, $reached) = with_failure($function, $number, $when, sub { POSIX::_exit(9) }, sub { eval { $code->() } });
        POSIX::_exit($reached ? 8 : 0);
    }
    waitpid $pid, 0;
    return $? >> 8 == 9;
}
my ($stops, $again) = (0, 0);
for my $verify (undef, sub { die "Undo this.\n" }) {
    for my $function (@functions) {
        for my $when (qw(before after)) {
            for my $number (1 .. 100) {
                fresh();
                last if !run_and_stop($function, $number, $when, sub { main::run_change($where, %plan, verify => $verify) });
                $stops++;
                my $name  = "stopped $when $function $number" . ($verify ? ' while undoing' : '');
                my $left  = eval { main::open_change($data) };
                my $saved = $left ? $left->{state} : 'none';

                # Stop again partway through the recovery, at a different place each time.
                $again++ if run_and_stop($functions[$stops % @functions], 1 + $stops % 5, $stops % 2 ? 'before' : 'after', sub { main::recover_change($where) });
                my $recovered = main::recover_change($where);
                my $is_new    = -e "$mods/disabled/plugins/C-Disable";
                $is_new ? is_new($name) : is_old($name);
                ok(!($is_new && $verify), "$name: a change that failed is never complete");
                ok($saved !~ /complete/ || $is_new, "$name: a complete change stays complete");
                is(state(), 'none', "$name: nothing is left to recover");
                # If it stopped before the change was recorded, the new files are still there, and can be used again.
                ok(!-e $staging || $saved eq 'none', "$name: only a change that never started keeps its staging folder");
            }
        }
    }
}
cmp_ok($stops, '>', 60, "the app was stopped in $stops places");
cmp_ok($again, '>', 20, "...and again during $again recoveries");

# ---- Damaged change records ----
for my $function (qw(do_step discard)) {
    for my $number (1 .. 8) {
        fresh();
        next if !run_and_stop($function, $number, 'after', sub { main::run_change($where, %plan) });
        write_file("$data/change.json", 'damaged');
        my $recovered = main::recover_change($where);
        my $is_new    = -e "$mods/disabled/plugins/C-Disable";
        is($is_new ? 1 : 0, $function eq 'discard' ? 1 : 0, "one damaged record after $function $number: the backup has this change");
        $is_new ? is_new("after $function $number") : is_old("after $function $number");
        is(state(), 'none', '...and nothing is left to recover');
    }
}
fresh();
run_and_stop('do_step', 4, 'after', sub { main::run_change($where, %plan) });
my ($middle, $staged) = (files($mods), files($staging));
write_file("$data/change.json$_", 'damaged') for '', '.backup';
ok(!eval { main::recover_change($where); 1 } && $@ =~ /Cannot (?:tell|identify)/, 'with two damaged records, the app does not guess');
ok(!eval { main::run_change($where, %plan); 1 } && $@ =~ /Cannot (?:tell|identify)/, '...or start a different change');
is_deeply([files($mods), files($staging)], [$middle, $staged], '...and keeps every file where it is');

# ---- The game opens ----
for my $number (1 .. 5) {
    fresh();
    my $count = 0;
    no warnings 'redefine';
    my $real = \&main::do_step;
    local *main::do_step = sub { $real->(@_); game(1) if ++$count == $number };
    $result = main::run_change($where, %plan);
    is($result->{status}, 'unfinished', "if the game opens after step $number, the app stops");
    like($result->{message}, qr/Hades II is open.*Cannot put the files back yet/s, '...and says why');
    my $now = files($mods);
    is(main::recover_change($where)->{status}, 'unfinished', '...and waits while it is open');
    is_deeply(files($mods), $now, '...without moving anything');
    ok(!eval { main::run_change($where, %plan); 1 }, '...or starting a different change');
    game(0);
    is(result(main::recover_change($where)), 'undone 0', '...then puts everything back');
    is_old("game after step $number");
    no_staging("game after step $number");
}

# ---- Changes made by something else ----
# Something new where an old folder was: keep both.
fresh();
run_and_stop('do_step', 8, 'after', sub { main::run_change($where, %plan) });
my ($moved) = grep { $_->{type} eq 'move' && !-e $_->{from} && -e $_->{to} } @{ main::open_change($data)->{steps} };
my $content = tree($moved->{to});
write_file("$moved->{from}/theirs", 'theirs');
$result = main::recover_change($where);
is($result->{status}, 'unfinished', 'something in the way stops the recovery');
like($result->{message}, qr/Something is in the way: \Q$moved->{from}\E.*\Q$moved->{to}\E.*No files were deleted/s, '...and the app gives both locations');
is(read_file("$moved->{from}/theirs"), 'theirs', '...and keeps the new file');
is_deeply(tree($moved->{to}), $content, '...and the old ones');
is(state(), 'stuck', '...and remembers the problem');
$middle = files($mods);
is(main::recover_change($where)->{message}, $result->{message}, '...and shows it again');
ok(!eval { main::run_change($where, %plan); 1 } && $@ =~ /earlier change is not complete/, '...and makes no other changes');
is_deeply(files($mods), $middle, '...so every file stays');

fresh();
run_and_stop('do_step', 8, 'after', sub { main::run_change($where, %plan) });
($moved) = grep { $_->{type} eq 'move' && -e $_->{to} } @{ main::open_change($data)->{steps} };
rename $moved->{to}, "$root/home/taken-$$" or die $!;
$result = main::recover_change($where);
like("$result->{status} $result->{message}", qr/^unfinished.*not at .* or .*other files were not deleted/s, 'a file that is gone stops the recovery too');
ok(-e "$root/home/taken-$$", '...and nothing else is changed');

# Files that changed are never deleted, in old or new folders.
for my $test (['an old file that changed', undef, "old/plugins/B-Remove/main.lua"], ['an old folder with a new file', undef, 'old/plugins_data/B-Remove/theirs'],
    ['a new file that changed', sub { die "Undo this.\n" }, 'new/plugins/A-Update/main.lua']) {
    my ($name, $verify, $file) = @$test;
    fresh();
    no warnings 'redefine';
    my $real = \&main::finish_change;
    local *main::finish_change = sub { write_file("$staging/$file", 'theirs'); $real->(@_) };
    $result = main::run_change($where, %plan, verify => $verify);
    is(result($result), ($verify ? 'undone' : 'complete') . ' 1', "$name is kept");
    my ($kept) = @{ $result->{kept} };
    ok(index("$staging/$file", "$kept/") == 0, '...and the app says where');
    is(read_file("$staging/$file"), 'theirs', '...with its contents');
    $verify ? is_old($name) : is_new($name);
    is(state(), 'none', '...and other changes can continue');
}
fresh();
$_->[2] = undef for @{ $plan{moves} };
is(result(main::run_change($where, %plan)), 'complete 4', 'files with nothing to compare are always kept');
is(read_file("$staging/old/plugins/B-Remove/main.lua"), "-- B-Remove\n", '...with their contents');

# New files in a folder the change made are kept when it's undone.
fresh();
$result = main::run_change($where, %plan, verify => sub { write_file("$mods/disabled/plugins/theirs", 'theirs'); die "Undo this.\n" });
is($result->{status}, 'undone', 'a change can be undone with a new file in a folder it made');
is(read_file("$mods/disabled/plugins/theirs"), 'theirs', '...and the file stays');

# A different mod folder
fresh();
run_and_stop('do_step', 5, 'after', sub { main::run_change($where, %plan) });
SafeTest::make_folder("$root/home/other-mods");
$result = main::recover_change({ %$where, root => "$root/home/other-mods" });
like("$result->{status} $result->{message}", qr/^unfinished.*different mod folder/, 'a change is only recovered in its own mod folder');
is_deeply(tree("$root/home/other-mods"), {}, '...and the other folder stays the same');
is(result(main::recover_change($where)), 'undone 0', '...and it works in the right one');
is_old('different mod folder');

# ---- A full disk while saving ----
for my $number (1 .. 12) {
    fresh();
    my ($count, $real) = (0, \&main::write_all);
    no warnings 'redefine';
    my $result = do {
        local *main::write_all = sub { return $real->(@_) if ++$count < $number; $! = Errno::ENOSPC(); die "$!\n" };
        eval { main::run_change($where, %plan) };
    };
    main::recover_change($where);
    $result && $result->{status} eq 'complete' ? is_new("disk full at write $number") : is_old("disk full at write $number");
    is(state(), 'none', '...and it recovers when there is space');
}

# ---- Names that cause problems ----
for my $name (special_names()) {
    next if length $name > 200;
    my $special = { root => "$root/home/$name/mods", data_root => "$root/home/$name/data" };
    make_mod($special->{root}, "A-$name");
    main::private_folder($special->{data_root});
    for my $fail (1, 0) {
        my $new   = main::new_staging($special);
        my $files = main::hash_files({ item => "$special->{root}/plugins/A-$name" });
        my $before = files($special->{root});
        my $result = main::run_change($special, staging => $new, records => { "A-$name" => { name => "A-$name" } },
            moves => [["$special->{root}/plugins/A-$name", "$new/old/A-$name", $files], ["$special->{root}/plugins_data/A-$name", "$special->{root}/disabled/plugins_data/A-$name"]],
            verify => sub { die "Undo this.\n" if $fail });
        is(result($result), $fail ? 'undone 0' : 'complete 0', ($fail ? 'undoes' : 'completes') . ' a change in: ' . substr $name, 0, 20);
        is_deeply(files($special->{root}), $before, '...exactly') if $fail;
    }
    ok(!-e "$special->{root}/plugins/A-$name" && main::open_safe_records($special->{data_root})->{"A-$name"}, '...with its files and record');
}

done_testing();
