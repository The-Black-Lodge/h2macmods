# ---- Downloads: no terminal code here ----

# Every request the app makes goes through fetch. Only call it in a task, because it can be slow.

my %CURL_ERRORS = (
    5  => 'shared.check_your_internet_connection',
    6  => 'shared.check_your_internet_connection',
    7  => 'shared.check_your_internet_connection',
    22 => 'shared.the_website_did_not_supply_the_file',
    28 => 'shared.the_download_took_too_much_time',
    35 => 'shared.the_app_cannot_make_a_secure_connection',
    47 => 'shared.the_website_sent_the_app_to_too_many',
    60 => 'shared.the_app_cannot_make_a_secure_connection',
    63 => 'fetch.the_file_is_too_large',
);

# Downloads a file, calling $sink with each part. It dies unless all of it arrives. %options has:
#   what    => what it is, for errors
#   max     => the most bytes to accept, after any compression is removed
#   seconds => the most time to take
#   size    => the exact size, if it's known
#   report  => called with the progress (see start_task)
#   compressed => whether the website can compress it
#   headers => more request headers, such as "Accept: application/json". They go in the curl arguments, so other
#              programs can read them. Never put a secret in them.
#   token   => a GitHub token, only for an address on api.github.com. It goes to curl on its input, never in its
#              arguments. curl does not send it after a redirect to a different host, because the app does not use
#              --location-trusted. The token is never in an error.
sub fetch {
    my ($url, $sink, %options) = @_;
    my ($what, $max, $seconds, $size) = @options{qw(what max seconds size)};
    my $stop = sub { die phrase('fetch.the_app_cannot_download_what_value', what => $what, value => $_[0]) . "\n" };
    $stop->(phrase('fetch.the_address_is_not_a_safe_https')) unless $url =~ m{\Ahttps://[a-z0-9.-]+(?::[0-9]+)?(?:[/?][!-~]*)?\z}i;
    $stop->(phrase('fetch.the_limits_are_not_set')) unless $max && $seconds;
    $stop->(phrase('fetch.the_file_is_too_large')) if defined $size && $size > $max;
    my @headers = @{ $options{headers} || [] };
    $stop->(phrase('fetch.a_request_header_is_not_correct')) if grep { !is_text($_) || !/\A[A-Za-z0-9-]+: [ -~]+\z/ || /\AAuthorization:/i } @headers;
    my $token = $options{token};
    if (defined $token) {
        $stop->(phrase('fetch.the_token_is_not_correct')) unless is_text($token) && $token =~ /\A[A-Za-z0-9_]{1,255}\z/;
        $stop->(phrase('fetch.a_token_goes_only_to_api_github_com')) unless $url =~ m{\Ahttps://api\.github\.com/};
    }

    # -q ignores ~/.curlrc, which could add personal headers. --globoff stops [] and {} making more requests.
    my @args = ('-q', '-fsL', '--globoff',
        ($options{compressed} ? '--compressed' : ()), (map { ('-H', $_) } @headers), (defined $token ? ('--config', '-') : ()),
        '--proto', '=https', '--proto-redir', '=https', '--max-redirs', '5', '--tlsv1.2',
        '--connect-timeout', '15', '--max-time', $seconds, '--max-filesize', $max,
        '-A', $USER_AGENT, '--url', $url);
    my ($pid, $curl);
    if (!defined $token) {
        $pid = open $curl, '-|', $COMMANDS{curl}, @args;
    }
    else {
        # Other programs can read the arguments of curl, so the header with the token goes to its input.
        pipe my $in, my $give or $stop->(phrase('fetch.curl_did_not_start_error', error => $!));
        $pid = open $curl, '-|';
        if (defined $pid && !$pid) {
            close $give;
            open STDIN, '<&', $in or POSIX::_exit(127);
            exec { $COMMANDS{curl} } $COMMANDS{curl}, @args or POSIX::_exit(127);
        }
        close $in;
        if ($pid) {
            local $SIG{PIPE} = 'IGNORE';
            print {$give} qq{header = "Authorization: Bearer $token"\n};
        }
        close $give;
    }
    $stop->(phrase('fetch.curl_did_not_start_error', error => $!)) unless $pid;
    binmode $curl;

    my $got = 0;
    my $ok  = eval {
        my $end = Time::HiRes::time() + $seconds + 5;
        while (1) {
            # curl has its own time limit. This is in case it stops responding.
            my $ready = '';
            vec($ready, fileno($curl), 1) = 1;
            my $left  = $end - Time::HiRes::time();
            my $found = $left > 0 ? select($ready, undef, undef, $left) : 0;
            next if $found < 0 && $!{EINTR};
            $stop->(phrase($CURL_ERRORS{28})) if $found <= 0;

            my $count = sysread $curl, my $part, 65536;
            next if !defined $count && $!{EINTR};
            $stop->(phrase('fetch.the_app_cannot_read_the_data_error', error => $!)) unless defined $count;
            last if !$count;
            $got += $count;
            $stop->(phrase($CURL_ERRORS{63})) if $got > $max || (defined $size && $got > $size);
            $sink->($part);
            $options{report}->($got, $size) if $options{report} && $size;
        }
        1;
    };
    my $error = $@;
    kill 'KILL', $pid if !$ok;    # or close would wait for it
    close $curl;
    my $status = $?;
    die $error if !$ok;
    $stop->(($CURL_ERRORS{ $status >> 8 } ? phrase($CURL_ERRORS{ $status >> 8 }) : '') || phrase('fetch.curl_stopped_with_error_value', value => scalar(($status >> 8 || $status)))) if $status;
    $stop->(phrase('fetch.the_file_is_not_complete')) if defined $size && $got != $size;
    return $got;
}

# Downloads something small enough to keep in memory, and returns its bytes.
sub fetch_text {
    my ($url, %options) = @_;
    my $bytes = '';
    fetch($url, sub { $bytes .= $_[0] }, %options, compressed => 1);
    return $bytes;
}

# Downloads a new private file. If it fails, it deletes the part it saved.
sub fetch_file {
    my ($url, $path, %options) = @_;
    sysopen my $file, $path, Fcntl::O_WRONLY() | Fcntl::O_CREAT() | Fcntl::O_EXCL() | Fcntl::O_NOFOLLOW(), 0600
        or die phrase('shared.cannot_save_path_error', path => $path, error => $!) . "\n";
    binmode $file;
    my $ok = eval {
        fetch($url, sub { eval { write_all($file, $_[0]); 1 } or die phrase('shared.cannot_save_path_error', path => $path, error => $@) }, %options);
        close $file or die phrase('shared.cannot_save_path_error', path => $path, error => $!) . "\n";
        1;
    };
    if (!$ok) {
        my $error = $@;
        unlink $path;
        die $error;
    }
    return $path;
}

# Makes a private folder for one download, inside the app's own folder. Its name starts with this app's process
# ID, so another copy of the app won't delete it.
sub new_download_folder {
    my ($data_root) = @_;
    private_folder($data_root);
    private_folder("$data_root/downloads");
    my $path = sprintf '%s/downloads/%d-%d', $data_root, $$, int(Time::HiRes::time() * 1_000_000);
    mkdir $path, 0700 or die phrase('shared.cannot_make_path_error', path => $path, error => $!) . "\n";
    return $path;
}

# Deletes a folder made by new_download_folder, and nothing else.
sub remove_download_folder {
    my ($data_root, $path) = @_;
    die phrase('shared.the_app_did_not_make_this_folder', path => $path) . "\n"
        unless index($path, "$data_root/downloads/") == 0
        && substr($path, length "$data_root/downloads/") =~ /\A[0-9]+-[0-9]+\z/;
    # Every folder above it has to be a real one, so this can't go somewhere else through a link.
    for my $folder ($data_root, "$data_root/downloads", $path) {
        my @info = lstat $folder or return;
        die phrase('shared.the_app_did_not_make_this_folder', path => $folder) . "\n" unless -d _ && $info[4] == $>;
    }
    remove_folder($data_root, $path);
}

# Deletes $path and everything in it, but only if it is still a real folder strictly inside $limit on the same
# disk. Links are unlinked, not followed. A different disk mounted inside stops the delete; files already removed
# stay removed, and the rest are kept. Dies with the path that was not clear.
sub remove_folder {
    my ($limit, $path) = @_;
    die phrase('shared.the_app_did_not_make_this_folder', path => scalar((defined $path ? $path : ''))) . "\n"
        unless defined $limit && length $limit && defined $path && length $path
        && index($path, "$limit/") == 0;
    my @limit_info = lstat $limit or die phrase('shared.cannot_check_path_error', path => $limit, error => $!) . "\n";
    die phrase('shared.the_app_did_not_make_this_folder', path => $limit) . "\n" unless -d _ && $limit_info[4] == $>;
    my $dev  = $limit_info[0];
    my $rel  = substr($path, length($limit) + 1);
    my @parts = split m{/}, $rel, -1;
    die phrase('shared.the_app_did_not_make_this_folder', path => $path) . "\n" if !@parts || grep { $_ eq '' || $_ eq '.' || $_ eq '..' } @parts;
    my $at   = $limit;
    my $ino;
    for my $part (@parts) {
        $at .= "/$part";
        my @info = lstat $at or die phrase('shared.cannot_check_path_error', path => $at, error => $!) . "\n";
        die phrase('remove_folder.the_app_kept_at_because_it_is', at => $at) . "\n"
            unless -d _ && $info[0] == $dev && $info[4] == $>;
        $ino = $info[1];
    }
    remove_folder_on_disk($path, $dev, $ino);
}

# Deletes one folder that was already checked. $ino must still be that folder's file ID on $dev.
sub remove_folder_on_disk {
    my ($path, $dev, $ino) = @_;
    my @info = lstat $path or die phrase('shared.cannot_check_path_error', path => $path, error => $!) . "\n";
    die phrase('shared.the_app_kept_path_because_it_changed', path => $path) . "\n" unless -d _ && $info[0] == $dev && $info[1] == $ino;

    opendir my $folder, $path or die phrase('shared.cannot_open_path_error', path => $path, error => $!) . "\n";
    my @names = grep { !/\A\.\.?\z/ } readdir $folder;
    closedir $folder;

    @info = lstat $path or die phrase('shared.cannot_check_path_error', path => $path, error => $!) . "\n";
    die phrase('shared.the_app_kept_path_because_it_changed', path => $path) . "\n" unless -d _ && $info[0] == $dev && $info[1] == $ino;

    for my $name (@names) {
        my $item = "$path/$name";
        my @item = lstat $item or die phrase('shared.cannot_check_path_error', path => $item, error => $!) . "\n";
        die phrase('shared.the_app_kept_item_because_it_is', item => $item) . "\n" if $item[0] != $dev;
        if (-d _) {
            remove_folder_on_disk($item, $dev, $item[1]);
        }
        else {
            my @again = lstat $item or die phrase('shared.cannot_check_path_error', path => $item, error => $!) . "\n";
            die phrase('shared.the_app_kept_path_because_it_changed', path => $item) . "\n"
                if $again[0] != $dev || $again[1] != $item[1] || (-d _ && !-l _);
            unlink $item or die phrase('shared.cannot_delete_path_error', path => $item, error => $!) . "\n";
        }
    }

    @info = lstat $path or die phrase('shared.cannot_check_path_error', path => $path, error => $!) . "\n";
    die phrase('shared.the_app_kept_path_because_it_changed', path => $path) . "\n" unless -d _ && $info[0] == $dev && $info[1] == $ino;
    rmdir $path or die phrase('shared.cannot_delete_path_error', path => $path, error => $!) . "\n";
}

# Deletes this app's download folders, or with no $pid, ones left by copies of the app that aren't running.
sub clean_downloads {
    my ($data_root, $pid) = @_;
    opendir my $folder, "$data_root/downloads" or return;
    for my $name (readdir $folder) {
        my ($owner) = $name =~ /\A([0-9]+)-[0-9]+\z/ or next;
        next unless defined $pid ? $owner == $pid : !kill(0, $owner) && $!{ESRCH};
        # It's only temporary files, so try again next time if this doesn't work.
        eval { remove_download_folder($data_root, "$data_root/downloads/$name") };
    }
}

