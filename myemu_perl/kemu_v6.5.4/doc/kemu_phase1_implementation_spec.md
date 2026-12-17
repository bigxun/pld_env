# kemu Phase 1 实施细则：分层配置与智能推导

> **文档版本:** V1.2  
> **更新日期:** 2026-04-30  
> **适用版本:** kemu V4.0.0 → V4.1.0

---

## V4.0.0 已完成

V4.0.0 已完成本系列文档 Phase 2 的核心部分：删除 Generator，替换为 Hook + 模板架构。全部模板已对照 Cadence WXE 24.05 官方手册验证。

---

## Phase 1 目标（待 V4.1+ 实施）

让 80% 日常命令从 10+ 参数降到 1–3 个参数。

| 任务 | 优先级 |
|------|--------|
| ConfigLoader.pm + 微型 YAML 解析 | P0 |
| `.kemuproj.yaml` 分层配置 | P0 |
| `--preset` 预设 + 三层合并 | P0 |
| `--cfg` 自动推导 Filelist | P1 |
| Shell Tab 自动补全 | P2 |

---

## 与 V4.0 Hook 架构的集成

Phase 1 的分层配置加载在 CLI 入口层，**对 Hook 和 Executor 透明**：

```
CLI + .kemuproj.yaml + ~/.kemurc → 合并为 %opt
                                        ↓
                      Parser → Hook (模板注入) → Executor
```

- Hook 仍从 `$opts` 读取参数，不感知来源
- 现有模板和 Hook.pm 无需任何修改
- 只需在 CLI 入口添加 ConfigLoader + `--preset`

---

## 附录：关键代码位置

```
common/kemu/bin/kemu                      # CLI (+30 lines for ConfigLoader)
common/kemu/lib/Kemu/ConfigLoader.pm      # NEW (~200 lines)
common/kemu/lib/Kemu/Parser.pm            # +infer_filelist (+25 lines)
common/kemu/lib/Kemu/Hook.pm              # No change needed
common/kemu/lib/Kemu/Executor.pm          # No change needed
```
