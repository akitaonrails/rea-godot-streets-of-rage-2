# Stages (Rounds 1–8), Tilemaps, Parallax & Wave Spawn Reference

Extracted deterministically from `roms/streets_of_rage_2.gen` by [`tools/extract_stages.py`](file:///home/akitaonrails/Projects/rea-godot-streets-of-rage-2/tools/extract_stages.py) into `assets/stages/stage_1..stage_8/` and [`assets/stages/stages_manifest.json`](file:///home/akitaonrails/Projects/rea-godot-streets-of-rage-2/assets/stages/stages_manifest.json).

---

## 1. Stage Loader Architecture (`0x00910C`)

| ROM Table | Purpose | Target Buffer |
|---|---|---|
| `0x0094B2` | Plane A (foreground) compressed 4bpp tiles (`0x0030C0`) | VRAM `0x0000` (up to `384` tiles) |
| `0x0095E0` | Plane B (parallax background) compressed 4bpp tiles (`0x0030C0`) | VRAM `0x2300` (tile `0x118`, up to `104` tiles) |
| `0x00970E` | Compressed `32×32`-tile (`256×256`px) chunk bank (`0x0030C0`) | Work RAM `$FF0000` (`0x800` bytes/chunk, indexed via `0x004092`) |
| `0x003DE4` | Per-section Foreground (1.0×) chunk ID sequences | Plane A (`P=0` behind sprites, `P=1` in front of sprites) |
| `0x003DF6` | Per-section Parallax Background chunk ID sequences | Plane B (`0.5×` horizontal parallax) |
| `0x009384` | Per-section 4-byte flags (`en_m0`, `en_m1`, `scroll_mode | prio`, `swap_planes`) | Stage renderer state |
| `0x00983C` | Per-section Stage CRAM Lines 2 & 3 (`32` words = `64` bytes) | VDP CRAM `0x40..0x7F` |
| `0x0098DC` | Per-section BGM Track ID table | Sound Driver (`0x040008`) |
| `0x1EF49C` | Scene Scripts (VRAM patches, CRAM patches, enemy streams `fcd2`/`fcd6`, prop stream `fcca`) | Gameplay spawners |

---

## 2. Output Layout per Playable Area (`assets/stages/stage_<1..8>/area_<N>/`)

- `plane_b.png` — Parallax background layer (`RGBA8`, `Nearest`)
- `plane_a_low.png` — Walkable foreground street/walls (`VDP P=0`, rendered behind entities)
- `plane_a_high.png` — Foreground overlapping architecture (`VDP P=1`, rendered in front of entities)
- `preview_composite.png` — Composited backdrop + Plane B + Plane A Low + Plane A High preview
- `stage_meta.json` — Exact pixel width, parallax ratio, backdrop RGBA, walkable `(z_min, z_max)` bounds, derived `camera_locks_x`, `props`, and ROM-extracted `enemies` wave spawns (`rom_eid`, HUD `name`, `trigger_x`, `spawn_x`, `spawn_z`, `tier`, `hp_segments_raw`).
