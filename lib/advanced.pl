# ---- Advanced ----

# The Advanced question. Its buttons are as wide as the question, one on each line.
sub open_advanced {
    my ($state) = @_;
    ask($state,
        default  => 'backup',
        plan     => sub { return { advanced => 1 } },
        question => sub {
            return {
                title   => phrase('home.advanced'),
                text    => [],
                stack   => 1,
                buttons => [
                    { id => 'backup', label => phrase('advanced.back_up_saves'), run => sub { back_up_saves($state) } },
                    { id => 'backups', label => phrase('advanced.open_save_backups_folder'), run => sub { view_save_backups($state) } },
                    { id => 'folder', label => phrase('advanced.open_mod_folder'), run => sub { open_mod_folder($state) } },
                    is_our_shortcut(desktop_shortcut_path())
                        ? { id => 'shortcut', label => phrase('advanced.remove_desktop_shortcut'), run => sub { remove_shortcut($state) } }
                        : { id => 'shortcut', label => phrase('advanced.create_desktop_shortcut'), run => sub { create_shortcut($state) } },
                    path_line_file()
                        ? { id => 'path', label => phrase('advanced.remove_h2macmods_from_path'), run => sub { remove_app_from_path($state) } }
                        : { id => 'path', label => phrase('advanced.add_h2macmods_to_path'), run => sub { add_app_to_path($state) } },
                    { id => 'reinstall', label => phrase('plan_library_change.reinstall_hell2pomegranate'), run => sub { reinstall_loader($state) } },
                    { id => 'uninstall', label => phrase('advanced.uninstall_mod_loader_and_all_mods'), run => sub { ask_to_uninstall_all($state) } },
                    { id => 'cancel', label => phrase('shared.cancel') },
                ],
            };
        },
    );
}

sub back_up_saves {
    my ($state) = @_;
    my $title = phrase('advanced.back_up_saves');
    return show_message($state, $title, phrase('shared.close_hades_ii_before_you_back_up')) if game_running();
    start_work($state,
        busy   => 1,
        work   => sub { return make_save_backup(data_root => $state->{data_root}) },
        done   => sub { show_message($state, $title, phrase('back_up_saves.the_app_saved_the_backup_in_path', path => display_name($_[0]{path}))) },
        failed => sub { show_message($state, $title, $_[0]) },
    );
}

sub view_save_backups {
    my ($state) = @_;
    eval { open_path(save_backups_root($state->{data_root})); 1 }
        or show_message($state, phrase('advanced.open_save_backups_folder'), $@);
}

# Opens the Hell2Pomegranate folder in Finder. Its logs are at the top, so LogOutput.log is selected, and a user can
# send it with a problem report. Hell2Pomegranate always uses this folder, also when H2_MOD_ROOT is set.
sub open_mod_folder {
    my ($state) = @_;
    my $log = "$LOADER_ROOT/LogOutput.log";
    my $ok = eval {
        if (-d $LOADER_ROOT && !-l $LOADER_ROOT && -f $log && !-l $log) {
            system($COMMANDS{open}, '-R', $log) == 0 or die phrase('open_path.cannot_open_path', path => $LOADER_ROOT) . "\n";
        }
        else {
            open_path($LOADER_ROOT);
        }
        1;
    };
    show_message($state, phrase('advanced.open_mod_folder'), $@) if !$ok;
}

sub create_shortcut {
    my ($state) = @_;
    my $title = phrase('advanced.create_desktop_shortcut');
    my $result = eval { make_desktop_shortcut() };
    return show_message($state, $title, $@) unless $result;
    my $path = display_name(desktop_shortcut_path());
    show_message($state, $title, $result eq 'made'
        ? phrase('create_shortcut.the_app_made_a_shortcut_at_path', path => $path)
        : phrase('create_shortcut.the_shortcut_is_already_at_path', path => $path));
}

sub add_app_to_path {
    my ($state) = @_;
    my $title = phrase('advanced.add_h2macmods_to_path');
    my $result = eval { add_to_path() };
    return show_message($state, $title, $@) unless $result;
    # The PATH line that the app can remove shows Remove instead, so another setting put the folder on PATH.
    return show_message($state, $title, phrase('add_app_to_path.h2macmods_is_already_on_path')) if $result->{result} eq 'exists';
    my @text = (phrase('add_app_to_path.the_app_added_the_path_line_to', path => display_name($result->{file})));
    push @text, phrase('add_app_to_path.a_copy_of_the_earlier_file_is', path => display_name($result->{backup})) if $result->{backup};
    push @text, phrase('add_app_to_path.open_a_new_terminal_window_and_type');
    show_message($state, $title, join(' ', @text));
}

sub remove_shortcut {
    my ($state) = @_;
    my $title = phrase('advanced.remove_desktop_shortcut');
    eval { remove_desktop_shortcut(); 1 } or return show_message($state, $title, $@);
    show_message($state, $title, phrase('remove_shortcut.the_app_removed_the_shortcut_at', path => display_name(desktop_shortcut_path())));
}

sub remove_app_from_path {
    my ($state) = @_;
    my $title = phrase('advanced.remove_h2macmods_from_path');
    my $result = eval { remove_from_path() };
    return show_message($state, $title, $@) unless $result;
    show_message($state, $title, join ' ',
        phrase('remove_app_from_path.the_app_removed_the_path_line', path => display_name($result->{file})),
        phrase('add_app_to_path.a_copy_of_the_earlier_file_is', path => display_name($result->{backup})),
        phrase('remove_app_from_path.the_change_applies_to_new_terminal'));
}

# The release that the update button offers, or undef.
sub app_update {
    my ($state) = @_;
    my $data = ($state->{info}{app} || {})->{data} or return undef;
    return eval { app_update_release($data, $APP_VERSION, skipped_app_version($state->{data_root})) };
}

sub app_update_items {
    my ($state) = @_;
    my $release = app_update($state) or return ();
    return {
        id   => 'update',
        text => phrase('app_update_items.update_available_version', version => $release->{version}),
        tint => 'update',
        run  => sub { ask_to_update_app($state) },
    };
}

# Never automatic (APP-08). Only the copy in ~/.local/bin updates itself (APP-11).
sub ask_to_update_app {
    my ($state) = @_;
    my $release = app_update($state) or return;
    my $title = phrase('ask_to_update_app.update_h2macmods');
    my $target = installed_app_path();
    my $installed = -f $target && !-l $target && running_app_path($target) eq ($state->{running_path} // running_app_path());
    return show_message($state, $title, phrase('ask_to_update_app.this_copy_cannot_update_itself', version => $release->{version}))
        unless $installed;
    return show_message($state, $title, phrase('ask_to_update_app.close_hades_ii_before_you_update')) if game_running();
    return show_message($state, $title, phrase('shared.finish_or_undo_the_earlier_change_before'))
        if $state->{change} || $state->{changing};
    ask($state,
        plan     => sub { return { update => $release->{version} } },
        question => sub {
            return {
                title  => phrase('ask_to_update_app.update_h2macmods_from_to', from => $APP_VERSION, to => $release->{version}),
                text   => [],
                action => phrase('shared.update'),
            };
        },
        run => sub { run_app_update($state, $release, $target) },
    );
}

sub run_app_update {
    my ($state, $release, $target) = @_;
    my $title = phrase('ask_to_update_app.update_h2macmods');
    start_work($state,
        busy   => 1,
        work   => sub { return update_app_file(release => $release, data_root => $state->{data_root}, target => $target, report => $_[0]) },
        # Start the new app. It shows its version (APP-08).
        done   => sub { $state->{restart} = $target; $state->{quit} = 1 },
        failed => sub { show_message($state, $title, join "\n", $_[0], phrase('run_app_update.the_app_did_not_change')) },
    );
}

