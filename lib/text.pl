# ---- Language text ----
# English is required. A release has the English text inside this script: the build replaces the line
# below. A checkout reads localization.en.json from the folder of the script. Another language is a file
# named localization.<code>.json in the languages folder of the data folder. It replaces only the keys that
# it has, and only if it keeps every {value} of the English text. A bad other file does not stop the app.
# These messages are plain English on purpose: they show when the language text itself cannot be read.
our $EMBEDDED_ENGLISH = undef;
our $PHRASES_LOADED = 0;
our (%PHRASE_EN, %PHRASE_NOW, @PHRASE_SKIPPED);

sub app_script_path {
    for my $key (keys %INC) {
        next unless $key =~ m{(?:^|/)h2macmods\z};
        return $INC{$key} if defined $INC{$key} && $INC{$key} ne '';
    }
    return running_app_path();
}

# The test override applies to both the English file and the other languages.
sub phrase_folder {
    my ($other) = @_;
    return $ENV{H2_LANGUAGE_DIR} if defined $ENV{H2_LANGUAGE_DIR} && $ENV{H2_LANGUAGE_DIR} ne '';
    return "$DATA_ROOT/languages" if $other;
    return File::Basename::dirname(app_script_path());
}

# The first macOS language, or en when the setting cannot be read.
sub system_language {
    return $ENV{H2_LANGUAGE} if exists $ENV{H2_LANGUAGE};
    my $bin = $COMMANDS{defaults} or return 'en';
    return 'en' if !-x $bin || -l $bin;
    open my $pipe, '-|', $bin, 'read', '-g', 'AppleLanguages' or return 'en';
    local $/;
    my $out = <$pipe> // '';
    close $pipe;
    return 'en' if $?;
    my ($first) = $out =~ /"([^"]+)"/;
    return defined $first ? $first : 'en';
}

sub language_code {
    my ($raw) = @_;
    $raw = system_language() if !defined $raw;
    $raw = lc $raw;
    $raw =~ s/[_-].*//;
    return $raw =~ /\A[a-z]{2}\z/ ? $raw : 'en';
}

# Checks the bytes of a language file. A required file stops the app. Any other file is skipped.
sub parse_phrases {
    my ($bytes, $required) = @_;
    my $stop = sub { die "$_[0]\n" if $required; return };
    return $stop->('The English language text is empty.') if !defined $bytes || !length $bytes;
    return $stop->('The English language text is too large.') if length $bytes > 1_000_000;
    my $data = eval { JSON::PP->new->utf8->decode($bytes) };
    my %flat;
    return $stop->('The English language text is damaged.') if !$data || ref $data ne 'HASH' || !flatten_phrases($data, '', \%flat) || !%flat;
    return \%flat;
}

# The file has groups inside groups. The app names a text by its path, with dots between the group names.
# A text is a string. A count text is a group that has only the strings "one" and "other".
# This puts every text in %$flat under its path. It returns 0 for a name or a value that is not correct.
sub flatten_phrases {
    my ($node, $path, $flat) = @_;
    for my $name (keys %$node) {
        return 0 if $name !~ /\A[a-z0-9_]+\z/;
        my $value = $node->{$name};
        my $key = length $path ? "$path.$name" : $name;
        if (!defined $value || JSON::PP::is_bool($value)) { return 0 }
        elsif (!ref $value) { $flat->{$key} = $value }
        elsif (ref $value ne 'HASH') { return 0 }
        elsif (join(',', sort keys %$value) eq 'one,other' && !ref $value->{one} && !ref $value->{other}
            && defined $value->{one} && defined $value->{other}) { $flat->{$key} = $value }
        else { return 0 if !flatten_phrases($value, $key, $flat) }
    }
    return 1;
}

sub read_phrase_file {
    my ($path, $required) = @_;
    my $stop = sub { die "$_[0]\n" if $required; return };
    my @st = lstat $path;
    return $stop->('The English language file is missing.') if !@st;
    return $stop->('The English language file is a link. The app did not read it.') if -l _;
    return $stop->('The English language file is not a file.') if !-f _;
    return $stop->('The English language file is empty.') if $st[7] == 0;
    return $stop->('The English language file is too large.') if $st[7] > 1_000_000;
    open my $fh, '<:raw', $path or return $stop->('The app cannot read the English language file.');
    local $/;
    my $bytes = <$fh>;
    close $fh;
    return parse_phrases($bytes, $required);
}

# The {name} values in a text.
sub phrase_values {
    my ($text) = @_;
    return map { $_ => 1 } $text =~ /\{([A-Za-z0-9_]+)\}/g;
}

# Another language may use a key only if it keeps the shape of the English text and every value in it.
# A translation that drops a path or a name, or asks for a value that the app does not give, is skipped.
sub usable_phrase {
    my ($english, $other) = @_;
    return 0 if ref $english ne ref $other;
    my @pairs = ref $english eq 'HASH' ? map { [ $english->{$_}, $other->{$_} ] } qw(one other) : ([ $english, $other ]);
    my %allowed = map { phrase_values($_->[0]) } @pairs;
    for my $pair (@pairs) {
        my %have = phrase_values($pair->[1]);
        return 0 if grep { !$have{$_} } keys %{ { phrase_values($pair->[0]) } };
        return 0 if grep { !$allowed{$_} } keys %have;
    }
    return 1;
}

sub load_phrases {
    my ($force) = @_;
    return if $PHRASES_LOADED && !$force;
    my $english = defined $EMBEDDED_ENGLISH ? parse_phrases($EMBEDDED_ENGLISH, 1)
        : read_phrase_file(phrase_folder() . '/localization.en.json', 1);
    my $code = language_code();
    my $other = $code eq 'en' ? undef : read_phrase_file(phrase_folder(1) . "/localization.$code.json", 0);
    my %now = %$english;
    @PHRASE_SKIPPED = ();
    for my $key (sort keys %{ $other || {} }) {
        if (exists $english->{$key} && usable_phrase($english->{$key}, $other->{$key})) { $now{$key} = $other->{$key} }
        else { push @PHRASE_SKIPPED, $key }
    }
    %PHRASE_EN = %$english;
    %PHRASE_NOW = %now;
    $PHRASES_LOADED = 1;
}

# One piece of app text. A count uses "one" or "other". {name} takes a value.
sub phrase {
    my ($key, %value) = @_;
    load_phrases() unless $PHRASES_LOADED;
    my $entry = exists $PHRASE_NOW{$key} ? $PHRASE_NOW{$key} : $PHRASE_EN{$key};
    die "The English language text has no text for $key.\n" if !defined $entry;
    if (ref $entry eq 'HASH') {
        die "The language text for $key needs a count.\n" if !exists $value{count};
        $entry = ($value{count} // 0) == 1 ? $entry->{one} : $entry->{other};
    }
    return fill_phrase($entry, %value);
}

# Puts the {name} values into a text.
sub fill_phrase {
    my ($text, %value) = @_;
    $text =~ s/\{([A-Za-z0-9_]+)\}/
        exists $value{$1} ? $value{$1} : die "The text has no value for {$1}.\n"
    /ge;
    return $text;
}

sub count_mods { return phrase('mods.count', count => $_[0]) }

