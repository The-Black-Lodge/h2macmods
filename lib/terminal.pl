# ---- Terminal ----

my $last_key = 0;    # when the last key arrived
my $pasting  = 0;    # whether Terminal is sending pasted text
my $pasted   = '';   # the pasted text so far, for text fields
our $MOUSE_REPORTING = 0;    # true only while the app is asking the terminal for mouse events

# A mouse report becomes one event, or nothing if this app cannot use it. $release is the button going up.
# A move with no button is a hover. The wheel does not use the release mark.
sub mouse_event {
    my ($code, $x, $y, $release) = @_;
    my $motion = $code & 32;
    my $bare = $code & ~(4 | 8 | 16 | 32);
    return if $release && $bare < 64;
    if ($bare == 64 || $bare == 65) {
        return if $release;
        return { kind => 'wheel', way => $bare == 64 ? 'up' : 'down', x => $x, y => $y };
    }
    return if $release || $x < 1 || $y < 1;
    # A terminal reports movement with no button held as button 3 plus the motion bit (35). A drag is not a hover.
    return { kind => 'hover', x => $x, y => $y } if $motion && $bare == 3;
    return if $motion || $bare != 0;
    return { kind => 'click', x => $x, y => $y };
}

# Takes complete keys out of the buffer. A mouse report is removed even when mouse reporting is off, so its
# bytes are never used as keys. An unfinished report stays in the buffer.
sub drain_buffer {
    my ($buffer) = @_;
    my @events;
    while (length $$buffer) {
        if ($pasting) {
            if ($$buffer =~ s/^(.*?)\e\[201~//s) {
                $pasted .= $1;
                # Only a text field uses this. It's a reference, so it can't be used as a key.
                my $text = substr $pasted, 0, 16_000;
                utf8::decode($text);
                push @events, \$text;
                ($pasting, $pasted) = (0, '');
                next;
            }
            # The end could be the start of the end mark, so leave it for next time.
            if (length $$buffer > 5) {
                $pasted .= substr $$buffer, 0, length($$buffer) - 5, '';
                $pasted = substr $pasted, 0, 16_000;
            }
            last;
        }
        if ($$buffer =~ /^\e\[</) {
            if ($$buffer =~ s/^\e\[<(\d+);(\d+);(\d+)([Mm])//) {
                my $event = mouse_event($1 + 0, $2 + 0, $3 + 0, $4 eq 'm');
                push @events, $event if $event && $MOUSE_REPORTING;
                next;
            }
            # The rest of a normal report has not arrived yet.
            last if $$buffer =~ /^\e\[<[\d;]*\z/ && length($$buffer) < 48;
            # This is not a report this app can read. Drop the start so it is not typed.
            $$buffer =~ s/^\e\[<[^Mm\x00-\x1f]{0,40}//;
            next;
        }
        # The older mouse report is three bytes after this mark. Swallow them so they are not typed.
        if ($$buffer =~ /^\e\[M/) {
            last if length($$buffer) < 6;
            my $bytes = substr $$buffer, 3, 3, '';
            substr $$buffer, 0, 3, '';
            my @byte = unpack 'C3', $bytes;
            my $code = $byte[0] - 32;
            my $event = mouse_event($code, $byte[1] - 32, $byte[2] - 32, $code == 3);
            push @events, $event if $event && $MOUSE_REPORTING;
            next;
        }
        # Stop if the rest of this key hasn't arrived yet. Letters can be up to four bytes.
        last if $$buffer =~ /^(?:\e(?:[\[O][0-9;]*)?|[\xC2-\xDF]|[\xE0-\xEF][\x80-\xBF]?|[\xF0-\xF4][\x80-\xBF]{0,2})\z/;
        $$buffer =~ s/^(\e[\[O][0-9;]*[A-Za-z~]|[\xC2-\xDF][\x80-\xBF]|[\xE0-\xEF][\x80-\xBF]{2}|[\xF0-\xF4][\x80-\xBF]{3}|.)//s;
        my $key = $1;
        utf8::decode($key);
        if ($key eq "\e[200~") {
            $pasting = 1;
            next;
        }
        push @events, $key;
    }
    return @events;
}

sub terminal_size {
    my ($height, $width) = split ' ', (`$COMMANDS{stty} size` || '');
    return (usable_width($width || 80, $ENV{TERM_PROGRAM}), $height || 24);
}

# The macOS Terminal app does not fully show the last column, so the app does not use it there.
sub usable_width {
    my ($width, $program) = @_;
    return ($program // '') eq 'Apple_Terminal' && $width > 1 ? $width - 1 : $width;
}

# Waits a short time for keys or task messages, and returns any keys pressed. Sets
# $$deliberate if it's a single key, pressed on its own after a short wait. Ignores pasted text.
sub read_keys {
    my ($buffer, $deliberate, @pipes) = @_;
    $$deliberate = 0;
    my $ready = '';
    vec($ready, fileno($_), 1) = 1 for \*STDIN, @pipes;
    my $found = select($ready, undef, undef, 0.25);
    return if $found < 0;
    if (!$found || !vec($ready, fileno(STDIN), 1)) {
        # If nothing follows it in time, this is the Esc key, not the start of another key. Tasks can end the
        # wait early, so check the time.
        return if $pasting || !length $$buffer || Time::HiRes::time() - $last_key < 0.25;
        my $escape = $$buffer eq "\e";
        $$buffer = '';
        return $escape ? "\e" : ();
    }
    my $now    = Time::HiRes::time();
    my $waited = $now - $last_key >= $CONFIRM_WAIT && !length $$buffer;
    my $before = $last_key;
    $last_key = $now;

    my $got = sysread STDIN, $$buffer, 1024, length $$buffer;
    return if !defined $got && $!{EINTR};
    kill 'HUP', $$ unless $got;    # the terminal closed
    return unless $got;

    my @keys = drain_buffer($buffer);
    # Moving the pointer is not a choice. It must not restart the wait, or a click on Confirm would not count.
    my @input = grep { !(ref $_ eq 'HASH' && ($_->{kind} || '') eq 'hover') } @keys;
    $last_key = $before if !@input && !length $$buffer && !$pasting;
    $$deliberate = $waited && @input == 1 && !$pasting;
    return @keys;
}

# A click uses the row or button under the pointer. The wheel scrolls and leaves the selection where it is.
# Mouse reports are never passed to the text field.
# The index of the list row on screen line $y, or undef. The first three lines are the title, the key to the
# columns, and the headings. The last line is the keys.
sub list_row_at {
    my ($list, $y, $height) = @_;
    return if !defined $y || $y < $LIST_TOP || $y >= $LIST_TOP + list_page_size($height);
    my $index = ($list->{top} || 0) + $y - $LIST_TOP;
    return $index > $#{ $list->{rows} } ? undef : $index;
}

sub handle_mouse {
    my ($state, $event, $width, $height) = @_;
    # In a question with a text box, a click on a button works while the user types. A button with no action of its
    # own, such as Enter: save, does the same as Enter, and Cancel does the same as Esc. An other button ends the
    # typing first. The text stays.
    if ($state->{field} && $state->{field}{in_dialog} && $state->{dialog} && !$state->{too_small} && ($event->{kind} || '') eq 'click') {
        my $which = dialog_button_at($state, $event->{x}, $event->{y}) or return;
        my ($button) = grep { $_->{id} eq $which } dialog_buttons($state->{dialog});
        return if $button && $button->{off};
        return handle_field($state, "\e") if $which eq 'cancel';
        return handle_field($state, "\r") unless $button && $button->{run};
        $state->{field} = undef;
    }
    return if $state->{too_small} || $state->{field} || !$width || !$height;
    return if app_busy($state) && !$state->{dialog};
    my $page = page_size($height);
    if ($event->{kind} eq 'wheel') {
        my $action = $event->{way};
        if ($state->{dialog} && !$state->{dialog}{hidden}) {
            # In a stack of buttons, the wheel moves between the buttons, the same as Up and Down.
            if ($state->{dialog}{stack}) { handle_dialog($state, $action, $page) }
            else { scroll($state->{dialog}, $action, dialog_rows($page, $state->{dialog}{button_lines} || 3)) }
        }
        elsif (my $list = current_list($state)) {
            scroll_view($list, $action, list_page_size($height), scalar @{ $list->{rows} });
            # The row under the pointer is selected, so the selection follows the scroll.
            my $index = list_row_at($list, $event->{y}, $height);
            $list->{selected} = $index if defined $index;
        }
        elsif (filter_board($state)) {
            my $screen = screen($state);
            my $top = ($screen->{body_top} || 0) + ($action eq 'up' ? -1 : 1);
            my $max = view_limit($height - 2, $screen->{body_count} || 0);
            $top = $max if $top > $max;
            $screen->{body_top} = $top < 0 ? 0 : $top;
        }
        elsif (landing_board($state)) {
            my $screen = screen($state);
            my $room = $height > 1 ? $height - 1 : 1;
            my $header = $room >= 7 ? 4 : 1;
            my $body_page = $room - $header;
            $body_page = 1 if $body_page < 1;
            my $top = ($screen->{body_top} || 0) + ($action eq 'up' ? -1 : 1);
            my $max = view_limit($body_page, $screen->{body_count} || 0);
            $top = 0 if $top < 0;
            $screen->{body_top} = $top > $max ? $max : $top;
        }
        else {
            my @lines = menu_lines($state, $width);
            scroll_view(screen($state), $action, $page, scalar @lines);
        }
        return;
    }
    if (($event->{kind} || '') eq 'hover') {
        if (my $dialog = $state->{dialog}) {
            # In a question, the pointer selects the button under it too.
            my $which = !$dialog->{hidden} && dialog_button_at($state, $event->{x}, $event->{y});
            $dialog->{choice} = $which if $which;
            return;
        }
        return if !(landing_board($state) || filter_board($state));
        my $screen = screen($state);
        my $hit;
        for my $one (@{ $screen->{hits} || [] }) {
            next if $event->{y} < $one->{y1} || $event->{y} > $one->{y2}
                || $event->{x} < $one->{x1} || $event->{x} > $one->{x2};
            $hit = $one;
            last;
        }
        # The pointer selects the button under it, so only one button is white. Off a button, the selection stays.
        select_board_hit($state, $hit->{index}, $width) if $hit && $hit->{index} != ($screen->{at} // -1);
        return;
    }
    return if ($event->{kind} || '') ne 'click';
    my ($x, $y) = @{$event}{qw(x y)};
    if ($state->{dialog}) {
        return if $state->{dialog}{hidden};
        my $which = dialog_button_at($state, $x, $y);
        # A click on the text box starts the typing again, if the question lets it.
        my $input = $state->{dialog}{input_at};
        if (!$which && $state->{dialog}{on_top} && $input && $y >= $input->{y1} && $y <= $input->{y2}) {
            $state->{dialog}{on_top}->();
            return;
        }
        if ($which && $which eq 'cancel') {
            cancel_dialog($state);
        }
        elsif ($which) {
            $state->{dialog}{choice} = $which;
            use_dialog_button($state, $which);
        }
        return;
    }
    if (filter_board($state)) {
        my $screen = screen($state);
        my $back = $screen->{back_at};
        if ($back && $y == $back->{y} && $x >= $back->{x1} && $x <= $back->{x2}) {
            handle_action($state, 'escape', $page);
            return;
        }
        for my $hit (@{ $screen->{hits} || [] }) {
            next if $y < $hit->{y1} || $y > $hit->{y2} || $x < $hit->{x1} || $x > $hit->{x2};
            select_board_hit($state, $hit->{index}, $width) or return;
            handle_menu($state, 'enter', $page);
            return;
        }
        return;
    }
    if (landing_board($state)) {
        my $screen = screen($state);
        for my $hit (@{ $screen->{hits} || [] }) {
            next if $y < $hit->{y1} || $y > $hit->{y2} || $x < $hit->{x1} || $x > $hit->{x2};
            select_board_hit($state, $hit->{index}, $width) or return;
            handle_menu($state, 'enter', $page);
            return;
        }
        return;
    }
    if (my $list = current_list($state)) {
        my $screen = screen($state);
        for my $link (['back_at', 'escape'], ['filters_at', 'filters'], ['sort_at', 'next_sort']) {
            my $at = $screen->{ $link->[0] } or next;
            next if $y != $at->{y} || $x < $at->{x1} || $x > $at->{x2};
            handle_action($state, $link->[1], $page);
            return;
        }
        my $index = list_row_at($list, $y, $height);
        return if !defined $index;
        $list->{selected} = $index;
        my $row = $list->{rows}[$index];
        open_mod_card($state, $row) if $row && $row->{package};
        return;
    }
    # The first two lines are the title and the headings. The last line is the keys.
    return if $y < 3 || $y > $height - 1;
    my $on_page = $y - 3;
    my @lines = menu_lines($state, $width);
    return if !@lines;
    my $screen = screen($state);
    my $index = ($screen->{top} || 0) + $on_page;
    return if $index > $#lines;
    my $line = $lines[$index];
    @$screen{qw(item part at)} = ($line->{item}{id}, $line->{part}, $index);
    handle_menu($state, 'enter', $page);
}

# Selects a button on Home or the filters screen, for a click or for the pointer over it. Returns false if there is no
# such button.
sub select_board_hit {
    my ($state, $index, $width) = @_;
    my $screen = screen($state);
    my @lines = menu_lines($state, $width);
    my $line = $lines[$index] or return 0;
    @$screen{qw(item part at)} = ($line->{item}{id}, $line->{part}, $index);
    if (landing_board($state)) {
        # The user chose, so Home no longer follows the default button.
        delete $screen->{landing_auto};
        for my $row (@{ landing_rows(\@lines, $width) }) {
            for my $c (0 .. $#{ $row->{indices} }) {
                $screen->{landing_col} = $c if $row->{indices}[$c] == $index && @{ $row->{indices} } > 1;
            }
        }
    }
    return 1;
}

sub run {
    my ($state) = @_;
    my ($buffer, $redraw, $shown, $was_busy) = ('', 1, '', 0);
    my $shown_field;    # the text box that the user typed in when the last frame was drawn
    local $SIG{WINCH} = sub { $redraw = 1 };
    local @SIG{qw(TERM HUP)} = (sub { $state->{quit} = 1 }) x 2;
    local $SIG{INT} = sub { $state->{interrupted} = 1 };

    my ($width, $height);
    until ($state->{quit}) {
        if ($redraw) {
            $redraw = 0;
            ($width, $height) = terminal_size();
            fit_screen($state, $width, $height);
            my $list = current_list($state);
            keep_selected_visible($list, $list->{selected}, list_page_size($height), scalar @{ $list->{rows} })
                if $list && !$state->{too_small};
            my @small = render_too_small($state, $width, $height);
            my @lines = @small ? @small : render_screen($state, $width, $height);
            $#lines = $height - 1 if @lines > $height;
            # One write for each frame, with the question box in it. Two writes let the terminal show the screen
            # without the box for a moment, so the area under the box flickered. The terminal shows a frame
            # only when it is complete (synchronized output, mode 2026). A terminal that does not know it ignores it.
            my $frame = "\e[?2026h\e[H" . join("\n", map { "$_\e[K" } @lines) . "\e[J";
            if (!@small && $state->{dialog}) {
                my ($top, $left, @box) = render_box($state, $width, $height);
                $frame .= join '', map { "\e[" . ($top + $_) . ";${left}H$box[$_]" } 0 .. $#box;
            }
            print $frame, "\e[?2026l";
            my $showing = $state->{dialog} && !@small ? "$state->{dialog} $state->{dialog}{key}" : '';
            # A question with a text box shows again after each letter. The letters after it are typed text, so
            # they stay. Only a new question or a new text box throws them away.
            my $field = $state->{field} && $state->{field}{in_dialog} ? $state->{field} : undef;
            my $typing = $field && $shown_field && $field == $shown_field;
            $shown_field = $field;
            if ($showing && $showing ne $shown && !$typing) {
                # Throw away keys pressed before the question was shown, and start the wait again.
                POSIX::tcflush(fileno(STDIN), POSIX::TCIFLUSH());
                $buffer   = '';
                $last_key = Time::HiRes::time();
            }
            $shown = $showing;
        }
        my @keys = read_keys(\$buffer, \$state->{deliberate}, map { $_->{pipe} } @{ $state->{tasks} });
        $redraw = 1 if check_tasks($state->{tasks});
        my $busy = app_busy($state);
        $redraw = 1 if $busy || $was_busy;
        $was_busy = $busy;
        check_clock($state, time);
        $redraw = 1 if watch_change($state, time);
        $redraw = 1 if watch_game_session($state, Time::HiRes::time());
        if (delete $state->{interrupted}) {
            ask_to_quit($state);
            $redraw = 1;
            next;    # any keys pressed first don't count as an answer
        }
        # A mouse sends many moves. Only the last move before other input counts, so the moves do not pile up.
        my $is_move = sub { ref $_[0] eq 'HASH' && ($_[0]{kind} || '') eq 'hover' };
        @keys = @keys[grep { !($is_move->($keys[$_]) && $_ < $#keys && $is_move->($keys[$_ + 1])) } 0 .. $#keys];
        for my $key (@keys) {
            if (ref $key eq 'HASH') {
                my $before = $state->{dialog} ? "$state->{dialog} $state->{dialog}{key}" : '';
                my $screen = eval { screen($state) };
                # A move redraws only if it selected another button, on the screen or in a question.
                my $selected = sub { join ' ', ($screen ? $screen->{at} // '' : ''), ($state->{dialog} ? $state->{dialog}{choice} // '' : '') };
                my $old = $selected->();
                handle_mouse($state, $key, $width, $height);
                $redraw = 1 if ($key->{kind} || '') ne 'hover' || $old ne $selected->();
                # Ignore input already read when a dialog opens, so it can't answer that dialog.
                last if $state->{dialog} && $before ne "$state->{dialog} $state->{dialog}{key}";
                next;
            }
            if ($state->{field} && !$state->{too_small}) {
                handle_field($state, $key, page_size($height));
                $redraw = 1;
                next;
            }
            next if ref $key;    # pasted text
            my $action = $KEYS{$key} or next;
            my $before = $state->{dialog} ? "$state->{dialog} $state->{dialog}{key}" : '';
            handle_action($state, $action, page_size($height));
            $redraw = 1;
            # Ignore keys already pressed when a dialog opens, so they can't answer it before it's shown.
            last if $state->{dialog} && $before ne "$state->{dialog} $state->{dialog}{key}";
        }
    }
}

# ---- The Terminal window of a start from the Desktop shortcut ----
# The shortcut starts the app with --shortcut. When the app stops, Terminal keeps the window open with
# [Process completed], unless the user changed the Terminal setting. So the app closes this window itself.

# Gives the id of the Terminal window that has the tty, or an empty text.
my $FIND_WINDOW_SCRIPT = <<'SCRIPT';
on run argv
    tell application "Terminal"
        repeat with w in windows
            repeat with t in tabs of w
                if tty of t is item 1 of argv then return id of w
            end repeat
        end repeat
    end tell
    return ""
end run
SCRIPT

# Closes the window when no program runs in it, so Terminal does not ask first. It closes only a window with one tab.
# It stops after 5 seconds.
my $CLOSE_WINDOW_SCRIPT = <<'SCRIPT';
on run argv
    set n to (item 1 of argv) as integer
    tell application "Terminal"
        repeat 50 times
            if not (exists window id n) then return
            if (count of tabs of window id n) is not 1 then return
            if not busy of tab 1 of window id n then
                close window id n
                return
            end if
            delay 0.1
        end repeat
    end tell
end run
SCRIPT

sub started_from_shortcut { return (grep { $_ eq '--shortcut' } @ARGV) ? 1 : 0 }

# The id of the app's Terminal window, or undef if the app does not run in Terminal or cannot find it.
sub terminal_window_id {
    my ($tty) = @_;
    my $pid = open my $from, '-|';
    return undef unless defined $pid;
    if (!$pid) {
        open STDERR, '>', '/dev/null';
        %ENV = (HOME => '/var/empty', PATH => '/usr/bin:/bin');
        exec { $COMMANDS{osascript} } $COMMANDS{osascript}, '-e', $FIND_WINDOW_SCRIPT, $tty or POSIX::_exit(127);
    }
    my $id = do { local $/; <$from> } // '';
    close $from;
    return $? == 0 && $id =~ /\A\s*(\d+)\s*\z/ ? $1 : undef;
}

# Starts a program that closes the window after the app stops. It has its own session, so it continues when the
# window closes.
sub close_terminal_window_later {
    my ($id) = @_;
    my $pid = fork;
    return unless defined $pid;
    return if $pid;
    POSIX::setsid();
    open STDIN,  '<', '/dev/null';
    open STDOUT, '>', '/dev/null';
    open STDERR, '>', '/dev/null';
    %ENV = (HOME => '/var/empty', PATH => '/usr/bin:/bin');
    exec { $COMMANDS{osascript} } $COMMANDS{osascript}, '-e', $CLOSE_WINDOW_SCRIPT, $id or POSIX::_exit(127);
}

sub main {
    if (@ARGV && $ARGV[0] eq '--self-check') {
        my $version = eval {
            load_phrases(1);
            run_self_check($0);
            app_file_version($0);
        };
        if ($@) {
            print STDERR clean($@), "\n";
            exit 1;
        }
        print "h2macmods $version self-check ok\n";
        exit 0;
    }

    binmode STDOUT, ':encoding(UTF-8)';
    $| = 1;
    die phrase('main.run_this_app_in_a_terminal_window') . "\n" unless -t STDIN && -t STDOUT;
    load_phrases();

    my $state = new_state(root => $MOD_ROOT, data_root => $DATA_ROOT, cache_root => $CACHE_ROOT, steam_root => $STEAM_ROOT,
        other_root => uses_other_mod_root($MOD_ROOT, $LOADER_ROOT),
        running_path => running_app_path());
    eval { private_folder($DATA_ROOT) };
    clean_downloads($DATA_ROOT);
    # After an update, the new app says which version it is (APP-08).
    if (defined(my $updated = delete $ENV{H2MACMODS_UPDATED})) {
        show_message($state, phrase('ask_to_update_app.update_h2macmods'), phrase('main.h2macmods_is_updated_to_version', version => $APP_VERSION))
            if $updated eq $APP_VERSION;
    }
    check_change($state);
    check_mods($state);
    # An update gives an old Desktop shortcut its new name, text, and icon. A problem here does not stop the app.
    start_work($state, work => sub { update_desktop_shortcut(); return 1 }, done => sub { }, failed => sub { });
    # Find the window now, while the app runs in it. After the app stops, the tab can lose its tty.
    my $shortcut = started_from_shortcut();
    if ($shortcut && ($ENV{TERM_PROGRAM} // '') eq 'Apple_Terminal' && defined(my $tty = POSIX::ttyname(fileno STDIN))) {
        start_work($state, work => sub { terminal_window_id($tty) },
            done => sub { $state->{terminal_window} = $_[0] }, failed => sub { });
    }

    chomp(my $saved = `$COMMANDS{stty} -g`);
    die phrase('main.cannot_read_the_terminal_settings') . "\n" unless $saved;
    # Ctrl-Z is off because it would leave the terminal in this state.
    system $COMMANDS{stty}, qw(-icanon -echo min 1 time 0 susp undef dsusp undef);
    # Separate screen, no cursor, no line wrapping, mark pasted text, then mouse clicks, hover, and the wheel.
    print "\e[?1049h\e[?25l\e[?7l\e[?2004h\e[?1000h\e[?1003h\e[?1006h";
    $MOUSE_REPORTING = 1;
    my $ok    = eval { find_game($state); load_local_h2macos_fixture($state); load_lists($state); run($state); 1 };
    my $error = $@;
    stop_tasks($state->{tasks});
    clean_downloads($DATA_ROOT, $$);
    $MOUSE_REPORTING = 0;
    print "\e[?1003l\e[?1006l\e[?1000l\e[?2004l\e[?7h\e[?25h\e[?1049l";
    # A click that closes the app sends the button release after the app stops reading. Without this, the shell
    # gets the release as text, for example 0;7;17m. Wait a short time for the terminal, then discard the input.
    Time::HiRes::sleep(0.05);
    POSIX::tcflush(fileno(STDIN), POSIX::TCIFLUSH());
    system $COMMANDS{stty}, $saved;
    die $error unless $ok;
    if (my $restart = $state->{restart}) {
        $ENV{H2MACMODS_UPDATED} = app_file_version($restart);
        no warnings 'exec';
        exec { $COMMANDS{perl} } $COMMANDS{perl}, $restart, ($shortcut ? '--shortcut' : ());
        die phrase('main.cannot_start_the_new_app_path_error', path => $restart, error => $!) . "\n";
    }
    # Only after a normal stop. After an error, the window stays open so the user can read the error.
    close_terminal_window_later($state->{terminal_window}) if $state->{terminal_window};
}

