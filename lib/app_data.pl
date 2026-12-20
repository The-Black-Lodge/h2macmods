# ---- App data: no terminal code here ----

# Records are JSON files in the app's own private folder:
#   kind   => the record's name, so one can't be mistaken for another
#   format => the format it was saved in
#   reader => the oldest format that can still read it. Only raise it if older versions can't use the data.
#   sha256 => a checksum of data, to find damage. It doesn't show who saved the file.
#   data   => the data. Keep any keys you don't recognize: they may be from a newer version.
# NAME.json.backup is the last good copy before the current one. NAME.format-N.json is the last copy in an older
# format. It's never restored automatically, because that could lose newer records.

my $MAX_RECORD = 64 * 1024 * 1024;

# Makes a folder that only this Mac user can open, or checks one that's already there. Its parent must exist.
sub private_folder {
    my ($path) = @_;
    if (!mkdir $path, 0700) {
        die phrase('shared.cannot_make_path_error', path => $path, error => $!) . "\n" unless $!{EEXIST};
    }
    my @info = lstat $path or die phrase('shared.cannot_read_path_error', path => $path, error => $!) . "\n";
    die phrase('private_folder.path_is_not_a_folder_the_app', path => $path) . "\n" unless -d _;    # lstat, so links aren't allowed
    die phrase('private_folder.path_belongs_to_a_different_mac_user', path => $path) . "\n" unless $info[4] == $>;
    if (($info[2] & 07777) != 0700) {
        chmod 0700, $path or die phrase('private_folder.cannot_make_path_private_error', path => $path, error => $!) . "\n";
    }
    return $path;
}

# Returns a hash with a status and, if it can be used, the data:
#   ok         => the current copy is good
#   backup     => the current copy is missing or damaged, so this is the backup
#   missing    => nothing has been saved
#   damaged    => no copy can be used. Don't change whatever the record describes.
#   too_new    => a newer version saved it, and this version can't read it
#   unreadable => macOS can't open a copy, so it may still be good
sub load_record {
    my ($folder, $name, $format) = @_;
    my $current = read_record("$folder/$name.json", $name, $format);
    return $current if $current->{status} =~ /^(?:ok|too_new|unreadable)$/;
    my $backup = read_record("$folder/$name.json.backup", $name, $format);
    return { %$backup, status => 'backup' } if $backup->{status} eq 'ok';
    return $backup if $backup->{status} =~ /^(?:too_new|unreadable)$/;
    return { status => $current->{status} eq 'missing' && $backup->{status} eq 'missing' ? 'missing' : 'damaged' };
}

sub read_record {
    my ($path, $name, $format) = @_;
    my $bytes = eval { read_private_file($path) };
    return { status => 'unreadable', error => $@ } if $@;
    return { status => 'missing' } unless defined $bytes;

    my $record = eval { JSON::PP->new->utf8->decode($bytes) };
    return { status => 'damaged' } unless ref $record eq 'HASH' && ($record->{kind} || '') eq $name
        && !grep { !defined $record->{$_} || ref $record->{$_} || $record->{$_} !~ /^[1-9][0-9]{0,8}\z/ } qw(format reader);
    return { status => 'too_new', format => $record->{format} } if $record->{reader} > $format;
    return { status => 'damaged' } unless exists $record->{data} && defined $record->{sha256}
        && $record->{sha256} eq record_checksum($record);
    return { status => 'ok', format => $record->{format}, data => $record->{data}, bytes => $bytes };
}

sub record_checksum {
    my ($record) = @_;
    my %signed = map { $_ => $record->{$_} } qw(kind format reader data);
    # As text, so it's the same before saving and after loading.
    $signed{$_} = "$signed{$_}" for qw(format reader);
    return Digest::SHA::sha256_hex(JSON::PP->new->utf8->canonical->encode(\%signed));
}

# Saves a record in one step. If it dies, the current copy hasn't changed, or it's the new one and is complete.
# $reader is the oldest format that can read this data, and is $format unless it's set.
sub save_record {
    my ($folder, $name, $format, $data, $reader) = @_;
    $reader ||= $format;
    my $path    = "$folder/$name.json";
    my $current = read_record($path, $name, $format);
    my $backup  = read_record("$path.backup", $name, $format);
    for my $copy ($current, $backup) {
        die phrase('save_record.a_newer_version_of_h2macmods_saved_name', name => $name) . "\n" if $copy->{status} eq 'too_new';
        die $copy->{error} if $copy->{status} eq 'unreadable';
    }
    # An older version can read some newer formats, but saving would lose the parts it doesn't know about.
    my ($good) = grep { $_->{status} eq 'ok' } $current, $backup;
    die phrase('save_record.a_newer_version_of_h2macmods_saved_name', name => $name) . "\n" if $good && $good->{format} > $format;

    my $record = { kind => $name, format => $format, reader => $reader, data => $data };
    my $json   = JSON::PP->new->utf8->canonical->pretty;
    # Decode it first, so the checksum is for exactly what will be loaded.
    $record = JSON::PP->new->utf8->decode($json->encode($record));
    $record->{sha256} = record_checksum($record);
    my $bytes = $json->encode($record);
    die phrase('save_record.the_name_record_is_too_large_to', name => $name) . "\n" if length $bytes > $MAX_RECORD;

    replace_private_file("$folder/$name.format-$good->{format}.json", $good->{bytes})
        if $good && $good->{format} < $format;
    replace_private_file("$path.backup", $current->{bytes}) if $current->{status} eq 'ok';
    replace_private_file($path, $bytes);
    return 1;
}

# A yes or no setting of the app in app.json, such as a help that the user does not want to see again.
sub app_flag {
    my ($data_root, $name) = @_;
    my $loaded = eval { load_record($data_root, 'app', 1) };
    return $loaded && ref $loaded->{data} eq 'HASH' && $loaded->{data}{$name} ? 1 : 0;
}

# Sets the setting on, or off when $on is given and false.
sub set_app_flag {
    my ($data_root, $name, $on) = @_;
    $on = 1 if @_ < 3;
    private_folder($data_root);
    my $loaded = load_record($data_root, 'app', 1);
    my $data = ref $loaded->{data} eq 'HASH' ? { %{ $loaded->{data} } } : {};
    if ($on) { $data->{$name} = JSON::PP::true } else { delete $data->{$name} }
    save_record($data_root, 'app', 1, $data);
    return 1;
}

# Returns the file's bytes, or undef if there's no file.
sub read_private_file {
    my ($path) = @_;
    # O_NONBLOCK so a pipe with this name can't make the app wait forever.
    sysopen my $file, $path, Fcntl::O_RDONLY() | Fcntl::O_NOFOLLOW() | Fcntl::O_NONBLOCK() or do {
        return undef if $!{ENOENT};
        die phrase('shared.cannot_open_path_error', path => $path, error => $!) . "\n";
    };
    binmode $file;
    die phrase('shared.cannot_read_path_it_is_not_a', path => $path) . "\n" unless -f $file;
    die phrase('read_private_file.cannot_read_path_it_is_too_large', path => $path) . "\n" if -s $file > $MAX_RECORD;
    my $bytes = '';
    while (1) {
        my $count = sysread $file, $bytes, 1024 * 1024, length $bytes;
        next if !defined $count && $!{EINTR};
        die phrase('shared.cannot_read_path_error', path => $path, error => $!) . "\n" unless defined $count;
        last if !$count;
        die phrase('read_private_file.cannot_read_path_it_is_too_large', path => $path) . "\n" if length $bytes > $MAX_RECORD;
    }
    return $bytes;
}

# Writes and checks a new file, then puts it in place in one step. If it fails, the old file doesn't change.
# The new file has the permissions in $mode, or 0600.
sub replace_private_file {
    my ($path, $bytes, $mode) = @_;
    $mode //= 0600;
    my $parent = File::Basename::dirname($path);
    my @parent = lstat $parent or die phrase('shared.cannot_save_path_error', path => $path, error => $!) . "\n";
    die phrase('replace_private_file.cannot_save_path_its_folder_is_not', path => $path) . "\n" unless -d _ && $parent[4] == $>;
    my $new = sprintf '%s.new-%d-%d', $path, $$, int(Time::HiRes::time() * 1_000_000);
    sysopen my $file, $new, Fcntl::O_WRONLY() | Fcntl::O_CREAT() | Fcntl::O_EXCL() | Fcntl::O_NOFOLLOW(), $mode
        or die phrase('shared.cannot_save_path_error', path => $path, error => $!) . "\n";
    my $saved = eval {
        binmode $file;
        write_all($file, $bytes);
        $file->sync or die "$!\n";
        close $file or die "$!\n";
        my $check = read_private_file($new);
        die phrase('replace_private_file.the_saved_data_is_not_correct') . "\n" unless defined $check && $check eq $bytes;
        my @now = lstat $parent or die "$!\n";
        die phrase('replace_private_file.its_folder_changed') . "\n" unless -d _ && $now[0] == $parent[0] && $now[1] == $parent[1] && $now[4] == $>;
        rename $new, $path or die "$!\n";
        1;
    };
    if (!$saved) {
        chomp(my $error = $@);
        unlink $new;
        die phrase('shared.cannot_save_path_error', path => $path, error => $error) . "\n";
    }
    # Make sure the new name is saved too. The file is already in place, so an error here changes nothing.
    if (sysopen my $folder, File::Basename::dirname($path), Fcntl::O_RDONLY()) {
        $folder->sync;
    }
    return 1;
}

sub write_all {
    my ($file, $bytes) = @_;
    my $written = 0;
    while ($written < length $bytes) {
        my $count = syswrite $file, $bytes, length($bytes) - $written, $written;
        next if !defined $count && $!{EINTR};
        die "$!\n" unless defined $count;
        $written += $count;
    }
}

