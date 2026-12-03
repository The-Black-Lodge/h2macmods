# Finds Hell2Pomegranate in the game without a scan. Uses only files in this test's folder.
use strict;
use warnings;
use Test::More;
use SafeTest qw(setup load_app make_command write_file);

my $root = setup();
load_app(pgrep => make_command('pgrep', 'exit 1;'));

my $app    = "$root/game/Hades II.app";
my $active = "$app/Contents/Frameworks/libsdkencryptedappticket.dylib";
my $orig   = "$app/Contents/Frameworks/libsdkencryptedappticket.orig.dylib";
my $mark   = 'hell2pomegranate-version:0.1.0';

sub fresh {
    my $state = main::new_state(root => "$root/mods", data_root => "$root/home/data", cache_root => "$root/home/cache");
    $state->{game} = { app => $app, version => '1', build => '1', flags => '4' };
    return $state;
}

# ---- file_has_text ----
write_file("$root/small", "abc${mark}def");
ok(main::file_has_text("$root/small", 'hell2pomegranate-version:'), 'finds the text in a small file');
ok(!main::file_has_text("$root/small", 'not here'), '...and not text that is not there');
# The text crosses the border between two parts of the read.
write_file("$root/split", ('x' x (1024 * 1024 - 10)) . $mark);
ok(main::file_has_text("$root/split", 'hell2pomegranate-version:'), 'finds the text across two reads');
ok(!main::file_has_text("$root/missing", 'x'), 'a missing file does not have the text');
symlink "$root/small", "$root/link" or die "Can't make a link: $!\n";
ok(!main::file_has_text("$root/link", 'hell2pomegranate-version:'), 'a link is not read');

# ---- loader_present ----
ok(!main::loader_present(main::new_state(root => "$root/mods", data_root => "$root/home/data", cache_root => "$root/home/cache")),
    'without the game location, it is not present');
ok(!main::loader_present(fresh()), 'without the game files, it is not present');
write_file($active, "start ${mark} end");
ok(!main::loader_present(fresh()), 'without the .orig library, it is not present');
write_file($orig, 'the original');
my $state = fresh();
ok(main::loader_present($state), 'the mark and the .orig library make it present');
ok($state->{loader_present}{present}, '...and the answer is kept for the next draw');
write_file($active, 'the original library, no mark');
ok(!main::loader_present($state), 'a changed library is read again');
unlink $active;
symlink $orig, $active or die "Can't make a link: $!\n";
ok(!main::loader_present(fresh()), 'a link in place of the library is not present');
unlink $active;
write_file($active, "start ${mark} end");
unlink $orig;
symlink $active, $orig or die "Can't make a link: $!\n";
ok(!main::loader_present(fresh()), 'a link in place of the .orig library is not present');

# ---- Home ----
unlink $orig;
write_file($orig, 'the original');
$state = fresh();
$state->{screens} = [{ name => 'landing' }];
my %ids = map { $_->{id} => $_ } main::menu_items($state);
ok($ids{modded}{run} && !$ids{modded}{error}, 'Start modded can start when Hell2Pomegranate is present, without a scan');
unlink $active;
write_file($active, 'the original library, no mark');
%ids = map { $_->{id} => $_ } main::menu_items($state);
ok($ids{modded}{error} && !$ids{modded}{run}, 'Start modded is dimmed when Hell2Pomegranate is not present');
like($ids{modded}{error}, qr/Hell2Pomegranate/, '...and the reason names Hell2Pomegranate');
ok($ids{unmodded}{run}, '...and Start unmodded can still start');

done_testing();
