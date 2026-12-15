# ---- State ----

sub new_state {
    my (%options) = @_;
    return {
        screens  => [{ name => 'landing' }],
        lists    => { map { $_ => { rows => [], sort => 0, selected => 0, top => 0, find => default_find_state() } } qw(browse) },
        all      => [],      # a row for every package
        local    => [],      # a row for each installed mod that isn't in the Thunderstore list
        mods     => {},      # each installed mod's status (see inspect_mods)
        records  => {},      # see Mod records
        change   => undef,   # see check_change
        change_queue => [],  # changes that haven't started
        total    => 0,
        info     => { map { $_ => {} } keys %LISTS },    # about each saved list
        tasks    => [],
        dialog   => undef,
        %options,
    };
}

sub screen { return $_[0]{screens}[-1] }

# The list on the current screen, or undef if it doesn't have one.
sub current_list {
    my ($state) = @_;
    return $state->{lists}{ screen($state)->{name} };
}

# The selected mod in the list on the current screen.
sub current_row {
    my ($state) = @_;
    my $list = current_list($state) or return;
    return $list->{rows}[ $list->{selected} ];
}

sub go_to {
    my ($state, $name, %options) = @_;
    my $screen = screen($state);
    return if $screen->{name} eq $name
        && ($screen->{mod} || '') eq ($options{mod} || '')
        && ($screen->{copy} || '') eq ($options{copy} || '');
    # The pointer is not on this screen when the user comes back to it.
    delete $screen->{hover};
    push @{ $state->{screens} }, { name => $name, %options };
}

sub go_back {
    my ($state) = @_;
    return 0 if @{ $state->{screens} } < 2;
    pop @{ $state->{screens} };
    return 1;
}

# Starts a task and returns its entry, with its status. Its result never changes the screen. $options is the
# same as for start_task.
sub start_work {
    my ($state, %options) = @_;
    my $entry = { status => 'working' };
    my ($done, $failed) = @options{qw(done failed)};
    # Work that the user started (busy => 1) shows Working, and the app ignores keys and clicks until it ends.
    my $busy = delete $options{busy};
    $state->{busy}++ if $busy;
    my $end = sub {
        $state->{busy}-- if $busy && $state->{busy};
        $busy = 0;
        # q during the work closes the app when the work ends.
        $state->{quit} = 1 if !app_busy($state) && delete $state->{quit_after};
    };
    $entry->{task} = start_task($state->{tasks}, %options,
        done => sub {
            my ($value) = @_;
            $end->();
            # If the app can't use the result, the task didn't work.
            if (eval { $done->($value); 1 }) {
                $entry->{status} = 'complete';
            }
            else {
                my $error = $@;
                @$entry{qw(status error)} = ('failed', $error);
                $failed->($error);
            }
        },
        failed => sub {
            my ($error) = @_;
            $end->();
            @$entry{qw(status error)} = ('failed', $error);
            $failed->($error);
        },
    );
    return $entry;
}

# True while work that the user started runs: a mod or library change, or a task with busy => 1.
sub app_busy {
    my ($state) = @_;
    return $state->{changing} || $state->{busy} ? 1 : 0;
}

# Looks for the game in the background. If there's one copy, or the one the user chose before, the app uses it.
sub find_game {
    my ($state) = @_;
    return if $state->{finding};
    my $steam  = $state->{steam_root};
    my $chosen = eval { load_record($state->{data_root}, 'game', 1)->{data} };
    $chosen = ref $chosen eq 'HASH' && is_text($chosen->{library}) ? $chosen->{library} : undef;
    utf8::downgrade($chosen) if defined $chosen;    # paths are bytes
    $state->{finding} = 1;
    start_work($state,
        work => sub {
            my $found = find_games($steam);
            # The user can choose a library that isn't in Steam's list now.
            if (defined $chosen && !grep { $_->{library} eq $chosen } @{ $found->{games} }) {
                my $game = eval { read_game($chosen) };
                push @{ $found->{games} }, $game if $game && !grep { $_->{id} eq $game->{id} } @{ $found->{games} };
            }
            $_->{version} = game_version($_) for @{ $found->{games} };
            return $found;
        },
        done => sub {
            my ($found) = @_;
            $state->{finding} = 0;
            $state->{found}   = $found;
            my ($same) = grep { defined $chosen && $_->{library} eq $chosen } @{ $found->{games} };
            # If the user's copy is gone, or there's more than one, ask instead of choosing.
            $state->{game} = $same ? $same : !defined $chosen && @{ $found->{games} } == 1 && !@{ $found->{unavailable} } && !@{ $found->{problems} } ? $found->{games}[0] : undef;
            start_library_examine($state);
        },
        failed   => sub { $state->{finding} = 0 },
    );
}

# Uses a copy that the user chose, and remembers its library.
sub choose_game {
    my ($state, $game) = @_;
    my $saved = eval {
        private_folder($state->{data_root});
        save_record($state->{data_root}, 'game', 1, { library => $game->{library} });
    };
    $state->{game}    = $game;
    start_library_examine($state);
}

# Lets the user enter a location. It's checked in the background, the same way as the others.
sub enter_game_location {
    my ($state) = @_;
    open_field($state, '', sub { }, prompt => phrase('shared.enter_the_location_of_hades_ii_or'), entered => sub {
        my ($path) = @_;
        return if !length $path;
        utf8::encode($path);    # paths are bytes
        start_work($state,
            work => sub { my $game = find_game_at($path); $game->{version} = game_version($game); return $game },
            done => sub { choose_game($state, $_[0]) },
            failed => sub { },
        );
    });
}

# A signed file the maintainer can place when the list has no public address, such as in tests.
# The signature is still checked. The public list address turns this file off.
sub local_h2macos_fixture_path {
    my ($data_root) = @_;
    return "$data_root/local-fixture/h2macos.signed";
}

sub load_local_h2macos_fixture {
    my ($state) = @_;
    return if $LISTS{tested}{url};
    my $path = local_h2macos_fixture_path($state->{data_root});
    return unless -f $path && !-l $path;
    my $bytes = eval { read_private_file($path) };
    if (!defined $bytes) {
        return;
    }
    my ($data, $number, $date) = eval { read_release_data($bytes, 'hell2pomegranate') };
    if ($@) {
        return;
    }
    use_list($state, 'tested', {
        data => $data, number => $number, date => $date,
        checked => time, source => 'local fixture',
    });
}

# Opens the saved lists, then checks for new ones. The user can keep using the app.
sub load_lists {
    my ($state) = @_;
    for my $name (grep { $LISTS{$_}{url} && $LISTS{$_}{read} } sort keys %LISTS) {
        my $info = $state->{info}{$name};
        start_work($state,
            work => sub {
                my $saved = load_saved_list($state, $name) or return;
                delete $saved->{bytes};
                $saved->{data} = $LISTS{$name}{prepare}->($saved->{data}) if $LISTS{$name}{prepare};
                return $saved;
            },
            # A new list can arrive first. Never replace it with the saved one.
            done => sub { my ($saved) = @_; use_list($state, $name, $saved) if $saved && !$info->{new} },
            failed => sub { },
        );
    }
    refresh_lists($state);
}

sub refresh_lists {
    my ($state) = @_;
    refresh_list($state, $_) for grep { $LISTS{$_}{url} } sort keys %LISTS;
}

# Checks for a new list. It calls $finished with the reason if the check fails, or with nothing if it works. If
# a check is already in progress, this waits for that one.
sub refresh_list {
    my ($state, $name, $finished) = @_;
    my $list = $LISTS{$name};
    my $info = $state->{info}{$name};
    if (!$list->{url}) {
        $finished->(phrase('refresh_list.the_name_is_not_available', name => list_name($list))) if $finished;
        return;
    }
    push @{ $info->{waiting} }, $finished if $finished;
    return if $info->{working};

    my $end = sub {
        my ($error) = @_;
        @$info{qw(working failed)} = (0, $error);
        my @waiting = @{ delete $info->{waiting} || [] };
        $_->($error) for @waiting;
    };
    $info->{working} = 1;
    my $started = eval {
        start_work($state,
            work => sub {
                my ($report) = @_;
                my $bytes = fetch_list($name, $report);
                my ($data, $number, $date) = $list->{read}->($bytes);
                $data = $list->{prepare}->($data) if $list->{prepare};
                return { data => $data, number => $number, date => $date, bytes => $bytes };
            },
            done => sub {
                my ($new) = @_;
                my $checked = time;
                my $saved   = eval { save_list($state, $name, $new->{bytes}, $new->{number}, $checked); 1 };
                my $error   = $@;
                # Without saving its number, the app couldn't reject an older list later.
                die $error if !$saved && $list->{numbered};
                delete $new->{bytes};
                use_list($state, $name, { %$new, checked => $checked, source => 'new' });
                $info->{new} = 1;
                $end->(undef);
            },
            failed => sub {
                my ($error) = @_;
                my $next = $info->{checked} ? phrase('refresh_list.the_app_uses_the_last_good_list') : phrase('refresh_list.to_try_again_push_r');
                $end->($error);
            },
        );
        1;
    };
    if (!$started) {
        $end->($@);
    }
}

sub use_list {
    my ($state, $name, $list) = @_;
    my $info = $state->{info}{$name};
    if ($name eq 'thunderstore') {
        $state->{total} = @{ $list->{data} };
        $state->{all}   = $list->{data};
        update_lists($state);
    }
    else {
        $info->{data} = $list->{data};
        # The C column and its filters use the compatibility list. It can arrive after the mod list.
        update_lists($state) if $name eq 'compatibility' && $state->{all};
    }
    @$info{qw(checked number date source unknown_age)} = (@$list{qw(checked number date source)}, 0);
}

# If the clock moves backward, the app can't tell how old any list is until it's checked again.
sub check_clock {
    my ($state, $now) = @_;
    if (defined $state->{clock} && $now < $state->{clock} - 1) {
        $_->{unknown_age} = 1 for values %{ $state->{info} };
    }
    $state->{clock} = $now;
}

sub format_time {
    my ($time) = @_;
    return POSIX::strftime('%Y-%m-%d %H:%M UTC', gmtime $time);
}

sub format_size {
    my ($bytes) = @_;
    return $bytes < 1_000_000 ? int($bytes / 1000 + 0.999) . ' KB' : sprintf '%.1f MB', $bytes / 1_000_000;
}

# Looks for changes to the installed mods, without checking their files. Returns true if it worked. If it can't
# read the mod folders, everything stays as it was, and the app says it can't check. During a change, or if one
# isn't complete, it shows where the mods are now without changing the records.
sub check_mods {
    my ($state) = @_;
    refresh_profile($state);
    my ($mods, %details);
    my $look = sub {
        my ($records) = @_;
        # A missing folder is only normal if there haven't been any mods.
        my $had_mods = grep { !$_->{removed} } values %$records;
        die phrase('shared.the_mod_folder_is_not_there') . "\n" if !-d $state->{root} && ($had_mods || -l $state->{root});
        $mods = inspect_mods($state->{root}, $records);
    };
    my $ok = eval {
        my $updated = change_records($state, sub {
            my ($records) = @_;
            $look->($records);
            for my $name (grep { !status_problem($mods->{$_}) } keys %$mods) {
                my %paths = mod_paths($state->{root}, $name, $mods->{$name});
                $details{$name} = read_mod($paths{plugins});
            }
            $details{$_} ||= { version => '', needs => [], mod_id => undef } for keys %$mods;
            return update_records($records, $mods, \%details);
        });
        $look->($state->{records}) if !$updated && !$mods;
        1;
    };
    if (!$ok) {
        $state->{mods_error} = phrase('check_mods.the_app_cannot_check_the_installed_mods', error => clean($@));
        return 0;
    }
    $state->{mods_error} = undef;
    $state->{mods}       = $mods;
    update_lists($state);
    record_files($state);
    return 1;
}

# Gives the saved records to $update, and saves the new ones it returns. Only one copy of the app does this at a
# time, and never during a change, so no copy can save old records over newer ones. Returns true if it worked. If
# the records can't be changed now, it returns false. If $update dies, so does this.
sub change_records {
    my ($state, $update) = @_;
    my ($lock, $records, $error);
    my $ready = eval {
        # This copy's own change needs the lock, so don't use it, even for a moment.
        die phrase('shared.an_earlier_change_is_not_complete') . "\n" if $state->{changing};
        $lock = lock_changes($state->{data_root});
        die phrase('shared.an_earlier_change_is_not_complete') . "\n" if open_change($state->{data_root});
        1;
    };
    if (!$ready) {
        # These two are normal, and the app already shows them.
        $state->{records_error} = $@ =~ /^(?:A different copy|An earlier change)/ ? undef : $@;
        # Show the records as they are, without moving damaged ones.
        my $loaded = eval { load_record($state->{data_root}, 'mods', $MODS_FORMAT) };
        $state->{records} = $loaded->{data} if $loaded && ref $loaded->{data} eq 'HASH';
        return 0;
    }
    ($records, $error) = open_records($state->{data_root});
    @$state{qw(records records_error)} = ($records, $error);
    my $new = $update->($records);
    return 0 if defined $error;
    return save_mod_records($state, $new);
}

# Saves the records if they changed. If it can't, the app keeps the old ones and says why. Only change_records
# calls this, because it has the lock.
sub save_mod_records {
    my ($state, $records) = @_;
    my $json = JSON::PP->new->canonical;
    return 1 if $json->encode($records) eq $json->encode($state->{records});
    if (!eval { save_record($state->{data_root}, 'mods', $MODS_FORMAT, $records); 1 }) {
        return 0;
    }
    $state->{records} = $records;
    return 1;
}

