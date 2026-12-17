# kemu Project Coding Guide (V4.0.0)

## 1. Design Philosophy
- **Template-First:** EDA scripts live as `.tmpl` files under `templates/`. Hook.pm handles `{{VAR}}` substitution. EDA engineers modify templates without Perl.
- **Cadence-Verified:** All 16 templates verified against WXE 24.05 manuals (xecmdref.pdf, ICEComp.pdf, IXCOMComp.pdf).
- **Zero-Config:** Regex-driven parsing of `--cfg` string.
- **POSIX Compliance:** `-` short flags, `--` long flags.

## 2. Code Structure
```
kemu/
├── bin/kemu              # CLI entry
├── lib/Kemu/
│   ├── Parser.pm         # --cfg regex decoder
│   ├── Hook.pm           # Template engine + {{VAR}} injector
│   ├── Executor.pm       # Task dispatcher base
│   ├── Executor/ICE.pm   # ICE: syn→impt→comp
│   └── Executor/IXCOM.pm    # IXCOM: analyze→ixcom or xrun
└── templates/
    ├── ice/  (6 tmpl)    # ICE QEL/Shell/TCL
    └── ixcom/   (10 tmpl)   # IXCOM QEL/Shell/TCL
```

## 3. Data Flow
1. **CLI:** GetOptions → `.kemurc` load → subcommand routing
2. **Parser:** `--cfg` → targets[] + runtime{}
3. **Hook:** Build context (`_build_context`) → read `.tmpl` → `{{VAR}}` replace → write script
4. **Executor:** `_dispatch()` → `xeCompile`/`bash`/`xrun`/`bsub`

## 4. Template Modification

To change an EDA command, edit the `.tmpl` directly:
1. Find template under `templates/`
2. Edit — it's plain QEL/Shell/TCL with `{{VAR}}`
3. Verify: `kemu build ice -c test -f filelist.f --dry-run --debug`
4. No `lint.sh` needed for template-only changes

## 5. Adding a Template Variable
1. Add `{{NEW_VAR}}` in `.tmpl`
2. Add to Hook.pm `_build_context()`:
   ```perl
   $ctx->{NEW_VAR} = $opts->{opt} || 'default';
   ```
   For conditional blocks, create `_mk_new_var()` returning final string (no `{{}}` nesting).
3. `./lint.sh` → `--dry-run`

## 6. Key Design Rules
- **Block variables:** `_mk_xxx()` returns final string, no `{{}}` inside
- **Empty = absent:** Condition fails → block = `""` → naturally disappears in template
- **Analyzer options:** `-sv` on vlan (analyze.sh), not ixcom in multi-step (IXCOMComp.pdf §20)
- **Command names:** `refLib` not `reflib` (xecmdref.pdf §244)
