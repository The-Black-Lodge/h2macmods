# ---- Thunderstore: no terminal code here ----

# Checks the whole list. If any of it is damaged, the app keeps using the list it already has.
sub read_packages {
    my ($bytes) = @_;
    my $packages = eval { JSON::PP->new->utf8->decode($bytes) };
    my $good = ref $packages eq 'ARRAY' && @$packages && !grep {
        my $package = $_;
        ref $package ne 'HASH' || ref $package->{versions} ne 'ARRAY'
            || grep({ !defined $package->{$_} || ref $package->{$_} || $package->{$_} !~ m{\A[^/\0-\x1f.][^/\0-\x1f]*\z} } qw(full_name name owner))
            || grep({ ref ne 'HASH' || !defined $_->{version_number} } @{ $package->{versions} });
    } @$packages;
    die phrase('read_packages.the_app_cannot_read_the_mod_list') . "\n" unless $good;
    return $packages;
}

# Default search and filter state for FIND-02..04. Kept until the app closes.
# filters maps a filter to include or exclude. A filter that is not there has no effect.
# A filter is category:<name>, compat:<key>, deprecated, or nsfw.
sub default_find_state {
    return {
        search  => '',
        filters => {
            deprecated => 'exclude', nsfw => 'exclude', 'category:Libraries' => 'exclude',
            'compat:incompatible' => 'exclude', 'compat:not_a_mod' => 'exclude',
        },
    };
}

# Search text: treat _ and spaces as the same, and collapse spaces.
sub normalize_search {
    my ($text) = @_;
    $text = '' unless defined $text;
    $text =~ tr/_/ /;
    $text =~ s/\s+/ /g;
    $text =~ s/^ | $//g;
    return $text;
}

# Fold for FIND-02: ignore capitals and accents; keep spaces so partial phrases match.
sub fold_search {
    my ($text) = @_;
    $text = normalize_search($text);
    $text = Unicode::Normalize::NFD($text);
    $text =~ s/\p{Mn}//g;
    return CORE::fc($text);
}

# Whether a row matches the typed search (name, author, description).
sub row_matches_search {
    my ($row, $query) = @_;
    return defined search_rank($row, fold_search($query)) ? 1 : 0;
}

# The fields that search examines, from the most important to the least important.
my @SEARCH_FIELDS = qw(name author description);

# How well a row matches a folded search. A lower number is a better match. The field comes first: a match in the
# name is better than a match in the author, and both are better than a match in the description. In one field, a
# match of all the text is best, then a match at the start, then a match at the start of a word, then a match in a
# word. Returns 0 for an empty search, and undef if the row does not match.
sub search_rank {
    my ($row, $needle) = @_;
    return 0 if $needle eq '';
    for my $tier (0 .. $#SEARCH_FIELDS) {
        my $hay = fold_search($row->{ $SEARCH_FIELDS[$tier] });
        my $at = index($hay, $needle);
        next if $at < 0;
        my $quality = $hay eq $needle ? 0 : $at == 0 ? 1 : 3;
        if ($quality == 3) {
            # A later match can start a word, also when the first match does not.
            for (my $i = $at; $i >= 0; $i = index($hay, $needle, $i + 1)) {
                if (substr($hay, $i - 1, 1) !~ /\w/) { $quality = 2; last }
            }
        }
        return $tier * 4 + $quality;
    }
    return undef;
}

# Folds text one character at a time, the same as fold_search, and keeps where each folded character came from.
# Returns the folded text and a list with the index of the original character for each folded character.
sub fold_with_places {
    my ($text) = @_;
    my ($folded, @from) = ('');
    my @chars = split //, defined $text ? $text : '';
    for my $i (0 .. $#chars) {
        my $char = $chars[$i];
        my $fold;
        if ($char =~ /[\s_]/) {
            next if $folded =~ / \z/ || $folded eq '';
            $fold = ' ';
        }
        else {
            $fold = Unicode::Normalize::NFD($char);
            $fold =~ s/\p{Mn}//g;
            $fold = CORE::fc($fold);
        }
        $folded .= $fold;
        push @from, ($i) x length $fold;
    }
    return ($folded, \@from);
}

# The parts of a text that match a folded search, as [start, end] pairs of character indexes. The end is not part
# of the match. A mark that follows a matched character, such as an accent, is part of the match.
sub search_spans {
    my ($text, $needle) = @_;
    return [] if !defined $text || !defined $needle || $needle eq '';
    my ($folded, $from) = fold_with_places($text);
    my @chars = split //, $text;
    my @spans;
    my $at = 0;
    while ((my $i = index($folded, $needle, $at)) >= 0) {
        my $start = $from->[$i];
        my $end   = $from->[ $i + length($needle) - 1 ] + 1;
        $end++ while $end < @chars && $chars[$end] =~ /\p{Mn}/;
        if (@spans && $start <= $spans[-1][1]) { $spans[-1][1] = $end if $end > $spans[-1][1] }
        else { push @spans, [$start, $end] }
        $at = $i + length $needle;
    }
    return \@spans;
}

# The compatibility filter of each status in the C column. Works includes No problems found. A mod with no result is
# not tested. There is no filter button for it, so it shows unless Works, Partial, or another status is included.
my %COMPAT_FILTER = (
    'Works' => 'works', 'No problems found' => 'works', 'Partly works' => 'partial',
    'Does not work' => 'incompatible', 'Not a game mod' => 'not_a_mod', 'Not tested' => 'not_tested',
);
sub row_compat_filter {
    my ($row) = @_;
    my $result = $row->{compat_result};
    my $status = !$result ? 'Not tested' : $result->{not_a_game_mod} ? 'Not a game mod' : $result->{status} // 'Not tested';
    return $COMPAT_FILTER{$status} // 'not_tested';
}

# The filters that a row has: its categories, its compatibility, and deprecated and nsfw when they apply.
sub row_filter_tags {
    my ($row) = @_;
    my $package = $row->{package} || {};
    return (
        (map { "category:$_" } package_categories($package)),
        'compat:' . row_compat_filter($row),
        ($package->{is_deprecated} ? 'deprecated' : ()),
        ($package->{has_nsfw_content} ? 'nsfw' : ()),
    );
}

# The group of a filter: category, compat, deprecated, or nsfw.
sub filter_group {
    my ($filter) = @_;
    return $filter =~ /\A([^:]+)/ ? $1 : $filter;
}

# Whether a row passes the active filters. A row with an excluded filter is hidden. In each group with an included
# filter, the row must have one of the included filters. Exclude never hides an installed mod because it is
# deprecated, NSFW, a library, or because of its compatibility, so the user can still change it. Mods often need an
# installed library.
sub row_matches_filters {
    my ($row, $find, $records) = @_;
    $find ||= default_find_state();
    my %has = map { $_ => 1 } row_filter_tags($row);
    my $filters = $find->{filters} || {};
    my (%want, %found);
    for my $filter (keys %$filters) {
        my $mode = $filters->{$filter} || '';
        if ($mode eq 'exclude') {
            next if $row->{installed}
                && ($filter eq 'deprecated' || $filter eq 'nsfw' || $filter eq 'category:Libraries' || filter_group($filter) eq 'compat');
            return 0 if $has{$filter};
        }
        elsif ($mode eq 'include') {
            my $group = filter_group($filter);
            $want{$group} = 1;
            $found{$group} = 1 if $has{$filter};
        }
    }
    return 0 if grep { !$found{$_} } keys %want;
    return row_matches_search($row, $find->{search});
}

# Returns the rows to show, with their current status. Installed mods are never hidden by NSFW/deprecated.
# Packages on Thunderstore that are not mods. Hell2Pomegranate gives Hell2Modding, and r2modman is a separate mod
# manager app. Browse mods does not show them, unless one is installed.
my %NOT_MODS = map { $_ => 1 } qw(ebkr-r2modman);
sub is_not_a_mod {
    my ($name) = @_;
    return is_hell2modding($name) || (is_text($name) && $NOT_MODS{$name}) ? 1 : 0;
}

sub visible_rows {
    my ($all, $installed, $find) = @_;
    $find ||= default_find_state();
    my $filters = $find->{filters} || {};
    my @rows;
    for my $row (@$all) {
        my $package = $row->{package};
        my $status  = $installed->{ $package->{full_name} };
        next if !$status && is_not_a_mod($package->{full_name});
        next if !$status && ($filters->{deprecated} || '') eq 'exclude' && $package->{is_deprecated};
        next if !$status && ($filters->{nsfw} || '') eq 'exclude' && $package->{has_nsfw_content};
        set_status($row, $status);
        push @rows, $row;
    }
    return \@rows;
}

# Categories on a package. A package can have none.
sub package_categories {
    my ($package) = @_;
    my @cats = ref($package) eq 'HASH' && ref($package->{categories}) eq 'ARRAY'
        ? @{ $package->{categories} } : ();
    @cats = map { clean($_) } grep { length clean($_) } @cats;
    return @cats;
}

# Applies search and filters to a list of status-ready rows. Uses only saved lists.
sub filter_list_rows {
    my ($rows, $find, $state) = @_;
    $find ||= default_find_state();
    my $records = $state ? $state->{records} : {};
    # Each row keeps the search, so the list can put the best match first and show the matched text.
    my $needle = fold_search($find->{search});
    for my $row (@$rows) {
        $row->{search}      = $needle;
        $row->{search_rank} = search_rank($row, $needle);
    }
    return [grep { row_matches_filters($_, $find, $records) } @$rows];
}

# Short summary of active find settings for the list header.
sub describe_find {
    my ($find) = @_;
    $find ||= default_find_state();
    my $filters = $find->{filters} || {};
    # A group shows only when one of its filters is not the default.
    my $default = default_find_state()->{filters};
    my %changed = map { filter_group($_) => 1 }
        grep { ($filters->{$_} || '') ne ($default->{$_} || '') } keys %{ { %$filters, %$default } };
    my @parts;
    push @parts, phrase('describe_find.find_search') if length normalize_search($find->{search});
    push @parts, phrase('describe_find.find_category') if $changed{category};
    push @parts, phrase('describe_find.find_compatibility') if $changed{compat};
    push @parts, phrase('shared.find_deprecated') if ($filters->{deprecated} || '') ne 'exclude';
    push @parts, phrase('shared.find_nsfw') if ($filters->{nsfw} || '') ne 'exclude';
    return @parts ? join(', ', @parts) : phrase('describe_find.find_defaults');
}

# Clear search and filters on the filters screen. The filters go back to the defaults, and the search text is removed.
sub clear_find_filters {
    my ($list) = @_;
    $list->{find}{filters} = default_find_state()->{filters};
    $list->{find}{search}  = '';
}

# Opens the search box for the current list. The list behind the box changes as the user types. Enter or OK keeps
# the search. Esc or Clear removes it. Down goes from the box to the buttons, and Up on the buttons goes back.
sub start_list_search {
    my ($state, $list) = @_;
    $list //= current_list($state) or return;
    my $find = $list->{find} ||= default_find_state();
    my ($show, $type);
    $show = sub {
        my ($choice) = @_;
        ask($state,
            default  => $choice // 'ok',
            on_top   => $type,
            plan     => sub { return { typing => $find->{search} } },
            question => sub {
                return {
                    title   => phrase('start_list_search.search'),
                    text    => [],
                    input   => { label => phrase('start_list_search.search'), text => $find->{search} },
                    buttons => [
                        { id => 'ok', label => phrase('show_message.ok'), run => sub { } },
                        { id => 'clear', label => phrase('start_list_search.clear'), run => sub { clear_list_search($state, $list) } },
                    ],
                };
            },
        );
    };
    $type = sub {
        $show->();
        open_field($state, $find->{search}, sub {
            my $changed = $find->{search} ne $_[0];
            $find->{search} = $_[0];
            update_lists($state);
            # The best match is at the top, so a new search text selects it.
            $list->{selected} = $list->{top} = 0 if $changed;
            $show->();
        },
            in_dialog => 1,
            search    => 1,
            entered   => sub { $state->{dialog} = undef },
            canceled  => sub { $state->{dialog} = undef; clear_list_search($state, $list) },
            down      => sub { $show->('ok') },
        );
    };
    $type->();
}

# Removes the search text from a list. Returns true if there was a search.
sub clear_list_search {
    my ($state, $list) = @_;
    my $find = $list->{find} or return 0;
    return 0 if !length $find->{search};
    $find->{search} = '';
    update_lists($state);
    return 1;
}

# Unique category names from the Thunderstore list.
sub all_list_categories {
    my ($state) = @_;
    my %seen;
    for my $row (@{ $state->{all} || [] }) {
        next if is_not_a_mod($row->{package}{full_name});
        $seen{$_} = 1 for package_categories($row->{package});
    }
    return sort keys %seen;
}

# Makes a row for every package. This is slow, so it runs in a background task. Each row keeps its full package.
sub prepare_rows {
    my ($packages) = @_;
    # Level 1 sorts alphabetically, ignoring capitals, accents, spaces and punctuation.
    my $collator = Unicode::Collate->new(level => 1);
    my @rows;
    for my $package (@$packages) {
        my $latest = $package->{versions}[0] or next;
        (my $name = $package->{name}) =~ tr/_/ /;
        $name = clean($name);
        my $author = clean($package->{owner});    # Thunderstore calls this the owner
        my $downloads = 0;
        $downloads += $_->{downloads} || 0 for @{ $package->{versions} };
        push @rows, {
            updated     => clean($package->{date_updated}),
            downloads   => $downloads,    # all versions together
            name        => $name,
            name_key    => $collator->getSortKey($name),    # the _key values are only for sorting
            author      => $author,
            author_key  => $collator->getSortKey($author),
            version     => clean($latest->{version_number}),
            description => clean($latest->{description}),
            package     => $package,
        };
    }
    return \@rows;
}

# Updates a row to match its status from inspect_mods, 'removed', or undef if it isn't installed.
sub set_status {
    my ($row, $status) = @_;
    $status = '' unless defined $status;
    $row->{status}    = $status;
    $row->{installed} = $status && $status ne 'removed' ? 1 : 0;
    $row->{off}       = $status eq 'off' || $status eq 'removed' ? 1 : 0;
    $row->{mark}      = $status eq 'on' ? "\x{2713}" : $status eq 'off' ? "\x{25CB}" : $status eq 'removed' ? '-' : $status ? '!' : '';
}

# The installed version of a row's mod if it is older than the latest Thunderstore version, or undef.
sub older_installed {
    my ($state, $row) = @_;
    return undef unless $row->{installed} && $row->{package};
    my ($installed) = record_version(($state->{records} || {})->{ $row->{package}{full_name} });
    return undef unless is_text($installed) && length $installed && is_text($row->{version});
    my $order = eval { compare_versions($installed, $row->{version}) };
    return defined $order && $order < 0 ? clean($installed) : undef;
}

# The mark and color of each status in the C column. Each status has its own shape, because colors are not
# shown with NO_COLOR, and some users cannot see red and green as different colors. Each mark is one column wide.
# Not tested has no mark.
my %COMPAT_MARK = (
    'Works'             => ["\x{2605}", 'compat_good'],      # star
    'No problems found' => ["\x{25CF}", 'compat_good'],      # circle
    'Partly works'      => ["\x{25D0}", 'compat_partly'],    # half circle
    'Does not work'     => ["\x{2717}", 'compat_bad'],       # X
    'Not a game mod'    => ["\x{2298}", 'disabled'],         # circle with a line
);

# Sets the Mac compatibility of a row from the compatibility list that is part of the app. The version is the
# installed version, or the latest version if the mod is not installed. A mod from a different source is always
# Not tested. Needed mods count too (COMP-04). A tested
# result also needs the installed Hell2Pomegranate version and the game files.
sub set_compatibility {
    my ($state, $row) = @_;
    my $mod = $row->{package} && $row->{package}{full_name};
    my $list = $state->{info}{compatibility}{data};
    my %found = (h2macos => ($state->{libraries} || {})->{h2macos_version}, game => $state->{game});
    my $record = $row->{installed} ? ($state->{records} || {})->{ $mod // '' } : undef;
    my ($installed) = $row->{installed} ? record_version($record) : ();
    my $version = defined $installed && length $installed ? $installed : $row->{version};
    my $result;
    # The list does not apply to a mod from a different source, also when the version is the same (MOD-12).
    if ($list && is_text($mod) && is_text($version) && !($record && is_other_source($record->{source}))) {
        my ($entry) = grep { $_->{version_number} eq $version } @{ $row->{package}{versions} || [] };
        my @needed;
        for my $dep (@{ $entry && $entry->{dependencies} || [] }) {
            my ($name, $dep_version) = is_text($dep) && $dep =~ /\A([A-Za-z0-9_]+-[A-Za-z0-9_]+)-(.+)\z/ or next;
            my $dep_result = eval { compatibility_status(mod => $name, version => $dep_version, list => $list, %found) } or next;
            push @needed, { mod => $name, version => $dep_version, result => $dep_result };
        }
        $result = eval { compatibility_status(mod => $mod, version => $version, list => $list, needed => \@needed, %found) };
    }
    my $status = !$result ? 'Not tested' : $result->{not_a_game_mod} ? 'Not a game mod' : $result->{status};
    my ($mark, $color) = @{ $COMPAT_MARK{$status} || ['', undef] };
    $row->{compat_result} = $result;
    $row->{compat}        = $mark;
    $row->{compat_color}  = $color;
}

# Makes a row for a mod that isn't in the Thunderstore list, using only what's on this Mac.
sub local_row {
    my ($name, $record, $status) = @_;
    my ($author, $title) = split /-/, display_name($name), 2;
    ($author, $title) = ('', $author) unless defined $title;
    $title =~ tr/_/ /;
    $title = clean($title);
    $author = clean($author);
    my ($version) = record_version($record);
    my $collator = Unicode::Collate->new(level => 1);
    my $row = {
        name => $title, name_key => $collator->getSortKey($title), author => $author, author_key => $collator->getSortKey($author),
        version => clean($version), description => '', updated => '', downloads => 0, local => 1,
        package => { full_name => $name },
    };
    set_status($row, $status);
    return $row;
}

# Folder names are bytes. This is only for showing them.
sub display_name {
    my ($name) = @_;
    utf8::decode($name);
    return $name;
}

# Mod authors write this text, so remove anything that could control the terminal.
sub clean {
    my ($text) = @_;
    $text = '' unless defined $text;
    $text =~ s/[\x{FE00}-\x{FE0F}]//g;
    $text =~ s/[\p{Cc}\p{Cf}\s]+/ /g;
    $text =~ s/^ | $//g;
    return $text;
}

