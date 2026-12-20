# ---- Search and filters: buttons ----

sub filter_board {
    my ($state) = @_;
    my $screen = eval { screen($state) } or return 0;
    return $screen->{name} eq 'filters';
}

# The mark in a filter button: a check to include, an X to exclude, or spaces. Other buttons have no mark.
sub filter_mark {
    my ($item) = @_;
    return '' if !defined $item->{tri};
    return $item->{tri} eq 'include' ? "\x{2713} " : $item->{tri} eq 'exclude' ? "\x{2717} " : '  ';
}

# Rows of the filters screen, in order. A row is { lines => [index, ...] } for one line of text, or
# { buttons => [[index, width], ...] } for a row of buttons. Buttons go left to right, and a button moves to a new
# row when it does not fit. A label that does not fit in a button stays text, so none of the words are lost.
sub filter_layout {
    my ($lines, $width) = @_;
    my $room = $width - 2;
    my $most = $room - 6;
    my @rows;
    my $used = 0;
    for my $i (0 .. $#$lines) {
        my $line = $lines->[$i];
        my $item = $line->{item};
        my $inner = text_width(filter_mark($item) . $item->{text});
        if (!$item->{run} || $inner > $most) {
            push @rows, { lines => [$i] };
            next;
        }
        next if $line->{part};
        my $wide = $inner + 6;
        if (!@rows || !$rows[-1]{buttons} || $used + 2 + $wide > $room) {
            push @rows, { buttons => [] };
            $used = -2;
        }
        $used += 2 + $wide;
        push @{ $rows[-1]{buttons} }, [$i, $inner];
    }
    return \@rows;
}

# One filter button: three lines with its border. The mark is green or orange. NSFW is pink red.
sub filter_box {
    my ($item, $inner, $selected, $on) = @_;
    my $mark = filter_mark($item);
    my $text = fit($item->{text}, $inner - text_width($mark));
    my $bar = "\x{2500}" x ($inner + 4);
    my @plain = ("\x{250C}$bar\x{2510}", "\x{2502} " . button_mark($selected) . $mark . $text . " \x{2502}", "\x{2514}$bar\x{2518}");
    return @plain if $ENV{NO_COLOR} && !$on;
    return map { paint('selected', $_) } @plain if $ENV{NO_COLOR};
    # The selected button has a light orange border, the same as on Home.
    my $edge = $on ? 'message' : $item->{nsfw} ? 'nsfw' : 'button';
    my $label = $on ? 'label_on' : $item->{nsfw} ? 'nsfw' : 'label';
    my $mark_color = ($item->{tri} || '') eq 'include' ? 'include' : 'exclude';
    return (
        paint($edge, $plain[0]),
        paint($edge, "\x{2502}") . paint($label, ' ' . button_mark($selected)) . paint($mark_color, $mark)
            . paint($label, $text . ' ') . paint($edge, "\x{2502}"),
        paint($edge, $plain[2]),
    );
}

sub render_filters {
    my ($state, $width, $height) = @_;
    my $screen = screen($state);
    my @items = menu_lines($state, $width);
    # Under the buttons is the status line of the list, the same as under the list. It has the warning for a
    # different mod folder too.
    my $status_room = list_status_room($height);
    my $room = $height > 1 ? $height - 1 - $status_room : 1;
    $room = 1 if $room < 1;
    my $page = $room;
    my $at = menu_position($screen, @items);
    # At first, the first button is selected.
    if (!defined $screen->{item}) {
        my ($first) = grep { $items[$_]{item}{run} } 0 .. $#items;
        $at = $first // 0;
    }
    @$screen{qw(item part at)} = ($items[$at]{item}{id}, $items[$at]{part}, $at);

    my (@body, $focus_first, $focus_last);
    for my $row (@{ filter_layout(\@items, $width) }) {
        if ($row->{lines}) {
            my $i = $row->{lines}[0];
            my $item = $items[$i]{item};
            push @body, { line => '' } if $item->{heading} && !$items[$i]{part} && @body;
            my $selected = $i == $at;
            my $text = fit(($selected ? '> ' : '  ') . $items[$i]{text}, $width);
            my $color = $selected ? 'selected' : $item->{heading} ? 'heading' : $item->{run} ? ($item->{nsfw} ? 'nsfw' : 'label') : '';
            push @body, { line => paint($color, $text), hits => $item->{run} ? [{ x1 => 1, x2 => $width, index => $i }] : [] };
            ($focus_first, $focus_last) = ($#body, $#body) if $selected;
            next;
        }
        my @out = ('  ', '  ', '  ');
        my @hits;
        my $x = 3;
        for my $button (@{ $row->{buttons} }) {
            my ($i, $inner) = @$button;
            if ($x > 3) { $out[$_] .= '  ' for 0 .. 2; $x += 2 }
            my $on = $i == $at;
            my @box = filter_box($items[$i]{item}, $inner, $i == $at, $on);
            $out[$_] .= $box[$_] for 0 .. 2;
            push @hits, { x1 => $x, x2 => $x + $inner + 5, index => $i };
            $x += $inner + 6;
        }
        my $tail = $x - 1 < $width ? ' ' x ($width - $x + 1) : '';
        my $selected = grep { $_->[0] == $at } @{ $row->{buttons} };
        push @body, map { { line => $out[$_] . $tail, hits => \@hits } } 0 .. 2;
        ($focus_first, $focus_last) = ($#body - 2, $#body) if $selected;
    }

    my $top = $screen->{body_top} || 0;
    # Follow the selection when it moves. The mouse wheel can scroll away from it until then.
    my $key = join ',', $at, $page, scalar @body, $width;
    if (defined $focus_first && ($screen->{shown_for} // '') ne $key) {
        $top = scroll_span($top, $focus_first, $focus_last, $page, scalar @body);
        $screen->{shown_for} = $key;
    }
    my $max = view_limit($page, scalar @body);
    $top = $max if $top > $max;
    $top = 0 if $top < 0;
    @$screen{qw(body_top body_count body_page)} = ($top, scalar @body, $page);
    my (@lines, @hits);
    for my $n ($top .. $top + $page - 1) {
        last if $n > $#body;
        push @lines, $body[$n]{line};
        push @hits, map { { %$_, y1 => scalar @lines, y2 => scalar @lines } } @{ $body[$n]{hits} || [] };
    }
    push @lines, '' while @lines < $room;
    $screen->{hits} = \@hits;
    my $list = $state->{lists}{ $screen->{list} || 'browse' } || $state->{lists}{browse};
    return (@lines, render_list_status($state, $width, $height, scalar @lines, $list));
}

# Moves on the filters screen. Left and Right go to the previous or next button. Up and Down go to the nearest
# button in the row above or below. When the screen does not fit in the window, Up and Down also stop on each line
# of text, so all of it can be read.
sub filter_move {
    my ($state, $lines, $at, $action) = @_;
    my $screen = screen($state);
    # Before the first draw, the app cannot tell, so it stops on all lines.
    my $all = !$screen->{body_page} || $screen->{body_count} > $screen->{body_page};
    my @rows = grep { $_->{buttons} || $all || $lines->[ $_->{lines}[0] ]{item}{run} }
        @{ filter_layout($lines, $state->{width} || 80) };
    return if !@rows;
    my (@order, %where);
    for my $r (0 .. $#rows) {
        if ($rows[$r]{lines}) {
            my $i = $rows[$r]{lines}[0];
            $where{$i} = [$r, 0];
            push @order, $i if $lines->[$i]{item}{run};
            next;
        }
        my $x = 0;
        for my $button (@{ $rows[$r]{buttons} }) {
            my ($i, $inner) = @$button;
            $where{$i} = [$r, $x + ($inner + 6) / 2];
            push @order, $i;
            $x += $inner + 8;
        }
    }
    my $now = defined $where{$at} ? $at : $order[0] // (keys %where)[0];
    my ($row, $middle) = @{ $where{$now} };
    my $next = $now;
    if ($action eq 'left' || $action eq 'right') {
        my ($pos) = grep { $order[$_] == $now } 0 .. $#order;
        if (defined $pos) {
            my $to = $pos + ($action eq 'right' ? 1 : -1);
            $next = $order[$to] if $to >= 0 && $to <= $#order;
        }
    }
    elsif ($action eq 'top' || $action eq 'bottom') {
        my $r = $action eq 'top' ? 0 : $#rows;
        $next = $rows[$r]{lines} ? $rows[$r]{lines}[0] : $rows[$r]{buttons}[ $action eq 'top' ? 0 : -1 ][0];
    }
    elsif ($action =~ /\A(?:up|down|page_up|page_down)\z/) {
        my $to = $row + { up => -1, down => 1, page_up => -3, page_down => 3 }->{$action};
        $to = 0 if $to < 0;
        $to = $#rows if $to > $#rows;
        if ($rows[$to]{lines}) {
            $next = $rows[$to]{lines}[0];
        }
        else {
            my $best;
            for my $button (@{ $rows[$to]{buttons} }) {
                my $i = $button->[0];
                $best = $i if !defined $best || abs($where{$i}[1] - $middle) < abs($where{$best}[1] - $middle);
            }
            $next = $best;
        }
    }
    @$screen{qw(item part at)} = ($lines->[$next]{item}{id}, $lines->[$next]{part}, $next);
}

sub render_menu {
    my ($state, $width, $height) = @_;
    my $screen = screen($state);
    $screen->{hits} = undef;
    return render_landing($state, $width, $height) if landing_board($state);
    return render_filters($state, $width, $height) if filter_board($state);
    my $page   = page_size($height);
    my @items  = menu_lines($state, $width);
    my $at     = menu_position($screen, @items);
    keep_selected_visible($screen, $at, $page, scalar @items);
    my $top    = $screen->{top};
    my $other = $state->{other_root} ? phrase('shared.h2macos_does_not_use_this_mod_folder') : '';
    my $title = phrase($SCREENS{ $screen->{name} });
    my @lines = (paint('title', fit($title, $width)), paint('message', fit($other, $width)));
    for my $number ($top .. $top + $page - 1) {
        my $line = $number < @items ? $items[$number] : undef;
        my $item = $line ? $line->{item} : {};
        push @lines, !$line         ? ''
            : $number == $at        ? paint('selected', fit("> $line->{text}", $width))
            : $item->{run}          ? paint('name', fit("  $line->{text}", $width))
            :                         fit("  $line->{text}", $width);
    }
    return @lines;
}

sub render_list {
    my ($state, $width, $height) = @_;
    my $list = current_list($state);
    my $rows = $list->{rows};
    my $page = list_page_size($height);
    my $find = $list->{find} || default_find_state();
    my $sort = $SORTS[ $list->{sort} ];
    my $layout = [lay_out($width, $sort->{column})];
    my @lines = (column_key($width), format_headings($layout, $width, $sort->{column}));
    for my $i ($list->{top} .. $list->{top} + $page - 1) {
        my $row = $i < @$rows ? $rows->[$i] : undef;
        push @lines, !$row                   ? ''
            : $i == $list->{selected}        ? paint('selected', format_row($layout, $width, $row))
            :                                  format_row($layout, $width, $row, 1);
    }
    return (@lines, render_list_status($state, $width, $height, scalar @lines));
}

# The status line under a list, in the same form as the Discord and GitHub line on Home: the place in the list, the
# sort, and the filters at the left, and Sort, Filters, and Back at the right. Each can be clicked. $above is the
# number of lines above. The filters screen shows it for its list, with only Back.
sub render_list_status {
    my ($state, $width, $height, $above, $list) = @_;
    $list //= current_list($state);
    my $rows = $list->{rows};
    my $place = (@$rows ? $list->{selected} + 1 : 0) . '/' . @$rows;
    my $status = phrase('render_list.place_sort_filters', place => $place,
        sort => phrase($SORTS[ $list->{sort} ]{title}), filters => describe_find($list->{find} || default_find_state()));
    # The links at the right: Sort and Filters on a list, then Back. Each can be clicked.
    my @links = ((current_list($state) ? (['sort', phrase('render_list.sort')], ['filters', phrase('render_list.filters')]) : ()),
        ['back', phrase('developer.back')]);
    my $links_width = -2;
    $links_width += text_width($_->[1]) + 2 for @links;
    my $room = $width - $links_width - 2;
    $room = 0 if $room < 0;
    # A warning that the app does not use this mod folder comes after the status, in light orange. The status gets
    # shorter for it, but the place and the sort always show first.
    my $warning = $state->{other_root} ? phrase('shared.h2macos_does_not_use_this_mod_folder') : '';
    my $status_room = $room - ($warning ne '' ? text_width($warning) + 2 : 0);
    my $least = text_width(phrase('render_list.place_sort_filters', place => $place, sort => phrase($SORTS[ $list->{sort} ]{title}), filters => ''));
    $status_room = $least if $status_room < $least;
    $status_room = $room if $status_room > $room;
    my $left = fit($status, $status_room);
    my $used = text_width($left);
    if ($warning ne '' && $room - $used > 3) {
        $warning = fit($warning, $room - $used - 2);
        $left .= '  ' . paint('message', $warning);
        $used += 2 + text_width($warning);
    }
    my $gap = $width - $used - $links_width;
    $gap = 1 if $gap < 1;
    my $line = $left . (' ' x $gap);
    my $x = $used + $gap + 1;
    my %at;
    for my $n (0 .. $#links) {
        my ($id, $label) = @{ $links[$n] };
        if ($n) { $line .= '  '; $x += 2 }
        $line .= paint_label($label, 0);
        $at{$id} = [$x, $x + text_width($label) - 1];
        $x += text_width($label);
    }
    my $rule = list_status_room($height) == 3 ? paint_edge("\x{2500}" x ($width > 0 ? $width : 1)) : undef;
    my $y = $above + (defined $rule ? 2 : 1);
    my $screen = screen($state);
    $screen->{back_at} = { y => $y, x1 => $at{back}[0], x2 => $at{back}[1] };
    $screen->{"${_}_at"} = $at{$_} ? { y => $y, x1 => $at{$_}[0], x2 => $at{$_}[1] } : undef for qw(sort filters);
    return (defined $rule ? ($rule, $line, $rule) : ($line));
}

# One frame of the spinner. It changes eight times each second.
my @SPINNER = map { chr } 0x280B, 0x2819, 0x2839, 0x2838, 0x283C, 0x2834, 0x2826, 0x2827, 0x2807, 0x280F;
sub spinner {
    return $SPINNER[ int(Time::HiRes::time() * 8) % @SPINNER ];
}

# Returns the open confirmation as (top, left, lines), to draw over the list. top and left count from 1.
sub render_box {
    my ($state, $width, $height) = @_;
    my $box    = $state->{dialog};
    my $dialog = $box;
    my $inner  = $width - 4 < 76 ? $width - 4 : 76;
    my $title  = join "\n", wrap(clean($box->{title}), $inner);
    my @text   = (
        (map { paint('message', fit($_, $inner)) } split /\n/, $title),
        # The empty line is between the title and the text, so a question without text does not need it.
        (map { fit($_, $inner) } (@{ $box->{text} } ? '' : ()), map { wrap_indented($_, $inner) } @{ $box->{text} }),
    );

    # A question that asks for text shows it in a box under the text. The box does not scroll with the text.
    my @input = $box->{input} ? input_box($box->{input}, $inner, $state->{field} && $state->{field}{in_dialog}) : ();
    my ($style, $shown, $total) = dialog_button_style($dialog, $inner, $height - @input, scalar @text);
    my $button_top = dialog_button_top($dialog, $inner, $shown);
    my ($drawn, %spans) = dialog_button_lines($dialog, $inner, $style, $button_top, $shown);
    my @button_lines = @$drawn;
    my $button_lines = @button_lines;
    $dialog->{button_lines} = $button_lines;
    $dialog->{style} = $style;
    my $rows    = dialog_rows(page_size($height) - @input, $button_lines);
    $rows       = @text if $rows > @text;
    my $max_top = @text - $rows;
    $box->{top} = $max_top if $box->{top} > $max_top;
    my ($first, $last) = ($box->{top}, $box->{top} + $rows - 1);
    my @range;
    push @range, phrase('render_box.lines_first_last_of_total_up_down', first => $first + 1, last => $last + 1, total => scalar(@text)) if $max_top;
    push @range, phrase('render_box.buttons_first_last_of_total', first => $button_top + 1, last => $button_top + $shown, total => $total)
        if $shown < $total;
    my $range = join '  ', @range;

    my $edge  = "\x{2500}" x ($inner + 2);
    my $side  = "\x{2502}";
    my @lines = (
        "\x{250C}$edge\x{2510}",
        (map { "$side $_ $side" }
            @text[$first .. $last],
            @input,
            paint('help', fit($range, $inner)),
            @button_lines),
        "\x{2514}$edge\x{2518}",
    );
    my $top  = 1 + int(($height - 1 - @lines) / 2);
    my $left = 1 + int(($width - $inner - 4) / 2);
    $top = 1 if $top < 1;
    # The button text starts two columns in: the border, then one space.
    $dialog->{button_at} = {
        y1 => $top + @lines - $button_lines - 1,
        y2 => $top + @lines - 2,
        x => $left + 2,
        per_row => { full => 3, shared => 2, line => 1 }->{$style},
        first => $button_top,
        spans => \%spans,
    };
    # The text box is below the border and the text lines that show.
    $dialog->{input_at} = @input ? { y1 => $top + 1 + ($last - $first + 1), y2 => $top + ($last - $first + 1) + @input } : undef;
    return ($top, $left, @lines);
}

# The box for the text that the user types in a question: { label, text }. The label is in the top border. While the
# user types, the border is light orange, and a block after the text shows where the next letter goes. A long text
# shows its end. With NO_COLOR, the border has no color, but the block stays.
sub input_box {
    my ($input, $inner, $active) = @_;
    my $room  = $inner - 4;
    $room = 1 if $room < 1;
    my $label = " $input->{label} ";
    $label = fit($label, $room) if text_width($label) > $room;
    my $text  = $input->{text} // '';
    my $cursor_width = $active ? 1 : 0;
    my $shown = text_width($text) > $room - $cursor_width ? fit_end($text, $room - $cursor_width) : $text;
    my $body  = $shown . ($active ? paint('selected', ' ') : '') . (' ' x ($room - text_width($shown) - $cursor_width));
    my $border = sub { my ($line) = @_; return $active ? paint('message', $line) : paint_edge($line) };
    my $side  = $border->("\x{2502}");
    return (
        $border->("\x{250C}\x{2500}" . $label . ("\x{2500}" x ($room - text_width($label) + 1)) . "\x{2510}"),
        "$side $body $side",
        $border->("\x{2514}" . ("\x{2500}" x ($room + 2)) . "\x{2518}"),
    );
}

# The buttons of a question, from left to right. A question has Cancel and its action. A question can list its
# own buttons instead. Each one has an id, a label and what it does. Cancel is the last one in that list.
sub dialog_buttons {
    my ($dialog) = @_;
    return @{ $dialog->{buttons} } if $dialog->{buttons};
    return (
        { id => 'cancel',  label => phrase('shared.cancel') },
        { id => 'confirm', label => defined $dialog->{action} ? $dialog->{action} : '' },
    );
}

# The buttons that go on each row. Each one is [button, label width]. A button moves to a new row when it does not fit.
sub dialog_button_layout {
    my ($dialog, $inner) = @_;
    my $most = $inner > 6 ? $inner - 6 : 1;
    # A stack has one button on each line, as wide as the question.
    return map { [[$_, $most]] } dialog_buttons($dialog) if $dialog->{stack};
    my @rows = ([]);
    my $used = 0;
    # A button in a box has its borders too. A button on a line has only the spaces and the arrow.
    my $extra = $dialog->{line} ? 4 : 6;
    for my $button (dialog_buttons($dialog)) {
        my $label = text_width(button_label($button));
        $label = $most if $label > $most;
        my $wide = $label + $extra;
        if (@{ $rows[-1] } && $used + 2 + $wide > $inner) {
            push @rows, [];
            $used = 0;
        }
        $used += 2 if @{ $rows[-1] };
        $used += $wide;
        push @{ $rows[-1] }, [$button, $label];
    }
    return @rows;
}

# How the buttons of a question are drawn, so that they fit in the window. Returns the style, the number of rows
# of buttons to show, and the number of rows in all. The styles are: full (a box for each button), shared (a
# stack of boxes with shared borders), and line (one line for each row, without boxes).
# The box also needs its borders, the line for scrolling, and some text.
sub dialog_button_style {
    my ($dialog, $inner, $height, $text_lines) = @_;
    my $rows = scalar(my @all = dialog_button_layout($dialog, $inner));
    my $text = $text_lines < 3 ? $text_lines : 3;
    my $room = $height - 3 - $text;
    # A question with line set never has boxes, so that more buttons fit on a row.
    return ('line', $rows, $rows) if $dialog->{line} && $rows <= $room;
    return ('full', $rows, $rows) if !$dialog->{line} && 3 * $rows <= $room;
    return ('shared', $rows, $rows) if $dialog->{stack} && 2 * $rows + 1 <= $room;
    return ('line', $rows, $rows) if $rows <= $room;
    # Even one line for each row does not fit: show the rows near the selected button, and scroll.
    my $most = $height - 4;
    $most = 1 if $most < 1;
    return ('line', ($rows < $most ? $rows : $most), $rows);
}

# The first row of buttons to show, so that the selected button can be seen.
sub dialog_button_top {
    my ($dialog, $inner, $shown) = @_;
    my @rows = dialog_button_layout($dialog, $inner);
    my ($selected) = grep { my $r = $_; grep { $_->[0]{id} eq $dialog->{choice} } @{ $rows[$r] } } 0 .. $#rows;
    $selected //= 0;
    my $top = $dialog->{button_top} // 0;
    $top = $selected if $selected < $top;
    $top = $selected - $shown + 1 if $selected > $top + $shown - 1;
    $top = @rows - $shown if $top > @rows - $shown;
    $top = 0 if $top < 0;
    return $dialog->{button_top} = $top;
}

# The buttons, drawn like Home buttons. Returns the lines (three for each row) and the click spans.
# A span is [row, first column, end column].
sub dialog_button_lines {
    my ($dialog, $inner, $style, $first, $shown) = @_;
    $style //= 'full';
    my @out;
    my %spans;
    my @all = dialog_button_layout($dialog, $inner);
    $first //= 0;
    $shown //= @all;
    my @rows = @all[$first .. $first + $shown - 1];
    if ($style eq 'line') {
        # One line for each row of buttons, without boxes.
        for my $row (0 .. $#rows) {
            my $line = '';
            my $at = 0;
            for my $i (0 .. $#{ $rows[$row] }) {
                my ($button, $label_w) = @{ $rows[$row][$i] };
                if ($i) {
                    $line .= '  ';
                    $at += 2;
                }
                my $on = $dialog->{choice} eq $button->{id};
                my $body = ' ' . button_mark($on) . fit(button_label($button), $label_w) . ' ';
                my $wide = text_width($body);
                $spans{ $button->{id} } = [$first + $row, $at, $at + $wide];
                $line .= $button->{off} && !$ENV{NO_COLOR} ? paint('disabled', $body) : paint_label($body, $on);
                $at += $wide;
            }
            push @out, $line . ' ' x ($inner - $at);
        }
        return \@out, %spans;
    }
    if ($style eq 'shared') {
        # One button on each line, with a shared border between two buttons.
        for my $row (0 .. $#rows) {
            my ($button, $label_w) = @{ $rows[$row][0] };
            my $on = $dialog->{choice} eq $button->{id};
            my @shape = button_box(button_label($button), $label_w, $on);
            my $wide = text_width($shape[0]);
            my $pad = ' ' x ($inner - $wide);
            my $edge = $row ? "\x{251C}" . substr($shape[0], 1, -1) . "\x{2524}" : $shape[0];
            # A shared border is orange if the button above it or below it is highlighted.
            my $above = $row && $dialog->{choice} eq $rows[$row - 1][0][0]{id};
            my $above_off = $row && $rows[$row - 1][0][0]{off};
            push @out, paint_box_line($edge, 0, $on || $above, $button->{off} && (!$row || $above_off)) . $pad,
                paint_box_line($shape[1], 1, $on, $button->{off}) . $pad;
            push @out, paint_box_line($shape[2], 2, $on, $button->{off}) . $pad if $row == $#rows;
            $spans{ $button->{id} } = [$first + $row, 0, $wide];
        }
        return \@out, %spans;
    }
    for my $row (0 .. $#rows) {
        my @line = ('', '', '');
        my $at = 0;
        for my $i (0 .. $#{ $rows[$row] }) {
            my ($button, $label_w) = @{ $rows[$row][$i] };
            if ($i) {
                $line[$_] .= '  ' for 0 .. 2;
                $at += 2;
            }
            my $on = $dialog->{choice} eq $button->{id};
            my @shape = button_box(button_label($button), $label_w, $on);
            my $wide = text_width($shape[0]);
            $spans{ $button->{id} } = [$first + $row, $at, $at + $wide];
            $line[$_] .= paint_box_line($shape[$_], $_, $on, $button->{off}) for 0 .. 2;
            $at += $wide;
        }
        my $pad = $inner - $at;
        $line[$_] .= ' ' x $pad for 0 .. 2;
        push @out, @line;
    }
    return \@out, %spans;
}

# Returns the id of the button that the click is on, using the position from the last draw.
# The label of a button in a question. A gray button that cannot be used says so without color.
sub button_label {
    my ($button) = @_;
    return $button->{label} . ($button->{off} && $ENV{NO_COLOR} ? phrase('menu_lines.not_available') : '');
}

sub dialog_button_at {
    my ($state, $x, $y) = @_;
    my $at = $state->{dialog} && $state->{dialog}{button_at} or return;
    return if $y < $at->{y1} || $y > $at->{y2};
    my $row    = ($at->{first} || 0) + int(($y - $at->{y1}) / ($at->{per_row} || 3));
    my $offset = $x - $at->{x};
    for my $id (keys %{ $at->{spans} }) {
        my ($span_row, $from, $to) = @{ $at->{spans}{$id} };
        return $id if $span_row == $row && $offset >= $from && $offset < $to;
    }
    return;
}

# Returns the whole screen if the window is too small for the list or confirmation, or nothing if it isn't.
sub render_too_small {
    my ($state, $width, $height) = @_;
    return unless $state->{too_small};
    # How to quit always shows. The request to make the terminal larger uses the lines that are left.
    my @quit = wrap(phrase('shared.esc_or_q_quit'), $width);
    my @ask = wrap(phrase('render_too_small.please_make_your_terminal_larger'), $width);
    my $room = $height - @quit;
    $room = 0 if $room < 0;
    $#ask = $room - 1 if @ask > $room;
    my @lines = (@ask, @quit);
    $#lines = $height - 1 if @lines > $height;
    return map { fit($_, $width) } @lines;
}

# Splits text into lines. Words that are too long are split too, so none of the text is lost.
sub wrap {
    my ($text, $width) = @_;
    my @lines = ('');
    for my $word (split / /, $text) {
        my $gap = length $lines[-1] ? ' ' : '';
        if (text_width("$lines[-1]$gap$word") <= $width) {
            $lines[-1] .= "$gap$word";
            next;
        }
        push @lines, '' if length $lines[-1];
        # Keep accents with the letter they belong to.
        for my $letter ($word =~ /\X/g) {
            push @lines, '' if length $lines[-1] && text_width("$lines[-1]$letter") > $width;
            $lines[-1] .= $letter;
        }
    }
    return @lines;
}

# Like wrap, but keeps any spaces at the start on every line. A line that starts with "- " is a list item: the lines
# after its first line start under its text. Cleans the text too.
sub wrap_indented {
    my ($text, $width) = @_;
    my ($indent, $bullet) = $text =~ /^( *)((?:- )?)/;
    my $hang = ' ' x length $bullet;
    my @lines = wrap(clean(substr $text, length "$indent$bullet"), $width - length "$indent$bullet");
    return map { $indent . ($_ ? $hang : $bullet) . $lines[$_] } 0 .. $#lines;
}

# Returns the columns that fit, each as [column, width]. $sorted is the key of the column that has to stay.
sub lay_out {
    my ($width, $sorted) = @_;
    my @shown = @COLUMNS;
    for my $rule (@HIDE_ORDER) {
        my ($key, $room) = @$rule;
        next if $key eq $sorted;
        last if spare_width($width, @shown) >= $room;
        @shown = grep { $_->{key} ne $key } @shown;
    }

    my $spare = spare_width($width, @shown);
    my $flexible = (grep { $_->{key} eq 'description' } @shown) ? 'description' : 'name';
    my ($left, @layout) = ($width);
    for my $column (@shown) {
        my $size = $column->{width} + ($column->{key} eq $flexible ? $spare : 0);
        $size = 1     if $size < 1;
        $size = $left if $size > $left;
        last if $size < 1;    # only in tiny windows
        push @layout, [$column, $size];
        $left -= $size + 2;
    }
    return @layout;
}

# The space left after the columns' own widths and the two spaces between them.
sub spare_width {
    my ($width, @columns) = @_;
    $width -= $_->{width} for @columns;
    return $width - 2 * $#columns;
}

# Only the sorted column's heading has a style: bold light orange. The other headings are plain.
sub format_headings {
    my ($layout, $width, $sorted) = @_;
    return join_cells($layout, $width, map {
        my ($column, $size) = @$_;
        paint($column->{key} eq $sorted ? 'sorted' : '', align($column, $size, length $column->{title} ? phrase($column->{title}) : ''));
    } @$layout);
}

# Colors each column if $colored is set. The selected row uses one style all the way across instead.
sub format_row {
    my ($layout, $width, $row, $colored) = @_;
    return join_cells($layout, $width, map {
        my ($column, $size) = @$_;
        my $text = $row->{ $column->{key} };
        $text = $column->{format}->($text) if $column->{format};
        my $color = $column->{key} eq 'mark' && $row->{off} ? 'disabled'
            : $column->{key} eq 'compat' ? $row->{compat_color} : $column->{color};
        $column->{key} eq 'name'          ? format_name($row, $size, $colored)
            : $column->{key} =~ /\A(?:author|description)\z/
            ? paint_search($colored && $color, align($column, $size, $text), $text, $row->{search}, !$colored)
            : paint($colored && $color, align($column, $size, $text));
    } @$layout);
}

# Paints a cell, and marks the text that matches the search. $shown is the cell after fit, and $text is the full
# text before fit. $selected is true in the selected row, which has one style all the way across: after each
# match, that style starts again.
sub paint_search {
    my ($color, $shown, $text, $needle, $selected) = @_;
    my $spans = length($needle // '') ? search_spans($text, $needle) : [];
    return paint($color, $shown) unless @$spans;
    my @shown = split //, $shown;
    my @text  = split //, $text;
    # fit keeps the start of the text. A cut text ends with an ellipsis, and the rest is padding.
    my $kept = 0;
    $kept++ while $kept < @shown && $kept < @text && $shown[$kept] eq $text[$kept];
    my %in;
    for my $span (@$spans) {
        $in{$_} = 1 for $span->[0] .. ($span->[1] < $kept ? $span->[1] : $kept) - 1;
    }
    my ($out, $part, $now) = ('', '', 0);
    my $flush = sub {
        return unless length $part;
        $out .= $now ? paint('match', $part) . ($selected ? "\e[$COLORS{selected}m" : '') : paint($color, $part);
        $part = '';
    };
    for my $i (0 .. $#shown) {
        my $match = $in{$i} ? 1 : 0;
        if ($match != $now) { $flush->(); $now = $match }
        $part .= $shown[$i];
    }
    $flush->();
    return $out;
}

# "Name 1.2.3", or "Name 1.0.0 \x{2192} 1.2.3" if an older version is installed. If it's too long, the name is
# shortened and the version kept, unless that would leave fewer than 8 columns for the name. In that case only
# the name is shown.
sub format_name {
    my ($row, $size, $colored) = @_;
    my $color   = $colored && ($row->{off} ? 'disabled' : $row->{installed} ? 'installed' : 'name');
    my $version = defined $row->{older} ? " $row->{older} \x{2192} $row->{version}" : " $row->{version}";
    my $wanted  = text_width($row->{name});
    my $room    = $size - text_width($version);
    my $selected = !$colored;
    return paint_search($color, fit($row->{name}, $size), $row->{name}, $row->{search}, $selected)
        if $room < $wanted && $room < 8;

    my $name_size = $wanted < $room ? $wanted : $room;
    return paint_search($color, fit($row->{name}, $name_size), $row->{name}, $row->{search}, $selected)
        . paint($colored && 'version', fit($version, $size - $name_size));
}

# Cuts or pads a column's text to $size.
sub align {
    my ($column, $size, $text) = @_;
    $text = ' ' x ($size - length $text) . $text if $column->{right} && length $text < $size;
    return fit($text, $size);
}

# Joins cells, already sized to match the layout, into a line exactly $width columns wide.
sub join_cells {
    my ($layout, $width, @cells) = @_;
    my $used = 2 * $#cells;
    $used += $_->[1] for @$layout;
    return join('  ', @cells) . ' ' x ($width - $used);
}

# 2026-11-29T22:39:06Z -> 2026-11-29
sub format_date { return substr $_[0], 0, 10 }

# 1234567 -> 1,234,567
sub format_number {
    my ($number) = @_;
    1 while $number =~ s/^(-?\d+)(\d{3})/$1,$2/;
    return $number;
}

# Adds a color from %COLORS. If NO_COLOR is set (see no-color.org), only the selected row is styled.
sub paint {
    my ($color, $text) = @_;
    return $text if !$color || $text eq '';
    return "\e[4m$text\e[0m" if $ENV{NO_COLOR} && $color eq 'match';    # underline is not a color
    return $text if $ENV{NO_COLOR} && $color ne 'selected';
    return "\e[$COLORS{$color}m$text\e[0m";
}

# Cuts or pads text to exactly $width terminal columns. Emoji and CJK characters take two.
# Like fit, but keeps the end of a long text, so the last typed characters stay on screen.
sub fit_end {
    my ($text, $width) = @_;
    return fit($text, $width) if $width < 2 || text_width($text) <= $width;
    my @chars = $text =~ /\X/g;
    my ($out, $used) = ('', 0);
    while (@chars) {
        my $size = text_width($chars[-1]);
        last if $used + $size > $width - 1;
        $out = pop(@chars) . $out;
        $used += $size;
    }
    return "\x{2026}" . $out . ' ' x ($width - 1 - $used);
}

sub fit {
    my ($text, $width) = @_;
    return '' if $width < 1;
    my ($out, $used, $out_short, $used_short) = ('', 0, '', 0);
    for my $char (split //, $text) {
        my $size = text_width($char);
        if ($used + $size > $width) {
            return $out_short . "\x{2026}" . ' ' x ($width - $used_short - 1);
        }
        $out  .= $char;
        $used += $size;
        ($out_short, $used_short) = ($out, $used) if $used < $width;
    }
    return $out . ' ' x ($width - $used);
}

# How many terminal columns the text takes up.
sub text_width {
    my ($text) = @_;
    my $wide   = () = $text =~ /[\p{EA=W}\p{EA=F}]/g;
    my $marks  = () = $text =~ /[\p{Mn}\p{Me}]/g;
    return length($text) + $wide - $marks;
}

