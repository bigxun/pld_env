package Kemu::Message;
use strict;
use warnings;
use Exporter 'import';
our @EXPORT = qw(fatal_error msg set_lang print_global_help print_build_help print_sim_help print_build_ice_help print_build_ixcom_help print_sim_ice_help print_sim_ixcom_help print_clean_help print_gen_help print_info print_warn print_error print_fatal print_debug set_debug);

my $LANG = 'en';
my $DEBUG = 0;

sub set_lang { $LANG = shift || 'en'; }
sub set_debug { $DEBUG = shift || 0; }

sub fatal_error {
    my ($msg) = @_;
    print_fatal($msg);
}

sub print_info {
    my ($msg) = @_;
    if ($msg =~ /^\[/) {
        print STDOUT "$msg\n";
    } else {
        print STDOUT "[INFO] $msg\n";
    }
}

sub print_warn {
    my ($msg) = @_;
    if ($msg =~ /^\[/) {
        print STDERR "\033[33m$msg\033[0m\n";
    } else {
        print STDERR "\033[33m[Warning] $msg\033[0m\n";
    }
}

sub print_error {
    my ($msg) = @_;
    if ($msg =~ /^\[/) {
        print STDERR "\033[31m$msg\033[0m\n";
    } else {
        print STDERR "\033[31m[Error] $msg\033[0m\n";
    }
}

sub print_fatal {
    my ($msg) = @_;
    if ($msg =~ /^\[/) {
        print STDERR "\033[31m$msg\033[0m\n";
    } else {
        print STDERR "\033[31m[FATAL] $msg\033[0m\n";
    }
    exit 1;
}

sub print_debug {
    my ($msg) = @_;
    if ($msg =~ /^\[/) {
        print STDOUT "\033[36m$msg\033[0m\n" if $DEBUG;
    } else {
        print STDOUT "\033[36m[Debug] $msg\033[0m\n" if $DEBUG;
    }
}

our $VERSION = "6.5.4";

sub msg {
    my ($en, $zh) = @_;
    return $LANG eq 'zh' ? $zh : $en;
}

sub print_global_help {
    if ($LANG eq 'zh') {
        print <<EOF;
kemu V$VERSION - Palladium 自动化编排工具

Usage: kemu <command> [subcommand] [options]

Available commands:
  build ice  执行 ICE 模式下的综合与硬件编译
  build ixcom   执行 IXCOM 模式下的综合与硬件编译
  sim ice    执行 ICE 模式下的仿真运行与调试
  sim ixcom     执行 IXCOM 模式下的仿真运行与调试
  clean      清理编译和仿真中间目录
  gen        根据当前目录的 dir_tree.md 生成工程目录树

Global options:
  --verbose|-v      输出底层拼装的详细日志
  --debug           调试模式：打印底层脚本和详细执行步骤
  --version|-V      显示工具版本号
  --help|-h         显示本帮助信息

Examples:
  kemu build ice -c full_pcie -f flist.f
  kemu build ixcom  -c full_pcie -f flist.f
  kemu sim ice   -c full_pcie -g
  kemu clean     -c full_pcie
  kemu gen                         # 一键生成工程树

Use 'kemu <command> <subcommand> --help' for specific command help.
EOF
    } else {
        print <<EOF;
kemu V$VERSION - Palladium Emulation Orchestrator

Usage: kemu <command> [subcommand] [options]

Available commands:
  build ice  Execute synthesis and hardware build for ICE mode
  build ixcom   Execute synthesis and hardware build for IXCOM mode
  sim ice    Execute simulation and debug for ICE mode
  sim ixcom     Execute simulation and debug for IXCOM mode
  clean      Clean build and simulation artifacts
  gen        Generate project directory tree from dir_tree.md

Global options:
  --verbose|-v      Print detailed orchestration logs
  --debug           Debug mode: print underlying scripts and detailed execution steps
  --version|-V      Show tool version
  --help|-h         Show this help message

Examples:
  kemu build ice -c full_pcie -f flist.f
  kemu build ixcom  -c full_pcie -f flist.f
  kemu sim ice   -c full_pcie -g
  kemu clean     -c full_pcie
  kemu gen                         # One-click generate project tree

Use 'kemu <command> <subcommand> --help' for more specific help.
EOF
    }
}

sub print_build_help {
    if ($LANG eq 'zh') {
        print <<EOF;
Usage: kemu build <ice|ixcom> --cfg|-c <config_string> [options]

Available subcommands:
  ice    ICE mode — Synthesis and hardware compilation
  ixcom  IXCOM mode — Synthesis and hardware compilation

Use 'kemu build <ice|ixcom> --help' for subcommand specific options.
EOF
    } else {
        print <<EOF;
Usage: kemu build <ice|ixcom> --cfg|-c <config> [options]

Available subcommands:
  ice    ICE mode — synthesis and hardware compilation
  ixcom  IXCOM mode — synthesis and hardware compilation

Use 'kemu build <ice|ixcom> --help' for subcommand-specific options.
EOF
    }
}

sub print_sim_help {
    if ($LANG eq 'zh') {
        print <<EOF;
Usage: kemu sim <ice|ixcom> --cfg|-c <config_string> [options]

Available subcommands:
  ice    ICE mode — Simulation run and debugging
  ixcom  IXCOM mode — Simulation run and debugging

Use 'kemu sim <ice|ixcom> --help' for subcommand specific options.
EOF
    } else {
        print <<EOF;
Usage: kemu sim <ice|ixcom> --cfg|-c <config> [options]

Available subcommands:
  ice    ICE mode — simulation and debug
  ixcom  IXCOM mode — simulation and debug

Use 'kemu sim <ice|ixcom> --help' for subcommand-specific options.
EOF
    }
}

sub print_build_ice_help {
    if ($LANG eq 'zh') {
        print <<EOF;
Usage: kemu build ice --cfg|-c <config_string> [options]

ICE build options:
  --cfg|-c <str>    Core semantic string (e.g., full_pcieep_uBaud_921600)
  --act|-a <action> Execution action [lint|elab|syn|impt|comp|all] (default: all)
                     lint  - RTL analysis only (vavlog/vavhdl)
                     elab  - Elaboration & synthesis only (vaelab)
                     syn   - Full synthesis: lint + elab
                     impt  - Netlist import (xeImportDesign)
                     comp  - Compilation (xeCompile)
                     all   - Complete flow: syn + impt + comp
  --bsub|-b         Submit job via LSF scheduler
  --bsub-queue|q <q>  Specify LSF queue (default: normal)
  --bsub-opt|o <opt>  Extra bsub options (default: -Is)
  --bsub-resource|r <r> bsub -R resource limits (default empty)
  --comdir <dir>    Compilation directory (default: same as --cfg)
  --xel / --no-xel  Toggle XEL integrated flow or discrete tool flow
  --incr            Use incremental compilation mode
  --top-lib|l <lib>   Target library for netlist import (default: SOC_TOP)
  --top-module|t <mod>Top module name during set design (default: top)
  --board <board>   Board resources (default: 0+1+2+3+4+5+6+7)
  --verilog-filelist|f <f> Verilog filelist (Overrides dut_pz2.f by default, use +<f> to append)
  --vhdl-filelist|F <f>    VHDL filelist (Overrides dut_pz2.f by default, use +<f> to append)
  --work <lib>      Synthesis work library name (default: work)
  --vavlog-opt <s>  Extra options for vavlog
  --vavhdl-opt <s>  Extra options for vavhdl
  --vaelab-opt <s>  Extra options for vaelab
  --xecompile-opt <s> Extra options for xeCompile

  --cake1           Use CAKE 1 clock mode (CAKE 2 is default)
  --dry-run         Generate scripts only, do not dispatch
  --verbose|-v      Verbose output
  --debug           Debug mode
  --help|-h         Show help message

说明: define_list, dummy_module, delete_list, regex_delete_list, empty_map,
      replace_map, regex_map, wipe_module 仅限在 .kemurc 中配置。

Examples:
  kemu build ice -c full_pcie -f rtl.f --board 1
  kemu build ice -c full_eth -a syn,comp --no-xel
  kemu build ice -c full_pcie -a lint --dry-run   # 仅 lint
  kemu build ice -c full_pcie -a elab             # 仅 elab
EOF
    } else {
        print <<EOF;
Usage: kemu build ice --cfg|-c <config> [options]

ICE Build Options:
  --cfg|-c <str>    Semantic configuration string (e.g. full_pcieep_uBaud_921600)
  --act|-a <action> Action to execute [lint|elab|syn|impt|comp|all] (default: all)
                     lint  - RTL analysis only (vavlog/vavhdl)
                     elab  - Elaboration & synthesis only (vaelab)
                     syn   - Full synthesis: lint + elab
                     impt  - Netlist import (xeImportDesign)
                     comp  - Compilation (xeCompile)
                     all   - Complete flow: syn + impt + comp
  --bsub|-b         Submit via LSF scheduler
  --bsub-queue|q <q>  LSF queue name (default: normal)
  --bsub-opt|o <opt>  Extra bsub options (default: -Is)
  --bsub-resource|r <r> bsub -R resource string (default: none)
  --comdir <dir>    Build output directory (default: same as --cfg)
  --xel / --no-xel  Toggle XEL integrated or discrete tool flow
  --incr            Use incremental import mode
  --top-lib|l <lib>   Target library for netlist import (default: SOC_TOP)
  --top-module|t <mod> Top-level module name (default: top)
  --board <board>   Board resources (default: 0+1+2+3+4+5+6+7)
  --verilog-filelist|f <f> Verilog filelist (Overrides dut_pz2.f by default, use +<f> to append)
  --vhdl-filelist|F <f>    VHDL filelist (Overrides dut_pz2.f by default, use +<f> to append)
  --work <lib>      Work library name (default: work)
  --vavlog-opt <s>  Extra options for vavlog command
  --vavhdl-opt <s>  Extra options for vavhdl command
  --vaelab-opt <s>  Extra options for vaelab command
  --xecompile-opt <s> Extra options for xeCompile command

  --cake1           Use CAKE 1 clocking mode (Default is CAKE 2)
  --dry-run         Generate scripts only, do not dispatch
  --verbose|-v      Verbose output
  --debug           Debug mode
  --help|-h         Show this help message

NOTE: define_list, dummy_module, delete_list, regex_delete_list, empty_map,
      replace_map, regex_map, wipe_module are configured via .kemurc only.

Examples:
  kemu build ice -c <config_name> --comdir <database_dir_path> [--verbose --debug --dry-run]
  kemu build ice -c full_eth --comdir db -a syn,comp
  kemu build ice -c full_pcie -a lint --dry-run   # Run lint only
  kemu build ice -c full_pcie -a elab             # Run elab only
EOF
    }
}

sub print_build_ixcom_help {
    if ($LANG eq 'zh') {
        print <<EOF;
Usage: kemu build ixcom --cfg|-c <config_string> [options]

IXCOM build options:
  --cfg|-c <str>    Core semantic string (e.g., full_pcieep_uBaud_921600)
  --act|-a|--do <s> Compilation stage: all, analyze, swmodel, hdlice, xecompile (default: all)
  --ixcom-flow <f>  IXCOM compilation flow: single or multi (default: single)
  --ixcom-mode|m <hw|sw> IXCOM mode: hw (hardware acceleration) or sw (pure sim) (default: hw)
  --dut-module|d <m>  DUT top module name (for +dut+ flag, default: top_module)
  --parallel-hdlice <n> Parallel analysis jobs for HDL-ICE (-parallelHdliceAnalyze)
  --xecompile-args <s>  Extra arguments passed to xeCompile via -xecompileargs
  --xecompile-opt <s>   Extra options for xeCompile command
  --bsub|-b         Submit job via LSF scheduler
  --bsub-queue|q <q>  Specify LSF queue (default: normal)
  --bsub-opt|o <opt>  Extra bsub options (default: -Is)
  --bsub-resource|r <r> bsub -R resource limits (default empty)
  --comdir <dir>    Compilation directory (default: same as --cfg)
  --top-lib|l <lib>   Target library for netlist import (default: hdldb)
  --top-module|t <mod>Top module name during set design (default: top)
  --board <board>   Board resources (default: 0+1+2+3+4+5+6+7)
  --compile-sw <f>  Isolate pure-SW code from hardware compilation
  --afile <file>    PLI mapping file
  --verilog-filelist|f <f> Verilog filelist (Overrides dut_pz2.f by default, use +<f> to append)
  --vhdl-filelist|F <f>    VHDL filelist (Overrides dut_pz2.f by default, use +<f> to append)
  --work <lib>      Work library name (default: work)
  --vlan-opt <s>    Extra options for vlan
  --vhan-opt <s>    Extra options for vhan
  --ixcom-opt <s>   Extra options for ixcom
  --dry-run         Generate scripts only, do not dispatch
  --verbose|-v      Verbose output
  --debug           Debug mode
  --help|-h         Show help message

说明: 默认使用统一 work 库，不再支持多 lib 映射；
      xeCompile 阶段自动复用 ICE 流程的 impt.qel 和 comp.qel；
      define_list, dummy_module, delete_list, empty_map 等在 .kemurc 中配置。

Examples:
  kemu build ixcom -c full_pcie -f rtl.f
  kemu build ixcom -c full_pcie --ixcom-flow=multi
  kemu build ixcom -c full_pcie --ixcom-flow=multi --act xecompile
EOF
    } else {
        print <<EOF;
Usage: kemu build ixcom --cfg|-c <config> [options]

IXCOM Build Options:
  --cfg|-c <str>    Semantic configuration string (e.g. full_pcieep_uBaud_921600)
  --act|-a|--do <s> Compilation stage: all, analyze, swmodel, hdlice, xecompile (default: all)
  --ixcom-flow <f>  IXCOM compilation flow: single or multi (default: single)
  --ixcom-mode|m <hw|sw> IXCOM simulation mode: hw (hardware accel) or sw (pure sim) (default: hw)
  --dut-module|d <m>  DUT top-level module name (for +dut+ flag, default: top_module)
  --parallel-hdlice <n> Parallel analysis jobs for HDL-ICE (-parallelHdliceAnalyze)
  --xecompile-args <s>  Extra arguments passed to xeCompile via -xecompileargs
  --xecompile-opt <s>   Extra options for xeCompile command
  --bsub|-b         Submit via LSF scheduler
  --bsub-queue|q <q>  LSF queue name (default: normal)
  --bsub-opt|o <opt>  Extra bsub options (default: -Is)
  --bsub-resource|r <r> bsub -R resource string (default: none)
  --comdir <dir>    Build output directory (default: same as --cfg)
  --top-lib|l <lib>   Target library for netlist import (default: hdldb)
  --top-module|t <mod> Top-level module name (default: top)
  --board <board>   Board resources (default: 0+1+2+3+4+5+6+7)
  --compile-sw <f>  Isolate pure-SW code from hardware compilation
  --afile <file>    PLI mapping file
  --verilog-filelist|f <f> Verilog filelist (Overrides dut_pz2.f by default, use +<f> to append)
  --vhdl-filelist|F <f>    VHDL filelist (Overrides dut_pz2.f by default, use +<f> to append)
  --work <lib>      Work library name (default: work)
  --vlan-opt <s>    Extra options for vlan command
  --vhan-opt <s>    Extra options for vhan command
  --ixcom-opt <s>   Extra options for ixcom command
  --dry-run         Generate scripts only, do not dispatch
  --verbose|-v      Verbose output
  --debug           Debug mode
  --help|-h         Show this help message

NOTE: Default uses unified work library; multi-lib partitioning is deprecated.
      xeCompile stage automatically reuses impt.qel and comp.qel from ICE flow.
      define_list, dummy_module, delete_list, regex_delete_list, empty_map,
      replace_map, regex_map, wipe_module are configured via .kemurc only.

Examples:
  kemu build ixcom -c full_pcie -f rtl.f
  kemu build ixcom -c full_pcie --ixcom-flow=multi
  kemu build ixcom -c full_pcie --ixcom-flow=multi --act xecompile
EOF
    }
}

sub print_sim_ice_help {
    if ($LANG eq 'zh') {
        print <<EOF;
Usage: kemu sim ice --cfg|-c <config_string> [options]

ICE sim options:
  --cfg|-c <str>    Core semantic string
  --bsub|-b         Submit job via LSF scheduler
  --bsub-queue|q <q>  Specify LSF queue (default: normal)
  --bsub-opt|o <opt>  Extra bsub options (default: -Is)
  --bsub-resource|r <r> bsub -R resource limits (default empty)
  --simdir|-s <dir> Simulation run directory (default: sim)
  --run-dbpath|d <dir> DB compilation path (default: same as --cfg)
  --run-tcl|rt <file>  Execute specified tcl script (default automatically generates run.tcl)
  --run-gui|g       Launch simulation with xeDebug GUI
  --run-wave|w <fmt>  Waveform dump format [fsdb|shm]
  --run-session <id>Simulation Session name (default: same as --simdir)
  --run-wait        Whether to wait during run phase
  --run-pm|p <mode>   configPM mode [stb|la|vd]
  --xedebug-opt <s> Extra options for xeDebug
  --dry-run         Print execution commands only, do not dispatch
  --verbose|-v      Verbose output
  --debug           Debug mode
  --help|-h         Show help message

Examples:
  kemu sim ice -c full_pcie -g --run-wait
  kemu sim ice -c full_eth -p la
EOF
    } else {
        print <<EOF;
Usage: kemu sim ice --cfg|-c <config> [options]

ICE Simulation Options:
  --cfg|-c <str>    Semantic configuration string
  --bsub|-b         Submit via LSF scheduler
  --bsub-queue|q <q>  LSF queue name (default: normal)
  --bsub-opt|o <opt>  Extra bsub options (default: -Is)
  --bsub-resource|r <r> bsub -R resource string (default: none)
  --simdir|-s <dir> Simulation directory (default: sim)
  --run-dbpath|d <dir> Compiled database path (default: same as --cfg)
  --run-tcl|rt <file>  TCL script to execute (default: auto-generated run.tcl)
  --run-gui|g       Launch xeDebug GUI
  --run-wave|w <fmt>  Wave dump format [fsdb|shm]
  --run-session <id> Simulation session name (default: same as --simdir)
  --run-wait        Wait for emulation to complete
  --run-pm|p <mode>   Probe mode: stb (state), la (logic analyzer), vd (vision debug)
  --xedebug-opt <s> Extra options for xeDebug command
  --dry-run         Print commands only, do not dispatch
  --verbose|-v      Verbose output
  --debug           Debug mode
  --help|-h         Show this help message

Examples:
  kemu sim ice -c full_pcie -g --run-wait
  kemu sim ice -c full_eth -p la
EOF
    }
}

sub print_sim_ixcom_help {
    if ($LANG eq 'zh') {
        print <<EOF;
Usage: kemu sim ixcom --cfg|-c <config_string> [options]

IXCOM sim options:
  --cfg|-c <str>    Core semantic string
  --bsub|-b         Submit job via LSF scheduler
  --bsub-queue|q <q>  Specify LSF queue (default: normal)
  --bsub-opt|o <opt>  Extra bsub options (default: -Is)
  --bsub-resource|r <r> bsub -R resource limits (default empty)
  --simdir|-s <dir> Simulation run directory (default: sim)
  --ixcom-mode|m <hw|sw> IXCOM sim mode: hw hybrid acceleration or sw pure sim (default: hw)
  --run-dbpath|d <dir> DB compilation path (default: same as --cfg)
  --run-tcl|rt <file>  Execute specified tcl script (default automatically generates run.tcl)
  --run-gui|g         Launch simulation with GUI
  --run-wave|w <fmt>  Waveform dump format [fsdb|shm]
  --run-session <id>Simulation Session name (default: same as --simdir)
  --run-wait        Whether to wait during run phase
  --run-pm|p <mode>   configPM mode [stb|la|vd]
  --xrun-opt <s>    Extra options for xrun
  --xedebug-opt <s> Extra options for xeDebug
  --dry-run         Print execution commands only, do not dispatch
  --verbose|-v      Verbose output
  --debug           Debug mode
  --help|-h         Show help message

Examples:
  kemu sim ixcom -c full_pcie -m hw -g
  kemu sim ixcom -c full_eth -m sw -rt my_run.tcl
EOF
    } else {
        print <<EOF;
Usage: kemu sim ixcom --cfg|-c <config> [options]

IXCOM Simulation Options:
  --cfg|-c <str>    Semantic configuration string
  --bsub|-b         Submit via LSF scheduler
  --bsub-queue|q <q>  LSF queue name (default: normal)
  --bsub-opt|o <opt>  Extra bsub options (default: -Is)
  --bsub-resource|r <r> bsub -R resource string (default: none)
  --simdir|-s <dir> Simulation directory (default: sim)
  --ixcom-mode|m <hw|sw> IXCOM simulation mode: hw (hardware accel) or sw (pure sim) (default: hw)
  --run-dbpath|d <dir> Compiled database path (default: same as --cfg)
  --run-tcl|rt <file>  TCL script to execute (default: auto-generated run.tcl)
  --run-gui|g       Launch GUI
  --run-wave|w <fmt>  Wave dump format [fsdb|shm]
  --run-session <id> Simulation session name (default: same as --simdir)
  --run-wait        Wait for emulation to complete
  --run-pm|p <mode>   Probe mode: stb (state), la (logic analyzer), vd (vision debug)
  --xrun-opt <s>    Extra options for xrun command
  --xedebug-opt <s> Extra options for xeDebug command
  --dry-run         Print commands only, do not dispatch
  --verbose|-v      Verbose output
  --debug           Debug mode
  --help|-h         Show this help message

Examples:
  kemu sim ixcom -c full_pcie -m hw -g
  kemu sim ixcom -c full_eth -m sw -rt my_run.tcl
EOF
    }
}

sub print_clean_help {
    if ($LANG eq 'zh') {
        print <<EOF;
Usage: kemu clean [options]

Clean options:
  --all|-a          Clean all default artifact directories and garbage files
  --cfg|-c <name>   Clean artifact directories of a specific config only
  --comdir <dir>    Specify build artifact directory to clean (default: build)
  --simdir <dir>    Specify simulation directory to clean (default: sim)
  --dry-run         Print directories to be cleaned without deleting
  --debug           Debug mode
  --help|-h         Show help message

Examples:
  kemu clean -a                 # Clean everything
  kemu clean -c full_pcie       # Clean artifacts for full_pcie config
  kemu clean --comdir my_build  # Clean specific directory
EOF
    } else {
        print <<EOF;
Usage: kemu clean [options]

Clean options:
  --all|-a          Clean all default output directories and garbage files
  --cfg|-c <name>   Clean only output directories for the specified config
  --comdir <dir>    Specify build output directory to clean (default: build)
  --simdir <dir>    Specify simulation directory to clean (default: sim)
  --dry-run         Print directories to be cleaned without deleting
  --debug           Debug mode
  --help|-h         Show this help message

Examples:
  kemu clean -a                 # Clean everything
  kemu clean -c full_pcie       # Clean output for full_pcie
  kemu clean --comdir my_build  # Clean specific directory
EOF
    }
}

sub print_gen_help {
    if ($LANG eq 'zh') {
        print <<EOF;
Usage: kemu gen [options]

Generate project directory tree:
  Reads dir_tree.md and automatically generates the complete project directory skeleton.
  Includes directory hierarchy and placeholder files.

Options:
  --dir-tree|-t <file>  Specify directory tree description file (default: dir_tree.md)
  --target|-T <dir>     Specify target root directory (default: current directory .)
  --dry-run|-n          Preview directories and files to create without writing
  --force|-f            Force overwrite existing files (default skip)
  --verbose|-v          Verbose output
  --debug               Debug mode
  --help|-h             Show help message

Examples:
  kemu gen                        # Generate in current directory based on dir_tree.md
  kemu gen -t my_tree.md          # Use custom tree file
  kemu gen -T /path/to/proj       # Specify target directory
  kemu gen -n                     # Preview mode
EOF
    } else {
        print <<EOF;
Usage: kemu gen [options]

Generate project directory tree:
  Reads dir_tree.md and generates the complete project directory skeleton
  in one command, including directory hierarchy and placeholder files.

Options:
  --dir-tree|-t <file>  Specify the tree description file (default: dir_tree.md)
  --target|-T <dir>     Specify the target root directory (default: current .)
  --dry-run|-n          Preview only, do not create anything
  --force|-f            Force overwrite existing files (default: skip)
  --verbose|-v          Verbose output
  --debug               Debug mode
  --help|-h             Show this help message

Examples:
  kemu gen                        # Generate from dir_tree.md in current dir
  kemu gen -t my_tree.md          # Use a custom tree file
  kemu gen -T /path/to/proj       # Target a specific directory
  kemu gen -n                     # Dry-run preview mode
EOF
    }
}

1;
