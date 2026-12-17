# Kemu ICE 波形抓取 (Dump Waveform) 用户指南

欢迎阅读 Kemu Palladium ICE（In-Circuit Emulation）波形抓取指南。本文档面向硬件验证工程师，旨在详细介绍 Kemu 工具在硬件仿真环境中如何配置和执行波形抓取任务。

---

## 1. 背景讲解 (Background)

### 什么是 ICE 波形抓取？
在基于 Palladium 这样的硬件加速器进行 ICE（In-Circuit Emulation）仿真时，**波形抓取 (Dump Waveform)** 是指将映射在定制硬件电路上的信号状态变化记录下来，并保存为标准的波形文件（如 FSDB 或 SHM 格式），以便工程师使用 Verdi 或 SimVision 进行 Debug。

### Palladium 硬件 Dump 的底层机制
在 Palladium 中，波形生成的底层流程包含了以下关键步骤：
1. **DCC (Data Capture Cards) 数据捕获**：Palladium 为每个 Domain 配备了独立的 DCC 内存（如 8GB）。DCC 是一种环形缓冲区 (circular buffer)，用于在硬件仿真运行时极速捕获被观测的信号数据。
2. **生成 PHY1 文件**：当硬件运行结束或触发条件满足时，DCC 捕获的原始数据会被处理、压缩，并上传写盘生成 **PHY1** 格式的初级文件。为了节省带宽，PHY1 仅包含主输入、Memory 输出、Black-box 输出以及每隔一定拍数（如每 32 拍）采样一次的触发器 (FF) 数据。
3. **fvCompute (状态推导计算)**：由于 PHY1 仅包含了部分拍数的 FF 状态，系统会在后台使用服务器农场（计算集群）进行多线程的门级仿真，推导并补全缺失周期内的所有 FF 状态，最终更新生成包含完整信号历史的 **PHY2** 文件。
4. **生成最终波形**：基于处理完成的完整数据，系统最终写入并导出工程师可以加载的 SHM (SST2) 或 FSDB 波形文件。

### Offline (离线) vs Online (在线) 模式
Palladium 原生提供了两种不同的数据传输和波形生成策略，Kemu 将其抽象为对应的配置开关：
- **Offline (离线模式)**：这是硬件仿真的**首选**且最高效的方式。在硬件运行时，信号状态全速循环写入板载的 DCC 内存。当仿真完成或被 Trigger 暂停后，通过 `database -prepareOffline` 机制在后台无缝接管，将 DCC 数据转储出 PHY 文件，然后异步执行海量运算的 `fvCompute`，最后生成波形。特点：**与硬件运行解耦，对仿真速度零影响，完美发挥 Palladium 加速性能。**
- **Online (在线模式/流式捕获)**：当需要规避 DCC 物理容量限制，捕获超长时间窗口波形时使用。在该模式下（如 Streaming Waveforms），硬件运行和数据上传同步进行。如果波形数据产生过快，系统会频繁挂起 (Pause) 仿真时钟，等待数据通过网络流式写入宿主机磁盘。特点：**可突破内存容量抓取长波形，但会严重拖慢甚至反噬硬件仿真速度。**

---

## 2. 参数讲解 (Parameter Explanation)

要在 Kemu 中控制波形的抓取行为，需要在项目的 `.kemurc` (TOML格式) 配置文件中设定相应的键值对：

* **`dump_mode`**: 波形抓取总开关与模式。配置为 `"offline"` 时开启离线波形抓取 Flow (`KEMU_DUMP_WAVE = 1`)；未配置或配置为其他值时离线波形抓取 Flow 关闭 (`KEMU_DUMP_WAVE = 0`)。可选值为 `"offline"` 或 `"online"`。
* **`dump_wave`**: 输出的波形格式开关。常见值为 `"fsdb"`（配合 Verdi）或 `"shm"`（配合 SimVision）。该参数决定 `xeDebug` 命令是否追加 `-fsdb` 参数（若未配置则不加 `-fsdb`，配置为 `"fsdb"` 则加上 `-fsdb`）。
* **`phy_name`**: 指定生成的中间物理波形数据库 (Physical Database) 文件的前缀名称。例如配置为 `"my_trace"`，系统在转储数据时会生成名为 `my_trace.phy` 的中间文件。
* **`waveform_name`**: 导出的最终波形文件前缀名，例如 `"my_soc_wave"`，最终将从 `.phy` 转换并生成 `my_soc_wave.fsdb`。
* **`waveform_numfiles`**: 对极大波形文件进行分卷处理的数量设定。例如设置为 `4`，则将生成的波形文件切分成最多 4 个独立的文件以方便读取。
* **`dump_time_unit`**: 波形文件中的时间单位，例如 `"1ns"`、 `"10ps"`，帮助波形查看器计算真实的时钟周期。
* **`dump_trace_mem_size`**: **仅在 Offline 模式下有效**。分配给硬件 Trace Memory 的大小或采样深度，例如可以按容量设置 `"256M"`，也可以按比例或绝对时间设置 `"100%"` 或 `"100ns"`，这决定了你能记录多长一段时间的硬件波形。
* **`dump_trigger_pos`**: **仅在 Offline 模式下有效**。定义硬件 Trigger 发生前后的波形保存比例。例如设置为 `80`，表示在 Trace Memory 中，80% 的空间用于保存 Trigger 之前的波形数据（前向回溯），20% 的空间用于保存 Trigger 之后的数据。
* **`probe`**: 一个字符串数组，定义你需要监控和抓取的模块路径或具体信号集合。
* **`trigger`**: 一个字符串数组，定义硬件触发的条件逻辑。当硬件电路状态满足这些条件时，Palladium 开始真正的捕获或停止记录。

---

## 3. 完整的 .kemurc 配置示例 (Complete .kemurc Example)

下面是一个配置完整且详尽的 `.kemurc` 示例，可直接复制并根据你的工程进行修改：

```toml
# ==========================================
# Kemu ICE 波形抓取配置示例 (.kemurc)
# ==========================================

[cfg.demo_test.sim]

# 1. 基础环境配置 (Environment Setup)
phy_name = "my_trace"              # 指定导出的 Palladium 物理中间数据库文件名 (生成 my_trace.phy)

# 2. 波形文件输出配置 (Waveform Output Configuration)
dump_wave = "fsdb"                 # 指定输出波形格式 (支持 fsdb/shm 等)
waveform_name = "sys_top_dump"     # 指定生成的波形文件前缀名
waveform_numfiles = 4              # 指定分卷输出的最大文件数量，防止单个文件体积超出文件系统限制
dump_time_unit = "1ns"             # 定义波形数据库的时间轴精度单位

# 3. 抓取模式与硬件深度配置 (Dump Mode & Trace Memory Configuration)
dump_mode = "offline"              # 指定波形抓取模式 (推荐 offline 模式以保证硬件执行效率)
dump_trace_mem_size = "100%"       # 分配 Palladium 板载 Trace Memory 深度 (支持百分比 "100%"，容量 "512M"，或绝对时间 "100ns")
dump_trigger_pos = 50              # 设定触发器时间窗比例 (即 Trigger 前向回溯占 50%，后向占 50%)

# 4. Probe 配置 (Probe Commands)
# 设定需要追踪的信号节点，需严格遵循 Palladium probe 命令规范
probe = [
    "probe -create -depth 0 sys_top.core_cpu.alu",       # 仅采样当前层级信号 (depth 0)
    "probe -create -depth 1 sys_top.axi_bus_ctrl",       # 采样当前及下一层级信号 (depth 1)
    "probe -create -depth all sys_top.dma"               # 递归采样该实例下的所有层级信号 (depth all)
]

# 5. Trigger 配置 (Hardware Trigger Conditions)
# 设定硬件级的 Trigger 触发条件表达式
trigger = [
    "sys_top.core_cpu.error_flag == 1'b1",    # 指定状态翻转作为触发条件
    "sys_top.axi_bus_ctrl.hang_timeout > 50"  # 指定计数器阈值作为触发条件
]
```

---

## 4. 在线和离线两种方式 (Online vs Offline Modes) 的深入对比

在执行测试用例时，命令行的调用方式对于在线和离线模式是相同的。所有的模式差异均由后台 `Kemu` 解析 `.kemurc` 来控制。

**通用命令行执行步骤：**
```bash
# 执行基于硬件 ICE 的仿真，并指定运行对应的数据库 (以 demo_test 为例)
kemu sim ice -c demo_test
```

### 1. Offline Mode (离线模式) 的工作流
当 `.kemurc` 中配置了 `dump_mode = "offline"`：
1. **DCC 极速写入**：仿真全速启动。系统将符合 `probe` 范围的数据高速刷入硬件内部的 DCC 环形缓冲区中。数据采集和硬件时钟处于同一速率，对宿主机资源零消耗。
2. **底层状态轮询**：在仿真进行中，Kemu 的底层 Tcl (`run.tcl`) 会通过 `catch {waitWhileBusy}` 等机制等待硬件运行自然停稳或遇到设定的 `trigger` 终止条件。
3. **转储与 fvCompute**：运行结束后，Kemu 自动触发离线准备逻辑（对应 Palladium 底层的 `database -prepareOffline` 指令）。系统把 DCC 数据上传写入磁盘成为 PHY1 文件。接着，底层将调用运算集群并行执行 `fvCompute` 以推导所有触发器状态（转换为 PHY2），最后将数据转换为工程师可读的 `sys_top_dump.fsdb`。

### 2. Online Mode (在线模式) 的工作流
当 `.kemurc` 中配置了 `dump_mode = "online"`：
1. **交互式运行与时间单位设定**：在执行 `run -nowait` 启动非阻塞仿真后，脚本会自动执行 `timeUnit` 精度设定。
2. **手动执行 Upload**：在线模式下 `database -upload` 需要工程师在交互终端或 GUI 中手动操作，脚本不会自动触发上传，从而避免在硬件尚未达到稳态或仍在运行中时发生冲突。
3. **适用场景**：在线模式通常配合 GUI 或交互式单步/短周期验证使用；绝大多数生产仿真请使用 **Offline** 模式。

---

> **总结：**
> 作为硬件验证工程师，绝大多数情况下请优先使用 **Offline** 模式以享受硬件加速带来的巨大性能提升，并配合精心的 **Trigger** 设定来捕获关键时刻的波形。只有当需要长期监控，且对执行速度没有要求时，才应切换至 **Online** 模式。
