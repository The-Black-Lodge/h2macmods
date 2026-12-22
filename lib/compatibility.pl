# ---- Compatibility list: no terminal code here ----

# Display names and how bad each status is. A higher rank is worse. Automatic checks never give Works or Partly works.
my %COMPAT_LABEL = (
    works             => 'Works',
    no_problems_found => 'No problems found',
    partly_works      => 'Partly works',
    does_not_work     => 'Does not work',
);
my %COMPAT_RANK = (
    'Not tested'        => 0,
    'Works'             => 1,
    'No problems found' => 1,
    'Partly works'      => 2,
    'Does not work'     => 3,
);
# How a result was found, and the statuses each way can give (COMP-01). A scan reads the package files and
# never runs the game, so it cannot give Works. A test in the game cannot give No problems found.
my %COMPAT_CHECK_STATUS = (
    scanned => { no_problems_found => 1, partly_works => 1, does_not_work => 1 },
    tested  => { works => 1, partly_works => 1, does_not_work => 1 },
);

# Checks the whole compatibility list. Rejects it if any entry is bad. Returns (data, number, date).
# data is { results => [...], by_mod => { Mod => [results...] } }. Never run anything from this list.
sub read_compatibility {
    my ($bytes) = @_;
    my $list = eval { JSON::PP->new->utf8->decode($bytes) };
    die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n"
        unless ref $list eq 'HASH' && defined $list->{format} && defined $list->{number} && ref $list->{results} eq 'ARRAY';
    die phrase('read_compatibility.this_list_needs_a_newer_version_of') . "\n" if $list->{format} > $LISTS{compatibility}{format};
    die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" unless $list->{format} =~ /\A[1-9][0-9]{0,8}\z/
        && $list->{number} =~ /\A[1-9][0-9]{0,14}\z/;
    my $date = $list->{date};
    die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n"
        unless is_text($date) && $date =~ /\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/;

    my (@results, %by_mod, %seen);
    for my $entry (@{ $list->{results} }) {
        my $result = read_compatibility_entry($entry);
        my $key = join "\0", $result->{mod}, $result->{version}, $result->{check}, $result->{h2macos} || '',
            ($result->{game} ? "@{ $result->{game} }{qw(depot manifest)}" : ''),
            $result->{not_a_game_mod} ? 'app' : ($result->{status_key} || '');
        die phrase('read_compatibility.the_compatibility_list_has_a_duplicate_entry', mod => $result->{mod}) . "\n" if $seen{$key}++;
        push @results, $result;
        push @{ $by_mod{ $result->{mod} } }, $result;
    }
    my $keeps = read_hell2pomegranate_keeps($list->{hell2pomegranate_keeps});
    return ({ results => \@results, by_mod => \%by_mod, keeps => $keeps }, $list->{number} + 0, $date);
}

# Reads hell2pomegranate_keeps: { release => earlier release }. The release keeps the tested results of the earlier
# release, because it changed nothing that a tested mod uses. Returns {} if the list has none. Rejects the list if
# a version is bad, a release keeps itself, or the releases make a loop.
sub read_hell2pomegranate_keeps {
    my ($keeps) = @_;
    return {} unless defined $keeps;
    die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" unless ref $keeps eq 'HASH';
    for my $release (keys %$keeps) {
        my $earlier = $keeps->{$release};
        die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n"
            unless $release =~ /\A[A-Za-z0-9._+-]{1,64}\z/ && is_text($earlier) && $earlier =~ /\A[A-Za-z0-9._+-]{1,64}\z/
            && $release ne $earlier;
    }
    for my $release (keys %$keeps) {
        my ($at, %seen) = ($release);
        while (defined $at) {
            die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" if $seen{$at}++;
            $at = $keeps->{$at};
        }
    }
    return { %$keeps };
}

# The Hell2Pomegranate versions whose tested results apply with this version: { version => distance }.
# The version itself has distance 0, the release that it keeps has 1, and so on. Empty without a version.
sub kept_h2macos_versions {
    my ($list, $h2macos) = @_;
    return {} unless defined $h2macos;
    my $keeps = $list && ref $list->{keeps} eq 'HASH' ? $list->{keeps} : {};
    my ($at, $distance, %kept) = ($h2macos, 0);
    while (defined $at && !exists $kept{$at}) {
        $kept{$at} = $distance++;
        $at = $keeps->{$at};
    }
    return \%kept;
}

# Checks one list entry. All text is untrusted. Links must be http or https.
sub read_compatibility_entry {
    my ($entry) = @_;
    die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" unless ref $entry eq 'HASH';
    my $mod = $entry->{mod};
    die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n"
        unless is_text($mod) && $mod =~ /\A[A-Za-z0-9_]+-[A-Za-z0-9_]+\z/;
    my $version = $entry->{version};
    die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n"
        unless is_text($version) && $version =~ /\A[A-Za-z0-9._+-]{1,64}\z/;

    my $not_app = $entry->{not_a_game_mod};
    if (!defined $not_app) { $not_app = 0 }
    elsif (JSON::PP::is_bool($not_app)) { $not_app = $not_app ? 1 : 0 }
    elsif ($not_app =~ /\A[01]\z/) { $not_app = 0 + $not_app }
    else { die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" }

    my $check = $entry->{check};
    die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n"
        unless is_text($check) && $COMPAT_CHECK_STATUS{$check};

    my ($status_key, $status);
    if (!$not_app) {
        $status_key = $entry->{status};
        die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n"
            unless is_text($status_key) && $COMPAT_LABEL{$status_key} && $COMPAT_CHECK_STATUS{$check}{$status_key};
        $status = $COMPAT_LABEL{$status_key};
    }
    else {
        die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" if defined $entry->{status} && length $entry->{status};
    }

    my $reason = defined $entry->{reason} ? clean($entry->{reason}) : '';
    die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" if length $reason > 500;
    # Partly works and Does not work must say what does not work (COMP-02).
    die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n"
        if !$not_app && !length $reason && ($status_key eq 'partly_works' || $status_key eq 'does_not_work');

    my @problems;
    if (defined $entry->{problems}) {
        die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" unless ref $entry->{problems} eq 'ARRAY';
        for my $item (@{ $entry->{problems} }) {
            die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" unless is_text($item);
            my $text = clean($item);
            die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" if !length $text || length $text > 500;
            push @problems, $text;
        }
        die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" if @problems > 50;
    }

    my @links;
    if (defined $entry->{links}) {
        die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" unless ref $entry->{links} eq 'ARRAY';
        for my $link (@{ $entry->{links} }) {
            die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" unless is_text($link) && $link =~ m{\Ahttps?://[!-~]{1,500}\z}i;
            push @links, $link;
        }
        die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" if @links > 20;
    }

    # Every result has the date and the Hell2Pomegranate version of its check.
    my $date = $entry->{date};
    die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n"
        unless is_text($date) && $date =~ /\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/;

    my $h2macos = $entry->{hell2pomegranate};
    die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n"
        unless is_text($h2macos) && $h2macos =~ /\A[A-Za-z0-9._+-]{1,64}\z/;
    my $game;
    # A scan does not use the game, so it has no game files.
    die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" if $check eq 'scanned' && defined $entry->{game};
    if (defined $entry->{game}) {
        die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" unless ref $entry->{game} eq 'HASH';
        my ($depot, $manifest) = @{ $entry->{game} }{qw(depot manifest)};
        die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n"
            unless is_text($depot) && $depot =~ /\A[0-9]{1,12}\z/
            && is_text($manifest) && $manifest =~ /\A[0-9]{1,20}\z/;
        $game = { depot => $depot, manifest => $manifest };
    }
    if (!$not_app && $check eq 'tested' && ($status_key eq 'works' || $status_key eq 'partly_works')) {
        die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" unless $game;
    }

    my %dependencies;
    if (defined $entry->{dependencies}) {
        die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" unless ref $entry->{dependencies} eq 'HASH';
        for my $name (sort keys %{ $entry->{dependencies} }) {
            my $ver = $entry->{dependencies}{$name};
            die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n"
                unless is_text($name) && $name =~ /\A[A-Za-z0-9_]+-[A-Za-z0-9_]+\z/
                && is_text($ver) && $ver =~ /\A[A-Za-z0-9._+-]{1,64}\z/;
            $dependencies{$name} = $ver;
        }
        die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" if keys %dependencies > 100;
    }

    my @exceptions;
    if (defined $entry->{exceptions}) {
        die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" unless ref $entry->{exceptions} eq 'ARRAY';
        for my $item (@{ $entry->{exceptions} }) {
            die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" unless ref $item eq 'HASH';
            my ($check, $why) = @$item{qw(check reason)};
            die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n"
                unless is_text($check) && $check =~ /\A[A-Za-z0-9_]{1,64}\z/
                && is_text($why) && length clean($why) && length($why) <= 500;
            push @exceptions, { check => $check, reason => clean($why) };
        }
        die phrase('shared.the_app_cannot_read_the_compatibility_list') . "\n" if @exceptions > 50;
    }

    return {
        mod => $mod, version => $version, check => $check, status_key => $status_key, status => $status,
        reason => $reason, problems => \@problems, links => \@links, date => $date,
        h2macos => $h2macos, game => $game, dependencies => \%dependencies,
        exceptions => \@exceptions, not_a_game_mod => $not_app,
    };
}

# Hell2Modding is not a real dependency on Mac. h2macos replaces it.
sub is_hell2modding {
    my ($name) = @_;
    return is_text($name) && $name =~ /\AHell2Modding-/;
}

# Whether a list result applies to this mod version with the given Hell2Pomegranate and game files.
# A scanned result applies to that mod version with any Hell2Pomegranate version: the app shows the version of
# the scan. A tested result needs the same Hell2Pomegranate version, or a version in $kept (from
# kept_h2macos_versions). Tested Works and Partly works also need the same game files.
sub compatibility_result_matches {
    my ($result, $mod, $version, $h2macos, $game, $kept) = @_;
    return 0 unless $result->{mod} eq $mod && $result->{version} eq $version;
    return 1 if $result->{not_a_game_mod};
    return 1 if ($result->{check} || '') eq 'scanned';
    if (defined $result->{h2macos}) {
        return 0 unless defined $h2macos && ($result->{h2macos} eq $h2macos || ($kept && exists $kept->{ $result->{h2macos} }));
    }
    if ($result->{game}) {
        return 0 unless ref $game eq 'HASH'
            && ($game->{depot} || '') eq $result->{game}{depot}
            && ($game->{manifest} || '') eq $result->{game}{manifest};
    }
    if (($result->{status_key} || '') eq 'works' || ($result->{status_key} || '') eq 'partly_works') {
        return 0 unless defined $result->{h2macos} && $result->{game};
    }
    return 1;
}

# The worst status wins. Returns the label.
sub worse_compatibility_status {
    my ($one, $two) = @_;
    $one = 'Not tested' unless defined $one && length $one;
    $two = 'Not tested' unless defined $two && length $two;
    return ($COMPAT_RANK{$two} || 0) > ($COMPAT_RANK{$one} || 0) ? $two : $one;
}

# Selects the Mac compatibility status for one mod version. %args:
#   mod, version     => Thunderstore Namespace-Name and version
#   list             => data from read_compatibility, or undef
#   h2macos          => installed or planned h2macos version, or undef
#   game             => { depot, manifest }, or undef
#   automatic        => { does_not_work => [{check, reason}], needs_review => [{check, reason}] }
#   needed           => [ { mod, version, result => <compatibility_status hash> } or { mod, missing => 1 } ]
# Returns one hash that installation and other functions can use. List text is never run.
sub compatibility_status {
    my (%args) = @_;
    my ($mod, $version) = @args{qw(mod version)};
    die phrase('compatibility_status.the_compatibility_check_needs_a_mod_name') . "\n"
        unless is_text($mod) && $mod =~ /\A[A-Za-z0-9_]+-[A-Za-z0-9_]+\z/
        && is_text($version) && length $version;

    my $empty = {
        mod => $mod, version => $version, status => 'Not tested', needs_review => 0, not_a_game_mod => 0,
        reason => '', problems => [], warnings => [], links => [], matching => [], old_results => [],
        caused_by => undef, setup_problems => [], automatic => [], exceptions_used => [],
        check => '', checked_with => undef, checked_on => undef,
        list_number => undef, list_date => undef,
    };

    my $list = $args{list};
    my @for_mod = $list && ref $list->{by_mod}{$mod} eq 'ARRAY' ? @{ $list->{by_mod}{$mod} } : ();
    my $kept = kept_h2macos_versions($list, $args{h2macos});
    my @matching = grep { compatibility_result_matches($_, $mod, $version, $args{h2macos}, $args{game}, $kept) } @for_mod;
    # A test in the game is better information than a scan. If a tested result applies, scanned results are not used.
    my @tested = grep { !$_->{not_a_game_mod} && ($_->{check} || '') eq 'tested' } @matching;
    if (@tested) {
        # A test with the nearest kept release replaces the tests of earlier releases.
        my ($nearest) = sort { $a <=> $b } map { $kept->{ $_->{h2macos} // '' } // 0 } @tested;
        @matching = grep {
            $_->{not_a_game_mod}
                || (($_->{check} || '') eq 'tested' && ($kept->{ $_->{h2macos} // '' } // 0) == $nearest)
        } @matching;
    }
    my %applies = map { $_ => 1 } @matching;
    my @old = grep {
        $_->{version} ne $version
            || (($_->{check} || '') ne 'scanned' && !$applies{$_} && defined $_->{h2macos} && defined $args{h2macos})
            || ($_->{game} && ref $args{game} eq 'HASH' && (
                $_->{game}{depot} ne ($args{game}{depot} || '') || $_->{game}{manifest} ne ($args{game}{manifest} || '')
            ))
    } @for_mod;

    my $result = { %$empty };
    if (@matching && $matching[0]{not_a_game_mod}) {
        $result->{not_a_game_mod} = 1;
        $result->{matching} = \@matching;
        $result->{reason} = $matching[0]{reason} || phrase('compatibility_status.this_package_is_not_a_game_mod');
        $result->{links} = [map { @{ $_->{links} } } @matching];
        return $result;
    }

    my $status = 'Not tested';
    my (@reasons, @problems, @links, @warnings);
    for my $entry (@matching) {
        next if $entry->{not_a_game_mod};
        $status = worse_compatibility_status($status, $entry->{status});
        push @reasons, $entry->{reason} if length $entry->{reason};
        push @problems, @{ $entry->{problems} };
        push @links, @{ $entry->{links} };
    }
    if (@matching > 1 && $matching[0]{status} && grep { ($_->{status} || '') ne $matching[0]{status} } @matching) {
        push @warnings, phrase('compatibility_status.matching_results_do_not_agree_the_app');
    }

    # Automatic checks can only add Does not work or Needs review. An exception covers one named check.
    my $automatic = $args{automatic} || {};
    my %except;
    for my $entry (@matching) {
        $except{ $_->{check} } = $_ for @{ $entry->{exceptions} || [] };
    }
    my @auto_used;
    for my $item (@{ $automatic->{does_not_work} || [] }) {
        my $check = $item->{check} || next;
        if ($except{$check}) {
            push @{ $result->{exceptions_used} }, { check => $check, reason => $except{$check}{reason} };
            next;
        }
        $status = worse_compatibility_status($status, 'Does not work');
        push @auto_used, { check => $check, reason => clean($item->{reason} || '') };
        push @problems, clean($item->{reason}) if length clean($item->{reason} || '');
    }
    my $needs_review = 0;
    for my $item (@{ $automatic->{needs_review} || [] }) {
        $needs_review = 1;
        push @auto_used, { check => $item->{check} || '', reason => clean($item->{reason} || ''), review => 1 };
    }

    # Needed mods: Does not work spreads unless an exception names both versions. Partly works only warns, and the
    # same exception stops the warning (for a mod made to replace the part that fails). A missing mod is a setup
    # problem. Hell2Modding is ignored.
    my $caused_by;
    for my $dep (@{ $args{needed} || [] }) {
        next unless ref $dep eq 'HASH';
        my $name = $dep->{mod} || next;
        next if is_hell2modding($name);
        if ($dep->{missing}) {
            push @{ $result->{setup_problems} }, phrase('compatibility_status.the_necessary_mod_name_is_not_installed', name => $name);
            next;
        }
        my $dep_result = $dep->{result} || next;
        next if $dep_result->{not_a_game_mod};
        my $allowed = 0;
        for my $entry (@matching) {
            my $want = $entry->{dependencies}{$name};
            $allowed = 1 if defined $want && defined $dep->{version} && $want eq $dep->{version}
                && grep { $_->{check} eq 'dependency' } @{ $entry->{exceptions} || [] };
        }
        if (($dep_result->{status} || '') eq 'Does not work') {
            if (!$allowed) {
                $status = worse_compatibility_status($status, 'Does not work');
                $caused_by ||= $name;
                push @warnings, phrase('compatibility_status.does_not_work_because_name_does_not', name => $name);
            }
        }
        elsif (($dep_result->{status} || '') eq 'Partly works' && !$allowed) {
            push @warnings, phrase('compatibility_status.warning_name_partly_works', name => $name);
        }
    }

    # After a version change, show older results for the same mod as reference only.
    $result->{status} = $status;
    $result->{needs_review} = $needs_review ? 1 : 0;
    $result->{reason} = $reasons[0] || '';
    $result->{problems} = [grep { length } @problems];
    $result->{warnings} = \@warnings;
    $result->{links} = \@links;
    $result->{matching} = \@matching;
    $result->{old_results} = \@old;
    $result->{caused_by} = $caused_by;
    $result->{automatic} = \@auto_used;
    # How the list result was found: scanned or tested, with the Hell2Pomegranate version and date. Empty without one.
    my ($source) = grep { !$_->{not_a_game_mod} } @matching;
    $result->{check} = $source ? $source->{check} : '';
    $result->{checked_with} = $source ? $source->{h2macos} : undef;
    $result->{checked_on} = $source ? $source->{date} : undef;
    if ($list && @for_mod) {
        # list_number and list_date come from the saved list wrapper, not from by_mod alone.
    }
    $result->{list_number} = $args{list_number};
    $result->{list_date} = $args{list_date};
    return $result;
}

