# ---- Mod profiles: no terminal code here ----

# A profile is a set of mods, their enabled and disabled states, and their config files. Hell2Pomegranate reads
# only one mod folder, so the profile in use is the one whose files are in the mod folder. Each other profile keeps
# its own copy of its files in the profile store, which is on the same disk as the mod folder:
#   <store>/<id>/plugins, plugins_data, config, disabled => the same folders as in the mod folder
#   <store>/<id>/records.json                            => that profile's mod records (see Mod records)
#
# records.json is also the mark of a profile that is not in use. The profile in use has no records.json in the
# store, because its records are the "mods" record. A switch moves the folders and records.json in one change
# (see run_change), so the files themselves always show which profile is in use, also after an interruption.
#
# The "profiles" record has the names and settings, and the order to show them in:
#   order    => the profile IDs
#   profiles => ID => { name }. An older record can also have dev_mode, which is not used.
#   next     => the next ID to try
# A removed profile's folder is kept in the store as removed-<id>-<time>. The app never deletes it.

my $PROFILES_FORMAT      = 1;
my $PROFILE_RECORDS      = 'records.json';
my $PROFILE_RECORDS_KIND = 'profile-mods';
my @PROFILE_PARTS        = qw(plugins plugins_data config disabled);
my $MAX_PROFILE_NAME     = 32;

sub default_profiles {
    return { order => ['1'], profiles => { 1 => { name => 'default' } }, next => 2 };
}

# The folder for profiles that are not in use. It is on the same disk as the mod folder, so a switch only renames.
# Without $make, it only finds the location, and does not make any folder.
sub profiles_folder {
    my ($data_root, $mod_root, $make) = @_;
    private_folder($data_root) if $make;
    my $real = Cwd::realpath($mod_root);
    my $disk = defined $real ? (stat $real)[0] : undef;
    die phrase('staging_folder.cannot_open_the_mod_folder_mod_root', mod_root => $mod_root) . "\n" unless defined $disk;
    for my $path ("$data_root/profiles", File::Basename::dirname($real) . '/.h2macmods-profiles') {
        my $parent_disk = (stat File::Basename::dirname($path))[0];
        next unless defined $parent_disk && $parent_disk == $disk;
        if (!$make) {
            my @info = lstat $path;
            return $path if !@info || (-d _ && !-l _ && $info[0] == $disk);
            next;
        }
        private_folder($path);
        return $path if (stat $path)[0] == $disk;
    }
    die phrase('profiles_folder.cannot_keep_profiles_on_the_same_disk') . "\n";
}

# Returns the profiles record, or the default if there is none. It dies if the record cannot be used.
sub load_profiles {
    my ($data_root) = @_;
    my $loaded = load_record($data_root, 'profiles', $PROFILES_FORMAT);
    return default_profiles() if $loaded->{status} eq 'missing';
    die phrase('load_profiles.a_newer_version_of_h2macmods_saved_the') . "\n" if $loaded->{status} eq 'too_new';
    die $loaded->{error} if $loaded->{status} eq 'unreadable';
    my $data = $loaded->{data};
    die phrase('load_profiles.the_profiles_record_is_damaged') . "\n" unless valid_profiles($data);
    return $data;
}

sub valid_profiles {
    my ($data) = @_;
    return 0 unless ref $data eq 'HASH' && ref $data->{order} eq 'ARRAY' && ref $data->{profiles} eq 'HASH' && @{ $data->{order} };
    return 0 unless is_text($data->{next}) && $data->{next} =~ /\A[1-9][0-9]{0,8}\z/;
    my %seen;
    for my $id (@{ $data->{order} }) {
        return 0 unless is_text($id) && $id =~ /\A[1-9][0-9]{0,8}\z/ && !$seen{$id}++;
        my $profile = $data->{profiles}{$id};
        return 0 unless ref $profile eq 'HASH' && is_text($profile->{name}) && length $profile->{name};
    }
    return keys %{ $data->{profiles} } == @{ $data->{order} } ? 1 : 0;
}

sub save_profiles {
    my ($data_root, $data) = @_;
    die phrase('load_profiles.the_profiles_record_is_damaged') . "\n" unless valid_profiles($data);
    private_folder($data_root);
    save_record($data_root, 'profiles', $PROFILES_FORMAT, $data);
}

# Finds which profile is in use. Returns a hash of:
#   profiles => the profiles record
#   store    => the profile store folder
#   current  => the ID of the profile in use, or undef if that is not clear
#   problem  => why it is not clear, or undef
sub profile_status {
    my ($data_root, $mod_root) = @_;
    my $profiles = load_profiles($data_root);
    my $store    = profiles_folder($data_root, $mod_root);
    my @in_use;
    for my $id (@{ $profiles->{order} }) {
        my $mark = "$store/$id/$PROFILE_RECORDS";
        my @info = lstat $mark;
        die phrase('shared.cannot_check_path_error', path => $mark, error => $!) . "\n" if !@info && !$!{ENOENT} && !$!{ENOTDIR};
        push @in_use, $id if !@info;
    }
    my $problem = @in_use == 1 ? undef
        : @in_use ? phrase('profile_status.more_than_one_profile_seems_to_be')
        :           phrase('profile_status.no_profile_seems_to_be_in_use');
    return { profiles => $profiles, store => $store, current => @in_use == 1 ? $in_use[0] : undef, problem => $problem };
}

# The name of a profile, or of the profile in use.
sub profile_name {
    my ($status, $id) = @_;
    $id = $status->{current} unless defined $id;
    return defined $id && $status->{profiles}{profiles}{$id} ? $status->{profiles}{profiles}{$id}{name} : '';
}

# Checks a new name and returns it without spaces at the ends. Names are unique, with no difference for case.
sub check_profile_name {
    my ($profiles, $name, $except) = @_;
    $name = '' unless is_text($name);
    $name = Unicode::Normalize::NFC($name);
    $name =~ s/\A\s+|\s+\z//g;
    die phrase('check_profile_name.type_a_name_for_the_profile') . "\n" if !length $name;
    die phrase('check_profile_name.the_name_has_a_character_that_is') . "\n" if $name =~ /[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/;
    my @chars = $name =~ /\X/g;
    die phrase('check_profile_name.the_name_is_too_long_the_maximum', max => $MAX_PROFILE_NAME) . "\n" if @chars > $MAX_PROFILE_NAME;
    for my $id (@{ $profiles->{order} }) {
        next if defined $except && $id eq $except;
        die phrase('check_profile_name.a_profile_with_this_name_is_already') . "\n" if CORE::fc($profiles->{profiles}{$id}{name}) eq CORE::fc($name);
    }
    return $name;
}

# Profile records are in the same form as other records, so a damaged file is found.
sub profile_records_bytes {
    my ($records) = @_;
    my $record = { kind => $PROFILE_RECORDS_KIND, format => $MODS_FORMAT, reader => $MODS_FORMAT, data => $records };
    my $json = JSON::PP->new->utf8->canonical->pretty;
    $record = JSON::PP->new->utf8->decode($json->encode($record));
    $record->{sha256} = record_checksum($record);
    return $json->encode($record);
}

sub write_profile_records {
    my ($path, $records) = @_;
    replace_private_file($path, profile_records_bytes($records));
}

sub read_profile_records {
    my ($path) = @_;
    my $loaded = read_record($path, $PROFILE_RECORDS_KIND, $MODS_FORMAT);
    return $loaded->{data} if $loaded->{status} eq 'ok' && ref $loaded->{data} eq 'HASH' && !grep { ref ne 'HASH' } values %{ $loaded->{data} };
    die $loaded->{error} if $loaded->{status} eq 'unreadable';
    die phrase('read_profile_records.cannot_use_the_records_of_this_profile', path => $path) . "\n";
}

# Changes to the profiles record use the change lock, so two copies of the app cannot save over each other.
sub change_profiles {
    my ($data_root, $update) = @_;
    my $lock = lock_changes($data_root, 0);
    die phrase('shared.finish_or_undo_the_earlier_change_before') . "\n" if open_change($data_root);
    my $profiles = load_profiles($data_root);
    my $result = $update->($profiles);
    save_profiles($data_root, $profiles);
    return $result;
}

# Makes a new, empty profile that is not in use. Returns its ID.
sub create_profile {
    my ($data_root, $mod_root, $name) = @_;
    return change_profiles($data_root, sub {
        my ($profiles) = @_;
        $name = check_profile_name($profiles, $name);
        my $store = profiles_folder($data_root, $mod_root, 1);
        my $id = $profiles->{next};
        # A folder can be left from an earlier try that stopped. Never use it again.
        $id++ while exists $profiles->{profiles}{$id} || -e "$store/$id" || -l "$store/$id";
        mkdir "$store/$id", 0700 or die phrase('shared.cannot_make_path_error', path => "$store/$id", error => $!) . "\n";
        write_profile_records("$store/$id/$PROFILE_RECORDS", {});
        push @{ $profiles->{order} }, "$id";
        $profiles->{profiles}{$id} = { name => $name };
        $profiles->{next} = $id + 1;
        return "$id";
    });
}

sub rename_profile {
    my ($data_root, $id, $name) = @_;
    return change_profiles($data_root, sub {
        my ($profiles) = @_;
        my $profile = $profiles->{profiles}{$id} or die phrase('rename_profile.this_profile_is_not_there') . "\n";
        $profile->{name} = check_profile_name($profiles, $name, $id);
        return $profile->{name};
    });
}

# Dev mode is a Hell2Pomegranate setting: Enabled in the [Developer] section of config/Hell2Pomegranate-General.cfg.
# IncludePaths and ExcludePaths in the same section are the folders that dev mode searches and skips. The config
# folder belongs to the profile, so each profile has its own settings. If Enabled is not there, dev mode is off.
#
# Hell2Pomegranate 0.2.0 used [General] DevMode, AutoImportLocalModsFromPaths and AutoImportLocalModsExcludePaths. The
# app reads an old setting when its new setting is not there. When the app saves, it moves the old settings to the new
# ones, the same as the loader does at start (Hell2Pomegranate #139): a new setting that is there keeps its value.
#
# The comments are the same text that Hell2Pomegranate writes (Hell2Pomegranate src/seams/hell2pomegranate/dev_mode.cpp),
# so the file is the same before and after the game starts. Change both together. The settings are in the order that
# the loader writes them.
my $LOADER_CONFIG = 'Hell2Pomegranate-General';
my $DEV_SECTION   = 'Developer';
my $OLD_DEV_SECTION = 'General';
# Each setting: key, old key, default value, comment lines.
my @DEV_SETTINGS = (
    [ 'Enabled', 'DevMode', 'false',
      '## Set to true to load mods in development from your own folders.',
      '## The loader searches the folders in IncludePaths for mod projects.',
      '## A change to this setting starts when the game starts again.',
      '## h2macmods reads and changes this setting.',
      '# Setting type: Boolean', '# Default value: false' ],
    [ 'ExcludePaths', 'AutoImportLocalModsExcludePaths', '',
      '## The folders that the search skips, with their subfolders.',
      '## Use the same format as IncludePaths.',
      '## Example: ~/repos/old-mods',
      '# Setting type: string', '# Default value: ' ],
    [ 'IncludePaths', 'AutoImportLocalModsFromPaths', '',
      '## The folders to search for mod projects. A mod project is a folder with a thunderstore.toml file.',
      "## The search includes all subfolders. Separate the paths with ';'.",
      '## Each path must be absolute or start with ~ (your home folder). The loader skips other paths.',
      '## Example: ~/repos;~/mods',
      '# Setting type: string', '# Default value: ' ],
);
my %DEV_SETTING = map { $_->[0] => $_ } @DEV_SETTINGS;

# Returns 1 if dev mode is on, 0 if it is off, or undef if the file cannot be read.
sub dev_mode_status {
    my ($root) = @_;
    my $config = eval { read_mod_config($root, $LOADER_CONFIG) };
    return undef if $@;
    my $setting = $config && dev_setting($config, 'Enabled');
    return $setting && lc $setting->{value} eq 'true' ? 1 : 0;
}

# The setting for a key in [Developer], or else its old setting in [General], or undef.
sub dev_setting {
    my ($config, $key) = @_;
    return new_dev_setting($config, $key) // old_dev_setting($config, $key);
}

sub new_dev_setting {
    my ($config, $key) = @_;
    my ($setting) = grep { $_->{section} eq $DEV_SECTION && $_->{key} eq $key } @{ $config->{settings} };
    return $setting;
}

sub old_dev_setting {
    my ($config, $key) = @_;
    my $old = $DEV_SETTING{$key}[1];
    my ($setting) = grep { $_->{section} eq $OLD_DEV_SECTION && $_->{key} eq $old } @{ $config->{settings} };
    return $setting;
}

# The folders in IncludePaths or ExcludePaths, in their order. The loader splits the value at ';' and removes the
# spaces at the start and end of each path. It skips an empty path. Dies if the file cannot be read.
sub dev_folders {
    my ($root, $key) = @_;
    die phrase('developer.key_is_not_a_folder_list', key => $key) . "\n" unless $key =~ /\A(?:IncludePaths|ExcludePaths)\z/;
    my $config  = read_mod_config($root, $LOADER_CONFIG);
    my $setting = $config && dev_setting($config, $key);
    return () unless $setting;
    return grep { length } map { s/\A[ \t]+|[ \t]+\z//gr } split /;/, $setting->{value};
}

# Returns the reason that the loader cannot use this folder, or undef if it can. The loader uses a path that is
# absolute, or that is ~ or starts with ~/.
sub dev_folder_problem {
    my ($path) = @_;
    return phrase('developer.type_a_folder') unless length $path;
    return phrase('developer.a_folder_cannot_have_a_semicolon') if $path =~ /;/;
    return phrase('mod_config.a_value_cannot_have_line_breaks') if $path =~ /[\p{Cc}]/;
    return phrase('developer.a_folder_must_start_with') unless $path =~ m{\A(?:/|~/|~\z)};
    return undef;
}

# Saves a new list of folders in IncludePaths or ExcludePaths. Each folder must be one that the loader can use, and
# each folder can be in the list one time.
sub set_dev_folders {
    my ($root, $key, @folders) = @_;
    die phrase('developer.key_is_not_a_folder_list', key => $key) . "\n" unless $key =~ /\A(?:IncludePaths|ExcludePaths)\z/;
    my %seen;
    for my $folder (@folders) {
        my $problem = dev_folder_problem($folder);
        die "$problem\n" if defined $problem;
        die phrase('developer.the_folder_is_already_in_the_list', path => $folder) . "\n" if $seen{$folder}++;
    }
    save_dev_settings($root, { $key => join ';', @folders });
    return @folders;
}

# Turns dev mode on or off for the profile in use.
sub set_dev_mode {
    my ($root, $on) = @_;
    save_dev_settings($root, { Enabled => $on ? 'true' : 'false' });
    return $on ? 1 : 0;
}

# Saves new values for the dev mode settings in %$values. If the file or a setting is not there, it adds them, with
# their comments. It moves the old settings to [Developer]. Other text in the file does not change.
sub save_dev_settings {
    my ($root, $values) = @_;
    die phrase('mod_config.close_hades_ii_before_you_change_settings') . "\n" if game_running();
    for my $key (sort keys %$values) {
        my $problem = mod_config_value_problem({ type => 'string' }, $values->{$key});
        die "$problem\n" if defined $problem;
    }
    my $config = read_mod_config($root, $LOADER_CONFIG);
    my $text = dev_settings_text($config, $values);
    my $path = mod_config_path($root, $LOADER_CONFIG);
    my $mode = 0644;
    if ($config) {
        my @info = lstat $path or die phrase('shared.cannot_save_path_error', path => $path, error => $!) . "\n";
        $mode = $info[2] & 0666;
        my $now = read_mod_config($root, $LOADER_CONFIG);
        die phrase('mod_config.the_settings_file_changed_after_the') . "\n" unless $now && $now->{bytes} eq $config->{bytes};
    }
    else {
        die phrase('staging_folder.cannot_open_the_mod_folder_mod_root', mod_root => $root) . "\n" unless -d $root && !-l $root;
        if (!-e "$root/config" && !-l "$root/config") {
            mkdir "$root/config", 0755 or die phrase('shared.cannot_make_path_error', path => "$root/config", error => $!) . "\n";
        }
        die phrase('mod_config.the_settings_folder_is_a_link_or', path => "$root/config") . "\n" if -l "$root/config" || !-d "$root/config";
        die phrase('mod_config.the_settings_file_changed_after_the') . "\n" if -e $path || -l $path;
    }
    utf8::encode($text);
    replace_private_file($path, $text, $mode);
    return 1;
}

# ---- Local mod projects ----

# A path in IncludePaths or ExcludePaths as the loader uses it: ~ is the home folder, and the path must then be
# absolute. The loader compares paths without the file system, so this removes "." and "..", and repeated slashes,
# with no look at links. Returns undef for a path that the loader skips.
sub dev_path {
    my ($path) = @_;
    my $home = $ENV{HOME};
    if ($path =~ m{\A~(?:/|\z)}) {
        return undef unless defined $home && length $home;
        $path = $home . substr($path, 1);
    }
    return undef unless $path =~ m{\A/};
    my @parts;
    for my $part (split m{/+}, $path) {
        next if $part eq '' || $part eq '.';
        if ($part eq '..') { pop @parts } else { push @parts, $part }
    }
    return '/' . join '/', @parts;
}

# True if $path is one of the folders in @$folders, or is in one of them.
sub dev_path_in {
    my ($path, $folders) = @_;
    return scalar grep { $path eq $_ || index($path, $_ eq '/' ? '/' : "$_/") == 0 } @$folders;
}

# Reads the parts of a thunderstore.toml file that the app uses: namespace, name, and versionNumber in [package], and
# the mods in [package.dependencies]. It reads only a small part of TOML: table names, "key = value" lines with a
# string value, and comments. It skips the other lines, and the text of a string on more than one line.
# Returns { mod, version, needs => { 'Namespace-Name' => version } }, or undef if there is no namespace or no name.
sub read_package_toml {
    my ($text) = @_;
    my ($table, %package, %needs) = ('');
    my @lines = split /\r?\n/, $text;
    while (defined(my $line = shift @lines)) {
        if (my ($quote, $rest) = $line =~ /\A[^#"'=]*=\s*("""|''')(.*)\z/) {
            next if index($rest, $quote) >= 0;
            while (defined(my $more = shift @lines)) { last if index($more, $quote) >= 0 }
            next;
        }
        if ($line =~ /\A\s*\[\[.*\]\]\s*(?:#.*)?\z/) {
            $table = '[[]]';    # the app reads no array of tables
            next;
        }
        if (my ($name) = $line =~ /\A\s*\[([^\[\]]*)\]\s*(?:#.*)?\z/) {
            $table = join '.', map { s/\A\s+|\s+\z//gr =~ s/\A"(.*)"\z|\A'(.*)'\z/$1 \/\/ $2/er } split /\./, $name;
            next;
        }
        my ($key, $value) = $line =~ /\A\s*("[^"\\]*"|'[^']*'|[A-Za-z0-9_-]+)\s*=\s*(.*?)\s*\z/ or next;
        $key =~ s/\A(["'])(.*)\1\z/$2/;
        my $string = toml_string($value);
        next unless defined $string;
        if ($table eq 'package') {
            $package{$key} = $string if $key =~ /\A(?:namespace|name|versionNumber)\z/;
        }
        elsif ($table eq 'package.dependencies') {
            $needs{$key} = $string if $key =~ /\A[A-Za-z0-9_]+-[A-Za-z0-9_]+\z/;
        }
    }
    return undef unless length($package{namespace} // '') && length($package{name} // '');
    return { mod => "$package{namespace}-$package{name}", version => $package{versionNumber} // '', needs => \%needs };
}

# The text of a TOML string value on one line, with a comment after it or not. Returns undef for other values.
sub toml_string {
    my ($value) = @_;
    return $1 if $value =~ /\A'([^']*)'\s*(?:#.*)?\z/;
    my ($text) = $value =~ /\A"((?:[^"\\]|\\.)*)"\s*(?:#.*)?\z/ or return undef;
    my %escape = (b => "\b", t => "\t", n => "\n", f => "\f", r => "\r", '"' => '"', '\\' => '\\');
    $text =~ s/\\(?:u([0-9A-Fa-f]{4})|U([0-9A-Fa-f]{8})|(.))/defined $3 ? $escape{$3} \/\/ $3 : chr hex($1 \/\/ $2)/ge;
    return $text;
}

# Reads one thunderstore.toml file. It does not follow a link. Returns undef if the file cannot be read.
sub read_project_toml {
    my ($path) = @_;
    my @info = lstat $path or return undef;
    return undef unless -f _ && $info[7] <= 1024 * 1024;
    sysopen my $file, $path, Fcntl::O_RDONLY() | Fcntl::O_NOFOLLOW() | Fcntl::O_NONBLOCK() or return undef;
    binmode $file;
    my $bytes = do { local $/; <$file> } // return undef;
    close $file;
    return undef unless utf8::decode($bytes);
    return read_package_toml($bytes);
}

# Finds the local mod projects in the Include folders, with the rules of the loader (Hell2Pomegranate
# src/seams/hell2pomegranate/local_mods.cpp, scan_local_mods). A project is a folder with a thunderstore.toml file.
# The scan looks in each folder and its subfolders. It does not follow links. It skips the Exclude folders, and the
# folders in a project. If two projects give the same mod, the first one is used.
# Returns a list of { folder, mod, version, needs }.
sub scan_dev_projects {
    my ($include, $exclude) = @_;
    my @excludes = grep { defined } map { dev_path($_) } @$exclude;
    my (@found, %seen);
    my $walk;
    $walk = sub {
        my ($folder) = @_;
        return if dev_path_in($folder, \@excludes);
        my $toml = ($folder eq '/' ? '' : $folder) . '/thunderstore.toml';
        if ((lstat $toml) && -f _) {
            my $project = read_project_toml($toml);
            push @found, { %$project, folder => $folder } if $project && !$seen{ $project->{mod} }++;
            return;
        }
        opendir my $dir, $folder or return;
        my @names = readdir $dir;
        closedir $dir;
        my $base = $folder eq '/' ? '' : $folder;
        $walk->("$base/$_") for sort grep { $_ ne '.' && $_ ne '..' && (lstat "$base/$_") && -d _ } @names;
    };
    for my $from (@$include) {
        my $path = dev_path($from) // next;
        next unless (lstat $path) && -d _;
        $walk->($path);
    }
    return sort { $a->{mod} cmp $b->{mod} } @found;
}

# The mods that local mods need, with the newest version that one of them asks for. It skips the mods that a local
# project gives: the loader uses the local project in place of an installed mod. With $only, it uses only the projects
# in that folder. It skips Hell2Modding too: dev mode is a setting of Hell2Pomegranate, so the loader is there.
sub dev_project_needs {
    my ($projects, $only) = @_;
    my %local = map { $_->{mod} => 1 } @$projects;
    my $folder = defined $only ? dev_path($only) : undef;
    my %needs;
    for my $project (@$projects) {
        next if defined $only && !(defined $folder && dev_path_in($project->{folder}, [$folder]));
        for my $mod (sort keys %{ $project->{needs} }) {
            next if $local{$mod} || is_hell2modding($mod);
            my $min = $project->{needs}{$mod};
            my $newer = !defined $needs{$mod}
                || (parse_version($min) && parse_version($needs{$mod}) && compare_versions($min, $needs{$mod}) > 0);
            $needs{$mod} = $min if $newer;
        }
    }
    return \%needs;
}

# The text of the file after save_dev_settings. $config is undef when there is no file.
sub dev_settings_text {
    my ($config, $values) = @_;
    my @lines = $config ? @{ $config->{lines} } : ();
    my (%drop, @add);
    for my $setting (@DEV_SETTINGS) {
        my ($key, undef, $default, @comment) = @$setting;
        my $new = $config && new_dev_setting($config, $key);
        my $old = $config && old_dev_setting($config, $key);
        if ($old) {
            # The old setting goes, with its comments and the empty line above them.
            my $at = $old->{line};
            $drop{$at} = 1;
            $drop{--$at} = 1 while $at > 0 && $lines[ $at - 1 ] =~ /\A[ \t]*#/;
            $drop{ $at - 1 } = 1 if $at > 0 && $lines[ $at - 1 ] =~ /\A[ \t\r]*\n?\z/;
        }
        if ($new) {
            next unless exists $values->{$key};
            my ($start, $end) = $lines[ $new->{line} ] =~ /\A([^=]*=[ \t]*).*?([ \t]*\r?\n?)\z/s
                or die phrase('mod_config.the_settings_file_changed_after_the') . "\n";
            $lines[ $new->{line} ] = $start . $values->{$key} . $end;
            next;
        }
        my $value = $values->{$key} // ($old ? $old->{value} : $default);
        push @add, '', @comment, "$key = $value";
    }
    # The new settings go after the last setting of [Developer], or after its name. Without [Developer], they go at
    # the end, under a new [Developer] line.
    my $section = '';
    my $after;
    for my $at (0 .. $#lines) {
        if ($lines[$at] =~ /\A[ \t]*\[(.*)\][ \t\r]*\n?\z/) {
            $section = $1;
            $after = $at if $section eq $DEV_SECTION && !defined $after;
            next;
        }
        $after = $at if $section eq $DEV_SECTION && !$drop{$at} && $lines[$at] =~ /=/ && $lines[$at] !~ /\A[ \t]*#/;
    }
    if (@add) {
        if (defined $after) {
            $lines[$after] .= "\n" unless $lines[$after] =~ /\n\z/;
            $lines[$after] .= join '', map { "$_\n" } @add;
        }
        else {
            push @lines, "\n" if @lines && $lines[-1] !~ /\n\z/;
            push @lines, "\n" if @lines;
            # The first item of @add is the empty line between the section name and the first setting.
            push @lines, "[$DEV_SECTION]\n", map { "$_\n" } @add;
        }
    }
    return join '', map { $drop{$_} ? () : $lines[$_] } 0 .. $#lines;
}

# Removes a profile that is not in use from the list. Its folder is kept under a new name in the store, and it is
# never deleted. Returns that folder, or undef if the profile had no folder.
sub remove_profile {
    my ($data_root, $mod_root, $id) = @_;
    # The lock stays until the folder is moved, so no other copy of the app can start to use this profile.
    my $lock = lock_changes($data_root, 0);
    die phrase('shared.finish_or_undo_the_earlier_change_before') . "\n" if open_change($data_root);
    my $status = profile_status($data_root, $mod_root);
    die "$status->{problem}\n" if $status->{problem};
    my $profiles = $status->{profiles};
    die phrase('rename_profile.this_profile_is_not_there') . "\n" unless defined $id && $profiles->{profiles}{$id};
    die phrase('remove_profile.you_cannot_remove_the_profile_in_use') . "\n" if $id eq $status->{current};
    die phrase('remove_profile.you_cannot_remove_the_last_profile') . "\n" if @{ $profiles->{order} } < 2;
    my $folder = "$status->{store}/$id";
    my @info = lstat $folder;
    die phrase('remove_profile.the_profile_folder_is_not_correct', path => $folder) . "\n" if @info && !(-d _ && $info[4] == $>);

    @{ $profiles->{order} } = grep { $_ ne $id } @{ $profiles->{order} };
    delete $profiles->{profiles}{$id};
    # The record is saved first. If the app stops after this, the folder stays, and a new profile never uses its ID.
    save_profiles($data_root, $profiles);
    return undef if !@info;
    my ($sec, $min, $hour, $day, $month, $year) = gmtime(time);
    my $stamp = sprintf '%04d%02d%02d-%02d%02d%02d', $year + 1900, $month + 1, $day, $hour, $min, $sec;
    my $kept = "$status->{store}/removed-$id-$stamp";
    my $n = 0;
    $kept = "$status->{store}/removed-$id-$stamp-" . ++$n while -e $kept || -l $kept;
    rename $folder, $kept or die rename_failure($folder, $!);
    return $kept;
}

# Works out a switch to another profile, without changing anything. It dies if the switch is not possible.
sub plan_profile_switch {
    my ($where, $target) = @_;
    stop_if_game_open();
    my ($root, $data_root) = @$where{qw(root data_root)};
    my $status = profile_status($data_root, $root);
    die "$status->{problem}\n" if $status->{problem};
    my $profiles = $status->{profiles}{profiles};
    die phrase('rename_profile.this_profile_is_not_there') . "\n" unless defined $target && $profiles->{$target};
    my $from = $status->{current};
    die phrase('plan_profile_switch.this_profile_is_already_in_use') . "\n" if $target eq $from;
    my $store = profiles_folder($data_root, $root, 1);
    die phrase('profiles_folder.cannot_keep_profiles_on_the_same_disk') . "\n" if $store ne $status->{store};
    my ($out, $in) = ("$store/$from", "$store/$target");

    my (@out_parts, @in_parts);
    for my $part (@PROFILE_PARTS) {
        my $path = "$root/$part";
        my @info = lstat $path;
        if (@info) {
            die phrase('plan_profile_switch.the_app_cannot_move_path_because_it', path => $path) . "\n" unless -d _ && !-l _;
            push @out_parts, $part;
        }
        die phrase('plan_profile_switch.something_is_in_the_way_at_path', path => "$out/$part") . "\n" if -e "$out/$part" || -l "$out/$part";
    }
    die phrase('plan_profile_switch.something_is_in_the_way_at_path', path => "$out/$PROFILE_RECORDS") . "\n"
        if -e "$out/$PROFILE_RECORDS" || -l "$out/$PROFILE_RECORDS";

    my @info = lstat $in;
    die phrase('remove_profile.the_profile_folder_is_not_correct', path => $in) . "\n" unless @info && -d _ && $info[4] == $>;
    opendir my $dir, $in or die phrase('shared.cannot_read_path_error', path => $in, error => $!) . "\n";
    my %allowed = map { $_ => 1 } @PROFILE_PARTS, $PROFILE_RECORDS;
    for my $name (sort grep { !/\A\.\.?\z/ } readdir $dir) {
        die phrase('plan_profile_switch.the_profile_folder_has_an_item_that', path => "$in/$name") . "\n" unless $allowed{$name};
        next if $name eq $PROFILE_RECORDS;
        die phrase('plan_profile_switch.the_app_cannot_move_path_because_it', path => "$in/$name") . "\n" if -l "$in/$name" || !-d "$in/$name";
        push @in_parts, $name;
    }
    closedir $dir;
    # The records are read again during the change. This only makes sure that they can be used.
    read_profile_records("$in/$PROFILE_RECORDS");
    return { from => $from, to => $target, store => $store, out_parts => \@out_parts, in_parts => \@in_parts };
}

# Returns run_change's options for a switch that the user agreed to. It dies if the plan is different now.
sub profile_switch_options {
    my ($where, $approved) = @_;
    my $json = JSON::PP->new->canonical;
    my ($root, $data_root) = @$where{qw(root data_root)};
    my ($store, $from, $to) = @$approved{qw(store from to)};
    my ($out, $in) = ("$store/$from", "$store/$to");
    my $same = sub {
        my $now = plan_profile_switch($where, $to);
        die phrase('toggle_options.the_plan_changed_the_app_did_not') . "\n" if $json->encode($now) ne $json->encode($approved);
    };
    $same->();
    my $staging = new_staging($where);
    # The folder of the profile in use is private, like the store.
    private_folder($out);
    my $saved = "$staging/$PROFILE_RECORDS";
    my $old   = "$in/$PROFILE_RECORDS";
    # run_change reads these after check, when no other copy of the app can change the records.
    my %records;
    # A records file that ends in staging is deleted only if it is still the same. check adds the checksums.
    my $save_move = [$saved, "$out/$PROFILE_RECORDS"];
    my $old_move  = [$old, "$staging/old-$PROFILE_RECORDS"];
    my @moves = (
        (map { ["$root/$_", "$out/$_"] } @{ $approved->{out_parts} }),
        $save_move,
        (map { ["$in/$_", "$root/$_"] } @{ $approved->{in_parts} }),
        $old_move,
    );
    return (
        staging => $staging,
        moves   => \@moves,
        records => \%records,
        where   => { profile_root => $store },
        check   => sub {
            $same->();
            my $current = open_safe_records($data_root);
            my $next    = read_profile_records($old);
            %records = map { $_ => $next->{$_} } keys %$current, keys %$next;
            write_profile_records($saved, $current);
            $save_move->[2] = hash_files({ item => $saved });
            $old_move->[2]  = hash_files({ item => $old });
        },
        verify  => sub {
            inspect_mods($root);
            die phrase('profile_switch_options.the_profile_files_are_not_in_the') . "\n"
                unless -f "$out/$PROFILE_RECORDS" && !-e "$in/$PROFILE_RECORDS";
        },
    );
}
