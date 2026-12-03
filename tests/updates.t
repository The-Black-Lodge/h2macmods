# Updates screen: list, select, and ask. No downloads or game starts.
use strict;
use warnings;
use Test::More;
use SafeTest qw(setup load_app make_command make_mod package_data write_file);

my $root = setup();
my $mods = "$root/mods";
load_app(pgrep => make_command('pgrep', 'exit 1;'), open => make_command('open', 'print "@ARGV\n";'));

make_mod($mods, 'A-Old');
make_mod("$mods/disabled", 'B-Off');
make_mod($mods, 'C-Broken');

my $state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
$state->{mods} = main::inspect_mods($mods);
$state->{records} = {
    'A-Old' => { version => '1.0.0', confirmed => 1 },
    'B-Off' => { version => '1.0.0', confirmed => 1 },
    'C-Broken' => { version => '1.0.0', confirmed => 1 },
    'D-Unconf' => { version => '1.0.0', confirmed => 0 },
};
$state->{mods}{'D-Unconf'} = 'on';
$state->{all} = main::prepare_rows([
    package_data('A-Old', version => '2.0.0'),
    package_data('B-Off', version => '2.0.0'),
    package_data('C-Broken', version => '2.0.0'),
    package_data('D-Unconf', version => '2.0.0'),
    package_data('E-Other', version => '1.0.0'),
]);
$state->{info}{thunderstore}{checked} = time - 60;
$state->{info}{compatibility}{checked} = time;
$state->{info}{compatibility}{data} = {
    results => [],
    by_mod => {
        'C-Broken' => [{
            mod => 'C-Broken', version => '2.0.0', status => 'Does not work', status_key => 'does_not_work',
            reason => 'Broken.', problems => [], links => [], tested => '2026-01-01',
            h2macos => undef, game => undef, dependencies => {}, exceptions => [], not_a_game_mod => 0,
        }],
    },
};
$state->{info}{tested}{checked} = time;
$state->{info}{tested}{data} = {
    releases => [{
        version => '0.9.0', dylib_sha256 => 'a' x 64, oldest_h2macmods => '0.1.0-dev',
        type => 'final',
    }],
};
$state->{libraries} = { state => 'installed', h2macos_version => '0.1.0' };

my $u = main::collect_updates($state);
ok($u->{app}{current}, 'app section present');
is($u->{h2macos}{status}, 'update', 'h2macos update when newer release exists');
my %mods = map { $_->{name} => $_ } @{ $u->{mods} };
ok($mods{'A-Old'}{selected}, 'confirmed update selected by default');
ok($mods{'B-Off'}{selected}, 'disabled mod updates are included');
ok(!$mods{'C-Broken'}{selected}, 'Does not work mods left out by default');
ok(!$mods{'D-Unconf'}{selected}, 'unconfirmed left out by default');

# Leave one out
$mods{'A-Old'}{selected} = 0;
$mods{'C-Broken'}{selected} = 1;
$mods{'C-Broken'}{include_optional} = 1;
my @picked = main::updates_mod_candidates($u);
is(join(',', sort map { $_->{name} } @picked), 'B-Off,C-Broken', 'Update all uses selection and optional includes');

# Failed check messaging
$state->{info}{thunderstore}{failed} = 1;
$u = main::collect_updates($state);
ok($u->{thunderstore_failed}, 'failed check is recorded');
like(main::updates_summary_line($state), qr/failed|available|Updates:/, 'summary stays useful after a failed check');

# Old list still shows updates from saved data
$state->{info}{thunderstore}{checked} = time - 48 * 3600;
$u = main::collect_updates($state);
ok((grep { $_->{name} eq 'B-Off' } @{ $u->{mods} }), 'old list still lists mod updates');

# UI: sections and ask cancel
$state->{screens} = [{ name => 'updates' }];
my @ids = map { $_->{id} } main::menu_items($state);
ok((grep { $_ eq 'sec h2macmods' } @ids), 'h2macmods section');
ok((grep { $_ eq 'sec Hell2Pomegranate' } @ids), 'Hell2Pomegranate section');
ok((grep { $_ eq 'sec Mods' } @ids), 'mods section');
ok((grep { $_ eq 'update_all' } @ids), 'Update all selected mods');
ok((grep { $_ eq 'h2_update' } @ids), 'h2macos update action');

# Multiple selected ask
$state->{updates} = $u;
for (@{ $u->{mods} }) {
    $_->{selected} = $_->{name} eq 'B-Off' ? 1 : 0;
    $_->{include_optional} = 0;
}
main::ask_to_update_selected_mods($state);
ok($state->{dialog}, 'asks before update all');
is($state->{dialog}{choice}, 'cancel', 'Cancel selected first');
main::cancel_dialog($state);
like($state->{message}, qr/Canceled/, 'cancel does not update');

done_testing();
