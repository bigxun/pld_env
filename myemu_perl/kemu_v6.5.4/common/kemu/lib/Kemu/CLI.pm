package Kemu::CLI;

use strict;
use warnings;
use utf8;
use Getopt::Long qw(GetOptionsFromArray);
use File::Basename qw(basename);
use File::Path qw(make_path remove_tree);
use File::Spec;
use File::Copy qw(copy);
use Cwd qw(abs_path);

use Kemu::Message qw(
    print_info print_warn print_debug fatal_error msg set_debug
    print_global_help print_build_help print_sim_help
    print_build_ice_help print_build_ixcom_help
    print_sim_ice_help print_sim_ixcom_help print_clean_help print_gen_help
);
use Kemu::Config;
use Kemu::Gen;
use Kemu::Parser;
use Kemu::Hook;
use Kemu::Executor;
use Kemu::Executor::ICE;
use Kemu::Executor::IXCOM;
use Kemu::Filelist::Builder;

our $VERSION = $Kemu::Message::VERSION;

sub new {
    my ($class) = @_;
    return bless {}, $class;
}

sub levenshtein {
    my ($s1, $s2) = @_;
    my @s1 = split //, $s1;
    my @s2 = split //, $s2;
    my @d;
    $d[$_][0] = $_ for (0 .. @s1);
    $d[0][$_] = $_ for (0 .. @s2);
    for my $i (1 .. @s1) {
        for my $j (1 .. @s2) {
            my $cost = ($s1[$i-1] eq $s2[$j-1]) ? 0 : 1;
            my $min = $d[$i-1][$j] + 1;
            $min = $d[$i][$j-1] + 1 if $d[$i][$j-1] + 1 < $min;
            $min = $d[$i-1][$j-1] + $cost if $d[$i-1][$j-1] + $cost < $min;
            $d[$i][$j] = $min;
        }
    }
    return $d[@s1][@s2];
}

sub did_you_mean {
    my ($unknown_opt, $opt_defs) = @_;
    my $best_match = "";
    my $min_dist = 999;

    my @clean_opts;
    for (my $i = 0; $i < @$opt_defs; $i+=2) {
        my $opt_str = $opt_defs->[$i];
        my ($names) = $opt_str =~ /^([a-zA-Z0-9_|\-]+)/;
        next unless $names;
        push @clean_opts, split(/\|/, $names);
    }

    foreach my $valid (@clean_opts) {
        my $dist = levenshtein($unknown_opt, $valid);
        if ($dist < $min_dist) {
            $min_dist = $dist;
            $best_match = $valid;
        }
    }

    my $threshold = length($unknown_opt) > 3 ? 3 : 2;
    if ($min_dist <= $threshold && $best_match) {
        my $prefix = length($best_match) == 1 ? "-" : "--";
        return "💡 Did you mean '$prefix$best_match'?";
    }
    return "";
}

sub safe_get_options {
    my ($args_ref, $context, @opt_defs) = @_;
    my $error_msg = "";

    local $SIG{__WARN__} = sub {
        my $msg = shift;
        if ($msg =~ /Unknown option:\s*(.*)/) {
            my $unknown = $1;
            chomp $unknown;
            my $suggestion = did_you_mean($unknown, \@opt_defs);
            $error_msg .= msg("Unknown parameter '--$unknown'. ", "Unknown parameter '--$unknown'. ");
            $error_msg .= "$suggestion" if $suggestion;
            $error_msg .= "\n";
        } else {
            $error_msg .= $msg;
        }
    };

    my $success = GetOptionsFromArray($args_ref, @opt_defs);
    if (!$success) {
        chomp $error_msg;
        fatal_error($error_msg || msg("Parameter parsing failed, use 'kemu $context --help' for usage.", "Parameter parsing failed, use 'kemu $context --help' for usage."));
    }
}

sub _get_default_opts {
    return (
        comdir   => "build",
        simdir   => "sim",
        cfg      => "",
        act      => "all",
        lang     => "en",
        local    => 1,
        bsub     => 0,
        bsub_queue => "normal",
        bsub_opt => "-Is",
        bsub_resource => "",
        cake1    => 1,
        cake2    => 0,
        keepnet_script => "",
        relocate_script => "",
        define_list => "",
        incdir => "",
        maxspeed => 0,
        verbose  => 0,
        dry_run  => 0,
        xel      => 0,
        incr     => 0,
        vlan_opt => "",
        vhan_opt => "",
        ixcom_opt=> "",
        ixcom_flow => "single",
        ixcom_mode => "hw",
        dut_module => "",
        parallel_hdlice => "",
        xecompile_args => "",
        xecompile_opt => "",
        xrun_opt => "",
        xmvlog_opt => "",
        xedebug_opt => "",
        ixclkgen_timescale => "1ns/10ps",
        ixclkgen_module => "_ixc_clkgen",
        ixclkgen_hierarchy => "tb_dut_top.",
        ixclkgen_qel => "",
        ixclkgen_toml => "",
        ixclkgen_args => "",
        ixcclkgen_path => "/tools/cadence/IXCOM/2508.142/share/etc/ixcom/IXCclkgen.sv",
        clock_script  => "",
        clock_scripts => "",
        clock_freq    => "",
        plus_clock_freq => "",
        dump_mode     => "",
        dump_wave     => "",
        release_extra_files => "",
        release_compress_cmd => "",
        version  => 0,
        debug    => 0,
        help     => 0,
    );
}

sub _normalize_filelist_and_clock_opts {
    my ($opts) = @_;
    if ($opts->{clock_script}) {
        $opts->{clock_scripts} = $opts->{clock_script};
    }
    if ($opts->{plus_clock_freq}) {
        $opts->{"+clock_freq"} = $opts->{plus_clock_freq};
    }
    if (ref($opts->{verilog_filelist}) eq 'ARRAY') {
        $opts->{verilog_filelist} = join(",", @{$opts->{verilog_filelist}});
    }
    if (ref($opts->{vhdl_filelist}) eq 'ARRAY') {
        $opts->{vhdl_filelist} = join(",", @{$opts->{vhdl_filelist}});
    }
}

sub run {
    my ($self, @args) = @_;
    my @ORIG_ARGV = @args;
    my $FULL_CMD = "kemu " . join(" ", map { /\s/ ? "'$_'" : $_ } @ORIG_ARGV);

    my %default_opt = _get_default_opts();
    my %cli_opt;

    Getopt::Long::Configure("bundling_override", "no_ignore_case", "pass_through");
    safe_get_options(\@args, "",
        "version|V"  => \$cli_opt{version},
        "verbose|v!" => \$cli_opt{verbose},
        "debug!"     => \$cli_opt{debug},
        "help|h"     => \$cli_opt{help},
    );

    set_debug($cli_opt{debug});
    if ($cli_opt{version}) {
        print "kemu V$VERSION\n";
        return 0;
    }

    my ($cmd, $subcmd) = ("", "");
    if (@args > 0 && $args[0] !~ /^-/) {
        $cmd = shift @args;
    }
    if ($cmd =~ /^(build|sim)$/ && @args > 0 && $args[0] !~ /^-/) {
        $subcmd = shift @args;
    }

    if (!$cmd || ($cli_opt{help} && !$cmd)) {
        print_global_help();
        return 0;
    }

    if ($cli_opt{help} && $cmd eq 'build' && !$subcmd) {
        print_build_help();
        return 0;
    }
    if ($cli_opt{help} && $cmd eq 'sim' && !$subcmd) {
        print_sim_help();
        return 0;
    }

    Getopt::Long::Configure("bundling_override", "no_ignore_case", "no_pass_through");

    if ($cmd eq 'gen') {
        $cli_opt{gen} = 1;
        $cli_opt{dir_tree}  = 'dir_tree.md';
        $cli_opt{target}    = '.';
        $cli_opt{force}     = 0;
        safe_get_options(\@args, "gen",
            "dir-tree|t=s" => \$cli_opt{dir_tree},
            "target|T=s"   => \$cli_opt{target},
            "dry-run|n"    => \$cli_opt{dry_run},
            "force|f"      => \$cli_opt{force},
            "verbose|v!"   => \$cli_opt{verbose},
            "debug!"       => \$cli_opt{debug},
            "help|h"       => \$cli_opt{help},
        );
        if ($cli_opt{help}) {
            print_gen_help();
            return 0;
        }
        return Kemu::Gen->new->run(\%cli_opt);
    } elsif ($cmd eq 'build' && $subcmd eq 'ice') {
        safe_get_options(\@args, "build ice",
            "comdir=s"   => \$cli_opt{comdir},
            "cfg|c=s"    => \$cli_opt{cfg},
            "act|a|do=s" => \$cli_opt{act},
            "bsub|b"     => \$cli_opt{bsub},
            "bsub-queue|q=s" => \$cli_opt{bsub_queue},
            "bsub-opt|o=s"   => \$cli_opt{bsub_opt},
            "bsub-resource|r=s" => \$cli_opt{bsub_resource},
            "maxspeed"   => \$cli_opt{maxspeed},
            "dry-run"    => \$cli_opt{dry_run},
            "xel!"       => \$cli_opt{xel},
            "mode=s"     => \$cli_opt{mode},
            "top-lib|l=s"  => \$cli_opt{top_lib},
            "top-module|t=s" => \$cli_opt{top_module},
            "emu-host=s"     => \$cli_opt{emu_host},
            "board=s"    => \$cli_opt{board},
            "mem-lib|m=s@" => \$cli_opt{mem_lib},
            "verilog-filelist|f=s@"=> \$cli_opt{verilog_filelist},
            "vhdl-filelist|F=s@"   => \$cli_opt{vhdl_filelist},
            "work=s"     => \$cli_opt{work},
            "vavlog-opt=s@"   => \$cli_opt{vavlog_opt},
            "vavhdl-opt=s@"   => \$cli_opt{vavhdl_opt},
            "vaelab-opt=s@"   => \$cli_opt{vaelab_opt},
            "xecompile-opt=s@"=> \$cli_opt{xecompile_opt},
            "clock-script|clock-scripts=s" => \$cli_opt{clock_script},
            "clock-freq=s@"  => \$cli_opt{clock_freq},
            "plus-clock-freq=s@" => \$cli_opt{plus_clock_freq},
            "cake1"          => \$cli_opt{cake1},
            "cake2"          => \$cli_opt{cake2},
            "verbose|v!" => \$cli_opt{verbose},
            "debug!"     => \$cli_opt{debug},
            "help|h"     => \$cli_opt{help}
        );
        if ($cli_opt{help}) { print_build_ice_help(); return 0; }
        _normalize_filelist_and_clock_opts(\%cli_opt);
    } elsif ($cmd eq 'build' && $subcmd eq 'ixcom') {
        safe_get_options(\@args, "build ixcom",
            "comdir=s"   => \$cli_opt{comdir},
            "cfg|c=s"    => \$cli_opt{cfg},
            "act|a|do=s" => \$cli_opt{act},
            "ixcom-flow=s" => \$cli_opt{ixcom_flow},
            "ixcom-mode=s" => \$cli_opt{ixcom_mode},
            "parallel-hdlice=i" => \$cli_opt{parallel_hdlice},
            "xecompile-args=s"  => \$cli_opt{xecompile_args},
            "xecompile-opt=s@"  => \$cli_opt{xecompile_opt},
            "bsub|b"     => \$cli_opt{bsub},
            "bsub-queue|q=s" => \$cli_opt{bsub_queue},
            "bsub-opt|o=s"   => \$cli_opt{bsub_opt},
            "bsub-resource|r=s" => \$cli_opt{bsub_resource},
            "dry-run"    => \$cli_opt{dry_run},
            "mode=s"     => \$cli_opt{mode},
            "top-lib|l=s"  => \$cli_opt{top_lib},
            "top-module|t=s" => \$cli_opt{top_module},
            "emu-host=s"     => \$cli_opt{emu_host},
            "dut-module|d=s" => \$cli_opt{dut_module},
            "board=s"    => \$cli_opt{board},
            "compile-sw=s"=> \$cli_opt{compile_sw},
            "afile=s"    => \$cli_opt{afile},
            "makelib=s"  => \$cli_opt{makelib},
            "mem-lib|m=s@" => \$cli_opt{mem_lib},
            "verilog-filelist|f=s@"=> \$cli_opt{verilog_filelist},
            "vhdl-filelist|F=s@"   => \$cli_opt{vhdl_filelist},
            "work=s"     => \$cli_opt{work},
            "vlan-opt=s@"     => \$cli_opt{vlan_opt},
            "vhan-opt=s@"     => \$cli_opt{vhan_opt},
            "xrun-opt=s@"     => \$cli_opt{xrun_opt},
            "xmvlog-opt=s@"   => \$cli_opt{xmvlog_opt},
            "ixcom-opt=s@"    => \$cli_opt{ixcom_opt},
            "ixclkgen-timescale=s" => \$cli_opt{ixclkgen_timescale},
            "ixclkgen-module=s"    => \$cli_opt{ixclkgen_module},
            "ixclkgen-hierarchy=s" => \$cli_opt{ixclkgen_hierarchy},
            "ixclkgen-qel=s@"      => \$cli_opt{ixclkgen_qel},
            "ixclkgen-toml=s@"     => \$cli_opt{ixclkgen_toml},
            "ixclkgen-args=s@"     => \$cli_opt{ixclkgen_args},
            "ixcclkgen-path=s"     => \$cli_opt{ixcclkgen_path},
            "clock-script|clock-scripts=s" => \$cli_opt{clock_script},
            "clock-freq=s@"        => \$cli_opt{clock_freq},
            "plus-clock-freq=s@"   => \$cli_opt{plus_clock_freq},
            "libmap-include=s"     => \$cli_opt{libmap_include},
            "verbose|v!" => \$cli_opt{verbose},
            "debug!"     => \$cli_opt{debug},
            "help|h"     => \$cli_opt{help}
        );
        if ($cli_opt{help}) { print_build_ixcom_help(); return 0; }
        _normalize_filelist_and_clock_opts(\%cli_opt);
    } elsif ($cmd eq 'sim' && $subcmd eq 'ice') {
        $cli_opt{sim} = 1;
        safe_get_options(\@args, "sim ice",
            "simdir|s=s" => \$cli_opt{simdir},
            "cfg|c=s"    => \$cli_opt{cfg},
            "bsub|b"     => \$cli_opt{bsub},
            "bsub-queue|q=s" => \$cli_opt{bsub_queue},
            "bsub-opt|o=s"   => \$cli_opt{bsub_opt},
            "bsub-resource|r=s" => \$cli_opt{bsub_resource},
            "dry-run"    => \$cli_opt{dry_run},
            "emu-host=s" => \$cli_opt{emu_host},
            "run-tcl|rt=s"  => \$cli_opt{run_tcl},
            "run-gui|g!"   => \$cli_opt{run_gui},
            "run-dbpath|d=s" => \$cli_opt{run_dbpath},
            "run-session=s"=> \$cli_opt{run_session},
            "run-wait!"  => \$cli_opt{run_wait},
            "relocate-script=s" => \$cli_opt{relocate_script},
            "run-pm|p=s"   => \$cli_opt{run_pm},
            "dump-mode=s"  => \$cli_opt{dump_mode},
            "dump-wave=s"  => \$cli_opt{dump_wave},
            "xedebug-opt=s@"  => \$cli_opt{xedebug_opt},
            "verbose|v!" => \$cli_opt{verbose},
            "debug!"     => \$cli_opt{debug},
            "help|h"     => \$cli_opt{help}
        );
        $cli_opt{simdir} = $cli_opt{run_session} if $cli_opt{run_session};
        if ($cli_opt{help}) { print_sim_ice_help(); return 0; }
    } elsif ($cmd eq 'sim' && $subcmd eq 'ixcom') {
        $cli_opt{sim} = 1;
        safe_get_options(\@args, "sim ixcom",
            "simdir|s=s" => \$cli_opt{simdir},
            "cfg|c=s"    => \$cli_opt{cfg},
            "bsub|b"     => \$cli_opt{bsub},
            "bsub-queue|q=s" => \$cli_opt{bsub_queue},
            "bsub-opt|o=s"   => \$cli_opt{bsub_opt},
            "bsub-resource|r=s" => \$cli_opt{bsub_resource},
            "dry-run"    => \$cli_opt{dry_run},
            "emu-host=s" => \$cli_opt{emu_host},
            "ixcom-mode|m=s"  => \$cli_opt{ixcom_mode},
            "run-tcl|rt=s"  => \$cli_opt{run_tcl},
            "run-gui|g!"   => \$cli_opt{run_gui},
            "run-dbpath|d=s" => \$cli_opt{run_dbpath},
            "run-session=s"=> \$cli_opt{run_session},
            "run-wait!"  => \$cli_opt{run_wait},
            "relocate-script=s" => \$cli_opt{relocate_script},
            "run-pm|p=s"   => \$cli_opt{run_pm},
            "dump-mode=s"  => \$cli_opt{dump_mode},
            "dump-wave=s"  => \$cli_opt{dump_wave},
            "xrun-opt=s@"     => \$cli_opt{xrun_opt},
            "xmvlog-opt=s@"   => \$cli_opt{xmvlog_opt},
            "xedebug-opt=s@"  => \$cli_opt{xedebug_opt},
            "verbose|v!" => \$cli_opt{verbose},
            "debug!"     => \$cli_opt{debug},
            "help|h"     => \$cli_opt{help}
        );
        $cli_opt{simdir} = $cli_opt{run_session} if $cli_opt{run_session};
        if ($cli_opt{help}) { print_sim_ixcom_help(); return 0; }
    } elsif ($cmd eq 'clean') {
        $cli_opt{clean} = 1;
        safe_get_options(\@args, "clean",
            "all|a!"     => \$cli_opt{all},
            "cfg|c=s"    => \$cli_opt{cfg},
            "comdir=s"   => \$cli_opt{comdir},
            "simdir=s"   => \$cli_opt{simdir},
            "dry-run"    => \$cli_opt{dry_run},
            "debug!"     => \$cli_opt{debug},
            "help|h"     => \$cli_opt{help}
        );
        if ($cli_opt{help}) { print_clean_help(); return 0; }
    } else {
        fatal_error(msg("Unknown command '$cmd $subcmd'.\nUse 'kemu --help' for valid commands.", "Unknown command '$cmd $subcmd'.\nUse 'kemu --help' for valid commands."));
    }

    if ($cmd ne 'clean' && !$cli_opt{cfg}) {
        fatal_error(msg("The --cfg|-c parameter must be provided to specify the database configuration.", "The --cfg|-c parameter must be provided to specify the database configuration."));
    }

    # Load configuration
    my $cfg_obj = Kemu::Config->new(
        rc_file => '.kemurc',
        debug   => $cli_opt{debug},
        verbose => $cli_opt{verbose},
    )->load();

    my $merged_opt = $cfg_obj->merge_for(
        cfg          => $cli_opt{cfg},
        cmd          => $cmd,
        cli_opts     => \%cli_opt,
        default_opts => \%default_opt,
    );
    my %opt = %$merged_opt;

    my $current_comdir = $opt{comdir} // $default_opt{comdir};
    my $current_simdir = $opt{simdir} // $default_opt{simdir};

    if ($cmd eq 'clean' && !$opt{all} && !$opt{cfg} && $current_comdir eq 'build' && $current_simdir eq 'sim') {
        fatal_error(msg("The --cfg|-c must be provided to specify the cleanup target, or use --all|-a to clean everything.", "The --cfg|-c must be provided to specify the cleanup target, or use --all|-a to clean everything."));
    }

    if ($opt{cfg}) {
        if ($current_comdir eq 'build') {
            $opt{comdir} = $opt{cfg};
        } else {
            my $base_comdir = basename($current_comdir);
            if ($base_comdir ne $opt{cfg} && $current_comdir ne $opt{cfg}) {
                $opt{comdir} = File::Spec->catfile($current_comdir, $opt{cfg});
            }
        }

        if ($cmd eq 'build') {
            if ($opt{dry_run}) {
                $opt{comdir} = $opt{comdir} . ".dry.run";
            }

            if (($opt{mode} || "") eq 'full') {
                if (-d $opt{comdir}) {
                    print_info("[Info] Mode is 'full', removing existing build directory: $opt{comdir}");
                    system("find '$opt{comdir}' -mindepth 1 -maxdepth 1 -print0 | xargs -0 -r -n 1 -P 16 rm -rf");
                    remove_tree($opt{comdir});
                }
            }

            make_path($opt{comdir}) unless -d $opt{comdir};
            if ($opt{compute_farm}) {
                my $cf_src = Kemu::Config::expand_env_vars($opt{compute_farm});
                if (-e $cf_src) {
                    copy($cf_src, File::Spec->catfile($opt{comdir}, "computeFarm.json")) or print_warn("Failed to copy computeFarm.json from $cf_src: $!");
                } else {
                    print_warn("compute_farm file not found: $cf_src");
                }
            }
        }

        if ($current_simdir eq 'sim') {
            $opt{simdir} = File::Spec->catfile('sim', $opt{cfg});
        } else {
            my $base_simdir = basename($current_simdir);
            if ($base_simdir ne $opt{cfg} && $current_simdir ne $opt{cfg}) {
                $opt{simdir} = File::Spec->catfile($current_simdir, $opt{cfg});
            }
        }
    }

    # Inject env_map
    if ($opt{env_map}) {
        foreach my $pair (split(/,/, $opt{env_map})) {
            if ($pair =~ /^\s*([^=]+?)\s*=\s*(.*)$/) {
                my $k = $1;
                my $v = $2;
                $v =~ s/\s+$//;
                $ENV{$k} = $v;
                print_info("Exported ENV: $k = $v") if $opt{verbose};
            } elsif ($pair =~ /^\s*([^=]+?)\s*$/) {
                my $k = $1;
                $ENV{$k} = "1";
                print_info("Exported ENV (flag): $k = 1") if $opt{verbose};
            }
        }
    }

    my $db_config;
    if ($cmd ne 'clean') {
        print_info("[Main] kemu V$VERSION starting...") if $opt{verbose};
        my $parser = Kemu::Parser->new();
        $db_config = $parser->parse($opt{cfg}, \%opt);

        # Extract compilation categories from merged %opt
        foreach my $k (keys %opt) {
            if ($k =~ /^(common_lib|subsys|top)(_vhdl)?\.(.+)$/) {
                my $cat = $1 . ($2 || "");
                $db_config->{$cat} //= {};
                $db_config->{$cat}->{$3} = $opt{$k};
            } elsif ($k =~ /^(common_lib|subsys|top)(_vhdl)?$/) {
                my $cat = $1 . ($2 || "");
                $db_config->{$cat} = $opt{$k};
            }
        }
    }

    if ($cmd eq 'build') {
        my $skip_filelist = 0;
        my $act_str = $opt{act} || "all";
        my %actions;
        if ($act_str =~ /^(all|comp_all)$/i) {
            %actions = (syn => 1, impt => 1, comp => 1);
        } else {
            %actions = map { lc($_) => 1 } split(/,/, $act_str);
        }

        if ($actions{syn} || $actions{lint} || $actions{elab}) {
            my $builder = Kemu::Filelist::Builder->new(
                opt    => \%opt,
                comdir => $opt{comdir},
                subcmd => $subcmd,
                cmd    => $cmd,
                target => $opt{target} || '.',
            );
            $builder->build_all_libraries($db_config);
        } else {
            if ($actions{impt}) {
                my @vg_files = glob("$opt{comdir}/*.vg");
                my $has_extra = 0;
                if ($opt{extra_netlists}) {
                    foreach my $nl (split(/\s*,\s*/, $opt{extra_netlists})) {
                        if (-e $nl) {
                            $has_extra = 1;
                        } else {
                            print_warn("Extra netlist not found: $nl");
                        }
                    }
                }
                if (@vg_files || $has_extra) {
                    $skip_filelist = 1;
                } else {
                    fatal_error(msg("No .vg file found in the specified directory, and no valid extra_netlists found. Synthesis must be performed before executing impt.", "No .vg file found in the specified directory, and no valid extra_netlists found. Synthesis must be performed before executing impt."));
                }
            } elsif ($actions{comp}) {
                $skip_filelist = 1;
                my $top_lib = $opt{top_lib};
                if ($top_lib) {
                    my $top_lib_dir = File::Spec->catdir($opt{comdir}, $top_lib);
                    if (!-d $top_lib_dir) {
                        print_warn(msg("Target top library ($top_lib_dir) not found. comp might fail if the database hasn't been imported.", "Target top library ($top_lib_dir) not found. comp might fail if the database hasn't been imported."));
                    }
                } else {
                    fatal_error("[Error] Option 'top_lib' is missing in .kemurc or arguments. It is strictly required for comp.");
                }
            }
        }

        if (!$skip_filelist) {
            foreach my $list_type (qw(verilog_filelist vhdl_filelist)) {
                if ($opt{$list_type}) {
                    foreach my $f (split(/,/, $opt{$list_type})) {
                        if (!-e $f) {
                            fatal_error(msg("The specified filelist does not exist: $f", "The specified filelist does not exist: $f"));
                        }
                    }
                }
            }
        }
    }

    my $hook = Kemu::Hook->new($opt{comdir});
    if ($cmd eq 'build') {
        $hook->process($db_config, \%opt, $subcmd);
    } elsif ($cmd eq 'sim') {
        $hook->process_runtime($db_config, \%opt, $subcmd);
    }

    my $executor = ($cmd eq 'clean')
        ? Kemu::Executor->new($opt{dry_run})
        : (($subcmd eq 'ice') ? Kemu::Executor::ICE->new($opt{dry_run}) : Kemu::Executor::IXCOM->new($opt{dry_run}));

    $opt{full_cmd} = $FULL_CMD;
    $executor->execute($db_config, \%opt);

    print_info("[Main] Pipeline finished.") if $opt{verbose};
    return 0;
}

1;
