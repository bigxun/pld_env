package Kemu::Config;

use strict;
use warnings;
use utf8;
use TOML::Tiny qw(from_toml);
use Kemu::Message qw(print_info print_warn print_debug fatal_error msg);

our %SPACE_KEYS = map { $_ => 1 } qw(
    vavlog_opt vavhdl_opt vaelab_opt vlan_opt vhan_opt ixcom_opt xrun_opt xedebug_opt xmvlog_opt ixclkgen_args xecompile_opt
);

our %NEWLINE_KEYS = map { $_ => 1 } qw(
    user_command_pre_import user_command_post_import user_command_pre_precompile user_command_post_precompile 
    user_command_pre_compile user_command_post_compile user_command_pre_design user_command_post_design 
    user_command_pre_debug user_command_post_debug user_command_pre_download user_command_post_download 
    user_command_pre_run user_command_post_run target_compile_scripts target_run_scripts probe trigger
);

sub new {
    my ($class, %args) = @_;
    my $self = {
        rc_file   => $args{rc_file} || '.kemurc',
        raw_data  => {},
        flattened => {},
        debug     => $args{debug} || 0,
        verbose   => $args{verbose} || 0,
    };
    return bless $self, $class;
}

sub expand_env_vars {
    my ($val) = @_;
    return $val unless defined $val && !ref($val);
    $val =~ s/\$\(([^)]+)\)/$ENV{$1} || ""/eg;
    $val =~ s/\$\{([^}]+)\}/$ENV{$1} || ""/eg;
    return $val;
}

sub flatten_val {
    my ($val) = @_;
    if (ref($val) eq 'ARRAY') {
        # If nested array ["key", "v1", "v2"] -> "key=v1|v2"
        my $k = expand_env_vars($val->[0]);
        my @v = map { expand_env_vars($_) } @$val[1..$#$val];
        return $k . "=" . join("|", @v) if @v;
        return $k;
    }
    return expand_env_vars($val);
}

sub _traverse_toml {
    my ($self, $data, $opt_ref, $prefix, $is_debug) = @_;
    $prefix //= "";
    foreach my $k (keys %$data) {
        my $val = $data->{$k};
        my $opt_key = $k;
        $opt_key =~ s/-/_/g;

        if (ref($val) eq 'HASH') {
            if ($opt_key =~ /_map$/) {
                # Specifically handles _map type dictionaries, reducing them to comma-separated strings like "k1=v1|v2,k2=v3"
                my @pairs;
                foreach my $mk (sort keys %$val) {
                    my $mv = $val->{$mk};
                    my $expanded_k = expand_env_vars($mk);
                    my $expanded_v;
                    if (ref($mv) eq 'ARRAY') {
                        my @v_arr = map { expand_env_vars($_) } @$mv;
                        $expanded_v = join("|", @v_arr);
                    } else {
                        $expanded_v = expand_env_vars($mv);
                    }
                    push @pairs, "${expanded_k}=${expanded_v}";
                }
                my $joined = join(",", @pairs);
                my $final_key = $prefix ? "${prefix}.${opt_key}" : $opt_key;
                $opt_ref->{$final_key} = $joined;
                if ($is_debug && defined $final_key) {
                    print_debug("TOML Map (flattened): $final_key = '$joined'") if $self->{debug};
                }
            } else {
                my $new_prefix = $prefix ? "${prefix}.${opt_key}" : $opt_key;
                $self->_traverse_toml($val, $opt_ref, $new_prefix, $is_debug);
            }
        } elsif (ref($val) eq 'ARRAY') {
            if ($opt_key =~ /^(common_lib|subsys|top)(_vhdl)?$/) {
                my $final_key = $prefix ? "${prefix}.${opt_key}" : $opt_key;
                $opt_ref->{$final_key} = $val;
            } else {
                my @expanded = map { flatten_val($_) } @$val;

                # Determine if it is a compilation parameter array that needs to be joined with spaces or line continuations
                my $bare_key = $opt_key;
                $bare_key =~ s/^[\+\!\^]//;
                my $joined;
                if ($NEWLINE_KEYS{$bare_key}) {
                    $joined = join("\n", @expanded);
                } elsif ($SPACE_KEYS{$bare_key}) {
                    $joined = join(" \\\n  ", @expanded);
                } else {
                    $joined = join(",", @expanded);
                }

                my $final_key = $prefix ? "${prefix}.${opt_key}" : $opt_key;
                $opt_ref->{$final_key} = $joined;
                if ($is_debug && defined $final_key) {
                    print_debug("TOML Config: $final_key = '$joined'") if $self->{debug};
                }
            }
        } else {
            my $expanded = expand_env_vars($val);
            my $final_key = $prefix ? "${prefix}.${opt_key}" : $opt_key;
            $opt_ref->{$final_key} = $expanded;
            if ($is_debug && defined $final_key) {
                print_debug("TOML Config: $final_key = '$expanded'") if $self->{debug};
            }
        }
    }
}

sub load {
    my ($self, $file) = @_;
    $file //= $self->{rc_file};
    return $self unless -e $file;

    open(my $fh, '<:utf8', $file) or return $self;
    local $/ = undef;
    my $content = <$fh>;
    close($fh);

    my $data;
    eval {
        $data = from_toml($content);
    };
    if ($@) {
        fatal_error(msg("Failed to parse TOML in $file: $@", "Failed to parse TOML in $file: $@"));
    }

    $self->{raw_data} = $data;
    $self->{flattened} = {};

    $self->_traverse_toml($data, $self->{flattened}, "", $self->{debug});

    # Alias common misspelling dummy-instance or dummy_inst to dummy_instance
    foreach my $k (keys %{$self->{flattened}}) {
        if ($k =~ /^(.*)(dummy-instance|dummy_inst)$/) {
            my $prefix = $1;
            my $correct_key = $prefix . "dummy_instance";
            if (!defined $self->{flattened}->{$correct_key}) {
                $self->{flattened}->{$correct_key} = $self->{flattened}->{$k};
            }
        }
        if ($k =~ /^(.*)(clock_scripts|clock_script)$/) {
            my $prefix = $1;
            my $val = $self->{flattened}->{$k};
            $self->{flattened}->{$prefix . "clock_scripts"} //= $val;
            $self->{flattened}->{$prefix . "clock_script"}  //= $val;
        }
    }

    return $self;
}

sub build_inheritance_chain {
    my ($self, $cfg) = @_;
    my @sections = ('common');
    return \@sections unless $cfg;

    my @chain;
    my $curr = $cfg;
    my %seen = (common => 1);

    while ($curr && $curr ne 'common') {
        if ($seen{$curr}) {
            print_warn("Circular inheritance detected in .kemurc at [$curr].");
            last;
        }
        $seen{$curr} = 1;
        unshift @chain, $curr;
        $curr = $self->{flattened}->{"cfg.${curr}.extends"} || "";
    }
    push @sections, @chain;
    return \@sections;
}

sub merge_for {
    my ($self, %args) = @_;
    my $cfg  = $args{cfg} || "";
    my $cmd  = $args{cmd} || "";
    my $cli_opts = $args{cli_opts} || {};
    my $default_opts = $args{default_opts} || {};

    my %merged;
    my $flattened = $self->{flattened} || {};

    if ($cfg) {
        $merged{cfg} = $cfg;
        my $sections = $self->build_inheritance_chain($cfg);
        my %rc_opt;

        foreach my $sec (@$sections) {
            my $prefix = "cfg.${sec}.";
            print_debug("[Debug] Merging TOML Section: [$sec]") if $self->{debug};

            foreach my $phase ('base', $cmd) {
                foreach my $k (keys %$flattened) {
                    if ($k =~ /^\Q$prefix\E(.*)$/) {
                        my $raw_key = $1;
                        my $real_key = $raw_key;
                        my $key_phase = 'base';

                        # Detect if key belongs to [cfg.xxx.build] or [cfg.xxx.sim]
                        if ($raw_key =~ /^(build|sim)\.(.*)$/) {
                            $key_phase = $1;
                            $real_key = $2;
                        }

                        # Only process keys matching the current phase
                        next unless $key_phase eq $phase;

                        my $extra = $flattened->{$k};
                        my $force_append = 0;

                        # If key starts with '+', it means append/merge instead of override
                        if ($real_key =~ /^\+(.*)$/) {
                            my $base_k = $1;
                            $force_append = 1;
                            if (defined $rc_opt{"+$base_k"}) {
                                $rc_opt{"+$base_k"} .= ",$extra";
                            } else {
                                $rc_opt{"+$base_k"} = $extra;
                            }
                            $rc_opt{"has_plus_${base_k}"} = 1;
                            $real_key = $base_k;
                        }

                        if ($force_append) {
                            if ($SPACE_KEYS{$real_key}) {
                                $rc_opt{$real_key} = $rc_opt{$real_key} ? "$rc_opt{$real_key} \\\n  $extra" : $extra;
                            } elsif ($NEWLINE_KEYS{$real_key}) {
                                $rc_opt{$real_key} = $rc_opt{$real_key} ? "$rc_opt{$real_key}\n$extra" : $extra;
                            } else {
                                $rc_opt{$real_key} = $rc_opt{$real_key} ? "$rc_opt{$real_key},$extra" : $extra;
                            }
                            print_debug("  [Append] $real_key = $rc_opt{$real_key}") if $self->{debug};
                        } else {
                            # Default behavior is OVERRIDE
                            $rc_opt{$real_key} = $extra;
                            print_debug("  [Override/Set] $real_key = $rc_opt{$real_key}") if $self->{debug};
                        }
                    }
                }
            }
        }

        # Sync clock_scripts and clock_script in rc_opt
        if ($rc_opt{clock_scripts} && !$rc_opt{clock_script}) {
            $rc_opt{clock_script} = $rc_opt{clock_scripts};
        } elsif ($rc_opt{clock_script} && !$rc_opt{clock_scripts}) {
            $rc_opt{clock_scripts} = $rc_opt{clock_script};
        }

        # Apply rc_opt to merged
        foreach my $k (keys %rc_opt) {
            $merged{$k} = $rc_opt{$k};
        }
    }

    # Apply default options as fallbacks
    foreach my $k (keys %$default_opts) {
        $merged{$k} = $default_opts->{$k} unless defined $merged{$k} && $merged{$k} ne "";
    }

    # Overlay CLI options (CLI parameters have highest priority)
    foreach my $k (keys %$cli_opts) {
        if (defined $cli_opts->{$k} && $cli_opts->{$k} ne "") {
            $merged{$k} = $cli_opts->{$k};
        }
    }

    if ($merged{clock_scripts} && !$merged{clock_script}) {
        $merged{clock_script} = $merged{clock_scripts};
    } elsif ($merged{clock_script} && !$merged{clock_scripts}) {
        $merged{clock_scripts} = $merged{clock_script};
    }

    return \%merged;
}

1;
