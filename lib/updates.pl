# ---- Updates of Hell2Pomegranate and mods, from one Home button ----

# A Hell2Pomegranate release that is newer than the installed one, or nothing. A local build is never updated.
sub loader_update {
    my ($state) = @_;
    my $libraries = $state->{libraries} or return;
    return unless ($libraries->{state} || '') eq 'installed' && $libraries->{can_change};
    my $now = $libraries->{h2macos_version};
    return unless is_text($now) && parse_version($now);
    my $release = eval { select_loader_release(($state->{info}{tested} || {})->{data}, $APP_VERSION) } or return;
    return compare_versions($release->{version}, $now) > 0 ? $release : undef;
}

# True if the saved Thunderstore list has a newer version of an installed mod. This is the same test as the
# Update button on the mod card, so it includes a version that the app cannot confirm.
sub mod_has_update {
    my ($state, $mod, $latest) = @_;
    my $status = ($state->{mods} || {})->{$mod};
    return 0 if !$status || status_problem($status) || is_hell2modding($mod) || !defined $latest;
    return update_status(($state->{records} || {})->{$mod}, $latest) =~ /\A(?:update|maybe)\z/ ? 1 : 0;
}

# The newest Thunderstore version of each mod in the saved list.
sub latest_versions {
    my ($state) = @_;
    return { map { ($_->{package}{full_name} => $_->{version}) } grep { $_->{package} && !$_->{local} } @{ $state->{all} || [] } };
}

# What the Home update button offers: { loader => release or undef, mods => [names, in name order] }.
sub pending_updates {
    my ($state) = @_;
    my $latest = latest_versions($state);
    my @mods = sort { lc display_name($a) cmp lc display_name($b) || $a cmp $b }
        grep { mod_has_update($state, $_, $latest->{$_}) } keys %{ $state->{mods} || {} };
    return { loader => scalar(loader_update($state)), mods => \@mods };
}

# The last part of the phrase keys for the update button and its question. Empty if there is nothing to update.
sub updates_kind {
    my ($found) = @_;
    return $found->{loader} ? (@{ $found->{mods} } ? 'hell2pomegranate_and_mods' : 'hell2pomegranate')
        : @{ $found->{mods} } ? 'mods' : '';
}

# The button label and the question title for each kind of update.
my %UPDATES_TEXT = (
    hell2pomegranate_and_mods => ['update_items.update_hell2pomegranate_and_mods', 'ask_to_update_all.update_hell2pomegranate_and_mods'],
    hell2pomegranate          => ['update_items.update_hell2pomegranate', 'ask_to_update_all.update_hell2pomegranate'],
    mods                      => ['update_items.update_mods', 'ask_to_update_all.update_mods'],
);

sub update_items {
    my ($state) = @_;
    my $kind = updates_kind(pending_updates($state)) or return ();
    return { id => 'updates', text => phrase($UPDATES_TEXT{$kind}[0]), tint => 'update', run => sub { ask_to_update_all($state) } };
}

# The plan for the question. Each mod has its own plan now, so a problem shows before anything changes.
sub updates_plan {
    my ($state) = @_;
    die phrase('shared.close_hades_ii_before_you_update_mods') . "\n" if game_running();
    die phrase('shared.finish_or_undo_the_earlier_change_before') . "\n" if $state->{change} || $state->{changing};
    my $found = pending_updates($state);
    my (@mods, @warnings, %seen, %enable);
    for my $mod (@{ $found->{mods} }) {
        my $plan = eval { mod_update_plan($state, $mod) }
            or die phrase('apply_update_mod.cannot_update_name_error', name => display_name($mod), error => clean($@)) . "\n";
        push @mods, { mod => $mod, from => $plan->{from_version}, to => $plan->{to_version} };
        push @warnings, grep { !$seen{$_}++ } @{ $plan->{warnings} || [] };
        $enable{$_} = 1 for @{ $plan->{ask_enable} || [] };
    }
    return {
        kind => updates_kind($found), loader => $found->{loader} ? $found->{loader}{version} : undef,
        mods => \@mods, warnings => \@warnings, enable => [sort keys %enable],
    };
}

sub ask_to_update_all {
    my ($state) = @_;
    my $plan = eval { updates_plan($state) };
    return show_message($state, phrase('update_items.update_mods'), $@) if !$plan;
    return if !$plan->{kind};
    ask($state,
        plan     => sub { return updates_plan($state) },
        question => sub {
            my ($plan) = @_;
            my $unknown = phrase('shared.unknown');
            return {
                title  => phrase($UPDATES_TEXT{ $plan->{kind} }[1]),
                text   => [
                    (map { phrase('ask_to_update_all.name_from_to', name => display_name($_->{mod}),
                        from => length $_->{from} ? $_->{from} : $unknown, to => $_->{to} // $unknown) } @{ $plan->{mods} }),
                    (@{ $plan->{enable} } ? ('', phrase('shared.these_disabled_mods_would_be_enabled_list',
                        list => join(', ', map { display_name($_) } @{ $plan->{enable} }))) : ()),
                    (@{ $plan->{warnings} } ? ('', phrase('shared.warnings'), map { "- $_" } @{ $plan->{warnings} }) : ()),
                ],
                action => phrase('shared.update'),
            };
        },
        run => sub { run_updates($state, $_[0]) },
    );
}

# Hell2Pomegranate first, and then one mod at a time, each with its own new plan. The records are read again after
# each mod. If a step fails, the app stops and shows why. A mod that is current by then is skipped.
sub run_updates {
    my ($state, $plan) = @_;
    my $title = phrase($UPDATES_TEXT{ $plan->{kind} }[0]);
    my @mods = map { $_->{mod} } @{ $plan->{mods} };
    return run_next_update($state, $title, \@mods) if !$plan->{loader};
    my $loader = eval { check_loader_change($state); loader_plan($state, 'reinstall') }
        or return show_message($state, $title, $@);
    my $after = sub { check_change($state); start_library_examine($state, force => 1) };
    start_work($state,
        busy   => 1,
        work   => sub { install_loader(data_root => $state->{data_root}, loader => $loader, action => 'reinstall', report => $_[0]); return 1 },
        done   => sub { $after->(); run_next_update($state, $title, \@mods) },
        failed => sub { my ($error) = @_; $after->(); show_message($state, $title, $error) },
    );
}

# Updates the first mod in @$mods, and then the next one when it is complete.
sub run_next_update {
    my ($state, $title, $mods) = @_;
    my $mod = shift @$mods;
    return if !defined $mod;
    return run_next_update($state, $title, $mods) if !mod_has_update($state, $mod, latest_versions($state)->{$mod});
    my $stop = sub { show_message($state, $title, phrase('apply_update_mod.cannot_update_name_error', name => display_name($mod), error => clean($_[0]))) };
    my $update = eval { mod_update_plan($state, $mod) } or return $stop->($@);
    start_work($state,
        busy   => 1,
        work   => sub { return install_downloaded_packages(state => $state, plan => $update, report => $_[0]) },
        done   => sub { check_mods($state); run_next_update($state, $title, $mods) },
        failed => sub { my ($error) = @_; check_mods($state); $stop->($error) },
    );
}

# The checks before the app changes Hell2Pomegranate from Advanced. Dies with the reason.
sub check_loader_change {
    my ($state) = @_;
    die phrase('check_loader_change.close_hades_ii_before_you_change_the') . "\n" if game_running();
    die phrase('shared.finish_or_undo_the_earlier_change_before') . "\n" if $state->{change} || $state->{changing};
}

sub reinstall_loader {
    my ($state) = @_;
    my $title = phrase('plan_library_change.reinstall_hell2pomegranate');
    my $loader = eval { check_loader_change($state); loader_plan($state, 'reinstall') }
        or return show_message($state, $title, $@);
    my $after = sub { check_change($state); start_library_examine($state, force => 1) };
    start_work($state,
        busy   => 1,
        work   => sub { install_loader(data_root => $state->{data_root}, loader => $loader, action => 'reinstall', report => $_[0]); return 1 },
        done   => sub { $after->(); show_message($state, $title, phrase('reinstall_loader.hell2pomegranate_is_installed_again')) },
        failed => sub { my ($error) = @_; $after->(); show_message($state, $title, $error) },
    );
}

# What Remove H2MacMods and Hell2Pomegranate in Advanced removes: Hell2Pomegranate if it is installed, each installed
# mod, the installed app and its previous copy, the Desktop shortcut, and the PATH line that the installer or the app
# added. The app data stays, because it has the save backups.
sub uninstall_all_plan {
    my ($state) = @_;
    check_loader_change($state);
    my $loader = (($state->{libraries} || {})->{state} || '') eq 'not_installed' ? undef : loader_plan($state, 'remove');
    my $mods = $state->{mods} || {};
    my @remove = sort { lc $a cmp lc $b || $a cmp $b } grep { $mods->{$_} && !status_problem($mods->{$_}) } keys %$mods;
    my $app = installed_app_path();
    return {
        loader    => $loader,
        remove    => \@remove,
        app       => -e $app || -l $app ? 1 : 0,
        this_copy => is_installed_copy($state),
        shortcut  => find_desktop_shortcut(),
        path_files => path_line_files(),
    };
}

sub ask_to_uninstall_all {
    my ($state) = @_;
    my $title = phrase('advanced.remove_h2macmods_and_hell2pomegranate');
    eval { uninstall_all_plan($state); 1 } or return show_message($state, $title, $@);
    ask($state,
        plan     => sub { return uninstall_all_plan($state) },
        question => sub {
            return {
                title   => phrase('ask_to_uninstall_all.remove_h2macmods_and_hell2pomegranate'),
                text    => [phrase('ask_to_uninstall_all.this_removes_hell2pomegranate_all_mods_and'),
                    phrase('ask_to_uninstall_all.then_it_removes_the_app'),
                    phrase('ask_to_uninstall_all.the_config_files_and_the_app_data_stay')],
                buttons => [
                    { id => 'cancel', label => phrase('shared.cancel') },
                    { id => 'confirm', label => phrase('mod_card_question.uninstall') },
                    { id => 'settings', label => phrase('ask_to_uninstall_all.uninstall_and_remove_settings'),
                        run => sub { run_uninstall_all($state, { %{ $_[0] }, settings => 1 }) } },
                ],
            };
        },
        run => sub { run_uninstall_all($state, $_[0]) },
    );
}

# Removes the app, the shortcut, and the PATH line after Hell2Pomegranate and the mods. A problem with one of them
# does not stop the others. The result tells what to do by hand.
sub remove_app_parts {
    my ($plan) = @_;
    my %result;
    my $app = eval { remove_installed_app() };
    $app ? ($result{app} = $app) : ($result{app_error} = $@);
    if ($plan->{shortcut}) {
        my $path = eval { remove_desktop_shortcut() };
        $path ? ($result{shortcut} = $path) : ($result{shortcut_error} = $@);
    }
    for my $file (@{ $plan->{path_files} || [] }) {
        my $path = eval { remove_from_path($file) };
        $path ? push(@{ $result{path} }, $path) : push(@{ $result{path_errors} }, { file => $file, error => $@ });
    }
    return \%result;
}

# The text after Remove H2MacMods and Hell2Pomegranate: what the app removed, and what to do by hand.
sub uninstall_all_message {
    my ($state, $plan, $result) = @_;
    my @lines = (phrase('run_uninstall_all.the_app_removed_the_mod_loader_and'));
    push @lines, phrase('run_uninstall_all.the_settings_are_now_in_path', path => display_name($result->{settings}))
        if defined $result->{settings};
    my $app = installed_app_path();
    if ($result->{app_error}) {
        push @lines, $result->{app_error} =~ s/\n+\z//r, phrase('uninstall_all_message.delete_path_yourself', path => display_name($app));
    }
    elsif (@{ $result->{app} || [] }) {
        push @lines, phrase('uninstall_all_message.removed_the_app_at_path', path => display_name($app));
    }
    push @lines, phrase('uninstall_all_message.this_copy_stays_at_path', path => display_name($state->{running_path} // running_app_path()))
        unless $plan->{this_copy};
    if ($result->{shortcut}) {
        push @lines, phrase('remove_shortcut.the_app_removed_the_shortcut_at', path => display_name($result->{shortcut}));
    }
    elsif ($result->{shortcut_error}) {
        push @lines, $result->{shortcut_error} =~ s/\n+\z//r;
    }
    elsif (-e desktop_shortcut_path() || -l desktop_shortcut_path()) {
        push @lines, phrase('uninstall_all_message.the_file_at_path_is_not_the_shortcut', path => display_name(desktop_shortcut_path()));
    }
    for my $path (@{ $result->{path} || [] }) {
        push @lines, join ' ',
            phrase('remove_app_from_path.the_app_removed_the_path_line', path => display_name($path->{file})),
            phrase('add_app_to_path.a_copy_of_the_earlier_file_is', path => display_name($path->{backup}));
    }
    for my $problem (@{ $result->{path_errors} || [] }) {
        push @lines, $problem->{error} =~ s/\n+\z//r,
            phrase('uninstall_all_message.to_remove_it_yourself_delete_these_lines', path => display_name($problem->{file})),
            $PATH_LINE_LABEL, $PATH_LINE;
    }
    push @lines, phrase($result->{opened} ? 'uninstall_all_message.the_app_data_folder_is_open_in_finder'
        : 'uninstall_all_message.the_app_data_stays_in_path', path => display_name($state->{data_root}));
    push @lines, phrase('uninstall_all_message.h2macmods_closes_when_you_close_this') if $plan->{this_copy} && @{ $result->{app} || [] };
    return join "\n", @lines;
}

sub run_uninstall_all {
    my ($state, $plan) = @_;
    my $title = phrase('advanced.remove_h2macmods_and_hell2pomegranate');
    my $after = sub {
        check_change($state);
        # Drop the records of the mods that are gone. Records of mods that are still there stay.
        my $now = inspect_mods($state->{root}, $state->{records} || {});
        change_records($state, sub {
            my ($records) = @_;
            my %new = %$records;
            delete $new{$_} for grep { !$now->{$_} } @{ $plan->{remove} };
            return \%new;
        });
        check_mods($state);
        update_lists($state);
        start_library_examine($state, force => 1) if $plan->{loader};
    };
    start_work($state,
        busy   => 1,
        work => sub {
            my ($report) = @_;
            install_loader(data_root => $state->{data_root}, loader => $plan->{loader}, action => 'remove', report => $report)
                if $plan->{loader};
            apply_remove_mods(
                plan => { mod => '', remove => $plan->{remove} },
                root => $state->{root},
                data_root => $state->{data_root},
                mods => inspect_mods($state->{root}, $state->{records} || {}),
                records => $state->{records} || {},
            ) if @{ $plan->{remove} };
            my $settings = $plan->{settings} ? move_settings_aside($state->{root}, $state->{data_root}) : undef;
            # The app goes last. If a step before fails, the app is still there to try again.
            return { %{ remove_app_parts($plan) }, settings => $settings };
        },
        done => sub {
            my ($result) = @_;
            $after->();
            # The app data stays, so the user can decide. Finder shows it. If Finder cannot open, the message gives the path.
            $result->{opened} = eval { open_path($state->{data_root}) } ? 1 : 0;
            # The installed copy that runs now is gone, so the app closes after the message.
            my $close = $plan->{this_copy} && @{ $result->{app} || [] };
            show_message($state, $title, uninstall_all_message($state, $plan, $result),
                $close ? (closed => sub { request_quit($state) }) : ());
        },
        failed => sub { my ($error) = @_; $after->(); show_message($state, $title, $error) },
    );
}

# Moves everything in the config folder of the mods into a new folder in the app data, so that no mod finds its
# settings again. It does not delete them. Returns the new folder, or undef if there were no settings.
sub move_settings_aside {
    my ($root, $data_root) = @_;
    my $config = "$root/config";
    my @info = lstat $config or return;
    die phrase('move_settings_aside.the_settings_folder_is_not_a_folder', path => $config) . "\n" if -l _ || !-d _;
    opendir my $dh, $config or die phrase('shared.cannot_read_path_error', path => $config, error => $!) . "\n";
    my @names = grep { $_ ne '.' && $_ ne '..' } readdir $dh;
    closedir $dh;
    return if !@names;
    private_folder($data_root);
    my $top = private_folder("$data_root/removed-settings");
    my ($sec, $min, $hour, $day, $month, $year) = localtime;
    my $stamp = sprintf '%04d-%02d-%02d %02d-%02d-%02d', $year + 1900, $month + 1, $day, $hour, $min, $sec;
    my $dest = "$top/$stamp";
    my $n = 0;
    $dest = "$top/$stamp " . ++$n while -e $dest || -l $dest;
    mkdir $dest, 0700 or die phrase('shared.cannot_make_path_error', path => $dest, error => $!) . "\n";
    # rename moves a link itself, never what it points to.
    for my $name (sort @names) {
        rename "$config/$name", "$dest/$name"
            or die phrase('move_settings_aside.cannot_move_the_settings_name_error', name => $name, error => $!) . "\n";
    }
    return $dest;
}

