# Streets of Rage 2 — 1:1 Reverse-Engineered Godot 4.7 Reimplementation

A clean-room **Godot 4.7.2** reimplementation of Sega's *Streets of Rage 2* (Mega Drive / Genesis, USA Retail `GM MK-1054 -00`), driven by deterministic M68000 / VDP / Z80 reverse engineering and a headless Mega Drive hardware oracle.

- **Native Resolution**: `320×224` (H40 × V28 Mega Drive viewport, `1280×896` 4× integer window, `Nearest` pixel filtering)
- **Simulation**: Deterministic `60 Hz` fixed-tick (`1/60s`) 2.5D combat engine
- **Audio**: All 27 BGM tracks & 22 SFX captured from real YM2612 + SN76489 + Z80 PCM hardware emulation
- **Automated Regression Suite**: **56/56 passing tests** (`42` Godot headless GDScript tests + `14` Python ROM/asset integrity tests)

---

## Screenshots (Live Godot 4.7.2)

| Title Screen (Authentic ROM Art) | Character Select (`SELECT PLAYER`) |
| :---: | :---: |
| ![Title Screen](docs/screenshots/01_title_screen.png) | ![Character Select](docs/screenshots/02_char_select.png) |

| Round 1: Downtown (VDP Foreground Fence & Galsias) | Round 1: Inside the Bar (Pillars & Light Cones) |
| :---: | :---: |
| ![Round 1 Downtown](docs/screenshots/03_round1_downtown.png) | ![Round 1 Bar](docs/screenshots/04_round1_bar.png) |

| Round 2: Bridge (VDP P=1 Sprite Priority & Skyline) | Authentic Sega Stage Clear Screen |
| :---: | :---: |
| ![Round 2 Bridge](docs/screenshots/05_round2_bridge.png) | ![Stage Clear](docs/screenshots/06_stage_clear.png) |

---

## Reverse-Engineering Process

Instead of eyeballing values or hand-recreating assets, every subsystem is extracted or verified directly against the retail USA Mega Drive ROM (`GM MK-1054 -00`, SHA-1 `8b656eec9692d88bbbb84787142aa732b44ce0be`):

1. **M68000 Code & Table Extraction (`tools/`)**:
   - Decodes LZ-compressed VDP tile banks (`0x0094B2` Plane A, `0x0095E0` Plane B), `32×32`-tile chunk banks (`0x00970E`), exact pointer-bounded FG/BG chunk sequences (`0x003DE4` / `0x003DF6`), CRAM palettes (`0x00A5E0`, `0x00983C`), and scene scripts (`0x1EF49C`) for enemy waves and breakable props.
   - Extracts all 4 playable heroes, all 21 enemy/boss classes (including 12-byte DMA sprites such as Mr. X), weapons, items, and stage props directly from ROM sprite & animation tables.
2. **Hardware Audio & Visual Oracle (`tools/extract_audio/md_oracle.c`)**:
   - A headless C harness driving `genesis_plus_gx_libretro.so` runs the ROM's own Sound Test to record all 27 YM2612 + SN76489 + Z80 PCM music tracks (`.ogg`) and 22 sound effects (`.wav`), and captures ground-truth VDP frames for visual verification.
3. **ROM Provenance in Godot (`src/core/rom_provenance.gd`)**:
   - Every key ROM address, VDP hardware priority Z-index, visually verified Hero/Enemy animation ID, and stage hazard constant is centralized in `RomProvenance` and tagged inline with `@rom 0xXXXXXX` comments so parity adjustments trace directly back to the original cartridge.

---

## Current Progress & Parity Status

### Implemented & Verified
- **All 8 Rounds (27 Sub-Areas)**: Exact pointer-bounded ROM stage maps (`0` blank floor gaps), VDP priority splitting (`Plane B Low/High`, `Plane A Low/High`, `Sprites P=1`, and explicit overlays for Stage 1 fence, Bar light cones, and animated Rain), Stage 1 `3072×480` diagonal alley scrolling, Stage 6 beach wind, Stage 7 conveyor belt, and Stage 4/7/8 elevator vertical parallax.
- **All 4 Playable Heroes (Max, Axel, Blaze, Skate)**: Visually verified non-attack animations (`Idle`, `Walk`, `Victory`, `Vault`, `Grabs`, `Hitstun`, `Knockdown`, `Lying`, `Wakeup`, `Pickup`, `Squat/Dash`, `Jump`), 4-hit combo with turn-around cancel & finisher knockdown, Blitz (`→ → + B`), Skate continuous rollerblade dash, Neutral/Forward Specials (`A`), Back Attack (`B + C`), walk-in Front Grab + Knee/Throw/Vault (with vault/throw i-frames and instant walk-away release), and fist-anchored weapon carry/swing/throw/drop.
- **All 21 Enemy & Boss Classes**: Verified sprites & CRAM palettes (including Jack, Barbon, Zamza, Mr. X), ROM hitstun/knockdown/wakeup animations (`0x0C`, `0x10`/`0x12`, `0x14`, `0x16`, `0x18`), post-wakeup cooldowns, crowd/slot flanking AI (max 2 non-boss attackers rushing at once), and class-specific boss behaviors (Barbon/Shiva guard & counter-kick, Jack melee/knife-volley cooldown, Donovan/Zamza anti-air, Mr. X Thompson burst, Signal slide, Electra whip).
- **Arcade Shell & Controls**: Authentic ROM Title Screen, Main Menu (`1P`, `2P Co-op`, `2P Duel`, `Options`, `Ranking`), `SELECT PLAYER` with ROM portraits, pure-black Sega `STAGE CLEAR` screen, interactive Keyboard + Gamepad remapping with persistence, and `START` in-game pause.

### Ongoing Polish Toward Strict 1:1
- Fine-tuning frame-exact hit/grab/weapon feel across all 4 heroes and later stages (Stages 3–8).
- Auditing per-wave enemy spawn triggers, exact prop placements, and multi-stage boss patterns against live playthroughs.
- Expanding automated Godot regression coverage for every newly discovered parity delta.

---

## Getting Started

### Prerequisites
- **Godot 4.7.2+** (Linux / macOS / Windows)
- **Python 3.11+** with `Pillow` (only required if re-running ROM extraction scripts in `tools/`)
- **Legal ROM copy** (only required if re-running `tools/extract_*.py`): place your legally dumped USA retail ROM at `roms/streets_of_rage_2.gen` (gitignored — never committed).

### Running the Game
1. Open the project in **Godot 4.7.2+** (`project.godot`).
2. Press **Play** (`F5`) to launch `res://scenes/main.tscn`.

### Default Controls (Simultaneous Gamepad + Keyboard)

| Action | Gamepad | Keyboard (P1) |
| :--- | :--- | :--- |
| **Move** | D-Pad / Left Stick | Arrow Keys / WASD |
| **Attack / Pickup** | `A` / `X` (South / West) | `J` / `Z` |
| **Jump / Vault** | `B` (East) | `K` / `X` |
| **Special Attack** | `Y` (North) | `L` / `C` |
| **Pause** | `START` | `Enter` / `Esc` |
| **Skip Sub-Level (QA)** | `SELECT` / `BACK` | `F8` |

> All bindings can be remapped interactively in **OPTIONS → CONTROLS**.

### Running the Automated Test Suites
Always prefix headless Godot CLI invocations with `GODOT_MCP_DISABLE_SERVER=1` if the Godot editor is open:

```bash
# Python ROM & asset integrity tests (14 tests)
python3 -m unittest discover -s tools/tests -v

# Godot headless gameplay, AI, UI & regression tests (42 tests)
GODOT_MCP_DISABLE_SERVER=1 godot --headless --path . -s res://tests/run_tests.gd
```

### Automated Release Builds (Windows Portable EXE & Linux AppImage)
Pushing a version tag (`v*`) triggers [`.github/workflows/release.yml`](.github/workflows/release.yml), which runs the full Godot headless test suite and publishes:
- `StreetsOfRage2-<tag>-windows-x86_64-portable.exe` (single-file portable Windows executable with embedded PCK)
- `StreetsOfRage2-<tag>-linux-x86_64.AppImage` (self-contained Linux AppImage)
- `SHA256SUMS.txt`

```bash
git tag v0.1.0
git push origin v0.1.0
```
You can also trigger test builds manually anytime from the **Actions → Release Builds → Run workflow** button.

---

## Project Architecture

```text
├── project.godot                    # 320x224 viewport, 60 Hz tick, Nearest filter
├── scenes/main.tscn                 # Entry scene (GameMain)
├── src/
│   ├── core/
│   │   ├── rom_provenance.gd        # Single source of truth: ROM addresses, VDP Z-order, anim IDs
│   │   ├── asset_registry.gd        # Cached JSON & texture loader
│   │   ├── fixed_math.gd            # 16.16 fixed-point & 2.5D projection helpers
│   │   ├── game_session.gd          # Campaign state, score, lives, difficulty, high scores
│   │   ├── input_buffer.gd          # 60 Hz bitmask buffer (double-tap Blitz, B+C chord)
│   │   └── input_config.gd          # Keyboard + Gamepad polling & JSON persistence
│   ├── combat/
│   │   └── combat_resolver.gd       # Z-depth hitboxes, hitstop, friendly fire, HP scaling
│   ├── entities/
│   │   ├── entity_25d.gd            # Shared 2.5D physics, sprite playback, palette LUT swaps
│   │   ├── player_fighter.gd        # 4-hero state machine, grabs, weapons, combos
│   │   ├── enemy_fighter.gd         # 21-class enemy/boss state machine
│   │   ├── enemy_ai.gd              # Crowd/slot flanking, boss patterns, projectiles
│   │   ├── world_prop.gd            # Destructible street props (phone booths, cans, crates)
│   │   ├── pickup_item.gd           # Food, score, 1UP & weapon pickups
│   │   └── projectile.gd            # Thrown knives/weapons, bullets, fire, lasers
│   ├── stages/
│   │   ├── stage_controller.gd      # Wave spawner, scroll locks, combat dispatch, hazards
│   │   └── stage_vdp_renderer.gd    # VDP planes (Backdrop, Plane B/A Low & High, Overlays)
│   ├── ui/
│   │   ├── game_main.gd             # Arcade mode router, pause, SELECT sub-level skip
│   │   ├── menu_screens.gd          # Authentic Sega Title, Menu, Char Select, Stage Clear UI
│   │   └── arcade_hud.gd            # In-game P1/P2/Enemy HUD, timer, GO! arrow
│   └── audio/
│       └── sound_driver.gd          # 27 BGM + 22 SFX playback & pause control
├── tests/                           # Auto-discovered Godot headless test suite (test_00..test_09)
├── tools/                           # ROM extractors, Genesis-Plus-GX audio oracle & Python tests
└── docs/                            # RE notes, architecture docs & live screenshots
```

---

## How to Contribute

1. **ROM Copyright Hygiene**: Never commit `.gen`, `.md`, or `.bin` ROM images under `roms/`. Only commit clean-room code, documentation, and extractor scripts/derived data consistent with the repository layout.
2. **Zero Guessing — Cite ROM Provenance**: When adjusting gameplay physics, animations, VDP layering, or AI, verify against the ROM or headless oracle and annotate constants in [src/core/rom_provenance.gd](src/core/rom_provenance.gd) with `@rom 0xXXXXXX`.
3. **Preserve Core Hardware Targets**: Keep `320×224` base viewport, `Nearest` texture filtering (`default_texture_filter=0`), and `60 Hz` deterministic fixed-step logic.
4. **Add a Minimal Regression Test**: Every bug fix or feature PR must include a focused test in `tests/test_*.gd` (or `tools/tests/`) and pass both test suites (`python3 -m unittest discover -s tools/tests` and `GODOT_MCP_DISABLE_SERVER=1 godot --headless --path . -s res://tests/run_tests.gd`) with 0 failures before committing.
5. **Keep PRs Focused**: One parity fix, stage area, or subsystem per commit/PR with before/after screenshots for visual changes.
