# ---- Mod records: no terminal code here ----

# The "mods" record has what the app knows about each mod, as Namespace-Name => a hash of:
#   source    => thunderstore if the app installed it, or existing. In dev mode, the app can also install a mod
#                from a file, github_release, or github_artifact (MOD-12).
#   from      => for those three: where the zip came from. file is its file name, address is the GitHub address,
#                asset or artifact is the name on GitHub, inner is the name of the package in a wrapper zip, and
#                sha256 is the checksum of the package zip.
#   chosen    => whether the user chose it. If not, it's only there because another mod needs it.
#   version   => the package's version, or for an existing mod, its manifest's. It can be empty.
#   confirmed => whether the app knows that's right
#   needs     => what that version needs, such as Namespace-Name-1.0.0
#   manifest  => the version in the installed manifest. This can be wrong, so it's only used to notice changes.
#   package   => the package's own manifest data, for mods the app installed
#   mod_id    => the ID that h2macos uses, or undef if it isn't clear. It isn't always the package's name.
#   files     => its files when it was installed or first found, or undef if they haven't been recorded yet. For an
#                existing mod, this doesn't show which files came with it. See hash_files.
#   found     => a version that was installed outside the app: { manifest, mod_id }. Everything above stays the same.
#   returned  => whether it was removed and then came back. Its version stays unconfirmed until the mod is updated.
#   removed   => "outside" or "app" if it was removed
#   checked   => the last full check of its files: { time, changed (how many are changed, added or missing) }
# File names are kept as bytes, with one character for each, so every name stays exactly the same.

# Opens the records. Returns (records, error). If there's an error, they can't be changed, and no mod is tracked.
# Two damaged copies are kept under a new name, then every mod starts again as an existing mod.
sub open_records {
    my ($data_root) = @_;
    my $loaded = eval { load_record($data_root, 'mods', $MODS_FORMAT) } or return ({}, $@);
    my $status = $loaded->{status};
    my $data   = $loaded->{data};
    return ($data, undef) if $status =~ /^(?:ok|backup)$/ && ref $data eq 'HASH' && !grep { ref ne 'HASH' } values %$data;
    return ({}, undef) if $status eq 'missing';
    return ({}, phrase('open_records.a_newer_version_of_h2macmods_saved_the') . "\n") if $status eq 'too_new';
    return ({}, phrase('open_records.the_app_cannot_open_the_mod_records', error => $loaded->{error})) if $status eq 'unreadable';

    my $kept = eval {
        for my $path (grep { -e $_ } map { "$data_root/mods.json$_" } '', '.backup') {
            my $new = sprintf '%s.damaged-%d', $path, int(Time::HiRes::time() * 1_000_000);
            rename $path, $new or die phrase('open_records.cannot_keep_the_damaged_record_path_error', path => $path, error => $!) . "\n";
        }
        1;
    };
    return ({}, $kept ? undef : $@);
}

# Returns a new copy of the records that matches the mods on this Mac. $mods is from inspect_mods, and $details
# has read_mod's result for each one. It never reads or changes a mod's files, and never looks anything up online.
sub update_records {
    my ($records, $mods, $details) = @_;
    my %new;
    for my $name (keys %$records, keys %$mods) {
        next if $new{$name};
        my $old    = $records->{$name};
        my $status = $mods->{$name};
        my $now    = $details->{$name};
        if (!$old) {
            $new{$name} = {
                source => 'existing', chosen => 1, confirmed => 0, version => $now->{version}, manifest => $now->{version},
                needs => $now->{needs}, mod_id => $now->{mod_id}, files => undef,
            };
            next;
        }
        my $record = $new{$name} = {%$old};
        if (!$status) {
            $record->{removed} ||= 'outside';
            next;
        }
        $record->{returned} = 1 if delete $record->{removed};
        # A different copy could be found for a mod that needs attention, so wait until that's fixed.
        next if status_problem($status) || !$now;
        if ($now->{version} eq $old->{manifest}) {
            delete $record->{found};
        }
        else {
            $record->{found} = { manifest => $now->{version}, mod_id => $now->{mod_id} };
        }
    }
    return \%new;
}

# Returns (version, whether it's confirmed) for a mod now. The version can be empty.
sub record_version {
    my ($record) = @_;
    return ('', 0) unless $record;
    return ($record->{found}{manifest}, 0) if $record->{found};
    return ($record->{version}, $record->{confirmed} && !$record->{returned} ? 1 : 0);
}

# Compares a mod's version with the newest one in the saved Thunderstore list. $latest is undef if it isn't listed.
# Returns update, maybe, not confirmed, current or not listed.
sub update_status {
    my ($record, $latest) = @_;
    return phrase('shared.not_listed') unless defined $latest;
    my ($version, $confirmed) = record_version($record);
    my $newer = parse_version($version) && parse_version($latest) ? compare_versions($latest, $version) > 0 : undef;
    return phrase('update_status.not_confirmed') if !defined $newer || (!$newer && !$confirmed);
    return $confirmed ? ($newer ? 'update' : 'current') : 'maybe';
}

# Reads a mod's manifest, and works out the ID that h2macos will use. It returns empty values for anything that
# can't be read or isn't clear.
sub read_mod {
    my ($folder) = @_;
    my ($version, @needs) = ('');
    my $manifest = eval { read_manifest($folder) };
    if ($manifest) {
        $version = $manifest->{version_number} if is_text($manifest->{version_number});
        @needs = grep { is_text($_) } @{ $manifest->{dependencies} } if ref $manifest->{dependencies} eq 'ARRAY';
    }
    my %ids = map { $_ => 1 } eval { mod_ids($folder) };
    return { version => "$version", needs => [map { "$_" } @needs], mod_id => keys %ids == 1 ? (keys %ids)[0] : undef };
}

# Returns the ID for every main.lua, the same way as the loader: from the nearest folder with a manifest.json, up
# to any second hyphen. It dies if it can't check all of them, or if there's a link, because the loader follows them.
sub mod_ids {
    my ($top) = @_;
    my (@ids, $visit);
    $visit = sub {
        my ($folder, $id) = @_;
        opendir my $dir, $folder or die phrase('shared.cannot_read_path_error', path => $folder, error => $!) . "\n";
        my @names = grep { !/\A\.\.?\z/ } readdir $dir;
        if (-e "$folder/manifest.json") {
            ($id) = File::Basename::basename($folder) =~ /\A([^-]*(?:-[^-]*)?)/;
        }
        for my $name (@names) {
            my $path = "$folder/$name";
            lstat $path or die phrase('shared.cannot_read_path_error', path => $path, error => $!) . "\n";
            die phrase('mod_ids.the_mod_has_a_link_path', path => $path) . "\n" if -l _;
            if (-d _) { $visit->($path, $id) }
            elsif ($name eq 'main.lua') { push @ids, defined $id ? $id : die phrase('mod_ids.there_is_no_manifest_for_path', path => $path) . "\n" }
        }
    };
    my $ok = !-l $top && eval { $visit->($top, undef); 1 };
    my $error = $@;
    undef $visit;    # it refers to itself, so Perl wouldn't free it
    die $error || phrase('mod_ids.the_mod_is_a_link_top', top => $top) . "\n" unless $ok;
    return @ids;
}

# Returns a mod's enabled or disabled folders, as plugins and plugins_data => path. Use it only if the status is on
# or off. Settings aren't included, because they change in normal use.
sub mod_paths {
    my ($root, $name, $status) = @_;
    my $base = $status eq 'off' ? "$root/disabled" : $root;
    return map { $_ => "$base/$_/$name" } grep { -e "$base/$_/$name" || -l "$base/$_/$name" } qw(plugins plugins_data);
}

# Checks every file in some folders, given as a name for each folder => its path. Returns each file as
# NAME/path/to/file => a hash of size and sha256, or link, or other. Links aren't followed. It dies if a file can't
# be read, or changes while it's being read. This can be slow, so use it in a task.
sub hash_files {
    my ($paths, $report) = @_;
    my %found;
    my $total = 0;
    my $visit;
    $visit = sub {
        my ($name, $path) = @_;
        my @info = lstat $path or die phrase('shared.cannot_read_path_error', path => $path, error => $!) . "\n";
        if (-l _) {
            my $target = readlink $path;
            die phrase('shared.cannot_read_path_error', path => $path, error => $!) . "\n" unless defined $target;
            $found{$name} = { link => $target };
        }
        elsif (-d _) {
            opendir my $dir, $path or die phrase('shared.cannot_read_path_error', path => $path, error => $!) . "\n";
            $visit->("$name/$_", "$path/$_") for grep { !/\A\.\.?\z/ } readdir $dir;
        }
        elsif (-f _) {
            $total += $info[7];
            $found{$name} = { path => $path, size => $info[7] };
        }
        else {
            $found{$name} = { other => 1 };
        }
    };
    my $ok    = eval { $visit->($_, $paths->{$_}) for sort keys %$paths; 1 };
    my $error = $@;
    undef $visit;    # it refers to itself, so Perl wouldn't free it
    die $error unless $ok;

    my ($done, $shown) = (0, 0);
    for my $name (sort keys %found) {
        my $path = delete $found{$name}{path};
        next unless defined $path;
        $found{$name}{sha256} = hash_file($path, $found{$name}{size}, sub {
            $done += $_[0];
            return if !$report || $done - $shown < 4 * 1024 * 1024;
            $report->($done, $total);
            $shown = $done;
        });
    }
    return \%found;
}

sub hash_file {
    my ($path, $size, $read) = @_;
    sysopen my $file, $path, Fcntl::O_RDONLY() | Fcntl::O_NOFOLLOW() | Fcntl::O_NONBLOCK() or die phrase('shared.cannot_open_path_error', path => $path, error => $!) . "\n";
    binmode $file;
    die phrase('shared.path_changed_during_the_check', path => $path) . "\n" unless -f $file;
    # These times include fractions of a second, so quick changes are found too.
    my @before = Time::HiRes::stat($file);
    die phrase('shared.path_changed_during_the_check', path => $path) . "\n" unless @before && $before[7] == $size;
    my $sha = Digest::SHA->new(256);
    while (1) {
        my $count = sysread $file, my $part, 1024 * 1024;
        next if !defined $count && $!{EINTR};
        die phrase('shared.cannot_read_path_error', path => $path, error => $!) . "\n" unless defined $count;
        last if !$count;
        $sha->add($part);
        $read->($count) if $read;
    }
    my @after = Time::HiRes::stat($file);
    my @now   = Time::HiRes::lstat($path);
    # device, inode, size, modified and changed
    my $same = @after && @now && !grep { $before[$_] != $after[$_] || $before[$_] != $now[$_] } 0, 1, 7, 9, 10;
    die phrase('shared.path_changed_during_the_check', path => $path) . "\n" unless $same;
    return $sha->hexdigest;
}

# Compares a mod's files now (from hash_files) with its record. Returns a hash of:
#   files     => its files now
#   unchanged, changed, added, missing => sorted names
#   unknown   => names that are there now, but might not be from the package. Treat them as the user's files.
#   packaged  => whether the record is a list of the package's files, for the version that's installed now
#   same      => true only if every file was checked, and none is changed, added or missing
# It doesn't show who changed a file, and a change doesn't mean anything is wrong.
sub compare_files {
    my ($record, $files) = @_;
    my $old = $record && $record->{files} ? $record->{files} : {};
    my %result = (files => $files, map { $_ => [] } qw(unchanged changed added missing unknown));
    # Settings aren't part of the check, because they change in normal use.
    my %names = map { $_ => 1 } keys %$files, grep { !m{\Aconfig/} } keys %$old;
    for my $name (sort keys %names) {
        my $type = !$files->{$name} ? 'missing' : !$old->{$name} ? 'added' : same_file($old->{$name}, $files->{$name}) ? 'unchanged' : 'changed';
        push @{ $result{$type} }, $name;
    }
    $result{packaged} = $record && $record->{files} && is_package_source($record->{source}) && !$record->{found} ? 1 : 0;
    $result{unknown}  = $result{packaged} ? $result{added} : [sort keys %$files];
    $result{same}     = $record && $record->{files} && !@{ $result{changed} } && !@{ $result{added} } && !@{ $result{missing} } ? 1 : 0;
    return \%result;
}

# Whether two results from hash_files are for the same contents. Special files can't be compared, so they never are.
sub same_file {
    my ($one, $two) = @_;
    for my $key (qw(size sha256 link)) {
        return 0 if defined $one->{$key} != defined $two->{$key} || (defined $one->{$key} && "$one->{$key}" ne "$two->{$key}");
    }
    return defined $one->{sha256} || defined $one->{link} ? 1 : 0;
}

