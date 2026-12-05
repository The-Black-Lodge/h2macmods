# The Home button that updates Hell2Pomegranate and mods together. Test versions of the download, install, and
# task steps only. Nothing here uses the internet, Steam, or the real game.
use strict;
use warnings;
use Test::More;
use SafeTest qw(setup load_app make_command make_mod package_data write_file);

my $root = setup();
my $mods = "$root/mods";
load_app(pgrep => make_command('pgrep', 'exit 1;'), defaults => make_command('defaults', 'exit 1;'));

my (@ran, $broken);
{
    no warnings qw(redefine once);
    *main::game_running = sub { return -e "$root/home/game-open" };
    # Tasks run at once, in this process, so the steps can be seen in order.
    *main::start_work = sub {
        my ($state, %options) = @_;
        my $value = eval { $options{work}->(sub { }) };
        my $error = $@;
        return $error ? $options{failed}->($error) : $options{done}->($value);
    };
    *main::install_downloaded_packages = sub {
        my (%args) = @_;
        my $plan = $args{plan};
        push @ran, "$plan->{mod} $plan->{from_version} to $plan->{to_version}";
        die "The download failed.\n" if $broken && $plan->{mod} eq $broken;
        $args{state}{records}{ $plan->{mod} } = { version => $plan->{to_version}, confirmed => 1, source => 'thunderstore' };
        return {};
    };
    *main::install_loader = sub {
        my (%args) = @_;
        push @ran, "Hell2Pomegranate $args{action} $args{loader}{release}{version}";
        $args{loader}{release}{version} eq '9.9.9' and die "The app did not install Hell2Pomegranate.\n";
        return 1;
    };
    *main::check_mods = sub { 1 };
    *main::check_change = sub { 1 };
    *main::start_library_examine = sub { 1 };
}

sub loader_release {
    my ($version) = @_;
    my $sha = 'a' x 64;
    return { version => $version, type => 'final', dylib_sha256 => $sha, sha256 => $sha,
        url => "https://example.invalid/$version", size => 10 };
}

make_mod($mods, 'A-Old');
make_mod($mods, 'B-Current');
make_mod("$mods/disabled", 'C-Off');
my $state = main::new_state(root => $mods);
$state->{all} = main::prepare_rows([
    package_data('A-Old', version => '2.0.0'),
    package_data('B-Current'),
    package_data('C-Off', version => '1.5.0'),
    package_data('D-New', version => '3.0.0'),
]);
$state->{mods} = main::inspect_mods($mods);
$state->{records} = {
    'A-Old'     => { version => '1.0.0', confirmed => 1, source => 'thunderstore' },
    'B-Current' => { version => '1.0.0', confirmed => 1, source => 'thunderstore' },
    'C-Off'     => { version => '1.0.0', confirmed => 0, source => 'existing', manifest => '1.0.0' },
};
$state->{game} = { app => "$root/game", flags => '4', build => '1', target => '1' };
$state->{info}{tested}{data} = { releases => [loader_release('1.0.0'), loader_release('1.1.0')] };
sub home_update { my ($item) = grep { $_->{id} eq 'updates' } main::menu_items($state); return $item }
sub message { return $state->{dialog} ? join("\n", $state->{dialog}{title}, @{ $state->{dialog}{text} }) : '' }

# ---- What is offered ----
is_deeply(main::pending_updates($state)->{mods}, ['A-Old', 'C-Off'],
    'installed mods with a newer version are offered, also a disabled mod and a version that is not confirmed');
ok(!main::pending_updates($state)->{loader}, 'Hell2Pomegranate is not offered when the app has not checked the game');
is(home_update()->{text}, 'Update mods', 'Home has the button Update mods');
is(home_update()->{tint}, 'update', '...in orange');

$state->{libraries} = { state => 'installed', can_change => 1, h2macos_version => '1.1.0' };
ok(!main::pending_updates($state)->{loader}, 'the newest Hell2Pomegranate is not offered');
$state->{libraries}{h2macos_version} = 'local build';
ok(!main::pending_updates($state)->{loader}, 'a local build of Hell2Pomegranate is not offered an update');
$state->{libraries}{h2macos_version} = '1.0.0';
is(main::pending_updates($state)->{loader}{version}, '1.1.0', 'an older Hell2Pomegranate is offered the newest release');
is(home_update()->{text}, 'Update Hell2Pomegranate and mods', '...and the button names both');
{
    local $state->{mods} = { 'B-Current' => 'on' };
    is(home_update()->{text}, 'Update Hell2Pomegranate', 'with no mod updates, the button names only Hell2Pomegranate');
    local $state->{libraries} = { state => 'not_installed', can_change => 1 };
    ok(!home_update(), 'with nothing to update, Home has no button');
}
{
    local $state->{libraries} = { state => 'cannot_tell', can_change => 0, h2macos_version => '1.0.0' };
    ok(!main::pending_updates($state)->{loader}, 'Hell2Pomegranate is not offered when the app cannot change it');
}

# ---- The question ----
main::ask_to_update_all($state);
is($state->{dialog}{title}, 'Update Hell2Pomegranate and mods?', 'the question title names both');
is_deeply($state->{dialog}{text}, ['A-Old: 1.0.0 to 2.0.0', 'C-Off: 1.0.0 to 1.5.0'], '...and lists each mod, with no other text');
is_deeply([map { $_->{label} } main::dialog_buttons($state->{dialog})], ['Cancel', 'Update'], '...and Cancel comes before Update');
is($state->{dialog}{choice}, 'cancel', '...and Cancel is selected first');
main::cancel_dialog($state);
is_deeply(\@ran, [], 'Cancel changes nothing');
{
    local $state->{libraries} = { state => 'installed', can_change => 1, h2macos_version => '1.1.0' };
    main::ask_to_update_all($state);
    is($state->{dialog}{title}, 'Update mods?', 'with only mods, the title is Update mods?');
    main::cancel_dialog($state);
    local $state->{mods} = { 'B-Current' => 'on' };
    $state->{libraries}{h2macos_version} = '1.0.0';
    main::ask_to_update_all($state);
    is($state->{dialog}{title}, 'Update Hell2Pomegranate?', 'with only Hell2Pomegranate, the title is Update Hell2Pomegranate?');
    is_deeply($state->{dialog}{text}, [], '...with no list');
    main::cancel_dialog($state);
}
write_file("$root/home/game-open", '');
main::ask_to_update_all($state);
like(message(), qr/Close Hades II/, 'the app does not ask while the game is open');
main::cancel_dialog($state);
unlink "$root/home/game-open";
{
    local $state->{change} = { kind => 'stuck', text => 'An earlier change is not complete.' };
    main::ask_to_update_all($state);
    like(message(), qr/Finish or undo the earlier change/, 'the app does not ask while an earlier change is not complete');
    main::cancel_dialog($state);
}

# ---- The update ----
$state->{deliberate} = 1;
main::ask_to_update_all($state);
main::use_dialog_button($state, 'confirm');
is_deeply(\@ran, ['Hell2Pomegranate reinstall 1.1.0', 'A-Old 1.0.0 to 2.0.0', 'C-Off 1.0.0 to 1.5.0'],
    'Update puts in Hell2Pomegranate first, and then updates each mod');
ok(!$state->{dialog}, '...and shows no message when all of it worked');

# A mod that is current by its turn is skipped.
@ran = ();
$state->{records}{'A-Old'} = { version => '1.0.0', confirmed => 1, source => 'thunderstore' };
$state->{records}{'C-Off'} = { version => '1.0.0', confirmed => 1, source => 'thunderstore' };
$state->{libraries}{h2macos_version} = '1.1.0';
main::run_updates($state, { kind => 'mods', mods => [{ mod => 'A-Old' }, { mod => 'A-Old' }, { mod => 'C-Off' }] });
is_deeply(\@ran, ['A-Old 1.0.0 to 2.0.0', 'C-Off 1.0.0 to 1.5.0'], 'a mod that is already current is not updated again');

# A failed step stops the updates and says why.
@ran = ();
$state->{records}{'A-Old'} = { version => '1.0.0', confirmed => 1, source => 'thunderstore' };
$state->{records}{'C-Off'} = { version => '1.0.0', confirmed => 1, source => 'thunderstore' };
$broken = 'A-Old';
main::ask_to_update_all($state);
main::use_dialog_button($state, 'confirm');
is_deeply(\@ran, ['A-Old 1.0.0 to 2.0.0'], 'a failed mod update stops the updates');
like(message(), qr/Cannot update A-Old: The download failed\./, '...and says which mod and why');
main::cancel_dialog($state);
$broken = undef;

@ran = ();
$state->{libraries}{h2macos_version} = '1.0.0';
$state->{info}{tested}{data} = { releases => [loader_release('9.9.9')] };
main::ask_to_update_all($state);
main::use_dialog_button($state, 'confirm');
is_deeply(\@ran, ['Hell2Pomegranate reinstall 9.9.9'], 'if Hell2Pomegranate does not install, no mod changes');
like(message(), qr/did not install Hell2Pomegranate/, '...and the app says why');
main::cancel_dialog($state);

done_testing();
