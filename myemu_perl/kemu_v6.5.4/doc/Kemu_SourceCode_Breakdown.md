# kemu V5.0.0 核心源码与架构解析指南

## 1. 整体架构

### 三段式流水线
1. **Parser** — `--cfg` 语义拆解 → targets + runtime
2. **Hook** — 模板注入引擎 (V5.0: 命令可见 + 段落渲染)
3. **Executor** — 命令派发

### V5.0 vs V4.0
| 组件 | V4.0 | V5.0 |
|------|------|------|
| 模板写法 | 块占位符 `{{BLOCK}}` | EDA 命令完整可见 |
| 条件渲染 | Hook 预计算空/满块 | `{{#VAR}}...{{/VAR}}` 段落 |
| Hook 变量 | 简单变量 + 12 个块构建器 | 细粒度变量 (无块构建器) |
| 嵌套支持 | 禁止 | 循环解析自动处理 |
| 透传位置 | 命令前端 | 命令末尾 |

## 2. Hook.pm 核心 (V5.0)

### `_render_to()` — 模板渲染 (三段式)

```perl
# 第 1 段: 段落处理 (循环至无 {{#VAR}} 残留)
while ($content =~ /\{\{[#\^]\w+\}\}/) {
    # {{#VAR}}...{{/VAR}} → VAR 非空则保留
    $content =~ s/\{\{#(\w+)\}\}(.*?)\{\{\/\1\}\}/.../sge;
    # {{^VAR}}...{{/VAR}} → VAR 为空则保留
    $content =~ s/\{\{\^(\w+)\}\}(.*?)\{\{\/\1\}\}/.../sge;
}
# 第 2 段: 变量替换 {{VAR}} → value
while (my ($k, $v) = each %$vars) {
    $content =~ s/\Q{{$k}}\E/$v/g;
}
```

**循环的必要性:** 外层段落展开后，内层段落变为新的最外层，下一次迭代继续解析。单次 `s///g` 会跳过嵌套在内层中的段落。

### `_build_context()` — 细粒度变量构建

V5.0 删除了全部 12 个块构建器，改为计算细粒度变量：

| 变量 | 示例值 | 说明 |
|------|--------|------|
| `WORK` | `mywork` | 工作库名 |
| `TOP_MODULE` | `top_core` | 顶层模块 |
| `TOP_NETLIST_NAME` | `top_core_syn` | 输出网表名 (无 .vg) |
| `VERILOG_FL_OPTS` | `-f verilog.f` | Verilog 文件列表选项 |
| `VHDL_FL_OPTS` | `-f vhdl.f` | VHDL 文件列表选项 |
| `VAELAB_SKIP_OPTS` | `-SkipModule "+skipModule ..."` | vaelab skip 模块 |
| `SYN_SKIP_OPTS` | `hdlSkipModule +skipModule ...` | syn.qel skip 模块 |
| `XRUN_MAKELIB_LIB` | `mylib` | makelib 库名 |
| `XRUN_COMPILE_SW_LIB` | `swlib` | compile_sw 库名 |
| `XRUN_AFILE_PATH` | `/path/to/afile` | afile 路径 |
| `XRUN_ELAB_LINE` | `xrun -elaborate -top top -hw` | 多步详描行 |
| `EMU_HOST` | `emu01` | 仿真器主机名 |
| `RUN_PM_MODE` | `la` | Probe Mode |
| `EXTRA_VAVLOG_OPT` | `+incdir+/path` | vavlog 附加选项 (透传) |

### 模板选择逻辑 (与 V4 相同)

| 模式 | 子模式 | 模板 |
|------|--------|------|
| ICE | --xel | ice/syn_xel.qel.tmpl |
| ICE | --no-xel | ice/syn_discrete.sh.tmpl |
| ICE | (all) | impt.qel + comp.qel + run.tcl |
| IXCOM | single | xrun_ixcom.qel + xrun.sh |
| IXCOM | multi, hw, direct | ixcom_hw_single.sh |
| IXCOM | multi, hw, staged | ixcom_hw_multi.sh (4-target) |
| IXCOM | multi, sw, direct | ixcom_sw_single.sh |
| IXCOM | multi, sw, staged | ixcom_sw_multi.sh |

## 3. 条件段落语法

### 基础用法

```
{{#VAR}}...{{/VAR}}   VAR 非空 → 保留内容
{{^VAR}}...{{/VAR}}   VAR 为空 → 保留内容
```

### 示例: xrun.sh 的 makelib 分支

```
{{#XRUN_MAKELIB_LIB}}
xrun -64bit -hw \
  -makelib {{XRUN_MAKELIB_LIB}} \
  {{VERILOG_FL_OPTS}} \
  -endlib \
  -top {{TOP_MODULE}}
{{/XRUN_MAKELIB_LIB}}

{{^XRUN_MAKELIB_LIB}}
xrun -64bit -hw \
  {{VERILOG_FL_OPTS}} \
  -top {{TOP_MODULE}}
{{/XRUN_MAKELIB_LIB}}
```

makeelib 指定时 → 展开第一段，第二段移除
makelib 未指定时 → 移除第一段，展开第二段

## 4. 模板验证记录

所有模板命令/选项/顺序对照 Cadence WXE 24.05 手册：

| 模板 | 验证文档 | 关键验证点 |
|------|---------|-----------|
| syn_xel.qel.tmpl | xecmdref.pdf HDL-ICE | hdlWorkPath→hdlLang→hdlInputFile→hdlImport→hdlOutputFile→hdlSynthesize |
| syn_discrete.sh.tmpl | xecmdref.pdf | vavlog -sv -work → vaelab -SkipModule -outputVlog |
| impt.qel.tmpl | xecmdref.pdf §244 | refLib (not reflib), importOption→netlistFile→designImport |
| comp.qel.tmpl | ICEComp.pdf line 3219 | delimiterRule→compilerOption→design→emuConfig→precompile→icePrepare→compile |
| run.tcl.tmpl | ICEComp.pdf line 3241 | debug→host→download→source→configPM→run |
| analyze.sh.tmpl | IXCOMComp.pdf §Multi-Step | vlan -sv -work (separate from ixcom) |
| ixcom_hw_multi.sh | IXCOMComp.pdf §Staged | ixvcg→swmodel→hdlice→xeCompile, no -sv on ixcom |
| ixcom_sw_multi.sh | IXCOMComp.pdf §SW | ixvcg→swmodel (SW only, no hdlice/xeCompile) |
