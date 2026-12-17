package Kemu::Executor;

# ====================================================================================
# Module Name: Kemu::Executor (Base Class)
# Description: Abstract backend base class for task scheduling. Provides common methods like environment cleanup, system calls, logging, etc.
# ====================================================================================

use strict;
use warnings;
use Kemu::Message;
use File::Spec;
use File::Path qw(remove_tree make_path);
use Cwd qw(abs_path);
use POSIX qw(strftime);

sub new {
    my ($class, $dry_run) = @_;
    return bless { 
        dry_run => $dry_run || 0, 
        cmd_log => "commands.log" 
    }, $class;
}

sub execute {
    my ($self, $config, $opts) = @_;
    
    if ($opts->{clean}) { $self->_do_clean($opts); return; }

    my $log_dir = $opts->{sim} ? ($opts->{simdir} || "sim") : ($opts->{comdir} || "build");
    $self->{log_path} = File::Spec->catfile($log_dir, $self->{cmd_log});
    
    if (my $cmd = $opts->{full_cmd}) {
        my $time = strftime "%Y-%m-%d %H:%M:%S", localtime;
        open(my $fh, ">>", $self->{log_path});
        print $fh "[$time] ==================================================\n";
        print $fh "[$time] START: $cmd\n";
        print $fh "[$time] ==================================================\n";
        close($fh);
    }

    if ($opts->{sim}) {
        $self->_run_simulation($opts);
    } else {
        if ($opts->{maxspeed}) {
            $self->_run_maxspeed_flow($config, $opts);
        } else {
            $self->_run_standard_flow($config, $opts);
        }
    }
}

sub _run_maxspeed_flow {
    my ($self, $config, $opts) = @_;
    my $iterations = 3;
    print_info("[Executor] Performance Iteration Mode enabled.");

    for (my $round = 1; $round <= $iterations; $round++) {
        my $round_dir = File::Spec->catdir($opts->{comdir}, "run_$round");
        make_path($round_dir);
        
        my %round_opts = %$opts;
        $round_opts{comdir} = $round_dir;
        
        print_info("[Executor] Round $round in $round_dir starting...");
        $self->_run_standard_flow($config, \%round_opts);
    }
}

# Left for subclasses to implement
sub _run_standard_flow { die "Must be implemented in subclass"; }
sub _run_simulation { die "Must be implemented in subclass"; }

sub _dispatch {
    my ($self, $cmd, $job_name, $opts) = @_;
    
    my $final_cmd = $self->_build_bsub_command($cmd, $job_name, $opts);
    
    $self->_log_command($final_cmd);
    
    if ($opts->{debug}) {
        $self->_print_debug_info($cmd, $final_cmd, $job_name, $opts);
    }
    
    print_info("[Executor] Dispatching: $final_cmd");
    
    unless ($self->{dry_run} || ($opts && $opts->{dry_run})) {
        return $self->_execute_command($final_cmd, $job_name, $opts);
    }
    return 1;
}

sub _build_bsub_command {
    my ($self, $cmd, $job_name, $opts) = @_;
    my $final_cmd = $cmd;
    
    if ($opts->{bsub}) {
        my $queue = $opts->{bsub_queue} || "normal";
        my $bopt  = $opts->{bsub_opt}   || "-Is";
        
        # Force append -Is or -K to ensure synchronous blocking execution, unless specified by user
        if ($bopt !~ /-[IK]/) {
            $bopt = "-Is $bopt";
        }
        
        my $res   = $opts->{bsub_resource};
        $final_cmd = "bsub $bopt -q $queue";
        $final_cmd .= " -R \"$res\"" if $res;
        $final_cmd .= " -J kemu_$job_name $cmd";
    }
    return $final_cmd;
}

sub _print_debug_info {
    my ($self, $cmd, $final_cmd, $job_name, $opts) = @_;
    print_info("-" x 60);
    print_debug("[DEBUG] Stage: $job_name");
    print_debug("[DEBUG] Executing Command: $final_cmd");
    
    my $exec_dir = ($opts->{sim}) ? ($opts->{simdir} || "sim") : ($opts->{comdir} || "build");
    
    my @files = ($cmd =~ /([^\s"']+\.(?:sh|qel|tcl))/g);
    foreach my $file (@files) {
        my $target_file = $file;
        $target_file = File::Spec->catfile($exec_dir, $file) unless -f $file || File::Spec->file_name_is_absolute($file);
        
        if (-f $target_file) {
            print_debug("[DEBUG] Script Content ($target_file):");
            if (open(my $fh, "<", $target_file)) {
                print <$fh>;
                close($fh);
            } else {
                print_warn("[DEBUG] Cannot open $target_file: $!");
            }
        }
    }
    print_info("-" x 60);
}

sub _execute_command {
    my ($self, $final_cmd, $job_name, $opts) = @_;
    my $exec_dir = ($opts->{sim}) ? ($opts->{simdir} || "sim") : ($opts->{comdir} || "build");
    my $pwd = Cwd::cwd();
    chdir($exec_dir) or print_error("[Error] Cannot chdir to $exec_dir: $!");
    
    if ($opts->{sim}) {
        # Interactive execution for simulation (keeps stdin, stays in foreground process group)
        my $exit_code = system("bash", "-c", 'eval "$1"', "--", $final_cmd);
        $exit_code >>= 8;
        chdir($pwd) or print_error("[Error] Cannot chdir back to $pwd: $!");
        if ($exit_code != 0) {
            print_error("[Error] Stage $job_name failed with exit code $exit_code. Aborting pipeline.");
            return 0;
        }
        return 1;
    }
    
    # Non-interactive execution (build)
    # Use open("-|") to fork and capture output.
    # We call setpgrp in the child to create a dedicated process group that we can reliably kill.
    my $pid = open(my $fh, "-|");
    if (!defined $pid) {
        print_error("[Error] Failed to execute $final_cmd: $!");
        chdir($pwd);
        return 0;
    }
    
    if ($pid == 0) {
        setpgrp(0, 0);
        exec("bash", "-c", 'eval "$1" 2>&1', "--", $final_cmd);
        exit(1);
    }
    
    my $error_detected = 0;
    while (my $line = <$fh>) {
        print $line;
        if ($line =~ /ERROR[:：\!]/i || $line =~ /^\s*\*?[EF],/) {
            $error_detected = 1;
            # Removed immediate kill to allow the EDA tool to finish printing context
        }
    }
    close($fh);
    
    my $exit_code = $? >> 8;
    
    # If we actively aborted, ensure we return failure even if exit_code is 0 (unlikely)
    if ($error_detected) {
        $exit_code = 1 if $exit_code == 0;
    }
    
    chdir($pwd) or print_error("[Error] Cannot chdir back to $pwd: $!");
    
    if ($exit_code != 0) {
        print_error("[Error] Stage $job_name failed with exit code $exit_code. Aborting pipeline.");
        return 0;
    }
    return 1;
}

sub _execute_gen_clk {
    my ($self, $opts) = @_;
    my $script = File::Spec->catfile($opts->{comdir}, "gen_clk.sh");
    if (-e $script) {
        print_info("[Executor] Dispatching Stage: CLKGEN (Clock Generation)");
        return $self->_dispatch("csh " . abs_path($script), "gen_clk", $opts);
    }
    return 1;
}

sub _do_clean {
    my ($self, $opts) = @_;
    $self->_clean_target_dirs($opts);
    $self->_clean_garbage_files();
}

sub _clean_target_dirs {
    my ($self, $opts) = @_;
    my @dirs_to_clean = ($opts->{comdir}, $opts->{simdir});

    my %seen_dir;
    my $work_lib = $opts->{work} || "work";
    foreach my $dir (@dirs_to_clean) {
        next if $seen_dir{$dir}++;
        
        my $actual_dir = $dir;
        if (-l $dir) {
            $actual_dir = Cwd::abs_path($dir);
            print_info("[Clean] Removing symlink: $dir");
            unlink $dir unless $self->{dry_run};
        }
        
        if ($actual_dir && -d $actual_dir) {
            if (!$self->{dry_run}) {
                # Attempt to parallel-remove work directory to speed up cleanup
                my $work_dir = File::Spec->catdir($actual_dir, $work_lib);
                if (-d $work_dir) {
                    print_info("[Clean] Parallel removing $work_dir contents...");
                    system("find '$work_dir' -mindepth 1 -maxdepth 1 -print0 | xargs -0 -r -n 1 -P 16 rm -rf");
                }
            }
            print_info("[Clean] Removing directory: $actual_dir");
            remove_tree($actual_dir) unless $self->{dry_run};
        }
    }
}

sub _clean_garbage_files {
    my ($self) = @_;
    my @garbage_patterns = qw(
        xcelium.d INCA_libs .simvision
        *.log *.history *.key *.err
        novas.rc novas.conf VerdiLog
        *.fsdb *.shm *.trn
        commands.log
    );
    
    my %seen;
    foreach my $pattern (@garbage_patterns) {
        my @files = glob($pattern);
        foreach my $file (@files) {
            next if $seen{$file}++;
            if (-d $file) {
                print_info("[Clean] Removing directory: $file");
                remove_tree($file) unless $self->{dry_run};
            } else {
                print_info("[Clean] Removing file: $file");
                unlink($file) or print_warn("Could not remove file $file: $!") unless $self->{dry_run};
            }
        }
    }
}

sub _log_command {
    my ($self, $cmd) = @_;
    my $time = strftime "%Y-%m-%d %H:%M:%S", localtime;
    open(my $fh, ">>", $self->{log_path}); print $fh "[$time] $cmd\n"; close($fh);
}

1;
