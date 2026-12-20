# ---- Drawing ----

# Rows that fit between the two lines above the list and the two below it.
# The rows between the two top lines and the key line.
sub page_size {
    my ($height) = @_;
    return $height > 4 ? $height - 3 : 1;
}

# A list has two lines at the top: the key to the C and I columns, then the headings. Below the rows is the status
# line, with a rule above and below it when the window is tall enough. Then the key line.
my $LIST_TOP = 3;    # the screen line of the first row
sub list_status_room {
    my ($height) = @_;
    return $height >= 10 ? 3 : 1;
}

sub list_page_size {
    my ($height) = @_;
    my $page = $height - 1 - ($LIST_TOP - 1) - list_status_room($height);
    return $page < 1 ? 1 : $page;
}

# The key to the C and I columns, with each compatibility mark in its color.
sub column_key {
    my ($width) = @_;
    my %marks = map { $_ => $COMPAT_MARK{$_} } keys %COMPAT_MARK;
    my $line = fit(phrase('render_list.column_key',
        works => $marks{'Works'}[0], no_problems => $marks{'No problems found'}[0], partly => $marks{'Partly works'}[0],
        does_not_work => $marks{'Does not work'}[0], not_a_mod => $marks{'Not a game mod'}[0]), $width);
    for my $mark (values %marks) {
        my ($text, $color) = @$mark;
        $line =~ s/\Q$text\E/paint($color, $text)/ge;
    }
    return $line;
}

# Returns the screen as a list of lines.
sub render_screen {
    my ($state, $width, $height) = @_;
    my @lines = current_list($state) ? render_list($state, $width, $height) : render_menu($state, $width, $height);
    return (@lines, render_footer($state, $width));
}

# The last two lines of every screen: what's happening, then the keys.
# One line with the keys. There is no status line. While the user types, the line shows the typed text.
# The key line, with the versions at the bottom right when there is room.
sub render_footer {
    my ($state, $width) = @_;
    my $version = footer_versions($state);
    # The keys come first: the version shows only if all of them fit next to it. One empty column after the
    # version, because some terminals, such as Terminal, do not draw the last column.
    my $keys = render_footer_keys($state, $width);
    my $used = text_width($keys =~ s/\e\[[\d;]*m//gr =~ s/\s+\z//r);
    my $room = $width - text_width($version) - 2;
    return $keys if $used + 2 > $room;
    return render_footer_keys($state, $room) . ' ' . paint('help', $version) . ' ';
}

# The Hell2Pomegranate version in the game, then this app's version. Before the library check, only this app's version.
sub footer_versions {
    my ($state) = @_;
    my $libraries = $state->{libraries} || {};
    my $active = ($libraries->{active} || {})->{kind} // '';
    my $h2pom = defined $libraries->{h2macos_version} ? $libraries->{h2macos_version}
        : $active eq 'known_h2macos' ? phrase('shared.unknown')
        : ($libraries->{state} // '') eq 'not_installed' ? phrase('render_footer.h2pom_not_installed')
        : undef;
    return defined $h2pom
        ? phrase('render_footer.versions', h2pom => $h2pom, version => $APP_VERSION)
        : phrase('render_footer.version', version => $APP_VERSION);
}

sub render_footer_keys {
    my ($state, $width) = @_;
    my $field = $state->{field};
    # A field that belongs to a box shows over the box. Other fields are hidden while a box is open.
    if ($field && (!$state->{dialog} || $field->{in_dialog})) {
        my $line = $field->{search}
            ? phrase('render_footer.search_text')
            : phrase('render_footer.field_text', prompt => $field->{prompt} // '', text => $field->{text});
        return paint('help', fit_end($line, $width));
    }
    # While the app works, an orange line with a spinner takes the place of the keys.
    # A change says what it does. Other work says Working.
    my $status = $state->{changing} && $state->{change} && $state->{change}{text} || phrase('render_footer.working');
    return paint('message', fit(spinner() . ' ' . $status, $width)) if app_busy($state) && !$state->{dialog};
    my $list  = current_list($state);
    my $first = @{ $state->{screens} } < 2;
    return paint('help', fit(
              $state->{dialog} ? phrase($state->{dialog}{stack} ? 'render_footer.stack_keys' : 'render_footer.dialog_keys')
            : landing_board($state) ? phrase('render_footer.home_keys')
            : $list ? phrase('render_footer.list_keys')
            : phrase('render_footer.menu_keys', value => ($first ? phrase('shared.esc_or_q_quit') : phrase('render_footer.esc_or_q_back'))),
            $width));
}

# Home. The mark stays at the top right. The buttons are centered.
sub landing_board {
    my ($state) = @_;
    my $screen = eval { screen($state) } or return 0;
    return $screen->{name} eq 'landing';
}

# The Home mark. Three rows, drawn with the same line characters as a question box.
my @LOGO = (
    "\x{2577} \x{2577}\x{250C}\x{2500}\x{2510}\x{250C}\x{252C}\x{2510}\x{250C}\x{2500}\x{2510}\x{250C}\x{2500}\x{2574}\x{250C}\x{252C}\x{2510}\x{250C}\x{2500}\x{2510}\x{2576}\x{252C}\x{2510}\x{250C}\x{2500}\x{2510}",
    "\x{251C}\x{2500}\x{2524}\x{250C}\x{2500}\x{2518}\x{2502}\x{2502}\x{2502}\x{251C}\x{2500}\x{2524}\x{2502}  \x{2502}\x{2502}\x{2502}\x{2502} \x{2502} \x{2502}\x{2502}\x{2514}\x{2500}\x{2510}",
    "\x{2575} \x{2575}\x{2514}\x{2500}\x{2574}\x{2575} \x{2575}\x{2575} \x{2575}\x{2514}\x{2500}\x{2574}\x{2575} \x{2575}\x{2514}\x{2500}\x{2518}\x{2576}\x{2534}\x{2518}\x{2514}\x{2500}\x{2518}",
);

# Groups that share a row when the window is wide enough. Each group is centered.
# Discord and GitHub are not buttons. They stay on the bottom left.
my @LANDING_GROUPS = (
    [qw(modded unmodded)],
    [qw(mods profiles)],
    [qw(developer advanced)],
    [qw(update)],
    [qw(updates)],
);
my @LANDING_LINKS = qw(discord repo quit);

# Puts the mark on the right. A narrow window keeps the right side of the mark.
# The 2 is light orange. The rest of the mark stays light green.
sub logo_line {
    my ($text, $width) = @_;
    return '' if $width < 1;
    my @chars = $text =~ /\X/g;
    my @two = (0) x @chars;
    if ($text eq 'h2macmods') {
        $two[$_] = 1 for grep { ($chars[$_] || '') eq '2' } 0 .. $#chars;
    }
    else {
        # The 2 is the second letter, columns 3 through 5.
        $two[$_] = 1 for grep { $_ <= $#chars } 3, 4, 5;
    }
    while (@chars && text_width(join '', @chars) > $width) {
        shift @chars;
        shift @two;
    }
    my $art = '';
    my $i = 0;
    while ($i <= $#chars) {
        my $on = $two[$i] ? 1 : 0;
        my $run = '';
        while ($i <= $#chars && (($two[$i] ? 1 : 0) == $on)) {
            $run .= $chars[$i++];
        }
        $art .= paint($on ? 'logo_two' : 'logo', $run);
    }
    my $used = 0;
    $used += text_width($_) for @chars;
    my $pad = $width - $used;
    return (' ' x ($pad > 0 ? $pad : 0)) . $art;
}

# Light green for a Home border. Button text is light green, and white when highlighted.
# With NO_COLOR, only the highlighted button stays marked.
sub paint_edge {
    my ($text) = @_;
    return '' if !defined $text || $text eq '';
    return $text if $ENV{NO_COLOR};
    return paint('button', $text);
}

sub paint_label {
    my ($text, $on) = @_;
    return '' if !defined $text || $text eq '';
    return paint('selected', $text) if $on && $ENV{NO_COLOR};
    return paint($on ? 'label_on' : 'label', $text);
}

# $row is 0, 1, or 2. The border is light green, and light orange when the button is highlighted. The label is white
# when the button is highlighted. A button that cannot be used ($off) is dim, with no green or orange. The arrow still
# shows when it is selected.
sub paint_box_line {
    my ($line, $row, $on, $off, $tint) = @_;
    return paint('selected', $line) if $on && $ENV{NO_COLOR};
    return ($ENV{NO_COLOR} ? $line : paint('disabled', $line)) if $off;
    # A tinted button, such as the update button, has its own color. Its label is white when highlighted.
    my $edge = $on ? sub { paint('message', $_[0]) } : $tint && !$ENV{NO_COLOR} ? sub { paint($tint, $_[0]) } : \&paint_edge;
    return $edge->($line) if $row != 1;
    my @chars = $line =~ /\X/g;
    return $edge->($line) if @chars < 2;
    my $text = join('', @chars[1 .. $#chars - 1]);
    my $label = $tint && !$ENV{NO_COLOR} && !$on ? paint($tint, $text) : paint_label($text, $on);
    return $edge->($chars[0]) . $label . $edge->($chars[-1]);
}

# A Home button label. A dimmed button is gray. With NO_COLOR there is no gray, so it keeps the
# words that say it is not available.
sub landing_label {
    my ($line) = @_;
    return $ENV{NO_COLOR} ? $line->{text} : $line->{item}{text};
}

# The first Home button to mark when the screen has no selection yet. A dimmed start is not marked first.
sub landing_default_id {
    my (@items) = @_;
    for my $id (qw(modded unmodded mods)) {
        return $id if grep { $_->{item}{id} eq $id && !$_->{part} && !$_->{item}{error} } @items;
    }
    return @items ? $items[0]{item}{id} : undef;
}

# One button, with the same border as a question. A space comes first, then a right arrow when
# this button is selected, and spaces when it is not. $inner is the label width.
sub button_mark {
    my ($selected) = @_;
    return $selected ? "\x{2192} " : '  ';
}

sub button_box {
    my ($text, $inner, $selected) = @_;
    $inner = 1 if $inner < 1;
    my $body = ' ' . button_mark($selected) . fit($text, $inner);
    my $bar  = "\x{2500}" x (text_width($body) + 1);
    return (
        "\x{250C}$bar\x{2510}",
        "\x{2502}$body \x{2502}",
        "\x{2514}$bar\x{2518}",
    );
}

# Rows of Home, in menu order. A button pair shares a row when both boxes fit.
# A label that does not fit in a box stays a text line, so none of the words are lost.
# Each row is { indices => [...], button => 1 or 0, inner => width }.
sub landing_rows {
    my ($lines, $width) = @_;
    my $max_inner = $width > 6 ? $width - 6 : 1;
    my %group_of;
    for my $group (@LANDING_GROUPS) {
        $group_of{$_} = $group for @$group;
    }
    my @first;
    for my $i (0 .. $#$lines) {
        next if $lines->[$i]{part};
        push @first, { id => $lines->[$i]{item}{id}, index => $i };
    }
    my @rows;
    my @link_row;
    my $n = 0;
    while ($n <= $#first) {
        my $item = $first[$n];
        if (grep { $_ eq $item->{id} } @LANDING_LINKS) {
            push @link_row, $item->{index};
            $n++;
            next;
        }
        my $group = $group_of{ $item->{id} };
        my $fits = $group && text_width(landing_label($lines->[ $item->{index} ])) <= $max_inner;
        if (!$fits) {
            push @rows, map { { indices => [$_], button => 0 } }
                grep { $lines->[$_]{item}{id} eq $item->{id} } 0 .. $#$lines;
            $n++;
            next;
        }
        my @run = ($item);
        $n++;
        while ($n <= $#first) {
            my $next = $first[$n];
            my $same = $group_of{ $next->{id} } && $group_of{ $next->{id} } == $group;
            my $next_fits = $same && text_width(landing_label($lines->[ $next->{index} ])) <= $max_inner;
            last if !$next_fits;
            push @run, $next;
            $n++;
        }
        my $inner = 0;
        for my $one (@run) {
            my $size = text_width(landing_label($lines->[ $one->{index} ]));
            $inner = $size if $size > $inner;
        }
        $inner = $max_inner if $inner > $max_inner;
        my $box = $inner + 6;
        my $side = @run * $box + (@run - 1) * 2 <= $width;
        my @chunks = $side ? \@run : map { [$_] } @run;
        for my $chunk (@chunks) {
            my $chunk_inner = $inner;
            if (@$chunk == 1 && !$side) {
                $chunk_inner = text_width(landing_label($lines->[ $chunk->[0]{index} ]));
                $chunk_inner = $max_inner if $chunk_inner > $max_inner;
                $chunk_inner = 1 if $chunk_inner < 1;
            }
            push @rows, {
                indices => [map { $_->{index} } @$chunk],
                button  => 1,
                inner   => $chunk_inner,
            };
        }
    }
    push @rows, { indices => \@link_row, button => 0, links => 1 } if @link_row;
    return \@rows;
}

# Moves the Home selection by rows and columns. A wide row uses Left and Right.
# Up and Down keep the column, including through a row that has one button.
sub landing_move {
    my ($state, $lines, $at, $action) = @_;
    my $screen = screen($state);
    delete $screen->{landing_auto}
        if $action =~ /^(?:left|right|up|down|page_up|page_down|top|bottom)\z/;
    my $rows = landing_rows($lines, $state->{width} || 80);
    return if !@$rows;
    my ($row, $col) = (0, 0);
    for my $r (0 .. $#$rows) {
        for my $c (0 .. $#{ $rows->[$r]{indices} }) {
            ($row, $col) = ($r, $c) if $rows->[$r]{indices}[$c] == $at;
        }
    }
    $screen->{landing_col} = $col if @{ $rows->[$row]{indices} } > 1;
    my $memory = @{ $rows->[$row]{indices} } > 1 ? $col : ($screen->{landing_col} // 0);
    my ($next_row, $next_col) = ($row, $col);
    if ($action eq 'left' || $action eq 'right') {
        my $step = $action eq 'right' ? 1 : -1;
        my $try = $col + $step;
        $next_col = $try if $try >= 0 && $try <= $#{ $rows->[$row]{indices} };
    }
    elsif ($action eq 'up' || $action eq 'down' || $action eq 'page_up' || $action eq 'page_down') {
        my $step = $action eq 'down' ? 1 : $action eq 'up' ? -1 : $action eq 'page_down' ? 3 : -3;
        my $try = $row + $step;
        $try = 0 if $try < 0;
        $try = $#$rows if $try > $#$rows;
        $next_row = $try;
        my $last = $#{ $rows->[$try]{indices} };
        $next_col = $memory > $last ? $last : $memory;
        $next_col = 0 if $next_col < 0;
    }
    elsif ($action eq 'top') {
        ($next_row, $next_col) = (0, 0);
        $screen->{landing_col} = 0;
    }
    elsif ($action eq 'bottom') {
        $next_row = $#$rows;
        $next_col = 0;
    }
    $screen->{landing_col} = $next_col if @{ $rows->[$next_row]{indices} } > 1;
    my $index = $rows->[$next_row]{indices}[$next_col];
    my $line = $lines->[$index] or return;
    @$screen{qw(item part at)} = ($line->{item}{id}, $line->{part}, $index);
}

# Draws the Home mark, then the centered buttons, then the other lines. The mark stays put.
sub render_landing {
    my ($state, $width, $height) = @_;
    my $screen = screen($state);
    my @items = menu_lines($state, $width > 2 ? $width : 2);
    # The key line is the last line.
    my $room = $height > 1 ? $height - 1 : 1;
    return ('') x $room if !@items;
    # The library check can finish after the first draw. Until a line is chosen, follow the default.
    if (!defined $screen->{item} || $screen->{landing_auto}) {
        my $id = landing_default_id(@items);
        if (defined $id) {
            @$screen{qw(item part)} = ($id, 0);
            $screen->{landing_auto} = 1;
        }
    }
    my $at = menu_position($screen, @items);
    @$screen{qw(item part at)} = ($items[$at]{item}{id}, $items[$at]{part}, $at);

    my @logo = @LOGO;
    my $gap = 1;
    if ($room < @logo + $gap + 3) {
        @logo = ('h2macmods');
        $gap = 0;
    }
    # One empty column after the mark. Some terminals, such as Terminal, draw the last column too close to the edge.
    my @head = map { logo_line($_, $width - 1) . ($width > 0 ? ' ' : '') } @logo;
    # The profile in use is at the top left. The mark gives way to it in a narrow window.
    if ($width > 1) {
        my $profile = fit(profile_label($state), $width - 1) =~ s/ +\z//r;
        my $rest = $width - 1 - text_width($profile);
        $head[0] = paint('help', $profile) . ($rest > 0 ? ' ' . logo_line($logo[0], $rest - 1) : '') . ' ';
    }
    push @head, '' if $gap;
    if ($state->{other_root}) {
        my $warning = paint('message', fit(phrase('shared.h2macos_does_not_use_this_mod_folder'), $width));
        push @head, $warning;
    }

    my $rows = landing_rows(\@items, $width);
    my ($link_row) = grep { $_->{links} } @$rows;
    # Three lines when the window can still show a button. Otherwise keep the words only.
    my $link_room = !$link_row ? 0 : @head + 3 < $room ? 3 : 1;
    if (@head + $link_room > $room) {
        my $keep = $room - $link_room;
        @head = $keep > 0 ? @head[0 .. $keep - 1] : ();
    }
    my $body_room = $room - @head - $link_room;

    my @body;
    my $saw_button = 0;
    my $saw_text = 0;
    for my $row (@$rows) {
        next if $row->{links};
        if ($row->{button}) {
            push @body, { kind => 'blank' } if $saw_button;
            $saw_button = 1;
            push @body, { kind => 'boxes', row => $row };
        }
        else {
            push @body, { kind => 'blank' } if $saw_button && !$saw_text;
            $saw_text = 1;
            push @body, { kind => 'text', index => $row->{indices}[0] };
        }
    }

    my @expanded;
    my ($focus_first, $focus_last) = (0, 0);
    my $focus_set = 0;
    for my $part (@body) {
        if ($part->{kind} eq 'blank') {
            push @expanded, { line => '' };
            next;
        }
        if ($part->{kind} eq 'text') {
            my $i = $part->{index};
            my $selected = $i == $at;
            my $text = fit(($selected ? '> ' : '  ') . $items[$i]{text}, $width);
            # A label that does not fit in a box is light green, the same as a button label. A blocked one is gray.
            my $color = $selected ? 'selected' : !$items[$i]{item}{run} ? '' : $items[$i]{item}{error} ? 'disabled' : 'label';
            push @expanded, {
                line => paint($color, $text),
                hits => [{ x1 => 1, x2 => $width > 0 ? $width : 1, index => $i }],
            };
            if ($selected) {
                $focus_set = 1;
                $focus_first = $focus_last = $#expanded;
            }
            next;
        }
        my @boxes;
        my $row_w = 0;
        for my $i (@{ $part->{row}{indices} }) {
            my $chosen = $i == $at;
            my @shape = button_box(landing_label($items[$i]), $part->{row}{inner}, $chosen);
            my $box_w = text_width($shape[0]);
            my $on = $i == $at;
            push @boxes, { lines => \@shape, w => $box_w, index => $i, on => $on, off => $items[$i]{item}{error} ? 1 : 0, tint => $items[$i]{item}{tint} };
            $row_w += $box_w;
        }
        $row_w += 2 * (@boxes - 1) if @boxes > 1;
        my $x = int(($width - $row_w) / 2) + 1;
        $x = 1 if $x < 1;
        my @out = ('', '', '');
        my @hits;
        my $used = 0;
        my $selected = 0;
        for my $box (@boxes) {
            my $pad = $x - 1 - $used;
            $pad = 0 if $pad < 0;
            for my $r (0 .. 2) {
                $out[$r] .= (' ' x $pad) . paint_box_line($box->{lines}[$r], $r, $box->{on}, $box->{off}, $box->{tint});
            }
            push @hits, { x1 => $x, x2 => $x + $box->{w} - 1, index => $box->{index} };
            $used = $x + $box->{w} - 1;
            $x = $used + 3;
            $selected = 1 if $box->{on} && $box->{index} == $at;
        }
        my $tail = $used < $width ? ' ' x ($width - $used) : '';
        for my $r (0 .. 2) {
            push @expanded, { line => $out[$r] . $tail, hits => \@hits };
        }
        if ($selected) {
            $focus_set = 1;
            # Keep the label on screen. The borders can sit just outside a short window.
            $focus_first = $focus_last = $#expanded - 1;
        }
    }

    my $top = $screen->{body_top} || 0;
    if ($body_room > 0 && @expanded && $focus_set) {
        my $key = join ',', $at, $body_room, scalar @expanded, $width;
        if (($screen->{shown_for} // '') ne $key) {
            $top = scroll_span($top, $focus_first, $focus_last, $body_room, scalar @expanded);
            $screen->{shown_for} = $key;
        }
        else {
            $top = 0 if $top < 0;
            my $max = view_limit($body_room, scalar @expanded);
            $top = $max if $top > $max;
        }
        $screen->{body_top} = $top;
    }
    $screen->{body_count} = scalar @expanded;
    my @lines = @head;
    my @hits;
    my $y = @head + 1;
    if ($body_room > 0) {
        for my $i ($top .. $top + $body_room - 1) {
            last if $i > $#expanded;
            push @lines, $expanded[$i]{line};
            for my $hit (@{ $expanded[$i]{hits} || [] }) {
                push @hits, { %$hit, y1 => $y, y2 => $y };
            }
            $y++;
        }
    }
    push @lines, '' while @lines < $room - $link_room;
    if ($link_room) {
        my $rule = $link_room == 3 ? paint_edge("\x{2500}" x ($width > 0 ? $width : 1)) : '';
        push @lines, $rule if $rule ne '';
        my $link_line = '';
        my @link_hits;
        my $col = 1;
        my @links = map { { index => $_, shown => button_mark($_ == $at) . $items[$_]{item}{text} } } @{ $link_row->{indices} };
        $_->{width} = text_width($_->{shown}) for @links;
        # In a narrow window, the line starts at a later link, so the selected link shows.
        my ($sel) = grep { $links[$_]{index} == $at } 0 .. $#links;
        my $from = 0;
        my $span = sub { my ($a, $b) = @_; my $w = 2 * ($b - $a); $w += $links[$_]{width} for $a .. $b; $w };
        $from++ while defined $sel && $from < $sel && $span->($from, $sel) > $width;
        for my $link (@links[$from .. $#links]) {
            # Quit is at the right end of the line. The other links are at the left.
            my $gap = $col > 1 ? 2 : 0;
            if ($items[ $link->{index} ]{item}{id} eq 'quit') {
                my $room = $width - ($col - 1) - $link->{width};
                $gap = $room if $room > $gap;
            }
            last if $col > 1 && $col - 1 + $gap + $link->{width} > $width;
            $link_line .= (' ' x $gap) . paint_label($link->{shown}, $link->{index} == $at);
            $col += $gap;
            push @link_hits, { x1 => $col, x2 => $col + $link->{width} - 1, index => $link->{index} };
            $col += $link->{width};
        }
        $link_line .= ' ' x ($width - ($col - 1)) if $col - 1 < $width;
        push @lines, $link_line;
        push @hits, map { { %$_, y1 => scalar @lines, y2 => scalar @lines } } @link_hits;
        push @lines, $rule if $rule ne '';
    }
    $screen->{hits} = \@hits;
    return @lines;
}

# Scrolls so a block of lines stays on the page.
sub scroll_span {
    my ($top, $first, $last, $page, $count) = @_;
    return 0 if $page < 1;
    $top = $first if $first < $top;
    $top = $last - $page + 1 if $last >= $top + $page;
    $top = 0 if $top < 0;
    my $max = view_limit($page, $count);
    return $top > $max ? $max : $top;
}

