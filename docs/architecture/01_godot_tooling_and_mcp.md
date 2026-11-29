# Godot 4.7 Tooling & MCP Integration Guide

## Overview

This repository targets **Godot Engine 4.7.2 (`gl_compatibility`, 320×224 integer-scaled @ 60 Hz)** and combines **two complementary control planes** so AI coding agents can both interactively drive the live Godot editor/runtime and run fast deterministic batch tests headlessly:

1. **Live Editor & Deterministic Runtime MCP (`@satelliteoflove/godot-mcp` v4.3.0)**
2. **Headless CLI Verification & Frame-Runner (`godot --headless`)**

---

## 1. MCP Server Selection Research

We evaluated the top active Godot 4 MCP ecosystems as of late 2026:

| Project | Architecture | Tool Count | Strengths | Tradeoffs for 1:1 SoR2 |
|---|---|---|---|---|
| **`@satelliteoflove/godot-mcp` (Selected)** | Node.js stdio MCP ↔ GDScript WebSocket EditorPlugin + `MCPGameBridge` Autoload (`127.0.0.1:6550`) | **21 tools / 86 actions** | Built specifically for **deterministic agent verification**: `godot_game_time` freezes the clock and steps exact frame slices or `step_until` predicates with inputs riding inside the window; `godot_runtime_state` dumps entity positions/velocities/states as JSON; `godot_input` injects frame-accurate joypad/action combos; `godot_exec` runs live GDScript; `godot_editor_read` takes editor & game screenshots; `godot_tilemap_*` & `godot_animation_*` handle binary scene data; compact schema footprint. | Intentionally leaves plain `.gd`/`.tscn` text creation to standard file tools rather than duplicating file CRUD. |
| `tugcantopaloglu/godot-mcp` | Node.js stdio MCP + TCP runtime + headless scripts | 159 tools | Broad CRUD coverage, Godot 4.7 export generators, C# scaffolding. | 159 tool schemas consume large context budgets; lacks `godot_game_time` deterministic freeze/step-until loop. |
| `yurineko73/Godot-MCP-Native` | Pure GDScript HTTP MCP server inside Godot + `gdmcp` CLI | 155 tools | Zero Node dependency; nice `gdmcp` CLI. | Server dies whenever the Godot editor restarts or switches scenes during crash recovery; 155 schemas if connected directly over MCP. |
| `Coding-Solo/godot-mcp` | Node.js stdio MCP + headless CLI wrappers | ~20 tools | Original popular baseline (6.8k+ stars). | Basic scene/launch control only; no deterministic frame-stepping, input injection, or runtime state digests. |

### Why `@satelliteoflove/godot-mcp` Wins for Streets of Rage 2
*Streets of Rage 2* is a **frame-exact 60 Hz arcade beat-'em-up**: jab hitstun, blitz cancel windows (`→ → B`), invincibility frames (`i-frames`), hitstop freeze frames, and throw arcs happen on exact `1/60s` (`16.667 ms`) boundaries. With `godot_game_time` (`frozen=true`, `step`, `step_until`) + `godot_input` + `godot_runtime_state`, the agent can boot a combat test scene frozen at frame 0, inject `→, wait 2 frames, → + Attack`, step frame-by-frame, and assert exact pixel coordinates, `Z`-depth, velocity, animation frame, and HP deduction against the reverse-engineered Motorola 68000 logic.

---

## 2. Installed Configuration in This Repo

- **Godot Editor Plugin**: [`addons/godot_mcp/`](file:///home/akitaonrails/Projects/rea-godot-streets-of-rage-2/addons/godot_mcp/plugin.cfg) (enabled in [`project.godot`](file:///home/akitaonrails/Projects/rea-godot-streets-of-rage-2/project.godot), listening on `127.0.0.1:6550`).
- **Runtime Autoload**: `MCPGameBridge` (`res://addons/godot_mcp/game_bridge/mcp_game_bridge.gd`) automatically registered in [`project.godot`](file:///home/akitaonrails/Projects/rea-godot-streets-of-rage-2/project.godot).
- **Local MCP Binary**: `tools/godot-mcp-server/node_modules/.bin/godot-mcp` (pinned to `@satelliteoflove/godot-mcp@4.3.0`, isolated from Godot scanning via `tools/.gdignore`).
- **Antigravity Workspace Plugin**: [`.agents/plugins/godot-mcp/mcp_config.json`](file:///home/akitaonrails/Projects/rea-godot-streets-of-rage-2/.agents/plugins/godot-mcp/mcp_config.json).

---

## 3. Headless CLI Verification & Port Hygiene

When the live Godot editor is open, it holds `127.0.0.1:6550`. Whenever running one-shot headless Godot commands (imports, script syntax checks, deterministic physics test suites, or `--write-movie` frame renders), **always set `GODOT_MCP_DISABLE_SERVER=1`** so the headless instance does not attempt to bind port `6550`:

```bash
# Re-import new extracted PNG/OGG/WAV assets headlessly
GODOT_MCP_DISABLE_SERVER=1 godot --headless --import --path .

# Run deterministic headless test suite
GODOT_MCP_DISABLE_SERVER=1 godot --headless --path . -s res://tests/run_tests.gd

# Render exact 60 FPS deterministic PNG frame sequence of a scenario
GODOT_MCP_DISABLE_SERVER=1 godot --path . --fixed-fps 60 --write-movie /tmp/sor2_verify.png --quit-after 180
```
