# h2macos support data for mod checks (CHECK-03). No network, game, or Steam.
use strict;
use warnings;
use File::Basename ();
use JSON::PP ();
use Test::More;
use SafeTest qw(setup load_app write_file read_file);

my $root = setup();
load_app();
my $sample = File::Basename::dirname(__FILE__) . '/../data/hell2pomegranate-memory-support.sample.json';
my $bytes = read_file($sample);
my $support = main::read_memory_support($bytes);
is($support->{hell2pomegranate}, '0.1.0-dev', 'reads sample support file');
ok(@{ $support->{mid_hooks} }, '...with mid_hooks');

# Bad signature / format
ok(!eval { main::read_memory_support('{'); 1 }, 'rejects damaged JSON');
ok(!eval { main::read_memory_support('{"format":9,"hell2pomegranate":"1.0.0","commit":"x","functions":[],"patterns":[],"mid_hooks":[]}'); 1 },
    'rejects unsupported format');

# Exact mid-hook match prevents Does not work for that file
my $auto = {
    does_not_work => [{
        check => 'windows_native',
        reason => 'Found a Windows library.',
        file => 'plugins/zerp-WeaponFusion/memory_patches.lua',
    }],
    needs_review => [],
};
my $resolved = main::resolve_automatic_with_support($auto, $support, {
    mod => 'zerp-WeaponFusion',
    version => '1.8.1',
    files => {
        'memory_patches.lua' => 'ebffce4a98c26ee034d33538391ec7eb4855cca41d6275d728513594e44fefb1',
    },
});
ok(!@{ $resolved->{does_not_work} }, 'exact tested replacement clears Does not work');
ok((grep { $_->{check} eq 'support_replacement' } @{ $resolved->{exceptions_used} || [] }),
    '...and records the replacement');

# Changed file hash keeps Does not work
$resolved = main::resolve_automatic_with_support($auto, $support, {
    mod => 'zerp-WeaponFusion',
    version => '1.8.1',
    files => { 'memory_patches.lua' => '0' x 64 },
});
ok(@{ $resolved->{does_not_work} }, 'changed file hash does not clear Does not work');

# Missing support data -> Needs review note, never Works
$resolved = main::resolve_automatic_with_support($auto, undef, { mod => 'A-B', version => '1.0.0' });
ok(@{ $resolved->{does_not_work} }, 'without support data, Does not work stays');
ok((grep { $_->{check} eq 'missing_support' } @{ $resolved->{needs_review} }),
    '...and Needs review explains missing proof');

# Pattern match alone is not enough without clear identity
my $pattern_auto = {
    does_not_work => [],
    needs_review => [{ check => 'unclear_pattern', reason => 'Unknown pattern', file => 'x.lua' }],
};
$resolved = main::resolve_automatic_with_support($pattern_auto, $support, { mod => 'A-B', version => '1' });
ok((grep { $_->{check} eq 'unclear_pattern' } @{ $resolved->{needs_review} }),
    'unclear patterns stay Needs review');

# Unsupported function stays review / not Works
my $fn = main::memory_function_status($support, 'patch');
is($fn->{status}, 'unsupported', 'unsupported rom.memory function');
$fn = main::memory_function_status($support, 'scan_pattern');
is($fn->{status}, 'fully_supported', 'supported function');
ok(!main::memory_function_status($support, 'no_such_api'), 'unknown function has no status');

# Never invents Works
$resolved = main::resolve_automatic_with_support({ does_not_work => [], needs_review => [] }, $support, {
    mod => 'zerp-WeaponFusion', version => '1.8.1',
    files => { 'memory_patches.lua' => 'ebffce4a98c26ee034d33538391ec7eb4855cca41d6275d728513594e44fefb1' },
});
ok(!exists $resolved->{status} || ($resolved->{status} // '') ne 'Works', 'never gives Works');

done_testing();
