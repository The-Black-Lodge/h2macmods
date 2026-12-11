# ---- Safe changes: no terminal code here ----

# Every change to installed mods uses run_change, so either all of it happens or none of it does. A change only
# moves files and folders, with rename, on one disk. It never replaces anything. Old files go to the staging
# folder, and new files come from it.
#
# The "change" record has everything needed to undo a change, and is saved before the first step and before each
# one after that. Its state is:
#   none     => there's no change
#   working  => the steps aren't all done, or aren't checked. Undo them.
#   undoing  => keep undoing the steps
#   stuck    => it isn't safe to continue. Every copy is kept, and nothing else can change until it's fixed.
#   complete => everything is done. Only deleting old files is left.
#   undone   => everything is back. Only deleting new files is left.
#
# Each item is recognized by its file ID, which stays the same when it's renamed. So the files themselves show
# which steps were done, even if the record is one step behind.

# Makes sure only one copy of the app changes mods at a time. Keep the result until the change ends. The lock ends
# by itself if the app stops. Saving the mod records uses it for a moment, so $wait is how many seconds to keep
# trying. Only wait in a task.
sub lock_changes {
    my ($data_root, $wait) = @_;
    private_folder($data_root);
    my $path = "$data_root/change.lock";
    sysopen my $lock, $path, Fcntl::O_RDWR() | Fcntl::O_CREAT() | Fcntl::O_NOFOLLOW() | Fcntl::O_NONBLOCK(), 0600
        or die phrase('shared.cannot_open_path_error', path => $path, error => $!) . "\n";
    die phrase('lock_changes.cannot_use_path_it_is_not_a', path => $path) . "\n" unless -f $lock;
    my $end = Time::HiRes::time() + ($wait || 0);
    until (flock $lock, Fcntl::LOCK_EX() | Fcntl::LOCK_NB()) {
        die phrase('lock_changes.cannot_lock_path_error', path => $path, error => $!) . "\n" unless $!{EWOULDBLOCK} || $!{EINTR};
        die phrase('lock_changes.a_different_copy_of_h2macmods_is_changing') . "\n"
            if Time::HiRes::time() >= $end;
        Time::HiRes::sleep(0.05);
    }
    return $lock;
}

# Returns the saved change, or undef if there isn't one. It dies if it can't tell, so nothing else changes.
sub open_change {
    my ($data_root) = @_;
    my $loaded = load_record($data_root, 'change', $CHANGE_FORMAT);
    return if $loaded->{status} eq 'missing';
    my $change = $loaded->{data};
    die phrase('open_change.the_app_cannot_tell_if_an_earlier') . "\n"
        unless $loaded->{status} =~ /^(?:ok|backup)$/ && ref $change eq 'HASH'
        && ($change->{state} || '') =~ /^(?:none|working|undoing|stuck|complete|undone)$/;
    return if $change->{state} eq 'none';
    die phrase('open_change.the_app_cannot_read_the_steps_of') . "\n"
        unless ref $change->{steps} eq 'ARRAY' && ref $change->{records} eq 'HASH' && is_text($change->{staging});
    return $change;
}

sub save_change {
    my ($data_root, $change) = @_;
    return save_record($data_root, 'change', $CHANGE_FORMAT, $change);
}

# Makes a set of changes. $where has data_root, root, and wait (see lock_changes). %plan has:
#   staging => a new folder for this change, inside staging_folder's folder. New files are already in it.
#   moves   => [from, to, files] for each file or folder, in order. Each is inside the mod folder or staging. If one
#              ends up in staging, it's only deleted if it matches files, from hash_files({ item => from }). If
#              there isn't any, it's kept.
#   records => the new record for each mod that changes
#   space   => the most bytes it could still need on that disk
#   check   => dies if the files or mods don't match the approved plan
#   verify  => after the moves, dies unless the new files and statuses are right
# Returns a hash of:
#   status  => complete, undone or unfinished. If it's unfinished, use recover_change before any other change.
#   message => what went wrong, if anything
#   kept    => files that were kept in staging because they changed or couldn't be checked
# It dies if it never started, and then nothing has changed.
sub run_change {
    my ($where, %plan) = @_;
    my $data_root = $where->{data_root};
    my $lock      = lock_changes($data_root, $where->{wait});
    die phrase('run_change.an_earlier_change_is_not_complete_complete') . "\n" if open_change($data_root);
    stop_if_game_open();
    $plan{check}->() if $plan{check};

    my $records = open_safe_records($data_root);
    my $staging = check_staging($where, $plan{staging});
    my $steps   = plan_steps($where, $staging, $plan{moves});
    check_space($staging, $plan{space} || 0);
    my $change = {
        state => 'working', next => 0, staging => $staging, root => $where->{root}, steps => $steps,
        records => { map { $_ => { old => $records->{$_}, new => $plan{records}{$_} } } keys %{ $plan{records} || {} } },
    };
    # The second time, the backup has this change too. If either fails, nothing has moved.
    my $saved = eval { save_change($data_root, $change) for 1, 2; 1 };
    if (!$saved) {
        my $error = $@;
        eval { save_change($data_root, { state => 'none' }) };
        die $error;
    }

    my $done = eval {
        for my $number (0 .. $#$steps) {
            stop_if_game_open();
            save_change($data_root, { %$change, next => $number });
            do_step($steps->[$number]);
        }
        save_change($data_root, { %$change, next => scalar @$steps });
        check_steps($steps, 'to');
        $plan{verify}->() if $plan{verify};
        put_records($data_root, $change, 'new');
        # From here, the change is complete. Saving it again updates the backup before any old files are deleted.
        save_change($data_root, { %$change, state => 'complete' });
        1;
    };
    return undo_change($data_root, $change, $@) if !$done;
    return finish_change($data_root, { %$change, state => 'complete' });
}

# Finishes or undoes a change that was interrupted. Returns the same as run_change, or undef if there isn't one. If
# it's stuck, it only tries again with $retry, after the user has fixed the problem. Every step is still checked.
sub recover_change {
    my ($where, $retry) = @_;
    my $data_root = $where->{data_root};
    my $lock      = lock_changes($data_root, $where->{wait});
    my $change    = open_change($data_root) or return;
    return { status => 'unfinished', message => $change->{problem}, kept => [] } if $change->{state} eq 'stuck' && !$retry;
    my $ready = eval {
        die phrase('recover_change.the_earlier_change_used_a_different_mod', root => $change->{root}) . "\n" if $change->{root} ne $where->{root};
        stop_if_game_open();
        # If only cleanup was left, the staging folder could already be gone.
        check_staging($where, $change->{staging}, $change->{state} =~ /^(?:complete|undone)$/);
        1;
    };
    return { status => 'unfinished', message => $@, kept => [] } if !$ready;
    return finish_change($data_root, $change) if $change->{state} =~ /^(?:complete|undone)$/;
    return undo_change($data_root, $change, phrase('recover_change.the_change_stopped_before_it_was_complete') . "\n");
}

# Puts everything back, in reverse order. It stops if it isn't safe, and keeps every copy.
sub undo_change {
    my ($data_root, $change, $reason) = @_;
    my $steps  = $change->{steps};
    my $result = sub { return { status => 'unfinished', message => "$reason$_[0]", kept => [] } };
    my $undone = eval {
        for my $number (reverse 0 .. $#$steps) {
            stop_if_game_open();
            save_change($data_root, { %$change, state => 'undoing', next => $number });
            undo_step($steps->[$number]);
        }
        check_steps($steps, 'from');
        put_records($data_root, $change, 'old');
        save_change($data_root, { %$change, state => 'undone' });
        1;
    };
    if ($undone) {
        my $finished = finish_change($data_root, { %$change, state => 'undone' });
        $finished->{message} = join '', $reason, $finished->{message};
        return $finished;
    }
    my $error = $@;
    # Something is in the way, or isn't where it should be. Trying again can't fix that.
    if (ref $error eq 'HASH') {
        $error = $error->{stuck};
        eval { save_change($data_root, { %$change, state => 'stuck', problem => "$reason$error" }) for 1, 2; 1 } or $error .= $@;
        return $result->($error);
    }
    $error .= phrase('undo_change.the_mods_might_not_have_loaded_correctly') . "\n" if eval { game_running() };
    return $result->(phrase('undo_change.the_app_cannot_put_the_files_back', error => $error));
}

# Deletes the files that aren't needed after a change is complete or undone. Anything that isn't exactly what's
# expected is kept. If this fails, the mods are still right, and recover_change tries again.
sub finish_change {
    my ($data_root, $change) = @_;
    my ($status, @kept) = ($change->{state});
    my $end = $status eq 'complete' ? 'to' : 'from';
    my $ok  = eval {
        stop_if_game_open();
        # The backup has to show the same state first, or it could try to undo a change after its files are gone.
        save_change($data_root, $change) for 1, 2;
        for my $step (grep { $_->{type} eq 'move' && inside($_->{$end}, $change->{staging}) } @{ $change->{steps} }) {
            push @kept, $step->{$end} if !discard($change->{staging}, $step->{$end}, $step->{files});
        }
        for my $step (grep { $_->{type} eq 'replace' } @{ $change->{steps} }) {
            my $path = $status eq 'complete' ? $step->{previous_path} : $step->{from};
            push @kept, $path if $path && inside($path, $change->{staging})
                && !discard($change->{staging}, $path, $step->{files});
        }
        # Staging can be next to the mods, not only under the private data folder.
        remove_empty_folders(File::Basename::dirname($change->{staging}), $change->{staging});
        save_change($data_root, { state => 'none' });
        1;
    };
    return { status => $status, message => '', kept => \@kept } if $ok;
    return { status => $status, message => phrase('finish_change.the_app_cannot_delete_some_temporary_files', error => $@), kept => \@kept };
}

sub stop_if_game_open {
    die phrase('stop_if_game_open.hades_ii_is_open_close_it_before') . "\n" if game_running();
}

# Opens the mod records, but only if they can be changed.
sub open_safe_records {
    my ($data_root) = @_;
    my $loaded = load_record($data_root, 'mods', $MODS_FORMAT);
    return {} if $loaded->{status} eq 'missing';
    die phrase('open_safe_records.the_app_cannot_use_the_mod_records') . "\n"
        unless $loaded->{status} =~ /^(?:ok|backup)$/ && ref $loaded->{data} eq 'HASH';
    return $loaded->{data};
}

# Saves the old or new records for the mods in this change. Other records stay the same.
sub put_records {
    my ($data_root, $change, $which) = @_;
    my $names = $change->{records};
    return unless %$names;
    my %records = %{ open_safe_records($data_root) };
    for my $name (keys %$names) {
        if ($names->{$name}{$which}) { $records{$name} = $names->{$name}{$which} }
        else                         { delete $records{$name} }
    }
    save_record($data_root, 'mods', $MODS_FORMAT, \%records);
    my $now  = open_safe_records($data_root);
    my $json = JSON::PP->new->canonical;
    die phrase('put_records.the_app_cannot_save_the_mod_records') . "\n" if $json->encode($now) ne $json->encode(\%records);
}

# Private staging top for library changes, on the same disk as Frameworks.
sub library_staging_top {
    my ($data_root, $library_root) = @_;
    private_folder($data_root);
    my $real = Cwd::realpath($library_root);
    my $disk = defined $real ? (stat $real)[0] : undef;
    die phrase('library_staging_top.cannot_open_the_frameworks_folder_library_root', library_root => $library_root) . "\n" unless defined $disk;
    for my $path ("$data_root/library-staging", File::Basename::dirname($real) . '/.h2macmods-lib-staging') {
        my $parent = File::Basename::dirname($path);
        my $parent_disk = (stat $parent)[0];
        next unless defined $parent_disk && $parent_disk == $disk;
        private_folder($path);
        return $path if (stat $path)[0] == $disk;
    }
    die phrase('library_staging_top.the_app_cannot_prepare_library_files_on') . "\n";
}

# Checks that a change's staging folder is private, and one that staging_folder could have made. It can be missing
# only if $can_be_gone is set.
sub check_staging {
    my ($where, $path, $can_be_gone) = @_;
    my $top = $where->{library_root}
        ? library_staging_top($where->{data_root}, $where->{library_root})
        : staging_folder($where->{data_root}, $where->{root});
    die phrase('check_staging.the_staging_folder_is_not_correct') . "\n"
        unless is_text($path) && index($path, "$top/") == 0 && substr($path, length "$top/") =~ /\A[0-9]+-[0-9]+\z/;
    my @info = lstat $path;
    return $path if !@info && $!{ENOENT} && $can_be_gone;
    die phrase('check_staging.the_staging_folder_is_not_there_path', path => $path) . "\n" if !@info;
    die phrase('check_staging.the_staging_folder_is_not_correct') . "\n" unless -d _ && $info[4] == $> && !($info[2] & 077);
    return $path;
}

# Makes a new staging folder for one change.
sub new_staging {
    my ($where) = @_;
    my $top = $where->{library_root}
        ? library_staging_top($where->{data_root}, $where->{library_root})
        : staging_folder($where->{data_root}, $where->{root});
    my $path = sprintf '%s/%d-%d', $top, $$, int(Time::HiRes::time() * 1_000_000);
    mkdir $path, 0700 or die phrase('shared.cannot_make_path_error', path => $path, error => $!) . "\n";
    return $path;
}

sub inside { return index($_[0], "$_[1]/") == 0 }

# A file or folder's ID and type, or undef if there's nothing there. The disk isn't included, because macOS can
# number disks differently after a restart.
sub file_id {
    my ($path) = @_;
    my @info = lstat $path or do {
        return if $!{ENOENT} || $!{ENOTDIR};
        die phrase('shared.cannot_check_path_error', path => $path, error => $!) . "\n";
    };
    return sprintf '%s:%o', $info[1], $info[2] & 0170000;
}

# Allowed tops for a change: the mod/library root, staging, (for libraries) Frameworks, and the profile store.
sub change_tops {
    my ($where, $staging) = @_;
    my @tops = ($where->{root}, $staging);
    push @tops, $where->{library_root} if $where->{library_root} && $where->{library_root} ne $where->{root};
    # A profile switch also moves files to and from the profile store (see Mod profiles).
    push @tops, $where->{profile_root} if $where->{profile_root};
    return @tops;
}

# Turns the moves into steps, with the folders they need, and checks that every one can work. Nothing changes.
# A move is [from, to, files] or a hash: { type => move|replace, from, to, files?, previous?, previous_path? }.
sub plan_steps {
    my ($where, $staging, $moves) = @_;
    my $root = $where->{root};
    my $disk = (stat $root)[0];
    my @tops = change_tops($where, $staging);
    my (@steps, %moved, %filled, %made, %ids);
    die phrase('plan_steps.there_is_nothing_to_change') . "\n" unless $moves && @$moves;

    my $ensure_path = sub {
        my ($path, $is_from) = @_;
        my ($top) = grep { inside($path, $_) } @tops;
        die phrase('plan_steps.a_file_is_not_in_a_safe', path => $path) . "\n" unless defined $top;
        my @parts = split m{/}, substr($path, length "$top/"), -1;
        die phrase('plan_steps.a_file_is_not_in_a_safe', path => $path) . "\n" if grep { $_ eq '' || $_ eq '.' || $_ eq '..' } @parts;
        my $at = $top;
        for my $part (@parts[0 .. $#parts - 1]) {
            $at .= "/$part";
            next if $made{$at};
            if (!lstat $at) {
                die phrase('shared.cannot_check_path_error', path => $at, error => $!) . "\n" unless $!{ENOENT};
                die phrase('plan_steps.this_file_is_not_there_path', path => $path) . "\n" if $is_from;
                push @steps, { type => 'folder', path => $at };
                $made{$at} = 1;
                next;
            }
            die phrase('plan_steps.this_is_not_a_folder_at', at => $at) . "\n" unless -d _;
            die phrase('plan_steps.a_folder_changed_location_in_this_plan', at => $at) . "\n" if $moved{$at};
        }
    };

    for my $move (@$moves) {
        my ($type, $from, $to, $files, $previous, $previous_path) = ('move');
        if (ref $move eq 'HASH') {
            ($type, $from, $to, $files, $previous, $previous_path)
                = @$move{qw(type from to files previous previous_path)};
            $type ||= 'move';
        }
        else {
            ($from, $to, $files) = @$move;
        }
        die phrase('plan_steps.a_change_step_is_not_correct') . "\n" unless ($type eq 'move' || $type eq 'replace') && is_text($from) && is_text($to);
        $ensure_path->($from, 1);
        $ensure_path->($to, 0);
        if ($type eq 'replace') {
            die phrase('plan_steps.a_replace_step_needs_the_previous_file') . "\n"
                unless is_text($previous_path) && is_text($previous);
            $ensure_path->($previous_path, 1);
            my $new_id = file_id($from);
            my $old_id = file_id($to);
            my $copy_id = file_id($previous_path);
            die phrase('plan_steps.this_file_is_not_there_path', path => $from) . "\n" if !defined $new_id || $moved{$from} || $filled{$from};
            die phrase('plan_steps.this_file_is_not_there_path', path => $to) . "\n" if !defined $old_id;
            die phrase('plan_steps.the_previous_copy_is_not_there_previous', previous_path => $previous_path) . "\n" unless defined $copy_id;
            die phrase('plan_steps.the_active_library_changed_before_the_replace') . "\n" if $old_id ne $previous;
            die phrase('plan_steps.this_file_is_in_the_plan_more', from => $from) . "\n" if $ids{$new_id}++;
            (my $parent = $to) =~ s{/[^/]+\z}{};
            $parent =~ s{/[^/]+\z}{} until -e $parent;
            die phrase('plan_steps.these_locations_are_not_on_the_same', from => $from, to => $to) . "\n"
                if (lstat $from)[0] != $disk || (stat $parent)[0] != $disk || (lstat $previous_path)[0] != $disk;
            ($moved{$from}, $filled{$to}) = (1, 1);
            push @steps, {
                type => 'replace', from => $from, to => $to, id => $new_id,
                previous => $previous, previous_path => $previous_path, previous_copy => $copy_id,
                files => $files,
            };
            next;
        }
        my $id = file_id($from);
        die phrase('plan_steps.this_file_is_not_there_path', path => $from) . "\n" if !defined $id || $moved{$from} || $filled{$from};
        die phrase('plan_steps.this_file_is_in_the_plan_more', from => $from) . "\n" if $ids{$id}++;
        die phrase('shared.a_file_is_already_there_and_the', to => $to) . "\n" if $filled{$to} || $made{$to} || (defined file_id($to) && !$moved{$to});
        (my $parent = $to) =~ s{/[^/]+\z}{};
        $parent =~ s{/[^/]+\z}{} until -e $parent;
        die phrase('plan_steps.these_locations_are_not_on_the_same', from => $from, to => $to) . "\n" if (lstat $from)[0] != $disk || (stat $parent)[0] != $disk;
        ($moved{$from}, $filled{$to}) = (1, 1);
        push @steps, { type => 'move', from => $from, to => $to, id => $id, files => $files };
    }
    return \@steps;
}

sub rename_failure {
    my ($from, $err) = @_;
    my $message = phrase('rename_failure.cannot_move_from_err', from => $from, err => $err) . "\n";
    if ($err =~ /(?:Permission denied|Operation not permitted)/i) {
        $message .= phrase('rename_failure.macos_may_have_stopped_the_change_if') . "\n";
    }
    return $message;
}

sub do_step {
    my ($step) = @_;
    if ($step->{type} eq 'folder') {
        mkdir $step->{path}, 0755 or die phrase('shared.cannot_make_path_error', path => $step->{path}, error => $!) . "\n";
        return;
    }
    if ($step->{type} eq 'replace') {
        replace_item(@$step{qw(from to id previous)});
        return;
    }
    move_item(@$step{qw(from to id)});
}

# Moves one item, if it's the right one and nothing is in the way.
sub move_item {
    my ($from, $to, $id) = @_;
    die phrase('shared.this_file_changed_and_the_app_did', from => $from) . "\n" if (file_id($from) || '') ne $id;
    die phrase('shared.a_file_is_already_there_and_the', to => $to) . "\n" if defined file_id($to);
    rename $from, $to or die rename_failure($from, $!);
    die phrase('shared.the_app_cannot_confirm_that_this_file', to => $to) . "\n" if (file_id($to) || '') ne $id;
}

# Replaces the active library in one rename so the game is never without a library file.
sub replace_item {
    my ($from, $to, $new_id, $old_id) = @_;
    die phrase('shared.this_file_changed_and_the_app_did', from => $from) . "\n" if (file_id($from) || '') ne $new_id;
    die phrase('replace_item.the_active_library_changed_and_the_app', to => $to) . "\n" if (file_id($to) || '') ne $old_id;
    rename $from, $to or die rename_failure($from, $!);
    die phrase('shared.the_app_cannot_confirm_that_this_file', to => $to) . "\n" if (file_id($to) || '') ne $new_id;
}

# Undoes one step, if it was done. It dies with { stuck => reason } if that isn't safe.
sub undo_step {
    my ($step) = @_;
    if ($step->{type} eq 'folder') {
        # If there's something in it, keep it.
        rmdir $step->{path} if -d $step->{path} && !-l $step->{path};
        return;
    }
    if ($step->{type} eq 'replace') {
        my ($from, $to, $new_id, $old_id, $previous_path, $copy_id)
            = @$step{qw(from to id previous previous_path previous_copy)};
        my $at_to   = file_id($to);
        my $at_from = file_id($from);
        my $at_prev = file_id($previous_path);
        # Already undone: active has the previous content identity, or the backup copy is still aside unused.
        return if (defined $at_to && $at_to eq $copy_id)
            || ((defined $at_to && $at_to eq $old_id) && (defined $at_prev && $at_prev eq $copy_id)
                && (!defined $at_from || $at_from ne $new_id));
        die { stuck => phrase('undo_step.the_previous_library_copy_is_missing_at', previous_path => $previous_path) . "\n" }
            unless defined $at_prev && $at_prev eq $copy_id;
        die { stuck => phrase('undo_step.something_is_in_the_way_from_the', from => $from) . "\n" }
            if defined $at_from && $at_from ne $new_id;
        if (defined $at_to && $at_to eq $new_id) {
            # Move the new file back to staging, then put the previous active file back.
            if (!defined $at_from) {
                rename $to, $from or die { stuck => rename_failure($to, $!) };
            }
            die { stuck => phrase('undo_step.something_is_in_the_way_of_the', to => $to) . "\n" } if defined file_id($to);
            rename $previous_path, $to or die { stuck => rename_failure($previous_path, $!) };
            die { stuck => phrase('undo_step.the_app_cannot_put_the_previous_library', to => $to) . "\n" }
                if (file_id($to) || '') ne $copy_id;
        }
        return;
    }
    my ($from, $to, $id) = @$step{qw(from to id)};
    my ($at_from, $at_to) = map { my $found = file_id($_); defined $found ? $found eq $id ? 'right' : 'other' : 'none' } $from, $to;
    return if $at_from eq 'right' && $at_to ne 'right';
    die { stuck => phrase('undo_step.something_is_in_the_way_from_the_2', from => $from, to => $to) . "\n" }
        if $at_to eq 'right' && $at_from ne 'none';
    die { stuck => phrase('undo_step.this_file_is_not_at_from_or', from => $from, to => $to) . "\n" } if $at_to ne 'right';
    move_item($to, $from, $id);
}

# Checks that every item is in its place.
sub check_steps {
    my ($steps, $end) = @_;
    for my $step (grep { $_->{type} eq 'move' || $_->{type} eq 'replace' } @$steps) {
        if ($step->{type} eq 'replace') {
            if ($end eq 'to') {
                die phrase('check_steps.this_file_is_not_in_the_correct', to => $step->{to}) . "\n"
                    if (file_id($step->{to}) || '') ne $step->{id};
            }
            else {
                # Never replaced: still the original active id. After undo: the staging copy.
                my $at = file_id($step->{to}) || '';
                die phrase('check_steps.this_file_is_not_in_the_correct', to => $step->{to}) . "\n"
                    unless $at eq $step->{previous} || $at eq $step->{previous_copy};
            }
            next;
        }
        die phrase('check_steps.this_file_is_not_in_the_correct', to => $step->{$end}) . "\n" if (file_id($step->{$end}) || '') ne $step->{id};
    }
}

# Deletes a file or folder in staging if everything in it matches $files. Some can already be gone, if this was
# interrupted before. Returns false if it was kept. $limit is the staging folder that must still contain $path.
sub discard {
    my ($limit, $path, $files) = @_;
    return 1 if !defined file_id($path);
    return 0 if !$files;
    my $now = eval { hash_files({ item => $path }) } or return 0;
    return 0 if grep { !$files->{$_} || !same_file($files->{$_}, $now->{$_}) } keys %$now;
    my @info = lstat $path or return 0;
    if (-d _) {
        remove_folder($limit, $path);
    }
    else {
        my @again = lstat $path or return 0;
        die phrase('shared.the_app_kept_path_because_it_changed', path => $path) . "\n"
            if $again[0] != $info[0] || $again[1] != $info[1] || (-d _ && !-l _);
        die phrase('discard.the_app_did_not_make_this_file', path => $path) . "\n" unless index($path, "$limit/") == 0;
        unlink $path or die phrase('shared.cannot_delete_path_error', path => $path, error => $!) . "\n";
    }
    return 1;
}

# Deletes a folder and the folders in it, but only the empty ones, and only on the same disk under $limit.
sub remove_empty_folders {
    my ($limit, $path) = @_;
    die phrase('shared.the_app_did_not_make_this_folder', path => scalar((defined $path ? $path : ''))) . "\n"
        unless defined $limit && length $limit && defined $path && length $path
        && ($path eq $limit || index($path, "$limit/") == 0);
    my @limit_info = lstat $limit or do {
        return if $path eq $limit && $!{ENOENT};
        die phrase('shared.cannot_check_path_error', path => $limit, error => $!) . "\n";
    };
    die phrase('remove_empty_folders.the_app_kept_limit_because_it_is', limit => $limit) . "\n" unless -d _ && $limit_info[4] == $>;
    my $dev = $limit_info[0];
    remove_empty_folders_on_disk($path, $dev);
}

sub remove_empty_folders_on_disk {
    my ($path, $dev) = @_;
    my @info = lstat $path or do {
        return if $!{ENOENT};
        die phrase('shared.cannot_check_path_error', path => $path, error => $!) . "\n";
    };
    return unless -d _ && $info[0] == $dev;
    my $ino = $info[1];

    opendir my $dir, $path or die phrase('shared.cannot_open_path_error', path => $path, error => $!) . "\n";
    my @names = grep { !/\A\.\.?\z/ } readdir $dir;
    closedir $dir;

    @info = lstat $path or return;
    return unless -d _ && $info[0] == $dev && $info[1] == $ino;

    for my $name (@names) {
        my $item = "$path/$name";
        my @item = lstat $item or next;
        die phrase('shared.the_app_kept_item_because_it_is', item => $item) . "\n" if $item[0] != $dev;
        remove_empty_folders_on_disk($item, $dev) if -d _;
    }
    @info = lstat $path or return;
    return unless -d _ && $info[0] == $dev && $info[1] == $ino;
    rmdir $path or $!{ENOTEMPTY} or $!{EEXIST} or die phrase('shared.cannot_delete_path_error', path => $path, error => $!) . "\n";
}

# Dies unless the disk has enough space. It keeps some free, because the app has to save its records too.
sub check_space {
    my ($path, $needed) = @_;
    my $free = free_space($path);
    my $want = $needed + 64 * 1024 * 1024;
    die phrase('check_space.there_is_not_sufficient_disk_space_this', size => format_size($want), size_2 => format_size($free)) . "\n" if $free < $want;
    return $want;
}

sub free_space {
    my ($path) = @_;
    open my $df, '-|', $COMMANDS{df}, '-Pk', $path or die phrase('free_space.cannot_check_the_disk_space_error', error => $!) . "\n";
    my @lines = <$df>;
    close $df;
    # Size, used, available and capacity. Disk and folder names can have spaces.
    my ($free) = ($lines[-1] || '') =~ /\s[0-9]+\s+[0-9]+\s+(-?[0-9]+)\s+[0-9]+%\s/;
    die phrase('free_space.cannot_check_the_disk_space') . "\n" if $? || @lines < 2 || !defined $free;
    return $free < 0 ? 0 : $free * 1024;
}

sub game_running {
    open my $pgrep, '-|', $COMMANDS{pgrep}, '-x', 'Hades II' or die phrase('game_running.cannot_find_if_hades_ii_is_open', error => $!) . "\n";
    my @found = <$pgrep>;
    close $pgrep;
    my $code = $? >> 8;
    die phrase('game_running.cannot_find_if_hades_ii_is_open_2') . "\n" if $? & 127 || $code > 1;    # 1 means it isn't
    return $code == 0;
}

