# ---- Game file checks: no terminal code here ----

# Steam depot paths are relative to the install folder. Real manifests use Hades II.app/... .
# Callers and tests may also pass a path already relative to the .app (Contents/...).
# Returns the path relative to Hades II.app, or undef when the file is outside the app.
sub path_in_game_app {
    my ($relative) = @_;
    return unless defined $relative;
    (my $path = $relative) =~ tr{\\}{/};
    return $1 if $path =~ m{\AHades II\.app/(.*)\z}s;
    return $path if $path =~ m{\AContents/};
    return;
}

# Joins the game app folder with a depot or under-app relative path.
sub game_file_path {
    my ($app, $relative) = @_;
    (my $path = $relative) =~ tr{\\}{/};
    my $under = path_in_game_app($path);
    return "$app/$under" if defined $under;
    # Sibling of the .app inside the Steam install folder.
    return File::Basename::dirname($app) . "/$path";
}

# Optional developer setting: exactly one local dylib SHA-256. Invalid values are ignored.
sub local_dylib_sha256 {
    my ($explicit) = @_;
    my $value = defined $explicit ? $explicit : $ENV{H2_LOCAL_DYLIB_SHA256};
    # Always one value. An empty list would shift the next name and value in a list of arguments.
    return undef unless defined $value && $value =~ /\A[0-9a-f]{64}\z/;
    return $value;
}

# True if the game has a Hell2Pomegranate library, with the renamed original beside it. The loader cannot start
# without that original. This needs no scan: it reads the active library for the version mark that every
# Hell2Pomegranate build has. It changes no file, and it never follows a link. The result is kept until either
# file changes, so drawing a screen does not read the library again.
my $LOADER_MARK = 'hell2pomegranate-version:';
sub loader_present {
    my ($state) = @_;
    my $game = $state->{game} or return 0;
    my $active = game_file_path($game->{app}, $LIBRARY_REL);
    my $orig   = game_file_path($game->{app}, $LIBRARY_ORIG_REL);
    my @key;
    for my $path ($active, $orig) {
        my @info = lstat $path;
        return 0 unless @info && -f _;
        push @key, @info[0, 1, 7, 9];
    }
    my $key = join ':', @key;
    my $saved = $state->{loader_present};
    return $saved->{present} if $saved && $saved->{key} eq $key;
    my $present = file_has_text($active, $LOADER_MARK) ? 1 : 0;
    $state->{loader_present} = { key => $key, present => $present };
    return $present;
}

# True if the file has the text. Reads in parts, so a large file does not use much memory. Stops after 512 MiB.
sub file_has_text {
    my ($path, $text) = @_;
    return 0 if -l $path;
    open my $fh, '<:raw', $path or return 0;
    my ($tail, $read) = ('', 0);
    my $keep = length($text) - 1;
    while ($read < 512 * 1024 * 1024) {
        my $got = sysread $fh, my $chunk, 1024 * 1024;
        last unless $got;
        $read += $got;
        my $part = $tail . $chunk;
        if (index($part, $text) >= 0) { close $fh; return 1 }
        $tail = $keep <= 0 ? '' : length($part) > $keep ? substr($part, -$keep) : $part;
    }
    close $fh;
    return 0;
}

# Maps known h2macos dylib checksums to a version label. A local build is labeled only when it is not a release.
sub known_dylib_versions {
    my ($tested, $local) = @_;
    my %map;
    if ($tested && ref $tested->{releases} eq 'ARRAY') {
        for my $release (@{ $tested->{releases} }) {
            my $sha = $release->{dylib_sha256};
            next unless is_text($sha) && $sha =~ /\A[0-9a-f]{64}\z/;
            $map{$sha} = $release->{version} unless exists $map{$sha};
        }
    }
    if (my $sha = local_dylib_sha256($local)) {
        $map{$sha} = 'local build' unless exists $map{$sha};
    }
    return \%map;
}

# Reads one library file once. Returns size, SHA-1 digest, and SHA-256 hex. Does not follow links.
sub hash_library_file {
    my ($path) = @_;
    my @before = lstat $path or die phrase('shared.cannot_read_path_error', path => $path, error => $!) . "\n";
    die phrase('shared.the_game_library_is_a_link_path', path => $path) . "\n" if -l _;
    die phrase('shared.the_game_library_is_not_a_file', path => $path) . "\n" unless -f _;
    sysopen my $in, $path, Fcntl::O_RDONLY() | Fcntl::O_NOFOLLOW() | Fcntl::O_NONBLOCK()
        or die phrase('shared.cannot_open_path_error', path => $path, error => $!) . "\n";
    binmode $in;
    my $sha1   = Digest::SHA->new(1);
    my $sha256 = Digest::SHA->new(256);
    my $read   = 0;
    while (1) {
        my $count = sysread $in, my ($chunk), 1024 * 1024;
        next if !defined $count && $!{EINTR};
        die phrase('shared.cannot_read_path_error', path => $path, error => $!) . "\n" unless defined $count;
        last if !$count;
        $sha1->add($chunk);
        $sha256->add($chunk);
        $read += $count;
    }
    close $in;
    my @after = lstat $path or die phrase('shared.cannot_read_path_error', path => $path, error => $!) . "\n";
    die phrase('shared.path_changed_during_the_check', path => $path) . "\n"
        unless $before[0] == $after[0] && $before[1] == $after[1] && $before[7] == $after[7]
        && $before[9] == $after[9] && $before[10] == $after[10] && $read == $before[7];
    return { size => $read, sha1 => $sha1->digest, sha256 => $sha256->hexdigest };
}

# Classifies one library path. A file with a checksum from the signed list, or with the Hell2Pomegranate version
# mark, is Hell2Pomegranate. All other files are the game's own library: the app trusts the game files.
sub classify_library_file {
    my ($path, $known) = @_;
    my @st = lstat $path;
    if (!@st) {
        return { kind => 'missing' } if $!{ENOENT};
        return { kind => 'cannot_tell', reason => clean(phrase('classify_library_file.cannot_read_the_game_library_error', error => $!)) };
    }
    return { kind => 'cannot_tell', reason => phrase('classify_library_file.the_game_library_is_a_link') } if -l _;
    return { kind => 'cannot_tell', reason => phrase('classify_library_file.the_game_library_is_not_a_file') } unless -f _;

    my $hash = eval { hash_library_file($path) };
    if ($@) {
        my $error = clean($@);
        return { kind => 'cannot_tell', reason => phrase('classify_library_file.the_game_library_changed_during_the_check') }
            if $error =~ /changed during the check/;
        return { kind => 'cannot_tell', reason => $error };
    }

    my $info = { size => $hash->{size}, sha256 => $hash->{sha256} };
    if (my $version = $known->{ $hash->{sha256} }) {
        return { %$info, kind => 'known_h2macos', version => $version };
    }
    return { %$info, kind => 'known_h2macos', version => undef } if file_has_text($path, $LOADER_MARK);
    return { %$info, kind => 'original' };
}

# Identifies the active library and .orig.dylib. Does not change any file.
# %args: app, library, depot, manifest, tested (optional), local_dylib_sha256 (optional)
sub examine_game_libraries {
    my (%args) = @_;
    my ($app, $library, $depot, $manifest) = @args{qw(app library depot manifest)};
    die phrase('examine_game_libraries.the_library_check_needs_the_game_location') . "\n"
        unless defined $app && defined $library && defined $depot && defined $manifest;

    my $fail = sub {
        my ($reason, %extra) = @_;
        return {
            status => 'cannot tell', state => 'cannot_tell', can_change => 0, reason => $reason,
            active => $extra{active} || { kind => 'cannot_tell' },
            orig   => $extra{orig}   || { kind => 'cannot_tell' },
            h2macos_version => undef,
            %extra,
        };
    };

    my $now = read_game($library);
    return $fail->(phrase('shared.hades_ii_is_not_in_its_steam')) unless $now;
    return $fail->(phrase('shared.the_location_or_version_of_hades_ii_text'))
        unless $now->{app} eq $app && $now->{depot} eq $depot && $now->{manifest} eq $manifest;
    if (my $why = game_busy($now)) {
        return $fail->($why, steam_busy => 1);
    }
    if (game_running()) {
        return $fail->(phrase('examine_game_libraries.close_hades_ii_before_the_app_examines'));
    }

    my $known  = known_dylib_versions($args{tested}, $args{local_dylib_sha256});
    my $active = classify_library_file(game_file_path($app, $LIBRARY_REL), $known);
    my $orig   = classify_library_file(game_file_path($app, $LIBRARY_ORIG_REL), $known);

    if (game_running()) {
        return $fail->(phrase('shared.hades_ii_opened_during_the_check_the'));
    }
    my $again = read_game($library);
    return $fail->(phrase('shared.the_location_or_version_of_hades_ii_text'))
        unless $again && $again->{app} eq $app && $again->{depot} eq $depot && $again->{manifest} eq $manifest;
    if (my $why = game_busy($again)) {
        return $fail->($why, steam_busy => 1);
    }

    my $result = {
        active => $active, orig => $orig,
        depot => "$depot", manifest => "$manifest", checked => time,
    };

    if ($active->{kind} eq 'missing') {
        return {
            %$result, status => 'changed', state => 'changed', can_change => 0,
            h2macos_version => undef,
            reason => phrase('examine_game_libraries.the_active_game_library_is_missing'),
        };
    }
    if ($active->{kind} eq 'cannot_tell' || $orig->{kind} eq 'cannot_tell') {
        return {
            %$result, status => 'cannot tell', state => 'cannot_tell', can_change => 0,
            h2macos_version => $active->{kind} eq 'known_h2macos' ? $active->{version} : undef,
            reason => $active->{reason} || $orig->{reason} || phrase('examine_game_libraries.the_app_cannot_tell_what_the_game'),
        };
    }
    if ($active->{kind} eq 'known_h2macos') {
        my $version = $active->{version};
        # Hell2Pomegranate cannot start without the renamed original beside it.
        if ($orig->{kind} eq 'missing') {
            return {
                %$result, status => 'cannot tell', state => 'needs_repair', can_change => 0,
                h2macos_version => $version,
                reason => phrase('examine_game_libraries.h2macos_is_present_but_the_renamed_original'),
            };
        }
        return {
            %$result, status => 'intact', state => 'installed', can_change => 1,
            h2macos_version => $version,
            reason => phrase('examine_game_libraries.hell2pomegranate_is_installed'),
        };
    }
    return {
        %$result, status => 'intact', state => 'not_installed', can_change => 1,
        h2macos_version => undef,
        reason => phrase('shared.h2macos_is_not_installed'),
    };
}

# The tested list can arrive after the library check. Then the check found Hell2Pomegranate, but not its version.
# This gives the version from the list now in the app, by the SHA-256 that the check found. It does not read the
# files again. Returns true if the version changed.
sub update_h2macos_version {
    my ($state) = @_;
    my $libraries = $state->{libraries} or return 0;
    my $active = $libraries->{active} || {};
    return 0 unless ($active->{kind} // '') eq 'known_h2macos' && !defined $active->{version} && defined $active->{sha256};
    my $known   = known_dylib_versions(($state->{info}{tested} || {})->{data}, local_dylib_sha256());
    my $version = $known->{ $active->{sha256} } // return 0;
    $active->{version} = $libraries->{h2macos_version} = $version;
    # Tested results need the Hell2Pomegranate version, so the C column can change now.
    set_compatibility($state, $_) for @{ $state->{all} || [] }, @{ $state->{local} || [] };
    return 1;
}

# Examines the two library files as a background task. Read-only.
# Finding or choosing the game starts this, so Home can show a start.
# A caller that must check again, such as after Steam, passes force => 1. Returns true when a check starts.
sub start_library_examine {
    my ($state, %options) = @_;
    my $game = $state->{game} or return 0;
    return 0 if !$options{force} && ($state->{examining} || $state->{libraries});
    $state->{examining} = 1;
    start_work($state,
        work => sub {
            return examine_game_libraries(
                app => $game->{app}, library => $game->{library}, depot => $game->{depot},
                manifest => $game->{manifest},
                tested => ($state->{info}{tested} || {})->{data},
                local_dylib_sha256 => local_dylib_sha256(),
            );
        },
        done => sub {
            my ($result) = @_;
            $state->{examining} = 0;
            return unless $state->{game}
                && ($state->{game}{app} || '') eq ($game->{app} || '')
                && "$state->{game}{manifest}" eq "$game->{manifest}";
            $state->{libraries} = $result;
            # Tested results need the Hell2Pomegranate version, so the C column can change now.
            set_compatibility($state, $_) for @{ $state->{all} || [] }, @{ $state->{local} || [] };
            # The tested list can arrive while the check runs.
            update_h2macos_version($state);
            $options{done}->($result) if $options{done};
        },
        failed => sub {
            $state->{examining} = 0;
            $options{failed}->($_[0]) if $options{failed};
        },
    );
    return 1;
}

