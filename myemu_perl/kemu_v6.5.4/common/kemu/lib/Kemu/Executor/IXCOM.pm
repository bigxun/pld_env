package Kemu::Executor::IXCOM;

use strict;
use warnings;
use File::Spec;
use Cwd qw(abs_path);
use Kemu::Message qw(print_info print_warn print_error print_fatal);
use parent 'Kemu::Executor';

sub _run_standard_flow {
    my ($self, $config, $opts) = @_;
    
    $self->_execute_gen_clk($opts);
    
    my $act_str = $opts->{act} || "all";
    my %actions;
    if ($act_str =~ /^(all|comp_all)$/i) {
        %actions = (
            analyze => 1, vlan => 1, vhan => 1,
            swmodel => 1, hdlice => 1, xecompile => 1, comp => 1
        );
    } else {
        foreach my $a (split(/,/, $act_str)) {
            $a = lc($a);
            $a =~ s/^\s+|\s+$//g;
            $actions{$a} = 1;
            $actions{analyze} = 1 if $a eq 'analysis';
            $actions{comp} = 1 if $a =~ /^(compile|ixcom)$/;
            $actions{xecompile} = 1 if $a eq 'xe';
        }
    }

    # 1. Analysis stage (vhan & vlan into default work library)
    if ($actions{analyze} || $actions{vlan} || $actions{vhan}) {
        my $vhan_script = File::Spec->catfile($opts->{comdir}, "analysis_vhan.sh");
        if (-e $vhan_script && ($actions{analyze} || $actions{vhan})) {
            print_info("[IXCOM] Dispatching VHDL analysis job (vhan)...");
            my $success = $self->_dispatch("csh " . abs_path($vhan_script), "analyze_vhan", $opts);
            return 0 unless $success;
        }
        
        my $vlan_script = File::Spec->catfile($opts->{comdir}, "analysis_vlan.sh");
        if (-e $vlan_script && ($actions{analyze} || $actions{vlan})) {
            print_info("[IXCOM] Dispatching Verilog analysis job (vlan)...");
            my $success = $self->_dispatch("csh " . abs_path($vlan_script), "analyze_vlan", $opts);
            return 0 unless $success;
        }
    }

    # If only analysis was requested, stop here
    return 1 if ($actions{analyze} || $actions{vlan} || $actions{vhan}) &&
                !$actions{swmodel} && !$actions{hdlice} && !$actions{xecompile} && !$actions{comp};

    # 2. Compilation stage
    my $flow = lc($opts->{ixcom_flow} || 'single');
    $flow = 'multi' if $opts->{staged};

    my $is_hw = (lc($opts->{ixcom_mode} || 'hw') ne 'sw');

    if ($flow eq 'multi' || $flow eq 'staged') {
        print_info("[Executor] Dispatching Stage: IXCOM Multi-Step Compilation");

        # Step 1: swmodel
        if ($actions{swmodel} || $actions{comp}) {
            my $sw_script = File::Spec->catfile($opts->{comdir}, "ixcom_swmodel.sh");
            if (-e $sw_script) {
                print_info("[IXCOM] Dispatching Stage 1: swmodel (elaboration & Xcelium snapshot)...");
                my $success = $self->_dispatch("csh " . abs_path($sw_script), "ixcom_swmodel", $opts);
                return 0 unless $success;
            }
        }

        # Step 2 & 3: Hardware stages (HW mode only)
        if ($is_hw) {
            # Step 2: hdlice
            if ($actions{hdlice} || $actions{comp}) {
                my $hdlice_script = File::Spec->catfile($opts->{comdir}, "ixcom_hdlice.sh");
                if (-e $hdlice_script) {
                    print_info("[IXCOM] Dispatching Stage 2: hdlice (HDL-ICE synthesis)...");
                    my $success = $self->_dispatch("csh " . abs_path($hdlice_script), "ixcom_hdlice", $opts);
                    return 0 unless $success;
                }
            }

            # Step 3: xecompile (reusing impt.qel & comp.qel)
            if ($actions{xecompile} || $actions{comp}) {
                my $xe_script = File::Spec->catfile($opts->{comdir}, "ixcom_xecompile.sh");
                if (-e $xe_script) {
                    print_info("[IXCOM] Dispatching Stage 3: xeCompile (Palladium hardware backend)...");
                    my $success = $self->_dispatch("csh " . abs_path($xe_script), "ixcom_xecompile", $opts);
                    return 0 unless $success;
                }
            }
        }
    } else {
        # Single-step flow
        if ($actions{comp}) {
            my $ixcom_script = File::Spec->catfile($opts->{comdir}, "ixcom.sh");
            if (-e $ixcom_script) {
                print_info("[Executor] Dispatching Stage: IXCOM Single-Step Compilation");
                my $success = $self->_dispatch("csh " . abs_path($ixcom_script), "ixcom_comp", $opts);
                return 0 unless $success;
            }
        }
    }

    return 1;
}

sub _run_simulation {
    my ($self, $opts) = @_;
    print_fatal("[KEMU] IXCOM Simulation flow is currently stripped down for refactoring. Not implemented yet.");
}

1;
