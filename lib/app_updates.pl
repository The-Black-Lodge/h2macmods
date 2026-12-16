# ---- Self-check: no terminal code here ----

sub is_h2macmods_app_file {
    my ($path) = @_;
    return 0 unless defined $path && -f $path && !-l $path;
    my $data = eval { read_private_file($path) };
    return 0 unless defined $data && length $data;
    return $data =~ /\A#!\/usr\/bin\/perl\b/
        && $data =~ /\bour \$APP_VERSION = /
        && $data =~ /Manage Hades II mods on a Mac/;
}

sub app_file_version {
    my ($path) = @_;
    my $data = read_private_file($path);
    die phrase('app_file_version.cannot_read_the_app_version_from_path', path => $path) . "\n" unless defined $data;
    return $1 if $data =~ /\bour \$APP_VERSION = '([^']+)'/;
    return $1 if $data =~ /\bour \$APP_VERSION = "([^"]+)"/;
    die phrase('app_file_version.cannot_read_the_app_version_from_path', path => $path) . "\n";
}

sub running_app_path {
    my ($path) = @_;
    $path //= $0;
    my $real = eval { Cwd::realpath($path) };
    return $real if defined $real && length $real;
    return $path;
}

# Whether this copy is the installed copy in ~/.local/bin.
sub is_installed_copy {
    my ($state) = @_;
    my $target = installed_app_path();
    return -f $target && !-l $target && running_app_path($target) eq ($state->{running_path} // running_app_path()) ? 1 : 0;
}

# Removes the installed app and its checked previous copy, as install-h2macmods --remove does. It removes the app file
# only if it is a h2macmods app, and never follows a link. Returns the paths that it removed.
sub remove_installed_app {
    my $target = installed_app_path();
    my @removed;
    if (-l $target) {
        die phrase('remove_installed_app.the_install_path_is_a_link', path => $target) . "\n";
    }
    if (-e $target) {
        die phrase('remove_installed_app.the_file_at_path_is_not_h2macmods', path => $target) . "\n" unless is_h2macmods_app_file($target);
        unlink $target or die phrase('remove_h2macmods.cannot_remove_path_error', path => $target, error => $!) . "\n";
        push @removed, $target;
    }
    for my $extra ("$target.previous", "$target.previous.json") {
        next unless -f $extra && !-l $extra;
        unlink $extra or die phrase('remove_h2macmods.cannot_remove_path_error', path => $extra, error => $!) . "\n";
        push @removed, $extra;
    }
    return \@removed;
}

# Check mode: no mods, settings, or game changes. Returns 0 on success.
sub run_self_check {
    my ($path) = @_;
    $path //= $0;
    die phrase('run_self_check.this_file_is_not_a_h2macmods_app') . "\n" unless is_h2macmods_app_file($path);
    my $version = eval { app_file_version($path) };
    die phrase('run_self_check.cannot_read_this_app_version_for_a') . "\n" if $@ || !defined $version;
    die phrase('run_self_check.this_app_version_is_not_correct') . "\n" unless parse_version($version) || $version =~ /-dev\z/;
    return 0;
}

# ---- App updates: no terminal code here ----

# The only copy that can update itself (APP-11).
sub installed_app_path { return "$ENV{HOME}/.local/bin/h2macmods" }

# The version that the user restored past with the installer. The app does not offer it again (APP-10).
sub skipped_app_version {
    my ($data_root) = @_;
    my $path = "$data_root/skipped-version.txt";
    return undef if -l $path || !-f $path || -s _ > 100;
    open my $file, '<', $path or return undef;
    my $line = <$file>;
    close $file;
    return undef unless defined $line;
    $line =~ s/\s+\z//;
    return parse_version($line) ? $line : undef;
}

# The newest final release that is newer than $current, or undef. A copy from the repository is never offered one.
# A bad release and a skipped version are not offered.
sub app_update_release {
    my ($data, $current, $skipped) = @_;
    return undef unless ref $data eq 'HASH' && release_type($current) ne '';
    my $best;
    for my $release (@{ $data->{releases} || [] }) {
        next unless ref $release eq 'HASH' && ($release->{type} // '') eq 'final' && !exists $release->{bad};
        next if defined $skipped && $release->{version} eq $skipped;
        next unless compare_versions($release->{version}, $current) > 0;
        $best = $release if !$best || compare_versions($release->{version}, $best->{version}) > 0;
    }
    return $best;
}

# Copies a file to a new file next to the target, then checks the copy. Returns the new path.
sub copy_app_file {
    my ($from, $to, $sha256) = @_;
    open my $in, '<:raw', $from or die phrase('shared.cannot_read_path_error', path => $from, error => $!) . "\n";
    my $data = do { local $/; <$in> } // '';
    close $in;
    sysopen my $out, $to, Fcntl::O_WRONLY() | Fcntl::O_CREAT() | Fcntl::O_EXCL() | Fcntl::O_NOFOLLOW(), 0755
        or die phrase('shared.cannot_save_path_error', path => $to, error => $!) . "\n";
    my $ok = print {$out} $data;
    $ok = close($out) && $ok;
    if (!$ok || Digest::SHA::sha256_hex($data) ne $sha256 || hash_file($to, length $data) ne $sha256) {
        my $error = $!;
        # The app made this file with O_EXCL, so it can remove it.
        unlink $to;
        die phrase('shared.cannot_save_path_error', path => $to, error => $error || '?') . "\n";
    }
    chmod 0755, $to;
    return $to;
}

# Saves the installed app as the checked previous version, in the format that the installer reads (APP-09).
sub keep_previous_app {
    my ($target) = @_;
    my $version = app_file_version($target);
    my $sha256 = hash_file($target, -s $target);
    my $previous = "$target.previous";
    my $tmp = copy_app_file($target, "$previous.new-$$", $sha256);
    rename $tmp, $previous or do { my $error = $!; unlink $tmp; die phrase('shared.cannot_save_path_error', path => $previous, error => $error) . "\n" };
    my $json = qq({\n   "app_format" : 1,\n   "change_format" : 1,\n   "kind" : "h2macmods-previous",\n   "mods_format" : 1,\n)
        . qq(   "sha256" : "$sha256",\n   "version" : "$version"\n}\n);
    my $meta = "$previous.json";
    sysopen my $out, "$meta.new-$$", Fcntl::O_WRONLY() | Fcntl::O_CREAT() | Fcntl::O_EXCL() | Fcntl::O_NOFOLLOW(), 0644
        or die phrase('shared.cannot_save_path_error', path => $meta, error => $!) . "\n";
    my $ok = print {$out} $json;
    $ok = close($out) && $ok;
    if (!$ok || !rename("$meta.new-$$", $meta)) {
        my $error = $!;
        unlink "$meta.new-$$";
        die phrase('shared.cannot_save_path_error', path => $meta, error => $error) . "\n";
    }
    return $previous;
}

# Starts a new app file in its check mode, which cannot change mods, settings, or game files. Dies if it fails.
sub self_check_app_file {
    my ($path, $version) = @_;
    my $pid = open my $check, '-|' // die phrase('self_check_app_file.the_new_app_did_not_pass_its') . "\n";
    if (!$pid) {
        open STDERR, '>', '/dev/null';
        no warnings 'exec';
        exec { $COMMANDS{perl} } $COMMANDS{perl}, $path, '--self-check';
        POSIX::_exit(127);
    }
    my $out = do { local $/; <$check> } // '';
    close $check;
    die phrase('self_check_app_file.the_new_app_did_not_pass_its') . "\n" unless $? == 0 && $out eq "h2macmods $version self-check ok\n";
    return 1;
}

# Downloads the release, checks it, saves the installed app as the previous version, and then puts the new app in
# its place in one step (APP-07, APP-08, APP-09). If a check fails, the installed app does not change.
sub update_app_file {
    my (%args) = @_;
    my ($release, $data_root, $target, $report) = @args{qw(release data_root target report)};
    die phrase('update_app_file.the_app_at_path_is_not_a', path => $target) . "\n" unless is_h2macmods_app_file($target);
    my $version = $release->{version};
    my $folder = new_download_folder($data_root);
    my $ok = eval {
        my $file = fetch_file($release->{url}, "$folder/h2macmods",
            what => phrase('update_app_file.h2macmods_version', version => $version),
            max => $release->{size}, size => $release->{size}, seconds => 300, report => $report);
        my $bad = sub { die phrase('update_app_file.the_download_of_h2macmods_version_is_not', version => $version, reason => $_[0]) . "\n" };
        $bad->(phrase('update_app_file.its_size_is_wrong')) unless -s $file == $release->{size};
        $bad->(phrase('update_app_file.its_checksum_is_wrong')) unless hash_file($file, $release->{size}) eq $release->{sha256};
        $bad->(phrase('update_app_file.it_is_not_a_h2macmods_app')) unless is_h2macmods_app_file($file);
        $bad->(phrase('update_app_file.its_version_is_wrong')) unless app_file_version($file) eq $version;
        self_check_app_file($file, $version);
        keep_previous_app($target);
        my $new = copy_app_file($file, "$target.new-$$", $release->{sha256});
        rename $new, $target or do { my $error = $!; unlink $new; die phrase('shared.cannot_save_path_error', path => $target, error => $error) . "\n" };
        1;
    };
    my $error = $@;
    remove_download_folder($data_root, $folder);
    die $error unless $ok;
    return $version;
}

