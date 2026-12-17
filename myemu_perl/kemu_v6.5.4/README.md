# kemu: Palladium Emulation Automation Tool (V6.0)

![kemu V6.0 Architecture Flow](./picture/output/kemu_flow.png)

`kemu` 是基于 **Perl** 的 Palladium 硬件仿真自动化工具。

**V6.0 核心特性:**
- **ICE 分布式编译:** 贯通 ICE 分散式编译与自动投递流程。
- **动态 Tcl 脚本路由:** `Hook.pm` 根据 Target 推导环境变量，`comp.qel` 与 `run.tcl` 动态加载配置分支。
- **.kemurc 三级自动继承:** `[cfg.common] -> [cfg.<Target>] -> [cfg.<CFG>]` 三级配置自动合并与继承。

---

## 核心特性

- **命令可见模板:** EDA 命令直接在 `.tmpl` 展示，选项标志可见。
- **智能 Target 解析:** 自动从 `--cfg full_pcie_gen5_uBaud_115200` 抽离 `pcie`, `gen5` 及运行时参数。
- **Zero-Config:** 固化基础构建规则，定制化由正则清洗与 `.kemurc` 继承实现。
- **统一内部 Filelist 引擎:** 废除外部挂载脚本，收编至 `Filelist.pm`。
- **两级子命令:** `kemu <action> <mode>`，ICE/IXCOM 解耦。

---

## 初学者指南

### 1. 典型配置 (`.kemurc`)

复制以下内容至项目根目录 `.kemurc`：

```toml
[cfg.common]
work = "work_v6"
top_module = "tb_top"
top_lib = "tb_lib"
dump_mode = "offline"

[cfg.pcie]
verilog_filelist = ["rtl.f"]
dump_script = ["probe_pcie.tcl"]
target_run_scripts = ["setup_env.tcl", "post_check.py"]
keepnets = ["top.pcie_core.debug_bus*", "top.sys_clk"]
empty_map = ["dummy_ram=empty.v"]

[cfg.full_pcie_ixcom]
extends = "pcie"
subsys = ["ddr_ctrl", "dma_engine", "pcie_wrapper"]
```

### 2. 标准执行流

**硬件编译 (Build)**

```bash
# ICE 模式常规编译
bin/kemu build ice -c pcie -f user_append.f -t tb_top

# IXCOM 模式多步编译 (触发 subsys 并发解析)
bin/kemu build ixcom -c full_pcie_ixcom -C multi
```

**仿真运行 (Sim)**

```bash
# ICE 模式仿真
bin/kemu sim ice -c pcie --run-tcl my_run.tcl

# IXCOM 模式协同仿真
bin/kemu sim ixcom -c full_pcie_ixcom -m hw -g
```

---

## 工具命令 (Tool Usage)

`kemu <command> <subcommand> [options]`

### 1. `kemu build` (硬件编译)
执行前端语法检查、综合与硬件编译。
*   **ICE 模式 (`build ice`)**:
    *   `kemu build ice -c full_pcie`：默认参数编译。
    *   `kemu build ice -c demo -f a.f -f b.f`：合并多 Filelist 编译。
*   **IXCOM 模式 (`build ixcom`)**:
    *   `kemu build ixcom -c full_pcie -C multi`：vlan/vhan 预分析 + ixcom 硬件多步综合编译。
    *   `kemu build ixcom -c full_pcie -C single`：xrun 快速混合编译。

### 2. `kemu sim` (仿真运行)
启动仿真环境。
*   **ICE 模式 (`sim ice`)**:
    *   `kemu sim ice -c full_pcie --run-pm vd`：启动硬件，配置 Vision Debug 抓流。
    *   `kemu sim ice -c full_pcie --run-wait`：启动并阻塞等待。
*   **IXCOM 模式 (`sim ixcom`)**:
    *   `kemu sim ixcom -c full_pcie -m hw -g`：混合加速模式 (HW) 带 GUI 启动。

### 3. `kemu gen` (脚手架生成)
依据 `dir_tree.md` 生成物理目录树与占位文件。

### 4. `kemu clean` (产物清理)
*   `kemu clean -c full_pcie`：清理 `build/` 和 `sim/` 下的配置子目录。
*   `kemu clean -a`：清理所有产物目录。

---

### 5. `.kemurc` 配置与继承
采用 TOML 语法，支持三级继承：`[cfg.common] -> [cfg.<Target>] -> [cfg.<Specific_CFG>]`

```toml
[cfg.common]
# 全局默认配置
cake1 = true

[cfg.pcie]
# Target 配置块。数组与 Map 自动合并
delete_list = [
    "inst_dummy_example_1"
]
empty_map.gpu_wrapper = "gpu_empty.v"

[cfg.full_pcie_gen5]
# 特定 CFG 配置：叠加或覆盖
extends = "pcie" 
delete_list = [
    "inst_gen5_specific_dummy"
]
```

**正则过滤与映射：**
```toml
[cfg.common]
# 正则删除列表
regex_delete_list = [
    'module_dummy\.(v|sv)$',
    '.*/A_module/.*'
]

# 正则路径替换
regex_map = [
    'synopsys/(.*?)\.vhde=cadence/$1.vhdp'
]
```

#### 核心配置项 (Options)

> **🚨 强校验提示 (Strict Validation):**
> V6.0 移除核心选项静默缺省值。以下选项必须在 `.kemurc` 或命令行中显式声明：
> * `cfg` 
> * `work` 
> * `top_module` 
> * `top_lib` 
> * `board` 
> * `scdet3confg` (File 模式必填)
> * `verilog_filelist` / `vhdl_filelist` (硬件编译阶段必填)

| 配置项 (Key)                         | 类型          | 说明                                                                | 示例                                             |
|--------------------------------------|---------------|---------------------------------------------------------------------------|--------------------------------------------------|
| **编译选项**                       |               |                                                                           |                                                  |
| `work`                               | String        | 综合与编译的工作库（Work Library）。            | `work = "work_v6"`                               |
| `top_module` / `top_lib`             | String        | 顶层模块与库名。                                          | `top_module = "tb_top"`                          |
| `verilog_filelist` / `vhdl_filelist` | Array/String  | 输入 filelist。数组模式按顺序合并。                 | `verilog_filelist = ["override.f", "+append.f"]` |
| `vavlog_opt` / `xrun_opt`            | Array         | 编译器额外参数。                | `vavlog_opt = ["-define MACRO1", "-j 16"]`       |
| `subsys`                             | Array         | 子系统并发解析列表 (支持 IXCOM 与 ICE 离散综合)。 | `subsys = ["ddr", "pcie"]`                       |
| `keepnets`                           | Array         | 信号保留通配符配置。                    | `keepnets = ["top.debug*"]`                      |
| **模块清洗与替换**                 |               |                                                                           |                                                  |
| `delete_list`                        | Array         | 字符串匹配删除 filelist 文件。        | `delete_list = ["old_dut.v"]`    |
| `regex_delete_list`                  | Array         | 正则匹配删除 filelist 文件。              | `regex_delete_list = ["dummy\\.(v|sv)$"]`        |
| `wipe_module`                        | Array         | Vavlog 阶段物理剔除特定 Module。            | `wipe_module = ["bad_module_A"]`                 |
| `empty_map`                          | Array         | 黑盒 IP 替换空模块。                    | `empty_map = ["gpu_wrapper=gpu_empty.v"]`        |
| `dummy_module`                       | Array         | (ICE 模式) vaelab Elaborate 打散成 stub。 | `dummy_module = ["blackbox_ip"]`                 |
| `replace_map` / `regex_map`          | Array         | filelist 收集阶段路径替换。              | `regex_map = ["old/(.*)=new/$1"]`                |
| `env_map`                            | Array         | 动态注入系统环境变量。                            | `env_map = ["UVM_HOME=/tools/uvm"]`              |
| **仿真与调度**                     |               |                                                                           |                                                  |
| `bsub` / `bsub_queue`                | Bool / String | LSF 任务提交与队列配置。                           | `bsub = true`                                    |
| `run_wave`                           | String        | 默认 dump 波形格式 (`fsdb` 或 `shm`)。                        | `run_wave = "fsdb"`                              |
| `dump_mode`                          | String        | 波形提取模式。                                 | `dump_mode = "offline"`                          |
| `dump_script`                        | Array         | 波形抓取探针脚本注入。                              | `dump_script = ["probe.tcl"]`                    |
| `target_run_scripts`                 | Array         | 环境/后处理脚本注入。                   | `target_run_scripts = ["setup.tcl"]`             |
| `cake1` / `cake2`                    | Bool          | ICE 模式时钟配置策略。                               | `cake1 = true`                                   |

---

## 模板设计

模板采用**命令可见**原则。存放路径：`common/kemu/templates/`。

```bash
# ICE 离散综合模板 (syn_discrete.sh.tmpl) 节选
{{#VERILOG_FL_OPTS}}
vavlog -work {{WORK}} -sv {{VERILOG_FL_OPTS}} {{EXTRA_VAVLOG_OPT}}
{{/VERILOG_FL_OPTS}}
```

模板对齐 **Cadence WXE 24.05**。使用 `kemu build ice -c xxx --dry-run` 查看生成的最终脚本。

---

## 开发者指南

- 架构决策: [GEMINI.md](./GEMINI.md)
- 源码拆解: [doc/Kemu_SourceCode_Breakdown.md](./doc/Kemu_SourceCode_Breakdown.md)

## 许可证
Proprietary / Internal Use Only.
