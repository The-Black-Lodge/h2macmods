# ---- Loader logs: no terminal code here ----

sub probe_logs_root {
    my (%args) = @_;
    my $home = $args{home} // $ENV{HOME};
    return "$home/Library/Logs/Hell2Pomegranate";
}

sub is_probe_log_name {
    my ($name) = @_;
    return is_text($name) && (
        $name eq 'probe.log'
        || $name =~ /\Aprobe-\d{8}-\d{6}-\d+\.log\z/
    );
}

