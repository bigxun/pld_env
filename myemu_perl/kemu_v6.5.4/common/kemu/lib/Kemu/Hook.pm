package Kemu::Hook;

# ====================================================================================
# Module Name: Kemu::Hook (V6.0.0)
# Description: Template preprocessor + Parameter injection engine.
#
# V6 Design Principles:
#   1. Templates display real EDA command structure — option flags (-work, -f, -sv, +incdir+) are visible in templates
#   2. Placeholders only replace VALUEs, not the complete command
#   3. {{#VAR}}...{{/VAR}} conditional blocks — kept when VAR is non-empty, removed when empty
#   4. {{^VAR}}...{{/VAR}} inverse blocks — kept when VAR is empty, removed when non-empty
#   5. EDA engineers can directly read, modify, and debug template files without knowing Perl
#   6. Dynamic routing of targets via injected environment variables ($::env)

# ====================================================================================

use strict;
use warnings;
use utf8;
use Kemu::Message;
use Kemu::Config;
use File::Path qw(make_path);
use File::Spec;
use File::Copy qw(copy);
use File::Basename qw(dirname basename);
use Cwd qw(abs_path);
use POSIX qw(strftime);

sub new {
    my ($class, $comdir) = @_;
    my $self = {
        comdir   => $comdir || "build",
        tmpl_dir => undef,
    };
    my $module_path = __FILE__;
    $module_path =~ s/\.pm$//;
    # Hook.pm → lib/Kemu/Hook → lib/Kemu → lib → common/kemu
    $self->{tmpl_dir} = File::Spec->catdir(dirname(dirname(dirname($module_path))), 'templates');
    return bless $self, $class;
}

# ============================================================================
# Main entry: Process corresponding templates based on subcmd and mode
# ============================================================================
sub process {
    my ($self, $config, $opts, $subcmd) = @_;
    make_path($self->{comdir});
    my $verbose = $opts->{verbose};

    print_info("[Hook] Processing templates for $subcmd database: $opts->{cfg}") if $verbose;

    my $vars = $self->_build_context($config, $opts, $subcmd, 0);

    if ($vars->{STATIC_CLOCK_SCRIPT}) {
        my $target_clk = File::Spec->catfile($self->{comdir}, $vars->{CLK_CFG_SCRIPT});
        print_info("[Hook] Using static clock script: $vars->{STATIC_CLOCK_SCRIPT} -> $target_clk") if $verbose;
        copy($vars->{STATIC_CLOCK_SCRIPT}, $target_clk) or print_warn("Failed to copy static clock script: $!");
        if ($vars->{PLUS_CLOCK_FREQUENCIES}) {
            if (open(my $afh, '>>', $target_clk)) {
                print $afh "\n# Additional dynamic frequencies from +clock_freq:\n" . $vars->{PLUS_CLOCK_FREQUENCIES};
                close($afh);
                print_info("[Hook] Appended +clock_freq to $target_clk") if $verbose;
            } else {
                print_warn("Failed to append to $target_clk: $!");
            }
        }
    } else {
        $self->_render_to($vars, 'shared/clocks.qel.tmpl',
            File::Spec->catfile($self->{comdir}, $vars->{CLK_CFG_SCRIPT}));
    }

    if ($vars->{CLOCK_FREQUENCIES} || $vars->{PLUS_CLOCK_FREQUENCIES} || $vars->{STATIC_CLOCK_SCRIPT}) {
        if ($subcmd eq 'ixcom') {
            $self->_render_to($vars, 'ixcom/gen_clk.sh.tmpl',
                File::Spec->catfile($self->{comdir}, 'gen_clk.sh'));
        }
    }

    if ($subcmd eq 'ice') {
        $self->_process_ice($vars, $opts);
    } elsif ($subcmd eq 'ixcom') {
        $self->_process_ixcom($vars, $opts);
    }

    return 1;
}

# ============================================================================
# Runtime script generation (sim subcommand)
# ============================================================================
sub process_runtime {
    my ($self, $config, $opts, $subcmd) = @_;
    my $verbose = $opts->{verbose};
    my $simdir = $opts->{simdir} || 'sim';

    make_path($simdir) unless -d $simdir;

    print_info("[Hook] Processing runtime templates for $subcmd") if $verbose;

    my $vars = $self->_build_context($config, $opts, $subcmd, 1);

    if ($subcmd eq 'ice') {
        $self->_render_to($vars, 'ice/run.tcl.tmpl',
            File::Spec->catfile($simdir, 'run.tcl'));
        $self->_render_to($vars, 'ice/gen_fsdb_offline.tcl.tmpl',
            File::Spec->catfile($simdir, 'gen_fsdb_offline.tcl'));
    } elsif ($subcmd eq 'ixcom') {
        # Sim rendering for IXCOM is currently disabled (refactoring)
    }

    if (my $board_val = $opts->{board}) {
        my $bp_file = File::Spec->catfile($simdir, 'cfg.bp');
        if (open(my $fh, '>', $bp_file)) {
            print $fh "$board_val\n";
            close($fh);
            print_info("[Hook] Generated $bp_file with board: $board_val") if $verbose;
        } else {
            warn "Cannot write $bp_file: $!";
        }
    }

    return 1;
}

# ============================================================================
# Variable context construction (Fine-grained variables, no longer concatenating full command line blocks)
# ============================================================================
sub _build_context {
    my ($self, $config, $opts, $subcmd, $is_sim) = @_;
    my $ctx = {};

    # ---- IXCOM Defaults (Unified work library, default hdldb and board) ----
    if ($subcmd eq 'ixcom') {
        $opts->{work}      ||= 'work';
        $opts->{top_lib}   ||= 'hdldb';
        $opts->{board}     ||= '0+1+2+3+4+5+6+7';
        $opts->{dut_module}||= $opts->{top_module} if $opts->{top_module};
    }

    # ---- Common Variables ----
    $ctx->{CFG_NAME}            = _require_opt($opts, 'cfg');
    if ($is_sim) {
        $ctx->{WORK}            = $opts->{work} || "";
    } else {
        $ctx->{WORK}            = _require_opt($opts, 'work');
    }
    if ($is_sim) {
        $ctx->{TOP_MODULE}      = $opts->{top_module} || "";
    } else {
        $ctx->{TOP_MODULE}      = _require_opt($opts, 'top_module');
    }
    $ctx->{TOP_NETLIST_NAME}    = $opts->{top_netlist_name} || $ctx->{TOP_MODULE};
    
    # ---- Extra Netlists Injection (Supports multiple files) ----
    my $extra_nl_block = '';
    if ($opts->{extra_netlists}) {
        foreach my $nl (split(/\s*,\s*/, $opts->{extra_netlists})) {
            $extra_nl_block .= "netlistFile {verilog $nl}\n";
        }
    }
    $ctx->{EXTRA_NETLISTS_BLOCK} = $extra_nl_block;
    
    my $has_local_vg = 0;
    if (($opts->{vlog_libs_out} && @{$opts->{vlog_libs_out}}) || 
        ($opts->{vhdl_libs_out} && @{$opts->{vhdl_libs_out}})) {
        $has_local_vg = 1;
    } elsif (defined $opts->{comdir} && -e File::Spec->catfile($opts->{comdir}, $ctx->{TOP_NETLIST_NAME} . ".vg")) {
        $has_local_vg = 1;
    }
    $ctx->{HAS_LOCAL_VG} = $has_local_vg;
    $ctx->{MODE}                = ($subcmd eq 'ice') ? 'ice' : 'vd';
    $ctx->{IS_ICE}              = ($subcmd eq 'ice') ? 1 : 0;

    if ($subcmd eq 'ixcom') {
        $ctx->{TOP_LIB}    = $opts->{top_lib};
    } else {
        if ($is_sim) {
            $ctx->{TOP_LIB} = $opts->{top_lib} || "";
        } else {
            $ctx->{TOP_LIB} = _require_opt($opts, 'top_lib');
        }
    }
    
    if ($is_sim) {
        $ctx->{BOARD}           = $opts->{board} || "";
    } else {
        $ctx->{BOARD}           = _require_opt($opts, 'board');
    }
    $ctx->{SESSION}             = $opts->{simdir}     || 'sim';
    $ctx->{SIM_DIR_ABS}         = File::Spec->rel2abs($ctx->{SESSION});
    my $raw_dbpath              = $opts->{run_dbpath} || $opts->{comdir} || $opts->{cfg};
    $ctx->{RUN_DBPATH}          = File::Spec->rel2abs($raw_dbpath);

    # ---- Filelist Options (Fine-grained: only contains -f, no command name concatenation) ----
    $ctx->{VLOG_LIBS} = $opts->{vlog_libs_out} || [];
    
    $ctx->{VHDL_LIBS} = $opts->{vhdl_libs_out} || [];

    # ---- Emulator Configuration (Fine-grained: infer mode from host/file) ----
    $ctx->{EMU_MODE}            = exists $opts->{emu_host} && $opts->{emu_host} ne '' ? 'host' : 'file';
    my $pre_dl = $opts->{user_command_pre_download} || '';
    $ctx->{EMU_HOST}            = ($pre_dl =~ /^\s*host\s+/m) ? '' : ($opts->{emu_host} || '');
    $ctx->{EMU_CONFIG_BLOCK}    = $is_sim ? "" : $self->_mk_emu_config($opts);
    my $keepnet_block = "";
    if ($opts->{keepnet_script}) {
        $keepnet_block .= "source $opts->{keepnet_script}\n";
    }
    if (my $kf = $opts->{keepnet_file}) {
        $kf = Kemu::Config::expand_env_vars($kf) if $kf =~ /\$/;
        $kf =~ s/\$([A-Za-z_][A-Za-z0-9_]*)/$ENV{$1} || ""/eg if $kf =~ /\$/;
        if (-f $kf) {
            open(my $fh, '<', $kf) or Kemu::Message::print_warn("Cannot open keepnet_file: $kf");
            while (my $line = <$fh>) {
                $line =~ s/^\s+|\s+$//g;
                next if $line eq '' || $line =~ /^#/;
                $keepnet_block .= "keepNet -add {$line}\n";
            }
            close($fh);
        } else {
            Kemu::Message::print_warn("keepnet_file not found: $kf");
        }
    }
    if (my $kn = $opts->{keepnets}) {
        foreach my $net (split(/\s*,\s*/, $kn)) {
            next if $net eq '';
            $keepnet_block .= "keepNet -add {$net}\n";
        }
    }
    $ctx->{EMU_KEEPNET_BLOCK} = $keepnet_block;
    $ctx->{TARGET_RELOCATE_SCRIPT} = $opts->{relocate_script} ? "source $opts->{relocate_script}" : "";
    # ---- Passthrough Options (Kept at the end of command, visible in template) ----
    my $define_str = "";
    if ($opts->{define_list}) {
        my @defs = ref $opts->{define_list} eq 'ARRAY' ? @{$opts->{define_list}} : split(/,/, $opts->{define_list});
        my @mapped = map { my $d = $_; $d =~ s/^\s+//; $d =~ s/\s+$//; "+define+$d" } @defs;
        $define_str = join(" \\\n  ", @mapped);
    }
    
    my $incdir_str = "";
    if ($opts->{incdir}) {
        my @incs = ref $opts->{incdir} eq 'ARRAY' ? @{$opts->{incdir}} : split(/,/, $opts->{incdir});
        my @mapped = map { my $d = $_; $d =~ s/^\s+//; $d =~ s/\s+$//; $d } @incs;
        if (@mapped) {
            $incdir_str = "+incdir+" . join("+", @mapped);
        }
    }
    
    $ctx->{DEFINE_STR} = $define_str;
    $ctx->{INCDIR_STR} = $incdir_str;

    my $vavlog_opt_str = ref $opts->{vavlog_opt} eq 'ARRAY' ? join(" \\\n  ", @{$opts->{vavlog_opt}}) : ($opts->{vavlog_opt} || '');
    my $vavlog_combined = $vavlog_opt_str;
    $vavlog_combined .= ($vavlog_combined && $define_str) ? " \\\n  $define_str" : $define_str;
    $vavlog_combined .= ($vavlog_combined && $incdir_str) ? " \\\n  $incdir_str" : $incdir_str;
    
    my $wipe_str = "";
    if ($opts->{wipe_module}) {
        my @wipes = ref $opts->{wipe_module} eq 'ARRAY' ? @{$opts->{wipe_module}} : split(/,/, $opts->{wipe_module});
        if (@wipes) {
            $wipe_str = "+ModuleStub+" . join("+", @wipes);
            $vavlog_combined .= ($vavlog_combined && $wipe_str) ? " \\\n  $wipe_str" : $wipe_str;
        }
    }
    
    $ctx->{EXTRA_VAVLOG_OPT} = $vavlog_combined ? " \\\n  $vavlog_combined" : "";

    my $vavhdl_opt_str = ref $opts->{vavhdl_opt} eq 'ARRAY' ? join(" \\\n  ", @{$opts->{vavhdl_opt}}) : ($opts->{vavhdl_opt} || '');
    $ctx->{EXTRA_VAVHDL_OPT} = $vavhdl_opt_str ? " \\\n  $vavhdl_opt_str" : "";
    
    my $vaelab_opt_str = ref $opts->{vaelab_opt} eq 'ARRAY' ? join(" \\\n  ", @{$opts->{vaelab_opt}}) : ($opts->{vaelab_opt} || '');
    $ctx->{EXTRA_VAELAB_OPT} = $vaelab_opt_str ? " \\\n  $vaelab_opt_str" : "";
    
    my $needs_valib = 0;
    if ($opts->{work} && lc($opts->{work}) ne 'work') {
        $needs_valib = 1;
    } else {
        foreach my $lib (@{$ctx->{VLOG_LIBS} || []}, @{$ctx->{VHDL_LIBS} || []}) {
            if (lc($lib->{LIB}) ne 'work') {
                $needs_valib = 1;
                last;
            }
        }
    }
    $ctx->{VALIB_OPT} = $needs_valib ? "\\\n  -vaLib va.lib " : "";
    
    my $xecompile_opt_str = ref $opts->{xecompile_opt} eq 'ARRAY' ? join(" \\\n  ", @{$opts->{xecompile_opt}}) : ($opts->{xecompile_opt} || '');
    $ctx->{EXTRA_XECOMPILE_OPT} = $xecompile_opt_str ? " \\\n  $xecompile_opt_str" : "";
    
    my $designImport_opt_str = ref $opts->{designImport_opt} eq 'ARRAY' ? join(" ", @{$opts->{designImport_opt}}) : ($opts->{designImport_opt} || '');
    $ctx->{EXTRA_DESIGNIMPORT_OPT} = $designImport_opt_str ? " $designImport_opt_str" : "";
    
    my $vlan_opt_str = ref $opts->{vlan_opt} eq 'ARRAY' ? join(" \\\n  ", @{$opts->{vlan_opt}}) : ($opts->{vlan_opt} || '');
    my $vlan_combined = $vlan_opt_str;
    $vlan_combined .= ($vlan_combined && $define_str) ? " \\\n  $define_str" : $define_str;
    $vlan_combined .= ($vlan_combined && $incdir_str) ? " \\\n  $incdir_str" : $incdir_str;
    $vlan_combined .= ($vlan_combined) ? " \\\n  -libmaprc libmap.rc" : "-libmaprc libmap.rc";
    $ctx->{EXTRA_VLAN_OPT} = $vlan_combined ? " \\\n  $vlan_combined" : "";
    
    my $vhan_opt_str = ref $opts->{vhan_opt} eq 'ARRAY' ? join(" \\\n  ", @{$opts->{vhan_opt}}) : ($opts->{vhan_opt} || '');
    my $vhan_combined = $vhan_opt_str;
    $vhan_combined .= ($vhan_combined) ? " \\\n  -libmaprc libmap.rc" : "-libmaprc libmap.rc";
    $ctx->{EXTRA_VHAN_OPT} = $vhan_combined ? " \\\n  $vhan_combined" : "";
    
    my $wipe_str_ixcom = "";
    if ($opts->{wipe_module}) {
        my @wipes = ref $opts->{wipe_module} eq 'ARRAY' ? @{$opts->{wipe_module}} : split(/,/, $opts->{wipe_module});
        if (@wipes) {
            $wipe_str_ixcom = join(" ", map { "-bbcell $_" } @wipes);
        }
    }

    my $ixcom_opt_str = ref $opts->{ixcom_opt} eq 'ARRAY' ? join(" \\\n  ", @{$opts->{ixcom_opt}}) : ($opts->{ixcom_opt} || '');
    my $ixcom_combined = $ixcom_opt_str;
    my $vaelab_flat_str = ref $opts->{vaelab_opt} eq 'ARRAY' ? join(" ", @{$opts->{vaelab_opt}}) : ($opts->{vaelab_opt} || '');
    if ($vaelab_flat_str) {
        $ixcom_combined .= ($ixcom_combined) ? " \\\n  -vaelabargs \"$vaelab_flat_str\"" : "-vaelabargs \"$vaelab_flat_str\"";
    }
    my $xmvlog_flat_str = ref $opts->{xmvlog_opt} eq 'ARRAY' ? join(" ", @{$opts->{xmvlog_opt}}) : ($opts->{xmvlog_opt} || '');
    if ($xmvlog_flat_str) {
        $ixcom_combined .= ($ixcom_combined) ? " \\\n  -xmvlogargs \"$xmvlog_flat_str\"" : "-xmvlogargs \"$xmvlog_flat_str\"";
    }
    
    $ctx->{EXTRA_IXCOM_OPT} = $ixcom_combined ? " \\\n  $ixcom_combined" : "";
    
    my $xrun_opt_str = ref $opts->{xrun_opt} eq 'ARRAY' ? join(" \\\n  ", @{$opts->{xrun_opt}}) : ($opts->{xrun_opt} || '');
    my $xrun_combined = $xrun_opt_str;
    $xrun_combined .= ($xrun_combined && $define_str) ? " \\\n  $define_str" : $define_str;
    $xrun_combined .= ($xrun_combined && $incdir_str) ? " \\\n  $incdir_str" : $incdir_str;
    $xrun_combined .= ($xrun_combined) ? " \\\n  -libmaprc libmap.rc" : "-libmaprc libmap.rc";
    $xrun_combined .= ($xrun_combined && $wipe_str_ixcom) ? " \\\n  $wipe_str_ixcom" : $wipe_str_ixcom;
    $ctx->{EXTRA_XRUN_OPT} = $xrun_combined ? " \\\n  $xrun_combined" : "";
    
    my $xedebug_opt_str = ref $opts->{xedebug_opt} eq 'ARRAY' ? join(" \\\n  ", @{$opts->{xedebug_opt}}) : ($opts->{xedebug_opt} || '');
    $ctx->{EXTRA_XEDEBUG_OPT} = $xedebug_opt_str ? " \\\n  $xedebug_opt_str" : "";

    # ---- ICE Specific ----
    $ctx->{IMPORT_MODE}      = $opts->{incr} ? 'incr' : 'full';
    $ctx->{ACTIONS}          = $opts->{act} || 'all';
    

    # ---- Clock Configuration ----
    my $cake_val = 1; # Default CAKE 1
    if ($opts->{cake2}) {
        $cake_val = 2;
    } elsif ($opts->{cake1}) {
        $cake_val = 1;
    }
    $ctx->{CLOCK_OPTIONS}    = "set clock_mode $cake_val";
    # Auto-generation of Clock files via ixclkgen
    $ctx->{CAKE_VERSION} = $cake_val;
    $ctx->{CLK_MODULE} = $opts->{ixclkgen_module} || '_ixc_clkgen';
    $ctx->{CLK_TIMESCALE} = $opts->{ixclkgen_timescale} || '1ns/10ps';
    $ctx->{CLK_HIERARCHY} = $opts->{ixclkgen_hierarchy} || 'tb_dut_top.';
    
    # Clock script detection (support static clock.qel)
    my $clock_script = $opts->{clock_scripts} || $opts->{clock_script};
    if (ref($clock_script) eq 'ARRAY') {
        $clock_script = $clock_script->[0];
    } elsif ($clock_script && $clock_script =~ /,/) {
        my @list = split(/,/, $clock_script);
        $clock_script = $list[0];
    }
    if (!$clock_script) {
        for my $cand ("clock.qel", "clocks.qel", "scripts/ice/clock.qel", "scripts/ice/clocks.qel", "scripts/ixcom/clock.qel", "scripts/ixcom/clocks.qel") {
            if (-f $cand) {
                $clock_script = $cand;
                last;
            }
        }
    }
    if ($clock_script && -f $clock_script) {
        $ctx->{STATIC_CLOCK_SCRIPT} = $clock_script;
        $ctx->{CLK_CFG_SCRIPT} = basename($clock_script);
    } else {
        $ctx->{CLK_CFG_SCRIPT} = $subcmd eq 'ixcom' ? ($ctx->{CLK_MODULE} . ".qel") : "clocks.qel";
    }
    $ctx->{CLK_OUT_FILE} = $ctx->{CLK_MODULE} . ".sv";
    $ctx->{EXTRA_IXCLKGEN_OPT} = $opts->{ixclkgen_args} || "";
    
    # Check if explicit '+clock_freq' was provided (to append to static clock.qel)
    my $plus_clk_raw = $opts->{"+clock_freq"} || $opts->{plus_clock_freq};
    if (!$plus_clk_raw && $opts->{has_plus_clock_freq}) {
        $plus_clk_raw = $opts->{clock_freq};
    }
    
    my $plus_freq_block = "";
    if ($plus_clk_raw) {
        my @freqs = ref $plus_clk_raw eq 'ARRAY' ? @$plus_clk_raw : split(/,/, $plus_clk_raw);
        foreach my $item (@freqs) {
            $item =~ s/^\s+|\s+$//g;
            next if $item eq '';
            if ($item =~ /^clockFrequency\s+-add\s+/i) {
                $plus_freq_block .= "$item\n";
            } elsif ($item =~ /^\{?([^=\s]+)\s*=\s*(.+)\}?$/) {
                my ($clk, $val) = ($1, $2);
                $clk =~ s/^\s+|\s+$//g;
                $val =~ s/^\s+|\s+$//g;
                if ($val =~ /^(\d+(?:\.\d+)?)\s*([a-zA-Z]+)$/) {
                    $val = "$1$2";
                }
                $plus_freq_block .= "clockFrequency -add {$clk $val}\n";
            } elsif ($item =~ /^\{?\s*([^\s{}]+)\s+([0-9.]+\s*[a-zA-Z]+)\s*\}?$/) {
                my ($clk, $val) = ($1, $2);
                $val =~ s/\s+//g;
                $plus_freq_block .= "clockFrequency -add {$clk $val}\n";
            } else {
                $plus_freq_block .= "clockFrequency -add {$item}\n";
            }
        }
    }
    $ctx->{PLUS_CLOCK_FREQUENCIES} = $plus_freq_block;

    my $clk_freq_block = "";
    # 1. Parse ixclkgen_qel (raw QEL strings)
    if ($opts->{ixclkgen_qel}) {
        my @freqs = ref $opts->{ixclkgen_qel} eq 'ARRAY' ? @{$opts->{ixclkgen_qel}} : split(/,/, $opts->{ixclkgen_qel});
        foreach my $freq (@freqs) {
            $freq =~ s/^\s+|\s+$//g;
            next if $freq eq '';
            $clk_freq_block .= "$freq\n";
        }
    }
    
    # 2. Parse clock_freq (key=value shorthand)
    my $parsed_clock_freq = "";
    if ($opts->{clock_freq}) {
        my @freqs = ref $opts->{clock_freq} eq 'ARRAY' ? @{$opts->{clock_freq}} : split(/,/, $opts->{clock_freq});
        foreach my $item (@freqs) {
            $item =~ s/^\s+|\s+$//g;
            if ($item =~ /^([^=]+)=(.+)$/) {
                my $clk = $1;
                my $val = $2;
                $clk =~ s/^\s+|\s+$//g;
                $val =~ s/^\s+|\s+$//g;
                
                # Format: "200 MHz" -> "200MHz" to match Palladium requirements
                if ($val =~ /^(\d+(?:\.\d+)?)\s*([a-zA-Z]+)$/) {
                    $val = "$1$2";
                }
                
                $parsed_clock_freq .= "clockFrequency -add {$clk $val}\n";
            }
        }
    }

    if ($ctx->{STATIC_CLOCK_SCRIPT}) {
        # If static script is used, ANY dynamic clocks (clock_freq or +clock_freq) go into PLUS_CLOCK_FREQUENCIES to be appended
        $ctx->{PLUS_CLOCK_FREQUENCIES} = $plus_freq_block . $parsed_clock_freq;
        # Force CLOCK_FREQUENCIES to true so templates include the ixcom_clks module flags
        $ctx->{CLOCK_FREQUENCIES} = "1";
    } else {
        $clk_freq_block .= $parsed_clock_freq;
        if ($plus_freq_block) {
            $clk_freq_block .= $plus_freq_block;
        }
        $ctx->{CLOCK_FREQUENCIES} = $clk_freq_block;
    }

    if ($ctx->{CLOCK_FREQUENCIES} || $ctx->{PLUS_CLOCK_FREQUENCIES}) {
        # Inject the generated clock RTL into the compilation flow automatically (IXCOM only)
        my $clk_v = $ctx->{CLK_MODULE} . ".sv";
        if ($subcmd eq 'ixcom') {
            $ctx->{EXTRA_XRUN_OPT} = ($ctx->{EXTRA_XRUN_OPT} || '') . " \\\n  $clk_v";
            # For ixcom, we add +iscDelay+<module>
            my $mod = $ctx->{CLK_MODULE};
            $ctx->{EXTRA_IXCOM_OPT} = ($ctx->{EXTRA_IXCOM_OPT} || '') . " \\\n  +iscDelay+${mod}";
        }
    }

    $ctx->{USER_COMMAND_PRE_CLKGEN} = $opts->{user_command_pre_clkgen} || '';
    $ctx->{USER_COMMAND_POST_CLKGEN} = $opts->{user_command_post_clkgen} || '';

    # ---- IXCOM Specific ----

    $ctx->{DUT_MODULE}       = $opts->{dut_module}       || $opts->{top_module} || 'top';
    $ctx->{IXCOM_QEL_PATH}   = abs_path(File::Spec->catfile($self->{comdir}, 'ixcom.qel')) || '';
    $ctx->{IXCOM_CLEAN}      = '-clean';
    $ctx->{IXCOM_HW_MODE}    = (lc($opts->{ixcom_mode} || 'hw') ne 'sw') ? 1 : 0;
    $ctx->{XECOMPILE_ARGS}   = $opts->{xecompile_args}   || '';
    
    my $hdlice_jobs = $opts->{parallel_hdlice} || '';
    $ctx->{PARALLEL_HDLICE}  = $hdlice_jobs ? $hdlice_jobs : '';

    # ---- Dummy/Skip Module Options (Fine-grained) ----
    $ctx->{HDL_SYNTH_EXTRA}   = $opts->{hdsynth_extra} || '';

    # ---- Dummy module stubs (Multi-line block, block preservation mode) ----
    $ctx->{DUMMY_MODULE_STUBS} = $self->_mk_dummy_module_stubs($opts);
    $ctx->{DUMMY_INSTANCE_STUBS} = $self->_mk_dummy_instance_stubs($opts);

    # IXCOM-specific single-line stubs (for -bbcell and -Vdelabargs)
    my @wipe_arr = $opts->{wipe_module} ? (ref $opts->{wipe_module} eq 'ARRAY' ? @{$opts->{wipe_module}} : split(/,/, $opts->{wipe_module})) : ();
    $ctx->{IXCOM_WIPE_BBCELLS} = @wipe_arr ? join(" ", map { "-bbcell $_" } @wipe_arr) : "";

    my @mod_stubs = $opts->{dummy_module} ? split(/,/, $opts->{dummy_module}) : ();
    $ctx->{IXCOM_MODULE_STUBS} = @mod_stubs ? join(" ", map { "-moduleStub=$_" } @mod_stubs) : "";

    my @inst_stubs = $opts->{dummy_instance} ? split(/,/, $opts->{dummy_instance}) : ();
    $ctx->{IXCOM_INSTANCE_STUBS} = @inst_stubs ? join(" ", map { "-instanceStub=$_" } @inst_stubs) : "";


    # New specific hooks (pre and post)
    $ctx->{USER_COMMAND_PRE_IMPORT}      = $opts->{user_command_pre_import} || '';
    $ctx->{USER_COMMAND_POST_IMPORT}     = $opts->{user_command_post_import} || '';
    $ctx->{USER_COMMAND_PRE_PRECOMPILE}  = $opts->{user_command_pre_precompile} || '';
    $ctx->{USER_COMMAND_POST_PRECOMPILE} = $opts->{user_command_post_precompile} || '';
    $ctx->{USER_COMMAND_PRE_COMPILE}     = $opts->{user_command_pre_compile} || '';
    $ctx->{USER_COMMAND_POST_COMPILE}    = $opts->{user_command_post_compile} || '';
    $ctx->{USER_COMMAND_PRE_DEBUG}       = $opts->{user_command_pre_debug} || '';
    $ctx->{USER_COMMAND_POST_DEBUG}      = $opts->{user_command_post_debug} || '';
    $ctx->{USER_COMMAND_PRE_DOWNLOAD}    = $opts->{user_command_pre_download} || '';
    $ctx->{USER_COMMAND_POST_DOWNLOAD}   = $opts->{user_command_post_download} || '';
    $ctx->{USER_COMMAND_PRE_DESIGN}      = $opts->{user_command_pre_design} || '';
    $ctx->{USER_COMMAND_POST_DESIGN}     = $opts->{user_command_post_design} || '';
    # ---- Trigger Configuration ----
    if ($opts->{trigger}) {
        my @triggers = ref $opts->{trigger} eq 'ARRAY' ? @{$opts->{trigger}} : split(/\n/, $opts->{trigger});
        if (@triggers) {
            my $tdf_content = "";
            my $idx = 0;
            foreach my $trig (@triggers) {
                # Handle cases like "top.dut.mcu.single_a == 'b0"
                # Support curly braces and spaces in hierarchy (e.g. top.{GEN[0].gen_inst }.en_i)
                if ($trig =~ /^(.*?)(?:\s*([=!><]+.*))?$/) {
                    my $path = $1;
                    my $cond = $2 || "";
                    $path =~ s/\s+$//;
                    if ($path =~ /^(.*)\.([^\.]+)$/) {
                        my $scope = $1;
                        my $sig   = $2;
                        $tdf_content .= "scope $scope;\n";
                        $tdf_content .= "instance debug_inst_$idx;\n";
                        $tdf_content .= "state debug_state_$idx {\n";
                        $tdf_content .= "  if ($sig $cond) {\n";
                        $tdf_content .= "   debug_trigger_$idx:TRIGGER;\n";
                        $tdf_content .= "  }\n";
                        $tdf_content .= "}\n\n";
                        $idx++;
                    } else {
                        Kemu::Message::print_warn("Failed to parse trigger scope/signal from: $trig");
                    }
                }
            }
            if ($tdf_content ne "") {
                my $simdir = $opts->{simdir} || 'sim';
                make_path($simdir) unless -d $simdir;
                my $tdf_path = File::Spec->catfile($simdir, 'debug.tdf');
                open(my $fh, '>', $tdf_path) or die "Cannot write $tdf_path: $!";
                print $fh $tdf_content;
                close($fh);
                
                my $abs_tdf = abs_path($tdf_path) || $tdf_path;
                my $sdl_cmds = "sdl -load $abs_tdf\nsdl -enable";
                if ($opts->{dump_wave} || (($opts->{dump_mode} || '') eq 'offline')) {
                    $opts->{user_command_pre_run} = $opts->{user_command_pre_run} ? $opts->{user_command_pre_run} . "\n" . $sdl_cmds : $sdl_cmds;
                }
            }
        }
    }

    $ctx->{USER_COMMAND_PRE_RUN}         = $opts->{user_command_pre_run} || '';
    $ctx->{USER_COMMAND_POST_RUN}        = $opts->{user_command_post_run} || '';

    # ---- Target scripts (Multi-line block, block preservation mode) ----
    $ctx->{TARGET_COMPILE_SCRIPTS} = $self->_mk_target_compile_scripts($config, $opts, $subcmd);
    $ctx->{DB_PATH} = $opts->{comdir};
    
# ---- XRUN Options (Fine-grained, template displays flags) ----

    $ctx->{IXCOM_MAKELIB_LIB}    = $opts->{makelib} || '';
    $ctx->{IXCOM_AFILE_PATH}     = '';
    if ($opts->{afile}) {
        $ctx->{IXCOM_AFILE_PATH} = abs_path($opts->{afile}) || $opts->{afile};
    }


    $ctx->{RUN_GUI_FLAG}     = $opts->{run_gui}  ? '-gui' : '';
    $ctx->{RUN_WAIT_FLAG}    = $opts->{run_wait} ? '-wait' : '-nowait';
    $ctx->{RUN_TCL}          = $opts->{run_tcl}   || 'run.tcl';
    
    # ---- Probe Configuration ----
    my $is_offline = (($opts->{dump_mode} || '') eq 'offline') ? 1 : 0;
    $ctx->{DUMP_MODE_OFFLINE}= $is_offline;
    $ctx->{DUMP_TIME_UNIT} = $opts->{dump_time_unit} || '';
    $ctx->{DUMP_TRACE_MEM_SIZE} = $opts->{dump_trace_mem_size} || '';
    $ctx->{DUMP_TRIGGER_POS} = $opts->{dump_trigger_pos} || '';
    $ctx->{PHY_NAME}          = $opts->{phy_name}          || 'kemu_waves';
    $ctx->{WAVEFORM_NAME}     = $opts->{waveform_name}     || 'waves';
    $ctx->{WAVEFORM_NUMFILES} = $opts->{waveform_numfiles} || '10';

    # KEMU_DUMP_WAVE strictly controls offline flow
    $ctx->{DUMP_WAVE_ENABLED} = $is_offline;
    $ctx->{DUMP_MODE}         = $opts->{dump_mode} || '';
    $ctx->{WAVEFORM_FORMAT}   = ($opts->{dump_wave} && $opts->{dump_wave} ne '1') ? $opts->{dump_wave} : 'fsdb';

    if ($opts->{mthosts}) {
        my @hosts = ref($opts->{mthosts}) eq 'ARRAY' ? @{$opts->{mthosts}} : split(/,/, $opts->{mthosts});
        $ctx->{MT_HOST_CMD} = 'xeset mtHost {' . join(',', @hosts) . '}';
    } elsif ($opts->{lsf_mt_host}) {
        my $num_hosts = $opts->{lsf_mt_num} || 10;
        $ctx->{MT_HOST_CMD} = 'xeset mtHost "LSF ' . $num_hosts . ' ' . $opts->{lsf_mt_host} . '"';
    }

    my @probes;
    if ($opts->{probe}) {
        if (ref $opts->{probe} eq 'ARRAY') {
            @probes = @{$opts->{probe}};
        } else {
            @probes = split(/\n/, $opts->{probe});
        }
    }
    
    if (@probes == 0 && $ctx->{TOP_MODULE}) {
        push @probes, "probe -create $ctx->{TOP_MODULE} -depth all -all";
    }
    
    $ctx->{PROBE_COMMANDS} = join("\n", @probes) . "\n";
    
    my $user = $ENV{USER} || 'kemu_user';
    my $short_ts = strftime("%m%d%H%M", localtime);
    $ctx->{SESSION_NAME} = $opts->{run_session} || "${user}_${short_ts}";

    return $ctx;
}

# ============================================================================
# ICE Template Processing
# ============================================================================
sub _process_ice {
    my ($self, $vars, $opts) = @_;

    my $act_str = $opts->{act} || "all";
    my %actions;
    if ($act_str =~ /^(all|comp_all)$/i) {
        %actions = (syn => 1, impt => 1, comp => 1);
    } else {
        %actions = map { lc($_) => 1 } split(/,/, $act_str);
    }

    if ($actions{syn} || $actions{lint} || $actions{elab}) {
        if ($opts->{xel}) {
            $self->_render_to($vars, 'ice/syn_xel.qel.tmpl',
                File::Spec->catfile($self->{comdir}, 'syn.qel'));
        } else {
            my $orig_vavlog_opt = $vars->{EXTRA_VAVLOG_OPT};
            foreach my $vlog_lib (@{$vars->{VLOG_LIBS}}) {
                # Setup context specifically for this library
                if (($vlog_lib->{TYPE} || '') eq 'dut' || ($vlog_lib->{TYPE} || '') eq 'tb') {
                    $vars->{WORK} = $opts->{work} || 'work';
                } else {
                    $vars->{WORK} = $opts->{single_work_dir} ? ($opts->{work} || 'work') : $vlog_lib->{LIB};
                }
                $vars->{WORK_OPT} = lc($vars->{WORK}) eq 'work' ? "" : "\\\n  -work $vars->{WORK} ";
                $vars->{LIB_NAME} = $vlog_lib->{LIB};
                
                # Apply DUT/TB specific vavlog opts
                my $base_extra = $orig_vavlog_opt || "";
                if (($vlog_lib->{TYPE} || '') eq 'dut' && $opts->{dut_vavlog_opt}) {
                    my $opt_str = ref $opts->{dut_vavlog_opt} eq 'ARRAY' ? join(" \\\n  ", @{$opts->{dut_vavlog_opt}}) : $opts->{dut_vavlog_opt};
                    $vars->{EXTRA_VAVLOG_OPT} = $base_extra ? "$base_extra \\\n  $opt_str" : " \\\n  $opt_str";
                } elsif (($vlog_lib->{TYPE} || '') eq 'tb' && $opts->{tb_vavlog_opt}) {
                    my $opt_str = ref $opts->{tb_vavlog_opt} eq 'ARRAY' ? join(" \\\n  ", @{$opts->{tb_vavlog_opt}}) : $opts->{tb_vavlog_opt};
                    $vars->{EXTRA_VAVLOG_OPT} = $base_extra ? "$base_extra \\\n  $opt_str" : " \\\n  $opt_str";
                } else {
                    $vars->{EXTRA_VAVLOG_OPT} = $base_extra;
                }

                my @fls = split(/,/, $vlog_lib->{FL});
                $vars->{VERILOG_FL_OPTS} = join(" ", map { "-f " . File::Basename::basename($_) } @fls);
                $self->_render_to($vars, 'ice/syn_lint_vlog.sh.tmpl',
                    File::Spec->catfile($self->{comdir}, "syn_lint_vlog_$vlog_lib->{LIB}.sh"));
            }
            
            foreach my $vhdl_lib (@{$vars->{VHDL_LIBS}}) {
                $vars->{WORK} = $opts->{single_work_dir} ? ($opts->{work} || 'work') : $vhdl_lib->{LIB};
                $vars->{WORK_OPT} = lc($vars->{WORK}) eq 'work' ? "" : "\\\n  -work $vars->{WORK} ";
                $vars->{LIB_NAME} = $vhdl_lib->{LIB};
                my @fls = split(/,/, $vhdl_lib->{FL});
                $vars->{VHDL_FL_OPTS} = join(" ", map { "-f " . File::Basename::basename($_) } @fls);
                $self->_render_to($vars, 'ice/syn_lint_vhdl.sh.tmpl',
                    File::Spec->catfile($self->{comdir}, "syn_lint_vhdl_$vhdl_lib->{LIB}.sh"));
            }
            
            if ($opts->{dut_module} && $opts->{top_module}) {
                my $dut_vaelab_opt_str = ref $opts->{dut_vaelab_opt} eq 'ARRAY' ? join(" \\\n  ", @{$opts->{dut_vaelab_opt}}) : ($opts->{dut_vaelab_opt} || '');
                my $tb_vaelab_opt_str = ref $opts->{tb_vaelab_opt} eq 'ARRAY' ? join(" \\\n  ", @{$opts->{tb_vaelab_opt}}) : ($opts->{tb_vaelab_opt} || '');
                my $base_extra = $vars->{EXTRA_VAELAB_OPT} || "";

                my $dut_extra = $base_extra;
                if ($dut_vaelab_opt_str) {
                    $dut_extra = $dut_extra ? "$dut_extra \\\n  $dut_vaelab_opt_str" : " \\\n  $dut_vaelab_opt_str";
                }
                my $tb_extra = $base_extra;
                if ($tb_vaelab_opt_str) {
                    $tb_extra = $tb_extra ? "$tb_extra \\\n  $tb_vaelab_opt_str" : " \\\n  $tb_vaelab_opt_str";
                }
                my $skip_mod = "-SkipModule \"+skipModule $opts->{dut_module}\"";
                $tb_extra = $tb_extra ? "$tb_extra \\\n  $skip_mod" : " \\\n  $skip_mod";

                $vars->{ELAB_TASKS} = [
                    {
                        MODULE => $opts->{dut_module},
                        NETLIST_NAME => $opts->{dut_module},
                        EXTRA_VAELAB_OPT => $dut_extra,
                    },
                    {
                        MODULE => $opts->{top_module},
                        NETLIST_NAME => $opts->{top_netlist_name} || $opts->{top_module},
                        EXTRA_VAELAB_OPT => $tb_extra,
                    }
                ];
            }
            $self->_render_to($vars, 'ice/syn_elab.sh.tmpl',
                File::Spec->catfile($self->{comdir}, 'syn_elab.sh'));
        }
    }

    if ($actions{impt}) {
        $self->_render_to($vars, 'ice/impt.qel.tmpl',
            File::Spec->catfile($self->{comdir}, 'impt.qel'));
    }

    if ($actions{comp}) {
        $self->_render_to($vars, 'ice/comp.qel.tmpl',
            File::Spec->catfile($self->{comdir}, 'comp.qel'));
    }

}

# ============================================================================
# IXCOM Template Processing
# ============================================================================
sub _process_ixcom {
    my ($self, $vars, $opts) = @_;

    # 1. Process VLOG_LIBS and Clock Gen File
    my $vlan_cmds = "";
    my $clock_processed = 0;
    if (@{$vars->{VLOG_LIBS}}) {
        my $fl_idx = 1;
        foreach my $vlog_lib (@{$vars->{VLOG_LIBS}}) {
            my $fl = File::Basename::basename($vlog_lib->{FL});
            my $orig_lib = $vlog_lib->{LIB} || "flist_${fl_idx}";
            
            my $cmd = "vlan -work $orig_lib -sv";
            if (!$clock_processed && $vars->{CLOCK_FREQUENCIES}) {
                my $clk_v = $vars->{CLK_MODULE} . ".sv";
                $cmd .= " $clk_v -f $fl -v $opts->{ixcclkgen_path} -vtimescale $vars->{CLK_TIMESCALE}";
                $clock_processed = 1;
            } else {
                $cmd .= " -f $fl";
            }
            
            $cmd .= " -l vlan_${orig_lib}.log";
            $cmd .= " $vars->{EXTRA_VLAN_OPT}";
            
            $vlan_cmds .= "$cmd\n";
            $fl_idx++;
        }
    }
    
    # 2. Process Clock Gen File (if no VLOG_LIBS were present)
    if (!$clock_processed && $vars->{CLOCK_FREQUENCIES}) {
        my $clk_v = $vars->{CLK_MODULE} . ".sv";
        $vlan_cmds .= "vlan -sv $clk_v -v $opts->{ixcclkgen_path} -vtimescale $vars->{CLK_TIMESCALE} -l vlan_clkgen.log $vars->{EXTRA_VLAN_OPT}\n";
    }
    
    if ($vlan_cmds ne "") {
        $vars->{VLAN_COMMANDS} = $vlan_cmds;
        $self->_render_to($vars, 'ixcom/analysis_vlan.sh.tmpl',
            File::Spec->catfile($self->{comdir}, "analysis_vlan.sh"));
    }

    # 3. Process VHDL_LIBS
    my $vhan_cmds = "";
    if (@{$vars->{VHDL_LIBS}}) {
        my $fl_idx = 1;
        foreach my $vhdl_lib (@{$vars->{VHDL_LIBS}}) {
            my $fl = File::Basename::basename($vhdl_lib->{FL});
            my $orig_lib = $vhdl_lib->{LIB} || "flist_${fl_idx}";
            $vhan_cmds .= "vhan -work $orig_lib -f $fl -l vhan_${orig_lib}.log $vars->{EXTRA_VHAN_OPT}\n";
            $fl_idx++;
        }
        $vars->{VHAN_COMMANDS} = $vhan_cmds;
        $self->_render_to($vars, 'ixcom/analysis_vhan.sh.tmpl',
            File::Spec->catfile($self->{comdir}, "analysis_vhan.sh"));
    }

    # 4. Generate impt.qel and comp.qel for xeCompile reuse in HW mode
    if ($vars->{IXCOM_HW_MODE}) {
        $vars->{HAS_IMPT_QEL} = 1;
        $vars->{HAS_COMP_QEL} = 1;
        $self->_render_to($vars, 'ice/impt.qel.tmpl',
            File::Spec->catfile($self->{comdir}, 'impt.qel'));
        $self->_render_to($vars, 'ice/comp.qel.tmpl',
            File::Spec->catfile($self->{comdir}, 'comp.qel'));
    } else {
        $vars->{HAS_IMPT_QEL} = 0;
        $vars->{HAS_COMP_QEL} = 0;
    }

    # 5. Render Single-Step compilation script (ixcom.sh)
    $self->_render_to($vars, 'ixcom/ixcom_build.sh.tmpl',
        File::Spec->catfile($self->{comdir}, 'ixcom.sh'));

    # 6. Render Multi-Step (Staged) compilation scripts
    $self->_render_to($vars, 'ixcom/ixcom_swmodel.sh.tmpl',
        File::Spec->catfile($self->{comdir}, 'ixcom_swmodel.sh'));

    if ($vars->{IXCOM_HW_MODE}) {
        $self->_render_to($vars, 'ixcom/ixcom_hdlice.sh.tmpl',
            File::Spec->catfile($self->{comdir}, 'ixcom_hdlice.sh'));
        $self->_render_to($vars, 'ixcom/ixcom_xecompile.sh.tmpl',
            File::Spec->catfile($self->{comdir}, 'ixcom_xecompile.sh'));
    }

    $self->_render_to($vars, 'ixcom/ixcom_multi.sh.tmpl',
        File::Spec->catfile($self->{comdir}, 'ixcom_multi.sh'));
}

# ============================================================================
# Core: Template Rendering (Supports {{#VAR}}...{{/VAR}} conditional blocks)
# Processing order:
#   1. Conditional block {{#VAR}}...{{/VAR}} — keep content if VAR is non-empty
#   2. Inverse block {{^VAR}}...{{/VAR}} — keep content if VAR is empty
#   3. Simple replacement {{VAR}} -> value
# ============================================================================
sub _render_to {
    my ($self, $vars, $tmpl_rel, $out_path) = @_;
    my $tmpl_path = File::Spec->catfile($self->{tmpl_dir}, $tmpl_rel);

    print_fatal("[Hook] Template not found: $tmpl_path") unless -f $tmpl_path;

    open(my $fh, '<', $tmpl_path) or print_fatal("Cannot open $tmpl_path: $!");
    my $content = do { local $/; <$fh> };
    close($fh);

    # Step 1: Process sections repeatedly until all {{#VAR}}/{{^VAR}} are resolved.
    #   Loop handles nested sections: outer sections get stripped first,
    #   exposing inner sections to the next iteration.
    while ($content =~ /\{\{[#\^]\w+\}\}/) {
        # Positive sections {{#VAR}}...{{/VAR}} — include if VAR is truthy
        $content =~ s/\{\{#(\w+)\}\}(.*?)\{\{\/\1\}\}/
            my ($var, $body) = ($1, $2);
            (exists $vars->{$var} && defined $vars->{$var}
             && $vars->{$var} ne '' && $vars->{$var} ne '0') ? $body : '';
        /sge;
        # Negative sections {{^VAR}}...{{/VAR}} — include if VAR is falsy
        $content =~ s/\{\{\^(\w+)\}\}(.*?)\{\{\/\1\}\}/
            my ($var, $body) = ($1, $2);
            (!exists $vars->{$var} || !defined $vars->{$var}
             || $vars->{$var} eq '' || $vars->{$var} eq '0') ? $body : '';
        /sge;
    }

    # Step 2: Simple variable substitution {{VAR}} → value
    while (my ($k, $v) = each %$vars) {
        $v = '' unless defined $v;
        my $placeholder = "{{$k}}";
        $content =~ s/\Q$placeholder\E/$v/g;
    }

    open(my $out, '>', $out_path) or print_fatal("Cannot write $out_path: $!");
    print $out $content;
    close($out);
}

# ============================================================================
# Below are auxiliary functions
# ============================================================================

sub _require_opt {
    my ($opts, $key) = @_;
    if (exists $opts->{$key} && defined $opts->{$key} && $opts->{$key} ne '') {
        return $opts->{$key};
    }
    print_fatal("[Error] Option '$key' is missing in .kemurc or arguments. It is strictly required.");
}

sub _mk_emu_config {
    my ($self, $opts) = @_;
    my $board = $opts->{board} || '0+1+2+3+4+5+6+7';

    if (exists $opts->{emu_host} && $opts->{emu_host} ne '') {
        my $host = $opts->{emu_host};
        return "emulatorConfiguration -add {host $host} {boards $board}";
    } elsif (exists $opts->{scdet3confg} && $opts->{scdet3confg} ne '') {
        my $scdet3confg = $opts->{scdet3confg};
        my $abs_file = File::Spec->file_name_is_absolute($scdet3confg)
            ? $scdet3confg
            : abs_path(File::Spec->catfile(abs_path('.'), $scdet3confg)) || $scdet3confg;
        return "emulatorConfiguration -add {file $abs_file} {boards $board}";
    }
    return "";
}


sub _mk_dummy_module_stubs {
    my ($self, $opts) = @_;
    return '' unless $opts->{dummy_module};
    my $top_lib = $opts->{top_lib} || 'TB_TOP';
    my $out = '';
    foreach my $inst (split(/,/, $opts->{dummy_module})) {
        $out .= "moduleStub -add {$top_lib $inst}\n";
    }
    return $out;
}


sub _mk_dummy_instance_stubs {
    my ($self, $opts) = @_;
    return '' unless $opts->{dummy_instance};
    my $out = '';
    foreach my $inst (split(/,/, $opts->{dummy_instance})) {
        $out .= "instanceStub -add {$inst}\n";
    }
    return $out;
}

sub _mk_target_compile_scripts {
    my ($self, $config, $opts, $subcmd) = @_;
    my $out = '';
    if ($config->{targets} && @{$config->{targets}}) {
        my $mode = ($subcmd eq 'ice') ? 'ice' : 'ixcom';
        my $root = abs_path('.');
        foreach my $t (@{$config->{targets}}) {
            my $script = File::Spec->catfile($root, 'scripts', $mode, 'compile', $t, "${t}.qel");
            $script = abs_path($script) || $script;
            $out .= "source $script\n" if -e $script;
        }
    }
    
    if ($opts->{target_compile_scripts}) {
        if (ref $opts->{target_compile_scripts} eq 'ARRAY') {
            $out .= join("\n", @{$opts->{target_compile_scripts}}) . "\n";
        } else {
            $out .= $opts->{target_compile_scripts} . "\n";
        }
    }
    
    return $out;
}


1;
