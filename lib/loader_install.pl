# ---- Install Hell2Pomegranate with the first mod that needs it: no terminal code here ----

my $LOADER_FILE = 'libsdkencryptedappticket.dylib';

# Whether this app version can use a release that needs $min. A copy from the repository can use all of them.
sub app_meets_version {
    my ($min, $app_version) = @_;
    return 1 unless is_text($min) && length $min;
    return 1 if ($app_version || '') =~ /-dev\z/;
    return parse_version($min) && parse_version($app_version) && compare_versions($app_version, $min) >= 0 ? 1 : 0;
}

# The newest final Hell2Pomegranate release in the signed list that this app can use. Its download must be the
# library file itself. Dies if there is none.
sub select_loader_release {
    my ($tested, $app_version) = @_;
    die phrase('select_loader_release.the_app_does_not_have_the_signed') . "\n"
        unless $tested && ref $tested->{releases} eq 'ARRAY';
    my @usable = grep {
        ref $_ eq 'HASH' && ($_->{type} || '') eq 'final' && !$_->{bad}
            && is_text($_->{version}) && parse_version($_->{version})
            && is_text($_->{dylib_sha256}) && $_->{dylib_sha256} =~ /\A[0-9a-f]{64}\z/
            && ($_->{sha256} || '') eq $_->{dylib_sha256}
            && is_text($_->{url}) && $_->{url} =~ m{\Ahttps://}
            && defined $_->{size} && $_->{size} =~ /\A[1-9][0-9]*\z/
            && app_meets_version($_->{min_h2macmods}, $app_version)
    } @{ $tested->{releases} };
    my ($newest) = sort { compare_versions($b->{version}, $a->{version}) } @usable;
    die phrase('select_loader_release.there_is_no_hell2pomegranate_release_that') . "\n" unless $newest;
    return $newest;
}

# The private folder that keeps the checked file of one release.
sub loader_release_folder {
    my ($data_root, $version) = @_;
    die phrase('select_loader_release.there_is_no_hell2pomegranate_release_that') . "\n"
        unless is_text($version) && parse_version($version);
    private_folder($data_root);
    private_folder("$data_root/loader-releases");
    return private_folder("$data_root/loader-releases/$version");
}

# Gets the checked Hell2Pomegranate file for a release, and returns its path. The app keeps one checked copy of
# each version, so it does not download the same file again. It never replaces a saved file.
sub get_loader_file {
    my (%args) = @_;
    my ($data_root, $release) = @args{qw(data_root release)};
    my $folder = loader_release_folder($data_root, $release->{version});
    my $path = "$folder/$LOADER_FILE";
    if (defined file_id($path)) {
        my $have = eval { hash_library_file($path) };
        return $path if $have && $have->{sha256} eq $release->{dylib_sha256} && $have->{size} == $release->{size};
        die phrase('get_loader_file.the_saved_file_is_not_correct', path => $path) . "\n";
    }
    my $download = new_download_folder($data_root);
    my $ok = eval {
        my $file = fetch_file($release->{url}, "$download/$LOADER_FILE",
            what    => 'Hell2Pomegranate',
            max     => $release->{size},
            size    => 0 + $release->{size},
            seconds => 600,
            report  => $args{report},
        );
        my $hash = hash_library_file($file);
        die phrase('get_loader_file.the_downloaded_file_is_not_correct') . "\n"
            unless $hash->{size} == $release->{size} && $hash->{sha256} eq $release->{dylib_sha256};
        my $signature = library_signature_status($file);
        die phrase('get_loader_file.the_signature_of_the_downloaded_file') . "\n" unless $signature eq 'ok';
        copy_library_file($file, $path);
        save_private_json("$folder/release.json", {
            version => $release->{version}, dylib_sha256 => $release->{dylib_sha256},
            size => $release->{size}, url => $release->{url}, commit => $release->{commit},
        });
        1;
    };
    my $error = $@;
    eval { remove_download_folder($data_root, $download) };
    die $error if !$ok;
    return $path;
}

# Writes a new private JSON file. It never replaces a file.
sub save_private_json {
    my ($path, $data) = @_;
    my $json = JSON::PP->new->utf8->canonical->pretty->encode($data);
    sysopen my $out, $path, Fcntl::O_WRONLY() | Fcntl::O_CREAT() | Fcntl::O_EXCL() | Fcntl::O_NOFOLLOW(), 0600
        or die phrase('shared.cannot_make_path_error', path => $path, error => $!) . "\n";
    binmode $out;
    write_all($out, $json);
    close $out or die phrase('copy_library_file.cannot_finish_to_error', to => $path, error => $!) . "\n";
}

# Installs, reinstalls, or removes Hell2Pomegranate (action, install by default). It runs in a task.
# $loader is from loader_plan. Remove needs no release.
# It dies with the reason if Hell2Pomegranate is not installed at the end.
sub install_loader {
    my (%args) = @_;
    my ($data_root, $loader) = @args{qw(data_root loader)};
    my $action = $args{action} || 'install';
    my $file = $action eq 'remove' ? undef
        : get_loader_file(data_root => $data_root, release => $loader->{release}, report => $args{report});
    my $plan = plan_library_change(
        action => $action, game => $loader->{game}, data_root => $data_root,
        tested => $loader->{tested}, new_dylib => $file, local_dylib_sha256 => local_dylib_sha256(), wait => 10,
    );
    my $result = eval { run_change($plan->{where}, %$plan) };
    if (!$result) {
        my $error = $@;
        # The change never started, so its staging folder has only its own copies. Keep the folder if a saved
        # change uses it, or if the app cannot tell.
        my $open = eval { open_change($data_root) };
        my $used = $@ || ($open && ($open->{staging} || '') eq $plan->{staging});
        my $top = $used ? undef : eval { library_staging_top($data_root, $plan->{where}{library_root}) };
        eval { remove_folder($top, $plan->{staging}) } if $top && -d $plan->{staging} && !-l $plan->{staging};
        die $error;
    }
    return $result if $result->{status} eq 'complete';
    die phrase($action eq 'remove' ? 'install_loader.the_app_did_not_remove_hell2pomegranate' : 'install_loader.the_app_did_not_install_hell2pomegranate',
        reason => describe_result($result)) . "\n";
}

