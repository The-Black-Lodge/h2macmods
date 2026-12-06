# ---- Background tasks: no terminal code here ----

# A task is a separate process for slow work. It sends messages back through a pipe. It can't draw on the screen
# or read keys. Most tasks don't change anything, so it's always safe to stop them. A task with keep set does, so
# the app never stops it. It finishes by itself, even if the app or its window closes.

my $MAX_MESSAGE = 256 * 1024 * 1024;

# Starts a task. $options has:
#   text   => what the app is doing
#   work   => the slow code. It gets a sub to report progress, called as ($done, $total) or ($text), and
#             returns the result. If it can't finish, it dies with the reason.
#   done   => called with the result
#   failed => called with the reason
#   keep   => why this task can't be stopped, if it can't
sub start_task {
    my ($tasks, %options) = @_;
    pipe my $read, my $write or die phrase('start_task.cannot_start_a_task_error', error => $!) . "\n";
    my $pid = fork;
    die phrase('start_task.cannot_start_a_task_error', error => $!) . "\n" unless defined $pid;
    if (!$pid) {
        close $read;
        run_task($write, $options{work}, $options{keep});
    }
    close $write;
    $read->blocking(0);
    my $task = { %options, pid => $pid, pipe => $read, buffer => '', result => undef };
    push @$tasks, $task;
    return $task;
}

# The task's own process. It always ends here, so it never runs the rest of the app.
sub run_task {
    my ($write, $work, $keep) = @_;
    my $sent = eval {
        # Its own group, so Ctrl-C doesn't stop it directly and stopping it stops the programs it runs too.
        POSIX::setpgid(0, 0);
        @SIG{qw(INT TERM HUP WINCH)} = ('DEFAULT') x 4;
        my %keep = map { $_ => 1 } qw(HOME PATH TMPDIR LANG https_proxy HTTPS_PROXY all_proxy ALL_PROXY no_proxy NO_PROXY);
        delete @ENV{ grep { !$keep{$_} } keys %ENV };
        open STDIN,  '<', '/dev/null' or die phrase('run_task.cannot_open_dev_null_error', error => $!) . "\n";
        open STDOUT, '>', '/dev/null' or die phrase('run_task.cannot_open_dev_null_error', error => $!) . "\n";
        open STDERR, '>', '/dev/null' or die phrase('run_task.cannot_open_dev_null_error', error => $!) . "\n";

        # If the app has closed, a task that can't be stopped keeps going without it.
        $SIG{PIPE} = 'IGNORE' if $keep;
        my $report = sub { eval { send_message($write, { progress => [@_] }); 1 } or $keep or die $@ };
        my $value;
        my $message = eval { $value = $work->($report); 1 } ? { value => $value } : { error => "$@" };
        send_message($write, $message);
        1;
    };
    POSIX::_exit($sent ? 0 : 1);
}

# Each message is its length, then its data. Both ends are this script, so the data is safe to unpack.
sub send_message {
    my ($write, $message) = @_;
    my $data = Storable::freeze($message);
    $data = pack('N', length $data) . $data;
    my $sent = 0;
    while ($sent < length $data) {
        my $count = syswrite $write, $data, length($data) - $sent, $sent;
        next if !defined $count && $!{EINTR};
        die phrase('send_message.cannot_send_the_result_error', error => $!) . "\n" unless defined $count;
        $sent += $count;
    }
}

# Reads new messages, and finishes tasks that have ended. Returns true if anything changed.
sub check_tasks {
    my ($tasks) = @_;
    my $changed = 0;
    for my $task (@$tasks) {
        # Stop after a few reads, so a lot of data doesn't hold up the keys.
        my $ended = 0;
        for (1 .. 64) {
            my $count = sysread $task->{pipe}, $task->{buffer}, 65536, length $task->{buffer};
            next if !defined $count && $!{EINTR};
            $ended = 1 if defined $count ? $count == 0 : !$!{EAGAIN};
            last if !$count;
        }
        eval { $changed = 1 if read_messages($task); 1 } or do {
            $task->{result} = { error => phrase('check_tasks.the_app_cannot_read_the_result_of') . "\n" };
            $ended = 1;
        };
        $task->{ended} = 1 if $ended;
    }

    my @ended = grep { $_->{ended} } @$tasks;
    return $changed unless @ended;
    @$tasks = grep { !$_->{ended} } @$tasks;
    for my $task (@ended) {
        end_task($task);
        my $result = $task->{result} || { error => phrase('check_tasks.the_task_stopped_before_it_was_complete') . "\n" };
        exists $result->{error} ? $task->{failed}->($result->{error}) : $task->{done}->($result->{value});
    }
    return 1;
}

sub read_messages {
    my ($task) = @_;
    my $found = 0;
    while (length $task->{buffer} >= 4) {
        my $size = unpack 'N', $task->{buffer};
        die phrase('read_messages.the_message_is_too_large') . "\n" if $size > $MAX_MESSAGE;
        last if length $task->{buffer} < 4 + $size;
        my $message = Storable::thaw(substr $task->{buffer}, 4, $size);
        substr($task->{buffer}, 0, 4 + $size) = '';
        die phrase('read_messages.the_message_is_not_valid') . "\n" unless ref $message eq 'HASH';
        $found = 1;
        # Progress reports are read but not shown.
        $task->{result} = $message if !$message->{progress};
    }
    return $found;
}

# Stops the task's whole group, including programs it started, and waits for it.
sub end_task {
    my ($task) = @_;
    my $pid = $task->{pid};
    if ($task->{keep}) {
        # It's sent its result or stopped by itself, so this only waits for it to close.
        close $task->{pipe};
        waitpid $pid, 0;
        return;
    }
    close $task->{pipe};
    kill 'KILL', -$pid or kill 'KILL', $pid;
    waitpid $pid, 0;
}

sub stop_tasks {
    my ($tasks) = @_;
    my @stop = grep { !$_->{keep} } @$tasks;
    @$tasks = grep { $_->{keep} } @$tasks;
    end_task($_) for @stop;
}

