# Kemu 仿真编排器用户指南

Kemu 是用于 Palladium 硬件加速（ICE）和软硬协同仿真（IXCOM）的统一调度工具。核心功能包括解析 `.kemurc` 配置、Filelist 清洗过滤、自动生成编译脚本及提交流程。

## 1. 命令行接口 (CLI)

Kemu 包含 `build`、`sim` 和 `clean` 三个主要子命令，全面支持 `ice` 硬件加速与 `ixcom` 软硬协同仿真。

### 1.1 ICE 编译流程 (`build ice`)
生成 ICE 编译脚本并拉起执行。
```bash
# ICE 全流程编译
kemu build ice -c <cfg_name> 

# ICE 仅执行综合与 lint
kemu build ice -c <cfg_name> --act syn,lint

# 通过 LSF 提交编译作业
kemu build ice -c <cfg_name> --bsub -q normal -r "rusage[mem=64G]"
```
**常用选项：**
* `-c, --cfg <name>`：必选，指定 `.kemurc` 中定义的配置名。
* `-a, --act <actions>`：执行特定阶段，默认 `all`。可选：`syn, lint, elab, impt, comp`。
* `--dry-run`：仅生成 TCL/Shell 脚本与目录，不执行。

### 1.2 IXCOM 编译流程 (`build ixcom`)
生成软硬件协同仿真（IXCOM）编译脚本并拉起执行。
Kemu 统一采用**工具默认的 `work` 库**，彻底免除多库分区的配置负担。在硬件加速（HW）模式下，自动复用 ICE 后端导入与编译脚本（`impt.qel` 和 `comp.qel`）。

```bash
# 1. 单步快速编译 (Single-Step Flow, 默认)
kemu build ixcom -c <cfg_name> -f rtl.f

# 2. 多阶段分步流水线编译 (Multi-Step / Staged Flow)
kemu build ixcom -c <cfg_name> --staged -f rtl.f

# 3. 指定阶段分发执行 (--act)
kemu build ixcom -c <cfg_name> --act analyze           # 仅 RTL 语法分析 (vlan/vhan)
kemu build ixcom -c <cfg_name> --staged --act swmodel   # 仅 Stage 1 软件模型
kemu build ixcom -c <cfg_name> --staged --act hdlice    # 仅 Stage 2 硬件综合
kemu build ixcom -c <cfg_name> --staged --act xecompile # 仅 Stage 3 硬件编译
```
**常用选项：**
* `-c, --cfg <name>`：必选，指定 `.kemurc` 中定义的配置名。
* `--ixcom-flow <single|multi>`：流程选择，`single`（单步，生成 `ixcom.sh`）或 `multi`（分阶段流水线）。快捷选项：`--staged` / `--single`。
* `-a, --act, --do <stage>`：指定执行阶段，支持 `all`, `analyze` (`vlan`/`vhan`), `swmodel`, `hdlice`, `xecompile` (`comp`)。
* `-m, --ixcom-mode <hw|sw>`：加速模式，`hw`（硬件加速，默认）或 `sw`（纯软仿真）。
* `-d, --dut-module <mod>`：指定 DUT 顶层模块名（生成 `+dut+<mod>` 并在 HDL-ICE 启用 `-ua`）。
* `--parallel-hdlice <N>`：HDL-ICE 阶段并行分析任务数（`-parallelHdliceAnalyze <N>`）。
* `--xecompile-args "<args>"`：透传给底层 xeCompile 的参数。
* `--dry-run`：仅生成脚本与目录，不执行。

### 1.3 仿真阶段 (`sim`)
```bash
# ICE 硬件仿真
kemu sim ice -c <cfg_name> --run-gui --run-wait

# IXCOM 仿真运行
kemu sim ixcom -c <cfg_name> -m hw -g
```
*(注：纯软件及固件仿真命令，请参见《Kemu 软件/固件仿真运行指南》)*

### 1.4 清理阶段 (`clean`)
```bash
kemu clean -c <cfg_name>
kemu clean --all
```

---

## 2. `.kemurc` 配置文件

项目根目录下必须提供 `.kemurc` 文件（TOML 格式）。

### 2.1 继承 (`extends`) 与 追加 (`+`)
所有配置默认继承 `[common]`。
使用 `extends` 可显式继承指定配置块。
变量名前加 `+` 表示数组追加而非覆盖。

```toml
[common]
board = "Palladium_Z1"
vavlog_opt = ["-O2", "-mtimescale=1ns/1ps"]

[cfg.base.build]
extends = "common"
top_module = "sys_top"

[cfg.test_feature.build]
extends = "base"
# 结果: vavlog_opt 变为 ["-O2", "-mtimescale=1ns/1ps", "+define+DEBUG"]
+vavlog_opt = ["+define+DEBUG"]
```

### 2.2 Phase 隔离 (`base`, `build`, `sim`)
- `[cfg.xxx.base]`: build/sim 共用参数。
- `[cfg.xxx.build]`: 仅在 `build` 阶段生效。此时 `work`、`top_module`、`top_lib`、`board` 等核心参数会受到严格校验。
- `[cfg.xxx.sim]`: 仅在 `sim` 阶段生效。为了方便软件/验证人员独立运行仿真，`kemu sim` 不再强制校验上述那些与编译强相关的核心参数。

---

## 3. 关键特性与配置项

### 3.1 Stub 与模块剔除
针对增量编译或模块黑盒化：
* **`wipe_module`**: 在前端（vavlog）阶段将模块剔除（转为 stub）。
* **`dummy_module` / `dummy_instance`**: 在后端综合（comp.qel）阶段将其处理为空模块。

```toml
[cfg.subsys_test.build]
wipe_module = ["eth_mac_core", "pcie_ctrl_wrapper"]
dummy_module = "pll_analog"
```

### 3.2 Filelist 清洗与替换
在不修改原始 `.f` 文件的前提下，动态清洗 Filelist：

```toml
[cfg.soc_test.build]
# 正则匹配删除
regex_delete_list = ".*\\/rom_init\\.v"

# 关键字匹配删除
delete_list = ["old_bus_interface.sv"]

# 文件路径替换
replace_map = { "$(PROJECT_ROOT)/src/clk.v" = "./stub/clk_stub.v" }

# 将文件内容视为空（保留模块定义但不综合）
empty_map = { "$(PROJECT_ROOT)/src/heavy_sram.v" = 1 }
```

### 3.3 自定义 TCL Hook 注入
可直接在不同编译阶段和仿真阶段注入 TCL 命令或 Shell 脚本。

```toml
[cfg.custom_flow.build]
# 在指定阶段前/后执行单行命令 (Build)
user_command_pre_import = "puts \"--- PRE IMPORT ---\""
user_command_pre_design = "puts \"--- PRE DESIGN ---\""
# 利用 post_design 注入原有的 SDL 配置等特定 compilerOption
user_command_post_design = [
    "compilerOption -add {sdlInstances 24}",
    "compilerOption -add {sdlDisplayDepth 256M}"
]
user_command_pre_precompile = "precompileOption -add keepStubInputs"
user_command_pre_compile = "moduleStub -add {TB_TOP.cpu}"
target_compile_scripts = [
  "source $(PROJECT_ROOT)/scripts/setup.tcl"
]

[cfg.custom_flow.sim]
# 在指定阶段前/后执行单行命令 (Sim)
user_command_pre_debug = "puts \"--- PRE DEBUG ---\""
user_command_pre_download = "puts \"--- PRE DOWNLOAD ---\""
user_command_pre_run = [
  "database -open waves -into waves.shm -default",
  "probe -create tb_top.u_soc.u_sys_ctrl -depth all -all"
]
```

### 3.4 动态参数推断
支持从 `-c` 传入的名称提取语义。例如，`-c pcie_ep_baud115200`，引擎会自动推断总线模式和波特率变量并注入到后续脚本环境，适用于 CI/CD 自动化调度。

### 3.5 IXCOM 协同仿真与多步编译配置
在 `.kemurc` 中可以为 IXCOM 流程专门配置参数：

```toml
[cfg.soc_ixcom.build]
extends = "common"
top_module = "tb_top"
dut_module = "u_dut"              # 指定硬件 DUT 顶层模块 (+dut+)
ixcom_mode = "hw"                 # "hw" (硬件加速) 或 "sw" (纯软模式)
ixcom_flow = "single"             # "single" (单步) 或 "multi" (分阶段)
parallel_hdlice = 8               # HDL-ICE 并行综合分析任务数
xecompile_args = "-opt_speed"     # 透传至 xeCompile 的底层硬件编译参数
xecompile_opt = ["-v2k"]          # xeCompile 命令行选项
```

**设计规范与优势**：
1. **统一 Work 库**：无需配置多库映射文件（`-makelib` / `-libmaprc`），所有前端代码统一解析至工具默认 `work` 库，规避跨库链接错误。
2. **后端编译资产复用**：在 HW 模式下，系统自动生成 `impt.qel`（内存/网表导入）与 `comp.qel`（硬件底层编译），并通过 `-xecompile import=impt.qel -xecompile compile=comp.qel` 直接加载，确保 ICE 与 IXCOM 的底层硬件配置一致。
3. **分阶段编译精准调度**：配置 `ixcom_flow = "multi"`（或 CLI 传入 `--staged`）后，可通过 `--act <stage>`（`swmodel`、`hdlice`、`xecompile`）精准重跑某一个编译阶段，极大提升大型工程调试效率。


