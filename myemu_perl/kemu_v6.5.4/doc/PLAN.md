# Project Plan & Progress (V5.0.0)

## 1. Project Overview
**定位:** 基于 Perl 的 Palladium 自动化工具。
**V5.0.0:** 命令可见模板 + 条件段落。EDA 命令在 .tmpl 中可见。
**V4.0.0:** Hook + 模板架构。全部 16 个模板已对照 Cadence WXE 24.05 官方手册验证。

## 2. Phases

### Phase 1-3: Core + CLI (Completed)
- [x] Parser 正则解析
- [x] Executor LSF 执行
- [x] 两级子命令架构
- [x] 短选项 + IXCOM 解耦

### Phase 4: V4.0 Hook & Template (Completed) ✓
- [x] 删除 Generator，新增 Hook.pm
- [x] 16 个 QEL/Shell/TCL 模板
- [x] **模板官方文档验证:**
  - [x] xecmdref.pdf — vavlog/vaelab/hdlSynthesize/refLib 命令语法
  - [x] compileICE.pdf / ICEComp.pdf — ICE 编译流程对齐
  - [x] compileIXCOM.pdf / IXCOMComp.pdf — IXCOM 编译流程对齐
- [x] 全部文档更新

### Phase 5: V5.0 Command-Visible Templates (Completed) ✓
- [x] 模板重构：EDA 命令在 .tmpl 中可见，占位符仅替换参数值
- [x] 删除 12 个块构建器，改为细粒度变量
- [x] 新增 `{{#VAR}}...{{/VAR}}` 条件段落 + 嵌套循环解析
- [x] 透传 `EXTRA_*` 参数统一置尾
- [x] 模板注释完善：每个命令列出所有可用选项 + PDF 出处
- [x] 全部 16 个模板 + 8 份文档更新

### Phase 6: Integration & Config (Upcoming)
- [ ] 真实 License 环境闭环测试
- [ ] `.kemuproj.yaml` 分层配置
- [ ] Shell 补全脚本

## 3. 当前模板清单 (16 个)

| 目录 | 模板 | 状态 |
|------|------|------|
| ice/ | syn_xel.qel.tmpl | ✅ V5 重构 |
| ice/ | syn_discrete.sh.tmpl | ✅ V5 重构 |
| ice/ | impt.qel.tmpl | ✅ V5 重构 |
| ice/ | comp.qel.tmpl | ✅ V5 重构 |
| ice/ | runtime_config.tcl.tmpl | ✅ V5 重构 |
| ice/ | run.tcl.tmpl | ✅ V5 重构 |
| ixcom/ | analyze.sh.tmpl | ✅ V5 重构 |
| ixcom/ | ixcom_hw_single.sh.tmpl | ✅ V5 重构 |
| ixcom/ | ixcom_hw_multi.sh.tmpl | ✅ V5 重构 |
| ixcom/ | ixcom_sw_single.sh.tmpl | ✅ V5 重构 |
| ixcom/ | ixcom_sw_multi.sh.tmpl | ✅ V5 重构 |
| ixcom/ | xrun_ixcom.qel.tmpl | ✅ V5 重构 |
| ixcom/ | xrun.sh.tmpl | ✅ V5 重构 |
| ixcom/ | runtime_config.tcl.tmpl | ✅ V5 重构 |
| ixcom/ | run_hw.qel.tmpl | ✅ V5 重构 |
| ixcom/ | run_sw.qel.tmpl | ✅ V5 重构 |
