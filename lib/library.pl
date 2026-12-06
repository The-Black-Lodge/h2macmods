# ---- Change the game library files: no terminal code here ----

# Checks the game's location and version again, and that Steam and the game aren't using it. Call this right before
# and after each change. It returns the game's data now, and dies if it's different or isn't ready. It can't lock
# Steam, which could still start an update after the check.
sub check_game_ready {
    my ($game) = @_;
    my $now = read_game($game->{library}) or die phrase('shared.hades_ii_is_not_in_its_steam') . "\n";
    for my $key (qw(app depot manifest id)) {
        die phrase('shared.the_location_or_version_of_hades_ii') . "\n" if $now->{$key} ne $game->{$key};
    }
    my $problem = game_busy($now);
    die "$problem\n" if $problem;
    stop_if_game_open();
    return $now;
}

# Folder for saved original libraries, one subfolder per depot and manifest.
sub library_originals_folder {
    my ($data_root, $depot, $manifest) = @_;
    die phrase('library_originals_folder.the_original_library_folder_needs_the_game') . "\n"
        unless is_text($depot) && is_text($manifest);
    private_folder($data_root);
    private_folder("$data_root/library-originals");
    my $path = "$data_root/library-originals/$depot-$manifest";
    private_folder($path);
    return $path;
}

# Copies a library file to a new path and checks the copy. Does not follow links. Never replaces an existing file.
sub copy_library_file {
    my ($from, $to) = @_;
    die phrase('copy_library_file.a_library_copy_already_exists_to', to => $to) . "\n" if defined file_id($to);
    my $hash = hash_library_file($from);
    sysopen my $in, $from, Fcntl::O_RDONLY() | Fcntl::O_NOFOLLOW() | Fcntl::O_NONBLOCK()
        or die phrase('shared.cannot_open_path_error', path => $from, error => $!) . "\n";
    binmode $in;
    sysopen my $out, $to, Fcntl::O_WRONLY() | Fcntl::O_CREAT() | Fcntl::O_EXCL() | Fcntl::O_NOFOLLOW(), 0644
        or die phrase('shared.cannot_make_path_error', path => $to, error => $!) . "\n";
    binmode $out;
    my $written = 0;
    while (1) {
        my $count = sysread $in, my ($chunk), 1024 * 1024;
        next if !defined $count && $!{EINTR};
        die phrase('shared.cannot_read_path_error', path => $from, error => $!) . "\n" unless defined $count;
        last if !$count;
        my $off = 0;
        while ($off < $count) {
            my $n = syswrite $out, $chunk, $count - $off, $off;
            next if !defined $n && $!{EINTR};
            die phrase('copy_library_file.cannot_write_to_error', to => $to, error => $!) . "\n" unless defined $n && $n > 0;
            $off += $n;
        }
        $written += $count;
    }
    close $in;
    close $out or die phrase('copy_library_file.cannot_finish_to_error', to => $to, error => $!) . "\n";
    my $again = hash_library_file($to);
    if ($again->{size} != $hash->{size} || $again->{sha256} ne $hash->{sha256}) {
        unlink $to;
        die phrase('copy_library_file.the_copy_of_the_game_library_is', to => $to) . "\n";
    }
    return $again;
}

# Saves a copy of an original library for this game version. Never replaces an existing saved file.
sub save_library_original {
    my (%args) = @_;
    my ($data_root, $depot, $manifest, $path) = @args{qw(data_root depot manifest path)};
    my $hash = hash_library_file($path);
    my $folder = library_originals_folder($data_root, $depot, $manifest);
    my $dest = "$folder/$hash->{sha256}.dylib";
    if (defined file_id($dest)) {
        my $have = hash_library_file($dest);
        die phrase('save_library_original.a_different_original_is_already_saved_for') . "\n"
            unless $have->{sha256} eq $hash->{sha256} && $have->{size} eq $hash->{size};
        return $dest;
    }
    copy_library_file($path, $dest);
    return $dest;
}

# Quarantine xattr value, or '' if none, or undef if it cannot be read. Never removes quarantine.
sub library_quarantine {
    my ($path) = @_;
    my $pid = open my $xattr, '-|';
    return unless defined $pid;
    if (!$pid) {
        open STDERR, '>', '/dev/null';
        exec $COMMANDS{xattr}, '-p', 'com.apple.quarantine', $path or POSIX::_exit(127);
    }
    local $/;
    my $value = <$xattr>;
    close $xattr;
    my $code = $? >> 8;
    return '' if $code == 1;    # attribute missing
    return unless $code == 0 && defined $value;
    chomp $value;
    return $value;
}

# codesign --verify result: ok, failed, or missing.
sub library_signature_status {
    my ($path) = @_;
    my $pid = open my $codesign, '-|';
    return 'missing' unless defined $pid;
    if (!$pid) {
        open STDERR, '>', '/dev/null';
        exec $COMMANDS{codesign}, '--verify', '--verbose=2', $path or POSIX::_exit(127);
    }
    local $/;
    <$codesign>;
    close $codesign;
    my $code = $? >> 8;
    return 'ok' if $code == 0;
    return 'failed';
}

# Post-change checks for both library files (LOAD-12). Dies if a check fails.
sub verify_library_change {
    my (%args) = @_;
    my ($app, $library, $depot, $manifest, $tested, $expect_state) = @args{qw(
        app library depot manifest tested expect_state
    )};
    my $ready = read_game($library) or die phrase('shared.hades_ii_is_not_in_its_steam') . "\n";
    die phrase('shared.the_location_or_version_of_hades_ii') . "\n"
        unless $ready->{app} eq $app && "$ready->{depot}" eq "$depot" && "$ready->{manifest}" eq "$manifest";
    if (my $why = game_busy($ready)) { die "$why\n" }
    stop_if_game_open();
    my $active = game_file_path($app, $LIBRARY_REL);
    my $orig   = game_file_path($app, $LIBRARY_ORIG_REL);
    for my $path ($active, grep { -e $_ || -l $_ } $orig) {
        die phrase('shared.the_game_library_is_a_link_path', path => $path) . "\n" if -l $path;
        die phrase('shared.the_game_library_is_not_a_file', path => $path) . "\n" unless -f $path;
        my $sig = library_signature_status($path);
        die phrase('verify_library_change.the_signature_of_the_game_library_is', path => $path) . "\n" if $sig eq 'failed';
        die phrase('verify_library_change.the_app_cannot_check_the_signature_of', path => $path) . "\n" if $sig eq 'missing';
        # Quarantine is reported, never removed.
        library_quarantine($path);
    }
    my $libs = examine_game_libraries(
        app => $app, library => $library, depot => $depot, manifest => $manifest,
        tested => $tested, local_dylib_sha256 => $args{local_dylib_sha256},
    );
    die clean($libs->{reason} || phrase('verify_library_change.the_game_libraries_are_not_in_the')) . "\n"
        unless ($libs->{state} || '') eq $expect_state;
    return $libs;
}

# Builds a plan to change only the two approved library files. %args:
#   action => install, reinstall, or remove. Reinstall puts a new copy over Hell2Pomegranate, or installs it.
#   game, data_root, tested, new_dylib (path to a checked Hell2Pomegranate file)
#   local_dylib_sha256 => optional
# Returns a plan for run_change, plus where => the lock/staging where-hash.
# Does not change any file except copies into a new staging folder and LOAD-04 saves.
sub plan_library_change {
    my (%args) = @_;
    my ($action, $game, $data_root, $tested, $new_dylib)
        = @args{qw(action game data_root tested new_dylib)};
    die phrase('plan_library_change.the_library_change_action_is_not_known') . "\n" unless ($action || '') =~ /\A(?:install|reinstall|remove)\z/;
    die phrase('plan_library_change.the_library_change_needs_the_game_location') . "\n" unless $game && $data_root;
    my ($app, $library, $depot, $manifest) = @$game{qw(app library depot manifest)};
    check_game_ready($game);

    my $library_root = File::Basename::dirname(game_file_path($app, $LIBRARY_REL));
    die phrase('plan_library_change.the_frameworks_folder_is_missing') . "\n" unless -d $library_root && !-l $library_root;
    my $where = {
        data_root => $data_root, root => $library_root, library_root => $library_root,
        wait => $args{wait},
    };
    my $exam = examine_game_libraries(
        app => $app, library => $library, depot => $depot, manifest => $manifest,
        tested => $tested, local_dylib_sha256 => $args{local_dylib_sha256},
    );
    die clean($exam->{reason} || phrase('plan_library_change.the_app_cannot_change_these_game_libraries')) . "\n"
        unless $exam->{can_change};

    my $active = game_file_path($app, $LIBRARY_REL);
    my $orig   = game_file_path($app, $LIBRARY_ORIG_REL);
    # A preview checks everything and returns plain data. It makes no folder and copies no file.
    my $preview = $args{preview};
    my $staging = $preview ? undef : new_staging($where);
    my (@moves, $space, $expect_state, $describe);

    $action = 'install' if $action eq 'reinstall' && ($exam->{state} || '') eq 'not_installed';
    if ($action eq 'install') {
        die phrase('shared.h2macos_is_already_installed') . "\n" unless ($exam->{state} || '') eq 'not_installed';
        die phrase('plan_library_change.the_new_h2macos_library_is_missing') . "\n" unless defined $new_dylib && -f $new_dylib && !-l $new_dylib;
        my $new_hash = hash_library_file($new_dylib);
        my $known = known_dylib_versions($tested, $args{local_dylib_sha256});
        die phrase('plan_library_change.the_new_file_is_not_a_known') . "\n" unless $known->{ $new_hash->{sha256} };
        if (!$preview) {
            save_library_original(data_root => $data_root, depot => $depot, manifest => $manifest, path => $active);
            my $staged_new = "$staging/new.dylib";
            my $staged_prev = "$staging/previous.dylib";
            copy_library_file($new_dylib, $staged_new);
            copy_library_file($active, $staged_prev);
            # The renamed original must be a copy of the active library. If an older .orig.dylib is there, the app
            # saves it first, and the change can put it back.
            my $staged_orig = "$staging/orig.dylib";
            copy_library_file($active, $staged_orig);
            if (($exam->{orig}{kind} || '') eq 'missing') {
                push @moves, [$staged_orig, $orig, hash_files({ item => $staged_orig })];
            }
            else {
                save_library_original(data_root => $data_root, depot => $depot, manifest => $manifest, path => $orig);
                my $staged_old = "$staging/previous-orig.dylib";
                copy_library_file($orig, $staged_old);
                push @moves, {
                    type => 'replace', from => $staged_orig, to => $orig,
                    previous => file_id($orig), previous_path => $staged_old,
                    files => hash_files({ item => $staged_old }),
                };
            }
            push @moves, {
                type => 'replace', from => $staged_new, to => $active,
                previous => file_id($active), previous_path => $staged_prev,
                files => hash_files({ item => $staged_prev }),
            };
            $space = (-s $staged_new) + (-s $staged_prev) + (-s $staged_orig) + 1024;
        }
        $expect_state = 'installed';
        $describe = phrase('plan_library_change.install_hell2pomegranate');
    }
    elsif ($action eq 'reinstall') {
        die clean($exam->{reason}) . "\n" unless ($exam->{state} || '') eq 'installed';
        die phrase('plan_library_change.the_new_h2macos_library_is_missing') . "\n" unless defined $new_dylib && -f $new_dylib && !-l $new_dylib;
        my $new_hash = hash_library_file($new_dylib);
        my $known = known_dylib_versions($tested, $args{local_dylib_sha256});
        die phrase('plan_library_change.the_new_file_is_not_a_known') . "\n" unless $known->{ $new_hash->{sha256} };
        if (!$preview) {
            my $staged_new = "$staging/new.dylib";
            my $staged_prev = "$staging/previous.dylib";
            copy_library_file($new_dylib, $staged_new);
            copy_library_file($active, $staged_prev);
            push @moves, {
                type => 'replace', from => $staged_new, to => $active,
                previous => file_id($active), previous_path => $staged_prev,
                files => hash_files({ item => $staged_prev }),
            };
            $space = (-s $staged_new) + (-s $staged_prev) + 1024;
        }
        $expect_state = 'installed';
        $describe = phrase('plan_library_change.reinstall_hell2pomegranate');
    }
    else {
        # Puts the renamed original back as the active library. The app saves a copy of it first.
        die clean($exam->{reason}) . "\n" unless ($exam->{state} || '') eq 'installed';
        if (!$preview) {
            save_library_original(data_root => $data_root, depot => $depot, manifest => $manifest, path => $orig);
            my $staged_new = "$staging/restore.dylib";
            my $staged_prev = "$staging/previous.dylib";
            copy_library_file($orig, $staged_new);
            copy_library_file($active, $staged_prev);
            push @moves, {
                type => 'replace', from => $staged_new, to => $active,
                previous => file_id($active), previous_path => $staged_prev,
                files => hash_files({ item => $staged_prev }),
            };
            push @moves, [$orig, "$staging/old-orig.dylib", hash_files({ item => $orig })];
            $space = (-s $staged_new) + (-s $staged_prev) + 1024;
        }
        $expect_state = 'not_installed';
        $describe = phrase('plan_library_change.remove_hell2pomegranate');
    }

    my $pinned = {
        depot => "$depot", manifest => "$manifest", app => $app, library => $library,
        active_sha256 => hash_library_file($active)->{sha256},
    };
    return {
        action => $action, text => $describe, expect_state => $expect_state,
        active_sha256 => $pinned->{active_sha256}, state => $exam->{state},
    } if $preview;
    return {
        where   => $where,
        staging => $staging,
        moves   => \@moves,
        records => {},
        space   => $space,
        text    => $describe,
        check   => sub {
            check_game_ready($game);
            my $now = examine_game_libraries(
                app => $app, library => $library, depot => $depot, manifest => $manifest,
                tested => $tested, local_dylib_sha256 => $args{local_dylib_sha256},
            );
            die phrase('plan_library_change.the_game_libraries_changed_make_a_new') . "\n"
                unless ($now->{active}{sha256} || '') eq $pinned->{active_sha256};
            my $again = read_game($library);
            die phrase('shared.steam_updated_the_game_or_the_version') . "\n"
                unless $again && $again->{app} eq $app && "$again->{depot}" eq $pinned->{depot}
                && "$again->{manifest}" eq $pinned->{manifest};
        },
        verify => sub {
            my $libs = verify_library_change(
                app => $app, library => $library, depot => $depot, manifest => $manifest,
                tested => $tested, expect_state => $expect_state,
                local_dylib_sha256 => $args{local_dylib_sha256},
            );
            return $libs;
        },
        expect_state => $expect_state,
        exam => $exam,
    };
}

