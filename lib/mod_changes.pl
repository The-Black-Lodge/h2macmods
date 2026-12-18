# ---- Mod changes: enable, disable, install, update, and remove: no terminal code here ----

# Works out everything that enabling or disabling a mod would change, without changing anything. $action is enable
# or disable. Returns a hash of:
#   mod, action => what was asked for
#   others      => the other mods that have to change too, sorted
#   moves       => [from, to] for each folder
#   warnings    => what to tell the user first
# It dies with the reason if the change isn't possible, such as when a needed mod isn't installed.
sub plan_toggle {
    my ($where, $mod, $action) = @_;
    stop_if_game_open();
    my $root    = $where->{root};
    my $loaded  = load_record($where->{data_root}, 'mods', $MODS_FORMAT);
    my $records = ref $loaded->{data} eq 'HASH' ? $loaded->{data} : {};
    my $mods    = inspect_mods($root, $records);
    my ($from, $to) = $action eq 'enable' ? ('off', 'on') : ('on', 'off');
    my $check = sub {
        my ($name) = @_;
        my $problem = status_problem($mods->{$name});
        die phrase('plan_toggle.name_needs_attention_before_this_change_problem', name => display_name($name), problem => $problem) . "\n" if $problem;
    };
    $check->($mod);
    die display_name($mod) . ($action eq 'enable' ? phrase('plan_toggle.is_not_disabled_now') . "\n" : phrase('plan_toggle.is_not_enabled_now') . "\n") if ($mods->{$mod} || '') ne $from;

    my %needs;
    my $needs = sub {
        my ($name) = @_;
        return $needs{$name} ||= mod_needs($root, $name, $mods->{$name}, $records->{$name});
    };
    my (%change, %missing, %old);
    if ($action eq 'enable') {
        # What's already enabled is checked too, because something it needs could be disabled. Mods that need each
        # other are only visited once, so they're enabled together.
        my %seen;
        my @todo = ($mod);
        while (defined(my $name = shift @todo)) {
            next if $seen{$name}++;
            $check->($name);
            $change{$name} = 1 if $mods->{$name} eq 'off';
            my $wanted = $needs->($name);
            for my $need (sort keys %$wanted) {
                if (!$mods->{$need} || $mods->{$need} eq 'partial') {
                    push @{ $missing{$need} }, $name;
                    next;
                }
                push @todo, $need;
                my ($version, $confirmed) = record_version($records->{$need});
                push @{ $old{$need} }, [$name, $wanted->{$need}, $version]
                    if $confirmed && parse_version($version) && parse_version($wanted->{$need}) && compare_versions($version, $wanted->{$need}) < 0;
            }
        }
        if (%missing) {
            my @text = map { display_name($_) . ' (' . join(', ', map { display_name($_) } @{ $missing{$_} }) . ')' } sort keys %missing;
            die phrase('plan_toggle.these_necessary_mods_are_not_installed_the', list => join('; ', @text)) . "\n";
        }
    }
    else {
        # The loader skips mods that are missing something they need, so those have to be disabled too.
        my %needed_by;
        for my $name (grep { $mods->{$_} =~ /^(?:on|both|split)$/ && -e "$root/plugins/$_" } sort keys %$mods) {
            push @{ $needed_by{$_} }, $name for keys %{ $needs->($name) };
        }
        my @todo = ($mod);
        while (defined(my $name = shift @todo)) {
            next if $change{$name}++;
            $check->($name);
            push @todo, @{ $needed_by{$name} || [] };
        }
    }

    my @moves;
    for my $name (sort keys %change) {
        my %paths = mod_paths($root, $name, $from);
        for my $part (sort keys %paths) {
            my $link = readlink $paths{$part};
            die phrase('plan_toggle.the_app_cannot_move_paths_because_it', paths => $paths{$part}) . "\n" if defined $link && $link !~ m{^/};
            push @moves, [$paths{$part}, ($to eq 'off' ? "$root/disabled" : $root) . "/$part/$name"];
        }
    }
    return {
        mod => $mod, action => $action, moves => \@moves,
        others   => [sort { lc $a cmp lc $b || $a cmp $b } grep { $_ ne $mod } keys %change],
        warnings => [map { my $need = $_; map {
            phrase('plan_toggle.name_needs_name_2_value_or_newer', name => display_name($_->[0]), name_2 => display_name($need), value => $_->[1], value_2 => $_->[2])
        } @{ $old{$need} } } sort keys %old],
    };
}

# Returns run_change's options for a plan that the user agreed to. It dies if the plan is different now.
sub toggle_options {
    my ($where, $approved) = @_;
    my $json  = JSON::PP->new->canonical;
    my $check = sub {
        my $now = plan_toggle($where, @$approved{qw(mod action)});
        die phrase('toggle_options.the_plan_changed_the_app_did_not') . "\n" if $json->encode($now) ne $json->encode($approved);
    };
    $check->();
    my $status = $approved->{action} eq 'enable' ? 'on' : 'off';
    return (
        staging => new_staging($where),
        moves   => $approved->{moves},
        records => {},
        check   => $check,    # again, now that no other copy of the app can change anything
        verify  => sub {
            my $mods = inspect_mods($where->{root});
            for my $name ($approved->{mod}, @{ $approved->{others} }) {
                die phrase('toggle_options.this_mod_is_not_in_the_correct', name => display_name($name)) . "\n" if ($mods->{$name} || '') ne $status;
            }
        },
    );
}

# Plans installing $mod and needed mods from Thunderstore package data. Never includes Hell2Modding.
# %args: mod, packages (array of package hashes), mods (inspect_mods), records, compatibility (optional).
# In place of mod, needs can give the mods that local mods need: { 'Namespace-Name' => version }. Then the plan
# installs, updates, or enables each one, as for a mod that a mod needs. A needed mod that is not on Thunderstore goes
# in missing. The plan does not die for it.
sub plan_install_mods {
    my (%args) = @_;
    die phrase('shared.close_hades_ii_before_you_install_mods') . "\n" if game_running();
    my $needs = $args{needs};
    my $mod = $args{mod};
    die phrase('plan_install_mods.plan_install_mods_needs_a_mod') . "\n" unless defined $mod || ref $needs eq 'HASH';
    die phrase('shared.hell2modding_is_provided_by_h2macos_it_is') . "\n" if defined $mod && is_hell2modding($mod);
    my $packages = $args{packages} || [];
    my %by_name = map { $_->{full_name} => $_ } grep { ref $_ eq 'HASH' && $_->{full_name} } @$packages;
    die phrase('shared.a_mod_that_is_not_on_thunderstore') . "\n" if defined $mod && !$by_name{$mod};
    my $installed = $args{mods} || {};
    my $records = $args{records} || {};

    my (%want, @order, %seen);
    # Hell2Pomegranate takes the place of Hell2Modding, so a mod that needs Hell2Modding needs Hell2Pomegranate.
    my $needs_loader = 0;
    my ($visit, $take);
    $visit = sub {
        my ($name) = @_;
        return if $seen{$name}++;
        return if is_hell2modding($name);
        my $pkg = $by_name{$name};
        die phrase('plan_install_mods.a_necessary_mod_is_missing_from_thunderstore', name => display_name($name)) . "\n" unless $pkg;
        my $latest = $pkg->{versions} && $pkg->{versions}[0];
        die phrase('shared.the_thunderstore_entry_for_name_has_no', name => display_name($name)) . "\n" unless $latest;
        my $version = $latest->{version_number};
        my @deps = ref $latest->{dependencies} eq 'ARRAY' ? @{ $latest->{dependencies} } : ();
        for my $dep (@deps) {
            next unless is_text($dep);
            my ($need, $min) = $dep =~ /\A([^-]+-[^-]+)-(.+)\z/ or next;
            next if $need eq $name;
            $take->($need, $min);
        }
        my $have = $installed->{$name};
        if (!$have) {
            $want{$name} = { action => 'install', version => $version };
        }
        elsif (defined $mod && $name eq $mod) {
            $want{$name} = { action => 'update', version => $version };
        }
        push @order, $name if $want{$name};
    };
    # One mod that a mod needs, at version $min or newer.
    $take = sub {
        my ($need, $min) = @_;
        $needs_loader = 1 if is_hell2modding($need);
        return if is_hell2modding($need);
        die phrase('plan_install_mods.a_necessary_mod_is_missing_from_thunderstore', name => display_name($need)) . "\n"
            unless $by_name{$need} && $by_name{$need}{versions} && $by_name{$need}{versions}[0];
        my $have = $installed->{$need};
        my ($have_ver) = record_version($records->{$need});
        if (!$have) {
            $want{$need} = {
                action => 'install',
                version => $by_name{$need}{versions}[0]{version_number},
                min => $min,
            };
        }
        elsif ($have eq 'off') {
            my $need_update = $have_ver && parse_version($have_ver) && parse_version($min)
                && compare_versions($have_ver, $min) < 0;
            $want{$need} = {
                action => $need_update ? 'update_enable' : 'enable',
                version => $need_update ? $by_name{$need}{versions}[0]{version_number} : $have_ver,
                min => $min,
                ask_enable => 1,
            };
        }
        elsif ($have_ver && parse_version($have_ver) && parse_version($min)
            && compare_versions($have_ver, $min) < 0) {
            $want{$need} = {
                action => 'update',
                version => $by_name{$need}{versions}[0]{version_number},
                min => $min,
            };
        }
        $visit->($need) if $want{$need};
    };
    my @missing;
    if (defined $mod) {
        $visit->($mod);
    }
    else {
        for my $need (sort keys %$needs) {
            my $min = $needs->{$need};
            # Installed and enabled, at this version or a newer one. Without a record, the app cannot know the version.
            my ($have_ver) = record_version($records->{$need});
            next if ($installed->{$need} || '') eq 'on'
                && !($have_ver && parse_version($have_ver) && parse_version($min) && compare_versions($have_ver, $min) < 0);
            if (!is_hell2modding($need) && !($by_name{$need} && $by_name{$need}{versions} && $by_name{$need}{versions}[0])) {
                push @missing, $need;
                next;
            }
            $take->($need, $min);
        }
    }

    my @steps;
    my $bytes = 0;
    my @warnings;
    my @ask_enable;
    for my $name (@order) {
        my $info = $want{$name} or next;
        my $pkg = $by_name{$name};
        my $latest = $pkg->{versions}[0];
        my $size = 0 + ($latest->{file_size} || $latest->{downloads} || 0);    # tests may set file_size
        $size = 1 if $info->{action} =~ /install|update/ && $size <= 0;
        my $listed = $latest->{file_size};
        my $zip_size = is_text($listed) || !ref $listed ? $listed : 0;
        $zip_size = ($zip_size || '') =~ /\A[1-9][0-9]*\z/ ? 0 + $zip_size : 0;
        push @steps, {
            mod => $name,
            action => $info->{action},
            version => $info->{version},
            size => $info->{action} =~ /install|update/ ? $size : 0,
            zip_size => $info->{action} =~ /install|update/ ? $zip_size : 0,
            download_url => is_text($latest->{download_url}) ? $latest->{download_url} : '',
            label => display_name($name),
        };
        $bytes += $size if $info->{action} =~ /install|update/;
        push @ask_enable, $name if $info->{ask_enable};
        if ($args{compatibility}) {
            my $status = eval {
                compatibility_status(
                    mod => $name, version => $info->{version},
                    list => $args{compatibility},
                );
            };
            if ($status && ($status->{status} || '') eq 'Does not work') {
                push @warnings, phrase('plan_install_mods.name_is_marked_does_not_work_on', name => display_name($name));
            }
            if ($status && $status->{not_a_game_mod}) {
                die phrase('plan_install_mods.name_is_not_a_game_mod_the', name => display_name($name)) . "\n";
            }
        }
    }

    return {
        mod => $mod,
        (defined $mod ? () : (chosen => [grep { $want{$_} } sort keys %$needs], missing => \@missing)),
        steps => \@steps,
        order => \@order,
        bytes => $bytes,
        warnings => \@warnings,
        ask_enable => \@ask_enable,
        needs_loader => $needs_loader,
        keep => [phrase('plan_install_mods.mods_not_in_this_plan'), phrase('shared.saves_and_backups'), 'Hell2Pomegranate'],
    };
}

# Installs from already-prepared package folders (prepare_package output). If any step fails, earlier
# installs in this call are moved back. prepared => { ModName => folder }.
sub apply_install_mods {
    my (%args) = @_;
    my $plan = $args{plan} or die phrase('apply_install_mods.apply_install_mods_needs_a_plan') . "\n";
    my $root = $args{root} or die phrase('apply_install_mods.apply_install_mods_needs_a_mods_root') . "\n";
    my $prepared = $args{prepared} || {};
    my $data_root = $args{data_root};
    die phrase('shared.close_hades_ii_before_you_install_mods') . "\n" if game_running();
    my @undo;
    my $ok = eval {
        for my $step (@{ $plan->{steps} }) {
            my $name = $step->{mod};
            if (($step->{action} || '') eq 'enable') {
                my $where = { root => $root, data_root => $data_root };
                my $toggle = plan_toggle($where, $name, 'enable');
                for my $move (@{ $toggle->{moves} }) {
                    my ($from, $to) = @$move;
                    rename $from, $to or die phrase('shared.cannot_enable_name_error', name => display_name($name), error => $!) . "\n";
                    push @undo, [ $to, $from ];
                }
                next;
            }
            next unless ($step->{action} || '') =~ /\A(?:install|update|update_enable)\z/;
            my $src = $prepared->{$name};
            die phrase('shared.the_prepared_package_for_name_is_missing', name => display_name($name)) . "\n"
                unless defined $src && -d $src && !-l $src;
            for my $part (qw(plugins plugins_data config)) {
                my $from = "$src/$part/$name";
                next unless -e $from;
                die phrase('shared.refusing_to_install_over_a_link_from', from => $from) . "\n" if -l $from;
                die phrase('apply_install_mods.a_different_copy_of_name_is_already', name => display_name($name), part => $part) . "\n"
                    if -e "$root/$part/$name" || -l "$root/$part/$name";
                my $dest = "$root/$part/$name";
                my $parent = "$root/$part";
                make_mod_folder($parent);
                rename $from, $dest or die phrase('apply_install_mods.cannot_install_name_error', name => display_name($name), error => $!) . "\n";
                push @undo, [ $dest, $from ];
            }
        }
        1;
    };
    if (!$ok) {
        my $err = $@;
        for my $pair (reverse @undo) {
            my ($now, $was) = @$pair;
            rename $now, $was if -e $now && !-e $was;
        }
        die $err;
    }
    return { plan => $plan, moved => scalar @undo };
}

# A zip name the app can save. The mod and version come from the package list, not from a file path.
sub package_zip_name {
    my ($mod, $version) = @_;
    die phrase('shared.the_mod_name_is_not_safe') . "\n" unless $mod =~ /\A[A-Za-z0-9_]+-[A-Za-z0-9_]+\z/;
    die phrase('package_zip_name.the_package_version_is_not_safe') . "\n"
        unless is_text($version) && $version =~ /\A[0-9A-Za-z][0-9A-Za-z._+-]*\z/;
    return "$mod-$version.zip";
}

# Thunderstore package addresses only. A normal run uses this. Tests do not.
sub thunderstore_package_url {
    my ($url) = @_;
    die phrase('thunderstore_package_url.the_package_has_no_thunderstore_download_address') . "\n"
        unless is_text($url)
        && $url =~ m{\Ahttps://(?:[A-Za-z0-9-]+\.)*thunderstore\.io(?::[0-9]+)?/[!-~]*\z};
    return $url;
}

# A real folder of zip files. Tests pass this. A normal run leaves it unset.
sub package_fixture_dir {
    my ($path) = @_;
    return unless defined $path && is_text($path) && length $path;
    die phrase('package_fixture_dir.the_local_package_folder_must_be_a') . "\n"
        unless $path =~ m{\A/} && !-l $path && -d $path;
    return $path;
}

# Copies one file the app made or a test supplied. It does not follow a link. With $max, it stops if the file has
# more bytes than that.
sub copy_private_bytes {
    my ($from, $to, $max) = @_;
    die phrase('shared.the_package_file_is_missing') . "\n" if !-f $from || -l $from;
    sysopen my $in, $from, Fcntl::O_RDONLY() | Fcntl::O_NOFOLLOW() | Fcntl::O_NONBLOCK()
        or die phrase('copy_private_bytes.cannot_read_the_package_file_error', error => $!) . "\n";
    binmode $in;
    sysopen my $out, $to, Fcntl::O_WRONLY() | Fcntl::O_CREAT() | Fcntl::O_EXCL() | Fcntl::O_NOFOLLOW(), 0600
        or die phrase('copy_private_bytes.cannot_save_the_package_file_error', error => $!) . "\n";
    binmode $out;
    my $ok = eval {
        my $got = 0;
        while (1) {
            my $count = sysread $in, my $part, 65536;
            next if !defined $count && $!{EINTR};
            die phrase('copy_private_bytes.cannot_read_the_package_file_error', error => $!) . "\n" unless defined $count;
            last unless $count;
            $got += $count;
            die phrase('other_source.the_zip_file_is_too_large') . "\n" if defined $max && $got > $max;
            write_all($out, $part);
        }
        close $out or die phrase('copy_private_bytes.cannot_save_the_package_file_error', error => $!) . "\n";
        1;
    };
    if (!$ok) {
        my $error = $@;
        unlink $to;
        die $error;
    }
}

# Puts one package zip in $folder. A fixture copies a local file and does not use the network.
# Otherwise the address must be a Thunderstore HTTPS address.
sub take_package_zip {
    my (%args) = @_;
    my $name = package_zip_name($args{mod}, $args{version});
    my $dest = "$args{folder}/$name";
    die phrase('take_package_zip.the_package_list_has_no_file_size', name => display_name($args{mod})) . "\n"
        unless $args{zip_size} && $args{zip_size} =~ /\A[1-9][0-9]*\z/;
    my $fixture = package_fixture_dir($args{fixture});
    if ($fixture) {
        copy_private_bytes("$fixture/$name", $dest);
    }
    else {
        fetch_file(
            thunderstore_package_url($args{url}),
            $dest,
            what     => phrase('take_package_zip.the_package'),
            max      => 2 * 1024 * 1024 * 1024,
            seconds  => 600,
            size     => 0 + $args{zip_size},
            report   => $args{report},
        );
    }
    my @info = lstat $dest or die phrase('shared.the_package_file_is_missing') . "\n";
    die phrase('take_package_zip.the_package_file_is_not_a_file') . "\n" if -l _ || !-f _;
    die phrase('take_package_zip.the_package_size_does_not_match_the') . "\n" if $info[7] != $args{zip_size};
    return ($dest, $info[7]);
}

# Thunderstore never changes a version after it is published. So the app keeps each zip that it installed, and
# uses it again for the same mod, version, and size, for example in a different profile. Each profile still gets
# its own copy of the files, made from the zip (see Mod profiles). The zips are in the cache folder, so macOS can
# delete them. Then the app downloads the zip again.
sub package_cache_folder {
    my ($cache_root) = @_;
    private_folder($cache_root);
    return private_folder("$cache_root/packages");
}

# Copies a saved zip into $args{folder}, or gets it with take_package_zip. Returns (path, size, from the cache).
sub take_cached_package_zip {
    my (%args) = @_;
    my $name  = package_zip_name($args{mod}, $args{version});
    my $cache = $args{cache_root} ? eval { package_cache_folder($args{cache_root}) } : undef;
    if ($cache && $args{zip_size} && $args{zip_size} =~ /\A[1-9][0-9]*\z/) {
        my @info = lstat "$cache/$name";
        if (@info && -f _ && $info[7] == $args{zip_size}) {
            my $dest = "$args{folder}/$name";
            return ($dest, $info[7], 1) if eval { copy_private_bytes("$cache/$name", $dest); 1 };
        }
    }
    return (take_package_zip(%args), 0);
}

# Keeps a copy of a zip that prepare_package accepted. A failure here only means that the zip is downloaded again.
sub save_cached_package_zip {
    my ($cache_root, $mod, $version, $zip) = @_;
    return unless $cache_root;
    eval {
        my $cache = package_cache_folder($cache_root);
        my $name  = package_zip_name($mod, $version);
        my $new   = sprintf '%s/.%s.new-%d-%d', $cache, $name, $$, int(Time::HiRes::time() * 1_000_000);
        copy_private_bytes($zip, $new);
        if (!rename $new, "$cache/$name") {
            unlink $new;
            die "$!\n";
        }
    };
}

# Downloads every package in a plan, checks each zip, then installs. Dependencies are included.
# An optional old version is saved for comparison and is not installed. A step with a source (MOD-12) has its zip
# already, from check_source_package. It is checked again, and it never goes in the package cache.
# $args{fixture} is a test folder. Leave it unset to download from Thunderstore.
sub install_downloaded_packages {
    my (%args) = @_;
    my $state = $args{state} or die phrase('install_downloaded_packages.install_downloaded_packages_needs_the_app_state') . "\n";
    my $plan  = $args{plan}  or die phrase('install_downloaded_packages.install_downloaded_packages_needs_a_plan') . "\n";
    my $report = $args{report} || sub { };
    die phrase('shared.close_hades_ii_before_you_install_mods') . "\n" if game_running();
    die phrase('shared.finish_or_undo_the_earlier_change_before') . "\n" if $state->{change} || $state->{changing};
    my $fixture = defined $args{fixture} ? $args{fixture} : $state->{package_fixture};
    my $lock = lock_changes($state->{data_root}, 10);
    my $folder = new_download_folder($state->{data_root});
    my $saved_old = '';
    my $ok = eval {
        my %prepared;
        my @need = grep { ($_->{action} || '') =~ /\A(?:install|update|update_enable)\z/ } @{ $plan->{steps} || [] };
        my $index = 0;
        for my $step (@need) {
            $index++;
            $report->($index - 1, scalar @need || 1);
            my $out = "$folder/prepared-$step->{mod}";
            if ($step->{source}) {
                my ($zip, $size) = take_source_zip($state->{data_root}, $step);
                my $package = prepare_package($zip, $size, $step->{mod}, $out, $report)->{package};
                die phrase('other_source.the_package_changed_after_the_check') . "\n"
                    unless $package->{version_number} eq $step->{version};
                $prepared{ $step->{mod} } = $out;
                next;
            }
            my %take = (
                mod => $step->{mod}, version => $step->{version}, url => $step->{download_url},
                zip_size => $step->{zip_size}, folder => $folder, fixture => $fixture, report => $report,
            );
            my ($zip, $size, $cached) = take_cached_package_zip(%take, cache_root => $state->{cache_root});
            if (!eval { prepare_package($zip, $size, $step->{mod}, $out, $report); 1 }) {
                die $@ unless $cached;
                # The saved zip is damaged. Get it again. The copy is in this download folder, which the app made.
                unlink $zip or die phrase('shared.cannot_delete_path_error', path => $zip, error => $!) . "\n";
                ($zip, $size) = take_package_zip(%take);
                prepare_package($zip, $size, $step->{mod}, $out, $report);
                $cached = 0;
            }
            save_cached_package_zip($state->{cache_root}, $step->{mod}, $step->{version}, $zip) if !$cached;
            $prepared{ $step->{mod} } = $out;
        }
        if ($plan->{download_old} && ref $plan->{old_package} eq 'HASH') {
            my $old = $plan->{old_package};
            my ($zip) = take_package_zip(
                mod => $old->{mod}, version => $old->{version}, url => $old->{download_url},
                zip_size => $old->{zip_size}, folder => $folder, fixture => $fixture,
            );
            my $keep = "$state->{data_root}/comparisons";
            private_folder($keep);
            my $name = package_zip_name($old->{mod}, $old->{version});
            my $kept = "$keep/$name";
            unlink $kept if -f $kept && !-l $kept;
            copy_private_bytes($zip, $kept);
            $saved_old = $kept;
        }
        my $updates = grep { ($_->{action} || '') =~ /update/ } @{ $plan->{steps} || [] };
        if ($updates) {
            apply_update_mod(
                plan => $plan, root => $state->{root}, prepared => \%prepared,
                data_root => $state->{data_root}, records => $state->{records}, mods => $state->{mods},
            );
        }
        else {
            apply_install_mods(
                plan => $plan, root => $state->{root}, prepared => \%prepared, data_root => $state->{data_root},
            );
        }
        1;
    };
    my $error = $@;
    # The mods are in place, so a record problem must not undo them. Without the new records, the next check
    # treats the new versions as installed outside the app, the same as before REC-01 was built.
    my $recorded = $ok ? eval { record_installed_mods($state->{data_root}, $state->{root}, $plan); 1 } : 1;
    my $record_error = $recorded ? '' : $@;
    my $cleaned = eval { remove_download_folder($state->{data_root}, $folder); 1 };
    my $clean_error = $@;
    undef $lock;
    die $error if !$ok;
    die phrase('install_downloaded_packages.the_mods_are_in_place_but_the', clean_error => $clean_error) if !$cleaned;
    return { saved_old => $saved_old, record_error => $record_error };
}

# Saves a record for each mod that a plan installed or updated (REC-01): the package version, confirmed, where it
# came from, what it needs, its mod ID, the package manifest, and every file. Call it only after the files are in
# place, while the change lock is held. A new install is chosen if it is the mod the user selected, not a needed
# mod. An update keeps chosen as it was. A mod from a different source (MOD-12) is chosen, and its record has the
# source and where it came from. Other records stay the same.
sub record_installed_mods {
    my ($data_root, $root, $plan) = @_;
    my @steps = grep { ($_->{action} || '') =~ /\A(?:install|update|update_enable)\z/ } @{ $plan->{steps} || [] };
    return unless @steps;
    my %records = %{ open_safe_records($data_root) };
    my $mods = inspect_mods($root, \%records);
    for my $step (@steps) {
        my $name = $step->{mod};
        my $status = $mods->{$name};
        die phrase('shared.name_is_not_installed', name => display_name($name)) . "\n"
            unless $status && !status_problem($status);
        my %paths = mod_paths($root, $name, $status);
        my $now = read_mod($paths{plugins});
        my $old = $records{$name};
        my $other = is_other_source($step->{source});
        $records{$name} = {
            source    => $other ? $step->{source} : 'thunderstore',
            ($other ? (from => { %{ $step->{from} || {} } }) : ()),
            chosen    => ($other || ($old ? $old->{chosen} : grep { $_ eq $name } ($plan->{mod} // ()), @{ $plan->{chosen} || [] })) ? 1 : 0,
            version   => $step->{version},
            confirmed => 1,
            needs     => $now->{needs},
            manifest  => $now->{version},
            package   => scalar(eval { read_manifest($paths{plugins}) }),
            mod_id    => $now->{mod_id},
            files     => hash_files(\%paths),
            checked   => { time => time, changed => 0 },
        };
    }
    save_record($data_root, 'mods', $MODS_FORMAT, \%records);
}

# Plans an update for an installed mod (MOD-08 update parts + MOD-10). Reuses needed-mod rules from
# plan_install_mods. Keeps enabled/disabled in the plan. offer_old is true only when Thunderstore still lists the
# installed version for optional comparison download.
sub plan_update_mod {
    my (%args) = @_;
    die phrase('shared.close_hades_ii_before_you_update_mods') . "\n" if game_running();
    my $mod = $args{mod} or die phrase('plan_update_mod.plan_update_mod_needs_a_mod') . "\n";
    die phrase('plan_update_mod.hell2modding_is_provided_by_h2macos_it_is_2') . "\n" if is_hell2modding($mod);
    my $installed = $args{mods} || {};
    my $status = $installed->{$mod};
    die phrase('shared.name_is_not_installed', name => display_name($mod)) . "\n" unless $status;
    die phrase('plan_update_mod.name_needs_attention_before_an_update_status', name => display_name($mod), status_problem => scalar(status_problem($status))) . "\n"
        if status_problem($status);
    my $packages = $args{packages} || [];
    my ($pkg) = grep { ref $_ eq 'HASH' && ($_->{full_name} || '') eq $mod } @$packages;
    die phrase('plan_update_mod.a_mod_that_is_not_on_thunderstore_2') . "\n" unless $pkg;
    my $records = $args{records} || {};
    my ($from_version) = record_version($records->{$mod});
    $from_version = '' unless defined $from_version;
    my $latest = $pkg->{versions} && $pkg->{versions}[0];
    die phrase('shared.the_thunderstore_entry_for_name_has_no', name => display_name($mod)) . "\n" unless $latest;
    my $to_version = $latest->{version_number};

    my $install = plan_install_mods(
        mod => $mod,
        packages => $packages,
        mods => $installed,
        records => $records,
        compatibility => $args{compatibility},
    );

    my $offer_old = 0;
    my @notes;
    if (length $from_version) {
        for my $ver (@{ $pkg->{versions} || [] }) {
            next unless ref $ver eq 'HASH' && ($ver->{version_number} || '') eq $from_version;
            $offer_old = 1;
            last;
        }
        if (!$offer_old) {
            push @notes, phrase('plan_update_mod.the_old_version_from_version_is_not', from_version => $from_version);
        }
    }
    else {
        push @notes, phrase('plan_update_mod.the_installed_version_is_not_confirmed_so');
    }

    my $download_old = $args{download_old} ? 1 : 0;
    $download_old = 0 unless $offer_old;
    my @sees = (phrase('plan_update_mod.mod_version_to_version', mod => $mod, to_version => $to_version));
    push @sees, phrase('plan_update_mod.mod_version_from_version_for_comparison_only', mod => $mod, from_version => $from_version) if $download_old && length $from_version;
    for my $step (@{ $install->{steps} }) {
        next if $step->{mod} eq $mod;
        next unless ($step->{action} || '') =~ /install|update/;
        push @sees, phrase('plan_update_mod.mod_version_to_version', mod => $step->{mod}, to_version => $step->{version});
    }
    my $old_package;
    if ($download_old && length $from_version) {
        my ($old) = grep { ref $_ eq 'HASH' && ($_->{version_number} || '') eq $from_version } @{ $pkg->{versions} || [] };
        my $listed = $old && $old->{file_size};
        my $zip_size = defined $listed && !ref $listed && $listed =~ /\A[1-9][0-9]*\z/ ? 0 + $listed : 0;
        $old_package = {
            mod => $mod,
            version => $from_version,
            download_url => $old && is_text($old->{download_url}) ? $old->{download_url} : '',
            zip_size => $zip_size,
        };
    }

    return {
        mod => $mod,
        from_version => $from_version,
        to_version => $to_version,
        enabled => ($status eq 'off' ? 0 : 1),
        status => $status,
        offer_old => $offer_old,
        download_old => $download_old,
        old_package => $old_package,
        notes => \@notes,
        thunderstore_sees => \@sees,
        steps => $install->{steps},
        order => $install->{order},
        bytes => $install->{bytes} + ($download_old
            ? do {
                my ($old) = grep { ($_->{version_number} || '') eq $from_version } @{ $pkg->{versions} || [] };
                0 + (($old && ($old->{file_size} || $old->{downloads})) || 0);
            }
            : 0),
        warnings => $install->{warnings},
        ask_enable => $install->{ask_enable},
        keep => $install->{keep},
    };
}

# Applies an update from prepared package folders. Existing plugin folders move aside first so a failure can undo.
# Config folders stay in place. Disabled mods stay under disabled/. prepared => { ModName => folder }.
sub apply_update_mod {
    my (%args) = @_;
    my $plan = $args{plan} or die phrase('apply_update_mod.apply_update_mod_needs_a_plan') . "\n";
    my $root = $args{root} or die phrase('apply_update_mod.apply_update_mod_needs_a_mods_root') . "\n";
    my $prepared = $args{prepared} || {};
    my $data_root = $args{data_root};
    die phrase('shared.close_hades_ii_before_you_update_mods') . "\n" if game_running();

    if (($args{save_copy} // 1) && $data_root) {
        my $mod = $plan->{mod};
        my $status = $plan->{enabled} ? 'on' : 'off';
        my %paths = mod_paths($root, $mod, $status);
        if (%paths) {
            my $files = hash_files(\%paths);
            my $record = ($args{records} || {})->{$mod} || { source => 'existing', files => {} };
            my $comparison = compare_files($record, $files);
            my $copy_plan = plan_mod_copies(
                action => 'update',
                comparison => $comparison,
                mod => $mod,
                version => $plan->{from_version} || 'unknown',
                to_version => $plan->{to_version} || '',
                new_files => $args{new_files},
            );
            save_mod_copy($data_root, $copy_plan, \%paths, $files) if @{ $copy_plan->{save} || [] };
        }
    }

    my @undo;
    my $ok = eval {
        for my $step (@{ $plan->{steps} }) {
            my $name = $step->{mod};
            if (($step->{action} || '') eq 'enable') {
                my $where = { root => $root, data_root => $data_root };
                my $toggle = plan_toggle($where, $name, 'enable');
                for my $move (@{ $toggle->{moves} }) {
                    my ($from, $to) = @$move;
                    my $parent = File::Basename::dirname($to);
                    make_mod_folder($parent);
                    rename $from, $to or die phrase('shared.cannot_enable_name_error', name => display_name($name), error => $!) . "\n";
                    push @undo, [ $to, $from ];
                }
                next;
            }
            next unless ($step->{action} || '') =~ /\A(?:install|update|update_enable)\z/;
            my $src = $prepared->{$name};
            die phrase('shared.the_prepared_package_for_name_is_missing', name => display_name($name)) . "\n"
                unless defined $src && -d $src && !-l $src;

            my $status = ($name eq $plan->{mod})
                ? ($plan->{enabled} ? 'on' : 'off')
                : (($args{mods} || {})->{$name} || 'on');
            # New needed mods install enabled. Updates of the primary mod keep its state.
            $status = 'on' if ($step->{action} || '') eq 'install';
            my $base = $status eq 'off' ? "$root/disabled" : $root;

            for my $part (qw(plugins plugins_data)) {
                my $from = "$src/$part/$name";
                next unless -e $from;
                die phrase('shared.refusing_to_install_over_a_link_from', from => $from) . "\n" if -l $from;
                my $dest = "$base/$part/$name";
                my $parent = "$base/$part";
                make_mod_folder($parent);
                if (-e $dest || -l $dest) {
                    die phrase('apply_update_mod.refusing_to_replace_a_link_dest', dest => $dest) . "\n" if -l $dest;
                    my $aside = "$src/.aside-$part-$name";
                    die phrase('shared.aside_path_already_exists_aside', aside => $aside) . "\n" if -e $aside || -l $aside;
                    rename $dest, $aside or die phrase('apply_update_mod.cannot_move_aside_name_error', name => display_name($name), error => $!) . "\n";
                    push @undo, [ $aside, $dest ];
                }
                rename $from, $dest or die phrase('apply_update_mod.cannot_update_name_error', name => display_name($name), error => $!) . "\n";
                push @undo, [ $dest, $from ];
            }
            # Settings stay. Do not move package config over an existing config folder.
            my $cfg_from = "$src/config/$name";
            my $cfg_dest = "$base/config/$name";
            if (-e $cfg_from && !-l $cfg_from && !-e $cfg_dest && !-l $cfg_dest) {
                my $parent = "$base/config";
                make_mod_folder($parent);
                rename $cfg_from, $cfg_dest or die phrase('apply_update_mod.cannot_install_config_for_name_error', name => display_name($name), error => $!) . "\n";
                push @undo, [ $cfg_dest, $cfg_from ];
            }
        }
        1;
    };
    if (!$ok) {
        my $err = $@;
        for my $pair (reverse @undo) {
            my ($now, $was) = @$pair;
            rename $now, $was if -e $now && !-e $was;
        }
        die $err;
    }
    return { plan => $plan, moved => scalar @undo };
}

# Plans removal of an installed mod and every installed mod that needs it, including disabled (MOD-11).
# Settings stay. Suggests orphaned needed mods but never includes them in the remove set.
sub plan_remove_mods {
    my (%args) = @_;
    die phrase('shared.close_hades_ii_before_you_remove_mods') . "\n" if game_running();
    my $mod = $args{mod} or die phrase('plan_remove_mods.plan_remove_mods_needs_a_mod') . "\n";
    die phrase('plan_remove_mods.hell2modding_is_provided_by_h2macos_it_is_3') . "\n" if is_hell2modding($mod);
    my $root = $args{root} or die phrase('plan_remove_mods.plan_remove_mods_needs_a_mods_root') . "\n";
    my $installed = $args{mods} || {};
    my $records = $args{records} || {};
    my $status = $installed->{$mod};
    die phrase('shared.name_is_not_installed', name => display_name($mod)) . "\n" unless $status;
    die phrase('plan_remove_mods.name_needs_attention_before_removal_status_problem', name => display_name($mod), status_problem => scalar(status_problem($status))) . "\n"
        if status_problem($status);

    my %needs_of;
    my $needs = sub {
        my ($name) = @_;
        return $needs_of{$name} ||= mod_needs($root, $name, $installed->{$name}, $records->{$name});
    };

    my %needed_by;
    for my $name (grep { $installed->{$_} && !status_problem($installed->{$_}) } sort keys %$installed) {
        for my $need (keys %{ $needs->($name) }) {
            push @{ $needed_by{$need} }, $name;
        }
    }

    my %remove = ($mod => 1);
    my @todo = ($mod);
    while (defined(my $name = shift @todo)) {
        for my $dep (@{ $needed_by{$name} || [] }) {
            next if $remove{$dep}++;
            my $st = $installed->{$dep};
            die phrase('plan_remove_mods.name_needs_attention_before_removal_status_problem', name => display_name($dep), status_problem => scalar(status_problem($st))) . "\n"
                if status_problem($st);
            push @todo, $dep;
        }
    }

    my @remove = sort { lc $a cmp lc $b || $a cmp $b } keys %remove;

    # Orphaned dependencies of the remove set: still installed, not removed, and nothing remaining needs them.
    my %candidates;
    for my $name (@remove) {
        $candidates{$_} = 1 for keys %{ $needs->($name) };
    }
    my %still_needed;
    for my $name (grep { $installed->{$_} && !$remove{$_} } keys %$installed) {
        next if status_problem($installed->{$name});
        $still_needed{$_} = 1 for keys %{ $needs->($name) };
    }
    my @suggest = sort { lc $a cmp lc $b || $a cmp $b }
        grep { $installed->{$_} && !$remove{$_} && !$still_needed{$_} } keys %candidates;

    return {
        mod => $mod,
        remove => \@remove,
        suggest => \@suggest,
        keep_settings => 1,
        keep => [phrase('plan_remove_mods.settings_in_config'), phrase('screen.copies'), phrase('shared.saves_and_backups'), 'Hell2Pomegranate'],
    };
}

# Moves plugins and plugins_data for each mod in the plan aside, then deletes the aside folders on success.
# Config stays. On failure, earlier moves are undone.
sub apply_remove_mods {
    my (%args) = @_;
    my $plan = $args{plan} or die phrase('apply_remove_mods.apply_remove_mods_needs_a_plan') . "\n";
    my $root = $args{root} or die phrase('apply_remove_mods.apply_remove_mods_needs_a_mods_root') . "\n";
    my $data_root = $args{data_root};
    my $installed = $args{mods} || inspect_mods($root);
    die phrase('shared.close_hades_ii_before_you_remove_mods') . "\n" if game_running();

    if (($args{save_copy} // 1) && $data_root) {
        for my $name (@{ $plan->{remove} }) {
            my $status = $installed->{$name} || next;
            next if status_problem($status);
            my %paths = mod_paths($root, $name, $status);
            next unless %paths;
            my $files = hash_files(\%paths);
            my $record = ($args{records} || {})->{$name} || { source => 'existing', files => {} };
            my $comparison = compare_files($record, $files);
            my ($version) = record_version(($args{records} || {})->{$name});
            my $copy_plan = plan_mod_copies(
                action => 'remove',
                comparison => $comparison,
                mod => $name,
                version => $version || 'unknown',
            );
            save_mod_copy($data_root, $copy_plan, \%paths, $files) if @{ $copy_plan->{save} || [] };
        }
    }

    my $aside_root = $args{aside};
    if (!$aside_root) {
        if ($data_root) {
            private_folder("$data_root/staging");
            $aside_root = "$data_root/staging/remove-" . $$ . '-' . int(Time::HiRes::time() * 1000);
        }
        else {
            $aside_root = "$root/.h2macmods-remove-aside";
        }
        if (!-d $aside_root && !mkdir $aside_root, 0700) {
            die phrase('shared.cannot_make_path_error', path => $aside_root, error => $!) . "\n" unless $!{EEXIST};
        }
    }

    my @undo;
    my @asides;
    my $ok = eval {
        for my $name (@{ $plan->{remove} }) {
            my $status = $installed->{$name};
            die phrase('apply_remove_mods.name_is_not_installed_now', name => display_name($name)) . "\n" unless $status;
            die phrase('apply_remove_mods.refusing_to_remove_a_link_shaped_status', name => display_name($name)) . "\n"
                if status_problem($status);
            my $base = $status eq 'off' ? "$root/disabled" : $root;
            for my $part (qw(plugins plugins_data)) {
                my $path = "$base/$part/$name";
                next unless -e $path || -l $path;
                die phrase('shared.refusing_to_remove_a_link_path', path => $path) . "\n" if -l $path;
                die phrase('apply_remove_mods.not_a_folder_path', path => $path) . "\n" unless -d $path;
                my $aside = "$aside_root/$part-$name";
                die phrase('shared.aside_path_already_exists_aside', aside => $aside) . "\n" if -e $aside || -l $aside;
                my $parent = File::Basename::dirname($aside);
                make_mod_folder($parent);
                rename $path, $aside or die phrase('remove_h2macmods.cannot_remove_path_error', path => display_name($name), error => $!) . "\n";
                push @undo, [ $aside, $path ];
                push @asides, $aside;
            }
        }
        1;
    };
    if (!$ok) {
        my $err = $@;
        for my $pair (reverse @undo) {
            my ($now, $was) = @$pair;
            rename $now, $was if -e $now && !-e $was;
        }
        die $err;
    }
    for my $aside (@asides) {
        eval { remove_folder($aside_root, $aside) };
    }
    return { plan => $plan, removed => scalar @asides };
}

# Returns what an installed mod needs, as Namespace-Name => the lowest version. Installed manifests can leave some
# out, so this includes what's in its record too, unless a different version was installed outside the app.
# h2macos takes Hell2Modding's place.
sub mod_needs {
    my ($root, $name, $status, $record) = @_;
    my $folder = ($status eq 'off' ? "$root/disabled" : $root) . "/plugins/$name";
    my @needs  = dependencies($folder);
    push @needs, @{ $record->{needs} } if $record && is_package_source($record->{source}) && !$record->{found} && ref $record->{needs} eq 'ARRAY';
    my %needs;
    for my $text (@needs) {
        my ($need, $version) = is_text($text) ? $text =~ /\A([^-]+-[^-]+)-([^-]+)\z/ : ();
        next if !defined $need || $need eq 'Hell2Modding-Hell2Modding' || $need eq $name;
        utf8::encode($need) if utf8::is_utf8($need);    # folder names are bytes
        my $old = $needs{$need};
        $needs{$need} = $version if !defined $old || (parse_version($old) && parse_version($version) && compare_versions($version, $old) > 0);
    }
    return \%needs;
}

# Returns what a mod's own manifest says it needs, such as Namespace-Name-1.0.0. The loader uses this too, because
# the latest version on Thunderstore may need different mods.
sub dependencies {
    my ($folder) = @_;
    my $manifest = read_manifest($folder) or return;
    my $needs = $manifest->{dependencies};
    return grep { is_text($_) && /\A[^-]+-[^-]+-[^-]+\z/ } ref $needs eq 'ARRAY' ? @$needs : ();
}

# Returns an installed mod's manifest, or undef if it doesn't have one.
sub read_manifest {
    my ($folder) = @_;
    open my $file, '<:raw', "$folder/manifest.json" or do {
        return if $!{ENOENT};
        die phrase('read_manifest.cannot_read_folder_manifest_json_error', folder => $folder, error => $!) . "\n";
    };
    die phrase('read_manifest.cannot_read_folder_manifest_json', folder => $folder) . "\n" unless -f $file && -s _ < 1024 * 1024;
    my $json = do { local $/; <$file> };
    $json = '' unless defined $json;
    $json =~ s/^\xEF\xBB\xBF//;
    my $manifest = eval { JSON::PP->new->utf8->relaxed->decode($json) };
    die phrase('read_manifest.cannot_read_the_dependencies_in_folder_manifest', folder => $folder) . "\n" unless ref $manifest eq 'HASH';
    return $manifest;
}

