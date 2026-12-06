# ---- Saved lists: no terminal code here ----

# A saved list is one line of JSON about it, then its bytes exactly as they were downloaded. NAME.previous is the
# last good list that was different.

# The name of a list for messages.
sub list_name {
    my ($list) = @_;
    return phrase($list->{name});
}

sub fetch_list {
    my ($name, $report) = @_;
    my $list = $LISTS{$name};
    return fetch_text($list->{url}, what => phrase('fetch_list.the_name', name => list_name($list)), max => $list->{max}, seconds => 60, report => $report);
}

sub list_folder {
    my ($state, $name) = @_;
    return $LISTS{$name}{keep} ? "$state->{data_root}/lists" : $state->{cache_root};
}

sub list_path {
    my ($state, $name) = @_;
    return list_folder($state, $name) . "/$name.format-$LISTS{$name}{format}.list";
}

# Reads one saved copy and checks it for damage. Returns it or undef. There's no difference here between missing
# and damaged, because neither can be used and both can be downloaded again.
sub read_list_file {
    my ($path, $name) = @_;
    my $list  = $LISTS{$name};
    my $saved = eval { read_private_file($path) };
    return unless defined $saved && $saved =~ s/\A([^\n]{1,1000})\n//;
    my $line = $1;
    my $info = eval { JSON::PP->new->utf8->decode($line) };
    return unless ref $info eq 'HASH' && ($info->{kind} || '') eq $name && ($info->{format} || '') eq $list->{format}
        && defined $info->{sha256} && $info->{sha256} eq list_checksum($info, $saved)
        && defined $info->{checked} && $info->{checked} =~ /\A[0-9]{1,12}\z/;
    return { checked => $info->{checked} + 0, bytes => $saved };
}

# Does the same, then checks and reads the list itself. This can be slow, so use it in a task.
sub read_saved_list {
    my ($path, $name) = @_;
    my $read  = $LISTS{$name}{read} or return;
    my $saved = read_list_file($path, $name) or return;
    my @found = eval { $read->($saved->{bytes}) };
    return if $@ || !@found;
    return { %$saved, data => $found[0], number => $found[1], date => $found[2] };
}

sub list_checksum {
    my ($info, $bytes) = @_;
    return Digest::SHA::sha256_hex(join "\n", (map { "$info->{$_}" } qw(kind format checked)), $bytes);
}

# Returns the best saved copy, or undef if there isn't one. source says if it's the current or previous copy.
sub load_saved_list {
    my ($state, $name) = @_;
    my $path = list_path($state, $name);
    my $list = read_saved_list($path, $name);
    return { %$list, source => 'current' } if $list;
    $list = read_saved_list("$path.previous", $name);
    return $list ? { %$list, source => 'previous' } : undef;
}

# Saves a list that has been checked. $number is undef if this list doesn't use numbers. It dies without changing
# the saved list if it's older, or if it's different but has the same number.
sub save_list {
    my ($state, $name, $bytes, $number, $checked) = @_;
    my $list = $LISTS{$name};
    die phrase('save_list.the_name_is_too_large_to_save', name => list_name($list)) . "\n" if length $bytes > $list->{max};
    # This is first, so clearing or damaging the list can't make the app accept an older one.
    save_list_number($state, $name, $bytes, $number) if $list->{numbered};

    my $folder = list_folder($state, $name);
    private_folder($list->{keep} ? $state->{data_root} : $folder);
    private_folder($folder);
    my $path = list_path($state, $name);
    my $info = { kind => $name, format => $list->{format}, checked => int $checked };
    $info->{sha256} = list_checksum($info, $bytes);
    my $old = read_list_file($path, $name);
    if ($old && $old->{bytes} ne $bytes) {
        replace_private_file("$path.previous", read_private_file($path));
    }
    replace_private_file($path, JSON::PP->new->utf8->canonical->encode($info) . "\n$bytes");
}

# Remembers the highest number of each list, and the list that had it. This isn't in the cache, because macOS can
# clear that.
sub save_list_number {
    my ($state, $name, $bytes, $number) = @_;
    my $what = list_name($LISTS{$name});
    die phrase('save_list_number.the_what_does_not_have_a_correct', what => $what) . "\n" unless defined $number && $number =~ /\A[1-9][0-9]{0,14}\z/;
    private_folder($state->{data_root});
    my $record = load_record($state->{data_root}, 'list-numbers', 1);
    die phrase('save_list_number.the_app_cannot_check_if_the_what', what => $what) . "\n"
        unless $record->{status} =~ /^(?:ok|backup|missing)$/;
    # The backup can have a lower number than the damaged record did, so check the saved lists too.
    my $numbers = $record->{data} || {};
    my $known   = $numbers->{$name};
    if ($record->{status} eq 'backup') {
        my $saved = load_saved_list($state, $name);
        $known = { number => $saved->{number}, sha256 => Digest::SHA::sha256_hex($saved->{bytes}) }
            if $saved && (!$known || $saved->{number} > $known->{number});
    }
    my $sha256 = Digest::SHA::sha256_hex($bytes);
    if ($known) {
        die phrase('save_list_number.the_what_is_older_than_the_saved', what => $what) . "\n" if $number < $known->{number};
        die phrase('save_list_number.the_what_changed_but_its_number_did', what => $what) . "\n"
            if $number == $known->{number} && $sha256 ne $known->{sha256};
        return if $number == $known->{number} && $record->{status} eq 'ok';
    }
    save_record($state->{data_root}, 'list-numbers', 1, { %$numbers, $name => { number => $number + 0, sha256 => $sha256 } });
}

# Returns how many seconds it's been since the last successful check, or undef if the clock can't be trusted.
sub list_age {
    my ($info, $now) = @_;
    return if $info->{unknown_age} || !defined $info->{checked} || $info->{checked} > $now;
    return $now - $info->{checked};
}

# Whether the app is using a different mod folder from h2macos.
sub uses_other_mod_root {
    my ($mod_root, $loader_root) = @_;
    my @mod    = stat $mod_root;
    my @loader = stat $loader_root;
    return "$mod[0]:$mod[1]" ne "$loader[0]:$loader[1]" if @mod && @loader;
    return 1 if @mod || @loader;
    s{/+\z}{} for $mod_root, $loader_root;
    return $mod_root ne $loader_root;
}

# Makes a private folder where new mod files can be prepared. It has to be on the same disk as the mod folder,
# so they can be renamed into place, and somewhere h2macos doesn't look. The mod folder must already exist.
sub staging_folder {
    my ($data_root, $mod_root) = @_;
    # This has to be there first, or a different folder would be the right one before and after it's made.
    private_folder($data_root);
    my $real = Cwd::realpath($mod_root);
    my $disk = defined $real ? (stat $real)[0] : undef;
    die phrase('staging_folder.cannot_open_the_mod_folder_mod_root', mod_root => $mod_root) . "\n" unless defined $disk;
    for my $path ("$data_root/staging", File::Basename::dirname($real) . '/.h2macmods-staging') {
        my $parent_disk = (stat File::Basename::dirname($path))[0];
        next unless defined $parent_disk && $parent_disk == $disk;
        private_folder($path);
        return $path if (stat $path)[0] == $disk;
    }
    die phrase('staging_folder.the_app_cannot_prepare_files_on_the') . "\n";
}

