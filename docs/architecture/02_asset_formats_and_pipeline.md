# Asset Formats & Extraction Pipeline Specification

## Goal

Convert *Streets of Rage 2* (`GM MK-1054 -00`, 2 MiB Sega Mega Drive / Genesis ROM) raw hardware data into **clean, human-inspectable, idiomatic Godot 4.7 resources** while preserving **100% 1:1 visual, timing, palette, and audio accuracy**.

---

## Summary Matrix: Original Hardware vs. Optimal Godot 4.7 Format

| Asset Category | Original Mega Drive Format in ROM | Chosen Godot 4.7 Runtime Format | Archival / Reference Format (`docs/` & `assets/.../reference/`) | Why This Format Is Optimal |
|---|---|---|---|---|
| **Character, Enemy, Weapon & FX Sprites** | 4bpp planar 8×8 VDP tiles (uncompressed or Nemesis / custom SoR2 RLE-LZ compressed) + Multi-piece VDP Sprite Mappings + DPLCs | **Lossless RGBA8 `.png`** (per-frame & organized sprite sheets, `Nearest` filter, Lossless import) **+ R8 Palette-Index `.png` + CRAM LUT `.gdshader`** | JSON sprite mapping manifests (`docs/mappings/`) linking ROM offsets, DPLC tables, tile counts, and pivot `(x, y)` | RGBA8 PNGs are visually inspectable in any viewer and Godot's SpriteFrames editor; pairing with an indexed palette LUT shader reproduces all P2 colors, enemy tier palette swaps (e.g., Galsia / BT / Myers), boss low-HP flashes, and stage lighting with **1× sprite storage instead of 8× duplicates**. |
| **Animations & Hitboxes** | M68k frame script tables (duration in 60 Hz VBlanks, sprite mapping pointer, hitbox ID, hurtbox ID, velocity deltas) | **`SpriteFrames` (`.tres`) + Custom `FighterAnimLibrary` / `FrameData` (`.tres`)** | Markdown & JSON frame-data tables (`docs/mappings/hitboxes.md`) | Separates visual playback (`AnimatedSprite2D`) from deterministic 60 Hz fixed-tick combat state, active hitbox frames, hurtboxes, and grab offsets. |
| **Palettes** | VDP CRAM 9-bit RGB (`0000BBB0GGG0RRR0`, 4 lines × 16 colors; index `0` = transparent) | **`16×1` RGBA8 `ImageTexture` `.png` strips** + JSON palette definitions | Raw `.pal` + hex swatch tables in `docs/mappings/palettes.md` | Exact hardware nonlinear 3-bit DAC ramp (`0, 52, 87, 116, 144, 172, 206, 255`) preserved in a tiny `16×1` texture sampled with `filter_nearest` in `palette_swap.gdshader`. |
| **Backgrounds, Tilesets & Parallax** | 8×8 VDP tiles → 16×16 / 128×128 blocks → Plane A (FG) & Plane B (BG) + VDP HScroll (per-tile / per-scanline) & VScroll + CRAM cycling | **Lossless `.png` Tilesets + `TileSet` / `TileMapLayer` + `Parallax2D` + Scanline HScroll `.gdshader`** | Full-stage stitched Plane A / Plane B `.png` panoramas for visual verification | Native Godot 4.3+ `TileMapLayer` + `Parallax2D` handles camera scrolling cleanly, while a lightweight CanvasItem shader reproduces per-scanline Mega Drive floor perspective and water/neon palette cycling. |
| **Music (BGM)** | Yuzo Koshiro / Ancient custom Z80/68k MML/SMPS driver driving **YM2612 (6-ch 4-op FM)** + **SN76489 (4-ch PSG)** + **Z80 8-bit DAC drums** | **High-bitrate `AudioStreamOggVorbis` (`.ogg`, q9)** synthesized directly from the ROM via cycle-accurate **Nuked-OPN2 (YM2612) + SN76489 + Z80** with **exact sample-accurate `loop = true` & `loop_offset`** | **`.vgm`** register captures + **`.mid`** note/tempo transcriptions + **`.dmp`/`.ins`** 4-op FM instrument patches in `assets/audio/reference/` | **Why NOT `.mid` for playback:** MIDI stores notes only and discards YM2612 4-operator FM synthesis registers (`ALG`, `FB`, `TL`, `AR`, `D1R`, `D2R`, `RR`, `SSG-EG`), PSG noise, and Koshiro's custom Z80 DAC percussion—making MIDI sound like generic piano/GM synth. Rendering from the ROM via cycle-accurate YM2612 emulation into `.ogg` with exact `loop_offset` gives **100% hardware-identical FM sound**, seamless infinite loops, tiny size, and zero cross-platform native plugin fragility—while `.mid` + `.vgm` + `.dmp` are still exported for musical analysis! |
| **SFX & Character Voices** | Z80 8-bit PCM DAC samples (*"Grand Upper!"*, punches, pipe hit, KO scream) + FM/PSG synthesized SFX | **Uncompressed 16-bit PCM `AudioStreamWAV` (`.wav`)** routed through `SFX` & `Voice` AudioBuses with priority channel-stealing | Raw 8-bit PCM `.wav` dumps + sound ID trigger table (`docs/mappings/audio_map.md`) | `.wav` has **zero decompression latency** on frame-1 impact/hitstop and reproduces authentic Mega Drive voice/SFX priority interruption rules. |
| **UI & Bitmap Fonts** | 8×8 4bpp HUD tiles (Window/Sprite plane: yellow/red health bars, `1UP`, timer digits, character portraits, menu fonts) | **Lossless `.png` atlases + Godot `FontFile` (image bitmap font) / `AtlasTexture`** | Font glyph & HUD coordinate map (`docs/mappings/ui_hud.md`) | Crisp pixel-exact HUD at `320×224` with zero subpixel anti-aliasing. |

---

## Detailed Design Notes

### 1. Mega Drive CRAM Color Ramp Accuracy
Mega Drive VDP colors use 3 bits per channel (`0..7`). Simple linear scaling (`v * 36`) makes Mega Drive games look washed out or overly dark compared to real hardware. Real YM7101 VDP analog DAC output follows a measured non-linear curve (`[0, 52, 87, 116, 144, 172, 206, 255]`). Our extractor uses the exact hardware DAC lookup table for both default RGBA `.png` renders and `16×1` CRAM LUT strips.

### 2. Coordinate Space & 2.5D Belt-Scroller Depth Mapping
*Streets of Rage 2* operates in a `320×224` viewport with **3D logical coordinates `(X, Y_altitude, Z_depth)`** projected onto 2D screen space:
- `screen_x = round(world_x - camera_x)`
- `screen_y = round(world_z - world_y)` (where `world_z` is ground-plane depth/vertical lane, and `world_y >= 0` is height above ground during jumps/juggles, while shadows draw at `(world_x, world_z)`).
- Draw sorting (`z_index` / `y_sort_enabled`) orders all entities strictly by their ground `world_z` coordinate, matching VDP sprite link-list sorting in the original M68k engine.

### 3. Directory Organization in `assets/`
```text
assets/
├── palettes/
│   ├── characters/          # Axel, Blaze, Max, Skate (P1 & P2 CRAM LUT PNGs + JSON)
│   ├── enemies/             # Tiered enemy palette swaps (Galsia, Donovan, Signal, Electra, Bosses...)
│   └── stages/              # Stage 1-8 base & animated CRAM lines
├── sprites/
│   ├── characters/          # axel/, blaze/, max/, skate/ (frames/*.png, sheet.png, frames.tres, data.tres)
│   ├── enemies/             # galsia/, donovan/, signal/, electra/, big_ben/, barbon/, zamza/, mr_x/, ...
│   ├── weapons/             # knife, pipe, katana, kunai, grenade, pepper...
│   ├── items/               # apple, chicken, gold_bar, money_bag, 1up...
│   └── fx/                  # hit_sparks, dust, explosions, shadows...
├── stages/
│   ├── stage_1/ .. stage_8/ # tilesets/*.png, plane_a_ref.png, plane_b_ref.png, stage_X.tscn
├── ui/
│   ├── fonts/               # 8x8 & 8x16 arcade bitmap fonts
│   ├── hud/                 # portraits, lifebar frames, timer digits, GO! arrow
│   └── menus/               # title screen, character select, options, stage clear, ending
└── audio/
    ├── bgm/                 # loop-accurate .ogg tracks (01_go_straight.ogg, ...)
    ├── sfx/                 # zero-latency .wav FM/PSG sound effects
    ├── voices/              # zero-latency .wav Z80 DAC voice & percussion samples
    └── reference/           # archival .vgm, .mid, and .dmp/.ins YM2612 FM patches
```
