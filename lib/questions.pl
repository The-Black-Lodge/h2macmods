# ---- Questions: start the game, install, remove, update, enable, and disable ----

# Asks to enable or disable the selected mod. It stays where it is in the list.
# Current start plan for Landing. Same inputs as ask_to_start_game.
sub current_start_plan {
    my ($state, $mode) = @_;
    my $busy = $state->{game} ? eval { game_busy($state->{game}) } : undef;
    return plan_start_game(
        mode => $mode,
        libraries => $state->{libraries},
        present => loader_present($state),
        data_root => $state->{data_root},
        steam_busy => $busy,
        change_open => ($state->{change} || $state->{changing}) ? 1 : 0,
        version_status => $state->{start_version_status},
        version_detail => $state->{start_version_detail},
        blocks_unmodded => $state->{blocks_unmodded},
        prior_request_open => $state->{prior_steam_request} ? 1 : 0,
    );
}

# Landing start lines. Both are always there. A start that the app would block has an error, so it is dimmed, and
# selecting it does nothing.
sub landing_start_items {
    my ($state) = @_;
    my @items;
    for my $mode (qw(modded unmodded)) {
        my $plan = eval { current_start_plan($state, $mode) };
        my $text = $mode eq 'modded' ? phrase('home.modded') : phrase('home.unmodded');
        if (!$plan || $plan->{block}) {
            my $why = $plan ? join(' ', @{ $plan->{errors} || [] }) : '';
            # Without the game location, the app cannot look for Hell2Pomegranate. Say that instead.
            $why = phrase('first_run_items.the_app_needs_the_hades_ii_location')
                if $mode eq 'modded' && !$state->{game} && $plan && $plan->{needs_h2macos};
            push @items, { id => $mode, text => $text,
                error => $why || phrase('ask_to_start_game.the_app_cannot_start_the_game') };
            next;
        }
        push @items, {
            id   => $mode,
            text => $text,
            run  => sub { ask_to_start_game($state, $mode) },
        };
    }
    return @items;
}

# Start modded and Start unmodded send the request at once. They do not open a question.
sub ask_to_start_game {
    my ($state, $mode) = @_;
    my $plan = eval { current_start_plan($state, $mode) };
    if (!$plan || $plan->{block}) {
        my $errors = $plan ? $plan->{errors} : [];
        return;
    }
    my $ok = eval { request_steam_start($plan->{command}); 1 };
    if (!$ok) {
        return;
    }
    eval { record_game_start($state->{data_root}, $mode) };
    $state->{prior_steam_request} = 1;
    $state->{requested_start_mode} = $mode;
    start_follow_game_wait($state, mode => $mode, sent_at => time);
}

# START-08/09 wait after a request. Stopping cancels only the wait, not Steam.
sub start_follow_game_wait {
    my ($state, %opts) = @_;
    my $sent = $opts{sent_at} || time;
    my $mode = $opts{mode} || 'modded';
    start_work($state,
        keep => 1,
        work => sub {
            for (1 .. 120) {
                return { opened => 1, opened_at => time, mode => $mode } if game_running();
                select undef, undef, undef, 0.25;
            }
            return { opened => 0, mode => $mode };
        },
        done => sub {
            my ($result) = @_;
            if ($result->{opened}) {
                $state->{game_session} = {
                    open => 1, mode => $mode, opened_at => $result->{opened_at},
                    message => phrase('shared.cannot_confirm_mods_yet_the_app_is'),
                };
                refresh_game_session($state);
            }
        },
        failed => sub { },
    );
}

# Updates game_session from the newest matching startup log when the game is open or just closed.
sub refresh_game_session {
    my ($state) = @_;
    my $session = $state->{game_session} || {};
    my $open = eval { game_running() };
    if (!$open && $session->{open}) {
        my $closed = observe_game_session(
            opened_at => $session->{opened_at},
            closed_at => time,
            process_seen => 1,
        );
        $state->{game_session} = {
            open => 0, closed => 1, message => $closed->{message},
            mode => $session->{mode},
        };
        $state->{prior_steam_request} = 0;
        return $state->{game_session};
    }
    return $session unless $open;

    my $home = $ENV{HOME};
    my $probe = probe_logs_root(home => $home);
    my $log;
    if (-d $probe && !-l $probe) {
        my $best_mtime = 0;
        opendir my $dir, $probe or return $session;
        for my $name (grep { is_probe_log_name($_) } readdir $dir) {
            next if $name eq 'probe.log';
            my $path = "$probe/$name";
            next unless -f $path && !-l $path;
            my @st = stat $path or next;
            if ($st[9] >= $best_mtime) {
                $best_mtime = $st[9];
                $log = $path;
            }
        }
    }
    my $parsed = $log ? eval { read_start_state_file($log) } : undef;
    my $process = $state->{game_process};
    if (!$process && $parsed && defined $parsed->{pid}) {
        $process = {
            pid => $parsed->{pid},
            start_time => $parsed->{start_time},
            path => $parsed->{path} || (($state->{game} || {})->{app} || ''),
        };
    }
    my $match = match_game_session(
        state => $parsed,
        process => $process,
        expected_path => ($state->{game} || {})->{app},
        requested_mode => $session->{mode} || $state->{requested_start_mode} || '',
        libraries => $state->{libraries},
    );
    $state->{game_session} = {
        open => 1,
        mode => $session->{mode},
        opened_at => $session->{opened_at},
        message => $match->{message},
        status => $match->{status},
        mod_state => $match->{mod_state},
    };
    return $state->{game_session};
}

# Follows a start until the game closes, as START-09 asks. Call this from the main loop.
# It also sees a game that opens after the wait ended. When the game closes, Home can offer a start again.
# Returns true when something changed. It looks at most one time each second.
sub watch_game_session {
    my ($state, $now) = @_;
    my $session = $state->{game_session} || {};
    return 0 if !$state->{prior_steam_request} && !$session->{open};
    return 0 if defined $state->{game_looked} && $now - $state->{game_looked} < 1;
    $state->{game_looked} = $now;
    my $open = eval { game_running() ? 1 : 0 };
    return 0 if !defined $open;
    return 0 if !$open && !$session->{open};    # the request is sent, and the game is not open yet
    my $was = JSON::PP->new->canonical->encode([$state->{game_session}, $state->{prior_steam_request}]);
    if ($open && !$session->{open}) {
        $state->{game_session} = {
            open => 1, mode => $state->{requested_start_mode}, opened_at => int($now),
            message => phrase('shared.cannot_confirm_mods_yet_the_app_is'),
        };
    }
    refresh_game_session($state);
    my $is = JSON::PP->new->canonical->encode([$state->{game_session}, $state->{prior_steam_request}]);
    return $was ne $is ? 1 : 0;
}

# The plan to install a mod and the mods it needs. Dies if the app cannot install now.
sub install_mod_plan {
    my ($state, $mod) = @_;
    die phrase('shared.close_hades_ii_before_you_install_mods') . "\n" if game_running();
    die phrase('shared.finish_or_undo_the_earlier_change_before') . "\n"
        if $state->{change} || $state->{changing};
    my @packages = map { $_->{package} } grep { $_->{package} && !$_->{local} } @{ $state->{all} || [] };
    my $plan = plan_install_mods(
        mod => $mod,
        packages => \@packages,
        mods => $state->{mods} || {},
        records => $state->{records} || {},
        compatibility => ($state->{info}{compatibility} || {})->{data},
    );
    $plan->{loader} = loader_plan($state)
        if $plan->{needs_loader} && (($state->{libraries} || {})->{state} || '') ne 'installed';
    return $plan;
}

# What the app needs to change Hell2Pomegranate. Dies with the reason if it cannot.
# $action is install (before a mod that needs it, the default), reinstall, or remove.
sub loader_plan {
    my ($state, $action) = @_;
    $action ||= 'install';
    my $game = $state->{game} or die phrase($action eq 'install'
        ? 'install_mod_plan.find_hades_ii_before_you_install' : 'loader_plan.find_hades_ii_on_home_first') . "\n";
    my $libraries = $state->{libraries};
    if (!$libraries) {
        # The check is not complete, or it failed. Start it again if nothing is checking now.
        start_library_examine($state) if !$state->{examining};
        die phrase('install_mod_plan.the_app_is_still_checking_the_game') . "\n";
    }
    my $why = sub {
        return clean($_[0]) . "\n" if $action ne 'install';
        return phrase('install_mod_plan.the_app_cannot_install_hell2pomegranate', reason => clean($_[0])) . "\n";
    };
    my %states = (install => ['not_installed'], reinstall => ['not_installed', 'installed'], remove => ['installed']);
    my $now = $libraries->{state} || '';
    die $why->($libraries->{reason} || phrase('plan_library_change.the_app_cannot_change_these_game_libraries'))
        unless $libraries->{can_change} && grep { $_ eq $now } @{ $states{$action} };
    my $tested = ($state->{info}{tested} || {})->{data};
    return { game => { %$game }, tested => $tested, release => undef } if $action eq 'remove';
    my $release = eval { select_loader_release($tested, $APP_VERSION) } or die $why->($@);
    return { game => { %$game }, tested => $tested, release => $release };
}

# Install on a mod card. The card was the question, so the app installs with no second question.
# It asks only when the plan has warnings or would enable disabled mods.
sub install_mod {
    my ($state, $mod) = @_;
    my $plan;
    if (!eval { $plan = install_mod_plan($state, $mod); 1 }) {
        show_message($state, phrase('run_install_mod.the_app_did_not_install_name', name => display_name($mod)), $@);
        return;
    }
    if (@{ $plan->{warnings} || [] } || @{ $plan->{ask_enable} || [] }) {
        ask_to_install_mod($state, $mod);
        return;
    }
    run_install_mod($state, $plan);
}

# Hell2Pomegranate goes in first, if the plan needs it. If it cannot, the app installs no mod.
# $finally runs after the work, also if it failed.
sub run_install_mod {
    my ($state, $plan, $finally) = @_;
    my $after = sub {
        $finally->() if $finally;
        check_mods($state);
        start_library_examine($state, force => 1) if $plan->{loader};
    };
    start_work($state,
        busy   => 1,
        work => sub {
            my ($report) = @_;
            install_loader(data_root => $state->{data_root}, loader => $plan->{loader}, report => $report) if $plan->{loader};
            return install_downloaded_packages(state => $state, plan => $plan, report => $report);
        },
        done => $after,
        failed => sub {
            my ($error) = @_;
            $after->();
            check_change($state);
            show_message($state, defined $plan->{mod}
                ? phrase('run_install_mod.the_app_did_not_install_name', name => display_name($plan->{mod}))
                : phrase('developer.the_app_did_not_install_the_needed_mods'), $error);
        },
    );
}

sub ask_to_install_mod {
    my ($state, $mod) = @_;
    ask($state,
        plan => sub { return install_mod_plan($state, $mod) },
        default => 'confirm',
        question => sub {
            my ($plan) = @_;
            my $mb = sprintf '%.1f', ($plan->{bytes} || 0) / (1024 * 1024);
            return {
                title => phrase('title.install_name', name => display_name($mod)),
                action => phrase('shared.install'),
                text => [
                    phrase('ask_to_install_mod.the_app_will_install_or_change'),
                    (map { "- $_->{label}: $_->{action} $_->{version}" } @{ $plan->{steps} }),
                    phrase('shared.total_download_size_about_mb_mib_from', mb => $mb),
                    (@{ $plan->{ask_enable} } ? (
                        phrase('shared.these_disabled_mods_would_be_enabled_list', list => join(', ', map { display_name($_) } @{ $plan->{ask_enable} }))
                    ) : ()),
                    (@{ $plan->{warnings} } ? (phrase('shared.warnings'), map { "- $_" } @{ $plan->{warnings} }) : ()),
                    phrase('ask_to_install_mod.the_app_downloads_and_checks_each_package'),
                ],
            };
        },
        run => sub { run_install_mod($state, $_[0]) },
    );
}

# The plan to install the mods that local mods need. $needs is from dev_project_needs. Dies if the app cannot install
# now. Without the Thunderstore list, each mod that is not installed goes in missing, and listed is false.
sub dev_needs_plan {
    my ($state, $needs) = @_;
    die phrase('shared.close_hades_ii_before_you_install_mods') . "\n" if game_running();
    die phrase('shared.finish_or_undo_the_earlier_change_before') . "\n"
        if $state->{change} || $state->{changing};
    my @packages = map { $_->{package} } grep { $_->{package} && !$_->{local} } @{ $state->{all} || [] };
    my $plan = plan_install_mods(
        needs => $needs,
        packages => \@packages,
        mods => $state->{mods} || {},
        records => $state->{records} || {},
        compatibility => ($state->{info}{compatibility} || {})->{data},
    );
    $plan->{listed} = @packages ? 1 : 0;
    $plan->{loader} = loader_plan($state)
        if $plan->{needs_loader} && (($state->{libraries} || {})->{state} || '') ne 'installed';
    return $plan;
}

# Offers to install the mods that local mods need. It shows nothing if no mod is missing. If a mod is not on
# Thunderstore, or the list is not loaded, it gives the names.
sub ask_to_install_dev_needs {
    my ($state, $needs) = @_;
    return unless %$needs;
    my $title = phrase('developer.install_the_needed_mods');
    my $plan = eval { dev_needs_plan($state, $needs) };
    return show_message($state, $title, $@) unless $plan;
    my $missing = sub {
        my ($plan) = @_;
        return () unless @{ $plan->{missing} };
        return (phrase($plan->{listed} ? 'developer.these_mods_are_not_on_thunderstore' : 'developer.the_thunderstore_list_is_not_loaded'),
            map { '- ' . display_name($_) } @{ $plan->{missing} });
    };
    if (!@{ $plan->{steps} } && !$plan->{loader}) {
        return show_message($state, $title, join "\n", $missing->($plan)) if @{ $plan->{missing} };
        return;
    }
    ask($state,
        previous => $state->{dialog},
        default  => 'install',
        plan     => sub { return dev_needs_plan($state, $needs) },
        question => sub {
            my ($plan) = @_;
            my $mb = sprintf '%.1f', ($plan->{bytes} || 0) / (1024 * 1024);
            return {
                title   => $title,
                text    => [
                    phrase('developer.your_local_mods_need_these_mods'),
                    (map { "- $_->{label}: $_->{action} $_->{version}" } @{ $plan->{steps} }),
                    phrase('shared.total_download_size_about_mb_mib_from', mb => $mb),
                    (@{ $plan->{ask_enable} } ? (
                        phrase('shared.these_disabled_mods_would_be_enabled_list', list => join(', ', map { display_name($_) } @{ $plan->{ask_enable} }))
                    ) : ()),
                    (@{ $plan->{warnings} } ? (phrase('shared.warnings'), map { "- $_" } @{ $plan->{warnings} }) : ()),
                    $missing->($plan),
                    phrase('ask_to_install_mod.the_app_downloads_and_checks_each_package'),
                ],
                buttons => [
                    { id => 'cancel', label => phrase('developer.not_now') },
                    { id => 'install', label => phrase('shared.install'), run => sub { run_install_mod($state, $_[0]) } },
                ],
            };
        },
    );
}

# The plan to install a checked package from a different source (MOD-12). $info is from check_source_package. Dies
# if the app cannot install now.
sub source_install_plan {
    my ($state, $info) = @_;
    die phrase('shared.finish_or_undo_the_earlier_change_before') . "\n"
        if $state->{change} || $state->{changing};
    my @packages = map { $_->{package} } grep { $_->{package} && !$_->{local} } @{ $state->{all} || [] };
    my $plan = plan_source_install(
        info => $info,
        packages => \@packages,
        mods => $state->{mods} || {},
        records => $state->{records} || {},
        compatibility => ($state->{info}{compatibility} || {})->{data},
    );
    $plan->{loader} = loader_plan($state)
        if $plan->{needs_loader} && (($state->{libraries} || {})->{state} || '') ne 'installed';
    return $plan;
}

# One question for the full plan (MOD-01), with Cancel selected. $finally removes the download folder of the
# source. It runs when the question closes without an install, or after the install.
sub ask_to_install_from_source {
    my ($state, $info, $finally) = @_;
    my $title = phrase('title.install_name', name => display_name($info->{mod}));
    if (!eval { source_install_plan($state, $info); 1 }) {
        my $error = $@;
        $finally->();
        return show_message($state, $title, $error);
    }
    ask($state,
        plan     => sub { return source_install_plan($state, $info) },
        closed   => $finally,
        question => sub {
            my ($plan) = @_;
            my $mb = sprintf '%.1f', ($plan->{bytes} || 0) / (1024 * 1024);
            my @needed = grep { !$_->{source} && $_->{action} =~ /install|update/ } @{ $plan->{steps} };
            return {
                title  => $title,
                action => phrase('shared.install'),
                text   => [
                    source_text($plan->{source}, $plan->{from}),
                    phrase('ask_to_install_mod.the_app_will_install_or_change'),
                    (map { "- $_->{label}: $_->{action} $_->{version}" } @{ $plan->{steps} }),
                    ($plan->{replace} ? (
                        phrase('other_source.this_replaces_the_installed_version', version => length $plan->{from_version} ? $plan->{from_version} : phrase('shared.unknown')),
                        phrase($plan->{enabled} ? 'ask_to_update_mod.the_mod_stays_enabled_settings_stay_in' : 'ask_to_update_mod.the_mod_stays_disabled_settings_stay_in'),
                        phrase('ask_to_update_mod.changed_and_added_files_are_saved_before_3'),
                    ) : ()),
                    (@needed ? phrase('shared.total_download_size_about_mb_mib_from', mb => $mb) : ()),
                    (@{ $plan->{ask_enable} } ? (
                        phrase('shared.these_disabled_mods_would_be_enabled_list', list => join(', ', map { display_name($_) } @{ $plan->{ask_enable} }))
                    ) : ()),
                    (@{ $plan->{missing} } ? (phrase('other_source.these_needed_mods_are_not_on_thunderstore'), map { '- ' . display_name($_) } @{ $plan->{missing} }) : ()),
                    (@{ $plan->{warnings} } ? (phrase('shared.warnings'), map { "- $_" } @{ $plan->{warnings} }) : ()),
                    phrase('other_source.the_compatibility_list_does_not_apply'),
                    phrase('other_source.each_package_is_checked_again'),
                ],
            };
        },
        run => sub { run_install_mod($state, $_[0], $finally) },
    );
}

sub ask_to_remove_mod {
    my ($state, $mod) = @_;
    ask($state,
        plan => sub {
            die phrase('shared.close_hades_ii_before_you_remove_mods') . "\n" if game_running();
            die phrase('ask_to_remove_mod.finish_or_undo_the_earlier_change_before_5') . "\n"
                if $state->{change} || $state->{changing};
            return plan_remove_mods(
                mod => $mod,
                root => $state->{root},
                mods => $state->{mods} || {},
                records => $state->{records} || {},
            );
        },
        question => sub {
            my ($plan) = @_;
            my @others = grep { $_ ne $mod } @{ $plan->{remove} };
            my @buttons = (
                { id => 'cancel', label => phrase('shared.cancel') },
                { id => 'remove_mod', label => phrase('ask_to_remove_mod.remove_mod'), run => sub { remove_one_mod($state, $_[0]) } },
            );
            push @buttons, { id => 'remove_all', label => phrase('ask_to_remove_mod.remove_all'), run => sub { remove_mods_now($state, $_[0]) } }
                if @others;
            return {
                title => phrase('title.remove_name', name => display_name($mod)),
                text => @others ? [
                    phrase('ask_to_remove_mod.removing_this_mod_will_disable_the_following'),
                    (map { '- ' . display_name($_) } @others),
                    '',
                    phrase('ask_to_remove_mod.if_you_want_to_also_remove_these'),
                ] : [],
                buttons => \@buttons,
            };
        },
    );
}

# Removes only this mod. The enabled mods that need it cannot work without it, so the app disables them first.
sub remove_one_mod {
    my ($state, $plan) = @_;
    my $mod = $plan->{mod};
    my $remove = { %$plan, remove => [$mod], suggest => [] };
    my @enabled = grep { $_ ne $mod && ($state->{mods}{$_} || '') eq 'on' } @{ $plan->{remove} };
    if (!@enabled || ($state->{mods}{$mod} || '') ne 'on') {
        remove_mods_now($state, $remove);
        return;
    }
    my $where = { map { $_ => $state->{$_} } qw(root data_root) };
    start_change($state,
        text => phrase('title.remove_name', name => display_name($mod)),
        plan => sub { return toggle_options($where, plan_toggle($where, $mod, 'disable')) },
        done => sub {
            my ($result) = @_;
            check_mods($state);
            return if $result->{status} ne 'complete' || @{ $result->{kept} || [] };
            remove_mods_now($state, $remove);
        },
        failed => sub {
            my ($error) = @_;
            check_mods($state);
            show_message($state, phrase('title.remove_name', name => display_name($mod)), clean($error));
        },
    );
}

# Removes the mods in the plan now, then updates the records and the list.
sub remove_mods_now {
    my ($state, $plan) = @_;
    my $ok = eval {
        apply_remove_mods(
            plan => $plan,
            root => $state->{root},
            data_root => $state->{data_root},
            mods => inspect_mods($state->{root}, $state->{records} || {}),
            records => $state->{records} || {},
        );
        1;
    };
    if (!$ok) {
        my $error = $@;
        check_mods($state);
        show_message($state, phrase('title.remove_name', name => display_name($plan->{mod})), clean($error));
        return;
    }
    # Drop records for removed mods; keep config-only leftovers visible via inspect.
    change_records($state, sub {
        my ($records) = @_;
        my %new = %$records;
        delete $new{$_} for @{ $plan->{remove} };
        return \%new;
    });
    check_mods($state);
    update_lists($state);
}

# The update plan for one installed mod, from what the app knows now. Dies with the reason.
sub mod_update_plan {
    my ($state, $mod, $download_old) = @_;
    die phrase('shared.close_hades_ii_before_you_update_mods') . "\n" if game_running();
    die phrase('ask_to_update_mod.finish_or_undo_the_earlier_change_before_7') . "\n"
        if $state->{change} || $state->{changing};
    my @packages = map { $_->{package} } grep { $_->{package} && !$_->{local} } @{ $state->{all} || [] };
    return plan_update_mod(
        mod => $mod,
        packages => \@packages,
        mods => $state->{mods} || {},
        records => $state->{records} || {},
        compatibility => ($state->{info}{compatibility} || {})->{data},
        download_old => $download_old,
    );
}

sub ask_to_update_mod {
    my ($state, $opts) = @_;
    my $mod = $opts->{mod};
    ask($state,
        plan => sub { return mod_update_plan($state, $mod, $opts->{download_old}) },
        question => sub {
            my ($plan) = @_;
            my $mb = sprintf '%.1f', ($plan->{bytes} || 0) / (1024 * 1024);
            return {
                title => phrase('title.update_name', name => display_name($mod)),
                action => phrase('shared.update'),
                text => [
                    phrase('ask_to_update_h2macmods.current_version_from_version_new_version_to', value => scalar(($plan->{from_version} || phrase('shared.unknown'))), to => scalar(($plan->{to_version} || phrase('shared.unknown')))),
                    $plan->{enabled}
                        ? phrase('ask_to_update_mod.the_mod_stays_enabled_settings_stay_in')
                        : phrase('ask_to_update_mod.the_mod_stays_disabled_settings_stay_in'),
                    phrase('shared.thunderstore_will_see_downloads_of'),
                    (map { "- $_" } @{ $plan->{thunderstore_sees} || [] }),
                    phrase('shared.total_download_size_about_mb_mib_from', mb => $mb),
                    (@{ $plan->{ask_enable} } ? (
                        phrase('shared.these_disabled_mods_would_be_enabled_list', list => join(', ', map { display_name($_) } @{ $plan->{ask_enable} }))
                    ) : ()),
                    (@{ $plan->{notes} } ? (@{ $plan->{notes} }) : ()),
                    (@{ $plan->{warnings} } ? (phrase('shared.warnings'), map { "- $_" } @{ $plan->{warnings} }) : ()),
                    phrase('ask_to_update_mod.changed_and_added_files_are_saved_before_3'),
                    phrase('shared.cancel_is_selected_first'),
                ],
            };
        },
        run => sub {
            my ($plan) = @_;
            start_work($state,
                busy => 1,
                work => sub {
                    my ($report) = @_;
                    return install_downloaded_packages(state => $state, plan => $plan, report => $report);
                },
                done => sub {
                    my ($result) = @_;
                    check_mods($state);
                    my $saved = $result && $result->{saved_old} ? phrase('ask_to_update_mod.the_old_version_is_saved_for_comparison') : '';
                },
                failed => sub { },
            );
        },
    );
}

sub ask_to_toggle {
    my ($state, $mod, $action) = @_;
    my $where = { map { $_ => $state->{$_} } qw(root data_root) };
    my ($word, $past) = $action eq 'enable' ? ('Enable', 'Enabled') : ('Disable', 'Disabled');
    my $shown = display_name($mod);
    ask($state,
        plan => sub {
            # These can be put right first, so say so before showing a plan.
            die "$state->{change}{text}\n" if $state->{change} && $state->{change}{kind} =~ /^(?:stuck|error)$/;
            return plan_toggle($where, $mod, $action);
        },
        question => sub {
            my ($plan) = @_;
            my @others = map { '  ' . display_name($_) } @{ $plan->{others} };
            my $count  = count_mods(scalar @others);
            my @also   = $action eq 'enable'
                ? (@others ? (phrase('ask_to_toggle.this_also_enables_count_that_it_needs', count => $count), @others) : (phrase('ask_to_toggle.this_does_not_enable_other_mods')))
                : (@others ? (phrase('ask_to_toggle.this_also_disables_count_that_cannot_work', count => $count), @others) : (phrase('ask_to_toggle.this_does_not_disable_other_mods')));
            return {
                title  => "$word $shown?",
                text   => [
                    @also, '',
                    ($action eq 'disable'
                        ? (phrase('ask_to_toggle.warning_if_a_save_uses_these_mods'), '')
                        : ()),
                    (map { (phrase('shared.warning_value', value => $_), '') } @{ $plan->{warnings} }),
                    phrase('ask_to_toggle.this_change_does_not_download_files_or'),
                ],
                action => $word,
            };
        },
        run => sub {
            my ($plan) = @_;
            my @others = @{ $plan->{others} };
            start_change($state,
                text => "$word $shown",
                plan => sub { return toggle_options($where, $plan) },
                done => sub {
                    my ($result) = @_;
                    return if $result->{status} ne 'complete' || length $result->{message} || @{ $result->{kept} };
                },
                failed => sub {
                    my ($error) = @_;
                    # Show the new plan, but never in place of a different question.
                    ask_to_toggle($state, $mod, $action) if index($error, phrase('toggle_options.the_plan_changed_the_app_did_not')) == 0 &&!$state->{dialog} && !$state->{quit} && !$state->{quit_after};
                },
            );
        },
    );
}

