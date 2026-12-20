# ---- Desktop shortcut and PATH, the same as install-h2macmods: no terminal code here ----

# Keep these the same as in install-h2macmods. Its --remove deletes only a shortcut with one of these exact texts.
# --shortcut tells the app to close its Terminal window when it stops. The app changes a shortcut with an earlier text.
our $SHORTCUT_TEXT = <<'SHORTCUT';
#!/bin/sh
# Shortcut made by the h2macmods installer. Open it to start h2macmods.
exec "$HOME/.local/bin/h2macmods" --shortcut
SHORTCUT
our @OLD_SHORTCUT_TEXTS = (<<'SHORTCUT');
#!/bin/sh
# Shortcut made by the h2macmods installer. Open it to start h2macmods.
exec "$HOME/.local/bin/h2macmods"
SHORTCUT
our $PATH_LINE_LABEL = '# Added by the h2macmods installer';
our $PATH_LINE = 'export PATH="$HOME/.local/bin:$PATH"';

# The shortcut name. The app hides the .command ending, so the Desktop shows H2MacMods. Earlier versions of the installer
# and the app made h2macmods.command. The app gives that shortcut the new name. Keep these the same as in install-h2macmods.
our $SHORTCUT_NAME     = 'H2MacMods.command';
our $OLD_SHORTCUT_NAME = 'h2macmods.command';

sub desktop_folder { return "$ENV{HOME}/Desktop" }
sub desktop_shortcut_path { return desktop_folder() . "/$SHORTCUT_NAME" }

# The shortcut that the installer or the app made, with the new name or the old name, or undef. A Mac disk usually
# ignores case, so the app compares the names in the folder list exactly.
sub find_desktop_shortcut {
    my $desktop = desktop_folder();
    return undef if -l $desktop || !-d $desktop;
    opendir my $dir, $desktop or return undef;
    my %names = map { $_ => 1 } readdir $dir;
    closedir $dir;
    for my $name ($SHORTCUT_NAME, $OLD_SHORTCUT_NAME) {
        return "$desktop/$name" if $names{$name} && is_our_shortcut("$desktop/$name");
    }
    return undef;
}

# Gives the shortcut that the installer or the app made the new name, the icon, and a hidden ending. The app does this
# when it starts, so an update changes an old shortcut. It renames only if no different file has the new name. It sets
# the icon only if the shortcut has no icon of its own. Returns the path, or undef if there is no shortcut.
sub update_desktop_shortcut {
    my $path = find_desktop_shortcut() // return undef;
    my $new  = desktop_shortcut_path();
    if ($path ne $new) {
        # On a disk that ignores case, the new name finds the same file. Then the rename changes only the case.
        my @old   = lstat $path or return undef;
        my @there = lstat $new;
        return $path if @there && ($there[0] != $old[0] || $there[1] != $old[1]);
        rename $path, $new or die phrase('shared.cannot_make_path_error', path => $new, error => $!) . "\n";
        $path = $new;
    }
    update_shortcut_text($path);
    style_desktop_shortcut($path) unless shortcut_has_icon($path);
    return $path;
}

# Whether the file has an icon of its own: the custom icon flag in its Finder information. Never changes the file.
sub shortcut_has_icon {
    my ($path) = @_;
    my $pid = open my $xattr, '-|';
    return 1 unless defined $pid;    # if the app cannot look, it changes nothing
    if (!$pid) {
        open STDERR, '>', '/dev/null';
        exec { $COMMANDS{xattr} } $COMMANDS{xattr}, '-px', 'com.apple.FinderInfo', $path or POSIX::_exit(127);
    }
    my $hex = do { local $/; <$xattr> } // '';
    close $xattr;
    my $code = $? >> 8;
    return 0 if $code == 1;    # no Finder information
    return 1 unless $code == 0;
    my @bytes = map { hex } $hex =~ /([0-9A-Fa-f]{2})/g;
    return @bytes > 8 && ($bytes[8] & 0x04) ? 1 : 0;
}

# The script that hides the .command ending and sets the icon. The icon comes on standard input, in base64.
my $SHORTCUT_SCRIPT = <<'SCRIPT';
function run(argv) {
    ObjC.import('AppKit');
    var path = argv[0];
    var text = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile;
    var image = $.NSImage.alloc.initWithData($.NSData.alloc.initWithBase64EncodedDataOptions(text, 1));
    var hidden = $.NSFileManager.defaultManager.setAttributesOfItemAtPathError($({ NSFileExtensionHidden: true }), path, null);
    var icon = !image.isNil() && $.NSWorkspace.sharedWorkspace.setIconForFileOptions(image, path, 0);
    if (!hidden || !icon) throw new Error();
}
SCRIPT

# Hides the .command ending of the shortcut and gives it the h2macmods desktop icon. These are Finder settings of the
# file. Its text does not change. Returns true if both changed.
sub style_desktop_shortcut {
    my ($path) = @_;
    my $pid = open my $to, '|-';
    return 0 unless defined $pid;
    if (!$pid) {
        open STDOUT, '>', '/dev/null';
        open STDERR, '>', '/dev/null';
        %ENV = (HOME => '/var/empty', PATH => '/usr/bin:/bin');
        exec { $COMMANDS{osascript} } $COMMANDS{osascript}, '-l', 'JavaScript', '-e', $SHORTCUT_SCRIPT, $path or POSIX::_exit(127);
    }
    local $SIG{PIPE} = 'IGNORE';
    print {$to} $SHORTCUT_ICON;
    close $to;
    return $? == 0 ? 1 : 0;
}

# Whether a path is the shortcut that the installer or the app made. Never follows a link.
sub is_our_shortcut {
    my ($path) = @_;
    my $text = shortcut_text($path);
    return defined $text && grep({ $text eq $_ } $SHORTCUT_TEXT, @OLD_SHORTCUT_TEXTS) ? 1 : 0;
}

# The text of a file that can be a shortcut, or undef. Never follows a link, and never reads a large file.
sub shortcut_text {
    my ($path) = @_;
    return undef if -l $path || !-f $path;
    my $size = -s _;
    return undef unless grep { $size == length } $SHORTCUT_TEXT, @OLD_SHORTCUT_TEXTS;
    open my $file, '<:raw', $path or return undef;
    local $/;
    my $text = <$file>;
    close $file;
    return $text;
}

# Gives a shortcut with an earlier text the current text. The file stays the same, so its icon and hidden ending stay.
# Returns true if the text changed.
sub update_shortcut_text {
    my ($path) = @_;
    my $text = shortcut_text($path);
    return 0 unless defined $text && grep { $text eq $_ } @OLD_SHORTCUT_TEXTS;
    sysopen my $file, $path, Fcntl::O_WRONLY() | Fcntl::O_TRUNC() | Fcntl::O_NOFOLLOW() or return 0;
    my $ok = print {$file} $SHORTCUT_TEXT;
    return close($file) && $ok ? 1 : 0;
}

# Makes the Desktop shortcut. Never replaces a file. Returns made or exists, or dies with the reason.
sub make_desktop_shortcut {
    my $path = desktop_shortcut_path();
    my $desktop = File::Basename::dirname($path);
    die phrase('make_desktop_shortcut.there_is_no_desktop_folder_at_path', path => $desktop) . "\n"
        if -l $desktop || !-d $desktop;
    if (find_desktop_shortcut()) {
        update_desktop_shortcut();
        return 'exists';
    }
    die phrase('make_desktop_shortcut.a_different_file_is_at_path', path => $path) . "\n" if -e $path || -l $path;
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
    style_desktop_shortcut($path);    # if this fails, the shortcut works with the plain icon and name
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

# Each shell settings file that has the PATH line that the installer or the app added. The uninstall looks in all the
# files that the installer can change for zsh and bash, because the shell can be different since the install.
sub path_line_files {
    my @names;
    my $zdot = $ENV{ZDOTDIR};
    push @names, ($zdot =~ s/\A~/$ENV{HOME}/r) . '/.zshrc' if defined $zdot && length $zdot;
    push @names, map { "$ENV{HOME}/$_" } qw(.zshrc .bash_profile .bash_login .profile);
    my (%seen, @files);
    for my $file (@names) {
        next if $seen{$file}++ || -l $file || !-f $file;
        my $data = eval { read_settings_file($file) };
        push @files, $file if defined $data && defined path_line_at($data);
    }
    return \@files;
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

# Removes only the exact PATH line that the installer or the app added. Saves a copy of the file first. $file is the
# settings file that path_line_file found before, for work that runs without the shell of the user.
# Returns { file, backup }, or dies with the reason.
sub remove_from_path {
    my ($file) = @_;
    $file //= path_line_file();
    die phrase('remove_from_path.the_app_did_not_find_its_path') . "\n" unless defined $file && -f $file && !-l $file;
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
# Returns the path that it removed.
sub remove_desktop_shortcut {
    my $path = find_desktop_shortcut()
        // die phrase('remove_desktop_shortcut.the_shortcut_at_path_changed_or', path => desktop_shortcut_path()) . "\n";
    unlink $path or die phrase('remove_h2macmods.cannot_remove_path_error', path => $path, error => $!) . "\n";
    return $path;
}

