# ---- Menus and text fields ----

# Sorts the rows by the current sort and goes back to the top of the list.
sub sort_rows {
    my ($list) = @_;
    order_rows($list);
    $list->{selected} = $list->{top} = 0;
}

sub order_rows {
    my ($list) = @_;
    my $compare = $SORTS[ $list->{sort} ]{compare};
    # With a search, the best match comes first (see search_rank). Without one, all ranks are 0.
    @{ $list->{rows} } = sort {
        ($a->{search_rank} // 0) <=> ($b->{search_rank} // 0)
            || $b->{installed} <=> $a->{installed}
            || $compare->($a, $b)
            || $a->{name_key} cmp $b->{name_key}
            || $a->{author_key} cmp $b->{author_key}
    } @{ $list->{rows} };
}

# The help for the mod browser. It shows the first time the user opens the browser after the app starts, until the
# user selects Don't show this again.
sub offer_browse_help {
    my ($state) = @_;
    return if $state->{browse_help_shown}++ || app_flag($state->{data_root}, 'hide_browse_help');
    my $hide = 0;
    my $show;
    $show = sub {
        ask($state,
            default  => 'ok',
            plan     => sub { return { hide => $hide } },
            question => sub {
                return {
                    title   => phrase('browse_help.mod_browser'),
                    text    => [phrase('browse_help.installed_mods_are_at_the_top'), '',
                        map({ "- $_" } phrase('browse_help.move'), phrase('browse_help.open'), phrase('browse_help.sort'),
                            phrase('browse_help.search'), phrase('browse_help.filters'), phrase('browse_help.back')),
                        '', phrase('browse_help.available_commands_are_at_the_bottom')],
                    buttons => [
                        { id => 'hide', label => phrase($hide ? 'browse_help.do_not_show_again_checked' : 'browse_help.do_not_show_again'),
                            run => sub { $hide = !$hide; $show->(); $state->{dialog}{choice} = 'hide' } },
                        { id => 'ok', label => phrase('show_message.ok'), run => sub {
                            eval { set_app_flag($state->{data_root}, 'hide_browse_help') } if $hide;
                        } },
                    ],
                };
            },
        );
    };
    $show->();
}

# Returns the lines for a screen that isn't a list. Each has:
#   id    => a name that stays the same when the text changes
#   text  => what to show
#   run   => what Enter does, or
#   error => why it can't be used
# A line with neither is only information.

# Lines to find Hades II, when the app does not have its location. Home shows them under the buttons.
sub game_location_items {
    my ($state) = @_;
    return () if $state->{game};
    my $found = $state->{found};
    my @items = { id => 'why', text => phrase('first_run_items.the_app_needs_the_hades_ii_location') };
    push @items, {
        id => 'find', text => phrase('first_run_items.find_hades_ii'),
        run => sub { find_game($state) },
    };
    for my $copy ($found ? @{ $found->{games} } : ()) {
        push @items, {
            id => "copy $copy->{id}",
            text => phrase('first_run_items.use_this_copy_name', name => display_name($copy->{app})),
            run => sub { choose_game($state, $copy) },
        };
    }
    push @items, {
        id => 'location',
        text => phrase('shared.enter_the_location_of_hades_ii_or'),
        run => sub { enter_game_location($state) },
    };
    return @items;
}

# Home. It needs no setup or scan first. Both starts are there, and a blocked start is dimmed.
# A change that is not finished stays first. The other lines are not on Home.
sub home_items {
    my ($state, $change_items, $go) = @_;
    # Both starts, modded first. A start that the app would block has an error.
    my @starts = landing_start_items($state);
    my $open = sub {
        my ($id, $text) = @_;
        return { id => $id, text => $text, run => sub { ask_to_open_link($state, $LINKS{$id}) } };
    };
    return (
        @$change_items,
        @starts,
        { id => 'mods', text => phrase('home.mods'), run => sub { $go->('browse')->(); offer_browse_help($state) } },
        { id => 'profiles', text => phrase('advanced.profiles'), run => sub { open_profiles($state) } },
        developer_items($state),
        { id => 'advanced', text => phrase('home.advanced'), run => sub { open_advanced($state) } },
        app_update_items($state),
        update_items($state),
        $open->('discord', phrase('home.discord')),
        $open->('repo', phrase('home.github')),
        { id => 'quit', text => phrase('home.quit'), run => sub { request_quit($state) } },
        game_location_items($state),
    );
}

sub menu_items {
    my ($state) = @_;
    my $screen = screen($state);
    my $name   = $screen->{name};
    my $go     = sub { my ($to) = @_; return sub { go_to($state, $to) } };

    if ($name eq 'landing') {
        my @change_items = (
            # A change that runs now shows only on the key line. Home shows a change that is not complete.
            ($state->{change} && !$state->{changing} ? { id => 'change', text => $state->{change}{text} } : ()),
            ($state->{change} && $state->{change}{kind} eq 'stuck'
                ? { id => 'recover', text => phrase('menu_items.try_to_undo_the_earlier_change_again'), run => sub { start_recovery($state, 1) } } : ()),
        );
        return home_items($state, \@change_items, $go);
    }
    if ($name eq 'filters') {
        my $list_name = $screen->{list} || 'browse';
        my $list = $state->{lists}{$list_name} || $state->{lists}{browse};
        my $find = $list->{find} ||= default_find_state();
        my $filters = $find->{filters} ||= {};
        my $apply = sub { update_lists($state) };
        # Each select goes blank, include, exclude, then blank again.
        my $filter = sub {
            my ($key, $label, %extra) = @_;
            return { id => $key, text => $label, tri => $filters->{$key} || '', %extra, run => sub {
                my %next = ('' => 'include', include => 'exclude', exclude => '');
                my $now = $next{ $filters->{$key} || '' };
                if (length $now) { $filters->{$key} = $now } else { delete $filters->{$key} }
                $apply->();
            } };
        };
        return (
            # The search counts as a filter here: the hidden mods are all the mods that the list does not show.
            do {
                my $shown = @{ $list->{rows} };
                my $total = $state->{browse_total} // $shown;
                $total = $shown if $total < $shown;
                +{ id => 'summary', text => phrase('menu_items.shown_of_total_hidden', shown => $shown, total => $total, hidden => $total - $shown) };
            },
            { id => 'search', text => phrase('menu_items.search_value', value => scalar((length normalize_search($find->{search}) ? $find->{search} : phrase('menu_items.none_in_parentheses')))),
                # The search box opens over this screen. The results line changes while the user types.
                run => sub { start_list_search($state, $list) } },
            { id => 'restore', text => phrase('menu_items.restore_the_default_search_and_filters'), run => sub {
                clear_find_filters($list);
                $apply->();
            } },
            { id => 'heading_category', text => phrase('menu_items.categories'), heading => 1 },
            (map { $filter->("category:$_", $_) } all_list_categories($state)),
            $filter->('deprecated', phrase('menu_items.deprecated')),
            $filter->('nsfw', phrase('shared.find_nsfw'), nsfw => 1),
            { id => 'heading_compat', text => phrase('menu_items.compatibility'), heading => 1 },
            $filter->('compat:works', phrase('menu_items.compat_works')),
            $filter->('compat:partial', phrase('menu_items.compat_partial')),
            $filter->('compat:incompatible', phrase('menu_items.compat_incompatible')),
            $filter->('compat:not_a_mod', phrase('menu_items.compat_not_a_mod')),
        );
    }
    return;
}


# Thunderstore package page for a mod. Only http(s) when opened.
sub package_page_url {
    my ($package) = @_;
    return '' unless $package && $package->{owner} && $package->{name};
    my ($owner, $name) = map { clean($_) } @$package{qw(owner name)};
    return '' unless length $owner && length $name;
    return "https://thunderstore.io/c/hades-ii/p/$owner/$name/";
}

# Splits the items into lines that fit, so that all the text can be reached in any window.
sub menu_lines {
    my ($state, $width) = @_;
    my @lines;
    for my $item (menu_items($state)) {
        # A filter line has its mark first, so a label shown as text keeps it.
        my $text = filter_mark($item) . $item->{text} . ($item->{error} ? phrase('menu_lines.not_available') : '');
        my @text = wrap(clean($text), $width > 4 ? $width - 2 : 2);
        push @lines, map { { item => $item, part => $_, text => $text[$_] } } 0 .. $#text;
    }
    return @lines;
}

# Returns the number of the selected line. If its item isn't there, this is the nearest line.
sub menu_position {
    my ($screen, @lines) = @_;
    my ($id, $part) = @$screen{qw(item part)};
    if (defined $id) {
        my @found = grep { $lines[$_]{item}{id} eq $id } 0 .. $#lines;
        return $found[$part < @found ? $part : $#found] if @found;
    }
    my $at = $screen->{at} || 0;
    return $at > $#lines ? $#lines : $at;
}

sub handle_menu {
    my ($state, $action, $page) = @_;
    my $screen = screen($state);
    my @lines  = menu_lines($state, $state->{width} || 80);
    my $at     = menu_position($screen, @lines);
    my $item   = $lines[$at]{item};
    if ($action eq 'enter') {
        # A chosen line stays chosen. The automatic Home mark can still move before that.
        delete $screen->{landing_auto} if landing_board($state);
        # If the selected line isn't there now, the user hasn't chosen the one that took its place.
        my $moved = defined $screen->{item} && $screen->{item} ne $item->{id};
        @$screen{qw(item part at)} = ($item->{id}, $lines[$at]{part}, $at);
        # If the list changed, nothing runs. The user selects again.
        $item->{run}->() if !$moved && $item->{run};
        return;
    }
    if (landing_board($state)) {
        landing_move($state, \@lines, $at, $action);
        return;
    }
    if (filter_board($state)) {
        filter_move($state, \@lines, $at, $action);
        return;
    }
    $at = move($at, $action, $page, $#lines);
    @$screen{qw(item part at)} = ($lines[$at]{item}{id}, $lines[$at]{part}, $at);
}

# Returns the new position after a movement key.
sub move {
    my ($at, $action, $page, $last) = @_;
    if    ($action eq 'up')        { $at-- }
    elsif ($action eq 'down')      { $at++ }
    elsif ($action eq 'page_up')   { $at -= $page }
    elsif ($action eq 'page_down') { $at += $page }
    elsif ($action eq 'top')       { $at = 0 }
    elsif ($action eq 'bottom')    { $at = $last }
    $at = $last if $at > $last;
    return $at < 0 ? 0 : $at;
}

# Opens a text field. While it's open, letters are typed instead of being used as keys. Enter and Esc close it.
# $changed is called with the text each time it changes. Text can be pasted, but that never counts as Enter.
# %options: entered runs on Enter, canceled runs on Esc, prompt says what to type, and search marks a list search.
sub open_field {
    my ($state, $text, $changed, %options) = @_;
    $state->{field} = { %options, text => $text, changed => $changed };
}

sub handle_field {
    my ($state, $key, $page) = @_;
    return if app_busy($state) && !$state->{dialog};
    my $field = $state->{field};
    my $text  = $field->{text};
    # In a question, Down can go from the box to the buttons, if the question lets it. The text stays.
    if (!ref $key && $field->{down} && ($KEYS{$key} // '') eq 'down') {
        $state->{field} = undef;
        $field->{down}->($text);
        return;
    }
    if ($key =~ /\A(?:\e|\r|\n)\z/) {
        $state->{field} = undef;
        if ($key eq "\e") { $field->{canceled}->($text) if $field->{canceled} }
        elsif ($field->{entered}) { $field->{entered}->($text) }
        return;
    }
    if (ref $key) {
        # Pasted text. A new line can be at the end of a copied path, but it's never typed or used as Enter.
        (my $paste = $$key) =~ s/[\p{Cc}]+//g;
        $text .= substr $paste, 0, 4000;
    }
    elsif ($key eq "\x7f" || $key eq "\b") { $text =~ s/\X\z// }
    elsif ($key !~ /[\p{Cc}\p{Cf}]/)       { $text .= $key }
    return if $text eq $field->{text};
    $field->{text} = $text;
    $field->{changed}->($text);
}

# Shows a message with only an OK button. It changes nothing. A question that was open comes back after OK.
# closed => a sub that runs when the user closes the message.
# $text is one string, and the message drops its blank lines. Or it is a list of lines, and an empty line in it shows.
sub show_message {
    my ($state, $title, $text, %options) = @_;
    my @lines = ref $text eq 'ARRAY' ? map { clean($_) } @$text
        : map { clean($_) } grep { length } split /\n/, ($text // '');
    ask($state,
        %options,
        previous => $state->{dialog},
        plan     => sub { return { title => $title, text => \@lines } },
        question => sub {
            return { title => $title, text => [@lines], buttons => [{ id => 'cancel', label => phrase('show_message.ok') }] };
        },
    );
}

