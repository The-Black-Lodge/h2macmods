# ---- Mod config files: no terminal code here ----

# Hell2Pomegranate keeps the settings of each mod in config/Namespace-Name.cfg. It writes the file in this form, and
# reads it again each time the game starts (h2macos src/borrowed/rom/toml_v2/config_file.hpp, reload and save):
#   [section]
#   ## description
#   # Setting type: Boolean
#   # Default value: true
#   Key = value
# The loader trims each line. A line that starts with # is a comment. The key and the value are on the two sides of
# the first =. A value that the loader cannot read becomes false or 0, not the default, so the app checks each value.

my $MAX_MOD_CONFIG = 1024 * 1024;

sub mod_config_path {
    my ($root, $mod) = @_;
    die phrase('mod_config.this_mod_name_cannot_have_a_settings', mod => clean($mod)) . "\n"
        unless defined $mod && $mod =~ m{\A[^/\0-\x1f.][^/\0-\x1f]*\z};
    return "$root/config/$mod.cfg";
}

# Returns undef if the mod has no config file. Otherwise returns { bytes, lines, settings }. Dies if the file or its
# folder is a link, is not a file, is too large, or is not UTF-8 text. Each setting is a hash of:
#   line                        => its line number, from 0
#   section, key, value         => as the loader reads them
#   description, type, default  => from the comments above it, if there are comments
#   allowed                     => a list of the permitted values, if the comments give one
sub read_mod_config {
    my ($root, $mod) = @_;
    my $path = mod_config_path($root, $mod);
    my @folder = lstat "$root/config";
    return undef if !@folder && $!{ENOENT};
    die phrase('mod_config.the_settings_folder_is_a_link_or', path => "$root/config") . "\n" if !@folder || -l _ || !-d _;
    my $bytes = read_private_file($path);
    return undef unless defined $bytes;
    die phrase('mod_config.the_settings_file_is_too_large', path => $path) . "\n" if length $bytes > $MAX_MOD_CONFIG;
    my $text = $bytes;
    die phrase('mod_config.the_settings_file_is_not_utf_8', path => $path) . "\n" unless utf8::decode($text);
    my $config = parse_mod_config($text);
    $config->{bytes} = $bytes;
    return $config;
}

sub parse_mod_config {
    my ($text) = @_;
    # Each line keeps its line end, so the file can be put together again with no change.
    my @lines = split /(?<=\n)/, $text;
    my (@settings, %notes, @description);
    my $section = '';
    for my $at (0 .. $#lines) {
        my $line = $lines[$at];
        $line =~ s/\A\x{FEFF}// if $at == 0;
        $line =~ s/\A[ \t\r\n\f\x0b]+|[ \t\r\n\f\x0b]+\z//g;
        if ($line =~ /\A#/) {
            if    ($line =~ /\A##\s?(.*)\z/)                         { push @description, $1 }
            elsif ($line =~ /\A#\s*Setting type:\s*(.*?)\s*\z/)      { $notes{type} = $1 }
            elsif ($line =~ /\A#\s*Default value:\s?(.*?)\s*\z/)     { $notes{default} = $1 }
            elsif ($line =~ /\A#\s*Acceptable values:\s*(.*?)\s*\z/) { $notes{allowed} = [ split /\s*,\s*/, $1 ] }
            next;
        }
        if ($line =~ /\A\[(.*)\]\z/) {
            $section = $1;
            (%notes, @description) = ();
            next;
        }
        my ($key, $value) = split /=/, $line, 2;
        next unless defined $value;
        s/\A[ \t]+|[ \t]+\z//g for $key, $value;
        if (length $key) {
            push @settings, {
                line => $at, section => $section, key => $key, value => $value, %notes,
                (@description ? (description => join("\n", @description)) : ()),
            };
        }
        (%notes, @description) = ();
    }
    return { lines => \@lines, settings => \@settings };
}

# The ranges of the whole-number types that the loader can write in "# Setting type:". A space in the type name is
# an underscore here.
my %CONFIG_WHOLE_NUMBERS;
{
    my @signed   = ('-9223372036854775808', '9223372036854775807');
    my @unsigned = (0, '18446744073709551615');
    %CONFIG_WHOLE_NUMBERS = (
        signed_char => [-128, 127],       unsigned_char  => [0, 255],
        short       => [-32768, 32767],   unsigned_short => [0, 65535],
        int         => [-2147483648, 2147483647], unsigned_int => [0, 4294967295],
        long        => [@signed], unsigned_long => [@unsigned], long_long => [@signed], unsigned_long_long => [@unsigned],
    );
}

# Compares two whole numbers given as text, so that 64-bit values stay exact.
sub compare_whole_numbers {
    my ($x, $y) = @_;
    my ($a_minus, $a_digits) = $x =~ /\A(-?)0*(\d+?)\z/;
    my ($b_minus, $b_digits) = $y =~ /\A(-?)0*(\d+?)\z/;
    $a_minus = '' if $a_digits eq '0';
    $b_minus = '' if $b_digits eq '0';
    return $a_minus ? -1 : 1 if $a_minus ne $b_minus;
    my $order = (length($a_digits) <=> length($b_digits)) || ($a_digits cmp $b_digits);
    return $a_minus ? -$order : $order;
}

# Returns the reason that the loader cannot read this value for the setting, or undef if it can.
sub mod_config_value_problem {
    my ($setting, $value) = @_;
    return phrase('mod_config.a_value_cannot_have_line_breaks') if $value =~ /[\r\n]/;
    return phrase('mod_config.a_value_cannot_start_or_end_with') if $value =~ /\A[ \t]|[ \t]\z/;
    if (my $allowed = $setting->{allowed}) {
        return phrase('mod_config.the_value_must_be_one_of_these', values => join(', ', @$allowed))
            unless grep { $_ eq $value } @$allowed;
        return undef;
    }
    my $type = $setting->{type} // '';
    if ($type eq 'Boolean') {
        return $value =~ /\A(?:true|false)\z/ ? undef : phrase('mod_config.the_value_must_be_true_or_false');
    }
    if (my $range = $CONFIG_WHOLE_NUMBERS{ $type =~ tr/ /_/r }) {
        my ($low, $high) = @$range;
        return phrase('mod_config.the_value_must_be_a_whole_number', low => $low, high => $high)
            unless $value =~ /\A-?\d+\z/ && compare_whole_numbers($value, $low) >= 0 && compare_whole_numbers($value, $high) <= 0;
        return undef;
    }
    if ($type eq 'double' || $type eq 'float') {
        return $value =~ /\A[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?\z/ ? undef
            : phrase('mod_config.the_value_must_be_a_number_for');
    }
    return undef;
}

# Returns the text of the file with a new value for the setting. Only the part after the = changes.
sub set_mod_config_value {
    my ($config, $setting, $value) = @_;
    my @lines = @{ $config->{lines} };
    my ($start, $end) = $lines[ $setting->{line} ] =~ /\A([^=]*=[ \t]*).*?([ \t]*\r?\n?)\z/s
        or die phrase('mod_config.the_settings_file_changed_after_the') . "\n";
    $lines[ $setting->{line} ] = $start . $value . $end;
    return join '', @lines;
}

# Saves a new value for one setting. It stops if the game is open, or if the file changed after the app read it.
# The new file replaces the old one in one step, with the same permissions.
sub save_mod_config_value {
    my ($root, $mod, $config, $setting, $value) = @_;
    die phrase('mod_config.close_hades_ii_before_you_change_settings') . "\n" if game_running();
    my $problem = mod_config_value_problem($setting, $value);
    die "$problem\n" if defined $problem;
    my $now = read_mod_config($root, $mod);
    die phrase('mod_config.the_settings_file_changed_after_the') . "\n" unless $now && $now->{bytes} eq $config->{bytes};
    my $path = mod_config_path($root, $mod);
    my @info = lstat $path or die phrase('shared.cannot_save_path_error', path => $path, error => $!) . "\n";
    my $text = set_mod_config_value($config, $setting, $value);
    utf8::encode($text);
    replace_private_file($path, $text, $info[2] & 0666);
    return 1;
}

