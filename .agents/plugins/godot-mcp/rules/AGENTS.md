# Godot MCP & Streets of Rage 2 Workspace Rules

- **Base Resolution & Tick Rate**: Always preserve `320x224` base viewport (4x integer window `1280x896`), `Nearest` texture filtering (`default_texture_filter=0`), and `60 Hz` fixed tick (`1/60s` frame logic).
- **Live Editor / Runtime Control**: Prefer `godot-mcp` tools (`godot_game_time`, `godot_input`, `godot_runtime_state`, `godot_exec`, `godot_editor_read`) when a Godot 4.7 editor instance has this project open on `127.0.0.1:6550`.
- **Headless CLI Runs**: Always prefix headless Godot CLI invocations with `GODOT_MCP_DISABLE_SERVER=1` (e.g. `GODOT_MCP_DISABLE_SERVER=1 godot --headless ...`) so one-shot imports and test runners never collide with the live editor's MCP WebSocket port (`6550`).
- **ROM Copyright Hygiene**: Never commit `.gen`, `.md`, or `.bin` ROM images under `roms/`. Extracted assets and reverse-engineering docs belong in `assets/` and `docs/`.
