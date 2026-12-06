# ---- Mod packages: no terminal code here ----

# Packages are zip files, and nothing in them can be trusted. prepare_package checks every part of the zip, and
# reads all of its data, before it makes any files. Nothing in a package is ever run, and no check can be skipped.
# Only use it in a task, because it can be slow.

our %ZIP_LIMITS = (
    files   => 50_000,
    list    => 64 * 1024 * 1024,             # the zip's list of files
    size    => 16 * 1024 * 1024 * 1024,      # all the files, unpacked
    always  => 2 * 1024 * 1024 * 1024,       # up to this much is fine, however well it's compressed
    times   => 100,                          # over that, how many times larger than the zip it can be
    path    => 900,                          # bytes in one path
    name    => 255,                          # bytes in one name, which is the limit in macOS
);

# Checks a package, then unpacks it into a new folder as plugins/MOD/..., plugins_data/MOD/... and config/MOD/...
# $size is its size in the Thunderstore list. Returns a hash of:
#   files    => each new file, as plugins/path and so on (without MOD) => its size and sha256
#   package  => the package's main manifest. The installed one can be different.
#   manifest => the version in the installed manifest
#   mod_id   => the ID that h2macos will use, if it's clear
# If it dies, the package can't be used, and the folder is gone.
sub prepare_package {
    my ($path, $size, $mod, $folder, $report) = @_;
    die phrase('shared.the_mod_name_is_not_safe') . "\n" unless $mod =~ /\A[A-Za-z0-9_]+-[A-Za-z0-9_]+\z/;
    my $zip   = open_zip($path, $size);
    my $files = place_files($zip->{entries});

    # Reading everything twice means damage is found before any file is made, even in a very large package.
    my ($done, $shown) = (0, 0);
    my $read = sub {
        $done += $_[0];
        return if !$report || $done - $shown < 4 * 1024 * 1024;
        $report->($done, 2 * $zip->{size});
        $shown = $done;
    };
    my $manifest = '';
    for my $entry (@{ $zip->{entries} }) {
        my $keep = $entry->{name} eq 'manifest.json';
        die phrase('prepare_package.the_package_manifest_is_too_large') . "\n" if $keep && $entry->{size} > 1024 * 1024;
        read_entry($zip, $entry, sub { $read->(length $_[0]); $manifest .= $_[0] if $keep });
    }
    my $package = read_package_manifest($manifest);

    mkdir $folder, 0700 or die phrase('shared.cannot_make_path_error', path => $folder, error => $!) . "\n";
    my $result = eval {
        my %saved;
        for my $name (sort keys %$files) {
            my ($part, $rest) = split m{/}, $name, 2;
            my $sha = Digest::SHA->new(256);
            my $new = make_parents($folder, "$part/$mod/$rest");
            sysopen my $file, $new, Fcntl::O_WRONLY() | Fcntl::O_CREAT() | Fcntl::O_EXCL() | Fcntl::O_NOFOLLOW(), 0644
                or die phrase('shared.cannot_save_path_error', path => $new, error => $!) . "\n";
            binmode $file;
            read_entry($zip, $files->{$name}, sub {
                eval { write_all($file, $_[0]); 1 } or die phrase('shared.cannot_save_path_error', path => $new, error => $@);
                $sha->add($_[0]);
                $read->(length $_[0]);
            });
            close $file or die phrase('shared.cannot_save_path_error', path => $new, error => $!) . "\n";
            $saved{$name} = { size => $files->{$name}{size}, sha256 => $sha->hexdigest };
        }
        my $installed = read_mod("$folder/plugins/$mod");
        +{ files => \%saved, package => $package, manifest => $installed->{version}, mod_id => $installed->{mod_id} };
    };
    if (!$result) {
        my $error = $@;
        my $parent = File::Basename::dirname($folder);
        eval { remove_folder($parent, $folder) };
        die $error;
    }
    return $result;
}

# Makes the folders for a new file inside $top, and returns its full path. The names have already been checked.
sub make_parents {
    my ($top, $name) = @_;
    my @parts = split m{/}, $name;
    my $last  = pop @parts;
    my $path  = $top;
    for my $part (@parts) {
        $path .= "/$part";
        next if mkdir $path, 0755;
        die phrase('shared.cannot_make_path_error', path => $path, error => $!) . "\n" unless $!{EEXIST};
        lstat $path;
        die phrase('make_parents.cannot_make_path_it_is_not_a', path => $path) . "\n" unless -d _;
    }
    return "$path/$last";
}

# Makes a folder for mods, such as plugins in the mod folder, if it is not there. It also makes the folders above it
# that are not there. On a new Mac, the Hell2Pomegranate folder is not there until the game starts with the loader
# once. It does not remove or change a file.
sub make_mod_folder {
    my ($path) = @_;
    return if -d $path;
    my $parent = File::Basename::dirname($path);
    make_mod_folder($parent) if $parent ne $path && !-e $parent && !-l $parent;
    if (!mkdir $path, 0755) {
        die phrase('shared.cannot_make_path_error', path => $path, error => $!) . "\n" unless $!{EEXIST};
        die phrase('make_parents.cannot_make_path_it_is_not_a', path => $path) . "\n" unless -d $path;
    }
}

sub read_package_manifest {
    my ($json) = @_;
    $json =~ s/^\xEF\xBB\xBF//;
    my $manifest = eval { JSON::PP->new->utf8->relaxed->decode($json) };
    my $needs    = ref $manifest eq 'HASH' ? $manifest->{dependencies} : undef;
    die phrase('read_package_manifest.the_package_does_not_have_a_correct') . "\n"
        unless ref $needs eq 'ARRAY' && !grep({ !is_text($_) } @$needs, @$manifest{qw(name version_number)});
    return { map { $_ => $manifest->{$_} } qw(name version_number dependencies) };
}

# Works out where each file goes, using r2modman's rules. A folder named plugins, plugins_data or config, in any
# capitals and at any depth, says where the rest of the path goes. Folders above it are left out. Everything else
# goes in plugins with its whole path. A file at the top of the zip is replaced by one that ends up in the same
# place, such as plugins/manifest.json. Any other files that end up in the same place are an error.
sub place_files {
    my ($entries) = @_;
    my (%files, %top, %exact, %folders);
    for my $entry (grep { !$_->{folder} } @$entries) {
        my @parts = split m{/}, $entry->{name};
        my ($at)  = grep { $parts[$_] =~ /\A(?:plugins|plugins_data|config)\z/i } 0 .. $#parts - 1;
        my $name  = defined $at ? join('/', lc $parts[$at], @parts[$at + 1 .. $#parts]) : "plugins/$entry->{name}";
        my $is_top = @parts == 1;
        if ($files{$name}) {
            die phrase('place_files.two_files_in_the_package_use_the', name => display_name($name)) . "\n" if $top{$name} == $is_top;
            next if $is_top;
        }
        ($files{$name}, $top{$name}) = ($entry, $is_top);
    }
    # macOS can treat names with different capitals or accents as the same one, so check every part of each path.
    for my $name (sort keys %files) {
        my @parts = split m{/}, $name;
        for my $last (0 .. $#parts) {
            my $path = join '/', @parts[0 .. $last];
            my $key  = name_key($path);
            die phrase('place_files.names_in_the_package_are_too_similar', name => display_name($path)) . "\n" if exists $exact{$key} && $exact{$key} ne $path;
            $exact{$key} = $path;
            my $is_folder = $last < $#parts ? 1 : 0;
            die phrase('place_files.a_file_and_a_folder_in_the', name => display_name($path)) . "\n"
                if exists $folders{$path} && $folders{$path} != $is_folder;
            $folders{$path} = $is_folder;
        }
    }
    die phrase('place_files.the_package_does_not_have_any_mod') . "\n" unless %files;
    return \%files;
}

# The same for any names that macOS could treat as the same one.
sub name_key {
    my ($name) = @_;
    my $text = display_name($name);
    $text = Unicode::Normalize::NFD(CORE::fc(Unicode::Normalize::NFD($text)));
    utf8::encode($text);
    return $text;
}

# Opens a zip and checks its list of files against each file's own header. Returns its handle, its files, and their
# total unpacked size. It doesn't read the files' data.
sub open_zip {
    my ($path, $size) = @_;
    my $bad = sub { die phrase('open_zip.the_package_is_damaged_or_not_safe', value => $_[0]) . "\n" };
    sysopen my $file, $path, Fcntl::O_RDONLY() | Fcntl::O_NOFOLLOW() | Fcntl::O_NONBLOCK() or die phrase('open_zip.cannot_open_the_package_error', error => $!) . "\n";
    binmode $file;
    $bad->(phrase('open_zip.it_is_not_a_file')) unless -f $file;
    my $length = -s _;
    $bad->(phrase('open_zip.its_size_is_not_correct')) unless defined $size && $size =~ /\A[0-9]+\z/ && $length == $size;

    # The end record is last, except for a comment. Only accept one that ends exactly at the end of the file.
    $bad->(phrase('open_zip.it_is_too_small')) if $length < 22;
    my $tail_size = $length < 65_557 ? $length : 65_557;
    my $tail      = read_at($file, $length - $tail_size, $tail_size);
    my @ends;
    for (my $at = 0; ($at = index $tail, "PK\5\6", $at) >= 0; $at++) {
        push @ends, $at if $at + 22 <= $tail_size && $at + 22 + unpack('v', substr $tail, $at + 20, 2) == $tail_size;
    }
    $bad->(phrase('open_zip.its_end_is_not_clear')) unless @ends == 1;
    my $end = $length - $tail_size + $ends[0];
    my (undef, $disk, $first_disk, $here, $count, $list_size, $list_at) = unpack 'a4 v4 V2', substr $tail, $ends[0], 20;
    my $list_end = $end;
    if ($here == 0xFFFF || $count == 0xFFFF || $list_size == 0xFFFFFFFF || $list_at == 0xFFFFFFFF) {
        # Zip64, for very large packages
        $bad->(phrase('open_zip.its_end_is_not_clear')) if $end < 76;
        my ($mark, $zip64_disk, $zip64_at, $disks) = unpack 'a4 V Q< V', read_at($file, $end - 20, 20);
        $bad->(phrase('open_zip.its_end_is_not_clear')) unless $mark eq "PK\6\7" && !$zip64_disk && $disks == 1 && $zip64_at == $end - 76;
        my ($record, $record_size);
        ($record, $record_size, undef, undef, $disk, $first_disk, $here, $count, $list_size, $list_at)
            = unpack 'a4 Q< v2 V2 Q<4', read_at($file, $zip64_at, 56);
        $bad->(phrase('open_zip.its_end_is_not_clear')) unless $record eq "PK\6\6" && $record_size == 44;
        $list_end = $zip64_at;
    }
    $bad->(phrase('open_zip.it_uses_more_than_one_disk')) if $disk || $first_disk || $here != $count;
    $bad->(phrase('open_zip.it_has_too_many_files')) if $count > $ZIP_LIMITS{files} || $list_size > $ZIP_LIMITS{list};
    $bad->(phrase('open_zip.its_list_of_files_is_not_correct')) if !$count || $list_at + $list_size != $list_end;

    my $list = read_at($file, $list_at, $list_size);
    my ($at, $total, @entries, %seen) = (0, 0);
    for (1 .. $count) {
        $bad->(phrase('open_zip.its_list_of_files_is_not_complete')) if $at + 46 > $list_size;
        my ($mark, $made, undef, $flags, $method, undef, undef, $crc, $packed, $unpacked, $name_size, $extra_size, $comment_size, $start_disk, undef, $attributes, $offset)
            = unpack 'a4 v6 V3 v5 V2', substr $list, $at, 46;
        my $next = $at + 46 + $name_size + $extra_size + $comment_size;
        $bad->(phrase('open_zip.its_list_of_files_is_not_complete')) if $mark ne "PK\1\2" || $next > $list_size;
        my $name  = substr $list, $at + 46, $name_size;
        my $extra = read_extra(substr($list, $at + 46 + $name_size, $extra_size), $name) or $bad->(phrase('open_zip.a_file_has_data_that_is_not'));
        $at = $next;
        my $shown = clean(display_name($name));

        # Very large values are in the extra data instead, in this order.
        my @large = defined $extra->{1} ? unpack('Q<*', substr $extra->{1}, 0, 8 * int(length($extra->{1}) / 8)) : ();
        for my $value ($unpacked, $packed, $offset) {
            next unless $value == 0xFFFFFFFF;
            $bad->(phrase('open_zip.the_size_of_shown_is_not_clear', shown => $shown)) unless @large;
            $value = shift @large;
        }
        $bad->(phrase('open_zip.it_uses_more_than_one_disk')) if $start_disk;
        $bad->(phrase('open_zip.shown_is_encrypted', shown => $shown)) if $flags & 0x2041;    # normal, strong and hidden headers
        $bad->(phrase('open_zip.the_app_cannot_read_shown', shown => $shown)) unless $method == 0 || $method == 8;
        $bad->(phrase('open_zip.the_size_of_shown_is_not_correct', shown => $shown)) if $method == 0 && $packed != $unpacked;

        my $problem = name_problem($name);
        $bad->("$shown: $problem") if $problem;
        $bad->(phrase('open_zip.shown_is_there_more_than_one_time', shown => $shown)) if $seen{$name}++;
        # Links and other special files are only allowed to be normal files or folders. Some programs leave this empty.
        my $type      = ($attributes >> 16) & 0170000;
        my $is_folder = $name =~ m{/\z} ? 1 : 0;
        $bad->(phrase('open_zip.shown_is_a_link_or_a_special', shown => $shown)) unless $type == 0 || $type == ($is_folder ? 0040000 : 0100000);
        $bad->(phrase('open_zip.shown_is_not_clearly_a_file_or', shown => $shown)) if !$is_folder && $attributes & 0x10;
        $bad->(phrase('open_zip.shown_is_a_folder_that_has_data', shown => $shown)) if $is_folder && $unpacked;

        $total += $unpacked;
        $bad->(phrase('open_zip.it_is_too_large_when_it_is')) if $unpacked > $ZIP_LIMITS{size} || $total > $ZIP_LIMITS{size};
        push @entries, { name => $name, folder => $is_folder, flags => $flags, method => $method, crc => $crc,
            packed => $packed, size => $unpacked, offset => $offset };
    }
    $bad->(phrase('open_zip.its_list_of_files_is_not_correct')) if $at != $list_size;
    $bad->(phrase('open_zip.it_is_too_large_when_it_is')) if $total > $ZIP_LIMITS{always} && $total > $length * $ZIP_LIMITS{times};

    # Each file's own header has to match the list, and no two files can use the same data.
    my $used = 0;
    for my $entry (sort { $a->{offset} <=> $b->{offset} } @entries) {
        my $shown = clean(display_name($entry->{name}));
        $bad->(phrase('open_zip.the_data_of_shown_is_not_in', shown => $shown)) if $entry->{offset} < $used || $entry->{offset} + 30 > $list_at;
        my ($mark, undef, $flags, $method, undef, undef, $crc, $packed, $unpacked, $name_size, $extra_size)
            = unpack 'a4 v5 V3 v2', read_at($file, $entry->{offset}, 30);
        $bad->(phrase('open_zip.the_header_of_shown_is_not_correct', shown => $shown)) if $mark ne "PK\3\4" || $entry->{offset} + 30 + $name_size + $extra_size > $list_at;
        my $rest  = read_at($file, $entry->{offset} + 30, $name_size + $extra_size);
        my $name  = substr $rest, 0, $name_size;
        my $extra = read_extra(substr($rest, $name_size), $name);
        $bad->(phrase('open_zip.the_header_of_shown_does_not_match', shown => $shown)) unless $extra && $name eq $entry->{name} && $method == $entry->{method}
            && $flags == $entry->{flags};
        my @large = defined $extra->{1} ? unpack('Q<*', substr $extra->{1}, 0, 8 * int(length($extra->{1}) / 8)) : ();
        for my $value ($unpacked, $packed) {
            $value = shift @large if $value == 0xFFFFFFFF && @large;
        }
        # If this flag is on, the sizes can come after the data instead. The list still has them.
        my $later = $flags & 8;
        for my $pair ([$crc, $entry->{crc}], [$packed, $entry->{packed}], [$unpacked, $entry->{size}]) {
            $bad->(phrase('open_zip.the_header_of_shown_does_not_match', shown => $shown)) unless $pair->[0] == $pair->[1] || ($later && $pair->[0] == 0);
        }
        $entry->{data} = $entry->{offset} + 30 + $name_size + $extra_size;
        $used = $entry->{data} + $entry->{packed};
        $bad->(phrase('open_zip.the_data_of_shown_is_not_in', shown => $shown)) if $used > $list_at;
    }
    return { file => $file, entries => \@entries, size => $total };
}

# Reads a zip entry's extra data as ID => data, or returns undef if it's damaged or gives the file a different name.
sub read_extra {
    my ($extra, $name) = @_;
    my %found;
    my $at = 0;
    while ($at < length $extra) {
        return if $at + 4 > length $extra;
        my ($id, $size) = unpack 'v2', substr $extra, $at, 4;
        return if $at + 4 + $size > length $extra || exists $found{$id};
        $found{$id} = substr $extra, $at + 4, $size;
        $at += 4 + $size;
    }
    return if exists $found{0x7075} && (length $found{0x7075} < 5 || substr($found{0x7075}, 5) ne $name);
    return \%found;
}

# Why a name in a package isn't safe, or undef if it is.
sub name_problem {
    my ($name) = @_;
    my $text = $name;
    return phrase('name_problem.the_name_is_not_correct_utf_8') unless utf8::decode($text);
    return phrase('name_problem.the_name_has_characters_that_are_not') if $text =~ /(?![\x{200C}\x{200D}])[\p{Cc}\p{Cf}\p{Cs}\p{Zl}\p{Zp}\\:]/;    # some emoji need those two
    return phrase('name_problem.the_path_is_not_safe') if $name eq '' || $name =~ m{\A/};
    return phrase('name_problem.the_path_is_too_long') if length $name > $ZIP_LIMITS{path};
    (my $path = $name) =~ s{/\z}{};
    for my $part (split m{/}, $path, -1) {
        return phrase('name_problem.the_path_is_not_safe') if $part eq '' || $part eq '.' || $part eq '..';
        return phrase('name_problem.the_name_is_too_long') if length $part > $ZIP_LIMITS{name};
    }
    return;
}

# Reads one file's data, and checks its size and checksum. $sink gets each part as it's read, so don't use any of
# it until this returns.
sub read_entry {
    my ($zip, $entry, $sink) = @_;
    my $bad = sub { die phrase('read_entry.the_package_is_damaged_name_is_not', name => clean(display_name($entry->{name}))) . "\n" };
    my ($at, $left, $size, $crc) = (@$entry{qw(data packed)}, 0, 0);
    my $take = sub {
        my ($part) = @_;
        $size += length $part;
        $bad->() if $size > $entry->{size};
        $crc = Compress::Raw::Zlib::crc32($part, $crc);
        $sink->($part) if length $part;
    };
    my ($inflate, $ended);
    if ($entry->{method} == 8) {
        $inflate = Compress::Raw::Zlib::Inflate->new(-WindowBits => -Compress::Raw::Zlib::MAX_WBITS(),
            -Bufsize => 256 * 1024, -LimitOutput => 1, -ConsumeInput => 1) or die phrase('read_entry.the_app_cannot_unpack_the_package') . "\n";
    }
    while ($left) {
        my $want = $left < 256 * 1024 ? $left : 256 * 1024;
        my $data = read_at($zip->{file}, $at, $want);
        $at += $want;
        $left -= $want;
        if (!$inflate) {
            $take->($data);
            next;
        }
        # A small part can unpack to a lot, so this takes a limited amount at a time.
        while (1) {
            $bad->() if $ended;
            my $before = length $data;
            my $status = $inflate->inflate($data, my $part);
            $part = '' unless defined $part;
            $take->($part);
            if ($status == Compress::Raw::Zlib::Z_STREAM_END()) {
                $ended = 1;
                $bad->() if length $data || $left;
                last;
            }
            $bad->() unless $status == Compress::Raw::Zlib::Z_OK() || $status == Compress::Raw::Zlib::Z_BUF_ERROR();
            # It's used this data once it makes nothing more from it.
            last if !length $data && !length $part;
            $bad->() if !length $part && length $data == $before;
        }
    }
    $bad->() if ($inflate && !$ended) || $size != $entry->{size} || $crc != $entry->{crc};
    return 1;
}

sub read_at {
    my ($file, $at, $size) = @_;
    my $data = '';
    sysseek $file, $at, Fcntl::SEEK_SET() or die phrase('read_at.cannot_read_the_package_error', error => $!) . "\n";
    while (length $data < $size) {
        my $count = sysread $file, $data, $size - length $data, length $data;
        next if !defined $count && $!{EINTR};
        die phrase('read_at.cannot_read_the_package_error', error => $!) . "\n" unless defined $count;
        die phrase('read_at.the_package_is_damaged_it_is_not') . "\n" if !$count;
    }
    return $data;
}

