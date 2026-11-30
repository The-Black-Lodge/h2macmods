# Package checks. Every zip here is made up, and many are damaged or unsafe on purpose.
use strict;
use warnings;
use Test::More;
use Compress::Raw::Zlib ();
use Digest::SHA ();
use Errno ();
use JSON::PP ();
use SafeTest qw(setup load_app read_file write_file special_names tree);

my $root = setup();
my $home = "$root/home";
load_app();
write_file("$root/mods/plugins/A-Mod/main.lua", 'mod');
write_file("$home/outside", 'outside');
my $outside = tree("$root/mods");

my $manifest = '{"name":"Mod","version_number":"1.2.3","dependencies":["A-B-1.0.0"]}';
my $MODE = 0100644 << 16;

# Makes a zip. Each file is a hash of name, data, and any header values to change. Values ending in _local only
# change the file's own header. $options changes the end of the zip.
sub make_zip {
    my ($files, %options) = @_;
    my ($zip, $list, $count) = ($options{before} || '', '', 0);
    for my $file (@$files) {
        my %f    = (method => 8, flags => 0, attributes => $file->{name} =~ m{/\z} ? (040755 << 16) | 0x10 : $MODE, extra => '', %$file);
        my $data = defined $f{data} ? $f{data} : '';
        my $packed = $f{raw};
        if (!defined $packed) {
            $packed = $data;
            if ($f{method} == 8) {
                my ($deflate) = Compress::Raw::Zlib::Deflate->new(-WindowBits => -Compress::Raw::Zlib::MAX_WBITS(), -AppendOutput => 1);
                $packed = '';
                $deflate->deflate($data, $packed);
                $deflate->flush($packed);
            }
        }
        %f = (crc => Compress::Raw::Zlib::crc32($data), packed => length $packed, size => length $data, offset => length $zip, %f);
        my $l = sub { my ($name) = @_; exists $f{"${name}_local"} ? $f{"${name}_local"} : $f{$name} };
        $zip .= pack('a4 v5 V3 v2', $l->('mark') || "PK\3\4", 20, $l->('flags'), $l->('method'), 0, 0, $l->('crc'), $l->('packed'), $l->('size'),
            length $l->('name'), length $l->('extra')) . $l->('name') . $l->('extra') . $packed . ($f{after} || '');
        $list .= pack('a4 v6 V3 v5 V2', $f{list_mark} || "PK\1\2", 0x0314, 20, $f{flags}, $f{method}, 0, 0, $f{crc}, $f{packed}, $f{size},
            length $f{name}, length $f{extra}, 0, $f{disk} || 0, 0, $f{attributes}, $f{offset}) . $f{name} . $f{extra};
        $count++;
    }
    my %end = (disk => 0, first => 0, here => $count, count => $count, size => length $list, at => length $zip, comment => '', %options);
    my $zip64 = '';
    if ($options{zip64}) {
        my $at = length($zip) + length $list;
        $zip64 = pack('a4 Q< v2 V2 Q<4', "PK\6\6", 44, 45, 45, 0, 0, @end{qw(here count size at)}) . pack('a4 V Q< V', "PK\6\7", 0, $at, 1);
        @end{qw(here count size at)} = (0xFFFF, 0xFFFF, 0xFFFFFFFF, 0xFFFFFFFF);
    }
    return $zip . $list . ($options{gap} || '') . $zip64 . pack('a4 v4 V2 v', "PK\5\6", @end{qw(disk first here count size at)}, length $end{comment})
        . $end{comment} . ($options{end} || '');
}
sub main_files { return ({ name => 'manifest.json', data => $manifest }, @_) }
sub file { my ($name, %extra) = @_; return { name => $name, data => "data for $name", %extra } }

my $number = 0;
my ($folder, $result);
sub prepare {
    my ($bytes, %options) = @_;
    my $path = write_file("$home/zips/" . ++$number . '.zip', $bytes);
    $folder = "$home/out-$number";
    $result = eval { main::prepare_package($path, defined $options{size} ? $options{size} : length $bytes, $options{mod} || 'Author-Mod', $folder, $options{report}) };
    return $result ? 'ok' : $@;
}
# Checks that a package is rejected before anything is made.
sub rejects {
    my ($name, $pattern, $bytes, %options) = @_;
    my $error = do {
        no warnings qw(redefine once);
        my $real = \&main::write_all;
        my $wrote = 0;
        local *main::write_all = sub { $wrote++; $real->(@_) };
        my $found = prepare($bytes, %options);
        ok(!$wrote, "$name: no file data is saved");
        $found;
    };
    like($error, $pattern, "$name: rejected");
    ok(!-e $folder && !-l $folder, "$name: no folder is left");
}
sub places { return join ' ', sort keys %{ $result->{files} } }

# ---- Good packages ----
is(prepare(make_zip([main_files(file('plugins/main.lua'), file('plugins_data/data.pkg', method => 0), file('config/x.cfg'), file('icon.png'))])), 'ok', 'a normal package works');
is(places(), 'config/x.cfg plugins/icon.png plugins/main.lua plugins/manifest.json plugins_data/data.pkg', '...with every file in its place');
my $text = 'data for plugins/main.lua';
is_deeply($result->{files}{'plugins/main.lua'}, { size => length $text, sha256 => Digest::SHA::sha256_hex($text) }, '...and its size and checksum');
is(read_file("$folder/plugins/Author-Mod/main.lua"), $text, '...and its data');
is(read_file("$folder/plugins_data/Author-Mod/data.pkg"), 'data for plugins_data/data.pkg', '...with or without compression');
is_deeply([@$result{qw(package manifest mod_id)}], [JSON::PP->new->decode($manifest), '1.2.3', 'Author-Mod'], '...and the manifest and mod ID');
is((stat $folder)[2] & 07777, 0700, '...in a private folder');
is((stat "$folder/plugins/Author-Mod/main.lua")[2] & 0111, 0, '...and nothing can be run');

# r2modman's rules for where files go
for my $test (
    ['main.lua', 'plugins/main.lua'], ['x/main.lua', 'plugins/x/main.lua'], ['plugins/main.lua', 'plugins/main.lua'],
    ['Plugins/a.lua', 'plugins/a.lua'], ['PLUGINS_DATA/a', 'plugins_data/a'], ['x/y/config/z/a', 'config/z/a'], ['x/plugins/a.lua', 'plugins/a.lua'],
    ['plugins/config/a.lua', 'plugins/config/a.lua'], ['config/plugins/a', 'config/plugins/a'], ['plugins/Author-Mod/a', 'plugins/Author-Mod/a'],
    ['plugins', 'plugins/plugins'], ['x/plugins_data', 'plugins/x/plugins_data'], ['plugins2/a', 'plugins/plugins2/a'], ['plugins_data/cache/a', 'plugins_data/cache/a'],
) {
    my ($from, $to) = @$test;
    is(prepare(make_zip([main_files(file($from))])), 'ok', "$from can be used");
    is(places(), join(' ', sort $to, 'plugins/manifest.json'), "...and goes to $to");
}
my $other = '{"name":"Old","version_number":"0.5.0","dependencies":[]}';
for my $order (0, 1) {
    my @files = ({ name => 'manifest.json', data => $manifest }, { name => 'plugins/manifest.json', data => $other }, file('main.lua'));
    @files = reverse @files if $order;
    is(prepare(make_zip(\@files)), 'ok', 'a manifest in plugins can replace the main one');
    is(read_file("$folder/plugins/Author-Mod/manifest.json"), $other, '...in either order');
    is("$result->{package}{version_number} $result->{manifest}", '1.2.3 0.5.0', '...but the package keeps its own version');
}
rejects('two files in one place', qr/same location/, make_zip([main_files(file('x/plugins/a'), file('plugins/a'))]));

is(prepare(make_zip([main_files({ name => 'plugins/' }, { name => 'plugins/empty/' }, file('plugins/a', data => ''))])), 'ok', 'folders and empty files work');
is($result->{files}{'plugins/a'}{size}, 0, '...and an empty file is saved');
ok(!-e "$folder/plugins/Author-Mod/empty", '...but empty folders are not');
is(prepare(make_zip([main_files(file('a', attributes => 0))])), 'ok', 'files with no type work');
is(prepare(make_zip([main_files(file('a', flags => 8, crc_local => 0, packed_local => 0, size_local => 0, after => 'PK78' . 'x' x 12))])), 'ok', 'sizes after the data work');
is(prepare(make_zip([main_files(file('a'))], comment => 'A comment')), 'ok', 'a comment works');
is(prepare(make_zip([main_files(file('a'))], zip64 => 1)), 'ok', 'Zip64 works');
my $big = { name => 'b', data => 'data', size => 0xFFFFFFFF, packed => 0xFFFFFFFF, method => 0, extra => pack('v2 Q<2', 1, 16, 4, 4) };
is(prepare(make_zip([main_files($big)], zip64 => 1)), 'ok', '...including its sizes');
is($result->{files}{'plugins/b'}{size}, 4, '...which are correct');

my @progress;
my $large = join '', map { pack 'V', $_ * 2654435761 % 4294967296 } 1 .. 3_000_000;
is(prepare(make_zip([main_files(file('large', data => $large), file('small', data => 'x' x 20_000_000))]), report => sub { push @progress, [@_] }), 'ok', 'larger files work');
is($result->{files}{'plugins/large'}{sha256}, Digest::SHA::sha256_hex($large), '...and their data is correct');
is(-s "$folder/plugins/Author-Mod/small", 20_000_000, '...even if they compress very well');
cmp_ok(scalar @progress, '>', 3, 'there is progress');
ok(!grep({ $_->[0] > $_->[1] || $_->[1] != $progress[0][1] } @progress), '...with one real total');

# ---- Names ----
for my $name ('../a', 'plugins/../a', 'a/..', '/a', '//a', 'a//b', './a', 'a/./b', '..', '.', 'a\\b', '..\\a', 'C:/a', 'a:b', "a\0b", "a\nb", "a\x7f",
    "a\xe2\x80\xaeb", "a\xe2\x80\xa8b", "\xff\xfe", "caf\xe9", "a\xed\xa0\x80", 'x' x 256, join('/', ('x' x 100) x 10)) {
    rejects('name ' . ($name =~ s/[^ -~]/?/gr =~ s/^(.{30}).*/$1/r), qr/not safe|too long|not correct UTF-8/, make_zip([main_files(file($name))]));
}
rejects('an empty name', qr/not safe/, make_zip([main_files(file('', data => ''))]));
for my $name (special_names()) {
    next if $name =~ /[\\]/;
    is(prepare(make_zip([main_files(file("plugins/$name/$name"))])), 'ok', 'a special name works: ' . substr $name, 0, 20);
    ok(-f "$folder/plugins/Author-Mod/$name/$name", '...and stays the same');
}
for my $test (["caf\xc3\xa9", "cafe\xcc\x81"], ['File', 'file'], ["\xc3\x9f", 'ss'], ["\xce\xa3", "\xcf\x82"]) {
    my ($one, $two) = @$test;
    rejects("similar files $one", qr/too similar/, make_zip([main_files(file($one), file($two))]));
    rejects("similar folders $one", qr/too similar/, make_zip([main_files(file("plugins/$one/a"), file("plugins/$two/b"))]));
}
rejects('the same name twice', qr/more than one time/, make_zip([main_files(file('a'), file('a'))]));
rejects('a file used as a folder', qr/file and a folder/, make_zip([main_files(file('a'), file('a/b'))]));
rejects('a file used as a folder in a different place', qr/file and a folder/, make_zip([main_files(file('x/plugins/a'), file('plugins/a/b'))]));
for my $mod ('../x', 'A-B/C', 'AB', 'A-B-C', '', "A-B\n", 'A-..') {
    rejects("the mod name $mod", qr/mod name is not safe/, make_zip([main_files()]), mod => $mod) if $mod ne '';
}

# ---- Links and special files ----
for my $type (0120000, 0020000, 0060000, 0010000, 0140000, 0040000) {
    rejects(sprintf('file type %o', $type), qr/link or a special file/, make_zip([main_files(file('a', data => '/etc/hosts', attributes => ($type | 0777) << 16))]));
}
rejects('a folder that is really a link', qr/link or a special file/, make_zip([main_files({ name => 'a/', attributes => 0120777 << 16 })]));
rejects('a file marked as a folder', qr/not clearly/, make_zip([main_files(file('a', attributes => 0x10))]));
rejects('a folder with data', qr/folder that has data/, make_zip([main_files({ name => 'a/', data => 'x' })]));

# ---- Headers that don't match ----
my %changes = (
    name   => [name_local => 'b'], path => [name_local => '../a'], method => [method_local => 0], flags => [flags_local => 2],
    crc    => [crc_local => 1], packed => [packed_local => 1], size => [size_local => 1],
    'later size' => [flags => 8, size_local => 1], mark => [mark_local => 'PK00'],
);
for my $name (sort keys %changes) {
    rejects("a different $name", qr/header of a (?:does not match|is not correct)/, make_zip([main_files(file('a', @{ $changes{$name} }))]));
}
my $unicode_name = sub { my ($name) = @_; return pack('v2 C V', 0x7075, 5 + length $name, 1, 0) . $name };
rejects('a different Unicode name', qr/data that is not correct/, make_zip([main_files(file('a', extra => $unicode_name->('../b')))]));
rejects('...in its own header', qr/does not match/, make_zip([main_files(file('a', extra_local => $unicode_name->('../b')))]));
is(prepare(make_zip([main_files(file('a', extra => $unicode_name->('a')))])), 'ok', 'the same Unicode name works');
rejects('damaged extra data', qr/data that is not correct/, make_zip([main_files(file('a', extra => pack('v2', 5, 100)))]));
for my $flag (1, 0x40, 0x2000) {
    rejects("encryption flag $flag", qr/encrypted/, make_zip([main_files(file('a', flags => $flag))]));
}
rejects("method $_", qr/cannot read a/, make_zip([main_files(file('a', method => $_, raw => 'x'))])) for 1, 9, 12, 14, 99;
rejects('a file on another disk', qr/more than one disk/, make_zip([main_files(file('a', disk => 1))]));
rejects('data used two times', qr/not in the correct location/, make_zip([main_files(file('a', data => 'same'), file('a2', data => 'same', offset => 0))]));
rejects('data past the list', qr/not (?:in the correct location|correct)/, make_zip([main_files(file('a', offset => 1_000_000))]));
rejects('data larger than the zip', qr/not in the correct location|does not match/, make_zip([main_files(file('a', packed => 1_000_000, packed_local => 1_000_000))]));

# ---- Damaged data ----
rejects('a wrong checksum', qr/a is not correct/, make_zip([main_files(file('a', crc => 5))]));
rejects('a wrong checksum without compression', qr/a is not correct/, make_zip([main_files(file('a', method => 0, crc => 5))]));
rejects('a size that is too small', qr/a is not correct/, make_zip([main_files(file('a', size => 2))]));
rejects('a size that is too large', qr/a is not correct/, make_zip([main_files(file('a', size => 200))]));
rejects('different sizes without compression', qr/size of a is not correct/, make_zip([main_files(file('a', method => 0, size => 2))]));
rejects('data that cannot be unpacked', qr/a is not correct/, make_zip([main_files(file('a', raw => "\xff" x 50))]));
rejects('no data', qr/a is not correct/, make_zip([main_files(file('a', raw => ''))]));
{
    my ($deflate) = Compress::Raw::Zlib::Deflate->new(-WindowBits => -Compress::Raw::Zlib::MAX_WBITS(), -AppendOutput => 1);
    my $packed = '';
    $deflate->deflate('data', $packed);
    $deflate->flush($packed);
    rejects('extra data after the end', qr/a is not correct/, make_zip([main_files(file('a', data => 'data', raw => $packed . 'extra'))]));
    rejects('data that stops early', qr/a is not correct/, make_zip([main_files(file('a', data => 'data', raw => substr $packed, 0, -2))]));
}
# Even damage in the last file stops everything.
rejects('damage in the last file', qr/z is not correct/, make_zip([main_files((map { file("file$_") } 1 .. 20), file('z', crc => 1))]));

my $good = make_zip([main_files(file('plugins/a'))]);
for my $cut (1, 10, 22, 60, length($good) - 30, length($good) - 10) {
    rejects("$cut bytes missing", qr/damaged|too small/, substr $good, 0, -$cut);
}
rejects('an empty file', qr/too small/, '');
rejects('something else', qr/end is not clear/, 'x' x 1000);
rejects('a size that does not match the list', qr/size is not correct/, $good, size => length($good) + 1);
rejects('a size that is not a number', qr/size is not correct/, $good, size => 'x');
rejects('data after the end', qr/end is not clear/, make_zip([main_files(file('a'))], end => 'x'));
rejects('a second end', qr/end is not clear/, make_zip([main_files(file('a'))], comment => pack('a4 v4 V2 v', "PK\5\6", (0) x 7)));
rejects('data before the list ends', qr/list of files is not correct/, make_zip([main_files(file('a'))], gap => 'gap'));
for my $test ([disk => 1], [first => 1], [here => 1], [count => 5], [size => 5], [at => 5], [here => 0, count => 0], [here => 1, count => 1], [here => 3, count => 3]) {
    rejects("a wrong end: @$test", qr/more than one disk|list of files|data that is not|file/, make_zip([main_files(file('a'))], @$test));
}
rejects('a wrong mark in the list', qr/not complete/, make_zip([main_files(file('a', list_mark => 'PK00'))]));
# Change each byte of a small zip. It's either rejected, or the files and their data are exactly the same.
prepare($good);
my $expected = tree($folder);
my @different;
for my $at (0 .. length($good) - 1) {
    my $changed = $good;
    substr($changed, $at, 1) = chr(ord(substr $changed, $at, 1) ^ 0x55);
    next if prepare($changed) ne 'ok';
    my $now = tree($folder);
    push @different, $at if join("\0", map { $_, $now->{$_} } sort keys %$now) ne join("\0", map { $_, $expected->{$_} } sort keys %$expected);
}
is_deeply(\@different, [], 'changing any one byte never changes what is unpacked');

# ---- Limits ----
{
    my $small = make_zip([main_files(file('a', data => 'x' x 100_000))]);
    no warnings 'once';
    my $limits = \%main::ZIP_LIMITS;
    for my $test ([files => 1, qr/too many files/], [list => 50, qr/too many files/], [size => 50_000, qr/too large when it is unpacked/]) {
        my ($name, $value, $error) = @$test;
        local $limits->{$name} = $value;
        rejects("over the limit: $name", $error, $small);
    }
    local $limits->{always} = 50_000;
    rejects('a zip that unpacks to an unreasonable size', qr/too large when it is unpacked/, $small);
    $limits->{always} = 200_000;
    is(prepare($small), 'ok', '...but not if it is small enough');
    local $limits->{always} = 0;
    is(prepare(make_zip([main_files(file('a', data => substr($large, 0, 1_000_000)))])), 'ok', 'a large package works if its size is reasonable');
}
cmp_ok($main::ZIP_LIMITS{size}, '>', 10 * 1024 ** 3, 'the real limit allows large mods');

# ---- Manifests ----
for my $bad (undef, '', '{', '[]', '{}', '{"name":"x","version_number":"1.0.0"}', '{"name":"x","version_number":[],"dependencies":[]}', '{"name":"x","version_number":"1","dependencies":[{}]}') {
    rejects('manifest ' . (defined $bad ? $bad : 'missing'), qr/correct manifest/, make_zip([defined $bad ? { name => 'manifest.json', data => $bad } : (), file('a')]));
}
is(prepare(make_zip([{ name => 'manifest.json', data => "\xEF\xBB\xBF$manifest" }])), 'ok', 'a byte order mark is fine');
rejects('a very large manifest', qr/manifest is too large/, make_zip([{ name => 'manifest.json', data => ' ' x 2_000_000 }]));

# ---- Saving ----
symlink "$home/outside", "$home/link.zip" or die $!;
ok(!eval { main::prepare_package("$home/link.zip", 7, 'A-B', "$home/new"); 1 }, 'the package cannot be a link');
write_file("$home/theirs/file", 'keep');
my $path = write_file("$home/good.zip", $good);
ok(!eval { main::prepare_package($path, length $good, 'A-B', "$home/theirs"); 1 }, 'an existing folder is never used');
is(read_file("$home/theirs/file"), 'keep', '...or changed');
{
    no warnings qw(redefine once);
    my ($real, $count) = (\&main::write_all, 0);
    local *main::write_all = sub { return $real->(@_) if ++$count < 2; $! = Errno::ENOSPC(); die "$!\n" };
    like(prepare($good), qr/Cannot save.*No space left/, 'a full disk gives its cause');
    ok(!-e $folder, '...and leaves no files');
}
is_deeply(tree("$root/mods"), $outside, 'no package changed an installed mod');
is(read_file("$home/outside"), 'outside', '...or any other file');

done_testing();
