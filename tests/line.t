# Troubleshooting line build, encode, preview, copy, and cleanup. Invented mods only.
use strict;
use warnings;
use utf8;
use Test::More;
use SafeTest qw(setup load_app make_command make_folder write_file read_file package_data);

my $root = setup();
my $home = "$root/home";
my $data = "$home/data";
my $clip = "$home/clipboard";
load_app(
    pgrep  => make_command('pgrep', 'exit 1;'),
    open   => make_command('open', 'open my $f, ">>", "$ENV{HOME}/opened"; print $f "@ARGV\n";'),
    pbcopy => make_command('pbcopy', 'local $/; my $t = <STDIN>; open my $f, ">", "$ENV{HOME}/clipboard" or exit 1; print $f $t;'),
    sw_vers => make_command('sw_vers', 'print "15.2\n";'),
);

sub state_with {
    my (%extra) = @_;
    return {
        data_root => $data,
        all => [],
        mods => {},
        records => {},
        info => {},
        libraries => { state => 'not_installed' },
        %extra,
    };
}

# ---- Basic build: versions, unknown, local build ----
{
    my $state = state_with(
        libraries => { state => 'installed', h2macos_version => '0.2.0', active => { local => 1 } },
        game => { version => '1.0', depot => '123', manifest => '456' },
        info => { compatibility => { number => '7', date => '2026-01-02', data => { mods => {} } } },
        mods => { 'Author-Sample' => 'on', 'Local-Only' => 'off' },
        records => { 'Author-Sample' => { version => '1.2.3', confirmed => 1 } },
        all => [
            { package => { full_name => 'Author-Sample' }, local => 0 },
            { package => { full_name => 'Local-Only' }, local => 1 },
        ],
    );
    my $data_full = main::build_troubleshooting_data($state);
    is($data_full->{format}, 1, 'includes format version');
    is($data_full->{h2macos}, 'local build', 'local h2macos is labeled local build');
    is($data_full->{game}, '1.0', 'includes game version');
    is($data_full->{macos}, '15.2', 'includes macOS version');
    is($data_full->{depot}, '123', 'includes depot');
    is($data_full->{manifest}, '456', 'includes manifest');
    is($data_full->{compatibility_number}, '7', 'includes compatibility number');
    is(scalar @{ $data_full->{mods} }, 2, 'lists both mods by default');
    my ($sample) = grep { $_->{name} =~ /Sample/ } @{ $data_full->{mods} };
    is($sample->{version}, '1.2.3', 'confirmed version');
    ok($sample->{confirmed}, '...marked confirmed');
    my ($local) = grep { $_->{name} =~ /Local/ } @{ $data_full->{mods} };
    is($local->{version}, 'unknown', 'missing record version is unknown');
    ok(!$local->{confirmed}, '...and unconfirmed');
    is($local->{state}, 'disabled', 'off maps to disabled');

    my $hidden = main::build_troubleshooting_data($state, hide_local_names => 1);
    is($hidden->{local_mods_hidden}, 1, 'hide keeps local mod count');
    is(scalar @{ $hidden->{mods} }, 1, '...and drops the name');
    ok(!(grep { $_->{name} =~ /Local/ } @{ $hidden->{mods} }), '...Local-Only not listed');
}

# ---- Unknown / missing data ----
{
    my $state = state_with();
    my $data_u = main::build_troubleshooting_data($state);
    is($data_u->{h2macos}, 'not installed', 'missing loader');
    is($data_u->{game}, 'unknown', 'missing game version');
    is($data_u->{depot}, 'unknown', 'missing depot');
    is($data_u->{manifest}, 'unknown', 'missing manifest');
    is($data_u->{compatibility_number}, 'unknown', 'missing compatibility');
    ok((grep { $_->{kind} eq 'setup' } @{ $data_u->{problems} }), 'game not found is a setup problem');
    ok((grep { $_->{kind} eq 'compatibility' } @{ $data_u->{problems} }), 'missing list is a compatibility problem');
}

# ---- Problem data: unfinished, game files, h2macos, duplicate, known ----
{
    my $checked = 1_700_000_000;
    my $state = state_with(
        game => { version => '1.0', depot => '1', manifest => '2' },
        info => { compatibility => { number => '1', data => {} } },
        change => { kind => 'stuck' },
        game_files => { status => 'intact', changed_count => 0, size_only => 1, checked => $checked },
        libraries => { state => 'damaged' },
        mods => { 'Author-Dup' => 'both' },
        all => [ { package => { full_name => 'Author-Dup' }, local => 0 } ],
        known_problems => [
            { kind => 'dependency', text => 'Author-Dup needs Author-Missing' },
            { kind => 'setup', text => 'secret Local-Hidden broken', local => 1 },
        ],
    );
    my $shown = main::build_troubleshooting_data($state);
    ok((grep { $_->{text} eq 'unfinished change' } @{ $shown->{problems} }), 'unfinished change');
    my ($gf) = grep { $_->{kind} eq 'game_files' } @{ $shown->{problems} };
    like($gf->{text}, qr/size check/, 'size check is not called intact');
    unlike($gf->{text}, qr/intact/i, '...never says intact');
    ok((grep { $_->{text} =~ /h2macos damaged/ } @{ $shown->{problems} }), 'h2macos state');
    ok((grep { $_->{kind} eq 'duplicate' } @{ $shown->{problems} }), 'duplicate status');
    ok((grep { $_->{kind} eq 'dependency' } @{ $shown->{problems} }), 'known dependency problem');

    my $hide = main::build_troubleshooting_data($state, hide_local_names => 1);
    ok(!(grep { $_->{text} =~ /Local-Hidden/ } @{ $hide->{problems} }), 'hidden local names leave problem text');
}

# ---- Special characters in names ----
{
    my $name = "Author-Caf\x{e9}";
    my $state = state_with(
        game => { version => '1', depot => '1', manifest => '1' },
        info => { compatibility => { number => '1', data => {} } },
        mods => { $name => 'on' },
        records => { $name => { version => '0.1.0', confirmed => 1 } },
        all => [ { package => { full_name => $name }, local => 0 } ],
    );
    my $built = main::build_troubleshooting_data($state);
    my $line = main::encode_troubleshooting_line($built);
    like($line, qr/\AH2M1\.[A-Za-z0-9_-]+\.[0-9a-f]{8}\z/, 'line uses label.payload.crc');
    my $decoded = main::decode_troubleshooting_line($line);
    is($decoded->{label}, 'H2M1', 'round-trip label');
    is($decoded->{data}{mods}[0]{name}, main::display_name($name), 'special characters survive');
}

# ---- Preview lines ----
{
    my $built = main::build_troubleshooting_data(state_with(
        game => { version => '9', depot => 'd', manifest => 'm' },
        info => { compatibility => { number => '3', date => 'today', data => {} } },
        libraries => { state => 'installed', h2macos_version => '1.0.0' },
    ));
    my @preview = main::troubleshooting_preview_lines($built);
    ok((grep { /h2macmods:/ } @preview), 'preview shows app');
    ok((grep { /h2macos: 1\.0\.0/ } @preview), 'preview shows loader');
    ok((grep { /Depot: d/ } @preview), 'preview shows depot');
    ok((grep { /Problems:/ } @preview), 'preview lists problems');
}

# ---- Encode damage and Discord marks ----
{
    my $built = { format => 1, created => 1, app => '0.1.0-dev', h2macos => '1', game => '1',
        macos => '15', depot => '1', manifest => '1', compatibility_number => '1',
        compatibility_date => 'unknown', mods => [], local_mods_hidden => 0, problems => [] };
    my $line = main::encode_troubleshooting_line($built);
    my $ok = main::decode_troubleshooting_line("```\n$line\n```");
    ok($ok->{data}, 'strips Discord code marks');
    my $bad = $line;
    substr($bad, -1, 1) = $bad =~ /0\z/ ? '1' : '0';
    ok(!eval { main::decode_troubleshooting_line($bad); 1 }, 'bad check value fails');
}

# ---- Long lines: private file, no shortening ----
{
    my %mods;
    my @all;
    my %records;
    my @known;
    for my $i (1 .. 120) {
        my $n = sprintf 'Author-LongMod%03d-%s', $i, join '', map { chr(97 + (($i * 3 + $_) % 26)) } 0 .. 24;
        $mods{$n} = 'on';
        $records{$n} = { version => sprintf('1.%d.%d-%s', $i, $i * 7, scalar reverse $n), confirmed => 1 };
        push @all, { package => { full_name => $n }, local => 0 };
        push @known, { kind => 'setup', text => "unique problem $i " . ('x' x 40) . " $n" };
    }
    my $state = state_with(
        game => { version => '1.0', depot => '111', manifest => '222' },
        info => { compatibility => { number => '9', date => '2026-02-02', data => {} } },
        libraries => { state => 'installed', h2macos_version => '0.9.0' },
        mods => \%mods, records => \%records, all => \@all,
        known_problems => \@known,
    );
    my $built = main::build_troubleshooting_data($state);
    my $line = main::encode_troubleshooting_line($built);
    ok(length($line) > 1900, 'many unique mods make a long line') or diag('length=' . length($line));
    my $path = main::save_troubleshooting_line_file($data, $line);
    ok(-f $path && !-l $path, 'long line saved as a private file');
    is(read_file($path), $line, '...full text, not shortened');
    like($path, qr{log-shares/\d+-\d+-line\.txt\z}, '...under log-shares');
    my $decoded = main::decode_troubleshooting_line($line);
    is(scalar @{ $decoded->{data}{mods} }, 120, 'long line keeps every mod');
}

# ---- Copy errors ----
{
    $main::COMMANDS{pbcopy} = make_command('pbcopy-fail', 'exit 1;');
    ok(!eval { main::copy_text_to_clipboard('x'); 1 }, 'copy failure dies');
    $main::COMMANDS{pbcopy} = make_command('pbcopy', 'local $/; my $t = <STDIN>; open my $f, ">", "$ENV{HOME}/clipboard" or exit 1; print $f $t;');
    ok(main::copy_text_to_clipboard('hello-line'), 'copy works');
    is(read_file($clip), 'hello-line', '...clipboard content');
}

# ---- Text file cleanup with log-share rules ----
{
    my $temp = main::log_share_temp_root($data);
    my $old = "$temp/9-9-line.txt";
    write_file($old, 'old-line');
    utime time - 2 * 24 * 3600, time - 2 * 24 * 3600, $old;
    my $fresh = "$temp/8-8-line.txt";
    write_file($fresh, 'fresh-line');
    my $removed = main::clean_old_log_shares($data, time);
    ok($removed >= 1, 'cleanup removes old line files');
    ok(!-e $old, '...the old line file');
    ok(-e $fresh, '...keeps a new line file');
}

# ---- Menu: Copy a troubleshooting line is available ----
{
    my $state = main::new_state(root => "$root/mods", data_root => $data, cache_root => "$home/cache");
    $state->{screens} = [{ name => 'troubleshooting' }];
    my @ids = map { $_->{id} } main::menu_items($state);
    ok((grep { $_ eq 'copy' } @ids), 'Troubleshooting offers Copy a troubleshooting line');
}

done_testing();
