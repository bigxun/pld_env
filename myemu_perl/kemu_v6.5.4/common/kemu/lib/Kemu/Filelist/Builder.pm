package Kemu::Filelist::Builder;

use strict;
use warnings;
use utf8;
use File::Spec;
use File::Basename qw(basename dirname);
use File::Path qw(make_path);
use Cwd qw(abs_path);
use Kemu::Message qw(print_info print_warn fatal_error msg);
use Kemu::Filelist;

sub new {
    my ($class, %args) = @_;
    my $self = {
        opt              => $args{opt} || {},
        comdir           => $args{comdir} || 'build',
        subcmd           => $args{subcmd} || 'ice',
        cmd              => $args{cmd} || 'build',
        target           => $args{target} || '.',
        seen_common      => {},
        seen_subsys_all  => {},
    };
    return bless $self, $class;
}

sub process_fl {
    my ($self, $fl_str, $is_vlog, $lib_name, $cat_name) = @_;
    return "" unless $fl_str;

    my $opt = $self->{opt};
    my $comdir = $self->{comdir};
    my @files = split(/,/, $fl_str);

    my %local_seen_fl;

    # Hierarchical visibility checks
    my $is_seen = sub {
        my $p = shift;
        return 1 if $local_seen_fl{$p};

        # Macro define files are required by every independent compilation unit.
        # Bypass hierarchical deduplication so they get included in every lib.
        if ($p =~ /_defines?\.(v|sv|vp|svp|vhdp|vhde|vhd|svh|h|vams)$/i) {
            return 0;
        }

        # Bypass based on user defined lists in .kemurc
        if (my $nl = $opt->{no_dedup_list}) {
            my @arr = ref($nl) eq 'ARRAY' ? @$nl : split(/,/, $nl);
            foreach my $nd (@arr) {
                if ($p =~ /\Q$nd\E$/) {
                    return 0;
                }
            }
        }
        if (my $rnl = $opt->{regex_no_dedup_list}) {
            my @arr = ref($rnl) eq 'ARRAY' ? @$rnl : split(/,/, $rnl);
            foreach my $rnd (@arr) {
                if ($p =~ /$rnd/) {
                    return 0;
                }
            }
        }

        if ($cat_name && $cat_name =~ /^subsys/) {
            return 1 if $self->{seen_common}{$p};
        } elsif ($cat_name && $cat_name =~ /^top/) {
            return 1 if $self->{seen_common}{$p} || $self->{seen_subsys_all}{$p};
        }
        return 0;
    };

    my $mark_seen = sub {
        my $p = shift;
        $local_seen_fl{$p} = 1;
        if ($cat_name && ($cat_name eq 'common_lib' || $cat_name eq 'common_lib_vhdl')) {
            $self->{seen_common}{$p} = 1;
        } elsif ($cat_name && $cat_name =~ /^subsys/) {
            $self->{seen_subsys_all}{$p} = 1;
        }
    };

    # Strip leading '+' from paths (used as append flag)
    @files = map { s/^\+//; $_ } @files;

    my $max_mtime = 0;
    my $update_mtime = sub {
        my $f = shift;
        if (-e $f) {
            my $mtime = (stat($f))[9];
            $max_mtime = $mtime if $mtime > $max_mtime;
        }
    };

    # Verify existence first
    foreach my $f (@files) {
        if (!-e $f) {
            fatal_error(msg("Critical filelist does not exist: $f", "Critical filelist does not exist: $f"));
        }
        $update_mtime->($f);
    }

    my $prefix = $is_vlog ? "vlog" : "vhdl";
    my $merged_f = File::Spec->catfile($comdir, "${prefix}_merged_raw_${lib_name}.f");

    open(my $mf, '>', $merged_f) or fatal_error("Cannot write $merged_f");
    my $expand_filelist;
    $expand_filelist = sub {
        my ($file_path, $parent_dir) = @_;

        my $abs_path = $file_path;
        if (!File::Spec->file_name_is_absolute($file_path) && $parent_dir) {
            $abs_path = File::Spec->catfile($parent_dir, $file_path);
        }

        my $real_path = eval { Cwd::abs_path($abs_path) } || $abs_path;
        return if $is_seen->($real_path);
        $mark_seen->($real_path);

        $update_mtime->($real_path);

        open(my $fh, '<', $real_path) or do {
            print_warn("Cannot read nested filelist: $real_path");
            return;
        };

        my $current_dir = File::Basename::dirname($real_path);
        print $mf "// --- Expanded from: $real_path ---\n";

        while(<$fh>) {
            chomp;
            my $orig = $_;
            my $clean = $_;
            $clean =~ s/^\s+|\s+$//g;
            $clean =~ s/\$\(([^)]+)\)/$ENV{$1} || ""/eg;
            $clean =~ s/\$\{([^}]+)\}/$ENV{$1} || ""/eg;

            if ($clean =~ /^-([fF])\s+(.+)$/) {
                my $flag = $1;
                my $nested = $2;
                my $next_parent = ($flag eq 'F') ? $current_dir : "";
                if (!File::Spec->file_name_is_absolute($nested) && !-e $nested && -e File::Spec->catfile($current_dir, $nested)) {
                    $next_parent = $current_dir;
                }
                $expand_filelist->($nested, $next_parent);
            } else {
                my $is_source_file = 0;
                my $target_path = $clean;

                if ($clean !~ /^[-+]/) {
                    $is_source_file = 1;
                } elsif ($clean =~ /^-v\s+(.+)$/) {
                    $target_path = $1;
                    $is_source_file = 1;
                }

                if ($is_source_file && $target_path !~ /\s/ && $target_path =~ /\.(v|sv|vp|svp|vhdp|vhde|vhd|svh|h|vams)$/i) {
                    my $abs_p = $target_path;
                    if (!File::Spec->file_name_is_absolute($target_path)) {
                        if (-e File::Spec->catfile($current_dir, $target_path)) {
                            $abs_p = File::Spec->catfile($current_dir, $target_path);
                        }
                    }
                    my $real_p = eval { Cwd::abs_path($abs_p) } || $abs_p;

                    $update_mtime->($real_p);

                    if ($is_seen->($real_p)) {
                        print $mf "// [Deduplicated] $orig\n";
                    } else {
                        $mark_seen->($real_p);
                        print $mf "$orig\n";
                    }
                } else {
                    print $mf "$orig\n";
                }
            }
        }
        close($fh);
    };

    foreach my $f (@files) {
        print $mf "// Source: $f\n";
        if ($f =~ /\.(v|sv|vp|svp|vhdp|vhde|vhd|svh|h|vams)$/i) {
            my $p = eval { Cwd::abs_path($f) } || File::Spec->rel2abs($f);
            $update_mtime->($p);

            if (!$is_seen->($p)) {
                $mark_seen->($p);
                print $mf "$p\n\n";
            }
        } else {
            $expand_filelist->($f, "");
        }
    }
    close($mf);

    # Extract critical compilation configurations
    my @crit_keys = qw(
        vavlog_opt vavhdl_opt vlan_opt vhan_opt ixcom_opt xrun_opt xmvlog_opt 
        wipe_module dummy_module dummy_instance empty_map delete_list regex_delete_list 
        replace_map regex_map env_map define_list incdir keepnets compute_farm 
        ixclkgen_timescale ixclkgen_module ixclkgen_hierarchy ixclkgen_qel 
        ixclkgen_toml ixclkgen_args ixcclkgen_path libmap_include
        clock_script clock_scripts clock_freq +clock_freq
    );
    my $cfg_str = join("\n", map { "$_=$opt->{$_}" } grep { defined $opt->{$_} } @crit_keys);
    my $cfg_cache = File::Spec->catfile($comdir, ".cfg_cache_${prefix}_${lib_name}");
    my $cfg_changed = 1;
    if (-e $cfg_cache) {
        open(my $ch, '<', $cfg_cache);
        local $/;
        my $old_cfg = <$ch>;
        close($ch);
        $cfg_changed = 0 if $old_cfg eq $cfg_str;
    }

    # Evaluate incremental compilation
    my $direct_lib = File::Spec->catdir($comdir, $lib_name);
    my $inca_lib = File::Spec->catdir($comdir, 'INCA_libs', $lib_name);
    my $xcelium_lib = File::Spec->catdir($comdir, 'xcelium.d', $lib_name);
    my $target_lib_dir;
    foreach my $d ($direct_lib, $inca_lib, $xcelium_lib) {
        if (-d $d) { $target_lib_dir = $d; last; }
    }

    if ($target_lib_dir) {
        my $lib_mtime = (stat($target_lib_dir))[9];
        if (!$cfg_changed && $lib_mtime >= $max_mtime) {
            my $log_name = "";
            if ($self->{cmd} eq 'sim' && $self->{subcmd} eq 'ixcom') {
                $log_name = $prefix eq 'vlog' ? "vlan_${lib_name}.log" : "vhan_${lib_name}.log";
            } else {
                $log_name = $prefix eq 'vlog' ? "vavlog_${lib_name}.log" : "vavhdl_${lib_name}.log";
            }
            my $log_file = File::Spec->catfile($comdir, $log_name);
            my $log_ok = 0;
            if (-e $log_file) {
                open(my $lh, '<', $log_file);
                while (my $line = <$lh>) {
                    if ($line =~ /Reporting Runtime Statistics/i) {
                        $log_ok = 1;
                        last;
                    }
                }
                close($lh);
            }
            if ($log_ok) {
                print_info("[Info] Library '$lib_name' is up-to-date (Config unchanged, Files unchanged, Log verified). Skipping filelist parsing and recompilation.");
                my $old_script_vlog = File::Spec->catfile($comdir, "syn_lint_vlog_${lib_name}.sh");
                my $old_script_vhdl = File::Spec->catfile($comdir, "syn_lint_vhdl_${lib_name}.sh");
                unlink($old_script_vlog) if -e $old_script_vlog;
                unlink($old_script_vhdl) if -e $old_script_vhdl;
                return "";
            } else {
                print_warn("[Warn] Incremental build failed safety check: 'Reporting Runtime Statistics' not found in $log_name. Forcing recompilation.");
            }
        }
    }

    # Update config cache for this library
    open(my $ch, '>', $cfg_cache);
    print $ch $cfg_str;
    close($ch);

    my $out_f = File::Spec->catfile($comdir, "${prefix}_processed_${lib_name}.f");
    my $log_f = File::Spec->catfile($comdir, "${prefix}_deal_sim_filelist_${lib_name}.log");

    print_info("[Info] Processing $prefix filelist with native Kemu::Filelist module...");
    eval {
        Kemu::Filelist->process($opt, $merged_f, $out_f, $log_f);
    };
    if ($@) {
        print_warn("Failed to process merged filelist: $@");
    }
    return $out_f;
}

sub build_all_libraries {
    my ($self, $db_config) = @_;
    my $opt = $self->{opt};
    my $comdir = $self->{comdir};
    my $subcmd = $self->{subcmd};

    my $fl_mode = ($subcmd eq 'ice') ? 'ice' : 'ixcom';
    my $base_dir = $self->{target} || '.';

    my $cdns_vlog = File::Spec->catfile($base_dir, 'filelists', $fl_mode, 'common', 'cdns_lib_vlog.f');

    make_path($comdir) unless -d $comdir;

    my @suffix_vlog;
    push @suffix_vlog, $cdns_vlog if -e $cdns_vlog;

    if ($opt->{vhdl_filelist} && $opt->{vhdl_filelist} =~ /^\+/) {
        $opt->{vhdl_filelist} =~ s/^\+//;
    }

    my $suffix_str = join(",", @suffix_vlog);

    my @vlog_libs_out;
    my %vlog_lib_seen;

    my @vhdl_libs_out;
    my %vhdl_lib_seen;

    my $process_category = sub {
        my ($cat_name, $cat_dict, $is_vlog, $out_array, $seen_hash) = @_;
        return unless $cat_dict;

        my %normalized_dict;
        if (ref($cat_dict) eq 'HASH') {
            %normalized_dict = %$cat_dict;
        } elsif (ref($cat_dict) eq 'ARRAY') {
            my $is_multi = 0;
            foreach my $item (@$cat_dict) {
                if (ref($item) eq 'ARRAY') {
                    $is_multi = 1;
                    last;
                }
            }
            if ($is_multi) {
                my $idx = 1;
                foreach my $item (@$cat_dict) {
                    $normalized_dict{"${cat_name}_${idx}"} = $item;
                    $idx++;
                }
            } else {
                $normalized_dict{"${cat_name}_1"} = $cat_dict;
            }
        } else {
            return;
        }

        foreach my $lib (sort keys %normalized_dict) {
            next if $seen_hash->{$lib}++;
            my $fl_val = $normalized_dict{$lib};
            my $fl_str = ref($fl_val) eq 'ARRAY' ? join(",", @$fl_val) : $fl_val;
            $fl_str =~ s/\$\(([^)]+)\)/$ENV{$1} || ""/eg;
            $fl_str =~ s/\$\{([^}]+)\}/$ENV{$1} || ""/eg;
            next unless $fl_str;

            my $processed_f = $self->process_fl($fl_str, $is_vlog, $lib, $cat_name);
            push @$out_array, { LIB => $lib, FL => $processed_f } if $processed_f;
        }
    };

    if ($db_config) {
        $process_category->('common_lib', $db_config->{common_lib}, 1, \@vlog_libs_out, \%vlog_lib_seen);
        $process_category->('subsys', $db_config->{subsys}, 1, \@vlog_libs_out, \%vlog_lib_seen);
        $process_category->('top', $db_config->{top}, 1, \@vlog_libs_out, \%vlog_lib_seen);

        $process_category->('common_lib_vhdl', $db_config->{common_lib_vhdl}, 0, \@vhdl_libs_out, \%vhdl_lib_seen);
        $process_category->('subsys_vhdl', $db_config->{subsys_vhdl}, 0, \@vhdl_libs_out, \%vhdl_lib_seen);
        $process_category->('top_vhdl', $db_config->{top_vhdl}, 0, \@vhdl_libs_out, \%vhdl_lib_seen);
    }

    my $work_lib = $opt->{work} || 'work';
    
    # helper for processing a vlog list
    my $proc_list = sub {
        my ($flist, $lib_name, $cat) = @_;
        my $legacy_vlog = "";
        if ($flist && $flist =~ /(^|,)\+/) {
            $legacy_vlog = $suffix_str ? "$suffix_str,$flist" : $flist;
        } elsif ($flist) {
            $legacy_vlog = $suffix_str ? "$flist,$suffix_str" : $flist;
        } else {
            $legacy_vlog = $suffix_str;
        }
        if ($opt->{empty_file}) {
            $legacy_vlog = $legacy_vlog ? "$legacy_vlog,$opt->{empty_file}" : $opt->{empty_file};
        }
        if ($legacy_vlog && !$vlog_lib_seen{$lib_name}) {
            my $processed_f = $self->process_fl($legacy_vlog, 1, $lib_name, $cat);
            push @vlog_libs_out, { LIB => $lib_name, FL => $processed_f, TYPE => $cat } if $processed_f;
        }
    };

    if ($opt->{dut_vlog_flist}) {
        $proc_list->($opt->{dut_vlog_flist}, 'dut', 'dut');
    }
    if ($opt->{tb_vlog_flist}) {
        $proc_list->($opt->{tb_vlog_flist}, 'tb', 'tb');
    }
    if (!$opt->{dut_vlog_flist} && !$opt->{tb_vlog_flist} && ($opt->{verilog_filelist} || $suffix_str || $opt->{empty_file})) {
        $proc_list->($opt->{verilog_filelist}, $work_lib, 'top');
    }

    $opt->{vlog_libs_out} = \@vlog_libs_out;

    if ($opt->{vhdl_filelist}) {
        my $vhdl_raw_f = $self->process_fl($opt->{vhdl_filelist}, 0, 'merged', 'top_vhdl');
        $opt->{vhdl_filelist} = $vhdl_raw_f;
    }

    my %all_libs = ();
    foreach my $vlog_lib (@vlog_libs_out) {
        $all_libs{$vlog_lib->{LIB}} = 1;
    }

    my $req_work = $opt->{work};
    if (!$req_work) {
        fatal_error("[Error] Option 'work' is missing in .kemurc or arguments. It is strictly required.");
    }

    if ($opt->{vhdl_filelist}) {
        my ($vhdl_fls_ref) = Kemu::Filelist::split_vhdl($opt->{vhdl_filelist}, $comdir, $req_work);

        foreach my $fl (@$vhdl_fls_ref) {
            my $basename = basename($fl);
            my $lib = $basename;
            $lib =~ s/\.f$//;
            push @vhdl_libs_out, { LIB => $lib, FL => $fl };
            $all_libs{$lib} = 1;
        }
    }
    $opt->{vhdl_libs_out} = \@vhdl_libs_out;

    Kemu::Filelist::gen_valib(\%all_libs, $comdir, $req_work, $opt->{single_work_dir}) if $subcmd eq 'ice';
    Kemu::Filelist::gen_libmaprc(\%all_libs, $comdir, $req_work, $opt->{single_work_dir}, $opt->{libmap_include}) if $subcmd eq 'ixcom';

    return {
        vlog_libs => \@vlog_libs_out,
        vhdl_libs => \@vhdl_libs_out,
        all_libs  => \%all_libs,
    };
}

1;
