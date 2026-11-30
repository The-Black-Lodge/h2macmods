# Saved copies of changed and added mod files.
use strict;
use warnings;
use Test::More;
use Digest::SHA ();
use JSON::PP ();
use SafeTest qw(setup load_app make_command make_mod read_file write_file special_names tree);

my $root = setup();
my ($mods, $data, $home) = ("$root/mods", "$root/home/data", "$root/home");
load_app(
    pgrep => make_command('pgrep', 'exit 1;'),
    open  => make_command('open', 'open my $f, ">>", "$ENV{HOME}/opened"; print {$f} "$ARGV[0]\n";'),
    df    => make_command('df', 'print "Filesystem 1024-blocks Used Available Capacity Mounted\n"; print "/dev/disk 100 90 10 90% /\n";'),
);
main::private_folder($data);
sub error { my ($code) = @_; return eval { $code->(); 1 } ? 'no error' : $@ }

# ---- Plan for updates and removals ----
make_mod($mods, 'A-Mod');
write_file("$mods/plugins/A-Mod/extra.lua", 'added');
write_file("$mods/plugins/A-Mod/main.lua", 'changed');
write_file("$mods/config/A-Mod.cfg", 'settings');
my %paths = main::mod_paths($mods, 'A-Mod', 'on');
my $files = main::hash_files(\%paths);
my $record = {
    source => 'thunderstore', files => {
        'plugins/main.lua' => { size => 8, sha256 => Digest::SHA::sha256_hex("-- A-Mod\n") },
        'plugins/manifest.json' => $files->{'plugins/manifest.json'},
        'plugins_data/data.txt' => $files->{'plugins_data/data.txt'},
    },
};
my $comparison = main::compare_files($record, $files);
is_deeply([sort @{ $comparison->{changed} }], ['plugins/main.lua'], 'finds a changed package file');
is_deeply([sort @{ $comparison->{added} }], ['plugins/extra.lua'], 'finds an added file');
ok($comparison->{packaged}, 'a Thunderstore record is packaged');

my $update = main::plan_mod_copies(
    action => 'update', comparison => $comparison, mod => 'A-Mod', version => '1.0.0', to_version => '1.1.0',
    new_files => {
        'plugins/main.lua' => { size => 1, sha256 => Digest::SHA::sha256_hex('n') },
        'plugins/manifest.json' => $files->{'plugins/manifest.json'},
        'plugins/new.lua' => { size => 1, sha256 => Digest::SHA::sha256_hex('x') },
    },
);
is_deeply([sort @{ $update->{save} }], ['plugins/extra.lua', 'plugins/main.lua'], 'update saves changed and added files');
is_deeply($update->{remove}, ['plugins_data/data.txt'], '...and removes an unchanged package file that the new version does not have');
is_deeply($update->{replace}, ['plugins/manifest.json'], '...and replaces an unchanged file that the new version still has');
ok($update->{needs_data_warning}, '...and warns when there is no keep rule');
my $described = join("\n", main::describe_copy_plan($update, "$data/mod-copies"));
unlike($described, qr/Files to save.*config/s, 'settings are not listed as saved files');
like($described, qr/Settings in config\/ stay in place/, '...and the plan says that settings stay');

my $remove = main::plan_mod_copies(
    action => 'remove', comparison => $comparison, mod => 'A-Mod', version => '1.0.0',
);
is_deeply([sort @{ $remove->{save} }], ['plugins/extra.lua', 'plugins/main.lua'], 'removal saves changed and added files');
is_deeply([sort @{ $remove->{remove} }], ['plugins/manifest.json', 'plugins_data/data.txt'], '...and removes unchanged package files');

# Existing mods: full copy on update
my $existing = main::compare_files({ source => 'existing', files => $record->{files} }, $files);
my $full = main::plan_mod_copies(
    action => 'update', comparison => $existing, mod => 'A-Mod', version => '1.0.0', to_version => '1.1.0',
    new_files => {},
);
is_deeply([sort @{ $full->{save} }], [sort grep { !m{\Aconfig/} } keys %$files], 'an existing mod saves every current file on update');

# ---- Sample keep-file rule ----
{
    no warnings 'once';
    local @main::KEEP_FILE_RULES = ({
        mod => 'A-Mod', from_version => '1.0.0', to_version => '1.1.0',
        files => ['plugins/extra.lua', 'plugins/main.lua'],
    });
    my $kept = main::plan_mod_copies(
        action => 'update', comparison => $comparison, mod => 'A-Mod', version => '1.0.0', to_version => '1.1.0',
        new_files => { 'plugins/main.lua' => { size => 1, sha256 => 'a' x 64 } },
    );
    is_deeply($kept->{keep}, ['plugins/extra.lua'], 'a sample rule can keep a file that does not conflict');
    is_deeply($kept->{save}, ['plugins/main.lua'], '...but not a file that the new version also has');
}

# ---- Save, list, open, delete ----
my $plan = main::plan_mod_copies(
    action => 'update', comparison => $comparison, mod => 'A-Mod', version => '1.0.0', to_version => '1.1.0',
    new_files => {},
);
like(error(sub { main::check_space($data, $plan->{bytes} + 64 * 1024 * 1024) }), qr/not sufficient disk space/,
    'a full disk stops the change before a copy');
$main::COMMANDS{df} = make_command('df-ok', 'print "Filesystem 1024-blocks Used Available Capacity Mounted\n"; print "/dev/disk 1000000 1 999999 1% /\n";');

my $before = tree($mods);
my $copy = main::save_mod_copy($data, $plan, \%paths, $files);
ok($copy->{path} =~ m{\Q$data/mod-copies/A-Mod/1.0.0/\E}, 'the copy is under the h2macmods folder');
is_deeply(tree($mods), $before, '...and the mod files did not change');
is_deeply([sort keys %{ $copy->{files} }], [sort @{ $plan->{save} }], '...with every planned file');
ok(-f "$copy->{path}/copy.json", '...and a record');

my $listed = main::list_mod_copies($data);
is(scalar @{ $listed->{copies} }, 1, 'lists the saved copy');
is($listed->{copies}[0]{path}, $copy->{path}, '...with its path');

main::open_path($copy->{path});
like(read_file("$home/opened"), qr/\Q$copy->{path}\E/, 'can open the copy folder');

# Damaged copy is kept and reported
write_file("$copy->{path}/plugins/main.lua", 'tampered');
like(error(sub { main::read_mod_copy($copy->{path}) }), qr/changed|not correct|damaged/i, 'a damaged copy is rejected');
my $listed2 = main::list_mod_copies($data);
ok(@{ $listed2->{damaged} }, '...and listed as damaged');
ok(!grep({ $_->{path} eq $copy->{path} } @{ $listed2->{copies} }), '...not as a good copy');

# Restore by replacing the damaged folder, then delete
main::remove_folder("$data/mod-copies/A-Mod/1.0.0", $copy->{path});
$copy = main::save_mod_copy($data, $plan, \%paths, $files);
ok(main::delete_mod_copy($data, $copy->{path}), 'deletes a checked copy');
ok(!-e $copy->{path}, '...so its folder is gone');
is_deeply(tree($mods), $before, '...without changing the mod');

# A second copy gets its own folder
my $first = main::save_mod_copy($data, $plan, \%paths, $files);
my $second = main::save_mod_copy($data, $plan, \%paths, $files);
isnt($second->{path}, $first->{path}, 'a second copy gets its own folder');
main::delete_mod_copy($data, $_) for map { $_->{path} } @{ main::list_mod_copies($data)->{copies} };

# ---- Two confirmations to delete ----
my $state = main::new_state(root => $mods, data_root => $data, cache_root => "$root/home/cache");
$copy = main::save_mod_copy($data, $plan, \%paths, $files);
main::go_to($state, 'troubleshooting');
main::go_to($state, 'copies');
my ($row) = grep { ($_->{id} || '') eq "copy $copy->{path}" } main::menu_items($state);
ok($row, 'Troubleshooting can open the list of copies');
$row->{run}->();
is(main::screen($state)->{name}, 'copy_details', '...and the copy details');
main::ask_to_delete_copy($state, $copy->{path});
is($state->{dialog}{choice}, 'cancel', 'the first delete confirmation selects Cancel');
$state->{dialog}{choice} = 'confirm';
$state->{deliberate} = 1;
main::handle_dialog($state, 'enter');
ok($state->{dialog}, 'a second confirmation opens');
is($state->{dialog}{choice}, 'cancel', '...with Cancel selected');
like($state->{dialog}{title}, qr/permanently/, '...and asks to delete permanently');
$state->{dialog}{choice} = 'confirm';
$state->{deliberate} = 1;
main::handle_dialog($state, 'enter');
ok(!-e $copy->{path}, 'the copy is deleted after both confirmations');

# Empty plan makes no folder
my $empty_files = { 'plugins/manifest.json' => $record->{files}{'plugins/manifest.json'} };
my $empty = main::plan_mod_copies(
    action => 'remove',
    comparison => main::compare_files($record, $empty_files),
    mod => 'A-Mod', version => '1.0.0',
);
my $none = main::save_mod_copy($data, $empty, \%paths, $empty_files);
ok(!defined $none->{path}, 'no files to save means no copy folder');

# Special names in the data folder
make_mod($mods, 'B-Mod');
my %b_paths = main::mod_paths($mods, 'B-Mod', 'on');
my $b_files = main::hash_files(\%b_paths);
my $b_compare = main::compare_files({ source => 'existing' }, $b_files);
my $b_plan = main::plan_mod_copies(
    action => 'update', comparison => $b_compare, mod => 'B-Mod', version => '1.0.0', to_version => '2.0.0', new_files => {},
);
for my $name (special_names()) {
    my $special = main::private_folder("$home/$name");
    my $b_copy = main::save_mod_copy($special, $b_plan, \%b_paths, $b_files);
    ok($b_copy->{path}, "saves a copy when the data folder is: $name");
    ok(main::delete_mod_copy($special, $b_copy->{path}), "...and can delete it");
}

done_testing();
