# ---- Links and game start: no terminal code here ----

# Opens a web page in the user's browser. Only call this when the user confirms the link.
sub open_link {
    my ($address) = @_;
    die phrase('shared.the_app_can_open_only_http_and') . "\n" unless $address =~ m{\Ahttps?://[!-~]+\z}i;
    system($COMMANDS{open}, $address) == 0 or die phrase('open_path.cannot_open_path', path => $address) . "\n";
    return 1;
}

# Asks before open_link. Cancel is selected first. The dialog shows the exact address.
sub ask_to_open_link {
    my ($state, $address) = @_;
    die phrase('shared.the_app_can_open_only_http_and') . "\n" unless defined $address && $address =~ m{\Ahttps?://[!-~]+\z}i;
    ask($state,
        plan     => sub { return $address },
        question => sub {
            my ($url) = @_;
            return {
                title  => phrase('title.open_browser'),
                action => phrase('ask_to_open_link.open'),
                text   => [$url],
            };
        },
        run => sub {
            my ($url) = @_;
            eval { open_link($url); 1 };
        },
    );
}

# Steam start URLs for Hades II (START-06/07). h2macos => true when an unmodded start needs rom_enabled false.
sub steam_start_url {
    my ($mode, %args) = @_;
    die phrase('shared.the_start_mode_must_be_modded_or') . "\n" unless ($mode || '') =~ /\A(?:modded|unmodded)\z/;
    return 'steam://rungameid/1145350' if $mode eq 'modded' || !$args{h2macos};
    return 'steam://run/1145350//--rom_enabled%20false/';
}

# Sends one Steam start request. Tests replace COMMANDS{open}. Never changes Steam launch options.
sub request_steam_start {
    my ($url) = @_;
    die phrase('request_steam_start.the_steam_start_address_is_not_allowed') . "\n"
        unless defined $url && $url =~ m{\Asteam://(?:rungameid/1145350|run/1145350//--rom_enabled%20false/)\z};
    system($COMMANDS{open}, $url) == 0 or die phrase('request_steam_start.cannot_send_the_steam_start_request') . "\n";
    return 1;
}

# Records that the user has started modded or unmodded at least once (START-05).
sub record_game_start {
    my ($data_root, $mode) = @_;
    die phrase('shared.the_start_mode_must_be_modded_or') . "\n" unless ($mode || '') =~ /\A(?:modded|unmodded)\z/;
    private_folder($data_root);
    my $loaded = load_record($data_root, 'app', 1);
    my $data = ref $loaded->{data} eq 'HASH' ? { %{ $loaded->{data} } } : {};
    $data->{started} = JSON::PP::true;
    $data->{"started_$mode"} = JSON::PP::true;
    save_record($data_root, 'app', 1, $data);
    return 1;
}

sub has_started_game_mode {
    my ($data_root, $mode) = @_;
    my $loaded = eval { load_record($data_root, 'app', 1) };
    return 0 unless $loaded && ref $loaded->{data} eq 'HASH';
    return $loaded->{data}{"started_$mode"} ? 1 : 0;
}

# Plans a modded or unmodded start (START-01..07, START-12). Does not send a Steam request.
# Returns { block, errors, warnings, command, needs_h2macos, alternatives, mode, h2macos, ... }.
sub plan_start_game {
    my (%args) = @_;
    my $mode = $args{mode} || '';
    die phrase('plan_start_game.plan_start_game_needs_mode_modded_or') . "\n" unless $mode =~ /\A(?:modded|unmodded)\z/;
    my @errors;
    my @warnings;
    my @alternatives;
    my $libs = $args{libraries};
    my $data_root = $args{data_root};

    if (game_running()) {
        return {
            mode => $mode, block => 1, errors => [phrase('plan_start_game.hades_ii_is_already_open_the_app')],
            warnings => [], command => undef,
        };
    }
    if ($args{prior_request_open}) {
        return {
            mode => $mode, block => 1,
            errors => [
                phrase('plan_start_game.an_earlier_steam_start_request_may_still'),
            ],
            warnings => [], command => undef,
        };
    }
    if ($args{steam_busy}) {
        return {
            mode => $mode, block => 1, errors => [ $args{steam_busy} ],
            warnings => [], command => undef,
        };
    }

    # A scan of the game files is not necessary. Hell2Pomegranate counts as installed if the last library check
    # says so, or if loader_present found it in the game.
    my $state_name = $libs ? ($libs->{state} || '') : '';
    my $h2macos = ($state_name eq 'installed' || $args{present}) ? 1 : 0;

    if ($mode eq 'modded' && $args{change_open}) {
        return {
            mode => $mode, block => 1,
            errors => [phrase('plan_start_game.finish_or_undo_the_earlier_change_before')],
            warnings => \@warnings, command => undef, h2macos => $h2macos,
        };
    }

    if ($mode eq 'modded' && $state_name eq 'needs_repair') {
        return {
            mode => $mode, block => 1, needs_h2macos => 1,
            errors => [phrase('plan_start_game.h2macos_needs_repair_before_a_modded_start')],
            warnings => \@warnings, alternatives => [qw(repair unmodded)],
            command => undef, h2macos => 0, choice => undef,
        };
    }

    if ($mode eq 'modded' && !$h2macos) {
        return {
            mode => $mode, block => 1, needs_h2macos => 1,
            errors => [phrase('plan_start_game.h2macos_is_not_installed_a_modded_start')],
            warnings => \@warnings, alternatives => [qw(install unmodded)],
            command => undef, h2macos => 0, choice => undef,
        };
    }

    # START-04: version warnings never block modded by themselves.
    if (($args{version_status} || '') eq 'untested' || ($args{version_status} || '') eq 'unknown') {
        push @warnings, $args{version_detail} || phrase('plan_start_game.this_game_version_is_untested_or_unknown');
        push @warnings, phrase('plan_start_game.an_untested_or_unknown_version_can_crash');
    }
    if (($args{version_status} || '') eq 'known_failure') {
        push @warnings, $args{version_detail} || phrase('plan_start_game.this_game_version_has_a_known_failure');
        push @warnings, phrase('plan_start_game.a_stronger_risk_of_a_crash_or');
    }
    if ($mode eq 'unmodded' && $args{blocks_unmodded}) {
        push @warnings, phrase('plan_start_game.this_h2macos_version_can_stop_an_unmodded');
    }

    # The first unmodded start warns about modded saves. No start suggests a save backup.
    if ($mode eq 'unmodded' && $data_root && !has_started_game_mode($data_root, $mode)) {
        push @warnings, phrase('plan_start_game.the_first_unmodded_start_modded_saves_may');
    }

    # Unmodded turns the loader off unless a library check found only the original library. Without a check,
    # Hell2Pomegranate can be there, so the app does not send a start that loads mods.
    my $loader_off = ($h2macos || $state_name ne q{not_installed}) ? 1 : 0;

    if ($mode eq 'unmodded' && $loader_off) {
        push @warnings, phrase('plan_start_game.continue_starts_this_session_with_mods_off');
        push @warnings, phrase('plan_start_game.if_steam_shows_different_launch_arguments_cancel');
    }
    elsif ($mode eq 'modded' || ($mode eq 'unmodded' && !$loader_off)) {
        push @warnings, phrase('plan_start_game.if_steam_asks_about_custom_launch_arguments');
    }

    my $command = steam_start_url($mode, h2macos => $loader_off);
    return {
        mode => $mode, block => 0, errors => \@errors, warnings => \@warnings,
        command => $command, h2macos => $h2macos, needs_h2macos => 0, alternatives => [],
        ok => 1,
    };
}

# Parses LOG2-02-style state lines from a startup log. rom: boot done alone never means mods are on.
sub read_start_state_from_text {
    my ($text) = @_;
    $text = '' unless defined $text;
    my %state = (mod_state => 'unknown');
    my $in = 0;
    for my $line (split /\n/, $text) {
        if ($line =~ /\Ah2macos-start-state:1\s*\z/) {
            $in = 1;
            next;
        }
        if ($in && $line =~ /\A(pid|start_time|h2macos_version|mod_state|path):\s*(.+?)\s*\z/) {
            my ($key, $value) = ($1, $2);
            if ($key eq 'pid' || $key eq 'start_time') {
                $state{$key} = 0 + $value if $value =~ /\A\d+\z/;
            }
            elsif ($key eq 'mod_state') {
                $state{mod_state} = $value if $value =~ /\A(?:unknown|on|off|failed)\z/;
            }
            else {
                $state{$key} = $value;
            }
            next;
        }
        # Legacy lines: never treat boot done as proof. Off can be noted for old logs.
        if ($line =~ /\Arom:\s*disabled by rom_enabled\b/i) {
            $state{legacy_off} = 1;
        }
    }
    if (($state{mod_state} || '') eq 'unknown' && $state{legacy_off}) {
        $state{mod_state} = 'off';
    }
    return \%state;
}

sub read_start_state_file {
    my ($path) = @_;
    return unless defined $path && length $path && -f $path && !-l $path;
    open my $fh, '<:raw', $path or die phrase('shared.cannot_read_path_error', path => $path, error => $!) . "\n";
    my $bytes = do { local $/; <$fh> };
    close $fh;
    $bytes = '' unless defined $bytes;
    die phrase('read_start_state_file.the_startup_log_is_too_large') . "\n" if length $bytes > 8 * 1024 * 1024;
    return read_start_state_from_text($bytes);
}

# Matches a state record to the current process (START-09/10/11). Never uses an older log as proof.
sub match_game_session {
    my (%args) = @_;
    my $state = $args{state};
    my $process = $args{process} || {};
    my $mode = $args{requested_mode} || '';
    my $expected = $args{expected_path};

    if ($expected && ($process->{path} || '') ne $expected) {
        return {
            status => 'cannot_confirm',
            message => phrase('match_game_session.cannot_confirm_that_this_is_the_checked'),
        };
    }
    if (!$state || !defined $state->{pid} || !defined $state->{start_time}) {
        return _start_table_no_log($mode, $args{libraries});
    }
    if (($process->{pid} || 0) != ($state->{pid} || -1)
        || ($process->{start_time} || 0) != ($state->{start_time} || -1)) {
        return {
            status => 'cannot_confirm',
            message => phrase('match_game_session.cannot_confirm_the_result_the_app_did'),
        };
    }
    if ($expected && defined $state->{path} && length $state->{path} && $state->{path} ne $expected) {
        return {
            status => 'cannot_confirm',
            message => phrase('match_game_session.cannot_confirm_that_this_is_the_checked'),
        };
    }

    my $mod = $state->{mod_state} || 'unknown';
    if ($mod eq 'on') {
        return {
            status => 'mismatch',
            message => phrase('match_game_session.mod_support_is_on_but_you_chose'),
            mod_state => 'on',
        } if $mode eq 'unmodded';
        return { status => 'on', message => phrase('match_game_session.mod_support_is_on'), mod_state => 'on' };
    }
    if ($mod eq 'off') {
        return {
            status => 'mismatch',
            message => phrase('match_game_session.mods_are_off_but_you_chose_a'),
            mod_state => 'off',
        } if $mode eq 'modded';
        return {
            status => 'off',
            message => phrase('match_game_session.mods_are_off_h2macos_is_still_loaded'),
            mod_state => 'off',
        };
    }
    if ($mod eq 'failed') {
        return { status => 'failed', message => phrase('match_game_session.mod_support_failed_to_start'), mod_state => 'failed' };
    }
    return {
        status => 'cannot_confirm',
        message => $mode eq 'unmodded'
            ? phrase('shared.cannot_confirm_that_mods_are_off')
            : phrase('shared.cannot_confirm_that_mods_are_on'),
        mod_state => 'unknown',
    };
}

sub _start_table_no_log {
    my ($mode, $libs) = @_;
    if ($mode eq 'unmodded' && $libs
        && ($libs->{state} || '') eq 'not_installed'
        && (($libs->{active}{kind} || '') eq 'original')) {
        return {
            status => 'not_installed',
            message => phrase('shared.h2macos_is_not_installed'),
        };
    }
    return {
        status => 'cannot_confirm',
        message => $mode eq 'unmodded'
            ? phrase('shared.cannot_confirm_that_mods_are_off')
            : phrase('shared.cannot_confirm_that_mods_are_on'),
    };
}

# Notes a quick exit without calling it a crash (START-11).
sub observe_game_session {
    my (%args) = @_;
    my $opened = $args{opened_at};
    my $closed = $args{closed_at};
    my $quick = defined $opened && defined $closed && $closed >= $opened && ($closed - $opened) <= 15;
    return {
        quick_exit => $quick ? 1 : 0,
        message => $quick
            ? phrase('observe_game_session.hades_ii_closed_soon_after_it_opened')
            : ($args{process_seen} ? phrase('observe_game_session.hades_ii_closed') : ''),
    };
}

# START-08 wait guidance after a Steam request was sent.

