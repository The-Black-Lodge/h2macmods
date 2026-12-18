# ---- Mod card ----

# The card of a mod: its name, version, author, downloads and description, and a button for each thing the user can
# do with it. Each button leads to its own question or page, so the card never changes anything itself.
sub open_mod_card {
    my ($state, $row) = @_;
    my $mod = $row->{package}{full_name};
    ask($state,
        plan     => sub { return mod_card_plan($state, $mod) },
        question => sub { return mod_card_question($state, $_[0]) },
        default  => 'install',
    );
}

sub mod_row {
    my ($state, $mod) = @_;
    my ($row) = grep { $_->{package}{full_name} eq $mod } @{ $state->{all} || [] }, @{ $state->{local} || [] };
    return $row;
}

# What decides the buttons of a card. If it changes while the card is open, the card is shown again.
sub mod_card_plan {
    my ($state, $mod) = @_;
    my $row = mod_row($state, $mod)
        or die phrase('mod_card_plan.there_is_no_data_for_mod_now', mod => $mod) . "\n";
    my $package = $row->{package};
    my $record  = $state->{records}{$mod};
    my $problem = status_problem($row->{status}) || '';
    my $block   = '';
    if (is_hell2modding($mod)) {
        $block = phrase('shared.hell2modding_is_provided_by_h2macos_it_is');
    }
    elsif (!$row->{installed} && $package->{is_deprecated}) {
        $block = phrase('mod_card_plan.this_mod_is_deprecated_installation_is_not');
    }
    elsif (!$row->{installed} && $row->{local}) {
        $block = phrase('shared.a_mod_that_is_not_on_thunderstore');
    }
    elsif (!$row->{installed} && eval { game_running() }) {
        $block = phrase('shared.close_hades_ii_before_you_install_mods');
    }
    my ($installed_version) = record_version($record);
    my $status = update_status($record, $row->{local} ? undef : $row->{version});
    return {
        mod       => $mod,
        installed => $row->{installed} ? 1 : 0,
        off       => $row->{off} ? 1 : 0,
        problem   => $problem,
        block     => $block,
        version   => $row->{installed} ? ($installed_version // '') : ($row->{version} // ''),
        update    => ($row->{installed} && !$problem && !$block && $status =~ /\A(?:update|maybe)\z/) ? 1 : 0,
        config    => $row->{installed} && !$block && eval { my @file = lstat mod_config_path($state->{root}, $mod) } ? 1 : 0,
        page      => package_page_url($package),
        # A mod from a different source (MOD-12) shows where it came from.
        source    => $row->{installed} && $record && is_other_source($record->{source})
            ? source_text($record->{source}, $record->{from}) : '',
    };
}

sub mod_card_question {
    my ($state, $plan) = @_;
    my $mod = $plan->{mod};
    my $row = mod_row($state, $mod);
    my $name    = clean($row->{name} || $mod);
    my $author  = clean($row->{author} || phrase('shared.unknown'));
    my $version = clean($plan->{version});
    my @text;
    push @text, phrase('mod_card_question.downloads_number', number => format_number($row->{downloads} || 0)) unless $row->{local};
    push @text, phrase('mod_card_question.this_mod_needs_attention_problem', problem => $plan->{problem}) if $plan->{problem};
    push @text, $plan->{source}, phrase('other_source.the_compatibility_list_does_not_apply') if length $plan->{source};
    push @text, mod_card_compatibility($row);
    my $description = clean($row->{description} // '');
    push @text, '' if length $description && @text;
    push @text, $description if length $description;

    # A mod that cannot be installed has no Install button. The card gives the reason.
    push @text, '', $plan->{block} if $plan->{block};

    my @buttons;
    if ($plan->{block}) {
        # No button changes this mod.
    }
    elsif (!$plan->{installed}) {
        push @buttons, { id => 'install', label => phrase('shared.install'), run => sub { install_mod($state, $mod) } };
    }
    elsif (!$plan->{problem}) {
        push @buttons, { id => 'uninstall', label => phrase('mod_card_question.uninstall'), run => sub { ask_to_remove_mod($state, $mod) } };
        push @buttons, { id => 'update', label => phrase('shared.update'),
            run => sub { ask_to_update_mod($state, { mod => $mod, download_old => 0 }) } } if $plan->{update};
        my $action = $plan->{off} ? 'enable' : 'disable';
        push @buttons, { id => 'toggle', label => phrase($plan->{off} ? 'mod_card_question.enable' : 'mod_card_question.disable'),
            run => sub { ask_to_toggle($state, $mod, $action) } };
    }
    push @buttons, { id => 'config', label => phrase('mod_card_question.configure'), run => sub { open_mod_config($state, $mod) } }
        if $plan->{config};
    my $page = $plan->{page};
    push @buttons, { id => 'page', label => phrase('mod_card_question.thunderstore'), run => sub { ask_to_open_link($state, $page) } } if $page;
    push @buttons, { id => 'cancel', label => phrase('shared.cancel') };

    return {
        title   => length $version
            ? phrase('mod_card_question.title_with_version', name => $name, version => $version, author => $author)
            : phrase('mod_card_question.title', name => $name, author => $author),
        text    => \@text,
        buttons => \@buttons,
        # No boxes, so that all the buttons of an installed mod fit on one row in an 80-column window.
        line    => 1,
    };
}

# The Mac compatibility lines of a mod card: the status, then the reason and warnings.
sub mod_card_compatibility {
    my ($row) = @_;
    my $result = $row->{compat_result};
    return phrase('mod_card_question.compatibility_not_tested') unless $result;
    my @lines;
    if ($result->{not_a_game_mod}) {
        push @lines, phrase('mod_card_question.compatibility_not_a_game_mod');
    }
    else {
        push @lines, phrase('mod_card_question.compatibility_status', status => $result->{status});
    }
    push @lines, clean($result->{reason}) if length clean($result->{reason} // '');
    push @lines, map { clean($_) } @{ $result->{warnings} || [] };
    return @lines;
}

