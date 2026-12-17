# kemu 易用性分析、问题诊断与优化方案

> **文档版本:** V3.0  
> **更新日期:** 2026-04-30  
> **适用版本:** kemu V5.0.0

---

## V5.0.0 已解决的问题

### 1. option 传递本质没有改变, EDA 工程师看到的是占位符 — ✅ 已解决

**问题 (V4.0):** 模板使用块占位符 (`{{VERILOG_SYN_BLOCK_DISCRETE}}`, `{{VAELAB_SKIP_MODULES}}`)，EDA 工程师打开模板看不到实际执行的命令，看到的是 Perl 变量名。透传参数 `{{EXTRA_VAELAB_OPT}}` 放在命令前端，掩盖了基础命令结构。

**V5.0 解决方案:**
- **命令可见原则:** 模板直接展示完整 EDA 命令。`vavlog -work {{WORK}} -sv {{VERILOG_FL_OPTS}} {{EXTRA_VAVLOG_OPT}}` 而非 `{{VERILOG_SYN_BLOCK_DISCRETE}}`
- 选项标志（`-work`, `-f`, `-sv`, `-outputVlog`）硬编码在模板中，`{{VAR}}` 只替换参数值
- 透传 `{{EXTRA_*_OPT}}` 统一放在命令末尾
- 每个命令上方用注释列出所有可用选项 + 官方手册出处
- **条件段落** `{{#VAR}}...{{/VAR}}` 替代预计算块，条件逻辑在模板中可见

**效果:** EDA 工程师打开模板就能看到 vavlog/vaelab/vlan/ixcom/xrun 的完整命令，知道有哪些选项、如何添加、如何优化。

```
# V5 模板 — EDA 工程师一眼看懂:
vavlog -work {{WORK}} -sv {{VERILOG_FL_OPTS}} {{EXTRA_VAVLOG_OPT}}
vaelab -work {{WORK}} ... -outputVlog {{TOP_NETLIST_NAME}}.vg {{EXTRA_VAELAB_OPT}}

# V4 模板 — EDA 工程师看不懂:
{{VERILOG_SYN_BLOCK_DISCRETE}}
vaelab{{EXTRA_VAELAB_OPT}} -work {{WORK}} ...
```

### 2. "包装层" 价值稀释 — ✅ 已解决 (V4.0)

V3.x Generator 只是 Here-Doc 字符串拼接器，用户觉得不如直接用原生工具。

**V4.0 解决方案:**
- 删除 Generator，EDA 脚本独立为 `.tmpl` 模板文件
- **全部 16 个模板对照 Cadence WXE 24.05 官方手册验证**（xecmdref / ICEComp / IXCOMComp）
- kemu 退居幕后：配置聚合 + 工作流编排 + 变量注入
- EDA 工程师直接编辑模板，kemU 不"翻译" EDA 命令

### 3. 脚本可维护性 — ✅ 已解决 (V4.0, V5.0 增强)

| 维度 | V3.x | V4.0 | V5.0 |
|------|------|------|------|
| 修改 EDA 命令 | 编辑 Perl 字符串拼接 | 编辑 .tmpl 纯文本 | 编辑 .tmpl (命令可见) |
| EDA 工程师可维护 | 否（必须懂 Perl） | 是 | **是 (打开即懂)** |
| 命令可视性 | 否 | 否 (`{{BLOCK}}`) | **是 (完整命令)** |
| 选项文档 | 无 | 部分 | **完整注释 + PDF 出处** |
| 调试 | 读 Perl 脑补输出 | --dry-run | --dry-run |
| 条件逻辑 | Generator 内部 | Hook 块构建器 | `{{#VAR}}` 段落 (可见) |

---

## 待解决问题

### 参数爆炸 — 待 `.kemuproj.yaml` 解决

CLI 仍有 40+ 参数。分层配置方案详见 `kemu_phase1_implementation_spec.md`。

### 配置管理缺失

`.kemurc` 仅扁平 key=value。留待 V5.1+ 实施。

---

## 模板验证清单 (全部 ✅)

| 模板 | 验证文档 | 状态 |
|------|---------|------|
| ice/syn_xel.qel.tmpl | xecmdref.pdf HDL-ICE Commands | ✅ |
| ice/syn_discrete.sh.tmpl | xecmdref.pdf vavlog/vaelab | ✅ |
| ice/impt.qel.tmpl | xecmdref.pdf §Import Commands | ✅ |
| ice/comp.qel.tmpl | ICEComp.pdf official compile script | ✅ |
| ice/run.tcl.tmpl | ICEComp.pdf runtime script | ✅ |
| ixcom/analyze.sh.tmpl | IXCOMComp.pdf §Multi-Step | ✅ |
| ixcom/ixcom_hw_*.sh.tmpl | IXCOMComp.pdf §Staged Targets | ✅ |
| ixcom/ixcom_sw_*.sh.tmpl | IXCOMComp.pdf §SW Compilation | ✅ |
| ixcom/run_hw.qel.tmpl | xecmdref.pdf Run-Time Commands | ✅ |
