# Kemu Runtime Guide (Software / Firmware)

本文档面向软件、固件及系统验证团队，说明如何基于已发布的硬件 Database（DB）直接运行 Kemu 仿真（ICE / IXCOM），以及如何配置加载脚本与抓波形。

## 1. 基础命令结构

```bash
kemu sim <mode> -c <cfg_name> [options...]
```
- `<mode>`: 仿真模式，目前支持 `ice`。
- `-c <cfg_name>`: 必需。指向 `.kemurc` 中对应的 `[cfg.<cfg_name>.sim]` 配置块。

## 2. 常用命令行参数 (CLI Options)

在跑仿真时，优先使用以下 CLI 参数覆盖默认配置：


* `--run-gui`
  拉起仿真器交互图形界面（GUI）。
* `--run-wait`
  在 Tcl 脚本执行完毕或触发断点时，保持引擎运行，不自动退出（常配合 `--run-gui` 进行单步 debug）。
* `--run-wave`
  强制覆盖配置，开启全局波形 dump。

**快速拉起示例：**
```bash
kemu sim ice -c boot_test
```

## 3. TOML 配置 (`.kemurc`)

所有与运行强相关的配置应放置在 `[cfg.<cfg_name>.sim]` 层级下。

> [!TIP]
> **参数免检**：为了方便软件测试独立运行，`kemu sim` 不再强制校验与编译强相关的核心参数。因此你**不需要**在 `sim` 块中提供 `work`、`top_module`、`top_lib`、`board` 等硬件侧配置。

### 3.1 挂载固件与 Tcl 脚本
通过 `user_command_pre_run` 等细粒度钩子注入自定义的 Tcl 脚本或命令。常用于 `memory load` 注入固件 bin 文件、初始化寄存器或设定断点。

可用的生命周期注入点包括：
* `user_command_pre_debug` / `user_command_post_debug`
* `user_command_pre_download` / `user_command_post_download`
* `user_command_pre_run` / `user_command_post_run`

```toml
[cfg.boot_test.sim]
user_command_pre_run = [
    "source /home/user/scripts/load_fw.tcl",
    "source /home/user/scripts/setup_env.tcl"
]
```

### 3.2 自定义探针与波形抓取
由于引擎不再自动推断探针，你需要利用 `user_command_pre_run` 手动配置抓取窗口和目标模块：

```toml
[cfg.boot_test.sim]
user_command_pre_run = [
    "database -open waves -into waves.shm -default",
    "probe -create tb_top.u_soc.u_cpu -depth all -all",
    "probe -create tb_top.u_soc.u_axi_ic -depth all -all"
]
```

## 4. 典型工作流

### Case 1: 常规跑用例 (无波形)
加载测试脚本，静默运行。
**`.kemurc`**:
```toml
[cfg.test_dma.sim]
user_command_pre_run = ["source ./scripts/load_dma_test.tcl"]
```
**Command**:
```bash
kemu sim ice -c test_dma
```

### Case 2: 定点抓波形排查 (配合 Tcl)
固件在 10ms 左右死机，需在代码侧（Tcl）设定时间窗口，在配置侧设定探针。

**`.kemurc`**:
```toml
[cfg.debug_crash.sim]
user_command_pre_run = ["source ./scripts/dump_window.tcl"]
```

**`./scripts/dump_window.tcl`**:
```tcl
run 10ms
database -open waves -into waves.shm -default
probe -create tb_top.u_soc.u_sys_ctrl -depth all -all
run 2ms
```

**Command**:
```bash
kemu sim ice -c debug_crash
```

### Case 3: 挂起 GUI 交互调试
遇到需要手动 check 内存或打断点的情景。
```bash
kemu sim ice -c boot_test --run-gui --run-wait
```
