# ---- Windows and review checks on mod files (CHECK-01, CHECK-02): no terminal code here ----

# How much of one file to read for content checks. Larger files are "could not check".

# Returns { offset } when bytes contain a valid Windows PE (MZ + e_lfanew + PE\0\0). Extension is ignored.
sub find_windows_pe {
    my ($bytes) = @_;
    return unless defined $bytes && length($bytes) >= 0x40;
    return unless substr($bytes, 0, 2) eq 'MZ';
    my $pe_off = unpack('V', substr($bytes, 0x3c, 4));
    return if $pe_off < 0x40;
    return if $pe_off > length($bytes) - 4;
    return unless substr($bytes, $pe_off, 4) eq "PE\0\0";
    return { offset => $pe_off };
}

# Finds the use of rom.memory in Lua text. Returns undef when there is none, else a sorted list of the function
# names it can find (it can be empty). Finds rom.memory.x, rom["memory"], and a name that gets rom.memory, for
# example "local mem = rom.memory" and then mem.x or mem:x. Text only: a use built while the mod runs is missed.
sub rom_memory_functions {
    my ($text) = @_;
    my $module = qr/\brom\s*(?:\.\s*memory\b|\[\s*(['"])memory\g{-1}\s*\])/;
    return unless $text =~ $module;
    my %names;
    while ($text =~ /$module\s*(?:\.\s*([A-Za-z_]\w*)|\[\s*(['"])([A-Za-z_]\w*)\g{-2}\s*\])/g) {
        $names{ defined $2 ? $2 : $4 } = 1;
    }
    my %aliases;
    while ($text =~ /([A-Za-z_][\w.]*)\s*=\s*$module(?!\s*[.\[])/g) {
        $aliases{$1} = 1;
    }
    for my $alias (keys %aliases) {
        my $quoted = quotemeta $alias;
        while ($text =~ /(?<![\w.])$quoted\s*[.:]\s*([A-Za-z_]\w*)/g) {
            $names{$1} = 1;
        }
    }
    return [sort keys %names];
}

# Checks one file's bytes. Returns { does_not_work => [], needs_review => [], file => name }.
sub examine_mod_bytes {
    my ($bytes, $name) = @_;
    $name //= '';
    my @bad;
    my @review;
    my $base = $name;
    $base =~ s{\A.*/}{};

    if (my $pe = find_windows_pe($bytes)) {
        push @bad, {
            check => 'windows_native',
            reason => phrase('examine_mod_bytes.found_a_windows_program_or_library_in', base => $base),
            file => $name,
        };
    }
    elsif ($base =~ /\.(?:exe|dll|asi|sys)\z/i) {
        push @review, {
            check => 'windows_extension',
            reason => phrase('examine_mod_bytes.file_base_has_a_windows_extension_without', base => $base),
            file => $name,
        };
    }

    if (defined $bytes && length($bytes) >= 4 && substr($bytes, 0, 4) eq "\x1bLua") {
        push @review, {
            check => 'lua_bytecode',
            reason => phrase('examine_mod_bytes.file_base_looks_like_lua_bytecode', base => $base),
            file => $name,
        };
    }

    if (defined $bytes && ($name =~ /\.lua\z/i || $bytes =~ /\A[\x09\x0a\x0d\x20-\x7e]*\z/)) {
        my $text = $bytes;
        # Text-only heuristics. Hidden or built-at-runtime uses can be missed.
        if ($text =~ /\bos\.execute\s*\(|\bio\.popen\s*\(|\bpackage\.loadlib\s*\(/) {
            push @review, {
                check => 'program_start',
                reason => phrase('examine_mod_bytes.file_base_can_start_a_program_or', base => $base),
                file => $name,
            };
        }
        if ($text =~ /\brequire\s*\(\s*['"][^'"]+\.(?:dll|so|dylib)['"]/i
            || $text =~ /\bpackage\.loadlib\s*\(/) {
            push @review, {
                check => 'native_module',
                reason => phrase('examine_mod_bytes.file_base_may_load_a_native_module', base => $base),
                file => $name,
            };
        }
    }

    # rom.memory alone is not a problem: a mod can handle a pattern that is not found. But the patterns, offsets,
    # and calls need a person to examine them (#160).
    if (defined $bytes && $name =~ /\.lua\z/i) {
        my $names = rom_memory_functions($bytes);
        if ($names) {
            push @review, {
                check => 'rom_memory',
                reason => @$names
                    ? phrase('examine_mod_bytes.file_base_uses_rom_memory_functions', base => $base, names => join(', ', @$names))
                    : phrase('examine_mod_bytes.file_base_uses_rom_memory', base => $base),
                file => $name,
            };
        }
    }

    return {
        file => $name,
        does_not_work => \@bad,
        needs_review => \@review,
    };
}

