# ---- Confirmations ----

# Asks before a change. $options has:
#   plan     => works out the change without making it, and returns it. It dies if the change isn't possible.
#   question => gets the plan, and returns its title, text (a list of paragraphs) and action (the button's name)
#   run      => gets the plan the user agreed to, and makes the change. It must stop if the plan is out of date.
#   default  => the id of the button to select first. Without it, Cancel is selected first.
#   closed   => runs when the user closes the question with Cancel, Esc, or q.
sub ask {
    my ($state, %options) = @_;
    $state->{dialog} = { %options };
    check_dialog($state);
}

# Works out the plan again. Returns true only if it hasn't changed. If it has, this shows the new one, and the
# user has to choose again. Then Cancel is selected. Otherwise the default button is selected, or Cancel if there is none.
sub check_dialog {
    my ($state) = @_;
    my $dialog = $state->{dialog};
    my $plan;
    if (!eval { $plan = $dialog->{plan}->(); 1 }) {
        $state->{dialog}  = undef;
        return 0;
    }
    my $key   = JSON::PP->new->canonical->allow_nonref->encode($plan);
    my $first = !defined $dialog->{key};
    my $same  = !$first && $dialog->{key} eq $key;
    $dialog->{choice} = 'cancel';
    if (!$same) {
        my $shown = $dialog->{question}->($plan);
        @$dialog{qw(title text action buttons stack line input)} = @$shown{qw(title text action buttons stack line input)};
    }
    # The default button is used only if the question has it, and never after the plan changed.
    my $default = $dialog->{default};
    $dialog->{choice} = $default
        if ($first || $same) && defined $default && grep { $_->{id} eq $default } dialog_buttons($dialog);
    return 1 if $same;

    unshift @{ $dialog->{text} }, phrase('check_dialog.the_plan_changed_read_it_again_before'), '' if !$first;
    @$dialog{qw(current_plan key top)} = ($plan, $key, 0);
    return 0;
}

# Space does the same as Enter. Esc and q do the same as Cancel.
sub handle_dialog {
    my ($state, $action, $page) = @_;
    my $dialog = $state->{dialog};
    if ($action eq 'escape' || $action eq 'quit') {
        cancel_dialog($state);
        return;
    }
    # It can't be read until the window is larger.
    return if $dialog->{hidden};

    my @ids = map { $_->{id} } dialog_buttons($dialog);
    my ($at) = grep { $ids[$_] eq $dialog->{choice} } 0 .. $#ids;
    $at = 0 if !defined $at;
    # Up on the first button goes back to the box, if the question has one to type in.
    if ($dialog->{on_top} && $action eq 'up' && $at == 0) {
        $dialog->{on_top}->();
        return;
    }
    # In a stack, Up and Down move between the buttons.
    $action = { up => 'left', down => 'right' }->{$action} || $action if $dialog->{stack};
    if    ($action eq 'left')      { $dialog->{choice} = $ids[ $at > 0 ? $at - 1 : 0 ] }
    elsif ($action eq 'right')     { $dialog->{choice} = $ids[ $at < $#ids ? $at + 1 : $#ids ] }
    elsif ($action eq 'next_sort') { $dialog->{choice} = $ids[ ($at + 1) % @ids ] }
    elsif ($action eq 'enter') {
        if ($dialog->{choice} eq 'cancel') {
            cancel_dialog($state);
        }
        else {
            use_dialog_button($state, $dialog->{choice});
        }
        return;
    }
    else {
        scroll($dialog, $action, dialog_rows($page, $dialog->{button_lines} || 3));
    }
}

# Runs a button that is not Cancel. It runs only if the key or click came after a pause, and the plan is the same.
sub use_dialog_button {
    my ($state, $id) = @_;
    return if !$state->{deliberate} || !check_dialog($state);
    my $dialog = $state->{dialog};
    my ($button) = grep { $_->{id} eq $id } dialog_buttons($dialog);
    return if $button && $button->{off};    # a gray button does nothing
    $state->{dialog} = undef;
    ($button && $button->{run} || $dialog->{run})->($dialog->{current_plan});
}

sub cancel_dialog {
    my ($state) = @_;
    my $dialog = $state->{dialog};
    $state->{dialog}  = $dialog->{previous};
    check_dialog($state) if $state->{dialog};
    $dialog->{closed}->() if $dialog && $dialog->{closed};
}

# How many lines of text fit in a box. $button_lines is 3 for each row of buttons.
# The borders and the range line take 3 more lines. The box stays inside the window.
sub dialog_rows {
    my ($page, $button_lines) = @_;
    $button_lines = 1 if !$button_lines;
    my $height = $page > 1 ? $page + 3 : 5;
    my $room = $height - 3 - $button_lines;
    return $room > 0 ? $room : 1;
}

# Scrolling past the end is corrected when the text is drawn, because its length depends on the width.
sub scroll {
    my ($box, $action, $rows) = @_;
    my $top = $box->{top};
    if    ($action eq 'up')        { $top-- }
    elsif ($action eq 'down')      { $top++ }
    elsif ($action eq 'page_up')   { $top -= $rows }
    elsif ($action eq 'page_down') { $top += $rows }
    elsif ($action eq 'top')       { $top = 0 }
    elsif ($action eq 'bottom')    { $top = 1_000_000 }
    $box->{top} = $top < 0 ? 0 : $top;
}


# Call this before drawing. A confirmation that doesn't fit is hidden, and can't be confirmed. When it fits
# again, it's checked again. Any change of size selects Cancel.
sub fit_screen {
    my ($state, $width, $height) = @_;
    my $resized = !$state->{size} || $state->{size} ne "$width,$height";
    $state->{size}      = "$width,$height";
    $state->{width}     = $width;
    $state->{too_small} = $width < 20 || $height < 5;

    my $dialog = $state->{dialog} or return;
    $dialog->{choice} = 'cancel' if $resized;
    my $was_hidden = $dialog->{hidden};
    # A question never hides. Its text and buttons scroll when the window is small (UI-10).
    $dialog->{hidden} = $state->{too_small} ? 1 : 0;
    check_dialog($state) if $was_hidden && !$dialog->{hidden};
}

# Returns the first line to show, scrolling just enough to keep the selected one on screen.
sub scroll_top {
    my ($top, $selected, $page, $count) = @_;
    my $max_top = view_limit($page, $count);
    $top = $selected             if $selected < $top;
    $top = $selected - $page + 1 if $selected >= $top + $page;
    return $top > $max_top ? $max_top : $top;
}

# The highest first line that still fills the page.
sub view_limit {
    my ($page, $count) = @_;
    my $max = $count - $page;
    return $max > 0 ? $max : 0;
}

# Keeps the selected line on screen when the selection or the page changes. A wheel scroll sets top on its
# own, and this leaves that top in place until the selection changes.
sub keep_selected_visible {
    my ($box, $selected, $page, $count) = @_;
    my $key = join ',', $selected, $page, $count;
    if (($box->{shown_for} // '') ne $key) {
        $box->{top} = scroll_top($box->{top} || 0, $selected, $page, $count);
        $box->{shown_for} = $key;
    }
    else {
        my $max = view_limit($page, $count);
        my $top = $box->{top} || 0;
        $top = 0 if $top < 0;
        $box->{top} = $top > $max ? $max : $top;
    }
}

# Moves the visible rows by one. The selected row stays selected.
sub scroll_view {
    my ($box, $action, $page, $count) = @_;
    my $top = ($box->{top} || 0) + ($action eq 'up' ? -1 : 1);
    my $max = view_limit($page, $count);
    $top = 0 if $top < 0;
    $box->{top} = $top > $max ? $max : $top;
}

