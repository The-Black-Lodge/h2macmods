# Mod settings: reading and changing config/Namespace-Name.cfg, and the Configure box. No internet, game, or Steam.
use strict;
use warnings;
use utf8;
use Test::More;
use SafeTest qw(setup load_app make_mod make_command package_data write_file read_file special_names tree);

my $root = setup();
my $mods = "$root/mods";
load_app(pgrep => make_command('pgrep', 'exit(-e "$ENV{HOME}/game-open" ? 0 : 1);'));

# Made in the form that Hell2Pomegranate writes. The last line has no line end, as in a real file.
my $CONFIG = join '',
    "## Settings file was created by plugin A-On\n",
    "\n",
    "[config]\n",
    "\n",
    "## Show the meter.\n",
    "## It shows at the top of the screen.\n",
    "# Setting type: Boolean\n",
    "# Default value: true\n",
    "ShowMeter = false\n",
    "\n",
    "## How many lines to show.\n",
    "# Setting type: int\n",
    "# Default value: 20\n",
    "Max Lines = 20\n",
    "\n",
    "## The size of the text.\n",
    "# Setting type: double\n",
    "# Default value: 1.5\n",
    "Scale = 1.5\n",
    "\n",
    "[config.Keys]\n",
    "\n",
    "## Push this to show or hide the meter.\n",
    "# Setting type: string\n",
    "# Default value: Ctrl Y\n",
    "Toggle Bind = Ctrl Y\n",
    "\n",
    "## When to use it.\n",
    "# Setting type: string\n",
    "# Default value: always\n",
    "# Acceptable values: always, bosses\n",
    "Mode = bosses\n",
    "\n",
    "# Setting type: string\n",
    "# Default value: \n",
    "Prefix = {!Icons.Omega} # not a comment";
my $path = "$mods/config/A-On.cfg";

sub reset_config {
    my ($bytes) = @_;
    unlink $path if -e $path || -l $path;
    write_file($path, $bytes // $CONFIG);
    chmod 0644, $path or die $!;
}

# ---- Reading ----
make_mod($mods, 'A-On');
reset_config();
my $config = main::read_mod_config($mods, 'A-On');
my @settings = @{ $config->{settings} };
is_deeply([ map { $_->{key} } @settings ], ['ShowMeter', 'Max Lines', 'Scale', 'Toggle Bind', 'Mode', 'Prefix'],
    'the app finds each setting, and a key can have spaces');
is_deeply([ map { $_->{section} } @settings ], [('config') x 3, ('config.Keys') x 3], '...with its section');
is($settings[0]{description}, "Show the meter.\nIt shows at the top of the screen.", 'a description can have more than one line');
is($settings[0]{type}, 'Boolean', 'the type comes from the comment');
is($settings[0]{default}, 'true', '...and so does the default value');
is($settings[1]{value}, '20', 'the value is trimmed, as the loader does');
is_deeply($settings[4]{allowed}, ['always', 'bosses'], 'the permitted values come from the comment');
is($settings[5]{default}, '', 'an empty default value is still a default value');
is($settings[5]{value}, '{!Icons.Omega} # not a comment', 'a # in a value is part of the value, as in the loader');
ok(!defined $settings[5]{description}, 'a setting without a description has none');
is($config->{bytes}, $CONFIG, 'the app keeps the bytes that it read');

is(main::read_mod_config($mods, 'B-None'), undef, 'a mod without a config file has no settings');
ok(!eval { main::mod_config_path($mods, '../A-On'); 1 }, 'a mod name with a slash cannot have a config file');
ok(!eval { main::mod_config_path($mods, '.hidden'); 1 }, '...nor a name that starts with a dot');

{
    my $parsed = main::parse_mod_config("\x{FEFF}[s]\r\nKey = 1\r\nOther=2\n= 3\nnot a setting\n");
    is_deeply([ map { [$_->{section}, $_->{key}, $_->{value}] } @{ $parsed->{settings} } ], [['s', 'Key', '1'], ['s', 'Other', '2']],
        'a byte order mark, Windows line ends, no spaces, an empty key, and a line without = are all handled');
}

# ---- Values that the loader can read ----
my %bool = (type => 'Boolean');
is(main::mod_config_value_problem(\%bool, 'true'), undef, 'true is a Boolean value');
is(main::mod_config_value_problem(\%bool, 'false'), undef, 'false is a Boolean value');
ok(defined main::mod_config_value_problem(\%bool, $_), "'$_' is not a Boolean value") for 'True', 'yes', '1', '';
my %int = (type => 'int');
is(main::mod_config_value_problem(\%int, $_), undef, "'$_' is an int") for '0', '-5', '2147483647', '-2147483648', '007';
ok(defined main::mod_config_value_problem(\%int, $_), "'$_' is not an int") for '+5', '1.5', '2147483648', '-2147483649', '', 'ten';
my %unsigned = (type => 'unsigned long');
is(main::mod_config_value_problem(\%unsigned, '18446744073709551615'), undef, 'the largest unsigned long is exact');
ok(defined main::mod_config_value_problem(\%unsigned, '18446744073709551616'), '...and one more is too large');
ok(defined main::mod_config_value_problem(\%unsigned, '-1'), 'an unsigned type has no negative values');
my %double = (type => 'double');
is(main::mod_config_value_problem(\%double, $_), undef, "'$_' is a double") for '1', '-1.5', '.5', '2.', '1e3', '+2';
ok(defined main::mod_config_value_problem(\%double, $_), "'$_' is not a double") for '1,5', 'nan', '', '1.2.3';
my %string = (type => 'string');
is(main::mod_config_value_problem(\%string, $_), undef, "'$_' is a string") for '', 'Ctrl Y', 'a = b # c', "caf\x{e9}";
ok(defined main::mod_config_value_problem(\%string, $_), "a string cannot be '$_'") for " lead", "trail ", "two\nlines";
my %choice = (type => 'string', allowed => ['always', 'bosses']);
is(main::mod_config_value_problem(\%choice, 'always'), undef, 'a permitted value is good');
ok(defined main::mod_config_value_problem(\%choice, 'never'), '...and a different value is not');
is(main::mod_config_value_problem({}, 'anything'), undef, 'a setting with no type can have any one-line value');
is(main::compare_whole_numbers('-0', '0'), 0, '-0 is the same as 0');
is(main::compare_whole_numbers('-10', '-9'), -1, '-10 is less than -9');

# ---- Changing one value ----
{
    my $text = main::set_mod_config_value($config, $settings[1], '35');
    (my $want = $CONFIG) =~ s/Max Lines = 20\n/Max Lines = 35\n/;
    is($text, $want, 'only the value changes');
    $text = main::set_mod_config_value($config, $settings[5], 'X');
    ($want = $CONFIG) =~ s/Prefix = .*\z/Prefix = X/s;
    is($text, $want, 'the last line still has no line end');
    my $windows = main::parse_mod_config("[s]\r\nKey  =  1   \r\n");
    is(main::set_mod_config_value($windows, $windows->{settings}[0], '2'), "[s]\r\nKey  =  2   \r\n",
        'the spaces around the value and the Windows line end stay');
}

ok(main::save_mod_config_value($mods, 'A-On', $config, $settings[1], '35'), 'a good value is saved');
like(read_file($path), qr/^Max Lines = 35$/m, '...in the file');
is((stat $path)[2] & 07777, 0644, '...which keeps its permissions');
is_deeply([ grep { /\.new-/ } map { s{.*/}{}r } glob "$mods/config/*" ], [], '...and no temporary file stays');

my $before = read_file($path);
ok(!eval { main::save_mod_config_value($mods, 'A-On', $config, $settings[1], '40'); 1 }, 'the app does not save over a file that changed');
like($@, qr/changed after it was read/, '...and says why');
is(read_file($path), $before, '...and the file is the same');

$config = main::read_mod_config($mods, 'A-On');
ok(!eval { main::save_mod_config_value($mods, 'A-On', $config, $config->{settings}[1], '+5'); 1 }, 'a bad value is not saved');
is(read_file($path), $before, '...and the file is the same');

write_file("$root/home/game-open", '');
ok(!eval { main::save_mod_config_value($mods, 'A-On', $config, $config->{settings}[1], '5'); 1 }, 'nothing is saved while the game is open');
like($@, qr/Close Hades II/, '...and the app says to close it');
is(read_file($path), $before, '...and the file is the same');
unlink "$root/home/game-open";

# ---- Files that the app does not read or change ----
reset_config("\xff\xfe[s]\nKey = 1\n");
ok(!eval { main::read_mod_config($mods, 'A-On'); 1 }, 'a file that is not UTF-8 text is not read');
reset_config('x' x (1024 * 1024 + 1));
ok(!eval { main::read_mod_config($mods, 'A-On'); 1 }, 'a file that is too large is not read');

reset_config();
write_file("$root/elsewhere.cfg", $CONFIG);
unlink $path;
symlink "$root/elsewhere.cfg", $path or die $!;
ok(!eval { main::read_mod_config($mods, 'A-On'); 1 }, 'a config file that is a link is not read');
unlink $path;
mkdir $path or die $!;
ok(!eval { main::read_mod_config($mods, 'A-On'); 1 }, 'a config file that is a folder is not read');
rmdir $path or die $!;

{
    my $other = "$root/other-mods";
    make_mod($other, 'A-On');
    write_file("$root/real-config/A-On.cfg", $CONFIG);
    symlink "$root/real-config", "$other/config" or die $!;
    ok(!eval { main::read_mod_config($other, 'A-On'); 1 }, 'a config folder that is a link is not read');
    is(read_file("$root/real-config/A-On.cfg"), $CONFIG, '...and the file in it is the same');
}

for my $name (special_names()) {
    my $base = "$root/special/$name/mods";
    make_mod($base, 'A-On');
    write_file("$base/config/A-On.cfg", $CONFIG);
    my $read = main::read_mod_config($base, 'A-On');
    my $saved = eval { main::save_mod_config_value($base, 'A-On', $read, $read->{settings}[0], 'true') };
    ok($saved && read_file("$base/config/A-On.cfg") =~ /^ShowMeter = true$/m, 'a setting is saved in a mod folder named ' . substr($name, 0, 20));
}

# ---- The Configure box ----
reset_config();
make_mod($mods, 'B-None');
my $state = main::new_state(root => $mods, data_root => "$root/home/data", cache_root => "$root/home/cache");
$state->{all} = main::prepare_rows([package_data('A-On'), package_data('B-None'), package_data('E-New')]);
$state->{mods} = main::inspect_mods($mods);
$state->{info}{thunderstore}{checked} = time;
main::update_lists($state);
main::go_to($state, 'browse');

sub dialog { $state->{dialog} }
sub ids { return map { $_->{id} } main::dialog_buttons(dialog()) }
sub labels { return map { $_->{label} } main::dialog_buttons(dialog()) }
sub press { main::handle_action($state, $_, 20) for @_ }
sub choose { my ($id) = @_; dialog()->{choice} = $id; local $state->{deliberate} = 1; main::handle_action($state, 'enter', 20) }
sub type_text { main::handle_field($state, $_, 20) for split //, $_[0] }
# Opens the settings of the selected mod, as the Config button on its card does.
sub open_config { main::open_mod_config($state, main::current_row($state)->{package}{full_name}) }
sub select_mod {
    my ($mod) = @_;
    my $list = $state->{lists}{browse};
    ($list->{selected}) = grep { $list->{rows}[$_]{package}{full_name} eq $mod } 0 .. $#{ $list->{rows} };
}

main::open_mod_card($state, main::mod_row($state, 'A-On'));
ok((grep { $_ eq 'config' } ids()), 'the card of an installed mod with a config file has Configure');
is((grep { $_->{id} eq 'config' } main::dialog_buttons(dialog()))[0]{label}, 'Config', '...with this label');
$state->{dialog} = undef;
main::open_mod_card($state, main::mod_row($state, 'B-None'));
ok(!(grep { $_ eq 'config' } ids()), 'a mod without a config file has no Configure button');
$state->{dialog} = undef;
main::open_mod_card($state, main::mod_row($state, 'E-New'));
ok(!(grep { $_ eq 'config' } ids()), 'a mod that is not installed has no Configure button');
$state->{dialog} = undef;

select_mod('B-None');
open_config();
is(dialog()->{title}, 'Config for None', 'Config on an installed mod opens its settings');
like(dialog()->{text}[0], qr/no config file/, '...which say when the mod has no config file');
is_deeply([ids()], ['cancel'], '...with only Close');
press('escape');

select_mod('A-On');
open_config();
is(dialog()->{title}, 'Config for On', 'Config opens the settings of the selected mod');
ok(dialog()->{stack}, '...one button on each line');
is_deeply([labels()], [
    'config / ShowMeter = false', 'config / Max Lines = 20', 'config / Scale = 1.5',
    'config.Keys / Toggle Bind = Ctrl Y', 'config.Keys / Mode = bosses', 'config.Keys / Prefix = {!Icons.Omega} # not a comment',
    'Close'], '...with the section only when the file has more than one');
is(dialog()->{choice}, 'setting-0', 'the first setting is selected first');
press('down');
is(dialog()->{choice}, 'setting-1', 'Down selects the next setting');

# A Boolean setting has one button for the other value.
choose('setting-0');
is(dialog()->{title}, 'ShowMeter', 'a setting opens with its key as the title');
is_deeply(dialog()->{text}, ['Show the meter.', 'It shows at the top of the screen.', '', 'Section: config', 'Type: Boolean',
    'Default value: true', 'Value now: false'], '...and what it does, its type, and its values');
is_deeply([labels()], ['Change to true', 'Use the default value', 'Cancel'], '...and buttons that change it');
press('escape');
is(dialog()->{title}, 'Config for On', 'Esc goes back to the list');
choose('setting-0');
choose('change');
like(read_file($path), qr/^ShowMeter = true$/m, 'Change to true saves the file');
is(dialog()->{title}, 'Config for On', '...and shows the list again');
is(dialog()->{choice}, 'setting-0', '...with the same setting selected');
is((labels())[0], 'config / ShowMeter = true', '...and its new value');

# A setting with permitted values has a button for each other value.
choose('setting-4');
is_deeply([labels()], ['Change to always', 'Use the default value', 'Cancel'], 'permitted values each have a button');
press('escape');

# Other settings take typed text.
choose('setting-1');
is_deeply([labels()], ['Type a new value', 'Cancel'], 'a number setting at its default value has only Type a new value');
choose('change');
ok($state->{field}, 'a field opens');
is($state->{field}{text}, '20', '...with the value now');
like(dialog()->{text}[-1], qr/\ANew value: 20\z/, '...and the box shows the typed text');
my $footer = main::render_footer_keys($state, 200) =~ s/\e\[[\d;]*m//gr;
like($footer, qr/Type the new value\..*Text: 20/, 'the footer shows the field over the box');
main::handle_field($state, "\x7f", 20) for 1 .. 2;
type_text('45');
like(dialog()->{text}[-1], qr/\ANew value: 45\z/, 'the box follows the typing');
main::handle_field($state, "\r", 20);
ok(!$state->{field}, 'Enter closes the field');
like(read_file($path), qr/^Max Lines = 45$/m, '...and saves the value');
is(dialog()->{title}, 'Config for On', '...and shows the list again');

choose('setting-1');
choose('change');
type_text('x');
main::handle_field($state, "\e", 20);
ok(!$state->{field}, 'Esc closes the field');
is(dialog()->{title}, 'Max Lines', '...and goes back to the setting');
like(read_file($path), qr/^Max Lines = 45$/m, '...and nothing is saved');
is_deeply([labels()], ['Type a new value', 'Use the default value', 'Cancel'], 'a value that is not the default can go back to it');
choose('default');
like(read_file($path), qr/^Max Lines = 20$/m, 'Use the default value saves the default');

choose('setting-1');
choose('change');
main::handle_field($state, "\x7f", 20) for 1 .. 2;
type_text('+5');
main::handle_field($state, "\r", 20);
like(dialog()->{title}, qr/was not saved/, 'a bad value shows a message');
like(join(' ', @{ dialog()->{text} }), qr/whole number from -2147483648 to 2147483647/, '...that says what the value must be');
like(read_file($path), qr/^Max Lines = 20$/m, '...and the file is the same');
press('escape');
is(dialog()->{title}, 'Config for On', 'after the message, the list shows again');

# The game opens while the list is open.
write_file("$root/home/game-open", '');
choose('setting-2');
is(dialog()->{title}, 'Config for On', 'when the game opens, the list shows again first');
like(dialog()->{text}[0], qr/different now|changed/, '...and says that it changed');
like(join(' ', @{ dialog()->{text} }), qr/Close Hades II before you change the config/, '...and to close the game');
choose('setting-2');
is_deeply([labels()], ['Cancel'], 'while the game is open, a setting has no buttons that change it');
unlink "$root/home/game-open";
press('escape', 'escape');
ok(!dialog(), 'Esc closes the list');

# The file changes while a setting is open.
open_config();
choose('setting-0');
my $now = read_file($path);
reset_config($now =~ s/^ShowMeter = true$/ShowMeter = false/mr);
my $state_before = read_file($path);
choose('change');
like(dialog()->{text}[0], qr/different now|changed/, 'when the file changes, the setting shows again and says so');
is(read_file($path), $state_before, '...and nothing is saved');

done_testing();
