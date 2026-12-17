# kemu 离线迭代与开发者指南 (V5.0.0)

本指南专为内网服务器上维护 `kemu` 的研发工程师编写。

**V5.0.0:** 命令可见模板 + 条件段落。EDA 命令直接在 .tmpl 中展示。
**V4.0.0:** EDA 脚本从 Perl 解耦为独立 `.tmpl` 模板。修改编译行为时，**优先编辑模板文件**，只在需要新增参数或流程时才改 Perl。

## 1. 核心文件

```
common/kemu/
├── bin/kemu                    # CLI 入口
├── lib/Kemu/
│   ├── Parser.pm               # 语义解析
│   ├── Hook.pm                 # 模板引擎 ({{VAR}}→值 + 段落渲染)
│   ├── Executor.pm             # 执行器基类
│   ├── Executor/ICE.pm         # ICE 执行
│   └── Executor/IXCOM.pm          # IXCOM 执行
└── templates/                  # ★ 脚本模板 (优先修改!)
    ├── ice/  (6 个)
    └── ixcom/   (10 个)
```

## 2. 场景一：修改 EDA 命令 ★ 最常用

直接编辑 `.tmpl` 模板文件，**无需懂 Perl**！

### V5.0 模板写法

模板直接展示 EDA 命令。使用 `{{VAR}}` 替换参数值，用 `{{#VAR}}...{{/VAR}}` 控制条件段落。

```bash
# 示例: syn_discrete.sh.tmpl
{{#VERILOG_FL_OPTS}}
vavlog -work {{WORK}} -sv {{VERILOG_FL_OPTS}} {{EXTRA_VAVLOG_OPT}}
{{/VERILOG_FL_OPTS}}

vaelab -work {{WORK}} \
  {{VAELAB_SKIP_OPTS}} \
  {{TOP_MODULE}} \
  -outputVlog {{TOP_NETLIST_NAME}}.vg \
  {{EXTRA_VAELAB_OPT}}
```

### 条件段落语法

```
{{#VAR}}...{{/VAR}}   VAR 非空时保留内容（如文件列表存在时显示 vavlog 行）
{{^VAR}}...{{/VAR}}   VAR 为空时保留内容（如未指定 makelib 时走另一分支）
```

嵌套段落自动处理，无需额外配置。

### 模板速查表

| 想修改的脚本 | 对应模板 | 验证来源 |
|-------------|---------|---------|
| ICE XEL 综合 (`syn.qel`) | `ice/syn_xel.qel.tmpl` | xecmdref.pdf HDL-ICE Commands |
| ICE 离散综合 (`syn.sh`) | `ice/syn_discrete.sh.tmpl` | xecmdref.pdf vavlog/vaelab |
| ICE 导入 (`impt.qel`) | `ice/impt.qel.tmpl` | xecmdref.pdf §Import Commands |
| ICE 编译 (`comp.qel`) | `ice/comp.qel.tmpl` | ICEComp.pdf official example |
| ICE 仿真运行 (`run.tcl`) | `ice/run.tcl.tmpl` | ICEComp.pdf runtime example |
| IXCOM RTL 分析 (`analyze.sh`) | `ixcom/analyze.sh.tmpl` | IXCOMComp.pdf §Multi-Step |
| IXCOM 单步统一编译 (`ixcom.sh`) | `ixcom/ixcom_build.sh.tmpl` | IXCOMComp.pdf §Compiling for HW/SW |
| IXCOM 多步 Stage 1: swmodel | `ixcom/ixcom_swmodel.sh.tmpl` | IXCOMComp.pdf §Staged Targets |
| IXCOM 多步 Stage 2: hdlice | `ixcom/ixcom_hdlice.sh.tmpl` | IXCOMComp.pdf §Staged Targets |
| IXCOM 多步 Stage 3: xeCompile | `ixcom/ixcom_xecompile.sh.tmpl` | IXCOMComp.pdf §Staged Targets |
| IXCOM 多步流水调度 (`ixcom_multi.sh`) | `ixcom/ixcom_multi.sh.tmpl` | — |
| IXCOM xrun 编译 (`xrun.sh`) | `ixcom/xrun.sh.tmpl` | — |
| IXCOM HW 仿真运行 (`run.tcl`) | `ixcom/run_hw.qel.tmpl` | xecmdref.pdf Run-Time Commands |
| IXCOM SW 仿真运行 (`run.tcl`) | `ixcom/run_sw.qel.tmpl` | — |

### 修改步骤

1. 编辑 `common/kemu/templates/` 下对应 `.tmpl` 文件
2. dry-run 验证：
   ```bash
   common/kemu/bin/kemu build ice -c test -f filelist.f --dry-run --debug
   cat test/comp.qel        # 检查产物
   ```
3. 提交

## 3. 场景二：新增模板变量

### 细粒度变量 (推荐)

在 `.tmpl` 中添加 `{{MY_VAR}}` 或 `{{#MY_VAR}}...{{/MY_VAR}}`，在 `Hook.pm` → `_build_context()` 中添加：

```perl
$ctx->{MY_VAR} = $opts->{some_opt} || '';
```

变量为空时，`{{#MY_VAR}}...{{/MY_VAR}}` 段落自动移除。

### 多行块变量 (保留)

对于复杂的多行内容（如 target compile scripts、instanceStub 列表），仍可使用块变量：

```perl
$ctx->{MY_BLOCK} = $self->_mk_my_block($opts);
```

模板中：`{{#MY_BLOCK}}{{MY_BLOCK}}{{/MY_BLOCK}}`

## 4. 场景三：新增外设 (Target)

1. `Parser.pm` → `$TARGET_REGISTRY` 添加正则
2. `scripts/ice/compile/<t>/<t>.qel` — 编译脚本（占位即可）
3. `scripts/ixcom/compile/<t>/<t>.qel` — IXCOM 编译脚本
4. `scripts/ice/run/<t>/<t>.tcl` — 运行脚本
5. `scripts/ixcom/run/<t>/<t>.tcl` — IXCOM 运行脚本

## 5. 调试

```bash
./lint.sh                                              # Perl 语法
kemu build ice -c test -f filelist.f --dry-run --debug  # 模板验证
cat test/comp.qel                                       # 检查产物
```

## 6. 模板设计原则 (V5.0)

- **命令可见:** 模板展示真实 EDA 命令，选项标志硬编码，占位符仅替换参数值
- **透传置尾:** `{{EXTRA_*_OPT}}` 放在命令末尾
- **条件段落:** `{{#VAR}}...{{/VAR}}` 替代预计算块，嵌套自动循环解析
- **自文档化:** 每个命令上方注释列出所有可用选项 + Cadence PDF 出处
- **分析选项归属:** 多步模式下 `-sv` 在 vlan 上，不在 ixcom 上（IXCOMComp.pdf §20）
- **命令名大小写:** `refLib`（xecmdref.pdf §244），不是 `reflib`
