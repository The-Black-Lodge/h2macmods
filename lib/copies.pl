# ---- Saved copies of changed and added mod files: no terminal code here ----

# Keep-file rules. A rule can keep a file in place on update only after a real test. Each rule is:
#   mod          => Namespace-Name
#   from_version => the installed version
#   to_version   => the new version, or empty for any
#   files        => relative paths such as plugins_data/cache.dat
# Production has no rules. Tests can set this list. Do not add a rule for a real mod here.
our @KEEP_FILE_RULES = ();

# The private folder for saved copies. h2macos does not load files from here.
sub copies_root {
    my ($data_root) = @_;
    return private_folder("$data_root/mod-copies");
}

# Paths that a keep-file rule leaves in place for this update. $new_files is the new package's hash_files result,
# or undef when there is no new package yet. A path that conflicts with the new package is never kept.
sub keep_files_for_update {
    my ($mod, $from_version, $to_version, $new_files) = @_;
    my %keep;
    for my $rule (@KEEP_FILE_RULES) {
        next unless ref $rule eq 'HASH' && ($rule->{mod} || '') eq $mod
            && ($rule->{from_version} || '') eq ($from_version || '')
            && (!length($rule->{to_version} || '') || ($rule->{to_version} || '') eq ($to_version || ''));
        for my $name (@{ $rule->{files} || [] }) {
            next unless is_text($name) && $name !~ m{(?:\A|/)\.\.?(?:/|\z)} && $name !~ m{\Aconfig/};
            next if $new_files && $new_files->{$name};
            $keep{$name} = 1;
        }
    }
    return [sort keys %keep];
}

# Plans what to save, keep, replace, and remove for an update or a removal. %args:
#   action       => update or remove
#   comparison   => from compare_files
#   mod          => Namespace-Name
#   version      => the installed version label for the copy
#   to_version   => the new version for an update, or empty
#   new_files    => the new package's files for an update, or undef
# Returns a hash of save, keep, replace, remove (name lists), bytes, warnings, and needs_data_warning.
sub plan_mod_copies {
    my (%args) = @_;
    my $action = $args{action} || '';
    die phrase('plan_mod_copies.the_copy_plan_is_not_for_an') . "\n" unless $action =~ /^(?:update|remove)$/;
    my $comparison = $args{comparison} || die phrase('plan_mod_copies.the_copy_plan_needs_a_file_comparison') . "\n";
    my $files      = $comparison->{files} || {};
    my $packaged   = $comparison->{packaged};
    my @keep       = $action eq 'update'
        ? @{ keep_files_for_update($args{mod}, $args{version}, $args{to_version}, $args{new_files}) }
        : ();
    my %keep = map { $_ => 1 } @keep;

    my (@save, @replace, @remove);
    if ($action eq 'update' && !$packaged) {
        # Existing mods: every current non-setting file is unidentified. Save a full copy.
        @save = grep { !m{\Aconfig/} && !$keep{$_} } sort keys %$files;
    }
    else {
        for my $name (@{ $comparison->{changed} || [] }) {
            push @save, $name unless $keep{$name} || $name =~ m{\Aconfig/};
        }
        for my $name (@{ $comparison->{unknown} || [] }) {
            next if $keep{$name} || $name =~ m{\Aconfig/};
            push @save, $name unless grep { $_ eq $name } @save;
        }
        if ($action eq 'update') {
            my $new = $args{new_files} || {};
            for my $name (@{ $comparison->{unchanged} || [] }) {
                next if $name =~ m{\Aconfig/};
                if ($new->{$name}) { push @replace, $name }
                else               { push @remove, $name }
            }
            for my $name (@{ $comparison->{missing} || [] }) {
                # Already gone from the install; nothing to remove.
            }
        }
        else {
            push @remove, grep { !m{\Aconfig/} } @{ $comparison->{unchanged} || [] };
        }
    }

    my %seen;
    @save = grep { !$seen{$_}++ } @save;
    my $bytes = 0;
    for my $name (@save) {
        my $info = $files->{$name} || next;
        $bytes += $info->{size} || 0;
    }

    my @warnings;
    my $needs_data_warning = 0;
    if (@save || @keep) {
        push @warnings, phrase('plan_mod_copies.the_new_version_may_not_use_these');
        push @warnings, phrase('plan_mod_copies.a_mod_may_need_to_create_its');
        $needs_data_warning = 1;
    }
    if ($action eq 'update' && @{ $comparison->{unknown} || [] } && !@keep) {
        push @warnings, phrase('plan_mod_copies.this_update_can_affect_mod_data_there');
        $needs_data_warning = 1;
    }

    return {
        action             => $action,
        mod                => $args{mod},
        version            => $args{version} || '',
        to_version         => $args{to_version} || '',
        save               => \@save,
        keep               => \@keep,
        replace            => \@replace,
        remove             => \@remove,
        bytes              => $bytes,
        warnings           => \@warnings,
        needs_data_warning => $needs_data_warning,
        packaged           => $packaged ? 1 : 0,
    };
}

# Makes a checked saved copy of the listed files. $paths maps plugins/plugins_data => folder, as mod_paths does.
# $files is from hash_files for those folders. Returns the copy's info hash. An empty save list makes no folder.
sub save_mod_copy {
    my ($data_root, $plan, $paths, $files) = @_;
    my $mod = $plan->{mod} || die phrase('save_mod_copy.the_saved_copy_needs_a_mod_name') . "\n";
    die phrase('shared.the_mod_name_is_not_safe') . "\n" unless $mod =~ /\A[A-Za-z0-9_]+-[A-Za-z0-9_]+\z/;
    my @names = @{ $plan->{save} || [] };
    return { path => undef, mod => $mod, version => $plan->{version} || '', bytes => 0, files => {} } if !@names;

    my $version = $plan->{version};
    $version = 'unknown' unless defined $version && length $version && $version =~ /\A[A-Za-z0-9._+-]+\z/;
    copies_root($data_root);
    private_folder("$data_root/mod-copies/$mod");
    private_folder("$data_root/mod-copies/$mod/$version");
    my ($sec, $min, $hour, $day, $month, $year) = gmtime(Time::HiRes::time());
    my $stamp = sprintf '%04d-%02d-%02d-%02d%02d%02d', $year + 1900, $month + 1, $day, $hour, $min, $sec;
    my $base  = "$data_root/mod-copies/$mod/$version";
    my $path  = "$base/$stamp";
    my $n     = 0;
    while (-e $path || -l $path) {
        $n++;
        $path = sprintf '%s/%s-%d', $base, $stamp, $n;
        die phrase('save_mod_copy.the_app_cannot_make_a_unique_folder') . "\n" if $n > 999;
    }
    mkdir $path, 0700 or die phrase('shared.cannot_make_path_error', path => $path, error => $!) . "\n";
    my $ok = eval {
        my %saved;
        for my $name (@names) {
            my $info = $files->{$name} || die phrase('save_mod_copy.the_plan_includes_a_file_that_is', name => $name) . "\n";
            die phrase('save_mod_copy.the_app_cannot_save_a_special_file', name => $name) . "\n" unless defined $info->{sha256} || defined $info->{link};
            my ($part, $rest) = split m{/}, $name, 2;
            die phrase('save_mod_copy.the_file_is_not_in_a_mod', name => $name) . "\n" unless $part && defined $rest && $paths->{$part};
            my $source = "$paths->{$part}/$rest";
            my $dest   = make_parents($path, $name);
            if (defined $info->{link}) {
                my $target = readlink $source;
                die phrase('shared.cannot_read_path_error', path => $source, error => $!) . "\n" unless defined $target && $target eq $info->{link};
                symlink $target, $dest or die phrase('shared.cannot_save_path_error', path => $dest, error => $!) . "\n";
                $saved{$name} = { link => $target };
            }
            else {
                sysopen my $in, $source, Fcntl::O_RDONLY() | Fcntl::O_NOFOLLOW() | Fcntl::O_NONBLOCK()
                    or die phrase('shared.cannot_open_path_error', path => $source, error => $!) . "\n";
                binmode $in;
                sysopen my $out, $dest, Fcntl::O_WRONLY() | Fcntl::O_CREAT() | Fcntl::O_EXCL() | Fcntl::O_NOFOLLOW(), 0600
                    or die phrase('shared.cannot_save_path_error', path => $dest, error => $!) . "\n";
                binmode $out;
                my $sha = Digest::SHA->new(256);
                while (1) {
                    my $count = sysread $in, my ($chunk), 1024 * 1024;
                    next if !defined $count && $!{EINTR};
                    die phrase('shared.cannot_read_path_error', path => $source, error => $!) . "\n" unless defined $count;
                    last if !$count;
                    $sha->add($chunk);
                    write_all($out, $chunk);
                }
                close $out or die phrase('shared.cannot_save_path_error', path => $dest, error => $!) . "\n";
                close $in;
                my $digest = $sha->hexdigest;
                die phrase('save_mod_copy.the_saved_copy_of_name_is_not', name => $name) . "\n"
                    unless $digest eq $info->{sha256} && -s $dest == ($info->{size} || 0);
                $saved{$name} = { size => $info->{size} + 0, sha256 => $digest };
            }
        }
        my $record = {
            kind => 'mod-copy', format => 1, mod => $mod, version => $version,
            to_version => $plan->{to_version} || '', action => $plan->{action},
            created => time, files => \%saved,
        };
        replace_private_file("$path/copy.json", JSON::PP->new->utf8->canonical->pretty->encode($record));
        my $checked = read_mod_copy($path);
        die phrase('save_mod_copy.the_saved_copy_is_not_correct') . "\n" unless $checked && $checked->{path} eq $path;
        1;
    };
    if (!$ok) {
        my $error = $@;
        eval { remove_folder("$data_root/mod-copies/$mod/$version", $path) };
        die $error;
    }
    return read_mod_copy($path);
}

# Reads one saved copy. Returns undef if the folder is missing. Dies if the copy is damaged.
sub read_mod_copy {
    my ($path) = @_;
    return unless defined $path && length $path;
    my @info = lstat $path or do {
        return if $!{ENOENT};
        die phrase('shared.cannot_read_path_error', path => $path, error => $!) . "\n";
    };
    die phrase('read_mod_copy.the_saved_copy_is_not_a_folder', path => $path) . "\n" unless -d _;
    my $bytes = read_private_file("$path/copy.json");
    die phrase('read_mod_copy.the_saved_copy_has_no_record_path', path => $path) . "\n" unless defined $bytes;
    my $record = eval { JSON::PP->new->utf8->decode($bytes) };
    die phrase('read_mod_copy.the_saved_copy_is_damaged_path', path => $path) . "\n"
        unless ref $record eq 'HASH' && ($record->{kind} || '') eq 'mod-copy' && ($record->{format} || 0) == 1
        && is_text($record->{mod}) && ref $record->{files} eq 'HASH';
    my $size = 0;
    for my $name (sort keys %{ $record->{files} }) {
        my $want = $record->{files}{$name};
        my $file = "$path/$name";
        if (defined $want->{link}) {
            my @st = lstat $file or die phrase('read_mod_copy.the_saved_copy_is_missing_name', name => $name) . "\n";
            die phrase('read_mod_copy.the_saved_copy_of_name_changed', name => $name) . "\n" unless -l _ && readlink($file) eq $want->{link};
        }
        else {
            my $now = hash_file($file, $want->{size} || 0);
            die phrase('read_mod_copy.the_saved_copy_of_name_changed', name => $name) . "\n" unless $now eq ($want->{sha256} || '');
            $size += $want->{size} || 0;
        }
    }
    return {
        path => $path, mod => $record->{mod}, version => $record->{version} || '',
        to_version => $record->{to_version} || '', action => $record->{action} || '',
        created => $record->{created} || 0, files => $record->{files}, bytes => $size,
    };
}


