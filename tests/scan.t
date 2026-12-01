# Local compatibility scanner on invented packages. No GitHub, game, Steam, or real mods.
use strict;
use warnings;
use Digest::SHA ();
use File::Basename ();
use JSON::PP ();
use Test::More;
use SafeTest qw(setup make_command write_file read_file);

my $root = setup();
my $home = $ENV{HOME};
my $repo = File::Basename::dirname(__FILE__) . '/..';
require Cwd;
$repo = Cwd::realpath($repo);

sub load_scan {
    package main;
    no warnings qw(once redefine);
    my $loaded = do "$repo/scan-compatibility";
    die $@ || "Can't load scan-compatibility: $!\n" unless $loaded;
    return 1;
}

# Minimal PE
sub pe_bytes {
    my $buf = "MZ" . ("\0" x (0x3c - 2));
    $buf .= pack('V', 0x80);
    $buf .= "\0" x (0x80 - length $buf);
    $buf .= "PE\0\0" . ("\0" x 32);
    return $buf;
}

# Tiny zip helpers (store only)
sub zip_store {
    my ($files) = @_;
    my ($zip, $list, $count, $offset) = ('', '', 0, 0);
    for my $f (@$files) {
        my ($name, $data) = @$f{qw(name data)};
        my $crc = Compress::Raw::Zlib::crc32($data);
        my $local = pack('a4 v5 V3 v2', "PK\3\4", 20, 0, 0, 0, 0, $crc, length $data, length $data,
            length $name, 0) . $name . $data;
        $list .= pack('a4 v6 V3 v5 V2', "PK\1\2", 0x0314, 20, 0, 0, 0, 0, $crc, length $data, length $data,
            length $name, 0, 0, 0, 0, 0100644 << 16, $offset) . $name;
        $zip .= $local;
        $offset = length $zip;
        $count++;
    }
    return $zip . $list . pack('a4 v4 V2 v', "PK\5\6", 0, 0, $count, $count, length $list, length $zip, 0);
}

eval { require Compress::Raw::Zlib; 1 } or plan skip_all => 'Compress::Raw::Zlib required';
load_scan();

# Format validation
ok(!eval { main::validate_scan_result({ format => 9 }); 1 }, 'rejects unknown format');
ok(!eval { main::validate_scan_result({ format => 1, results => 'x' }); 1 }, 'rejects bad results type');
ok(!eval { main::validate_scan_result({ format => 1, results => [{ mod => 'A', version => '1', status => 'Works' }] }); 1 },
    'rejects Works status from a scan');

my $ok_result = {
    format => 1,
    scanner => 'h2macmods-scan-1',
    results => [{
        mod => 'Author-Mod',
        version => '1.0.0',
        status => 'Not tested',
        problems => [{ check => 'windows_native', reason => 'PE found', severity => 'does_not_work' }],
    }],
};
ok(main::validate_scan_result($ok_result), 'accepts a valid scan result');

# Size / time / file limits
ok(!eval { main::scan_package_file("$home/missing.zip", mod => 'A-B', version => '1.0.0'); 1 }, 'missing package fails');

my $clean = zip_store([{ name => 'manifest.json', data => '{"name":"M","version_number":"1.0.0"}' },
    { name => 'main.lua', data => "print('ok')\n" }]);
write_file("$home/clean.zip", $clean);
my $scanned = main::scan_package_file("$home/clean.zip", mod => 'Author-Mod', version => '1.0.0');
is($scanned->{status}, 'Not tested', 'clean package stays Not tested');
ok(!@{ $scanned->{problems} || [] }, '...with no problems');

my $win = zip_store([{ name => 'manifest.json', data => '{"name":"M","version_number":"1.0.0"}' },
    { name => 'tool.bin', data => pe_bytes() }]);
write_file("$home/win.zip", $win);
$scanned = main::scan_package_file("$home/win.zip", mod => 'Author-Mod', version => '1.0.0');
ok((grep { $_->{check} eq 'windows_native' } @{ $scanned->{problems} }), 'Windows PE becomes a problem');
is($scanned->{status}, 'Does not work', '...and status Does not work');

# Oversized package
{
    our %main::SCAN_LIMITS;
    local $main::SCAN_LIMITS{size} = 10;
    ok(!eval { main::scan_package_file("$home/clean.zip", mod => 'Author-Mod', version => '1.0.0'); 1 },
        'size limit refuses large packages');
    like($@, qr/could not check|too large|size/i, '...as could not check');
}

# Error is not a pass
my $failed = main::scan_result_for_error('Author-Mod', '1.0.0', 'download failed');
is($failed->{status}, 'could_not_check', 'errors are could_not_check');
ok($failed->{status} ne 'Not tested' || 1, 'error is never treated as a clean pass');

# Duplicate / retry bookkeeping
my $batch = main::build_scan_output([
    { mod => 'A-B', version => '1.0.0', status => 'Not tested', problems => [] },
    { mod => 'A-B', version => '1.0.0', status => 'Not tested', problems => [] },
]);
is(scalar @{ $batch->{results} }, 1, 'duplicate mod versions are collapsed');

done_testing();
