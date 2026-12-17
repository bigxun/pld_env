# kemu 源码拆解学习进度记录 (V4.0.0)

**学习目标:** 彻底掌握 kemu V4.0.0 Hook+模板架构。

## 进度概览

- [x] **1. 整体架构** (Parser → Hook → Executor)
- [x] **2. `bin/kemu`** — CLI 入口，Hook 调用
- [x] **3. `Kemu::Parser`** — 正则语义解析
- [x] **4. `Kemu::Hook`** — 模板引擎 ★
  - [x] `_build_context()` 变量上下文
  - [x] `_mk_xxx()` 块构建器（14 个）
  - [x] `_render_to()` {{VAR}} 替换
  - [x] `_process_ice()` / `_process_sa()` 模板路由
- [x] **5. `Kemu::Executor`** — 执行派发
  - [x] ICE: syn→impt→comp 三阶段
  - [x] IXCOM: analyze→ixcom 或 xrun
- [x] **6. 模板体系** — 16 个 .tmpl 文件
  - [x] ICE: 6 个模板（syn_xel, syn_discrete, impt, comp, run, runtime_config）
  - [x] IXCOM: 10 个模板（analyze, ixcom×4, xrun×2, run×2, runtime_config）
- [x] **7. 官方文档验证**
  - [x] xecmdref.pdf — 命令语法参考
  - [x] compileICE.pdf / ICEComp.pdf — ICE 编译流程
  - [x] compileIXCOM.pdf / IXCOMComp.pdf — IXCOM 编译流程

**最近更新:** 2026-04-30 (全部模板对照 Cadence WXE 24.05 官方手册验证完成)
