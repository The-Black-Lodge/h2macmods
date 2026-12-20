# ---- Change queue ----


# Runs a change in the background, after any that are already waiting. $options has:
#   text => what the app is doing. The key line shows it while the change runs.
#   plan => returns run_change's options. It runs in the task, right before the change, with a sub to report
#           progress. It can download or check things first. If it dies, nothing changes.
#   done => called with run_change's result
#   failed => called with the reason if the change never started
# If an earlier change isn't complete, it's recovered first. The app can't close in the middle of a change.
sub start_change {
    my ($state, %options) = @_;
    my $entry = { text => $options{text}, status => 'waiting', options => \%options };
    push @{ $state->{change_queue} }, $entry;
    next_change($state);
    return $entry;
}

# Where to run a change: the mod folder by default, or the saved/planned library Frameworks folder. A profile
# switch also gives the profile store.
sub change_where {
    my ($state, $plan_where) = @_;
    my $where = { wait => 10, map { $_ => $state->{$_} } qw(root data_root) };
    $where->{profile_root} = $plan_where->{profile_root} if $plan_where && $plan_where->{profile_root};
    if ($plan_where && $plan_where->{root}) {
        @$where{qw(root library_root)} = ($plan_where->{root}, $plan_where->{library_root} || $plan_where->{root});
    }
    else {
        my $open = eval { open_change($where->{data_root}) };
        if ($open && is_text($open->{root}) && $open->{root} ne $where->{root}) {
            @$where{qw(root library_root)} = ($open->{root}, $open->{root});
        }
    }
    return $where;
}

sub next_change {
    my ($state) = @_;
    return if $state->{changing} || !@{ $state->{change_queue} };
    my $entry   = shift @{ $state->{change_queue} };
    my $options = $entry->{options};
    run_protected($state, $entry,
        work => sub {
            my ($report) = @_;
            my $where = change_where($state);
            my $recovered = recover_change($where);
            die phrase('next_change.the_app_cannot_complete_the_earlier_change', message => $recovered->{message}) if $recovered && $recovered->{status} eq 'unfinished';
            my %plan   = $options->{plan}->($report);
            $where = change_where($state, $plan{where});
            my $result = eval { run_change($where, %plan) };
            return $result if $result;
            my $error = $@;
            # It never started, so this only deletes the folder if there's nothing in it.
            my $staging = check_staging($where, $plan{staging});
            eval { remove_empty_folders(File::Basename::dirname($staging), $staging) };
            die $error;
        },
        done   => sub { $options->{done}->($_[0]) if $options->{done} },
        failed => sub { $options->{failed}->($_[0]) if $options->{failed} },
    );
}

# Finishes or undoes an earlier change, if it's safe now. $retry is for after the user has fixed a problem.
sub start_recovery {
    my ($state, $retry) = @_;
    return if $state->{changing};
    my $where = change_where($state);
    my $entry = { text => phrase('start_recovery.the_app_is_completing_or_undoing_an') };
    run_protected($state, $entry, work => sub { return recover_change($where, $retry) });
}

# Runs the task for a change or recovery, then updates everything that it could have changed.
sub run_protected {
    my ($state, $entry, %options) = @_;
    my $end = sub {
        my ($status, $text) = @_;
        @$entry{qw(status error)} = ($status, $text);
        $state->{changing} = 0;
        check_change($state);
        check_mods($state);
        # If the change couldn't be completed or undone, let the user decide whether to wait or close the app.
        my $waiting = $state->{change} ? 1 : 0;
        if (delete $state->{quit_after} && !$waiting) {
            # Other work still runs, so wait for it too.
            $state->{busy} ? ($state->{quit_after} = 1) : ($state->{quit} = 1);
        }
    };
    @$entry{qw(status error)} = ('working', undef);
    $state->{changing} = 1;
    my $started = eval {
        $entry->{task} = start_task($state->{tasks},
            keep => 1, work => $options{work},
            done => sub {
                my ($result) = @_;
                my $bad = $result && $result->{status} eq 'unfinished';
                $end->(!$result || $result->{status} eq 'complete' ? 'complete' : $bad ? 'failed' : 'undone', $result ? describe_result($result) : '');
                $options{done}->($result) if $options{done};
                next_change($state) if !$state->{quit};
            },
            failed => sub {
                my ($error) = @_;
                $end->('failed', $error);
                $options{failed}->($error) if $options{failed};
                next_change($state) if !$state->{quit};
            },
        );
        1;
    };
    if (!$started) {
        my $error = $@;
        $end->('failed', $error);
        $options{failed}->($error) if $options{failed};
    }
    $state->{change} = { kind => 'working', text => $entry->{text} } if $state->{changing};
}

sub describe_result {
    my ($result) = @_;
    my @text = $result->{status} eq 'undone' ? (phrase('describe_result.the_app_undid_the_change')) : ();
    push @text, $result->{message} if length $result->{message};
    push @text, phrase('describe_result.the_app_kept_files_that_changed_or', list => join(', ', @{ $result->{kept} })) if @{ $result->{kept} };
    return join ' ', @text;
}

# Whether a change root is the folder of the game library files. change_where uses it for that change.
sub is_game_library_root {
    my ($root) = @_;
    return is_text($root) && $root =~ m{/Hades II\.app/\Q${\ File::Basename::dirname($LIBRARY_REL)}\E\z} ? 1 : 0;
}

# Finds out if a change isn't complete. Sets $state->{change} to undef, or a hash of:
#   kind => working (this copy is changing mods), other (a different copy is), game (waiting for the game to close),
#           ready (it can be recovered now), stuck (the user has to fix something), or error (it can't tell)
#   text => what to show
sub check_change {
    my ($state) = @_;
    return if $state->{changing};
    $state->{change} = undef;
    my $change = eval {
        my $lock;
        if (!eval { $lock = lock_changes($state->{data_root}); 1 }) {
            die $@ unless $@ =~ /^A different copy/;
            $state->{change} = { kind => 'other', text => phrase('check_change.a_different_copy_of_h2macmods_is_changing') };
            return;
        }
        open_change($state->{data_root});
    };
    if ($@) {
        $state->{change} = { kind => 'error', text => clean($@) };
        return;
    }
    return if !$change;
    if ($change->{state} eq 'stuck') {
        $state->{change} = { kind => 'stuck', text => clean(phrase('check_change.an_earlier_change_needs_your_help_problem', problem => $change->{problem})) };
        return;
    }
    if ($change->{root} ne $state->{root} && !is_game_library_root($change->{root})) {
        $state->{change} = { kind => 'error', text => clean(phrase('check_change.an_earlier_change_is_not_complete_it', root => $change->{root})) };
        return;
    }
    my $open = eval { game_running() };
    $state->{change} =
          $@    ? { kind => 'error', text => clean(phrase('check_change.an_earlier_change_is_not_complete_error', error => $@)) }
        : $open ? { kind => 'game', text => phrase('check_change.an_earlier_change_is_not_complete_close') }
        :         { kind => 'ready', text => phrase('shared.an_earlier_change_is_not_complete') };
}

# Starts recovery as soon as it's safe. While it has to wait, it checks again every two seconds.
sub watch_change {
    my ($state, $now) = @_;
    return 0 if $state->{changing};
    my $kind = $state->{change} ? $state->{change}{kind} : '';
    return 0 unless $kind =~ /^(?:other|game|ready)$/ && $now >= ($state->{next_look} || 0);
    $state->{next_look} = $now + 2;
    check_change($state);
    $kind = $state->{change} ? $state->{change}{kind} : '';
    start_recovery($state) if $kind eq 'ready';
    check_mods($state) if !$kind;
    return 1;
}

# Closes the app, or waits for a change first. Closing during a change could leave it incomplete.
sub request_quit {
    my ($state) = @_;
    if (!app_busy($state)) {
        $state->{quit} = 1;
        return;
    }
    $state->{quit_after} = 1;
    # Changes that haven't started don't need to.
    $_->{status} = 'canceled' for splice @{ $state->{change_queue} };
}

# Records the files of mods that don't have a list yet. It happens once for each mod, and only reads its files.
sub record_files {
    my ($state) = @_;
    return if $state->{recording} || $state->{records_error} || $state->{changing} || $state->{change};
    my %todo;
    for my $name (grep { !$state->{records}{$_}{files} && !$state->{not_recorded}{$_} } keys %{ $state->{records} }) {
        my $status = $state->{mods}{$name} or next;
        next if status_problem($status);
        $todo{$name} = { mod_paths($state->{root}, $name, $status) };
    }
    return unless %todo;

    my $end = sub { $state->{recording} = 0 };
    $state->{recording} = 1;
    start_work($state,
        work => sub {
            my ($report) = @_;
            # Every mod's files together, so there's one total. If one mod has a problem, do them one at a time.
            my %paths = map { my $name = $_; map { ("$name/$_" => $todo{$name}{$_}) } keys %{ $todo{$name} } } keys %todo;
            my %files;
            if (my $all = eval { hash_files(\%paths, $report) }) {
                $files{$_} = {} for keys %todo;
                for my $path (keys %$all) {
                    my ($name, $file) = $path =~ m{\A([^/]+)/(.*)\z}s;
                    $files{$name}{$file} = $all->{$path};
                }
                return { files => \%files, errors => {} };
            }
            my %errors;
            for my $name (sort keys %todo) {
                $files{$name} = eval { hash_files($todo{$name}) } or $errors{$name} = $@;
            }
            return { files => \%files, errors => \%errors };
        },
        done => sub {
            my ($result) = @_;
            $end->();
            my $saved = change_records($state, sub {
                my ($records) = @_;
                my %new = %$records;
                my $mods = inspect_mods($state->{root});
                for my $name (grep { $result->{files}{$_} } keys %{ $result->{files} }) {
                    # Skip it if it was moved, removed or recorded another way by now.
                    my %now = mod_paths($state->{root}, $name, $mods->{$name} || '');
                    next if !$mods->{$name} || status_problem($mods->{$name}) || !$new{$name} || $new{$name}{files}
                        || join("\0", map { $_, $now{$_} } sort keys %now) ne join("\0", map { $_, $todo{$name}{$_} } sort keys %{ $todo{$name} });
                    $new{$name} = { %{ $new{$name} }, files => $result->{files}{$name} };
                }
                return \%new;
            });
            # Try these again the next time the app starts, not over and over. If the records were only busy, they're
            # tried again after the next check.
            $state->{not_recorded}{$_} = 1 for grep { $saved ? !$state->{records}{$_} || !$state->{records}{$_}{files} : $result->{errors}{$_} } keys %todo;
            my ($name) = sort keys %{ $result->{errors} };
            update_lists($state);
        },
        failed   => sub { $end->(); $state->{not_recorded}{$_} = 1 for keys %todo },
    );
}

# Updates the mod list, and keeps the selected mod. If it's no longer there, this selects the nearest mod.
sub update_lists {
    my ($state) = @_;
    my $browse_find = ($state->{lists}{browse}{find} ||= default_find_state());
    my $browse_pool = visible_rows($state->{all}, $state->{mods}, $browse_find);
    my %listed  = map { $_->{package}{full_name} => $_ } @{ $state->{all} };
    my $records = $state->{records};
    $state->{local}  = [map { local_row($_, $records->{$_}, $state->{mods}{$_}) } grep { !$listed{$_} } sort keys %{ $state->{mods} }];
    # The hidden count is for the deprecated and NSFW filters. Packages that are not mods are never counted.
    $state->{hidden} = @{ $state->{all} } - @$browse_pool
        - grep { is_not_a_mod($_->{package}{full_name}) && !$state->{mods}{ $_->{package}{full_name} } } @{ $state->{all} };
    # All the mods that Browse can show with no filters: the ones that deprecated and NSFW hide, and local mods too.
    $state->{browse_total} = @$browse_pool + $state->{hidden} + @{ $state->{local} };
    for my $row (@{ $state->{all} }) {
        set_status($row, $state->{mods}{ $row->{package}{full_name} });
        $row->{older} = older_installed($state, $row);
    }
    set_compatibility($state, $_) for @{ $state->{all} }, @{ $state->{local} };

    my %rows = (
        browse => filter_list_rows([@$browse_pool, @{ $state->{local} }], $browse_find, $state),
    );
    for my $name (qw(browse)) {
        my $list = $state->{lists}{$name};
        $list->{find} ||= default_find_state();
        my ($old, $at) = ($list->{rows}[ $list->{selected} ], $list->{selected});
        $list->{rows} = $rows{$name};
        order_rows($list);
        next unless $old;

        my $mod = $old->{package}{full_name};
        my ($found) = grep { $list->{rows}[$_]{package}{full_name} eq $mod } 0 .. $#{ $list->{rows} };
        $list->{selected} = defined $found ? $found : $at;
        $list->{selected} = $#{ $list->{rows} } if $list->{selected} > $#{ $list->{rows} };
        $list->{selected} = 0 if $list->{selected} < 0;
    }
}

