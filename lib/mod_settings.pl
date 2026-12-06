# ---- Mod settings ----

# What decides the settings list of a mod. If the file or the game changes while the list is open, the list is shown
# again. An error is part of the plan, so the list can give the reason.
sub mod_config_plan {
    my ($state, $mod) = @_;
    my $config = eval { read_mod_config($state->{root}, $mod) };
    my $error  = $@ ? clean($@) : !$config ? phrase('mod_config.this_mod_has_no_settings_file_some')
        : !@{ $config->{settings} } ? phrase('mod_config.the_app_cannot_find_settings_in_the') : '';
    return {
        mod      => $mod,
        game     => eval { game_running() } ? 1 : 0,
        error    => $error,
        settings => $error ? [] : [ map { [@$_{qw(section key value)}] } @{ $config->{settings} } ],
        config   => $error ? undef : $config,
    };
}

# The name of a setting in the list. The section is there only if the file has more than one section.
sub mod_config_label {
    my ($setting, $sections) = @_;
    return $sections > 1 && length $setting->{section}
        ? phrase('mod_config.section_key_value', section => $setting->{section}, key => $setting->{key}, value => $setting->{value})
        : phrase('mod_config.key_value', key => $setting->{key}, value => $setting->{value});
}

# The settings of an installed mod, one button for each. A button opens that setting. $selected is the number of
# the setting to select first.
sub open_mod_config {
    my ($state, $mod, $selected) = @_;
    ask($state,
        default  => 'setting-' . ($selected // 0),
        plan     => sub { return mod_config_plan($state, $mod) },
        question => sub {
            my ($plan) = @_;
            my $row  = mod_row($state, $mod);
            my $name = clean($row && $row->{name} || $mod);
            my @text = $plan->{error} ? ($plan->{error})
                : ($plan->{game} ? phrase('mod_config.close_hades_ii_before_you_change_settings')
                                 : phrase('mod_config.select_a_setting_to_change_it'));
            my $settings = $plan->{config} ? $plan->{config}{settings} : [];
            my %sections = map { $_->{section} => 1 } @$settings;
            my @buttons  = map {
                my $at = $_;
                { id => "setting-$at", label => mod_config_label($settings->[$at], scalar keys %sections),
                  run => sub { open_mod_config_setting($state, $mod, $at) } }
            } 0 .. $#$settings;
            return {
                title   => phrase('mod_config.settings_for_name', name => $name),
                text    => \@text,
                stack   => 1,
                buttons => [@buttons, { id => 'cancel', label => phrase('ask_to_quit.close') }],
            };
        },
    );
}

# The lines that describe one setting.
sub mod_config_setting_text {
    my ($setting) = @_;
    my @text;
    push @text, split(/\n/, $setting->{description}), '' if defined $setting->{description} && length $setting->{description};
    push @text, phrase('mod_config.section_name', name => $setting->{section}) if length $setting->{section};
    push @text, phrase('mod_config.type_name', name => $setting->{type}) if defined $setting->{type} && length $setting->{type};
    push @text, phrase('mod_config.default_value_value', value => $setting->{default}) if defined $setting->{default};
    push @text, phrase('mod_config.permitted_values_values', values => join(', ', @{ $setting->{allowed} })) if $setting->{allowed};
    push @text, phrase('mod_config.value_value', value => $setting->{value});
    return @text;
}

# One setting: what it does, and a button for each way to change it. Cancel goes back to the list.
sub open_mod_config_setting {
    my ($state, $mod, $at) = @_;
    # The list is under the setting, so Cancel goes back to it.
    open_mod_config($state, $mod, $at);
    return unless $state->{dialog};
    ask($state,
        previous => $state->{dialog},
        default  => 'change',
        plan     => sub {
            my $plan = mod_config_plan($state, $mod);
            die "\n" if $plan->{error} || !$plan->{config}{settings}[$at];
            return $plan;
        },
        question => sub {
            my ($plan) = @_;
            my $config  = $plan->{config};
            my $setting = $config->{settings}[$at];
            my @text = mod_config_setting_text($setting);
            unshift @text, phrase('mod_config.close_hades_ii_before_you_change_settings'), '' if $plan->{game};
            my $save = sub { my ($value) = @_; return sub { save_mod_config_and_return($state, $mod, $at, $config, $value) } };
            my @buttons;
            if (!$plan->{game}) {
                my @choices = $setting->{allowed} ? @{ $setting->{allowed} }
                    : ($setting->{type} // '') eq 'Boolean' ? qw(true false) : ();
                if (@choices) {
                    push @buttons, map { { id => "choice-$_", label => phrase('mod_config.change_to_value', value => $choices[$_]),
                        run => $save->($choices[$_]) } } grep { $choices[$_] ne $setting->{value} } 0 .. $#choices;
                    # The first choice that is not the value now is selected first.
                    $buttons[0]{id} = 'change' if @buttons;
                }
                else {
                    push @buttons, { id => 'change', label => phrase('mod_config.type_a_new_value'),
                        run => sub { edit_mod_config_setting($state, $mod, $at, $config) } };
                }
                push @buttons, { id => 'default', label => phrase('mod_config.use_the_default_value'), run => $save->($setting->{default}) }
                    if defined $setting->{default} && $setting->{default} ne $setting->{value}
                    && !defined mod_config_value_problem($setting, $setting->{default});
            }
            return {
                title   => clean($setting->{key}),
                text    => \@text,
                stack   => 1,
                buttons => [@buttons, { id => 'cancel', label => phrase('shared.cancel') }],
            };
        },
    );
    # If the setting is not there now, the list shows that.
    open_mod_config($state, $mod, $at) unless $state->{dialog};
}

# Shows a box with the setting while the user types its new value. Enter saves it. Esc goes back to the setting.
sub edit_mod_config_setting {
    my ($state, $mod, $at, $config) = @_;
    my $setting = $config->{settings}[$at];
    my $show = sub {
        my ($text) = @_;
        ask($state,
            default  => 'save',
            plan     => sub { return { typing => $text } },
            question => sub {
                return {
                    title   => clean($setting->{key}),
                    text    => [mod_config_setting_text($setting), '', phrase('mod_config.new_value_text', text => $text)],
                    stack   => 1,
                    buttons => [
                        { id => 'save', label => phrase('mod_config.enter_save') },
                        { id => 'cancel', label => phrase('mod_config.esc_cancel') },
                    ],
                };
            },
        );
    };
    $show->($setting->{value});
    open_field($state, $setting->{value}, $show,
        in_dialog => 1,
        prompt    => phrase('mod_config.type_the_new_value'),
        entered   => sub { save_mod_config_and_return($state, $mod, $at, $config, $_[0]) },
        canceled  => sub { open_mod_config_setting($state, $mod, $at) },
    );
}

# Saves a value, then shows the list of settings again. If it fails, a message gives the reason over the list.
sub save_mod_config_and_return {
    my ($state, $mod, $at, $config, $value) = @_;
    my $saved = eval { save_mod_config_value($state->{root}, $mod, $config, $config->{settings}[$at], $value) };
    my $error = $saved ? undef : clean($@);
    open_mod_config($state, $mod, $at);
    show_message($state, phrase('mod_config.the_app_did_not_save_the_setting'), $error) if defined $error;
}

