# Kemu V6 — 用户手册

> **Palladium 硬件仿真自动化编排工具**
>
> 版本: V6.0.37 | 语言: Perl | 面向: Cadence Palladium / Xcelium WXE 24.05

---

## 目录

1. [快速入门](#1-快速入门)
2. [核心概念](#2-核心概念)
3. [命令详解](#3-命令详解)
   - [3.1 kemu build ice](#31-kemu-build-ice--ice-硬件编译)
   - [3.2 kemu build ixcom](#32-kemu-build-ixcom--ixcom-编译)
   - [3.3 kemu sim ice](#33-kemu-sim-ice--ice-仿真运行)
   - [3.4 kemu sim ixcom](#34-kemu-sim-ixcom--ixcom-仿真运行)
   - [3.5 kemu clean](#35-kemu-clean--产物清理)
4. [.kemurc 配置文件](#4-kemurc-配置文件)
   - [4.1 配置继承机制](#41-配置继承机制)
   - [4.2 配置项速查表](#42-配置项速查表)
   - [4.3 env_map — 环境变量注入](#43-env_map--环境变量注入)
   - [4.4 模块清洗与替换](#44-模块清洗与替换)
   - [4.5 define_list — 宏定义注入](#45-define_list--宏定义注入)
   - [4.6 user_precompile_command — 预编译指令注入](#46-user_precompile_command--预编译指令注入)
5. [目录结构约定](#5-目录结构约定)
6. [典型工作流](#6-典型工作流)
7. [FAQ & 排错](#7-faq--排错)

---

## 1. 快速入门

### 安装

```bash
export PATH=/path/to/kemu/common/kemu/bin:$PATH
export KEMU_HOME=/path/to/kemu/common/kemu
```

### 三步上手

```bash
# 1. 编译硬件 (ICE 模式)
kemu build ice -c my_project -f rtl.f

# 2. 运行仿真
kemu sim ice -c my_project -g

# 3. 清理产物
kemu clean -c my_project
```

> `-c` 是 `--cfg` 的缩写。这个名称同时作为：输出目录名、数据库查找键、`.kemurc` section 名。

---

## 2. 核心概念

### 两级子命令架构

```
kemu <命令> <子命令> [选项]
      │       │
      │       └── ice / ixcom   (仿真后端)
      └── build / sim / clean   (操作类型)
```

| 命令 | 子命令 | 用途 |
|------|--------|------|
| `build` | `ice` | ICE 分散式综合 + 硬件编译 |
| `build` | `ixcom` | IXCOM (原 SA) 多步综合 + 编译 |
| `sim` | `ice` | ICE 硬件仿真运行 |
| `sim` | `ixcom` | IXCOM 混合加速 / 纯软仿真 |
| `clean` | — | 清理构建和仿真产物 |

### --cfg 语义字符串

`--cfg full_pcie_gen5` 的三种作用：

1. **目录**: 编译产物默认输出到 `./full_pcie_gen5/`
2. **Parser**: 自动抽离 `pcie`、`gen5` 等语义特征
3. **.kemurc**: 精确匹配 `[cfg.full_pcie_gen5]` section，并沿继承链加载

### CLI 与 .kemurc 分工

| 配置方式 | 适用场景 |
|----------|----------|
| **命令行** (`-f`, `-t`, `--comdir` 等) | 频繁变动、一次性参数 |
| **.kemurc** | 项目固定配置、模块清洗规则、宏定义 |

> 以下参数**仅能在 `.kemurc` 中使用**（命令行会报 `Unknown parameter`）：
> `define_list`、`delete_list`、`regex_delete_list`、`wipe_module`、`dummy_module`、`dummy_instance`、`empty_map`、`replace_map`、`regex_map`、`env_map`

---

## 3. 命令详解

### 3.1 kemu build ice — ICE 硬件编译

触发 `vavlog`/`vavhdl` 语法分析 → `vaelab` 综合 → `xeCompile` 硬件编译 的三阶段流水线。

#### 基本用法

```bash
kemu build ice -c <配置名> [选项]
```

#### 常用选项

| 选项 | 说明 | 默认值 |
|------|------|--------|
| `-c, --cfg` | 配置名称 (必须) | — |
| `-f, --verilog-filelist` | Verilog 文件列表，`+xxx.f` 追加 | 无 (用户必须指定) |
| `-F, --vhdl-filelist` | VHDL 文件列表 | `dut_pz2_vhdl.f` |
| `-a, --act` | 执行阶段: `syn` / `impt` / `comp` / `all` | `all` |
| `-t, --top-module` | 顶层模块名 | `tb_top` |
| `-l, --top-lib` | 顶层库名 | `TB_TOP` |
| `--comdir` | 编译输出目录 | 与 `--cfg` 同名 |
| `--xel` / `--no-xel` | XEL 集成流开关 | `--no-xel` |
| `--keepnet-script` | 自定义 keepnet 脚本 | — |
| `--cake1` | CAKE 1 时钟模式 (默认 CAKE 2) | — |
| `--board` | 板卡资源 | `0+1+2+3+4+5+6+7` |
| `--dry-run` | 仅生成脚本不执行 | — |
| `-v, --verbose` | 详细输出 | — |

#### 示例

```bash
# 最简编译
kemu build ice -c full_pcie -f rtl.f

# 多个 filelist 合并（按 -f 传入顺序）
kemu build ice -c demo -f base.f -f extra_ip.f

# 只执行综合阶段
kemu build ice -c full_pcie -a syn

# 多配置归档到同一目录
kemu build ice -c dut_a --comdir archive

# 预览脚本（调试用）
kemu build ice -c full_pcie -f rtl.f --dry-run
```

---

### 3.2 kemu build ixcom — IXCOM 编译

触发 RTL 分析（`vlan`/`vhan`）→ 统一/分阶段硬件综合与编译（`ixcom`）。
在 IXCOM 流程中，**默认采用统一的 `work` 库**（无需再指定多 lib 或 `-makelib`），且硬件加速（HW）模式下**自动复用 ICE Flow 生成的 `impt.qel` 与 `comp.qel`**（通过 `-xecompile import=impt.qel -xecompile compile=comp.qel` 传入），实现前后端配置的严格一致与无缝协同。

#### 基本用法

```bash
kemu build ixcom -c <配置名> [选项]
```

#### 特有选项

| 选项 | 说明 | 默认值 |
|------|------|--------|
| `-a, --act, --do` | 编译阶段分发: `all`, `analyze`(`vlan`/`vhan`), `swmodel`, `hdlice`, `xecompile`(`comp`) | `all` |
| `--ixcom-flow` | 编译流程模式: `single` (单步统一) 或 `multi` (分阶段流水) | `single` |
| `--staged` | 快捷选项，等同于 `--ixcom-flow multi` | — |
| `--single` | 快捷选项，等同于 `--ixcom-flow single` | — |
| `-m, --ixcom-mode` | 仿真加速模式: `hw` (硬件加速) 或 `sw` (纯软仿真) | `hw` |
| `-d, --dut-module` | 指定 DUT 顶层模块名 (+dut+ 标记，用于硬件综合) | 同 `top_module` |
| `--parallel-hdlice` | HDL-ICE 阶段并行分析任务数 (`-parallelHdliceAnalyze`) | — |
| `--xecompile-args` | 传递给底层编译器的编译参数 (`-xecompileargs "..."`) | — |
| `--xecompile-opt` | xeCompile 命令的额外选项 | — |
| `--work` | 工作库名（默认统一使用工具标准 `work` 库） | `work` |
| `--compile-sw` | 隔离纯软件代码 | — |
| `--afile` | PLI 映射文件 | — |

#### 编译模式说明

1. **单步模式 (`--single` / `--ixcom-flow single`)**：
   - 默认模式。生成单步执行脚本 `ixcom.sh`（HW 模式自动附带 `-xecompile import=impt.qel -xecompile compile=comp.qel`）。
   - 适合常规全量构建与 CI/CD 快速回归。

2. **多阶段分步模式 (`--staged` / `--ixcom-flow multi`)**：
   - 生成细粒度执行脚本：
     - `analyze.sh`: RTL 语法分析（`vlan` / `vhan`）
     - `ixcom_swmodel.sh`: Stage 1 软件模型与 Elaboration（`ixcom -target swmodel`）
     - `ixcom_hdlice.sh`: Stage 2 硬件综合（`ixcom -target hdlice`，支持多进程加速）
     - `ixcom_xecompile.sh`: Stage 3 硬件编译（`ixcom -target xeCompile`，自动复用 `impt.qel` 和 `comp.qel`）
     - `ixcom_multi.sh`: 包含上述所有阶段的统一流水线调度脚本
   - 配合 `--act` 参数可单独重跑或调试特定阶段，极大节省大型芯片工程排错时间。

#### 示例

```bash
# 1. 单步标准硬件加速编译 (使用默认 work 库)
kemu build ixcom -c full_pcie -f rtl.f

# 2. 多阶段全量编译
kemu build ixcom -c full_pcie --staged -f rtl.f

# 3. 仅执行前端语法分析 (vlan/vhan)
kemu build ixcom -c full_pcie -f rtl.f --act analyze

# 4. 仅重跑后端硬件编译 (xeCompile)
kemu build ixcom -c full_pcie --staged --act xecompile

# 5. 指定多进程综合与底层编译器参数
kemu build ixcom -c full_pcie --staged --parallel-hdlice 8 --xecompile-args "-opt1 -opt2"
```

> **提示**: 
> 1. 旧版本 `build sa` 已完全废弃，请统一使用 `build ixcom`。
> 2. 传统的多 lib 分区映射（`-makelib` / `-libmaprc`）容易引入符号隔离与命名空间链接问题，现已统一收敛至标准 `work` 库。

---

### 3.3 kemu sim ice — ICE 仿真运行

启动 Palladium ICE 硬件仿真，挂载调试接口。

#### 基本用法

```bash
kemu sim ice -c <配置名> [选项]
```

#### 常用选项

| 选项 | 说明 | 默认值 |
|------|------|--------|
| `-s, --simdir` | 仿真运行目录 | `sim` |
| `-g, --run-gui` | 启动 xeDebug GUI | — |
| `-w, --run-wave` | 波形格式: `fsdb` / `shm` | — |
| `-p, --run-pm` | 探针模式: `stb`(状态) / `la`(逻辑分析) / `vd`(Vision Debug) | — |
| `-d, --run-dbpath` | 已编译数据库路径 | 同 `--cfg` |
| `--run-tcl` | 自定义 Tcl 脚本 | 自动生成 |
| `--run-wait` | 阻塞等待仿真完成 | — |
| `--run-session` | 仿真会话名 | 同 `--simdir` |

#### 示例

```bash
# GUI 启动
kemu sim ice -c full_pcie -g

# Vision Debug 抓流
kemu sim ice -c full_pcie -p vd --run-wait

# 指定外部数据库路径
kemu sim ice -c full_pcie -d /path/to/db
```

---

### 3.4 kemu sim ixcom — IXCOM 仿真运行

启动 IXCOM 混合加速或纯软件仿真。

```bash
kemu sim ixcom -c <配置名> [选项]
```

| 选项 | 说明 | 默认值 |
|------|------|--------|
| `-m, --ixcom-mode` | `hw`(硬件加速) / `sw`(纯软) | `hw` |

```bash
# 硬件加速 + GUI
kemu sim ixcom -c full_pcie -m hw -g

# 纯软仿真 + 自定义 Tcl
kemu sim ixcom -c full_eth -m sw -rt my_run.tcl
```

---

### 3.5 kemu clean — 产物清理

```bash
kemu clean [选项]
```

| 选项 | 说明 |
|------|------|
| `-c, --cfg` | 清理指定配置的产物 |
| `-a, --all` | 清理所有产物目录 |
| `--comdir` | 指定编译目录 |
| `--simdir` | 指定仿真目录 |
| `--dry-run` | 仅预览 |

```bash
kemu clean -c full_pcie                 # 清理特定配置
kemu clean -c dut_a --comdir archive    # 清理归档下的子目录
kemu clean -a                           # 清理一切
```

---

## 4. .kemurc 配置文件

`.kemurc` 放在项目根目录，**TOML** 格式。项目固定配置写在这里，避免每次敲命令行。

### 4.1 配置继承机制

三级自动继承，数组/Map 自动追加合并：

```
[cfg.common]          ← 全局默认
     ↓
[cfg.<Target>]        ← Parser 自动匹配 (如 pcie)
     ↓
[cfg.<Specific>]      ← --cfg 精确命中
```

```toml
[cfg.common]
top_module = "tb_top"
vavlog_opt = ["-sv", "-j 16"]

[cfg.pcie]
vavlog_opt = ["-define PCIE_MODE"]   # 追加, 不是覆盖

[cfg.full_pcie_gen5]
extends = "pcie"
delete_list = ["gen5_legacy_ip.v"]   # 追加
```

合并规则（V6.0 新规）：
- **所有参数 (包括数组 / 字典 / 字符串)**：默认行为统统是 **完全覆盖 (Override)**。只要子块定义了，就会丢弃父块的数据。
- **追加 / 合并 (Append)**：如果你想在父块的数组基础上追加内容，请在键名加上 `+` 前缀（并且用双引号括起来）。
- **未定义参数**：自动完美**继承 (Inherit)**父块的数据。

**继承与覆盖示例：**
```toml
[cfg.common]
delete_list = ["old_ip.v"]
vavlog_opt = ["-O2"]

[cfg.full_pcie]
extends = "common"
# 【自动继承】：由于这里没写 vavlog_opt，它会自动继承 common 的 ["-O2"]

# 【默认行为：覆盖 Override】
# 丢弃父块的 "old_ip.v"，最终仅保留 "new_ip.v"
delete_list = ["new_ip.v"] 

# 【强制追加 Append】
# 加上 + 号后，最终等于 ["old_ip.v", "extra_ip.v"]
"+delete_list" = ["extra_ip.v"]
```

### 4.2 配置项速查表

> **🚨 强校验提示 (Strict Validation):**
> 本程序已移除核心参数的默认值（如 `work`, `top_module`, `board` 等不再自动生成默认值）。以下带 `*` 号的核心参数**必须**在 `.kemurc` 中显式定义（或通过 CLI 传入），否则会报错并中止执行。

| 类别 | 配置项 | 类型 | 说明 |
|------|--------|------|------|
| **基础 (强校验)** | `cfg` * | String | 配置块名称 (通常通过 CLI `--cfg` 指定) |
| | `top_module` * | String | 顶层模块名 |
| | `top_lib` * | String | 顶层库名 |
| | `work` * | String | 工作库名 |
| | `board` * | String | 板卡资源 (如 `0+1+2+3...`) |
| | `scdet3confg` * | String | 仿真配置文件路径 (File 模式下必填) |
| **编译选项** | `vavlog_opt` | Array | vavlog 额外参数 (空格拼接) |
| | `vavhdl_opt` | Array | vavhdl 额外参数 |
| | `vaelab_opt` | Array | vaelab 额外参数 |
| | `xecompile_opt` | Array | xeCompile 额外参数 |
| | `vlan_opt` | Array | vlan 额外参数 |
| | `vhan_opt` | Array | vhan 额外参数 |
| | `ixcom_opt` | Array | ixcom 额外参数 |
| | `xrun_opt` | Array | xrun 额外参数 |
| | `xedebug_opt` | Array | xeDebug 额外参数 |
| | `verilog_filelist` | Array/String | Verilog 文件列表 |
| | `vhdl_filelist` | Array/String | VHDL 文件列表 |
| | `empty_file` | String | 自定义 empty.v |
| **IXCOM 选项** | `ixcom_flow` | String | 编译流程: `single` (单步) 或 `multi` (多阶段) |
| | `ixcom_mode` | String | 加速模式: `hw` (硬件) 或 `sw` (纯软) |
| | `dut_module` | String | DUT 顶层模块名 (+dut+ 标记) |
| | `parallel_hdlice` | Int | HDL-ICE 综合阶段并行任务数 |
| | `xecompile_args` | String | 传递给 xeCompile 的底层参数 (-xecompileargs) |
| **模块清洗** ⚠ | `define_list` | String | 宏定义 (逗号分隔) |
| | `delete_list` | String | 精确路径删除 |
| | `regex_delete_list` | String | 正则路径删除 |
| | `wipe_module` | String | vavlog 阶段跳过模块 |
| | `dummy_module` | String | vaelab 阶段 stub 模块 |
| | `dummy_instance` | String | instanceStub 实例 |
| | `empty_map` | Map | 黑盒→empty 映射 |
| | `replace_map` | Map | 路径精确替换 |
| | `regex_map` | String | 路径正则替换 |
| **预编译** ⚠ | `user_precompile_command` | Array | 注入 comp.qel 的多行指令 (换行拼接) |
| | `target_compile_scripts` | Array | 注入编译脚本的多行指令 |
| | `target_run_scripts` | Array | 注入运行脚本的多行指令 |
| **调度** | `bsub` | Bool | 启用 LSF |
| | `bsub_queue` | String | LSF 队列名 |
| | `bsub_opt` | String | bsub 额外参数 |
| | `bsub_resource` | String | bsub 资源限制 (如 `rusage[mem=32000]`) |
| **运行时** | `cake1` / `cake2` | Bool | CAKE 时钟模式 |
| | `run_wave` | String | 波形格式 (`fsdb` / `shm`) |
| | `keepnet_script` | String | 自定义 keepnet 脚本 |
| | `relocate_script` | String | 自定义 relocate 脚本 |
| **模式** | `xel` | Bool | XEL 集成流 |
| | `incr` | Bool | 增量编译 |
| | `maxspeed` | Bool | 最大速度优化 |
| | `dry_run` | Bool | 仅生成脚本 |

> ⚠ = 仅 `.kemurc` 可用，不支持命令行

### 4.3 env_map — 环境变量注入

编译前注入环境变量，可在 filelist 和脚本中用 `$(VAR)` 引用。

```toml
[cfg.common.env_map]
"PLD_HOME" = "/proj/palladium"
"SIM_ROOT" = "/simdata/current"
```

运行输出：
```
[Info] Exported ENV: PLD_HOME = /proj/palladium
[Info] Exported ENV: SIM_ROOT = /simdata/current
```

### 4.4 模块清洗与替换

五种粒度的文件/模块处理，从粗到细：

```toml
[cfg.common]
# 1. 精确路径删除 — 从 filelist 中剔除
delete_list = ["old_dut.v", "/deprecated_ip/"]

# 2. 正则路径删除 — 灵活过滤
regex_delete_list = [".*_stub\.v$", "unused_.*/.*"]

# 3. 跳过模块解析 — vavlog 阶段连同文件忽略
wipe_module = ["bad_synth_A"]

# 4. Stub 处理 — vaelab 阶段保留接口、清空实现
dummy_module = ["blackbox_gpu", "unused_npu"]

# 5. empty.v 替换 — 黑盒 IP 映射到精简空模块
[cfg.common.empty_map]
gpu_wrapper = "gpu_empty.v"
npu_wrapper = "empty_npu.v"
```

> **新增**: `delete_list` 和 `replace_map` 现在也会作用于 EDA 编译选项（如 `-v libfile`），未匹配项会输出警告方便排查。

### 4.5 define_list — 宏定义注入

自动生成 `top_define.sv` 并确保位于编译输入源的**第一顺位**（在 `mem_lib.f` 之前）。

```toml
[cfg.common]
define_list = "SIM_MODE=1, FAST_CLOCK, DEBUG_LEVEL=3"
```

生成文件 `{comdir}/top_define.sv`:
```verilog
// Auto-generated by kemu from define_list
`define SIM_MODE 1
`define FAST_CLOCK
`define DEBUG_LEVEL 3
```

> 宏定义通过 `top_define.sv` 文件引入，不再是 `+define+` 命令行参数。

### 4.6 user_precompile_command — 预编译指令注入

在 `comp.qel` 的 `precompileOption` 阶段注入自定义多行指令，用于 DRC、展平、环路断开等预编译检查。

```toml
[cfg.common]
user_precompile_command = [
    'OrMultiDrv -add {top.IO_A}',
    'AndMultiDrv -add {top.IO_B}',
    'setFlattenHierarchy -hier top.sub_a',
]
```

生成的 `comp.qel` 中：
```
precompileOption -add keeEmptyCells

OrMultiDrv -add {top.IO_A}
AndMultiDrv -add {top.IO_B}
setFlattenHierarchy -hier top.sub_a

precompile -keepStubInputs -keepStubOutputs
```

> 同样支持 `target_compile_scripts` 和 `target_run_scripts` 分别向编译和运行脚本注入自定义指令。

---

## 5. 目录结构约定

### 项目结构

```
project/
├── .kemurc                 # 配置文件
├── filelists/
│   ├── ice/
│   │   ├── mem_lib.f         # 存储库
│   │   ├── cdns_lib_vlog.f   # Cadence Verilog 库
│   │   └── cdns_lib_vhdl.f   # Cadence VHDL 库
│   └── ixcom/               # 同上结构
├── hackfiles/
│   ├── ice/hackfile_ice.f
│   └── ixcom/hackfile_ixcom.f
└── design/                   # RTL 源码
```

### 编译产物目录

```
# 默认: ./{cfg}/
full_pcie/
├── syn.sh / syn.qel        # 综合脚本
├── impt.qel                # Import 脚本
├── comp.qel                # 编译脚本
├── top_define.sv           # 宏定义文件 (自动生成)
├── vlog_merged_raw.f       # Verilog 合并文件列表
├── vlog_processed.f        # Verilog 处理后文件列表
├── vhdl_merged_raw.f       # VHDL 合并文件列表
├── vhdl_processed.f        # VHDL 处理后文件列表
└── commands.log            # 命令执行日志

# 归档模式: {comdir}/{cfg}/
archive/
├── dut_a/   syn.sh  comp.qel  ...
└── dut_b/   syn.sh  comp.qel  ...
```

---

## 6. 典型工作流

### 场景一: 单项目日常开发

```bash
# 一次性配置 .kemurc
cat > .kemurc << 'EOF'
[cfg.common]
top_module = "tb_top"
work = "work_v6"
define_list = "SIM_MODE=1"
vavlog_opt = ["-sv", "-j 16"]
cake2 = true
EOF

# 日常循环
kemu build ice -c my_dut -f rtl.f    # 编译
kemu sim ice -c my_dut -g            # 仿真
# ... 修改代码 ...
kemu clean -c my_dut && kemu build ice -c my_dut -f rtl.f
```

### 场景二: 多配置归档

```bash
kemu build ice -c cfg_A --comdir builds
kemu build ice -c cfg_B --comdir builds
# → builds/cfg_A/  builds/cfg_B/

kemu clean -c cfg_A --comdir builds   # 单独清理
```

### 场景三: LSF 集群提交

```bash
# .kemurc 预设
# bsub = true
# bsub_resource = "rusage[mem=32000]"

kemu build ice -c heavy_dut -f rtl.f -b -q high_pri
```

### 场景四: 调试生成脚本

```bash
kemu build ice -c full_pcie -f rtl.f --dry-run
cat full_pcie/syn.sh     # 检查综合脚本
cat full_pcie/comp.qel   # 检查编译配置
```

### 场景五: 预编译自定义检查

```bash
# .kemurc 中注入 DRC 检查
# user_precompile_command = [
#     'checkDesign -all',
#     'OrMultiDrv -add {top.bus}',
# ]

kemu build ice -c full_pcie -f rtl.f --dry-run
grep 'OrMultiDrv' full_pcie/comp.qel   # 验证已注入
```

---

## 7. FAQ & 排错

### Q: 如何查看最终生成的脚本？
```bash
kemu build ice -c xxx -f rtl.f --dry-run
cat xxx/syn.sh
cat xxx/comp.qel
```

### Q: `build sa` 报 Unknown command？
SA 已更名为 IXCOM。请使用 `kemu build ixcom`。

### Q: `--define-list` 报 Unknown parameter？
`define_list` 只能在 `.kemurc` 中配置。同样仅限 `.kemurc` 的还有：
`dummy_module`, `delete_list`, `regex_delete_list`, `empty_map`, `replace_map`, `regex_map`, `wipe_module`, `env_map`, `user_precompile_command`。

### Q: 多个 filelist 如何传入？
```bash
# 方式一: 多次 -f，按顺序合并
kemu build ice -c full_pcie -f base.f -f extra.f

# 方式二: 命令行指定主列表，.kemurc 中追加
# verilog_filelist = ["+append.f"]
```

### Q: 如何在 filelist 中引用环境变量？
`.kemurc` 中配置 `env_map`，然后在 filelist 中用 `$(VAR_NAME)`。

### Q: 编译失败如何定位？
```bash
cat <comdir>/commands.log           # 命令日志
kemu build ice -c xxx -v            # verbose 输出
kemu build ice -c xxx --dry-run     # 预览脚本
```

### Q: delete_list 没生效？
- 确认写在 `.kemurc` 而非命令行
- 检查 `{comdir}/*_deal_sim_filelist.log` 中的删除痕迹
- V6.0.37 起未匹配的删除项会输出警告

### Q: 如何注入自定义的 comp.qel 预编译指令？
使用 `user_precompile_command` (见 [4.6 节](#46-user_precompile_command--预编译指令注入))。
