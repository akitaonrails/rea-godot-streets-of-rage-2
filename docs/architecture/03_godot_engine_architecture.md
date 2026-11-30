# Godot 4.7 1:1 Engine Architecture

## Design Principles

1. **Data-Driven from ROM Ground Truth**: All character physics, frame timings, hitboxes, enemy tiers/names, stage layouts, scroll locks, wave spawns, palettes, and sound IDs load from deterministic JSON/PNG/OGG/WAV assets extracted directly from `roms/streets_of_rage_2.gen`.
2. **Exact 2.5D `(X, Y, Z)` Belt-Scroller Coordinate Model**:
   - Logical space uses `pos_x` (horizontal stage axis, `16.16` fixed-point precision), `pos_z` (ground-lane depth from top sidewalk to bottom street curb), and `pos_y` (`>= 0`, altitude above the ground plane).
   - Screen projection:
     - Body sprite screen position: `(round(pos_x), round(pos_z - pos_y))`
     - Ground shadow position: `(round(pos_x), round(pos_z))`
     - Render order (`z_index`): `int(round(pos_z))` (matching VDP sprite link-list depth sorting at `0x001DAE`).
3. **Deterministic 60 Hz Fixed-Tick Simulation (`_physics_process`)**:
   - Every timer (animation frame duration, hitstop freeze, hitstun, knockdown ground-lie, wakeup invulnerability, blitz double-tap window, stage clock) counts **exact integer 60 Hz frames**, never variable wall-clock floats, enabling deterministic single-frame stepping through `godot_game_time`.

---

## Module Map (`src/` & `scenes/`)

```text
src/
├── core/
│   ├── fixed_math.gd          # 16.16 fixed-point helpers & deterministic RNG (M68k PRNG)
│   ├── input_buffer.gd        # P1/P2 Mega Drive 3/6-button joypad + double-tap & B+C buffers
│   ├── asset_registry.gd      # Caches character/enemy/stage/audio manifests & SpriteFrames
│   └── game_session.gd        # Master mode state machine ($FFFC02 equivalent), scores, lives, options
├── shaders/
│   ├── palette_swap.gdshader  # 16-color VDP CRAM LUT swapper + hit/boss flash
│   └── scanline_hscroll.gdshader # Per-scanline Mega Drive HScroll floor perspective
├── combat/
│   └── combat_resolver.gd     # 2.5D (X, Y, Z) hitbox vs hurtbox, grab locking, throws, difficulty scaling
├── entities/
│   ├── entity_25d.gd          # Base 2.5D kinematic/physics body, shadow, palette shader, hitstop
│   ├── player_fighter.gd      # Axel, Blaze, Max, Skate full state machine & movesets
│   ├── enemy_fighter.gd       # Common enemies & sub-bosses flanking/spacing/attack AI
│   ├── boss_fighter.gd        # Boss-specific routines (Barbon, Jet, Zamza, Abadede, R.Bear, Shiva, Mr.X)
│   ├── world_prop.gd          # Breakable containers (drums, booths, barriers, tables)
│   ├── weapon_pickup.gd       # Ground/thrown weapons & healing/score pickups
│   └── visual_fx.gd           # Hit sparks, dust puffs, explosions, knockouts
├── stages/
│   └── stage_controller.gd    # Plane B / Plane A Low / Plane A High, Z-bounds, camera locks, wave spawner
├── audio/
│   └── sound_driver.gd        # Sound ID dispatcher, BGM loop_offset player, SFX/Voice priority channels
└── ui/
    ├── arcade_hud.gd          # P1/P2 lifebars, multi-layer boss lifebar + stars, enemy bar, timer, GO!
    └── game_menus.gd          # SEGA -> Intro -> Title -> Menu -> Options -> Char Select -> Stage Clear -> Ranking
```
