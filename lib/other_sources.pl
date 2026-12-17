# ---- Mods from other sources, in dev mode: no terminal code here ----

# In dev mode, a user can install a mod that is not from Thunderstore (MOD-08, MOD-12). The source is a zip file on
# the Mac, a GitHub release, or a GitHub Actions artifact. Each source gives one Thunderstore package, and the package gets all the checks that a Thunderstore
# download gets (PKG-01 to PKG-03). The zip never goes in the package cache and never comes from it, because a
# version from a different source can have different files than the same version on Thunderstore. Only call the
# slow functions in a task.

our $SOURCE_MAX = 2 * 1024 * 1024 * 1024;    # the most bytes in one zip, the same as a package download

my %OTHER_SOURCES = map { $_ => 1 } qw(file github_release github_artifact);

# True for the record sources of a mod from a different source.
sub is_other_source {
    my ($source) = @_;
    return is_text($source) && $OTHER_SOURCES{$source} ? 1 : 0;
}

# True if the app installed the mod from a package, so its record lists the files of that package.
sub is_package_source {
    my ($source) = @_;
    return is_text($source) && ($source eq 'thunderstore' || $OTHER_SOURCES{$source}) ? 1 : 0;
}

# Reads the text from the box: the path of a zip file, or a GitHub address (see read_github_address). Returns
# { kind => 'file', path } for a file. Dies with the reason.
# Terminal adds a backslash before a space or special character in a dropped path. A path copied from a shell can
# have them too. They are removed only if the text is not the path of a file, so a typed path with spaces and no
# backslashes also operates.
sub read_source_text {
    my ($text, $home) = @_;
    $text = '' unless is_text($text);
    $text =~ s/\A\s+|\s+\z//g;
    $text = $1 if $text =~ /\A'(.*)'\z/s || $text =~ /\A"(.*)"\z/s;
    $text =~ s/\A\s+|\s+\z//g;
    die phrase('other_source.give_the_path_of_a_zip_file') . "\n" unless length $text;
    return read_github_address($text) if $text =~ m{\A[a-z]+://}i;
    die phrase('other_source.a_path_must_start_with') . "\n" unless $text =~ m{\A(?:/|~/)};
    $text =~ s{\A~/}{$home/};
    my @tries = ($text);
    (my $plain = $text) =~ s/\\(.)/$1/gs;
    push @tries, $plain if $plain ne $text;
    my ($path) = grep { lstat $_ } @tries;
    die phrase('other_source.there_is_no_file_at_path', path => display_name($plain)) . "\n" unless defined $path;
    return { kind => 'file', path => $path };
}

# Dies unless $path is a real file. A folder gets a message that tells the user what to give in its place.
sub check_source_path {
    my ($path) = @_;
    my @info = lstat $path or die phrase('other_source.there_is_no_file_at_path', path => display_name($path)) . "\n";
    die phrase('other_source.path_is_a_link', path => display_name($path)) . "\n" if -l _;
    if (-d _) {
        die phrase('other_source.path_is_an_unzipped_package', path => display_name($path)) . "\n"
            if lstat "$path/manifest.json" and -f _;
        die phrase('other_source.path_is_a_folder', path => display_name($path)) . "\n";
    }
    die phrase('other_source.path_is_not_a_file', path => display_name($path)) . "\n" unless -f _;
    die phrase('other_source.the_zip_file_is_too_large') . "\n" if $info[7] > $SOURCE_MAX;
    return $info[7];
}

# Returns (Namespace-Name, version, Name) if $name is a package name that the app can save, or an empty list.
sub package_name_parts {
    my ($name) = @_;
    return () unless is_text($name);
    my ($namespace, $short, $version) = $name =~ /\A([A-Za-z0-9_]+)-([A-Za-z0-9_]+)-([0-9A-Za-z][0-9A-Za-z._+-]*)\.zip\z/
        or return ();
    my $mod = "$namespace-$short";
    return () unless eval { package_zip_name($mod, $version) eq $name };
    return ($mod, $version, $short);
}

# macOS or a browser can add a number to the name of a downloaded file, such as "A-B-1.0.0 2.zip" or
# "A-B-1.0.0 (1).zip". This removes one of them.
sub remove_copy_number {
    my ($name) = @_;
    $name =~ s/(?: [0-9]+| \([0-9]+\))(?=\.zip\z)//;
    return $name;
}

# A GitHub Actions artifact is a zip that GitHub makes around the uploaded files. The Thunderstore workflow uploads
# the package zip, so a downloaded artifact is a zip in a zip. If the zip at $zip has exactly one entry, and the entry
# is a file with a package name, this reads the entry into $folder and uses it as the package. The name of the outer
# file then has no effect. Otherwise $zip is the package, and $name (without a copy number) is its name. Only one
# level is unwrapped. Both zips get all the checks of open_zip and read_entry.
# Returns { path, size, name, mod, version, short, wrapper => the outer name if there was one }.
sub unwrap_package {
    my ($zip, $name, $folder) = @_;
    my $outer = open_zip($zip, -s $zip);
    my @entries = @{ $outer->{entries} };
    my %package;
    if (@entries == 1 && !$entries[0]{folder} && package_name_parts($entries[0]{name})) {
        my $entry = $entries[0];
        die phrase('other_source.the_package_in_the_zip_file_is') . "\n" if $entry->{size} > $SOURCE_MAX;
        my $path = "$folder/package.zip";
        sysopen my $file, $path, Fcntl::O_WRONLY() | Fcntl::O_CREAT() | Fcntl::O_EXCL() | Fcntl::O_NOFOLLOW(), 0600
            or die phrase('shared.cannot_save_path_error', path => $path, error => $!) . "\n";
        binmode $file;
        my $ok = eval {
            read_entry($outer, $entry, sub {
                eval { write_all($file, $_[0]); 1 } or die phrase('shared.cannot_save_path_error', path => $path, error => $@);
            });
            close $file or die phrase('shared.cannot_save_path_error', path => $path, error => $!) . "\n";
            1;
        };
        if (!$ok) {
            my $error = $@;
            unlink $path;
            die $error;
        }
        my $inner = open_zip($path, -s $path);
        my @inside = @{ $inner->{entries} };
        die phrase('other_source.the_package_is_in_more_than_one') . "\n"
            if @inside == 1 && !$inside[0]{folder} && package_name_parts($inside[0]{name});
        %package = (path => $path, size => -s $path, name => $entry->{name}, wrapper => $name);
    }
    else {
        %package = (path => $zip, size => -s $zip, name => remove_copy_number($name));
    }
    my ($mod, $version, $short) = package_name_parts($package{name});
    die phrase('other_source.name_is_not_a_thunderstore_package', name => clean(display_name($package{name}))) . "\n"
        unless defined $mod;
    return { %package, mod => $mod, version => $version, short => $short };
}

# Checks the package in the zip at $args{zip}, which is a private copy in $args{folder}. $args{name} is the file
# name that the user knows. prepare_package does all the package checks, and the manifest must agree with the
# package name. The unpacked check folder is removed after. Returns what the plan and the install need.
sub check_source_package {
    my (%args) = @_;
    my $folder = $args{folder};
    my $package = unwrap_package($args{zip}, $args{name}, $folder);
    my $check = "$folder/check";
    my $prepared = prepare_package($package->{path}, $package->{size}, $package->{mod}, $check, $args{report});
    remove_folder($folder, $check);
    my $manifest = $prepared->{package};
    die phrase('other_source.the_manifest_does_not_agree',
        manifest => clean("$manifest->{name} $manifest->{version_number}"), name => clean(display_name($package->{name}))) . "\n"
        unless $manifest->{name} eq $package->{short} && $manifest->{version_number} eq $package->{version};
    my %from = (%{ $args{from} || {} }, sha256 => hash_source_zip($package->{path}));
    $from{inner} = $package->{name} if defined $package->{wrapper};
    return {
        mod          => $package->{mod},
        name         => $package->{name},
        version      => $package->{version},
        zip          => $package->{path},
        zip_size     => $package->{size},
        dependencies => $manifest->{dependencies},
        source       => $args{source},
        from         => \%from,
    };
}

sub hash_source_zip {
    my ($path) = @_;
    sysopen my $file, $path, Fcntl::O_RDONLY() | Fcntl::O_NOFOLLOW() | Fcntl::O_NONBLOCK()
        or die phrase('shared.cannot_read_path_error', path => $path, error => $!) . "\n";
    binmode $file;
    die phrase('shared.cannot_read_path_it_is_not_a', path => $path) . "\n" unless -f $file;
    return Digest::SHA->new(256)->addfile($file)->hexdigest;
}

# The check for a zip file on the Mac. The file is copied into $args{folder} first, and the checks use only the
# copy. The original is not read again.
sub check_source_file {
    my (%args) = @_;
    my $path = $args{path};
    check_source_path($path);
    my $name = File::Basename::basename($path);
    my $copy = "$args{folder}/source.zip";
    copy_private_bytes($path, $copy, $SOURCE_MAX);
    return check_source_package(
        zip => $copy, name => $name, folder => $args{folder}, report => $args{report},
        source => 'file', from => { file => $name },
    );
}

# Dies unless the zip of a step is still the one that the check accepted. It is in a download folder of the app.
sub take_source_zip {
    my ($data_root, $step) = @_;
    my $zip = $step->{zip};
    die phrase('other_source.the_package_changed_after_the_check') . "\n"
        unless is_text($zip) && index($zip, "$data_root/downloads/") == 0 && $zip !~ m{/\.\.?(?:/|\z)};
    my @info = lstat $zip or die phrase('shared.the_package_file_is_missing') . "\n";
    die phrase('take_package_zip.the_package_file_is_not_a_file') . "\n" if -l _ || !-f _;
    die phrase('other_source.the_package_changed_after_the_check') . "\n"
        unless $info[7] == ($step->{zip_size} // -1) && hash_source_zip($zip) eq (($step->{from} || {})->{sha256} // '');
    return ($zip, $info[7]);
}

# Plans the install of a checked package from a different source (MOD-12). $args{info} is from check_source_package.
# The needed mods come from Thunderstore, as in plan_install_mods. If the mod is installed, the plan is an update of
# it, so the COPY rules apply and it stays enabled or disabled. %args also has packages, mods, records, compatibility.
sub plan_source_install {
    my (%args) = @_;
    die phrase('shared.close_hades_ii_before_you_install_mods') . "\n" if game_running();
    my $info = $args{info};
    my $mod = $info->{mod};
    die phrase('shared.hell2modding_is_provided_by_h2macos_it_is') . "\n" if is_hell2modding($mod);
    my $installed = $args{mods} || {};
    my $records = $args{records} || {};
    my $status = $installed->{$mod};
    die phrase('plan_update_mod.name_needs_attention_before_an_update_status', name => display_name($mod), status_problem => scalar(status_problem($status))) . "\n"
        if $status && status_problem($status);

    my %needs;
    for my $dep (@{ $info->{dependencies} || [] }) {
        my ($need, $min) = is_text($dep) ? $dep =~ /\A([A-Za-z0-9_]+-[A-Za-z0-9_]+)-(.+)\z/ : ();
        next if !defined $need || $need eq $mod;
        my $old = $needs{$need};
        $needs{$need} = $min if !defined $old || (parse_version($old) && parse_version($min) && compare_versions($min, $old) > 0);
    }
    my $needed = plan_install_mods(
        needs => \%needs, packages => $args{packages}, mods => $installed, records => $records,
        compatibility => $args{compatibility},
    );

    my ($from_version) = record_version($records->{$mod});
    $from_version = '' unless defined $from_version;
    my @warnings = @{ $needed->{warnings} };
    if ($status) {
        push @warnings, phrase('other_source.version_is_older_than_the_installed', version => $info->{version}, installed => $from_version)
            if parse_version($from_version) && parse_version($info->{version}) && compare_versions($info->{version}, $from_version) < 0;
        push @warnings, phrase('other_source.the_installed_version_is_from_thunderstore')
            if (($records->{$mod} || {})->{source} || '') eq 'thunderstore';
    }
    # A needed mod can need this mod too. The package from the different source takes the place of that step.
    my @steps = grep { $_->{mod} ne $mod } @{ $needed->{steps} };
    push @steps, {
        mod => $mod, action => $status ? 'update' : 'install', version => $info->{version},
        size => 0, zip_size => $info->{zip_size}, download_url => '', label => display_name($mod),
        zip => $info->{zip}, source => $info->{source}, from => $info->{from},
    };
    return {
        mod          => $mod,
        source       => $info->{source},
        from         => $info->{from},
        replace      => $status ? 1 : 0,
        from_version => $from_version,
        to_version   => $info->{version},
        enabled      => ($status || '') eq 'off' ? 0 : 1,
        status       => $status,
        steps        => \@steps,
        order        => [map { $_->{mod} } @steps],
        bytes        => $needed->{bytes},
        warnings     => \@warnings,
        ask_enable   => $needed->{ask_enable},
        missing      => $needed->{missing},
        needs_loader => $needed->{needs_loader},
        keep         => $needed->{keep},
    };
}

# One line that tells where a mod came from, for the mod card and the question. $source is the record source, and
# $from has the details. Empty for a mod from Thunderstore or a mod that was there before.
sub source_text {
    my ($source, $from) = @_;
    return '' unless is_other_source($source);
    $from = {} unless ref $from eq 'HASH';
    my %text = map { $_ => clean(display_name($from->{$_} // '')) } qw(file inner address asset artifact);
    return phrase('other_source.source_the_github_artifact', artifact => $text{artifact}, address => $text{address})
        if $source eq 'github_artifact';
    return phrase('other_source.source_asset_from_the_github_release', asset => $text{asset}, address => $text{address})
        if $source eq 'github_release';
    return phrase('other_source.source_inner_in_the_file', inner => $text{inner}, file => $text{file}) if length $text{inner};
    return phrase('other_source.source_the_file', file => $text{file});
}

# ---- GitHub ----

my $GITHUB_OWNER = qr/[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})/;
my $GITHUB_REPO  = qr/(?!\.\.?\/)[A-Za-z0-9._-]{1,100}/;
my $GITHUB_TAG   = qr/[A-Za-z0-9][A-Za-z0-9._+-]{0,99}/;

# Accepts only https://github.com/OWNER/REPO/releases/tag/TAG and https://github.com/OWNER/REPO/actions/runs/RUN_ID.
# Each part is checked here, before the app uses it in a request. Returns { kind => 'github_release', owner, repo,
# tag, address } or { kind => 'github_artifact', owner, repo, run, address }.
sub read_github_address {
    my ($text) = @_;
    if (my ($owner, $repo, $tag) = $text =~ m{\Ahttps://github\.com/($GITHUB_OWNER)/($GITHUB_REPO)/releases/tag/($GITHUB_TAG)\z}) {
        return { kind => 'github_release', owner => $owner, repo => $repo, tag => $tag, address => $text };
    }
    if (my ($owner, $repo, $run) = $text =~ m{\Ahttps://github\.com/($GITHUB_OWNER)/($GITHUB_REPO)/actions/runs/([1-9][0-9]{0,19})\z}) {
        return { kind => 'github_artifact', owner => $owner, repo => $repo, run => $run, address => $text };
    }
    die phrase('other_source.the_address_is_not_correct') . "\n";
}

# Reads JSON from the GitHub API. It is small, so the limit is small too.
sub fetch_github_json {
    my ($url, $what, %options) = @_;
    my $bytes = fetch_text($url, what => $what, max => 4 * 1024 * 1024, seconds => 60,
        headers => ['Accept: application/vnd.github+json', 'X-GitHub-Api-Version: 2022-11-28'], %options);
    my $data = eval { JSON::PP->new->utf8->decode($bytes) };
    die phrase('other_source.github_sent_data_that_is_not_correct') . "\n" unless ref $data eq 'HASH';
    return $data;
}

# The digest in GitHub data, as a SHA-256 in lowercase hex, or undef if there is none.
sub github_digest {
    my ($digest) = @_;
    return is_text($digest) && $digest =~ /\Asha256:([0-9A-Fa-f]{64})\z/ ? lc $1 : undef;
}

# GitHub sends artifacts only to a user who is logged in, also for a public repository. The app uses the token of
# the gh command. It looks for gh only in these places, not in PATH. A Homebrew gh is a link into its Cellar, so the
# real file must be inside the same folder as bin.
our @GH_PATHS = ('/opt/homebrew/bin/gh', '/usr/local/bin/gh');

# The real path of gh, or undef. It must be a file that only its owner can change, and the owner must be root or
# the user.
sub find_gh {
    for my $path (@GH_PATHS) {
        next unless lstat $path;
        my $real = Cwd::realpath($path) or next;
        my $top = File::Basename::dirname(File::Basename::dirname($path));
        next unless index($real, "$top/") == 0;
        my @info = lstat $real or next;
        next unless -f _ && -x _ && !($info[2] & 022) && ($info[4] == 0 || $info[4] == $>);
        return $real;
    }
    return undef;
}

# Gets the token from gh auth token. It is only in memory: it is not saved, logged, or shown. Get it in a task, so
# it never goes to the main process of the app.
sub github_token {
    my $gh = find_gh() or die phrase('other_source.install_gh_to_use_an_artifact') . "\n";
    my $pid = open my $out, '-|', $gh, 'auth', 'token', '--hostname', 'github.com';
    die phrase('other_source.gh_did_not_start') . "\n" unless $pid;
    my $token = '';
    while (length $token <= 4096) {
        my $count = sysread $out, $token, 4096, length $token;
        next if !defined $count && $!{EINTR};
        last unless $count;
    }
    close $out;
    my $ok = !$?;
    $token =~ s/\s+\z//;
    die phrase('other_source.log_in_with_gh_auth_login') . "\n" unless $ok && $token =~ /\A[A-Za-z0-9_]{1,255}\z/;
    return $token;
}

# The packages that a source has: a list of { name, url, size, digest }. Only an item with a package name is used.
# A release asset has an exact size, and an artifact has only a limit. Dies if there is none. Get the list in a
# task, because it uses the network.
sub source_choices {
    my ($source) = @_;
    return artifact_choices($source) if $source->{kind} eq 'github_artifact';
    my $data = fetch_github_json(
        "https://api.github.com/repos/$source->{owner}/$source->{repo}/releases/tags/$source->{tag}",
        phrase('other_source.the_github_release'));
    my @items;
    for my $asset (ref $data->{assets} eq 'ARRAY' ? @{ $data->{assets} } : ()) {
        next unless ref $asset eq 'HASH' && package_name_parts($asset->{name});
        my ($url, $size) = @$asset{qw(browser_download_url size)};
        # Redirects go to a GitHub file server, and fetch permits only HTTPS.
        next unless is_text($url) && $url =~ m{\Ahttps://github\.com/[!-~]+\z};
        next unless is_text($size) && $size =~ /\A[1-9][0-9]{0,11}\z/;
        push @items, { name => $asset->{name}, url => $url, size => 0 + $size, digest => github_digest($asset->{digest}) };
    }
    die phrase('other_source.the_release_has_no_thunderstore_package') . "\n" unless @items;
    return [sort { $a->{name} cmp $b->{name} } @items];
}

# The artifacts of a run that are not expired and have a package name. If all are expired, it says so.
sub artifact_choices {
    my ($source) = @_;
    my $token = github_token();
    my $data = fetch_github_json(
        "https://api.github.com/repos/$source->{owner}/$source->{repo}/actions/runs/$source->{run}/artifacts?per_page=100",
        phrase('other_source.the_list_of_artifacts'), token => $token);
    my ($expired, @items) = (0);
    for my $artifact (ref $data->{artifacts} eq 'ARRAY' ? @{ $data->{artifacts} } : ()) {
        next unless ref $artifact eq 'HASH' && package_name_parts($artifact->{name});
        if ($artifact->{expired}) {
            $expired++;
            next;
        }
        my ($url, $size) = @$artifact{qw(archive_download_url size_in_bytes)};
        next unless is_text($url) && $url =~ m{\Ahttps://api\.github\.com/repos/\Q$source->{owner}\E/\Q$source->{repo}\E/actions/artifacts/[0-9]{1,20}/zip\z}i;
        next unless is_text($size) && $size =~ /\A[1-9][0-9]{0,11}\z/;
        push @items, { name => $artifact->{name}, url => $url, max => 0 + $size, digest => github_digest($artifact->{digest}) };
    }
    die phrase('other_source.all_the_artifacts_are_expired') . "\n" if !@items && $expired;
    die phrase('other_source.the_run_has_no_thunderstore_package') . "\n" unless @items;
    return [sort { $a->{name} cmp $b->{name} } @items];
}

# Downloads one item from source_choices into $args{folder}, and then checks it as check_source_file does. A
# downloaded artifact is usually a wrapper. If upload-artifact used archive: false, it is the package itself.
# unwrap_package accepts both. The package name must agree with the artifact name.
sub check_source_download {
    my (%args) = @_;
    my ($source, $item, $folder) = @args{qw(source item folder)};
    my $artifact = $source->{kind} eq 'github_artifact';
    my $zip = "$folder/source.zip";
    fetch_file($item->{url}, $zip,
        what    => phrase('take_package_zip.the_package'),
        max     => $artifact && $item->{max} < $SOURCE_MAX ? $item->{max} : $SOURCE_MAX,
        seconds => 600,
        ($artifact ? (token => github_token()) : (size => $item->{size})),
        report  => $args{report},
    );
    my @info = lstat $zip or die phrase('shared.the_package_file_is_missing') . "\n";
    die phrase('take_package_zip.the_package_file_is_not_a_file') . "\n" if -l _ || !-f _;
    die phrase('other_source.the_size_of_the_download_does_not_agree') . "\n" if !$artifact && $info[7] != $item->{size};
    die phrase('other_source.the_sha_256_of_the_download_does_not_agree') . "\n"
        if defined $item->{digest} && hash_source_zip($zip) ne $item->{digest};
    my $info = check_source_package(
        zip => $zip, name => $item->{name}, folder => $folder, report => $args{report}, source => $source->{kind},
        from => { address => $source->{address}, ($artifact ? (artifact => $item->{name}) : (asset => $item->{name})) },
    );
    die phrase('other_source.the_package_name_does_not_agree', package => clean(display_name($info->{name})), artifact => clean(display_name($item->{name}))) . "\n"
        if $artifact && $info->{name} ne $item->{name};
    return $info;
}
