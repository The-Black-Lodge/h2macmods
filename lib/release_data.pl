# ---- Signed release data: no terminal code here ----

# h2-workspace notes/h2macmods/release-data.md explains the format and its limits. Keep them the same.

my $SIGNED_START = "H2-SIGNED-1\n";
my %PROJECTS     = map { $_ => 1 } qw(h2macmods hell2pomegranate);
my $MAX_SIGNED   = 8 * 1024 * 1024;
my $MAX_RELEASES = 1000;
my $MAX_DOWNLOAD = 256 * 1024 * 1024;

# Checks the signature, then returns the signed bytes. It doesn't read them first. It dies unless one of the
# release keys signed them for this project. There's no way to skip this.
sub check_signature {
    my ($bytes, $project) = @_;
    die phrase('check_signature.the_project_name_is_not_correct') . "\n" unless $PROJECTS{$project};
    die phrase('check_signature.this_copy_of_h2macmods_does_not_have') . "\n" unless @RELEASE_KEYS;
    die phrase('check_signature.the_release_keys_in_this_copy_of') . "\n"
        if grep { !/\Assh-ed25519 [A-Za-z0-9+\/]{60,100}={0,2}\z/ } @RELEASE_KEYS;
    die phrase('check_signature.the_signed_data_is_too_large') . "\n" if length $bytes > $MAX_SIGNED;
    my ($signature, $data) = $bytes =~ /\A\Q$SIGNED_START\E(-----BEGIN SSH SIGNATURE-----\n[A-Za-z0-9+\/=\n]{1,2000}-----END SSH SIGNATURE-----\n)(.*)\z/s
        or die phrase('check_signature.the_signed_data_is_not_complete') . "\n";

    # ssh-keygen needs files for these. They're all public.
    my $folder = new_download_folder($DATA_ROOT);
    my $good   = eval {
        # The project is part of the signature, so data for one project can't be used for the other.
        my $keys = join '', map { "h2-release namespaces=\"$project-release\" $_\n" } @RELEASE_KEYS;
        replace_private_file("$folder/keys", $keys);
        replace_private_file("$folder/signature", $signature);
        replace_private_file("$folder/data", $data);
        run_quietly("$folder/data", $COMMANDS{ssh_keygen}, '-Y', 'verify', '-f', "$folder/keys",
            '-I', 'h2-release', '-n', "$project-release", '-s', "$folder/signature") == 0;
    };
    my $error = $@;
    eval { remove_download_folder($DATA_ROOT, $folder) };
    die $error if $error;
    die phrase('check_signature.the_signature_is_not_correct_the_app') . "\n" unless $good;
    return $data;
}

# Runs a program with a file as its input, hides its output, and returns its status. 0 means it worked.
sub run_quietly {
    my ($input, @command) = @_;
    my $pid = fork;
    die phrase('run_quietly.cannot_start_a_program_error', error => $!) . "\n" unless defined $pid;
    if (!$pid) {
        my $ready = eval {
            open STDIN,  '<', $input or die;
            open STDOUT, '>', '/dev/null' or die;
            open STDERR, '>', '/dev/null' or die;
            # So it can't find the user's own keys or settings.
            %ENV = (HOME => '/var/empty', PATH => '/usr/bin:/bin');
            $SIG{ALRM} = 'DEFAULT';
            alarm 30;
            1;
        };
        no warnings 'exec';
        exec { $command[0] } @command if $ready;
        POSIX::_exit(127);
    }
    while (waitpid($pid, 0) == -1) {
        die phrase('run_quietly.cannot_check_a_program_s_result_error', error => $!) . "\n" unless $!{EINTR};
    }
    return $?;
}

# Checks and reads release data for one project. Returns (data, number, date), or dies if any of it is wrong.
# save_list then rejects it if its number is too low.
sub read_release_data {
    my ($bytes, $project) = @_;
    my $json = check_signature($bytes, $project);
    my $data = eval { JSON::PP->new->utf8->decode($json) };
    my $bad  = sub { die phrase('read_release_data.the_release_data_is_not_correct_value', value => $_[0]) . "\n" };
    $bad->(phrase('read_release_data.it_is_damaged')) unless ref $data eq 'HASH';
    $bad->(phrase('read_release_data.it_is_for_a_different_project')) unless is_text($data->{project}) && $data->{project} eq $project;
    $bad->(phrase('read_release_data.its_format_is_missing')) unless is_text($data->{format}) && $data->{format} =~ /\A[1-9][0-9]{0,8}\z/;
    die phrase('read_release_data.this_release_data_needs_a_newer_version') . "\n" if $data->{format} > 1;
    $bad->(phrase('read_release_data.its_number_is_missing')) unless is_text($data->{number}) && $data->{number} =~ /\A[1-9][0-9]{0,14}\z/;
    $bad->(phrase('read_release_data.its_date_is_missing')) unless is_text($data->{date}) && $data->{date} =~ /\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/;
    $bad->(phrase('read_release_data.it_has_no_list_of_releases')) unless ref $data->{releases} eq 'ARRAY' && @{ $data->{releases} } <= $MAX_RELEASES;

    my %seen;
    for my $release (@{ $data->{releases} }) {
        $bad->(phrase('read_release_data.a_release_is_damaged')) unless ref $release eq 'HASH';
        my ($version, $type, $commit, $url, $sha256, $size, $problem) = @$release{qw(version type commit url sha256 size bad)};
        $bad->(phrase('read_release_data.a_version_is_not_correct')) unless is_text($version) && parse_version($version);
        $bad->(phrase('read_release_data.version_version_is_there_more_than_once', version => $version)) if $seen{$version}++;
        $bad->(phrase('read_release_data.the_type_of_version_version_is_not', version => $version)) unless is_text($type) && $type =~ /\A(?:test|final)\z/ && $type eq release_type($version);
        $bad->(phrase('read_release_data.the_commit_of_version_version_is_not', version => $version)) unless is_text($commit) && $commit =~ /\A[0-9a-f]{40}\z/;
        $bad->(phrase('read_release_data.the_checksum_of_version_version_is_not', version => $version)) unless is_text($sha256) && $sha256 =~ /\A[0-9a-f]{64}\z/;
        $bad->(phrase('read_release_data.the_size_of_version_version_is_not', version => $version))
            unless is_text($size) && $size =~ /\A[1-9][0-9]{0,11}\z/ && $size <= $MAX_DOWNLOAD;
        # Each release's files have their own address, so they can't be the files from a different release.
        my $start = "https://github.com/The-Black-Lodge/$project/releases/download/v$version/";
        $bad->(phrase('read_release_data.the_address_of_version_version_is_not', version => $version))
            unless is_text($url) && $url =~ /\A\Q$start\E[A-Za-z0-9_][A-Za-z0-9._-]{0,99}\z/;
        $bad->(phrase('read_release_data.the_problem_with_version_version_is_not', version => $version))
            if exists $release->{bad} && !(is_text($problem) && $problem =~ /\S/ && length $problem <= 500);
        if ($project eq 'hell2pomegranate') {
            my ($dylib, $min, $blocks) = @$release{qw(dylib_sha256 min_h2macmods blocks_unmodded)};
            $bad->(phrase('read_release_data.the_dylib_checksum_of_version_version_is', version => $version))
                if exists $release->{dylib_sha256} && !(is_text($dylib) && $dylib =~ /\A[0-9a-f]{64}\z/);
            $bad->(phrase('read_release_data.the_oldest_h2macmods_version_for_version_is', version => $version))
                if exists $release->{min_h2macmods} && !(is_text($min) && parse_version($min));
            $bad->(phrase('read_release_data.blocks_unmodded_for_version_version_is_not', version => $version))
                if exists $release->{blocks_unmodded} && !JSON::PP::is_bool($release->{blocks_unmodded})
                && !($blocks =~ /\A[01]\z/);
        }
    }
    if ($project eq 'hell2pomegranate') {
        if (exists $data->{games}) {
            $bad->(phrase('read_release_data.the_list_of_tested_games_is_damaged')) unless ref $data->{games} eq 'ARRAY' && @{ $data->{games} } <= 10_000;
            for my $game (@{ $data->{games} }) {
                $bad->(phrase('read_release_data.a_tested_game_entry_is_damaged')) unless ref $game eq 'HASH';
                my ($ver, $depot, $manifest, $result, $reason) = @$game{qw(hell2pomegranate depot manifest result reason)};
                $bad->(phrase('read_release_data.a_tested_game_version_is_not_correct')) unless is_text($ver) && parse_version($ver);
                $bad->(phrase('read_release_data.a_tested_game_depot_is_not_correct')) unless is_text($depot) && $depot =~ /\A[1-9][0-9]{0,11}\z/;
                $bad->(phrase('read_release_data.a_tested_game_manifest_is_not_correct')) unless is_text($manifest) && $manifest =~ /\A[1-9][0-9]{0,19}\z/;
                $bad->(phrase('read_release_data.a_tested_game_result_is_not_correct')) unless is_text($result) && $result =~ /\A(?:works|does_not_work)\z/;
                $bad->(phrase('read_release_data.a_tested_game_reason_is_not_correct'))
                    if $result eq 'does_not_work' && !(is_text($reason) && $reason =~ /\S/ && length $reason <= 500);
                $bad->(phrase('read_release_data.a_tested_game_reason_is_not_correct'))
                    if $result eq 'works' && exists $game->{reason} && defined $reason && length $reason;
                if (exists $game->{build}) {
                    $bad->(phrase('read_release_data.a_tested_game_build_is_not_correct')) unless is_text($game->{build}) && $game->{build} =~ /\A[0-9]{1,20}\z/;
                }
                if (exists $game->{game_version}) {
                    $bad->(phrase('read_release_data.a_tested_game_version_label_is_not'))
                        unless is_text($game->{game_version}) && $game->{game_version} =~ /\A[0-9A-Za-z._-]{1,40}\z/;
                }
                if (exists $game->{blocks_unmodded}) {
                    $bad->(phrase('read_release_data.blocks_unmodded_for_a_tested_game_is'))
                        unless JSON::PP::is_bool($game->{blocks_unmodded}) || $game->{blocks_unmodded} =~ /\A[01]\z/;
                }
            }
        }
        if (exists $data->{originals}) {
            $bad->(phrase('read_release_data.the_list_of_original_libraries_is_damaged')) unless ref $data->{originals} eq 'ARRAY' && @{ $data->{originals} } <= 10_000;
            my %seen_orig;
            for my $orig (@{ $data->{originals} }) {
                $bad->(phrase('read_release_data.an_original_library_entry_is_damaged')) unless ref $orig eq 'HASH';
                my ($depot, $manifest, $size, $sha256) = @$orig{qw(depot manifest size sha256)};
                $bad->(phrase('read_release_data.an_original_depot_is_not_correct')) unless is_text($depot) && $depot =~ /\A[1-9][0-9]{0,11}\z/;
                $bad->(phrase('read_release_data.an_original_manifest_is_not_correct')) unless is_text($manifest) && $manifest =~ /\A[1-9][0-9]{0,19}\z/;
                $bad->(phrase('read_release_data.an_original_size_is_not_correct'))
                    unless is_text($size) && $size =~ /\A[1-9][0-9]{0,11}\z/;
                $bad->(phrase('read_release_data.an_original_checksum_is_not_correct')) unless is_text($sha256) && $sha256 =~ /\A[0-9a-f]{64}\z/;
                my $key = "$depot/$manifest";
                $bad->(phrase('read_release_data.an_original_library_is_listed_more_than')) if $seen_orig{$key}++;
            }
        }
    }
    return ($data, $data->{number}, $data->{date});
}

sub is_text { return defined $_[0] && !ref $_[0] }

# Returns [major, minor, patch, [pre-release parts]], or undef if it isn't a SemVer version. Build information
# (+...) isn't allowed, because SemVer ignores it when comparing versions.
sub parse_version {
    my ($version) = @_;
    my $number = qr/0|[1-9][0-9]{0,8}/;
    $version =~ /\A($number)\.($number)\.($number)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?\z/ or return;
    my @numbers = ($1, $2, $3);
    my @parts   = defined $4 ? split(/\./, $4) : ();
    return if length $version > 100 || grep { /\A[0-9]+\z/ && !/\A$number\z/ } @parts;
    return [@numbers, \@parts];
}

# Compares two correct versions, like <=>. A pre-release comes before its final version.
sub compare_versions {
    my ($one, $two) = map { parse_version($_) || die phrase('compare_versions.a_version_is_not_correct') . "\n" } @_;
    for my $i (0 .. 2) {
        my $order = $one->[$i] <=> $two->[$i];
        return $order if $order;
    }
    my @one = @{ $one->[3] };
    my @two = @{ $two->[3] };
    return !@one <=> !@two if !@one || !@two;
    while (@one && @two) {
        my ($x, $y) = (shift @one, shift @two);
        my ($x_number, $y_number) = map { /\A[0-9]+\z/ ? 1 : 0 } $x, $y;
        my $order = $x_number && $y_number ? $x <=> $y : $y_number <=> $x_number || $x cmp $y;
        return $order if $order;
    }
    return @one <=> @two;
}

# Returns test, final, or an empty string for versions that can't be released, such as -dev.
sub release_type {
    my ($version) = @_;
    my $parts = (parse_version($version) || return '')->[3];
    return 'final' if !@$parts;
    return @$parts == 2 && $parts->[0] eq 'test' && $parts->[1] =~ /\A[1-9][0-9]*\z/ ? 'test' : '';
}

