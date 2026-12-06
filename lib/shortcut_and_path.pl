# ---- Desktop shortcut and PATH, the same as install-h2macmods: no terminal code here ----

# Keep these the same as in install-h2macmods. Its --remove deletes only a shortcut with this exact text.
our $SHORTCUT_TEXT = <<'SHORTCUT';
#!/bin/sh
# Shortcut made by the h2macmods installer. Open it to start h2macmods.
exec "$HOME/.local/bin/h2macmods"
SHORTCUT
our $PATH_LINE_LABEL = '# Added by the h2macmods installer';
our $PATH_LINE = 'export PATH="$HOME/.local/bin:$PATH"';

sub desktop_shortcut_path { return "$ENV{HOME}/Desktop/h2macmods.command" }

# Whether a path is the shortcut that the installer or the app made. Never follows a link.
sub is_our_shortcut {
    my ($path) = @_;
    return 0 if -l $path || !-f $path;
    return 0 if -s _ != length $SHORTCUT_TEXT;
    open my $file, '<:raw', $path or return 0;
    local $/;
    my $text = <$file>;
    close $file;
    return defined $text && $text eq $SHORTCUT_TEXT ? 1 : 0;
}

# Makes the Desktop shortcut. Never replaces a file. Returns made or exists, or dies with the reason.
sub make_desktop_shortcut {
    my $path = desktop_shortcut_path();
    my $desktop = File::Basename::dirname($path);
    die phrase('make_desktop_shortcut.there_is_no_desktop_folder_at_path', path => $desktop) . "\n"
        if -l $desktop || !-d $desktop;
    if (-e $path || -l $path) {
        return 'exists' if is_our_shortcut($path);
        die phrase('make_desktop_shortcut.a_different_file_is_at_path', path => $path) . "\n";
    }
    sysopen my $file, $path, Fcntl::O_WRONLY() | Fcntl::O_CREAT() | Fcntl::O_EXCL() | Fcntl::O_NOFOLLOW(), 0755
        or die phrase('shared.cannot_make_path_error', path => $path, error => $!) . "\n";
    my $ok = print {$file} $SHORTCUT_TEXT;
    $ok = close($file) && $ok;
    if (!$ok) {
        my $error = "$!";
        # The app made this file with O_EXCL, so it can remove it.
        unlink $path;
        die phrase('shared.cannot_make_path_error', path => $path, error => $error) . "\n";
    }
    chmod 0755, $path;
    return 'made';
}

# The shell settings file for PATH, or undef for a shell that is not zsh or bash.
sub path_settings_file {
    my $shell = $ENV{SHELL} // '';
    if ($shell =~ m{/zsh\z}) {
        my $zdot = $ENV{ZDOTDIR};
        my $dir = defined $zdot && length $zdot ? $zdot =~ s/\A~/$ENV{HOME}/r : $ENV{HOME};
        return "$dir/.zshrc";
    }
    if ($shell =~ m{/bash\z}) {
        for my $name (qw(.bash_profile .bash_login .profile)) {
            my $path = "$ENV{HOME}/$name";
            return $path if -e $path || -l $path;
        }
        return "$ENV{HOME}/.bash_profile";
    }
    return undef;
}

# Whether this Terminal or the settings file already has ~/.local/bin on PATH.
sub local_bin_on_path {
    my ($file) = @_;
    my $local = "$ENV{HOME}/.local/bin";
    return 1 if grep { $_ eq $local || $_ eq "$local/" } split /:/, $ENV{PATH} // '';
    return 0 unless defined $file && -f $file && !-l $file;
    open my $in, '<:raw', $file or return 0;
    local $/;
    my $data = <$in> // '';
    close $in;
    return defined path_line_at($data) || path_sets_local_bin($data) ? 1 : 0;
}

# Whether shell settings have a line, not a comment, that puts ~/.local/bin on PATH.
# A line that only runs a program from that folder does not count.
sub path_sets_local_bin {
    my ($data) = @_;
    return $data =~ /^[ \t]*(?:export[ \t]+)?(?:PATH|path)[ \t]*\+?=[^#\n]*\.local\/bin/m ? 1 : 0;
}

sub settings_error {
    my ($file) = @_;
    return phrase('apply_update_mod.cannot_update_name_error', name => $file, error => $!) . "\n";
}

sub read_settings_file {
    my ($file) = @_;
    open my $in, '<:raw', $file or die settings_error($file);
    my $data = do { local $/; <$in> } // '';
    close $in;
    return $data;
}

# Saves a copy of the shell settings file before a change. Never replaces an earlier copy.
sub save_settings_copy {
    my ($file, $data) = @_;
    for my $n (1 .. 100) {
        my $name = $n == 1 ? "$file.h2macmods-bak" : "$file.h2macmods-bak-$n";
        next if -e $name || -l $name;
        sysopen my $out, $name, Fcntl::O_WRONLY() | Fcntl::O_CREAT() | Fcntl::O_EXCL() | Fcntl::O_NOFOLLOW(), 0600
            or next;
        my $ok = print {$out} $data;
        $ok = close($out) && $ok;
        die settings_error($file) unless $ok;
        return $name;
    }
    die settings_error($file);
}

# Where the PATH line that the installer or the app added starts, or undef.
sub path_line_at {
    my ($data) = @_;
    my $block = "$PATH_LINE_LABEL\n$PATH_LINE";
    my $at = 0;
    while (($at = index($data, $block, $at)) >= 0) {
        my $after = $at + length $block;
        return $at if ($at == 0 || substr($data, $at - 1, 1) eq "\n")
            && ($after == length $data || substr($data, $after, 1) eq "\n");
        $at++;
    }
    return undef;
}

# The shell settings file, if it has the PATH line that the installer or the app added.
sub path_line_file {
    my $file = path_settings_file();
    return undef unless defined $file && -f $file && !-l $file;
    my $data = eval { read_settings_file($file) };
    return defined $data && defined path_line_at($data) ? $file : undef;
}

# Adds the PATH line, as the installer does. Saves a copy of the earlier file first.
# Returns { result => 'exists' } or { result => 'added', file, backup }, or dies with the reason.
sub add_to_path {
    my $file = path_settings_file();
    die phrase('add_to_path.the_app_changes_path_only_for_zsh') . "\n" unless defined $file;
    return { result => 'exists', file => $file } if local_bin_on_path($file);
    die phrase('add_to_path.path_is_a_link_or_not_a_file', path => $file) . "\n"
        if -l $file || (-e $file && !-f $file);
    my $backup = -e $file ? save_settings_copy($file, read_settings_file($file)) : undef;
    sysopen my $out, $file, Fcntl::O_WRONLY() | Fcntl::O_APPEND() | Fcntl::O_CREAT() | Fcntl::O_NOFOLLOW(), 0644
        or die settings_error($file);
    my $ok = print {$out} "\n$PATH_LINE_LABEL\n$PATH_LINE\n";
    $ok = close($out) && $ok;
    die settings_error($file) unless $ok;
    return { result => 'added', file => $file, backup => $backup };
}

# Removes only the exact PATH line that the installer or the app added. Saves a copy of the file first.
# Returns { file, backup }, or dies with the reason.
sub remove_from_path {
    my $file = path_line_file();
    die phrase('remove_from_path.the_app_did_not_find_its_path') . "\n" unless defined $file;
    my $data = read_settings_file($file);
    my $at = path_line_at($data);
    die phrase('remove_from_path.the_app_did_not_find_its_path') . "\n" unless defined $at;
    my $backup = save_settings_copy($file, $data);
    my $end = $at + length("$PATH_LINE_LABEL\n$PATH_LINE");
    $end++ if $end < length $data;    # the new line after it
    # The installer and the app put an empty line before it.
    $at-- if $at >= 2 && substr($data, $at - 2, 2) eq "\n\n";
    substr($data, $at, $end - $at, '');
    my $mode = (stat $file)[2] & 07777;
    my $tmp = "$file.h2macmods-tmp-$$";
    sysopen my $out, $tmp, Fcntl::O_WRONLY() | Fcntl::O_CREAT() | Fcntl::O_EXCL() | Fcntl::O_NOFOLLOW(), $mode
        or die settings_error($file);
    my $ok = print {$out} $data;
    $ok = close($out) && $ok;
    if (!$ok || !rename($tmp, $file)) {
        my $error = settings_error($file);
        # The app made this file with O_EXCL, so it can remove it.
        unlink $tmp;
        die $error;
    }
    return { file => $file, backup => $backup };
}

# Removes the Desktop shortcut only if it has the exact text that the installer or the app wrote.
sub remove_desktop_shortcut {
    my $path = desktop_shortcut_path();
    die phrase('remove_desktop_shortcut.the_shortcut_at_path_changed_or', path => $path) . "\n" unless is_our_shortcut($path);
    unlink $path or die phrase('remove_h2macmods.cannot_remove_path_error', path => $path, error => $!) . "\n";
    return 1;
}

