# ---- Constants: lists, programs, table, colors, and keys ----

# The formats of the mod and change records (see App data). Older versions must be able to read new ones.
my $MODS_FORMAT   = 1;
my $CHANGE_FORMAT = 1;

# The author and links. Keep them all here.
my $AUTHOR = 'Jowday';
my %LINKS  = (
    discord => 'https://discord.gg/KuMbyrN',
    wiki    => 'https://sgg-modding.github.io/Hades2ModWiki/',
    repo    => 'https://github.com/The-Black-Lodge/h2macmods',
);

# The public lists that the app saves for offline use:
#   name    => what to call it
#   url     => where it comes from. Without one, the list isn't connected yet.
#   max     => the most bytes to accept and save
#   old     => how many seconds until it's out of date
#   format  => the format this version can read. Each format has its own saved copies, so different versions of the
#              app don't replace each other's.
#   read    => checks the bytes, and returns (data, number, date). It dies if any of it is bad.
#   prepare => changes the data into what the app uses, if that's different
#   numbered => whether list numbers are used to reject older lists
#   keep    => whether it's needed for safety, so it's kept out of the cache and can't be cleared
our %LISTS = (
    thunderstore => {
        name => 'list.thunderstore', url => $LIST_URL, max => 48 * 1024 * 1024, old => 24 * 3600, format => 1,
        read => \&read_packages, prepare => \&prepare_rows,
    },
    compatibility => {
        name => 'list.compatibility', max => 8 * 1024 * 1024, old => 7 * 24 * 3600, format => 1, numbered => 1,
        read => \&read_compatibility,
        # The app downloads the list from the repository, so a new list does not need an app update (COMP-01).
        url => 'https://raw.githubusercontent.com/The-Black-Lodge/h2macmods/main/data/compatibility.json',
    },
    tested => {
        name => 'list.tested', max => 8 * 1024 * 1024, old => 7 * 24 * 3600, format => 1,
        url => 'https://raw.githubusercontent.com/The-Black-Lodge/Hell2Pomegranate/main/release-data/hell2pomegranate.signed',
        numbered => 1, keep => 1,
        read => sub { read_release_data($_[0], 'hell2pomegranate') },
    },
    # The signed list of h2macmods releases. This address always gives the file of the newest release.
    app => {
        name => 'list.app', max => 1024 * 1024, old => 24 * 3600, format => 1,
        url => 'https://github.com/The-Black-Lodge/h2macmods/releases/latest/download/release-data.signed',
        numbered => 1, keep => 1,
        read => sub { read_release_data($_[0], 'h2macmods') },
    },
);

# Every program that the app runs. The automatic tests replace these with test versions.
our %COMMANDS = (
    curl  => '/usr/bin/curl',
    df    => '/bin/df',
    ditto => '/usr/bin/ditto',
    open  => '/usr/bin/open',
    osascript => '/usr/bin/osascript',
    pbcopy => '/usr/bin/pbcopy',
    pgrep => '/usr/bin/pgrep',
    plutil => '/usr/bin/plutil',
    ssh_keygen => '/usr/bin/ssh-keygen',
    stty  => '/bin/stty',
    sw_vers => '/usr/bin/sw_vers',
    defaults => '/usr/bin/defaults',
    xattr => '/usr/bin/xattr',
    codesign => '/usr/bin/codesign',
    perl => '/usr/bin/perl',
);

# The table, left to right. Description (width 0) takes whatever space is left, or Name does if Description is
# hidden. Colors are names from %COLORS. format changes how a value is shown, and right lines it up on the right.
# Name also shows the version (see format_name).
my @COLUMNS = (
    { title => 'column.compat',      key => 'compat',      width => 1 },
    { title => 'column.installed',   key => 'mark',        width => 1,  color => 'installed' },
    { title => 'column.name',        key => 'name',        width => 33, color => 'name' },
    { title => 'column.author',      key => 'author',      width => 16, color => 'author' },
    { title => 'column.updated',     key => 'updated',     width => 10, format => \&format_date },
    { title => 'column.downloads',   key => 'downloads',   width => 10, format => \&format_number, right => 1 },
    { title => 'column.description', key => 'description', width => 0 },
);

# Columns to hide when the window is too narrow, in order. The C (compatibility) and I (installed) columns are
# never hidden. Each is hidden if the space left over is less than
# its number: that space is for Description, until Description is hidden too. The sorted column always stays.
my @HIDE_ORDER = (
    ['downloads', 30], ['updated', 30],
    ['description', 11], ['author', 0],
);

# Tab goes through these in order, starting with the first. With a search, the best match comes first. Then
# installed mods come first, and ties are sorted by name, then author. column is the key of the column to
# highlight, and compare compares two rows.
my @SORTS = (
    { title => 'column.name',       column => 'name',      compare => sub { 0 } },
    { title => 'column.author',     column => 'author',    compare => sub { $_[0]{author_key} cmp $_[1]{author_key} } },
    { title => 'sort.updated',    column => 'updated',   compare => sub { $_[1]{updated} cmp $_[0]{updated} } },
    { title => 'sort.downloads',  column => 'downloads', compare => sub { $_[1]{downloads} <=> $_[0]{downloads} } },
);

# Terminal color codes. These are the standard colors, so they follow the Terminal theme.
# Light orange is one code. The Home mark, question titles, status text, and the sorted heading use it.
my $LIGHT_ORANGE = '38;5;215';
my %COLORS = (
    title     => '1;35',    # bold magenta
    heading   => '1',       # bold
    sorted    => $LIGHT_ORANGE, # light orange: the sorted column's heading
    installed => '1;32',    # bold green: the check mark and names of installed mods
    disabled  => '2',       # dim: the circle and names of disabled mods
    name      => '1',
    author    => '36',      # cyan
    version   => '33',      # yellow: version numbers
    help      => '2',       # dim
    message   => $LIGHT_ORANGE, # light orange: a question title, and messages that replace the help line
    selected  => '7',       # swaps the text and background colors
    logo      => '92',         # light green: the Home mark. It follows the Terminal theme.
    logo_two  => $LIGHT_ORANGE, # light orange: the 2 in the Home mark
    button    => '92',      # light green: button borders
    label     => '92',      # light green: button text
    label_on  => '97',      # white: button text when highlighted
    include   => '1;92',    # bold light green: the check mark of an included filter
    exclude   => $LIGHT_ORANGE, # light orange: the X of an excluded filter
    nsfw      => '38;5;204',    # pink red: the NSFW filter
    update    => $LIGHT_ORANGE, # light orange: the button for an app update
    match     => '30;43',   # black on yellow: the text that matches the search. With NO_COLOR, it is underlined.
    compat_good   => '32',          # green: Works and No problems found in the C column
    compat_partly => $LIGHT_ORANGE, # light orange: Partly works
    compat_bad    => '31',          # red: Does not work
);

my %SCREENS = (
    landing => 'screen.landing',
    browse  => 'screen.browse',
    filters => 'screen.filters',
);

# To confirm a change, Enter or a click must come at least this many seconds after the last input. Keys repeat
# faster than this when they're held down, and so does pasted text. Clicks that arrive together do too.
my $CONFIRM_WAIT = 0.2;

my %KEYS = (
    "\e[A"  => 'up',        "\eOA"  => 'up',
    "\e[B"  => 'down',      "\eOB"  => 'down',
    "\e[5~" => 'page_up',   "\e[6~" => 'page_down',
    "\e[H"  => 'top',       "\eOH"  => 'top',    "\e[1~" => 'top',
    "\e[F"  => 'bottom',    "\eOF"  => 'bottom', "\e[4~" => 'bottom',
    "\t"    => 'next_sort',
    "\e[D"  => 'left',      "\eOD"  => 'left',
    "\e[C"  => 'right',     "\eOC"  => 'right',
    "\n"    => 'enter',     "\r"    => 'enter',
    "\e"    => 'escape',
    ' '     => 'enter',     # Space does the same as Enter everywhere
    'q'     => 'quit',
    'r'     => 'refresh',
    '/'     => 'search',
    'f'     => 'filters',
    'c'     => 'configure',
);

