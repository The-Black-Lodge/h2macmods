# ---- Actions: what each key and button does ----

# Ctrl-C asks to close the app. If another question was open, canceling goes back to it.
sub ask_to_quit {
    my ($state) = @_;
    return if $state->{dialog} && $state->{dialog}{quits};
    my $previous = $state->{dialog};
    $state->{field} = undef;
    ask($state,
        quits    => 1,
        previous => $previous,
        plan     => sub { 1 },
        question => sub { return { title => phrase('title.close_h2macmods'), action => phrase('ask_to_quit.close'),
            text => [phrase('ask_to_quit.this_stops_tasks_that_are_in_progress')] } },
        run      => sub { request_quit($state) },
    );
}

sub handle_action {
    my ($state, $action, $page) = @_;
    # While the app works, only a question takes keys. q still closes the app after the work ends.
    if (app_busy($state) && !$state->{dialog}) {
        request_quit($state) if $action eq 'quit';
        return;
    }
    if ($state->{too_small}) {
        request_quit($state) if $action eq 'quit' || $action eq 'escape';
        return;
    }
    if ($state->{dialog}) {
        handle_dialog($state, $action, $page);
        return;
    }
    # Esc on a list with a search removes the search first. The next Esc goes back.
    if ($action eq 'escape' && current_list($state) && clear_list_search($state, current_list($state))) {
        return;
    }
    if ($action eq 'quit' || $action eq 'escape') {
        go_back($state) or request_quit($state);
        return;
    }
    if ($action eq 'refresh') {
        check_mods($state);
        refresh_lists($state);
        return;
    }
    my $list = current_list($state);
    if ($action eq 'configure') {
        my $row = $list ? current_row($state) : undef;
        open_mod_config($state, $row->{package}{full_name}) if $row && $row->{package} && $row->{installed};
        return;
    }
    if (!$list) {
        handle_menu($state, $action, $page);
    }
    elsif ($action eq 'next_sort') {
        $list->{sort} = ($list->{sort} + 1) % @SORTS;
        sort_rows($list);
    }
    elsif ($action eq 'search') {
        start_list_search($state);
    }
    elsif ($action eq 'filters') {
        my $name = screen($state)->{name};
        go_to($state, 'filters', list => $name) if $name eq 'browse';
    }
    elsif ($action eq 'enter') {
        my $row = current_row($state);
        open_mod_card($state, $row) if $row && $row->{package};
    }
    else {
        # A list shows one row less than a menu: see list_page_size.
        $list->{selected} = move($list->{selected}, $action, $page > 1 ? $page - 1 : 1, $#{ $list->{rows} });
    }
}

