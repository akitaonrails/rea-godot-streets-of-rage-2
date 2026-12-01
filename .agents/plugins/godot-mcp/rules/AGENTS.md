# Godot MCP & Streets of Rage 2 Strict 1:1 Workspace Rules

Follow root [AGENTS.md](../../../../AGENTS.md) at all times (Option 3B: 100% Pure GDScript + Verbatim ROM Tables + Mandatory `md_oracle` RAM Lockstep):
- **Base Resolution & Tick Rate**: Always preserve `320x224` base viewport (4x integer window `1280x896`), `Nearest` texture filtering (`default_texture_filter=0`), and `60 Hz` fixed tick (`1/60s` frame logic).
- **Live Editor / Runtime Control**: Prefer `godot-mcp` tools when a Godot 4.7 editor instance has this project open on `127.0.0.1:6550`.
- **Headless CLI Runs**: Always prefix headless Godot CLI invocations with `GODOT_MCP_DISABLE_SERVER=1`.
- **ROM Copyright Hygiene**: Never commit `.gen`, `.md`, `.bin` ROM images or `.state` dumps containing ROM banks.
- **Anti-Drift & Differential Lockstep Gates**: Zero prose-intermediary coding, zero VDP sprite rotation, zero wall-clock/host-RNG in `src/`, zero synthetic stage/trigger formulas, and zero tautological parity tests. Every commit must pass `python3 tools/audit/check_no_drift.py --sim-dir src --diff-test-dir tests/differential --no-sprite-rotation`, `python3 -m unittest discover -s tools/tests`, and `GODOT_MCP_DISABLE_SERVER=1 godot --headless --path . -s res://tests/run_tests.gd`.
