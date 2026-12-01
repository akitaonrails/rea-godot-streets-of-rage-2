# Parity Status Scoreboard — Streets of Rage 2 (Option 3B: Pure GDScript + libretro RAM/VDP Oracle)

- **Target ROM**: `Streets of Rage 2 (USA)` (`GM MK-1054 -00`)
- **ROM SHA-256**: `4a314edbfee92282850fe95c4c764921916efd9d3c2277fdec2581279b1369b1`
- **Runtime Mode**: **Option 3B** — 100% Pure GDScript runtime (`0` C/GDExtension runtime dependencies) driven by verbatim extracted ROM tables and verified in lockstep against `tools/.cache/md_oracle` (`genesis_plus_gx_libretro.so`).

## Gate Summary

| Gate | Command | Current Result |
|---|---|---|
| Anti-Drift Static Audit | `python3 tools/audit/check_no_drift.py --sim-dir src --diff-test-dir tests/differential --no-sprite-rotation` | **PASS (`0` violations)** |
| Python Extractor & ROM Suite | `python3 -m unittest discover -s tools/tests` | **PASS (`16/16` tests)** |
| Godot Unit + Differential Suite | `GODOT_MCP_DISABLE_SERVER=1 godot --headless --path . -s res://tests/run_tests.gd` | **PASS (`54/54` tests)** |
| Differential Oracle Traces | `python3 tests/differential/run_lockstep.py` | **PASS (`6/6` strict hardware traces, `0` frame divergences)** |

## Routine & Milestone Progress (`docs/function-map.json`)

| Milestone | Scope | Status |
|---|---|---|
| **M0** | Guardrails (`AGENTS.md`), `check_no_drift.py` (`0` violations), `md_oracle` RAM+VDP tracer, discrete VDP weapon poses (`0x01101A`/`0x011024`), differential runner | **COMPLETE** |
| **M1** | Verbatim `0x00910C` stage loader, `$FC2C` 2D chunk grids, `0x003996` scroll bounds, `0x00D890` floor walls, `$FCD2`/`$FCD6` waves (`609` spawns), `$FCCA` real prop sprites (`113` props / `35` sets) across all 8 stages (`26` hardware sub-areas) | **COMPLETE** |
| **M2** | 4-Hero (`Max`, `Axel`, `Blaze`, `Skate`) Q16.16 state machines, exact `5`f pre-jump + `3`f landing squats, `0x00561A`/`0x005692` grab snaps, zero-direction `C` vault, non-locking `8`f chain combos, discrete weapon throws | **COMPLETE** |
| **M3** | Shared M68000 AI core (`0x00EF90..0x00F6CE`, `$FFFCDA` LFSR PRNG) + all 18 enemy/boss AI modules (`0x011DB0..0x020BF0`, `21` classes, `32`-byte personality tables, verified `0x0048E6` hitboxes, discrete enemy weapons) | **COMPLETE** |
| **M4** | Hardware-recorded Mucom-MD (`0x040008`) YM2612+SN76489+Z80 PCM audio (`27` BGM `.ogg`, `37` hardware SFX `.wav`, `72` voice/PCM `.wav`) + exact per-hero Special/Blitz/Throw/KO routing | **COMPLETE** |

## Routine Status Breakdown

- `oracle_trace_verified`: **14** / 23 carved routine groups
- `implemented`: **9** / 23 carved routine groups
- `partial`: **0** / 23 carved routine groups
- `stub`: **0** / 23 carved routine groups
