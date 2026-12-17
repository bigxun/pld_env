# kemu: Todo List

## Done (V5.0.0 — Command-Visible Templates)
- [x] 模板重构：EDA 命令结构在 .tmpl 中可见 (`vavlog -work {{WORK}} -sv ...`)
- [x] 删除 12 个块构建器 (`_mk_verilog_syn_discrete` 等)，改为细粒度变量
- [x] 新增 `{{#VAR}}...{{/VAR}}` 条件段落 + 嵌套循环解析
- [x] 透传 `EXTRA_*_OPT` 参数统一置尾
- [x] 全部 16 个模板添加完整选项注释 + PDF 出处
- [x] 全部 8 份文档更新

## Done (V4.0.0 — Template Verification)
- [x] 对照 xecmdref.pdf 验证 vavlog/vaelab 综合模板
- [x] 对照 compileIXCOM.pdf 验证 vlan/vhan/ixcom 模板
- [x] 对照 ICEComp.pdf 验证 ICE 编译/运行模板
- [x] 对照 IXCOMComp.pdf 验证 IXCOM 多步/单步编译模板
- [x] comp.qel 添加 `delimiterRule Verilog` + `precompile`
- [x] impt.qel 修正 `reflib` → `refLib`（官方命令名）
- [x] ixcom 模板移除多步模式下的 `-sv`（应放在 vlan）

## Done (V4.0.0 — Hook & Template Architecture)
- [x] 删除 Generator.pm / Generator/ICE.pm / Generator/IXCOM.pm
- [x] 新增 Hook.pm + 16 个模板文件
- [x] CLI 入口切换为 Hook 调用
- [x] 文档全面更新

## Done (V3.0.0 / V2.1.0 / V2.0.0)
- [x] SRP + Opt Append 重构
- [x] 短选项、LSF 配置、IXCOM 解耦
- [x] 两级子命令架构

## Future Tasks
- [ ] 真实 Palladium 环境闭环测试
- [ ] `.kemuproj.yaml` 分层配置
- [ ] Shell Tab 自动补全
- [ ] Database SQL 自动发布
