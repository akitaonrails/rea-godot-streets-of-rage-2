# AGENTS.md — Strict 1:1 Editable Engine Port (Option 3B: Pure GDScript + libretro RAM Lockstep)

This file governs every AI coding agent working in `rea-godot-streets-of-rage-2`. `CLAUDE.md` points here.
Read `docs/STATUS.md`, `docs/binary-manifest.json`, `docs/ram-map.json`, and `docs/function-map.json` before any work.

---

## 1. Non-Negotiable Copyright, Display & Tooling Rules

- **ROM Copyright Hygiene**: Never commit `.gen`, `.md`, or `.bin` ROM images or emulator `.state` files containing copyrighted ROM banks (`roms/` and `tools/.cache/` stay gitignored). Extractors and oracle scripts read the user's legal dump (`roms/streets_of_rage_2.gen`, verified against `docs/binary-manifest.json` SHA-256).
- **Base Resolution & Tick Rate**: Preserve `320x224` base viewport (`1280x896` 4x integer window), `Nearest` texture filtering (`default_texture_filter=0`), and deterministic `60 Hz` fixed tick (`1/60s` frame logic).
- **Headless CLI Runs**: Always prefix headless Godot CLI invocations with `GODOT_MCP_DISABLE_SERVER=1` so one-shot imports and test runners never collide with the live editor's MCP WebSocket port (`6550`).

---

## 2. Seven Hard Anti-Drift Laws (Zero Guessing Allowed)

1. **No Prose-Intermediary Coding**:
   - Never summarize M68000 assembly into prose markdown (`docs/re/*.md`) and write GDScript from those summaries.
   - Code directly from raw M68000 disassembly (verifying signed vs. unsigned condition codes `bcc`/`bcs` vs `bge`/`blt`, exact bitshifts, and `16.16` fixed-point math) and verbatim ROM data tables.
2. **Complete Routine Spans Only (No Tail Truncation)**:
   - Every routine in `docs/function-map.json` has an inclusive `[start..end]` byte range. Never mark an item `oracle_trace_verified` while omitting secondary branches or state tails; unimplemented byte ranges must stay listed in `unimplemented_ranges`.
3. **Zero Hand-Typed Tables & Zero Heuristic Extractors**:
   - Extract all sprites, palettes, hitboxes, discrete weapon frames + `(dx, dy, frame_id, flip)` hand-attachment tables, stage maps, scroll locks, walkable bounds, and spawn streams deterministically via `tools/`.
   - **Forbidden in extractors**: synthetic trigger spacing (`rank / count * width`), BCD-times-magic-pixel hacks (`(0x99 - t_sec) * 6`), silent coordinate clamping (`z if a <= z <= b else 176`), or unverified Stage-1 crops.
4. **No "Provenance Theater"**:
   - Never place `@rom 0xXXXXXX` above invented constants, float heuristics, or hardware-impossible operations (such as rotating sprites on the Mega Drive VDP, which has zero sprite-rotation hardware). Every `@rom 0xSTART..0xEND` annotation must trace to verified instructions/bytes and an oracle test.
5. **Deterministic Fixed-Point & Integer-Tick Core**:
   - Simulation files (`src/core/`, `src/combat/`, `src/entities/`, `src/stages/`) **must never call** `Time.get_ticks_msec()`, host `float delta`, engine physics (`move_and_slide`), or host `randf()`. Step logic on integer `60 Hz` ticks with hardware-exact fixed-point math and the ROM's exact PRNG.
6. **General Binary Mechanisms First — No Screenshot Whack-a-Mole**:
   - Never add `if stage_num == 1:` or pooled `match enemy_slug:` band-aids to patch one screenshot. Reverse-engineer the ROM's general dispatcher/table format (`0x00910C` stage loader, `0x1EF49C` scene scripts, `0x00DE00` AI jump table) so all 8 stages and all 21 enemy/boss classes run from their real M68000 state machines and data tables.
7. **Mandatory Differential Oracle — Tautological Parity Tests Are Banned**:
   - Self-referential assertions (`jack.ai_cooldown >= 60`, `weapon.offset == Vector2(-6, -4)`) are **banned** as parity proofs. Engine/UI plumbing tests live in `tests/unit/`; every gameplay, stage, combat, grab, weapon, and AI parity test lives in `tests/differential/` and compares headless Godot state directly against `.oracle.jsonl` / `.oracle.ppm` artifacts generated from `md_oracle` (`genesis_plus_gx_libretro.so`).

---

## 3. Definition of Done for Every Commit

Before committing:
1. `python3 tools/audit/check_no_drift.py --sim-dir src --diff-test-dir tests/differential --no-sprite-rotation` exits `0` (`0` violations).
2. `python3 -m unittest discover -s tools/tests` passes (`0` failures).
3. `GODOT_MCP_DISABLE_SERVER=1 godot --headless --path . -s res://tests/run_tests.gd` passes (`tests/unit/` + `tests/differential/`, `0` failures).
4. `python3 tests/differential/run_lockstep.py` passes (`0` frame divergences on all registered traces).
5. Update `docs/function-map.json` and `docs/STATUS.md` with objective byte and trace counters.
