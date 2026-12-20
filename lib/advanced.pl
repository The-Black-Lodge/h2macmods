# ---- Advanced ----

# The Advanced question. Its buttons are as wide as the question, one on each line. Saves and Misc open their own
# question in the same form.
sub open_advanced {
    my ($state) = @_;
    advanced_question($state, phrase('home.advanced'), 'saves',
        { id => 'saves', label => phrase('advanced.saves'), run => sub { open_saves($state) } },
        { id => 'misc', label => phrase('advanced.misc'), run => sub { open_misc($state) } },
        { id => 'reinstall', label => phrase('plan_library_change.reinstall_hell2pomegranate'), run => sub { reinstall_loader($state) } },
        { id => 'uninstall', label => phrase('advanced.remove_h2macmods_and_hell2pomegranate'), run => sub { ask_to_uninstall_all($state) } },
    );
}

sub open_saves {
    my ($state) = @_;
    advanced_question($state, phrase('advanced.saves'), 'backup',
        { id => 'backup', label => phrase('advanced.back_up_saves'), run => sub { back_up_saves($state) } },
        { id => 'backups', label => phrase('advanced.open_save_backups_folder'), run => sub { view_save_backups($state) } },
    );
}

sub open_misc {
    my ($state, $default) = @_;
    my $help = !app_flag($state->{data_root}, 'hide_browse_help');
    advanced_question($state, phrase('advanced.misc'), $default // 'folder',
        { id => 'folder', label => phrase('advanced.open_mod_folder'), run => sub { open_mod_folder($state) } },
        find_desktop_shortcut()
            ? { id => 'shortcut', label => phrase('advanced.remove_desktop_shortcut'), run => sub { remove_shortcut($state) } }
            : { id => 'shortcut', label => phrase('advanced.create_desktop_shortcut'), run => sub { create_shortcut($state) } },
        path_line_file()
            ? { id => 'path', label => phrase('advanced.remove_h2macmods_from_path'), run => sub { remove_app_from_path($state) } }
            : { id => 'path', label => phrase('advanced.add_h2macmods_to_path'), run => sub { add_app_to_path($state) } },
        { id => 'browse_help', label => phrase($help ? 'advanced.show_mod_browser_help_checked' : 'advanced.show_mod_browser_help'),
            run => sub { toggle_browse_help($state, $help) } },
    );
}

# Turns the mod browser help on or off. When it is on again, it shows the next time the user opens the browser.
sub toggle_browse_help {
    my ($state, $hide) = @_;
    my $done = eval { set_app_flag($state->{data_root}, 'hide_browse_help', $hide); 1 };
    $state->{browse_help_shown} = 0 if !$hide;
    open_misc($state, 'browse_help');
    show_message($state, phrase('advanced.misc'), clean($@)) if !$done;
}

# A question with one button on each line, then Cancel.
sub advanced_question {
    my ($state, $title, $default, @buttons) = @_;
    ask($state,
        default  => $default,
        plan     => sub { return { advanced => $title } },
        question => sub {
            return { title => $title, text => [], stack => 1, buttons => [@buttons, { id => 'cancel', label => phrase('shared.cancel') }] };
        },
    );
}

# ---- Profiles ----

# Reads which profile is in use, for Home and the Profiles question. It never dies.
sub refresh_profile {
    my ($state) = @_;
    my $status = eval { profile_status($state->{data_root}, $state->{root}) };
    $state->{profile} = $status || { error => clean($@) };
    $state->{profile}{dev_mode} = dev_mode_status($state->{root}) if $status;
    return $state->{profile};
}

# The text at the top left of Home.
sub profile_label {
    my ($state) = @_;
    my $status = $state->{profile} || refresh_profile($state);
    return phrase('profiles.profile_needs_attention') if $status->{error} || $status->{problem};
    return phrase($status->{dev_mode} ? 'profiles.profile_name_dev' : 'profiles.profile_name', name => clean(profile_name($status)));
}

# The Profiles question. Changes to profiles wait until other changes are complete.
sub open_profiles {
    my ($state) = @_;
    ask($state,
        default  => 'switch',
        plan     => sub {
            my $status = refresh_profile($state);
            my $problem = $status->{error} || $status->{problem};
            return { problem => $problem } if $problem;
            my $id = $status->{current};
            return {
                current  => $id,
                name     => profile_name($status),
                dev_mode => $status->{dev_mode},
                count    => scalar @{ $status->{profiles}{order} },
            };
        },
        question => sub {
            my ($plan) = @_;
            my $title = phrase('advanced.profiles');
            return { title => $title, text => [$plan->{problem}], buttons => [{ id => 'cancel', label => phrase('show_message.ok') }] }
                if $plan->{problem};
            my @buttons = (
                { id => 'switch', label => phrase('profiles.use_a_different_profile'), run => sub { choose_profile_to_use($state) } },
                { id => 'new', label => phrase('profiles.make_a_new_profile'), run => sub { ask_profile_name($state) } },
                { id => 'rename', label => phrase('profiles.rename_this_profile'), run => sub { ask_profile_name($state, $plan->{current}) } },
                { id => 'remove', label => phrase('profiles.remove_a_profile'), run => sub { choose_profile_to_remove($state) } },
                { id => 'dev', label => phrase('profiles.toggle_dev_mode_for_this_profile'),
                    run => sub { toggle_dev_mode($state, !$plan->{dev_mode}) } },
                { id => 'cancel', label => phrase('shared.cancel') },
            );
            @buttons = grep { $_->{id} !~ /\A(?:switch|remove)\z/ } @buttons if $plan->{count} < 2;
            return {
                title   => $title,
                text    => [
                    phrase('profiles.profile_in_use_name', name => clean($plan->{name})),
                    phrase(!defined $plan->{dev_mode} ? 'profiles.dev_mode_is_not_known'
                        : $plan->{dev_mode} ? 'profiles.dev_mode_is_on' : 'profiles.dev_mode_is_off'),
                    phrase('profiles.dev_mode_loads_local_projects'),
                ],
                stack   => 1,
                buttons => \@buttons,
            };
        },
    );
}

# A question with one button for each profile. %options: title, ids, and choose, which gets the ID.
sub choose_profile {
    my ($state, %options) = @_;
    my $status = $state->{profile};
    ask($state,
        plan     => sub { return { ids => $options{ids} } },
        question => sub {
            return {
                title   => $options{title},
                text    => [],
                stack   => 1,
                buttons => [
                    (map { my $id = $_; { id => "profile-$id", label => clean(profile_name($status, $id)), run => sub { $options{choose}->($id) } } }
                        @{ $options{ids} }),
                    { id => 'cancel', label => phrase('shared.cancel') },
                ],
            };
        },
    );
}

sub other_profiles {
    my ($state) = @_;
    my $status = $state->{profile} || {};
    return grep { $_ ne ($status->{current} // '') } @{ ($status->{profiles} || {})->{order} || [] };
}

# A profile can change while a change runs, so the profile settings wait for it. The message has $title, or Profiles.
sub profiles_busy {
    my ($state, $title) = @_;
    return 0 unless $state->{change} || $state->{changing} || @{ $state->{change_queue} };
    show_message($state, $title // phrase('advanced.profiles'), phrase('shared.finish_or_undo_the_earlier_change_before'));
    return 1;
}

sub choose_profile_to_use {
    my ($state) = @_;
    choose_profile($state,
        title  => phrase('profiles.use_a_different_profile'),
        ids    => [other_profiles($state)],
        choose => sub { switch_profile($state, $_[0]) },
    );
}

# Starts a switch right away. The key line shows it until it is done. The switch is a change, so it is all or
# nothing (MOD-02). If it cannot start, a message gives the reason.
# $after runs when the switch is complete and the profile is in use.
sub switch_profile {
    my ($state, $id, $after) = @_;
    return if profiles_busy($state);
    my $where = { map { $_ => $state->{$_} } qw(root data_root) };
    my $title = phrase('profiles.use_a_different_profile');
    my $plan  = eval { plan_profile_switch($where, $id) } or return show_message($state, $title, $@);
    my $text  = phrase('profiles.switching_profile_to_name', name => clean(profile_name($state->{profile}, $id)));
    start_change($state,
        text   => $text,
        plan   => sub { return profile_switch_options($where, $plan) },
        done   => sub {
            my $status = refresh_profile($state);
            $after->() if $after && ($status->{current} // '') eq $id;
        },
        failed => sub { refresh_profile($state); show_message($state, $title, $_[0]) },
    );
}

# Shows a box for the name while the user types it. Without $id, it makes a new profile and switches to it. For a new
# profile, the question also has a Dev mode check box. Down goes from the box to the buttons, and Up on the first
# button goes back to the box. Esc and Cancel go back to the profiles question.
sub ask_profile_name {
    my ($state, $id) = @_;
    return if profiles_busy($state);
    my $new   = !defined $id;
    my $title = $new ? phrase('profiles.make_a_new_profile') : phrase('profiles.rename_this_profile');
    my $text  = $new ? '' : profile_name($state->{profile}, $id);
    my $dev   = 0;
    open_profiles($state);
    my $back = $state->{dialog};
    my ($show, $type);
    # The reason that the name cannot be used, or undef. Save is gray until the name is correct.
    my $problem = sub {
        return eval { check_profile_name(($state->{profile} || {})->{profiles} || { order => [] }, $text, $id); 1 } ? undef : clean($@);
    };
    my $save = sub {
        return if defined $problem->();
        $state->{dialog} = undef;
        my $made;
        my $done = eval {
            $new ? ($made = create_profile($state->{data_root}, $state->{root}, $text)) : rename_profile($state->{data_root}, $id, $text);
            1;
        };
        my $error = $done ? undef : clean($@);
        refresh_profile($state);
        # A new profile is used immediately. Its dev mode setting is saved after the switch, in its own config folder.
        return switch_profile($state, $made, $dev ? sub { turn_on_dev_mode($state, $title) } : undef) if defined $made;
        open_profiles($state);
        show_message($state, $title, $error) if defined $error;
    };
    $show = sub {
        my ($choice) = @_;
        ask($state,
            previous => $back,
            default  => $choice,
            on_top   => $new ? $type : undef,
            plan     => sub { return { typing => $text, dev => $dev } },
            question => sub {
                my $why = $problem->();
                return {
                    title   => $title,
                    text    => [($new ? phrase('profiles.push_down_to_go_to_dev_mode') : ()), (defined $why ? $why : ())],
                    input   => { label => phrase('column.name'), text => $text },
                    stack   => 1,
                    buttons => [
                        ($new ? { id => 'dev', label => phrase($dev ? 'profiles.dev_mode_checked' : 'profiles.dev_mode_not_checked'),
                            run => sub { $dev = !$dev; $show->('dev') } } : ()),
                        { id => 'save', label => phrase('mod_config.enter_save'), run => $save, off => defined $why },
                        { id => 'cancel', label => phrase('mod_config.esc_cancel') },
                    ],
                };
            },
        );
    };
    $type = sub {
        $show->('save');
        open_field($state, $text, sub { $text = $_[0]; $show->('save') },
            in_dialog => 1,
            prompt    => phrase('profiles.type_the_name_of_the_profile'),
            # Enter does nothing until the name is correct. The typing goes on.
            entered   => sub { $text = $_[0]; defined $problem->() ? $type->() : $save->() },
            canceled  => sub { cancel_dialog($state) },
            ($new ? (down => sub { $text = $_[0]; $show->('dev') }) : ()),
        );
    };
    $type->();
}

# Turns on dev mode for the profile in use, after a new profile is made with Dev mode selected.
sub turn_on_dev_mode {
    my ($state, $title) = @_;
    my $done = eval { set_dev_mode($state->{root}, 1); 1 };
    my $error = $done ? undef : clean($@);
    refresh_profile($state);
    return show_message($state, $title, $error) if defined $error;
    offer_dev_needs($state);
}

sub choose_profile_to_remove {
    my ($state) = @_;
    choose_profile($state,
        title  => phrase('profiles.remove_a_profile'),
        ids    => [other_profiles($state)],
        choose => sub { ask_to_remove_profile($state, $_[0]) },
    );
}

# Removing a profile never deletes its files. They stay in the profile folder.
sub ask_to_remove_profile {
    my ($state, $id) = @_;
    return if profiles_busy($state);
    my $name = clean(profile_name($state->{profile}, $id));
    ask($state,
        plan     => sub { return { remove => $id } },
        question => sub {
            return {
                title  => phrase('profiles.remove_the_profile_name', name => $name),
                text   => [phrase('profiles.h2macmods_removes_name_from_the_list', name => $name), phrase('profiles.its_mods_and_config_files_stay')],
                action => phrase('mod_card_question.uninstall'),
            };
        },
        run => sub {
            my $title = phrase('profiles.remove_the_profile_name', name => $name);
            my $kept = eval { [remove_profile($state->{data_root}, $state->{root}, $id)] };
            my $error = $kept ? undef : clean($@);
            refresh_profile($state);
            return show_message($state, $title, $error) if defined $error;
            show_message($state, $title, defined $kept->[0]
                ? phrase('profiles.the_files_of_name_are_in_path', name => $name, path => display_name($kept->[0]))
                : phrase('profiles.name_had_no_files', name => $name));
        },
    );
}

# Dev mode is a Hell2Pomegranate setting in the config folder of the profile in use.
sub toggle_dev_mode {
    my ($state, $on) = @_;
    return if profiles_busy($state);
    my $done = eval { set_dev_mode($state->{root}, $on); 1 };
    my $error = $done ? undef : clean($@);
    refresh_profile($state);
    open_profiles($state);
    show_message($state, phrase('advanced.profiles'), $error) if defined $error;
    offer_dev_needs($state) if $done && $on;
}

# Looks for the local mods in the Include folders, then offers to install the mods that they need. With $only, it
# offers only the mods that the local mods in that folder need. The search runs as a task, so a large folder does not
# stop the app.
sub offer_dev_needs {
    my ($state, $only) = @_;
    my $root = $state->{root};
    start_work($state,
        busy   => 1,
        work   => sub {
            my @projects = scan_dev_projects([dev_folders($root, 'IncludePaths')], [dev_folders($root, 'ExcludePaths')]);
            return dev_project_needs(\@projects, $only);
        },
        done   => sub { ask_to_install_dev_needs($state, $_[0]) },
        failed => sub { show_message($state, phrase('developer.install_the_needed_mods'), $_[0]) },
    );
}

# ---- Developer options ----

# The Developer options button on Home. It is gray when dev mode is off for the profile in use, and selecting it then
# does nothing. It does not turn dev mode on or off: the Profiles question does that. check_mods reads the profile, so
# this does not read it again.
sub developer_items {
    my ($state) = @_;
    my $text = phrase('developer.developer_options');
    return { id => 'developer', text => $text, error => phrase('developer.turn_on_dev_mode_in_profiles') }
        unless ($state->{profile} || {})->{dev_mode};
    return { id => 'developer', text => $text, run => sub { open_developer_options($state) } };
}

my %DEV_FOLDER_LISTS = (
    IncludePaths => { title => 'developer.include_folders', text => 'developer.include_folders_text' },
    ExcludePaths => { title => 'developer.exclude_folders', text => 'developer.exclude_folders_text' },
);

sub open_developer_options {
    my ($state) = @_;
    my $title = phrase('developer.developer_options');
    ask($state,
        default  => 'IncludePaths',
        plan     => sub { return { developer => profile_name($state->{profile} || refresh_profile($state)) } },
        question => sub {
            my ($plan) = @_;
            return {
                title   => $title,
                text    => [
                    phrase('developer.settings_of_the_profile_name', name => clean($plan->{developer} // '')),
                    phrase('developer.changes_apply_on_game_restart'),
                ],
                stack   => 1,
                buttons => [
                    (map { my $key = $_; { id => $key, label => phrase($DEV_FOLDER_LISTS{$key}{title}), run => sub { open_dev_folders($state, $key) } } }
                        qw(IncludePaths ExcludePaths)),
                    { id => 'source', label => phrase('other_source.install_a_mod_from_a_file'), run => sub { ask_mod_source($state) } },
                    # The same as the Misc button, but Developer options stays open.
                    { id => 'folder', label => phrase('advanced.open_mod_folder'),
                        run => sub { open_developer_options($state); open_mod_folder($state) } },
                    { id => 'cancel', label => phrase('ask_to_quit.close') },
                ],
            };
        },
    );
}

# One folder list: one button for each folder, then Add a folder. A folder opens Change and Remove.
sub open_dev_folders {
    my ($state, $key) = @_;
    my $title = phrase($DEV_FOLDER_LISTS{$key}{title});
    my @folders = eval { dev_folders($state->{root}, $key) };
    if ($@) {
        my $error = clean($@);
        open_developer_options($state);
        return show_message($state, $title, $error);
    }
    # Back, Esc, and q go to Developer options. The plan reads the list again, so a change to the file shows before a
    # button is used.
    open_developer_options($state);
    ask($state,
        previous => $state->{dialog},
        default  => @folders ? 'folder-0' : 'add',
        plan     => sub { return { folders => [dev_folders($state->{root}, $key)] } },
        question => sub {
            my ($plan) = @_;
            my @folders = @{ $plan->{folders} };
            return {
                title   => $title,
                text    => [phrase($DEV_FOLDER_LISTS{$key}{text}), (@folders ? () : phrase('developer.there_are_no_folders_in_the_list'))],
                stack   => 1,
                buttons => [
                    (map { my $at = $_; { id => "folder-$at", label => clean($folders[$at]), run => sub { open_dev_folder($state, $key, $at) } } }
                        0 .. $#folders),
                    { id => 'add', label => phrase('developer.add_a_folder'), run => sub { ask_dev_folder($state, $key) } },
                    { id => 'cancel', label => phrase('developer.back') },
                ],
            };
        },
    );
}

sub open_dev_folder {
    my ($state, $key, $at) = @_;
    my @folders = eval { dev_folders($state->{root}, $key) };
    return open_dev_folders($state, $key) unless defined $folders[$at];
    my $folder = $folders[$at];
    # Back, Esc, and q go to the list.
    open_dev_folders($state, $key);
    ask($state,
        previous => $state->{dialog},
        default  => 'change',
        plan     => sub { return { folder => (dev_folders($state->{root}, $key))[$at] // die "\n" } },
        question => sub {
            return {
                title   => phrase($DEV_FOLDER_LISTS{$key}{title}),
                text    => [phrase('developer.folder_text', text => clean($folder))],
                stack   => 1,
                buttons => [
                    { id => 'change', label => phrase('developer.change_the_folder'), run => sub { ask_dev_folder($state, $key, $at) } },
                    { id => 'remove', label => phrase('developer.remove_the_folder'),
                        run => sub { save_dev_folders($state, $key, sub { splice @{ $_[0] }, $at, 1 }) } },
                    { id => 'cancel', label => phrase('developer.back') },
                ],
            };
        },
    );
}

# Shows a box for the folder while the user types it. Without $at, it adds a folder at the end of the list.
sub ask_dev_folder {
    my ($state, $key, $at) = @_;
    my $title = phrase(defined $at ? 'developer.change_the_folder' : 'developer.add_a_folder');
    my $start = defined $at ? (eval { (dev_folders($state->{root}, $key))[$at] } // '') : '';
    my $show = sub {
        my ($text) = @_;
        ask($state,
            default  => 'save',
            plan     => sub { return { typing => $text } },
            question => sub {
                return {
                    title   => $title,
                    text    => [phrase('developer.a_folder_must_start_with')],
                    input   => { label => phrase('developer.folder_label'), text => $text },
                    stack   => 1,
                    buttons => [
                        { id => 'save', label => phrase('mod_config.enter_save') },
                        { id => 'cancel', label => phrase('mod_config.esc_cancel') },
                    ],
                };
            },
        );
    };
    $show->($start);
    open_field($state, $start, $show,
        in_dialog => 1,
        prompt    => phrase('developer.type_the_folder'),
        entered   => sub {
            my ($text) = @_;
            $text =~ s/\A[ \t]+|[ \t]+\z//g;
            $state->{dialog} = undef;
            save_dev_folders($state, $key, sub {
                my ($folders) = @_;
                defined $at ? ($folders->[$at] = $text) : push @$folders, $text;
            }, $key eq 'IncludePaths' ? $text : undef);
        },
        canceled  => sub { open_dev_folders($state, $key) },
    );
}

# Reads the list again, lets $change edit it, and saves it. Then the list shows again, with a message if the save
# failed. After a save, if $added is a folder, the app offers the mods that the local mods in it need.
sub save_dev_folders {
    my ($state, $key, $change, $added) = @_;
    my $title = phrase($DEV_FOLDER_LISTS{$key}{title});
    return if profiles_busy($state, $title);
    my $done = eval {
        my @folders = dev_folders($state->{root}, $key);
        $change->(\@folders);
        set_dev_folders($state->{root}, $key, @folders);
        1;
    };
    my $error = $done ? undef : clean($@);
    open_dev_folders($state, $key);
    return show_message($state, $title, $error) if defined $error;
    offer_dev_needs($state, $added) if defined $added;
}

# ---- Install a mod from a different source (MOD-12) ----

# Only Developer options has this, so it shows only when dev mode is on for the profile in use. The user drags a zip
# file from Finder into the box, or types or pastes its path or a GitHub release address. A dropped or pasted path
# never counts as Enter.
sub ask_mod_source {
    my ($state, $start) = @_;
    $start = '' unless defined $start;
    my $title = phrase('other_source.install_a_mod_from_a_file');
    my $show = sub {
        my ($text) = @_;
        ask($state,
            default  => 'next',
            plan     => sub { return { typing => $text } },
            question => sub {
                return {
                    title   => $title,
                    text    => [phrase('other_source.drag_a_thunderstore_zip_file'), phrase('other_source.a_path_must_start_with')],
                    input   => { label => phrase('other_source.file_label'), text => $text },
                    stack   => 1,
                    buttons => [
                        { id => 'next', label => phrase('other_source.enter_continue') },
                        { id => 'cancel', label => phrase('mod_config.esc_cancel') },
                    ],
                };
            },
        );
    };
    $show->($start);
    open_field($state, $start, $show,
        in_dialog => 1,
        prompt    => phrase('other_source.type_or_paste_the_path'),
        entered   => sub { $state->{dialog} = undef; start_mod_source($state, $_[0]) },
        canceled  => sub { open_developer_options($state) },
    );
}

# Reads the text from the box, then checks the source in a task. A problem shows a message over Developer options.
# After OK, the box comes back with the same text. The box is not open under the message, so keys go to the message.
sub start_mod_source {
    my ($state, $text) = @_;
    my $title = phrase('other_source.install_a_mod_from_a_file');
    my $again = sub {
        my ($error) = @_;
        open_developer_options($state);
        show_message($state, $title, $error, closed => sub { ask_mod_source($state, $text) });
    };
    return if profiles_busy($state, $title);
    my $source = eval { read_source_text($text, $ENV{HOME}) };
    if (!$source) {
        my $error = $@;
        return $again->($error);
    }
    return check_mod_source($state, $source, undef, $again) if $source->{kind} eq 'file';
    # A GitHub source can have more than one package. The user selects one before the download.
    start_work($state,
        busy   => 1,
        work   => sub { return source_choices($source) },
        done   => sub { choose_source_item($state, $source, $_[0], $again, sub { ask_mod_source($state, $text) }) },
        failed => $again,
    );
}

# If there is one package, the app uses it. Otherwise the user selects one. Cancel goes back to the box.
sub choose_source_item {
    my ($state, $source, $items, $again, $back) = @_;
    return check_mod_source($state, $source, $items->[0], $again) if @$items == 1;
    ask($state,
        closed   => $back,
        plan     => sub { return { items => [map { $_->{name} } @$items] } },
        question => sub {
            return {
                title   => phrase('other_source.select_a_package'),
                text    => [phrase('other_source.there_is_more_than_one_package')],
                stack   => 1,
                buttons => [
                    (map { my $at = $_; { id => "item-$at", label => clean(display_name($items->[$at]{name})),
                        run => sub { check_mod_source($state, $source, $items->[$at], $again) } } } 0 .. $#$items),
                    { id => 'cancel', label => phrase('shared.cancel') },
                ],
            };
        },
    );
}

# Checks the file, or downloads the item and checks it, in a task. Then it asks to install.
sub check_mod_source {
    my ($state, $source, $item, $again) = @_;
    my $folder = eval { new_download_folder($state->{data_root}) };
    if (!$folder) {
        my $error = $@;
        return $again->($error);
    }
    my $finally = sub { eval { remove_download_folder($state->{data_root}, $folder) } };
    start_work($state,
        busy   => 1,
        work   => sub {
            my ($report) = @_;
            return check_source_file(path => $source->{path}, folder => $folder, report => $report) if $source->{kind} eq 'file';
            return check_source_download(source => $source, item => $item, folder => $folder, report => $report);
        },
        done   => sub { ask_to_install_from_source($state, $_[0], $finally) },
        failed => sub {
            my ($error) = @_;
            $finally->();
            $again->($error);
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
    my $path = eval { remove_desktop_shortcut() } or return show_message($state, $title, $@);
    show_message($state, $title, phrase('remove_shortcut.the_app_removed_the_shortcut_at', path => display_name($path)));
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
    return show_message($state, $title, phrase('ask_to_update_app.this_copy_cannot_update_itself', version => $release->{version}))
        unless is_installed_copy($state);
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

