# App updates: the offer on Home, the version at the bottom right, and the checked update. A test version of curl only.
# Nothing here uses the internet, Steam, or the real game.
use strict;
use warnings;
use Digest::SHA qw(sha256_hex);
use Time::HiRes ();
use Test::More;
use SafeTest qw(setup load_app make_command read_file write_file);

my $root = setup();
my $home = "$root/home";
my $data = "$home/data";
load_app(
    pgrep => make_command('pgrep', 'exit(-e "$ENV{HOME}/game-open" ? 0 : 1);'),
    curl  => make_command('curl', <<'CODE'),
my $url = $ARGV[-1];
exit 22 unless $url =~ m{\Ahttps://github\.com/The-Black-Lodge/h2macmods/releases/download/};
open my $in, '<:raw', "$ENV{HOME}/served-app" or exit 22;
binmode STDOUT;
local $/;
print <$in>;
exit 0;
CODE
);
{
    no warnings qw(redefine once);
    *IO::Handle::sync = sub { 1 };
    *main::game_running = sub { return -e "$home/game-open" };
}
sub game_open { my ($open) = @_; $open ? write_file("$home/game-open", '') : unlink "$home/game-open" }
game_open(0);

# A small file that passes the app checks. Its check mode prints what the real app prints.
sub fake_app {
    my ($version, $check) = @_;
    $check //= "h2macmods $version self-check ok";
    return <<"APP";
#!/usr/bin/perl
# Manage Hades II mods on a Mac. A test copy.
our \$APP_VERSION = '$version';
if (\@ARGV && \$ARGV[0] eq '--self-check') { print "$check\\n"; exit 0 }
exit 0;
APP
}

sub release {
    my ($version, %more) = @_;
    my $bytes = $more{bytes} // fake_app($version);
    return {
        version => $version, type => main::release_type($version), commit => 'a' x 40,
        url => "https://github.com/The-Black-Lodge/h2macmods/releases/download/v$version/h2macmods",
        sha256 => sha256_hex($bytes), size => length $bytes, %more,
    };
}

# ---- Which release is offered ----
my $list = { releases => [release('0.1.3'), release('0.1.4'), release('0.1.5', bad => 'It breaks.'), release('0.2.0-test.1')] };
is(main::app_update_release($list, '0.1.3')->{version}, '0.1.4', 'the newest good final release is offered');
ok(!main::app_update_release($list, '0.1.4'), 'nothing is offered when this is the newest good release');
ok(!main::app_update_release($list, '0.1.3', '0.1.4'), 'a version that the user restored past is not offered again');
ok(!main::app_update_release($list, '0.1.0-dev'), 'a copy from the repository is not offered an update');
is(main::app_update_release({ releases => [release('0.1.4'), release('0.1.6')] }, '0.1.3')->{version}, '0.1.6',
    'the newest of more than one is offered');
write_file("$data/skipped-version.txt", "0.1.4\n");
is(main::skipped_app_version($data), '0.1.4', 'the version that the installer skipped can be read');
unlink "$data/skipped-version.txt";
ok(!defined main::skipped_app_version($data), '...and without the file, no version is skipped');

# ---- Home and the footer ----
{
    no warnings 'once';
    $main::APP_VERSION = '0.1.3';
}
my $target = "$home/.local/bin/h2macmods";
write_file($target, fake_app('0.1.3'));
chmod 0755, $target;
my $state = main::new_state(root => "$root/mods", data_root => $data, cache_root => "$home/cache", running_path => main::running_app_path($target));
sub wait_tasks {
    my $end = Time::HiRes::time() + 15;
    while (@{ $state->{tasks} } && Time::HiRes::time() < $end) { main::check_tasks($state->{tasks}); Time::HiRes::sleep(0.01) }
}
sub message { return $state->{dialog} ? join("\n", $state->{dialog}{title}, @{ $state->{dialog}{text} }) : '' }
sub screen_text { local $ENV{NO_COLOR} = 1; return join "\n", map { s/\e\[[\d;]*m//gr } main::render_screen($state, 100, 30) }

ok(!grep({ $_->{id} eq 'update' } main::menu_items($state)), 'without the list, Home has no update button');
$state->{info}{app}{data} = $list;
my ($item) = grep { $_->{id} eq 'update' } main::menu_items($state);
ok($item, 'with a newer release, Home has an update button');
is($item->{text}, 'Update available! (0.1.4)', '...with the version');
my $shown = screen_text();
like($shown, qr/Advanced options.*\n.*\n.*\n.*Update available! \(0\.1\.4\)/s, '...under the first two rows');
my ($update_line) = grep { /Update available/ } split /\n/, $shown;
my ($mods_line) = grep { /Browse and manage mods/ } split /\n/, $shown;
my $middle = sub { my ($line, $text) = @_; my $at = index($line, $text); return $at + length($text) / 2 };
ok(abs($middle->($update_line, 'Update available!') - 50) < 12, '...and it is centered');
{
    my $colored = join "\n", main::render_screen($state, 100, 30);
    like($colored, qr/\e\[38;5;215m[^\n]*Update available!/, '...and it is orange');
}
like((split /\n/, $shown)[-1], qr/ h2mm: 0\.1\.3 \z/, 'the bottom right shows the version, with one empty column after it');
{
    local $state->{libraries} = { state => 'installed', h2macos_version => '0.1.1', active => { kind => 'known_h2macos' } };
    like(main::footer_versions($state), qr/\Ah2pom: 0\.1\.1  h2mm: 0\.1\.3\z/, '...after the library check, the Hell2Pomegranate version comes first');
    $state->{libraries}{h2macos_version} = undef;
    is(main::footer_versions($state), 'h2pom: unknown  h2mm: 0.1.3', '...a Hell2Pomegranate that is not a release shows as unknown');
    $state->{libraries} = { state => 'not_installed', h2macos_version => undef, active => { kind => 'original' } };
    is(main::footer_versions($state), 'h2pom: not installed  h2mm: 0.1.3', '...and the original game shows as not installed');
    $state->{libraries} = { state => 'cannot_tell', h2macos_version => undef, active => { kind => 'cannot_tell' } };
    is(main::footer_versions($state), 'h2mm: 0.1.3', '...and when the check cannot tell, only the app version shows');
}
{
    local $ENV{NO_COLOR} = 1;
    is(main::text_width(main::render_footer($state, 100) =~ s/\e\[[\d;]*m//gr), 100, '...and the key line keeps its width');
    unlike(main::render_footer($state, 25), qr/h2mm/, '...and a narrow window keeps the keys');
    $state->{dialog} = { buttons => [{ id => 'cancel', label => 'OK' }], title => '', text => [] };
    my $dialog_keys = main::render_footer($state, 80) =~ s/\e\[[\d;]*m//gr;
    like($dialog_keys, qr/Esc or q: cancel/, '...and when the keys need the room, all of them show');
    unlike($dialog_keys, qr/\x{2026}/, '...without a cut');
    $state->{dialog} = undef;
}

# ---- Copies that cannot update themselves ----
{
    local $state->{running_path} = "$root/elsewhere/h2macmods";
    main::ask_to_update_app($state);
    like(message(), qr/0\.1\.4 is available.*not in ~\/\.local\/bin/s, 'another copy says how to install the update');
    main::cancel_dialog($state);
}
game_open(1);
main::ask_to_update_app($state);
like(message(), qr/Close Hades II/, 'the app does not update while the game is open');
main::cancel_dialog($state);
game_open(0);

# ---- A bad download changes nothing ----
sub try_update {
    $state->{deliberate} = 1;
    main::ask_to_update_app($state);
    main::use_dialog_button($state, 'confirm');
    wait_tasks();
}
write_file("$home/served-app", fake_app('0.1.4') . "# changed\n");
try_update();
like(message(), qr/(?:its size is wrong|too large).*did not change/s, 'a wrong download is refused');
main::cancel_dialog($state);
is(read_file($target), fake_app('0.1.3'), '...and the installed app does not change');
ok(!-e "$target.previous", '...and no previous copy is made');

my $bad_check = fake_app('0.1.4', 'something else');
$list->{releases}[1] = release('0.1.4', bytes => $bad_check);
write_file("$home/served-app", $bad_check);
try_update();
like(message(), qr/did not pass its check/, 'a new app that fails its check mode is refused');
main::cancel_dialog($state);
is(read_file($target), fake_app('0.1.3'), '...and the installed app does not change');

# ---- The update ----
$list->{releases}[1] = release('0.1.4');
write_file("$home/served-app", fake_app('0.1.4'));
main::ask_to_update_app($state);
is($state->{dialog}{choice}, 'cancel', 'the question selects Cancel first');
is($state->{dialog}{title}, 'Update h2macmods from 0.1.3 to 0.1.4?', '...and its title names both versions');
is_deeply($state->{dialog}{text}, [], '...with no other text');
is_deeply([map { $_->{id} } main::dialog_buttons($state->{dialog})], [qw(cancel confirm)], '...and Cancel comes before Update');
main::cancel_dialog($state);
try_update();
is(read_file($target), fake_app('0.1.4'), 'the update puts the new app in place');
ok(-x $target, '...and it can run');
is($state->{restart}, $target, '...and the app starts it again');
ok($state->{quit}, '...after it closes');
is(read_file("$target.previous"), fake_app('0.1.3'), 'the earlier app is the previous version');
my $meta = read_file("$target.previous.json");
like($meta, qr/"kind" : "h2macmods-previous"/, '...with the data that the installer reads');
like($meta, qr/"version" : "0\.1\.3"/, '...and its version');
like($meta, qr/"sha256" : "\Q${\ sha256_hex(fake_app('0.1.3'))}\E"/, '...and its checksum');
opendir my $dh, "$home/.local/bin" or die $!;
is_deeply([sort grep { !/^\./ } readdir $dh], [qw(h2macmods h2macmods.previous h2macmods.previous.json)], 'no temporary files stay');
closedir $dh;

# ---- A file that is not the app is never replaced ----
write_file($target, "#!/bin/sh\necho mine\n");
ok(!eval { main::update_app_file(release => release('0.1.4'), data_root => $data, target => $target); 1 }, 'the app does not replace a file that it does not know');
is(read_file($target), "#!/bin/sh\necho mine\n", '...and the file is unchanged');

done_testing();
