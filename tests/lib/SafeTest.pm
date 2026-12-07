package SafeTest;

# Keeps every test inside one new temporary folder. Call setup() before load_app(). Nothing here uses the
# internet, Steam or the game.
use strict;
use warnings;
use Carp ();
use Cwd ();
use Encode ();
use Fcntl ();
use File::Basename ();
use File::Temp ();
use JSON::PP ();
use Unicode::Normalize ();

our @EXPORT_OK = qw(setup load_app app_parts app_source guard_path write_file read_file make_folder move_mod make_mod make_command package_data
    special_names tree);
use Exporter 'import';

my $REPO = Cwd::realpath(File::Basename::dirname(__FILE__) . '/../..');
my ($ROOT, %REAL);

# Before anything can be replaced, stop the app's file changes from leaving the test folder.
BEGIN {
    no warnings 'once';
    *CORE::GLOBAL::rename = sub ($$) { guard_path($_) for @_[0, 1]; CORE::rename($_[0], $_[1]) };
    *CORE::GLOBAL::mkdir = sub (_;$) { guard_path($_[0]); @_ > 1 ? CORE::mkdir($_[0], $_[1]) : CORE::mkdir($_[0]) };
    *CORE::GLOBAL::rmdir = sub (_) { guard_path($_[0]); CORE::rmdir($_[0]) };
    *CORE::GLOBAL::chmod = sub (@) { my ($mode, @paths) = @_; guard_path($_) for @paths; CORE::chmod($mode, @paths) };
    *CORE::GLOBAL::sysopen = sub (*$$;$) {
        my ($flags, $mode) = @_[2, 3];
        my $writes = Fcntl::O_WRONLY() | Fcntl::O_RDWR() | Fcntl::O_CREAT() | Fcntl::O_TRUNC();
        if ($flags & $writes) {
            guard_path($_[1]);
            # Opening a link would change whatever it points to.
            Carp::croak("Unsafe test path: $_[1] is a link") if -l $_[1];
        }
        return defined $mode ? CORE::sysopen($_[0], $_[1], $flags, $mode) : CORE::sysopen($_[0], $_[1], $flags);
    };
    *CORE::GLOBAL::unlink = sub (@) { my @paths = @_ ? @_ : ($_); guard_path($_) for @paths; CORE::unlink(@paths) };
}

# Makes a new folder for one test file, with its own home, temp and mod folders. Returns the folder.
sub setup {
    my $run = $ENV{H2_TEST_RUN};
    die "Run the tests with ./run-tests.\n" unless defined $run && $run =~ m{/h2macmods-tests-\w+\z} && -d $run && !-l $run;
    die "The test folder isn't a real path.\n" unless Cwd::realpath($run) eq $run;
    my $real_home = (getpwuid $<)[7];
    die "The test folder is inside Library.\n" if index("$run/", "$real_home/Library/") == 0;
    $ROOT = File::Temp::tempdir('test-XXXXXXXX', DIR => $run);

    CORE::mkdir("$ROOT/$_") or die "Can't make $_: $!\n" for qw(home tmp bin mods);
    delete @ENV{ grep { /^(?:H2_|rom_|NO_COLOR$|ZDOTDIR$|XDG_|SSH_|GIT_)/ && $_ ne 'H2_TEST_RUN' } keys %ENV };
    $ENV{HOME}        = "$ROOT/home";
    $ENV{TMPDIR}      = "$ROOT/tmp";
    $ENV{H2_MOD_ROOT} = "$ROOT/mods";
    return $ROOT;
}

# Dies unless the path is inside this test's folder, even through links or "..".
sub guard_path {
    my ($path) = @_;
    Carp::croak('Unsafe test path: call setup first') unless defined $ROOT;
    Carp::croak('Unsafe test path: it must be absolute') unless defined $path && $path =~ m{^/};
    Carp::croak("Unsafe test path: $path has '..'") if $path =~ m{(?:^|/)\.\.(?:/|\z)};
    # The last part can be a link, because renaming or deleting one only changes the link. Check its parent.
    my $parent = File::Basename::dirname($path);
    $parent = File::Basename::dirname($parent) until -e $parent || -l $parent;
    my $real = Cwd::realpath($parent);
    my $inside = defined $real && ($real eq $ROOT || index($real, "$ROOT/") == 0);
    Carp::croak("Unsafe test path: $path is outside the test folder") unless $inside;
    return $path;
}

# Checks every path the app can start from, then loads it and replaces every program it can run. Unless a test
# replaces them again, all of them fail except stty, which only changes the test's own terminal.
sub load_app {
    my (%commands) = @_;
    for my $name (qw(HOME TMPDIR H2_MOD_ROOT)) {
        my $path = $ENV{$name};
        guard_path($path);
        guard_path("$path/inside");    # so the folder itself can't be a link to somewhere else
    }
    package main;
    my $loaded = do "$REPO/h2macmods";
    die $@ || "Can't load the app: $!\n" unless $loaded;

    no warnings 'once';
    for my $name (keys %main::COMMANDS) {
        # stty only changes this test's terminal. perl runs package --self-check for app updates.
        next if $name eq 'stty' || $name eq 'perl';
        $main::COMMANDS{$name} = $commands{$name}
            || SafeTest::make_command("no-$name", "print STDERR qq{The test has no $name\\n}; exit 99;");
    }
    for my $name (grep { $_ ne 'stty' && $_ ne 'perl' } keys %main::COMMANDS) {
        SafeTest::guard_path($main::COMMANDS{$name});
    }
    return 1;
}

# Makes a small Perl program in this test's bin folder and returns its path.
sub make_command {
    my ($name, $code) = @_;
    my $path = "$ROOT/bin/$name";
    write_file($path, "#!/usr/bin/perl\nuse strict;\nuse warnings;\n$code\n");
    chmod 0755, $path or die "Can't make $path runnable: $!\n";
    return $path;
}

# Writes raw bytes, making any folders it needs.
sub write_file {
    my ($path, $bytes) = @_;
    guard_path($path);
    my ($at, @parts) = ('', split m{/}, substr File::Basename::dirname($path), 1);
    for my $part (@parts) {
        $at .= "/$part";
        next if -d $at;
        guard_path($at);
        die "Unsafe test path: $at is a link\n" if -l $at;
        CORE::mkdir($at) or die "Can't make $at: $!\n";
    }
    guard_path($path);
    die "Unsafe test path: $path is a link\n" if -l $path;
    open my $file, '>:raw', $path or die "Can't write $path: $!\n";
    print {$file} $bytes;
    close $file or die "Can't write $path: $!\n";
    return $path;
}

sub read_file {
    my ($path) = @_;
    open my $file, '<:raw', $path or die "Can't read $path: $!\n";
    local $/;
    return scalar <$file>;
}

sub make_folder {
    my ($path) = @_;
    guard_path($path);
    CORE::mkdir($path) or die "Can't make $path: $!\n";
    return $path;
}

# Moves a mod between enabled and disabled, the way something other than the app could.
sub move_mod {
    my ($root, $name, $to) = @_;
    my ($old, $new) = $to eq 'off' ? ($root, "$root/disabled") : ("$root/disabled", $root);
    for my $part (grep { -e "$old/$_/$name" } qw(plugins plugins_data)) {
        write_file("$new/$part/.made", '');    # makes the folders it needs
        unlink "$new/$part/.made" or die "Can't delete a test file: $!\n";
        guard_path($_) for "$old/$part/$name", "$new/$part/$name";
        CORE::rename("$old/$part/$name", "$new/$part/$name") or die "Can't move $name: $!\n";
    }
}

# Makes a mod, with files in plugins and plugins_data, and returns its name. $base is the mod folder, or
# disabled/ inside it.
sub make_mod {
    my ($base, $name, @needs) = @_;
    write_file("$base/plugins/$name/manifest.json",
        JSON::PP->new->utf8->canonical->encode({ name => $name, version_number => '1.0.0', dependencies => \@needs }));
    write_file("$base/plugins/$name/main.lua", "-- $name\n");
    write_file("$base/plugins_data/$name/data.txt", "data for $name\n");
    return $name;
}

# Made-up Thunderstore data for one package.
sub package_data {
    my ($full_name, %extra) = @_;
    my ($owner, $name) = split /-/, $full_name, 2;
    my $version = delete $extra{version} || '1.0.0';
    return {
        full_name => $full_name, owner => $owner, name => $name, date_updated => '2026-01-01T00:00:00Z',
        rating_score => 0, is_deprecated => JSON::PP::false, has_nsfw_content => JSON::PP::false, categories => [],
        versions => [{ version_number => $version, description => "About $name", downloads => 1, dependencies => [] }],
        %extra,
    };
}

# Names that often cause problems, as the bytes macOS uses for file names. Both ways of storing an accented
# letter are included.
sub special_names {
    return map { Encode::encode('UTF-8', $_) } (
        'two words', q{it's "quoted"}, 'dollar $HOME `tick` \\slash', 'semi;colon & more',
        Unicode::Normalize::NFC("caf\x{e9}"), Unicode::Normalize::NFD("cr\x{e8}me"),
        "\x{65e5}\x{672c}\x{8a9e}", "\x{418}\x{43c}\x{44f}", "\x{5e9}\x{5dc}\x{5d5}\x{5dd}", "game \x{1f3ae}",
        'long-' . 'x' x 200,
    );
}

# Every file, folder and link under a folder, with what's in it, so tests can compare before and after.
sub tree {
    my ($top, $path) = @_;
    $path = '' unless defined $path;
    my %found;
    opendir my $dir, "$top$path" or die "Can't read $top$path: $!\n";
    for my $name (grep { !/^\.\.?\z/ } readdir $dir) {
        my $at = "$path/$name";
        if    (-l "$top$at") { $found{$at} = 'link to ' . readlink "$top$at" }
        elsif (-d _)         { %found = (%found, "$at/" => 'folder', %{ tree($top, $at) }) }
        else                 { $found{$at} = read_file("$top$at") }
    }
    return \%found;
}

# The names of the parts, in the order of @APP_PARTS.
sub app_parts {
    my $app = read_file("$REPO/h2macmods");
    my ($list) = $app =~ /^our \@APP_PARTS = qw\(\n(.*?)^\);$/ms or die "The app file has no list of parts.\n";
    return split ' ', $list;
}

# The text of the app as a release has it: the app file with the parts from lib/ in place of its parts block. Tests
# that read the code use this, so they read all of it. make-release joins the parts in the same way.
sub app_source {
    my $app = read_file("$REPO/h2macmods");
    my $parts = join '', map { read_file("$REPO/lib/$_.pl") } app_parts();
    $app =~ s/^# ---- App parts ----\n.*?^# ---- End of app parts ----\n\n/$parts/ms or die "The app file has no parts block.\n";
    return $app;
}

1;
