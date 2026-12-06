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

    return {
        file => $name,
        does_not_work => \@bad,
        needs_review => \@review,
    };
}

