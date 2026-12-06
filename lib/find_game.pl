# ---- Find the game: no terminal code here ----

# This only reads files. Steam's files aren't documented, so if one has anything unexpected, the app doesn't guess.
# They also have account data, so only read the values listed here, and never show or save a whole file.

my $GAME_ID    = '1145350';
my $DEPOT_ID   = '1145355';                              # Steam's Mac files
my $BUNDLE_ID  = 'com.supergiantgames.macos.hades2';
my $MAX_VDF    = 1024 * 1024;
# h2macos replaces this Steam library and keeps the original beside it.
my $LIBRARY_REL      = 'Contents/Frameworks/libsdkencryptedappticket.dylib';
my $LIBRARY_ORIG_REL = 'Contents/Frameworks/libsdkencryptedappticket.orig.dylib';

# Reads Valve's KeyValues text. Returns a list of [key, value], where a value is text or another list. Names and
# paths stay as bytes. It dies if it finds anything it doesn't know, such as an include, a condition or text
# without quotes.
sub parse_vdf {
    my ($text) = @_;
    my $bad = sub { die phrase('parse_vdf.the_app_cannot_read_a_steam_file', value => $_[0]) . "\n" };
    $bad->(phrase('parse_vdf.it_is_too_large')) if length $text > $MAX_VDF;
    $bad->(phrase('parse_vdf.it_has_data_that_is_not_text')) if $text =~ /\0/;
    $text =~ s/\A\xEF\xBB\xBF//;
    my @open = ([]);
    my $key;
    pos($text) = 0;
    while (1) {
        $text =~ m{\G(?:\s+|//[^\n]*)*}gc;
        last if pos($text) == length $text;
        if ($text =~ /\G"/gc) {
            my $value = '';
            until ($text =~ /\G"/gc) {
                if    ($text =~ /\G([^"\\]+)/gc) { $value .= $1 }
                elsif ($text =~ /\G\\(.)/gcs) {
                    my %escapes = ('\\' => '\\', '"' => '"', n => "\n", t => "\t", r => "\r");
                    $bad->(phrase('parse_vdf.it_has_an_unknown_code')) unless exists $escapes{$1};
                    $value .= $escapes{$1};
                }
                else { $bad->(phrase('parse_vdf.it_is_not_complete')) }
            }
            if (!defined $key) {
                $bad->(phrase('parse_vdf.it_uses_a_different_file')) if $value =~ /\A#/;
                $key = $value;
            }
            else {
                push @{ $open[-1] }, [$key, $value];
                $key = undef;
            }
        }
        elsif ($text =~ /\G\{/gc) {
            $bad->(phrase('parse_vdf.a_section_does_not_have_a_name')) unless defined $key;
            $bad->(phrase('parse_vdf.it_has_too_many_sections')) if @open > 32;
            my $list = [];
            push @{ $open[-1] }, [$key, $list];
            push @open, $list;
            $key = undef;
        }
        elsif ($text =~ /\G\}/gc) {
            $bad->(phrase('parse_vdf.it_has_an_incorrect_end')) if @open < 2 || defined $key;
            pop @open;
        }
        else {
            $bad->(phrase('parse_vdf.it_has_data_that_the_app_does'));
        }
    }
    $bad->(phrase('parse_vdf.it_is_not_complete')) if @open != 1 || defined $key;
    return $open[0];
}

# Returns one value from a list made by parse_vdf, or undef if it isn't there. Steam ignores capitals in names. Two
# values with the same name are an error, because the app can't tell which one Steam uses.
sub vdf_value {
    my ($list, $key) = @_;
    my @found = ref $list ? grep { lc $_->[0] eq lc $key } @$list : ();
    die phrase('vdf_value.the_app_cannot_read_a_steam_file_2', key => $key) . "\n" if @found > 1;
    return @found ? $found[0][1] : undef;
}

sub vdf_text {
    my ($list, $key) = @_;
    my $value = vdf_value($list, $key);
    die phrase('vdf_text.the_app_cannot_read_a_steam_file_3', key => $key) . "\n" if ref $value;
    return $value;
}

# Reads a Steam file, or returns undef if it isn't there.
sub read_steam_file {
    my ($path) = @_;
    sysopen my $file, $path, Fcntl::O_RDONLY() | Fcntl::O_NONBLOCK() or do {
        return if $!{ENOENT} || $!{ENOTDIR};
        die phrase('read_steam_file.cannot_open_a_steam_file_error', error => $!) . "\n";
    };
    binmode $file;
    die phrase('read_steam_file.a_steam_file_is_not_correct_it') . "\n" unless -f $file;
    my $text = '';
    while (1) {
        my $count = sysread $file, $text, 65536, length $text;
        next if !defined $count && $!{EINTR};
        die phrase('read_steam_file.cannot_read_a_steam_file_error', error => $!) . "\n" unless defined $count;
        last if !$count;
        die phrase('read_steam_file.a_steam_file_is_too_large') . "\n" if length $text > $MAX_VDF;
    }
    return parse_vdf($text);
}

# Returns the path of every Steam library. Steam's own folder is always first.
sub steam_libraries {
    my ($steam) = @_;
    my @paths = ($steam);
    my $file  = read_steam_file("$steam/steamapps/libraryfolders.vdf");
    if ($file) {
        my $list = vdf_value($file, 'libraryfolders');
        die phrase('steam_libraries.the_app_cannot_read_the_list_of') . "\n" unless ref $list;
        for my $entry (grep { $_->[0] =~ /\A[0-9]+\z/ } @$list) {
            my $path = ref $entry->[1] ? vdf_text($entry->[1], 'path') : $entry->[1];
            die phrase('steam_libraries.the_app_cannot_read_the_list_of') . "\n" unless defined $path && $path =~ m{\A/} && $path !~ /\n/;
            push @paths, $path;
        }
    }
    my %seen;
    return grep { !$seen{$_}++ } @paths;
}

# Reads Steam's record for the game in one library. Returns undef if the game isn't in it, or a hash of:
#   app      => the path of Hades II.app
#   library  => the library it's in
#   manifest => the ID of the installed files, with depot. Together, these identify the game's version.
#   build, flags, target => Steam's build, state and next build. They're only for information and readiness.
#   id       => the app's disk and file ID, to find two paths to the same copy
# It dies if there's a record, but the app can't confirm that it's the Steam version for a Mac.
sub read_game {
    my ($library) = @_;
    my $file = read_steam_file("$library/steamapps/appmanifest_$GAME_ID.acf") or return;
    my $bad  = sub { die phrase('read_game.the_app_cannot_confirm_this_copy_of', value => $_[0]) . "\n" };
    my $data = vdf_value($file, 'AppState');
    $bad->(phrase('read_game.the_steam_record_is_not_correct')) unless ref $data && (vdf_text($data, 'appid') || '') eq $GAME_ID;
    my $folder = vdf_text($data, 'installdir');
    $bad->(phrase('read_game.its_folder_is_not_safe')) if !defined $folder || $folder eq '' || $folder =~ m{\A\.\.?\z|[/\n]};

    my $depots   = vdf_value($data, 'InstalledDepots');
    my $depot    = vdf_value($depots, $DEPOT_ID);
    my $manifest = vdf_text($depot, 'manifest');
    $bad->(phrase('read_game.it_is_not_the_mac_version_from')) unless ref $depot;
    $bad->(phrase('read_game.its_version_is_not_clear')) unless defined $manifest && $manifest =~ /\A[1-9][0-9]{0,19}\z/;

    my $app  = "$library/steamapps/common/$folder/Hades II.app";
    my @info = stat $app or $bad->($!{ENOENT} ? phrase('read_game.its_files_are_not_there') : phrase('read_game.the_app_cannot_open_its_files_error', error => $!));
    $bad->(phrase('read_game.its_files_are_not_there')) unless -d _ && -f "$app/Contents/MacOS/Hades II";
    # Links could lead to a copy that Steam doesn't control.
    my ($real, $common) = map { Cwd::realpath($_) } $app, "$library/steamapps/common";
    $bad->(phrase('read_game.it_is_not_in_its_steam_library')) unless defined $real && defined $common && inside($real, $common);
    $bad->(phrase('read_game.it_is_not_the_mac_version_of')) if read_plist("$app/Contents/Info.plist", 'CFBundleIdentifier') ne $BUNDLE_ID;
    return {
        app => $app, library => $library, depot => $DEPOT_ID, manifest => $manifest, id => "$info[0]:$info[1]",
        map { my $value = vdf_text($data, $_->[1]); $_->[0] => defined $value && $value =~ /\A[0-9]{1,20}\z/ ? $value : $_->[0] eq 'target' && !defined $value ? undef : 'unknown' }
            ['build', 'buildid'], ['flags', 'StateFlags'], ['target', 'TargetBuildID'],
    };
}

# Returns the game's own version, only to show it. It doesn't identify the files.
sub game_version {
    my ($game) = @_;
    my $version = eval { read_plist("$game->{app}/Contents/Info.plist", 'CFBundleShortVersionString') };
    return defined $version && $version =~ /\A[0-9A-Za-z._-]{1,40}\z/ ? $version : 'not known';
}

sub read_plist {
    my ($path, $key) = @_;
    open my $plutil, '-|', $COMMANDS{plutil}, '-extract', $key, 'raw', '-o', '-', $path or die phrase('shared.cannot_read_path_error', path => $path, error => $!) . "\n";
    my $value = do { local $/; <$plutil> };
    close $plutil or die phrase('read_plist.the_app_cannot_read_the_version_data') . "\n";
    $value = '' unless defined $value;
    chomp $value;
    return $value;
}

# Looks in every Steam library. Returns a hash of:
#   games       => each confirmed copy (see read_game). Two paths to the same copy only count once.
#   unavailable => libraries that aren't there now, such as ones on a drive that isn't connected
#   problems    => why a library or copy couldn't be used
sub find_games {
    my ($steam) = @_;
    my %result = (games => [], unavailable => [], problems => []);
    my @libraries = eval { steam_libraries($steam) };
    if ($@) {
        push @{ $result{problems} }, $@;
        # Steam's own folder can still be checked.
        @libraries = ($steam);
    }
    my %seen;
    for my $library (@libraries) {
        # An empty folder can be left where a drive was, so look for steamapps. Never make any of these folders.
        if (!-d "$library/steamapps") {
            push @{ $result{unavailable} }, $library;
            next;
        }
        my $game = eval { read_game($library) };
        push @{ $result{problems} }, display_name($library) . ": $@" if $@;
        push @{ $result{games} }, $game if $game && !$seen{ $game->{id} }++;
    }
    return \%result;
}

# Checks a location that the user gave: Hades II.app, its folder, or its Steam library. Giving a location doesn't
# skip any checks.
sub find_game_at {
    my ($path) = @_;
    die phrase('find_game_at.give_the_full_path_it_must_start') . "\n" unless $path =~ m{\A/} && $path !~ /[\0\n]/;
    (my $at = $path) =~ s{/+\z}{};
    while (length $at) {
        if (-e "$at/steamapps/appmanifest_$GAME_ID.acf") {
            my $game = read_game($at) or last;
            # It has to be the copy that the user chose, not only one in the same library.
            my $real   = Cwd::realpath($path);
            my $folder = Cwd::realpath(File::Basename::dirname($game->{app}));
            my @right  = grep { defined } Cwd::realpath($at), Cwd::realpath($game->{app}), $folder, Cwd::realpath("$at/steamapps"), Cwd::realpath("$at/steamapps/common");
            die phrase('find_game_at.the_steam_record_is_for_a_different') . "\n" unless defined $real && grep { $_ eq $real } @right;
            return $game;
        }
        $at =~ s{/[^/]*\z}{};
    }
    die phrase('find_game_at.the_app_cannot_find_the_steam_version') . "\n";
}

# Why Steam isn't ready, or undef if it is. Any state that the app doesn't know counts as not ready.
sub game_busy {
    my ($game) = @_;
    return phrase('game_busy.steam_must_complete_its_work_on_hades') if $game->{flags} ne '4';
    # Two values that can't be read aren't the same version.
    return phrase('game_busy.the_app_cannot_read_the_version_data') if grep { defined && $_ eq 'unknown' } @$game{qw(build target)};
    return phrase('game_busy.steam_has_an_update_for_hades_ii')
        if defined $game->{target} && $game->{target} ne $game->{build};
    return;
}

