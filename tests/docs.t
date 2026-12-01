# README and changelog: local files, safe format, size limit, Thunderstore ask. No internet, game, or Steam.
use strict;
use warnings;
use utf8;
use Test::More;
use JSON::PP ();
use Time::HiRes ();
use SafeTest qw(setup load_app make_mod make_command package_data write_file read_file);

my $root = setup();
my $mods = "$root/mods";
my $home = $ENV{HOME};
write_file("$home/site-doc", JSON::PP->new->utf8->encode({
    readme => "# Title\n\n- item\n\nSee [site](https://example.com) and ![pic](https://example.com/a.png)\n<script>bad()</script>\n",
    changelog => "## 1.0.0\n\n- fixed\n",
    latest => { version_number => '2.0.0' },
}));
load_app(
    pgrep => make_command('pgrep', 'exit 1;'),
    curl  => make_command('curl', <<'CODE'),
my $url = $ARGV[-1];
open my $log, '>>', "$ENV{HOME}/requests" or die;
print {$log} "$url\n";
if ($url =~ /missing/) { exit 22 }
open my $f, '<:raw', "$ENV{HOME}/site-doc" or exit 22;
print <$f>;
CODE
);

$ENV{H2_DOC_URL_TEMPLATE} = 'https://example.com/package/%s/%s/';

# ---- Safe formatting ----
my $formatted = main::format_mod_document(<<'MD');
# Hello

- one
1. two

[Link](https://example.com/x) and ![Alt text](https://example.com/y.png)
<script>alert(1)</script>
MD
like($formatted, qr/Hello/, 'keeps heading text');
unlike($formatted, qr/^#/m, 'strips markdown heading marks');
like($formatted, qr/^- one/m, 'formats list items');
like($formatted, qr/Link \(https:\/\/example.com\/x\)/, 'shows link addresses');
like($formatted, qr/Image: Alt text \(https:\/\/example.com\/y.png\)/, 'shows image descriptions without loading');
unlike($formatted, qr/script|alert/i, 'removes script content');
unlike($formatted, qr/\e|\x07/, 'removes control text');

# ---- Local files ----
make_mod($mods, 'A-On');
write_file("$mods/plugins/A-On/README.md", "# Local\n\nInstalled copy.\n");
write_file("$mods/plugins/A-On/CHANGELOG.md", "## Notes\n");
my $state = main::new_state(root => $mods, data_root => "$home/data", cache_root => "$home/cache");
$state->{all} = main::prepare_rows([package_data('A-On', version => '1.2.0')]);
$state->{mods} = main::inspect_mods($mods);
$state->{records}{'A-On'} = { version => '1.2.0', confirmed => 1, source => 'thunderstore' };
main::update_lists($state);
main::go_to($state, 'details', mod => 'A-On');

my ($readme) = grep { $_->{id} eq 'readme local' } main::menu_items($state);
ok($readme && $readme->{run}, 'installed README action exists');
$readme->{run}->();
is(main::screen($state)->{name}, 'document', 'opens the document screen');
like(main::screen($state)->{text}, qr/Local/, 'shows local README text');
like(main::screen($state)->{note}, qr/different from the Thunderstore/, 'warns the file can differ');
is(main::screen($state)->{version}, '1.2.0', 'shows the installed version');

main::go_back($state);
my ($clog) = grep { $_->{id} eq 'changelog local' } main::menu_items($state);
$clog->{run}->();
like(main::screen($state)->{text}, qr/Notes/, 'shows local changelog');

# Missing file
make_mod($mods, 'B-Bare');
$state->{all} = main::prepare_rows([package_data('A-On'), package_data('B-Bare')]);
$state->{mods} = main::inspect_mods($mods);
main::update_lists($state);
main::go_to($state, 'details', mod => 'B-Bare');
(grep { $_->{id} eq 'readme local' } main::menu_items($state))[0]{run}->();
like(main::screen($state)->{error}, qr/no README/i, 'missing README is an error on the page');
main::go_back($state);
ok((grep { $_->{id} eq 'name' } main::menu_items($state)), 'other details stay available');

# ---- Large data ----
my $big = 'x' x (200_000 + 50);
my $path = main::find_mod_document("$mods/plugins/A-On", 'readme');
write_file($path, $big);
my ($raw, $truncated) = main::read_mod_document_file($path);
ok($truncated, 'marks oversized files');
is(length $raw, 200_000, '...and keeps only the limit');

# ---- Thunderstore: first notice, then download ----
$state->{docs_notice} = 0;
main::go_to($state, 'details', mod => 'A-On');
my ($remote) = grep { $_->{id} eq 'readme thunderstore' } main::menu_items($state);
$remote->{run}->();
ok($state->{dialog}, 'first Thunderstore load asks first');
like(join(' ', @{ $state->{dialog}{text} || [] }), qr/A-On/, '...and names the mod');
# Cancel first
$state->{deliberate} = 1;
main::handle_action($state, 'escape', 20);
ok(!$state->{dialog}, 'cancel closes the notice');
unlike((-f "$home/requests" ? read_file("$home/requests") : ''), qr/package/, 'cancel does not download');

$remote->{run}->();
# Confirm Load: select the action button. Dialog starts on Cancel; move to Load.
$state->{deliberate} = 1;
main::handle_action($state, 'right', 20);
$state->{deliberate} = 1;
main::handle_action($state, 'enter', 20);
ok($state->{docs_notice}, 'confirm remembers the first notice');

my $end = Time::HiRes::time() + 5;
while (@{ $state->{tasks} } && Time::HiRes::time() < $end) {
    main::check_tasks($state->{tasks});
    Time::HiRes::sleep(0.01);
}
is(main::screen($state)->{name}, 'document', 'download opens the document page');
like(main::screen($state)->{text}, qr/Title/, 'shows Thunderstore README');
like(main::screen($state)->{text}, qr/Image: pic/, 'formats remote images safely');
like(main::screen($state)->{version}, qr/2\.0\.0/, 'uses the Thunderstore version when present');
like(read_file("$home/requests"), qr/example.com\/package\/A\/On/, 'requested the package text');

# Cache until close: second load does not request again
write_file("$home/requests", '');
main::go_back($state);
($remote) = grep { $_->{id} eq 'readme thunderstore' } main::menu_items($state);
$remote->{run}->();
is(read_file("$home/requests"), '', 'cached Thunderstore text is not requested again');
like(main::screen($state)->{text}, qr/Title/, '...and still shows');

# Closed page cancels in-progress download
write_file("$home/site-doc", JSON::PP->new->utf8->encode({ readme => 'slow', latest => { version_number => '3.0.0' } }));
# Force uncached changelog download, then leave
delete $state->{docs}{ main::doc_cache_key('A-On', 'changelog', 'thunderstore') };
main::go_back($state) while main::screen($state)->{name} eq 'document';
main::go_to($state, 'details', mod => 'A-On');
my ($rclog) = grep { $_->{id} eq 'changelog thunderstore' } main::menu_items($state);
$rclog->{run}->();
ok(main::screen($state)->{activity}, 'download is tracked on the page');
main::go_back($state);
is(main::screen($state)->{name}, 'details', 'closing the page goes back');
# Activity should be canceled
my ($act) = @{ $state->{activity} };
ok($act->{status} eq 'canceled' || $act->{status} eq 'complete' || $act->{status} eq 'failed',
    'leaving the page stops or finishes the download task');

# Failed download keeps details usable
$ENV{H2_DOC_URL_TEMPLATE} = 'https://example.com/missing/%s/%s/';
delete $state->{docs}{ main::doc_cache_key('A-On', 'readme', 'thunderstore') };
main::go_to($state, 'details', mod => 'A-On');
($remote) = grep { $_->{id} eq 'readme thunderstore' } main::menu_items($state);
$remote->{run}->();
$end = Time::HiRes::time() + 5;
while (@{ $state->{tasks} } && Time::HiRes::time() < $end) {
    main::check_tasks($state->{tasks});
    Time::HiRes::sleep(0.01);
}
like(main::screen($state)->{error} || '', qr/cannot download|did not supply|curl|fail/i, 'failed download shows an error');
main::go_back($state);
ok((grep { $_->{id} eq 'name' } main::menu_items($state)), 'details remain after a README error');

done_testing();
