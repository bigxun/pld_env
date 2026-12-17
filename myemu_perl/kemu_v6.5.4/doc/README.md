# kemu: Palladium Emulation Automation Tool (V6.0)

`kemu` 是基于 **Perl** 的 Palladium 硬件仿真自动化工具。

**V6.0:** 彻底移除了核心选项的默认值，引入 Strict Validation 机制，确保 `.kemurc` 作为 Single Source of Truth。
**V5.0.0:** 命令可见模板 + 条件段落。EDA 命令直接在 .tmpl 中展示。
**V4.0.0:** Hook + 模板文件架构。全部 16 个模板已对照 Cadence WXE 24.05 官方手册验证。

## 核心特性

- **命令可见模板 (V5.0):** EDA 命令结构在 .tmpl 中可见，选项标志(`-work`, `-f`, `-sv`)一目了然
- **条件段落:** `{{#VAR}}...{{/VAR}}` 支持可选段落渲染
- **透传置尾:** EXTRA_* 参数统一放在命令末尾
- **官方文档对齐:** 对照 xecmdref/ICEComp/IXCOMComp 验证
- **Zero-Config:** 正则逻辑固化构建规则
- **两级子命令:** `kemu build/sim ice/ixcom`
- **LSF 集成:** `.kemurc` + bsub 队列配置
- **IXCOM 解耦:** vlan/vhan + ixcom 物理分离

## 架构

```
CLI → Parser → Hook (模板+段落渲染) → Executor
                    ↑
           templates/*.tmpl (16 个)
```

## 模板对比 (V4 → V5)

```
# V4: 块占位符 — EDA 工程师看不懂
{{VERILOG_SYN_BLOCK_DISCRETE}}
vaelab{{EXTRA_VAELAB_OPT}} -work {{WORK}} ...

# V5: 命令可见 — 一看就懂
vavlog -work {{WORK}} -sv {{VERILOG_FL_OPTS}} {{EXTRA_VAVLOG_OPT}}
vaelab -work {{WORK}} ... -outputVlog {{TOP_NETLIST_NAME}}.vg {{EXTRA_VAELAB_OPT}}
```

## 快速开始
```bash
kemu build ice -c full_pcie -f rtl.f -t top_module
kemu sim ixcom -c full_pcie -m hw -g
kemu clean -c full_pcie
```

## 发布历史

### V6.0 — Strict Validation, Message Refactoring & IXCOM Flow
- **强校验机制**: 移除 `work`, `top_module`, `board` 等变量的静默默认值，强制从 `.kemurc` 读取。
- **配置一致性**: 统一 `scdet3confg`，完善文件解析的校验逻辑。
- **全局日志解耦**: 引入 `Kemu::Message` 处理所有输出。
- **IXCOM 协同编译流体系**:
  - 统一采用工具默认 `work` 库，移除 `-makelib` 与 `-libmaprc` 的多库分区负担；
  - 自动复用 ICE 后端配置（`impt.qel` 和 `comp.qel`），通过 `-xecompile` 注入底座硬件映射；
  - 支持单步构建（`--single`）与多阶段分步构建（`--staged`，包含 swmodel / hdlice / xeCompile），支持 `--act` 精准分发与调试。

### V5.0.0 — Command-Visible Templates
- 模板重构：EDA 命令在 .tmpl 中可见，占位符仅替换参数值
- 新增 {{#VAR}}...{{/VAR}} 条件段落 + 循环嵌套解析
- 透传 EXTRA_* 参数统一置尾
- Hook.pm 重构：删除块构建器，新增细粒度变量 + 段落渲染

### V4.0.0 — Hook + Template Architecture
- 删除 Generator，新增 Hook.pm + 16 个模板
- 全部模板对照 Cadence WXE 24.05 官方手册验证

### V3.0.0 — Opt Append & SRP
### V2.1.0 — POSIX CLI & LSF

## 许可证
Proprietary / Internal Use Only.
