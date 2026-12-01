# Parity Status Scoreboard — Streets of Rage 2 (Option 3B: Pure GDScript + libretro RAM/VDP Oracle)

- **Target ROM**: `Streets of Rage 2 (USA)` (`GM MK-1054 -00`)
- **ROM SHA-256**: `4a314edbfee92282850fe95c4c764921916efd9d3c2277fdec2581279b1369b1`
- **Runtime Mode**: **Option 3B** — 100% Pure GDScript runtime (`0` C/GDExtension runtime dependencies) verified in lockstep against `tools/.cache/md_oracle` (`genesis_plus_gx_libretro.so`).

## Gate Summary

| Gate | Command | Current Result |
|---|---|---|
| Anti-Drift Static Audit | `python3 tools/audit/check_no_drift.py --sim-dir src --diff-test-dir tests/differential --no-sprite-rotation` | **PASS (`0` violations)** |
| Python Extractor & ROM Suite | `python3 -m unittest discover -s tools/tests` | **PASS** |
| Godot Unit + Differential Suite | `GODOT_MCP_DISABLE_SERVER=1 godot --headless --path . -s res://tests/run_tests.gd` | **PASS** |
| Differential Oracle Traces | `python3 tests/differential/run_lockstep.py` | **M0 Harness Online (`1` hardware trace captured)** |

## Routine & Milestone Progress (`docs/function-map.json`)

| Milestone | Scope | Status |
|---|---|---|
| **M0** | Guardrails (`AGENTS.md`), `check_no_drift.py` (`0` violations), `md_oracle` RAM+VDP tracer, discrete VDP weapon poses (`0x01101A`/`0x011024`), differential runner | **COMPLETE** |
| **M1** | Verbatim `0x00910C` stage loader, `$FC2C` 2D chunk grids, `$FFFCD0` scroll quotas, `$FCD6` BCD timer waves, `$FCCA` props across all 8 stages (27 sub-areas) | **NEXT** |
| **M2** | 4-Hero (`Max`, `Axel`, `Blaze`, `Skate`) state machines, exact 5f/3f jump squats, grabs/vaults/throws, weapon combat & damage in 0-frame divergence lockstep | **PENDING** |
| **M3** | All 21 Enemy & Boss M68000 state machines (`0x00DE00` jump table) replacing pooled `enemy_ai.gd`, verified per class against `md_oracle` traces | **PENDING** |

## Routine Status Breakdown

- `oracle_trace_verified`: **1** / 20 carved routine groups
- `implemented`: **3** / 20 carved routine groups
- `partial`: **15** / 20 carved routine groups
- `stub`: **1** / 20 carved routine groups (`enemy_boss_ai_21classes`, scheduled for M3)
