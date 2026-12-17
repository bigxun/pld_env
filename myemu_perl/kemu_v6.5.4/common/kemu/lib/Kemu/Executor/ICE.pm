package Kemu::Executor::ICE;
use strict;
use warnings;
use utf8;
use Kemu::Message;
use File::Spec;
use File::Basename qw(basename);
use File::Path qw(make_path remove_tree);
use File::Copy qw(copy);
use TOML::Tiny qw(from_toml to_toml);
use Cwd qw(abs_path getcwd);
use parent 'Kemu::Executor';

sub _run_standard_flow {
    my ($self, $config, $opts) = @_;
    my $act_str = $opts->{act} || "all";
    my @actions;
    if ($act_str =~ /^(all|comp_all)$/i) {
        @actions = qw(syn impt comp);
    } else {
        @actions = split(/,/, lc($act_str));
    }

    foreach my $action (@actions) {
        my $success = 1;
        if ($action eq 'syn')  { 
            print_info("[Executor] Dispatching Stage: SYN");
            $success = $self->_execute_syn($opts); 
        }
        elsif ($action eq 'lint') { 
            print_info("[Executor] Dispatching Stage: LINT");
            $success = $self->_execute_lint($opts); 
        }
        elsif ($action eq 'elab') { 
            print_info("[Executor] Dispatching Stage: ELAB");
            $success = $self->_execute_elab($opts); 
        }
        elsif ($action eq 'impt') { 
            print_info("[Executor] Dispatching Stage: IMPT");
            $success = $self->_execute_impt($opts); 
        }
        elsif ($action eq 'comp') { 
            print_info("[Executor] Dispatching Stage: COMP");
            $success = $self->_execute_comp($opts); 
        }
        elsif ($action eq 'release') {
            print_info("[Executor] Dispatching Stage: RELEASE");
            $success = $self->_execute_release($opts, 0);
        }
        elsif ($action eq 'release_test') {
            print_info("[Executor] Dispatching Stage: RELEASE_TEST");
            $success = $self->_execute_release($opts, 1);
        }
        elsif ($action eq 'release_link') {
            print_info("[Executor] Dispatching Stage: RELEASE_LINK");
            $success = $self->_execute_release($opts, 2);
        }
        
        last unless $success;
    }
}

sub _execute_syn {
    my ($self, $opts) = @_;
    if ($opts->{xel}) {
        return $self->_execute_syn_xel($opts);
    } else {
        return $self->_execute_syn_discrete($opts);
    }
}

sub _execute_syn_xel {
    my ($self, $opts) = @_;
    my $xecompile_opt = $opts->{xecompile_opt} ? " " . $opts->{xecompile_opt} : "";
    my $script = File::Spec->catfile($opts->{comdir}, "syn.qel");
    return $self->_dispatch("xeCompile$xecompile_opt " . abs_path($script), "syn", $opts) if -e $script;
    return 1;
}

sub _execute_syn_discrete {
    my ($self, $opts) = @_;
    my $success = $self->_execute_lint($opts);
    if ($success) {
        $success = $self->_execute_elab($opts);
    }
    return $success;
}

sub _execute_lint {
    my ($self, $opts) = @_;
    if ($opts->{xel}) {
        print_warn("XEL mode does not support standalone 'lint'. Falling back to full SYN.");
        return $self->_execute_syn_xel($opts);
    }
    
    my @scripts = glob(File::Spec->catfile($opts->{comdir}, "syn_lint_*.sh"));
    if (!@scripts) {
        print_warn("[ICE] No syn_lint_*.sh scripts found to execute.");
        return 1;
    }
    my @dut_scripts   = grep { /_dut\.sh$/ } @scripts;
    my @tb_scripts    = grep { /_tb\.sh$/ } @scripts;
    my @other_scripts = grep { !/_(dut|tb)\.sh$/ } @scripts;

    if ($opts->{single_work_dir}) {
        my @ordered_scripts = (@dut_scripts, @other_scripts, @tb_scripts);
        print_info("[ICE] Dispatching " . scalar(@ordered_scripts) . " sequential lint jobs (single_work_dir is true)...");
        my $completed = 0;
        foreach my $script (@ordered_scripts) {
            my $basename = File::Basename::basename($script);
            my $job_name = $basename;
            $job_name =~ s/\.sh$//;
            my $success = $self->_dispatch("csh " . Cwd::abs_path($script), $job_name, $opts);
            if (!$success) {
                print_error("[Error] Sequential compilation failed for $job_name");
                return 0;
            }
            $completed++;
            print_info("[Success] Sequential compilation finished for $job_name ($completed/" . scalar(@ordered_scripts) . ")");
        }
        print_info("[ICE] All " . scalar(@ordered_scripts) . " sequential lint jobs completed successfully.");
        return 1;
    }

    # Parallel execution with fine-grained dependencies
    # tb scripts must wait for dut scripts to finish.
    # other scripts run completely in parallel.
    my %pids;
    my @ready_queue = (@dut_scripts, @other_scripts);
    my $tb_started = 0;
    my $dut_count = scalar(@dut_scripts);
    my $dut_completed = 0;
    
    my $total_jobs = scalar(@scripts);
    my $overall_completed = 0;
    my $overall_success = 1;

    print_info("[ICE] Dispatching $total_jobs parallel lint jobs...");

    if ($dut_count == 0) {
        push @ready_queue, @tb_scripts;
        $tb_started = 1;
    }

    while (@ready_queue > 0 || keys %pids > 0) {
        # Fork all ready jobs
        while (@ready_queue > 0) {
            my $script = shift @ready_queue;
            my $pid = fork();
            if (!defined $pid) {
                print_error("Cannot fork: $!");
                return 0;
            } elsif ($pid == 0) {
                setpgrp(0, 0);
                my $basename = File::Basename::basename($script);
                my $job_name = $basename;
                $job_name =~ s/\.sh$//;
                my $success = $self->_dispatch("csh " . Cwd::abs_path($script), $job_name, $opts);
                exit($success ? 0 : 1);
            } else {
                $pids{$pid} = $script;
            }
        }

        # Wait for any job to finish
        if (keys %pids > 0) {
            my $pid = waitpid(-1, 0);
            if ($pid > 0 && exists $pids{$pid}) {
                my $status = $? >> 8;
                my $finished_script = $pids{$pid};
                delete $pids{$pid};
                $overall_completed++;
                
                my $basename = File::Basename::basename($finished_script);
                my $job_name = $basename;
                $job_name =~ s/\.sh$//;

                if ($status != 0) {
                    print_error("[Error] Parallel compilation failed for $job_name ($overall_completed/$total_jobs)");
                    $overall_success = 0;
                    my @remaining_pids = keys %pids;
                    if (@remaining_pids) {
                        print_error("[Error] Aborting " . scalar(@remaining_pids) . " remaining jobs due to failure.");
                        foreach my $rpid (@remaining_pids) {
                            kill '-KILL', $rpid;
                        }
                    }
                    last;
                } else {
                    print_info("[Success] Parallel compilation finished for $job_name ($overall_completed/$total_jobs)");
                }

                if ($finished_script =~ /_dut\.sh$/) {
                    $dut_completed++;
                    if ($dut_completed == $dut_count && !$tb_started) {
                        push @ready_queue, @tb_scripts;
                        $tb_started = 1;
                    }
                }
            } elsif ($pid == -1) {
                # No more children
                last;
            }
        }
    }

    if (!$overall_success) {
        return 0;
    }

    print_info("[ICE] All $total_jobs parallel lint jobs completed successfully.");
    return 1;
}

sub _execute_elab {
    my ($self, $opts) = @_;
    if ($opts->{xel}) {
        print_warn("XEL mode does not support standalone 'elab'. Skipping.");
        return 1;
    }
    my $elab_script = File::Spec->catfile($opts->{comdir}, "syn_elab.sh");
    
    my $success = 1;
    if (-e $elab_script) {
        $success = $self->_dispatch("csh " . abs_path($elab_script), "syn_elab", $opts);
    }
    return $success;
}

sub _execute_impt {
    my ($self, $opts) = @_;
    my $xecompile_opt = $opts->{xecompile_opt} ? " " . $opts->{xecompile_opt} : "";
    my $script = File::Spec->catfile($opts->{comdir}, "impt.qel");
    return $self->_dispatch("xeCompile$xecompile_opt " . abs_path($script), "impt", $opts) if -e $script;
    return 1;
}

sub _execute_comp {
    my ($self, $opts) = @_;
    my $xecompile_opt = $opts->{xecompile_opt} ? " " . $opts->{xecompile_opt} : "";
    my $script = File::Spec->catfile($opts->{comdir}, "comp.qel");
    return $self->_dispatch("xeCompile$xecompile_opt " . abs_path($script), "comp", $opts) if -e $script;
    return 1;
}

sub _run_simulation {
    my ($self, $opts) = @_;
    my $simdir = $opts->{simdir} || "sim";
    
    $self->_prepare_sim_dir($opts, $simdir);
    
    $self->{log_path} = File::Spec->catfile($simdir, $self->{cmd_log});
    
    my $is_offline_dump = (($opts->{dump_mode} || '') eq 'offline');

    # Auto-cleanup existing PHY directory to prevent Palladium from appending to old traces
    if ($is_offline_dump) {
        my $phy_name = $opts->{phy_name} || 'kemu_waves';
        my $phy_dir = File::Spec->catfile($simdir, "$phy_name.phy");
        if (-d $phy_dir) {
            print_info("[KEMU] Cleaning up existing PHY directory: $phy_dir...");
            remove_tree($phy_dir);
        }
    }
    
    my $cmd = $self->_build_sim_cmd($opts);
    my $success = $self->_dispatch($cmd, "runtime", $opts);
    if ($success && $is_offline_dump) {
        print_info("[KEMU] Starting separate offline waveform extraction step... (Log: $simdir/extract.log)");
        $self->{log_path} = File::Spec->catfile($simdir, "extract.log");
        my $extract_cmd = $self->_build_extract_cmd($opts);
        $self->_dispatch($extract_cmd, "extract", $opts);
    }
}

sub _build_extract_cmd {
    my ($self, $opts) = @_;
    my $xedebug_opt = '';
    if (ref $opts->{xedebug_opt} eq 'ARRAY') {
        $xedebug_opt = " " . join(" ", @{$opts->{xedebug_opt}});
    } elsif ($opts->{xedebug_opt}) {
        $xedebug_opt = " " . $opts->{xedebug_opt};
    }
    
    $xedebug_opt .= " -fsdb" if defined $opts->{dump_wave} && $opts->{dump_wave} ne '';
    $xedebug_opt .= " -input gen_fsdb_offline.tcl";
    
    return "xeDebug$xedebug_opt";
}

sub _prepare_sim_dir {
    my ($self, $opts, $simdir) = @_;
    make_path($simdir) unless -d $simdir;
}

sub _build_sim_cmd {
    my ($self, $opts) = @_;
    my $script_name = $opts->{run_tcl} || "run.tcl";
    
    my $xedebug_opt = '';
    if (ref $opts->{xedebug_opt} eq 'ARRAY') {
        $xedebug_opt = " " . join(" ", @{$opts->{xedebug_opt}});
    } elsif ($opts->{xedebug_opt}) {
        $xedebug_opt = " " . $opts->{xedebug_opt};
    }
    
    $xedebug_opt .= " -gui" if $opts->{run_gui};
    $xedebug_opt .= " -fsdb" if defined $opts->{dump_wave} && $opts->{dump_wave} ne '';
    $xedebug_opt .= " -input $script_name";
    
    return "xeDebug$xedebug_opt";
}

sub _ice_build_sim_cmd {
    my $self = shift;
    return $self->_build_sim_cmd(@_);
}

sub _execute_release {
    my ($self, $opts, $test_mode) = @_;
    my $db_name = $opts->{cfg} || "default_db";
    my $comdir = $opts->{comdir};
    unless (-d $comdir) {
        print_error("Compilation directory $comdir does not exist. Cannot release.");
        return 0;
    }
    
    my $release_dir = $opts->{release_dir};
    if ($test_mode != 1) {
        unless ($release_dir) {
            print_error("release_dir is not configured.");
            return 0;
        }
        
        make_path($release_dir) unless -d $release_dir;
        $release_dir = abs_path($release_dir);
    }
    
    my ($sec,$min,$hour,$mday,$mon,$year) = localtime();
    my $timestamp = sprintf("%04d%02d%02d_%02d%02d%02d", $year+1900, $mon+1, $mday, $hour, $min, $sec);
    
    my $prefix_name = "${db_name}_${timestamp}";
    
    my $compress_prg = $opts->{release_compress_cmd};
    if (!$compress_prg) {
        if (system("which xz >/dev/null 2>&1") == 0) {
            $compress_prg = "xz -T 128";
        } elsif (system("which pigz >/dev/null 2>&1") == 0) {
            $compress_prg = "pigz";
        } else {
            $compress_prg = "gzip";
        }
    }
    
    my $final_tar;
    if (!$test_mode) {
        my $ext = ($compress_prg =~ /xz/) ? "tar.xz" : "tar.gz";
        my $tar_name = "${prefix_name}.${ext}";
        $final_tar = File::Spec->catfile($release_dir, $tar_name);
        
        print_info("[KEMU] Packaging database to $final_tar ...");
    }
    
    my @includes;
    if ($opts->{release_includes}) {
        @includes = ref($opts->{release_includes}) eq 'ARRAY' ? @{$opts->{release_includes}} : split(/[\s,]+/, $opts->{release_includes});
    } else {
        @includes = qw(.design CLOCK_SOURCES PARTITIONS PDB QTDB dbFiles cellList DISTRIBUTED tmp);
    }
    
    my @valid_files;
    foreach my $item (@includes) {
        my $item_path = File::Spec->catfile($comdir, $item);
        if (-e $item_path) {
            push @valid_files, $item;
        }
    }
    
    # Generate runtime .kemurc and copy setup.sh, Makefile
    eval {
        my $rc_file = ".kemurc";
        if (-e $rc_file) {
            open(my $fh, '<:utf8', $rc_file) or die "Cannot open $rc_file: $!";
            local $/ = undef;
            my $content = <$fh>;
            close($fh);
            
            my $raw_rc = from_toml($content);
            
            my $merged_base = {};
            my $merged_sim = {};
            
            my @chain = ('common');
            my $curr = $db_name;
            my @user_chain;
            my %seen = (common => 1);
            while ($curr && $curr ne 'common') {
                if ($seen{$curr}) { last; }
                $seen{$curr} = 1;
                unshift @user_chain, $curr;
                $curr = $raw_rc->{cfg}{$curr}{extends};
            }
            push @chain, @user_chain;
            
            my %skip_keys = map { $_ => 1 } qw(
                build sim extends
                verilog_filelist vhdl_filelist subsys
                compile_sw afile makelib mem_lib
                dummy_module dummy_instance wipe_module
                empty_map empty_file delete_list regex_delete_list replace_map regex_map
                define_list incdir
                vlan_opt vhan_opt ixcom_opt xrun_opt xmvlog_opt vavlog_opt vavhdl_opt vaelab_opt xecompile_opt
                ixclkgen_timescale ixclkgen_module ixclkgen_hierarchy ixclkgen_qel ixclkgen_toml ixclkgen_args ixcclkgen_path
                libmap_include
                keepnet_script target_compile_scripts
                release_dir release_extra_files release_compress_cmd
                bsub bsub_opt bsub_queue bsub_resource comdir scdet3confg scdet3config top_lib work clock_freq
                board top_module
            );
            
            foreach my $node (@chain) {
                if (my $node_cfg = $raw_rc->{cfg}{$node}) {
                    foreach my $k (keys %$node_cfg) {
                        my $norm_k = $k;
                        $norm_k =~ s/-/_/g;
                        next if $skip_keys{$norm_k};
                        next if $norm_k =~ /^user_command_.*(compile|import|design)$/;
                        $merged_base->{$k} = $node_cfg->{$k};
                    }
                    if (my $sim_cfg = $node_cfg->{sim}) {
                        foreach my $k (keys %$sim_cfg) {
                            my $norm_k = $k;
                            $norm_k =~ s/-/_/g;
                            next if $skip_keys{$norm_k};
                            next if $norm_k =~ /^user_command_.*(compile|import|design)$/;
                            $merged_sim->{$k} = $sim_cfg->{$k};
                        }
                    }
                }
            }
            
            if (!%$merged_sim) {
                die "[Error] The configuration '$db_name' (or its base configs) does not have a [cfg.*.sim] block! A sim block is strictly required for release.\n";
            }
            
            my $new_rc = { cfg => { $db_name => {} } };
            foreach my $k (keys %$merged_base) {
                $new_rc->{cfg}{$db_name}{$k} = $merged_base->{$k};
            }
            $new_rc->{cfg}{$db_name}{sim} = $merged_sim;
            
            my $toml_out = to_toml($new_rc);
            $toml_out =~ s/^\[cfg\]\n+//m;
            $toml_out =~ s/^\s+//;
            
            my $out_rc = File::Spec->catfile($comdir, ".kemurc");
            open(my $ofh, '>:utf8', $out_rc) or die "Cannot write $out_rc: $!";
            print $ofh $toml_out;
            close($ofh);
            push @valid_files, ".kemurc";
            print_info("[KEMU] Generated runtime .kemurc for packaging");
        }
        my @extras;
        if ($opts->{release_extra_files}) {
            @extras = ref($opts->{release_extra_files}) eq 'ARRAY' ? @{$opts->{release_extra_files}} : split(/[\s,]+/, $opts->{release_extra_files});
        }
        
        my $has_custom_makefile = grep { basename($_) eq 'Makefile' || basename($_) eq 'makefile' } @extras;
        if (!$has_custom_makefile) {
            my $mk_path = File::Spec->catfile($comdir, "Makefile");
            if (open(my $mfh, '>:utf8', $mk_path)) {
                print $mfh "export platform ?= PZ2_PXP1\n\n";
                print $mfh ".PHONY: run gen_mem run_gui\n\n";
                print $mfh "gen_mem:\n";
                print $mfh "\tpython3 ./gen_load_mem.py ./img_dir/palladium-img.yaml\n\n";
                print $mfh "run: gen_mem\n";
                print $mfh "\tkemu sim ice -c $db_name -d . \$(ARGS)\n\n";
                print $mfh "run_gui: gen_mem\n";
                print $mfh "\tkemu sim ice -c $db_name -d . --run-gui \$(ARGS)\n";
                close($mfh);
                push @valid_files, "Makefile" unless grep { $_ eq 'Makefile' } @valid_files;
                print_info("[KEMU] Generated default runtime Makefile for quick simulation");
            }
        }
        
        foreach my $file (@extras) {
            if (-e $file) {
                my $base = basename($file);
                my $dest = File::Spec->catfile($comdir, $base);
                copy($file, $dest) or warn "Failed to copy $file: $!";
                push @valid_files, $base;
                print_info("[KEMU] Copied $file to release package as $base");
            } else {
                print_warn("[KEMU] release_extra_files entry not found: $file");
            }
        }
    };
    if ($@) {
        print_warn("Failed to generate runtime simulation package components: $@");
    }
    
    unless (@valid_files) {
        print_error("No valid database files found in $comdir to package.");
        return 0;
    }
    
    my $files_str = join(" ", @valid_files);
    
    if ($test_mode == 1) {
        my $test_dir = File::Spec->catdir(getcwd(), "test_release_${prefix_name}");
        make_path($test_dir) unless -d $test_dir;
        print_info("[KEMU] release_test mode: linking files to $test_dir ...");
        my $success = 1;
        foreach my $file (@valid_files) {
            my $src = abs_path(File::Spec->catfile($comdir, $file));
            my $dst = File::Spec->catfile($test_dir, $file);
            if (!symlink($src, $dst)) {
                print_error("Failed to symlink $src to $dst: $!");
                $success = 0;
            }
        }
        if ($success) {
            print_info("[KEMU] Release test directory created successfully at $test_dir");
            print_info("You can enter this directory and run 'make run' to test it.");
        }
        return $success;
    } elsif ($test_mode == 2) {
        my $release_dst_dir = File::Spec->catdir($release_dir, $prefix_name);
        make_path($release_dst_dir) unless -d $release_dst_dir;
        print_info("[KEMU] release_link mode: copying files to $release_dst_dir ...");
        
        my $success = 1;
        foreach my $file (@valid_files) {
            my $src = File::Spec->catfile($comdir, $file);
            my $dst = File::Spec->catfile($release_dst_dir, $file);
            if (-d $src) {
                if (system("cp -r '$src' '$dst'") != 0) {
                    print_error("Failed to copy directory $src to $dst: $!");
                    $success = 0;
                }
            } else {
                if (system("cp '$src' '$dst'") != 0) {
                    print_error("Failed to copy file $src to $dst: $!");
                    $success = 0;
                }
            }
        }
        
        if ($success) {
            # generate link script
            my $link_script_name = "create_link_${prefix_name}.sh";
            my $link_script_path = File::Spec->catfile($release_dst_dir, $link_script_name);
            
            my $abs_release_dst_dir = abs_path($release_dst_dir);
            if (open(my $sfh, '>', $link_script_path)) {
                print $sfh "#!/bin/bash\n";
                print $sfh "# Auto-generated by Kemu release_link\n";
                print $sfh "TARGET_DIR=\${1:-$prefix_name}\n";
                print $sfh "echo \"[KEMU] Creating local workspace: \$TARGET_DIR\"\n";
                print $sfh "mkdir -p \"\$TARGET_DIR\"\n";
                print $sfh "cd \"\$TARGET_DIR\"\n";
                print $sfh "find \"$abs_release_dst_dir\" -maxdepth 1 -mindepth 1 ! -name \"$link_script_name\" | while IFS= read -r item; do\n";
                print $sfh "    filename=\$(basename \"\$item\")\n";
                print $sfh "    case \"\$filename\" in\n";
                print $sfh "        Makefile|makefile|*.py|*.tcl|*.sh|.kemurc|*.cfg)\n";
                print $sfh "            cp -r \"\$item\" .\n";
                print $sfh "            ;;\n";
                print $sfh "        *)\n";
                print $sfh "            ln -sf \"\$item\" .\n";
                print $sfh "            ;;\n";
                print $sfh "    esac\n";
                print $sfh "done\n";
                print $sfh "if [ -t 0 ]; then\n";
                print $sfh "    PARENT_COMM=\$(ps -p \$PPID -o comm= 2>/dev/null | sed 's/^[- ]*//')\n";
                print $sfh "    TARGET_SHELL=\"\"\n";
                print $sfh "    if [[ \"\$PARENT_COMM\" =~ (csh|tcsh|bash|zsh|sh)\$ ]]; then\n";
                print $sfh "        TARGET_SHELL=\"\$PARENT_COMM\"\n";
                print $sfh "    elif [ -n \"\$SHELL\" ]; then\n";
                print $sfh "        TARGET_SHELL=\"\$SHELL\"\n";
                print $sfh "    else\n";
                print $sfh "        TARGET_SHELL=\"csh\"\n";
                print $sfh "    fi\n";
                print $sfh "    echo \"[KEMU] Done. Dropping you into \$TARGET_DIR workspace (\$TARGET_SHELL)...\"\n";
                print $sfh "    exec \"\$TARGET_SHELL\"\n";
                print $sfh "else\n";
                print $sfh "    echo \"[KEMU] Done. Workspace setup complete at \$TARGET_DIR.\"\n";
                print $sfh "fi\n";
                close($sfh);
                chmod 0755, $link_script_path;
                print_info("[KEMU] Release directory created successfully at $release_dst_dir");
                print_info("[KEMU] Symlink script generated at $link_script_path");
                print_info("Run '$link_script_path' from your local directory to setup a local workspace.");
            } else {
                print_error("Failed to generate link script $link_script_path: $!");
                $success = 0;
            }
        }
        return $success;
    }
    
    my $cmd = "tar -I '$compress_prg' -chf '$final_tar' --transform 's,^,$prefix_name/,' $files_str";
    my $success = $self->_dispatch($cmd, "release", $opts);
    
    if ($success) {
        print_info("[KEMU] Release package successfully created at $final_tar");
    } else {
        print_error("Failed to create release package $final_tar");
        unlink($final_tar) if -e $final_tar;
    }
    return $success;
}

1;
