# Windows PE and review checks on invented files. No network, game, or Steam.
use strict;
use warnings;
use Test::More;
use SafeTest qw(setup load_app);

my $root = setup();
load_app();

# Valid PE: MZ + e_lfanew + PE\0\0
sub pe_at {
    my ($offset) = @_;
    my $buf = "MZ" . ("\0" x (0x3c - 2));
    $buf .= pack('V', $offset);
    $buf .= "\0" x ($offset - length $buf) if length $buf < $offset;
    $buf .= "PE\0\0" . ("\0" x 64);
    return $buf;
}

# Valid PE at start
my $pe = pe_at(0x80);
my $hit = main::find_windows_pe($pe);
ok($hit, 'finds a valid PE header');
is($hit->{offset}, 0x80, '...at the PE offset');

# Bad MZ only
ok(!main::find_windows_pe("MZ" . ("\0" x 200)), 'MZ without PE is not enough');

# Bad PE signature
my $bad = pe_at(0x80);
substr($bad, 0x80, 4) = 'PX\0\0';
ok(!main::find_windows_pe($bad), 'rejects a bad PE signature');

# Offset past 64 KB
my $far = pe_at(70_000);
$hit = main::find_windows_pe($far);
ok($hit, 'follows a PE offset past 64 KB');
is($hit->{offset}, 70_000, '...to the far header');

# Renamed file: content matters, not extension
my $file = main::examine_mod_bytes($pe, 'tool.txt');
ok((grep { $_->{check} eq 'windows_native' } @{ $file->{does_not_work} }), 'renamed PE is Does not work');

# Lua review flags
my $lua = main::examine_mod_bytes("os.execute('cmd')\n", 'main.lua');
ok((grep { $_->{check} eq 'program_start' } @{ $lua->{needs_review} }), 'os.execute needs review');

$lua = main::examine_mod_bytes("rom.memory.read(1)\n", 'mem.lua');
ok(!@{ $lua->{does_not_work} || [] }, 'rom.memory alone is not Does not work');
ok(!@{ $lua->{needs_review} || [] }, '...and is not Needs review by itself');

$lua = main::examine_mod_bytes("require('foo.dll')\n", 'native.lua');
ok((grep { $_->{check} eq 'native_module' } @{ $lua->{needs_review} }), 'native require needs review');

# Lua bytecode signature
my $bc = "\x1bLua" . ("\0" x 20);
$lua = main::examine_mod_bytes($bc, 'x.luac');
ok((grep { $_->{check} eq 'lua_bytecode' } @{ $lua->{needs_review} }), 'bytecode needs review');

# Extension without PE is review, not proof
my $fake = main::examine_mod_bytes("not a pe file at all\n", 'fake.dll');
ok(!(grep { $_->{check} eq 'windows_native' } @{ $fake->{does_not_work} }), 'dll extension without PE is not Does not work');
ok((grep { $_->{check} eq 'windows_extension' } @{ $fake->{needs_review} }), '...but needs review');

done_testing();
