# ---- Save backups: no terminal code here ----

my $SAVE_FOLDER = 'Library/Application Support/Supergiant Games/Hades II';

# The folder that holds one folder for each save backup.
sub save_backups_root {
    my ($data_root) = @_;
    private_folder($data_root);
    return private_folder("$data_root/save-backups");
}

# Whether the save backups folder has a backup. Makes no folder.
sub has_save_backups {
    my ($data_root) = @_;
    my $root = "$data_root/save-backups";
    return 0 if -l $root || !-d $root;
    opendir my $dir, $root or return 0;
    my $found = grep { !/\A\./ } readdir $dir;
    closedir $dir;
    return $found ? 1 : 0;
}

# Copies the Hades II save folder into a new folder with the date and time as its name. Never changes the saves.
# Returns { path, bytes }. If a step fails, the folder name gets " incomplete" at the end.
sub make_save_backup {
    my (%args) = @_;
    my $data_root = $args{data_root};
    my $source = $args{source} // "$ENV{HOME}/$SAVE_FOLDER";
    die phrase('shared.close_hades_ii_before_you_back_up') . "\n" if game_running();
    my @info = lstat $source or die phrase('make_save_backup.the_app_did_not_find_the_save_folder', path => $source) . "\n";
    die phrase('make_save_backup.the_save_folder_is_a_link_the') . "\n" if -l _;
    die phrase('make_save_backup.the_save_folder_is_not_a_folder') . "\n" unless -d _;

    my $files = hash_files({ tree => $source });
    my $bytes = 0;
    for my $name (sort keys %$files) {
        my $item = $files->{$name};
        die phrase('make_save_backup.the_save_folder_has_a_file_type', unsafe => $name) . "\n" if $item->{other} || $item->{link};
        $bytes += $item->{size} || 0;
    }
    die phrase('make_save_backup.the_save_folder_is_empty') . "\n" unless keys %$files;

    my $root = save_backups_root($data_root);
    check_space($root, $bytes);
    my ($sec, $min, $hour, $day, $month, $year) = localtime;
    my $stamp = sprintf '%04d-%02d-%02d %02d-%02d-%02d', $year + 1900, $month + 1, $day, $hour, $min, $sec;
    my $path = "$root/$stamp";
    my $n = 0;
    while (-e $path || -l $path) {
        $n++;
        die phrase('make_save_backup.the_app_cannot_make_a_unique_folder_2') . "\n" if $n > 999;
        $path = "$root/$stamp $n";
    }
    mkdir $path, 0700 or die phrase('shared.cannot_make_path_error', path => $path, error => $!) . "\n";

    my $ok = eval {
        for my $name (sort keys %$files) {
            (my $rel = $name) =~ s{\Atree/}{} or die phrase('make_save_backup.the_save_file_path_is_not_correct', name => $name) . "\n";
            my $from = "$source/$rel";
            my $dest = make_parents($path, $rel);
            sysopen my $in, $from, Fcntl::O_RDONLY() | Fcntl::O_NOFOLLOW() | Fcntl::O_NONBLOCK()
                or die phrase('shared.cannot_open_path_error', path => $from, error => $!) . "\n";
            binmode $in;
            sysopen my $out, $dest, Fcntl::O_WRONLY() | Fcntl::O_CREAT() | Fcntl::O_EXCL() | Fcntl::O_NOFOLLOW(), 0600
                or die phrase('shared.cannot_save_path_error', path => $dest, error => $!) . "\n";
            binmode $out;
            my $sha = Digest::SHA->new(256);
            while (1) {
                my $count = sysread $in, my ($chunk), 1024 * 1024;
                next if !defined $count && $!{EINTR};
                die phrase('shared.cannot_read_path_error', path => $from, error => $!) . "\n" unless defined $count;
                last if !$count;
                $sha->add($chunk);
                write_all($out, $chunk);
            }
            close $out or die phrase('shared.cannot_save_path_error', path => $dest, error => $!) . "\n";
            close $in;
            die phrase('make_save_backup.the_save_backup_of_rel_is_not', rel => $rel) . "\n"
                unless $sha->hexdigest eq $files->{$name}{sha256} && -s $dest == ($files->{$name}{size} || 0);
        }
        my $again = hash_files({ tree => $source });
        my $changed = grep { !$again->{$_} || !same_file($files->{$_}, $again->{$_}) } keys %$files;
        $changed ||= grep { !$files->{$_} } keys %$again;
        die phrase('make_save_backup.the_saves_changed_during_the_backup_try') . "\n" if $changed;
        1;
    };
    if (!$ok) {
        my $error = $@;
        # Keep what was copied, but make it clear that it is not a full backup.
        my $mark = $path . phrase('make_save_backup.incomplete');
        rename $path, $mark if !-e $mark && !-l $mark;
        die $error;
    }
    return { path => $path, bytes => $bytes };
}

# Opens a folder in Finder.
sub open_path {
    my ($path) = @_;
    die phrase('open_path.the_folder_is_not_there') . "\n" unless defined $path && length $path && -d $path && !-l $path;
    system($COMMANDS{open}, $path) == 0 or die phrase('open_path.cannot_open_path', path => $path) . "\n";
    return 1;
}

