# GEMINI.md — kemu Architecture Decisions & Design Specifications (V6.0.0)

## 1. Software Positioning
kemu is a Palladium automation orchestration tool based on **Perl**.

**V6.0.0 (Roadmap):** ICE distributed compilation is stable. The focus shifts to Runtime Script debugging and IXCOM Flow integration.

## 2. Architecture

```
CLI → Parser → Hook (Template Injection + Block Rendering) → Executor
                    ↑
           templates/*.tmpl (16 files)
```

## 3. Template System (V6.0 Core)

```
templates/
├── ice/                          # ICE Mode (6 files)
│   ├── syn_xel.qel.tmpl          # XEL integrated synthesis
│   ├── syn_discrete.sh.tmpl      # Discrete synthesis (vavlog+vaelab)
│   ├── impt.qel.tmpl             # Netlist import
│   ├── comp.qel.tmpl             # Palladium compilation
│   ├── runtime_config.tcl.tmpl   # Runtime parameters
│   └── run.tcl.tmpl              # Simulation run
├── ixcom/                        # IXCOM Mode (8 active files)
│   ├── analysis_vlan.sh.tmpl     # Verilog/SV analysis (vlan -> work)
│   ├── analysis_vhan.sh.tmpl     # VHDL analysis (vhan -> work)
│   ├── gen_clk.sh.tmpl           # Clock generator (IXCclkgen)
│   ├── ixcom_build.sh.tmpl       # IXCOM single-step compilation (ixcom.sh)
│   ├── ixcom_swmodel.sh.tmpl     # Staged target 1: swmodel
│   ├── ixcom_hdlice.sh.tmpl      # Staged target 2: hdlice (HDL-ICE synthesis)
│   ├── ixcom_xecompile.sh.tmpl   # Staged target 3: xeCompile (reusing impt.qel & comp.qel)
│   └── ixcom_multi.sh.tmpl       # Multi-step staged pipeline wrapper
```

## 4. R&D Roadmap (V6.0.0)

1. **Phase 1 (Completed)**: ICE Discrete compile (distributed compilation), `.kemurc` configuration mapping, automatic empty module replacement (`empty-map`, `delete-list`), csh environment switching.
2. **Phase 2 (Completed)**: ICE Runtime script modularization (`run.tcl`) and `.kemurc` dynamic target inheritance.
3. **Phase 3 (Completed)**: `keepnets` configuration, `target_run_scripts` injection, `dump_script` probe decoupling, `dump_mode = offline`, IXCOM `subsys` concurrent parsing.
4. **Phase 4 (Planned)**: ICE XEL Compile integration.
5. **Phase 5 (Planned)**: IXCOM Runtime Script debugging.

## 5. Design Principles (V6.0 Core)

- **Command-Visible:** Templates map exact EDA commands. E.g., `vavlog -work {{WORK}} -sv ...`
- **Value-Only Placeholders:** Option flags (`-work`, `-f`, `-sv`) are hardcoded. `{{VAR}}` used for values only.
- **Appended Passthrough:** `{{EXTRA_*_OPT}}` placed at command tail ("base + extra options").
- **Conditional Blocks:** `{{#VAR}}...{{/VAR}}` for template conditional logic.
- **Nested Parsing:** Recursive rendering for nested conditions.
- **Self-Documenting Templates:** Inline comments map to official manual references.
- **Dynamic Routing:** Environment variables (`$::env()`) injected via Hook to source target-specific scripts (e.g., `gen5_comp.qel`).
- **Look-ahead Parsing:** `Parser.pm` extracts target semantics (e.g., `pcie_gen5`) for dynamic `.kemurc` inheritance.

## 6. ADR (Architecture Decision Records)

| ADR | Decision | Reference |
|-----|------|------|
| ADR-014 | Use Hook + Templates over Generators | — |
| ADR-015 | ICE comp.qel includes delimiterRule + precompile | ICEComp.pdf line 3219 |
| ADR-016 | IXCOM ixcom excludes analysis options (-sv); handled by vlan | IXCOMComp.pdf §20 |
| ADR-017 | impt.qel uses refLib (capital L) | xecmdref.pdf §244 |
| ADR-018 | Decouple `empty.v` from Filelist: extracted `empty-map` to `.kemurc` to avoid Perl overwrite. | — |
| ADR-019 | Tcl Dynamic Routing: Export target modes (e.g., `PCIE_SEL`) via `Hook.pm` for Tcl conditional branching. | — |
| ADR-020 | Probe Decoupling: Use `dump_script` array to isolate probe loading from standard runtime scripts. | — |
| ADR-021 | Offline Waveform: `dump_mode = offline` decouples simulation from waveform extraction. | — |
| ADR-022 | Runtime Injection: `target_run_scripts` array in `.kemurc` for runtime script injection. | — |
| ADR-023 | Synthesis Fidelity: `keepnets` configuration prevents logic optimization dropouts. | — |
| ADR-024 | IXCOM Subsystem Concurrency: `subsys` array in `.kemurc` drives concurrent RTL parsing. | — |
| ADR-025 | IXCOM Unified Work Library: Eliminate multi-lib mapping (`-makelib`, `-libmaprc`) in favor of default tool `work` library. | — |
| ADR-026 | IXCOM Backend Script Reuse: Pass `impt.qel` and `comp.qel` via `-xecompile import=impt.qel -xecompile compile=comp.qel` into `ixcom -target xeCompile`. | xecmdref.pdf §1235 |
| ADR-027 | IXCOM Staged Compilation: Support single-step (`ixcom.sh`) and multi-step pipeline (`swmodel`, `hdlice`, `xecompile`) with `--act` stage dispatch. | compileIXCOM.pdf §305 |
