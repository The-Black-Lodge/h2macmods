# ---- Installed mods ----

# A mod is a folder named Namespace-Name in plugins/, sometimes with another in plugins_data/. The loader uses
# files from both. Disabling a mod moves them to the same places under disabled/, where it doesn't look.

my $LOADER_MOD = 'Hell2Modding-GLOBAL';    # the loader makes this folder, and it isn't a mod

# Returns the status of every installed mod, as Namespace-Name => status. It only looks at folder names, and it
# dies if any of the folders can't be read, so mods are never called removed by mistake.
#   on, off => all of its folders are in the enabled or disabled place
#   both    => it has an enabled copy and a disabled copy
#   split   => some of its folders are enabled and some are disabled
# With $known, it also looks for those mods' data folders:
#   partial => only its data folder is left
sub inspect_mods {
    my ($root, $known) = @_;
    my %in;
    for my $place ('plugins', 'plugins_data', 'disabled/plugins', 'disabled/plugins_data') {
        $in{$place} = { map { $_ => 1 } grep { $_ ne $LOADER_MOD } mod_folders("$root/$place") };
    }
    my ($on, $on_data, $off, $off_data) = @in{'plugins', 'plugins_data', 'disabled/plugins', 'disabled/plugins_data'};
    my %status;
    for my $name (keys %$on, keys %$off) {
        $status{$name} = $on->{$name} && $off->{$name} ? 'both'
            : $on->{$name} ? ($off_data->{$name} ? 'split' : 'on')
            :                ($on_data->{$name} ? 'split' : 'off');
    }
    for my $name (keys %{ $known || {} }) {
        $status{$name} ||= 'partial' if $on_data->{$name} || $off_data->{$name};
    }
    return \%status;
}

sub mod_folders {
    my ($path) = @_;
    opendir my $dir, $path or do {
        return if $!{ENOENT};    # nothing there yet
        die phrase('shared.cannot_read_path_error', path => $path, error => $!) . "\n";
    };
    return grep { !/^\./ && -d "$path/$_" } readdir $dir;
}

# Why a mod with this status can't be changed, or undef if it can.
sub status_problem {
    my ($status) = @_;
    my %problems = (
        both    => phrase('status_problem.this_mod_has_an_enabled_copy_and'),
        split   => phrase('status_problem.some_folders_of_this_mod_are_enabled'),
        partial => phrase('status_problem.only_the_data_folder_of_this_mod'),
    );
    return $problems{ $status || '' };
}

