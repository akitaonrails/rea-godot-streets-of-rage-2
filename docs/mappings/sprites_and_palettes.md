# VDP Sprites, CRAM Palettes & UI Mapping Reference

Extracted deterministically from `roms/streets_of_rage_2.gen` by [`tools/extract_sprites.py`](file:///home/akitaonrails/Projects/rea-godot-streets-of-rage-2/tools/extract_sprites.py).

---

## 1. Binary Formats Verified in ROM

### A. Streets of Rage 2 LZ/RLE Compression (`0x0030C0`)
- Multi-chunk stream: each chunk begins with a 16-bit little-endian byte length `chunk_len` (`chunk_end = chunk_start + chunk_len`), followed by commands until `pos == chunk_end`, followed by a 1-byte continuation flag (`0` = end of stream, nonzero = another chunk):
  - `cmd & 0x80`: LZ77 backreference — base length `((cmd >> 5) & 3) + 4`, distance `((cmd & 0x1F) << 8) | next_byte`; optionally extended by consecutive `0x60..0x7F` continuation bytes (`cmd & 0x1F` extra bytes each).
  - `cmd & 0x40`: RLE byte fill — count `(cmd & 0x3F) + 4` (extended to 12-bit when bit `4` is set), repeating the next byte.
  - Otherwise: Literal run — copies `cmd & 0x3F` bytes (extended to 13-bit when bit `5` is set).

### B. Master Animation Bank Table (`0x020EAC`) & VDP Sprite Mappings (`0x020D0E`)
- `u32 bank_ptr = ROM[0x020EAC + rom_eid * 2]`
- `s16 rel = ROM[bank_ptr + anim_id]` → `anim_script = bank_ptr + anim_id + rel`
- Animation script begins with `u16 frame_count`, followed by `frame_count` records:
  - **DMA Mode (`$1E & 0x80`, 12 bytes/frame)**: `u16 duration, u32 map_ptr, u16 reg95, u16 reg96, u16 reg97` (VDP DMA source byte offset `= ((r97 << 16) | (r96 << 8) | r95) << 1`).
  - **VRAM-Resident Mode (`$1E & 0x80 == 0`, 6 bytes/frame)**: `u16 duration, u32 map_ptr` (indexed into 64 KiB VDP VRAM relative to entity `vram_base`).
- Sprite mapping at `map_ptr`: `u16 piece_count - 1`, `u32 dma_len_or_zero`, followed by `piece_count` 6-byte pieces:
  - `[s8 x_right, s8 x_left, s8 y_off, u8 vdp_size, u16 tile_attr]`
  - Multi-tile VDP sprite pieces (`((vdp_size >> 2) & 3) + 1` tiles wide × `(vdp_size & 3) + 1` tiles tall) are stored in **column-major** 4bpp planar tile order (`32` bytes per `8×8` tile).

### C. CRAM Color Conversion (`0x00A5E0`, `0x00983C`, `0x1EF49C`)
- Mega Drive 9-bit CRAM words `0000BBB0GGG0RRR0` map through the measured YM7101 hardware DAC curve `[0, 52, 87, 116, 144, 172, 206, 255]`, with palette index `0` always transparent (`alpha = 0`).
- All 4 playable heroes share CRAM Line 0 (`0x00A5E0..0x00A600`), while enemy & boss tier palettes are stored as `16×1` RGBA8 LUT strips under `assets/palettes/enemies/` for live recoloring via [`palette_swap.gdshader`](file:///home/akitaonrails/Projects/rea-godot-streets-of-rage-2/src/shaders/palette_swap.gdshader).

---

## 2. Extracted Asset Catalog

| Category | Directory | Contents |
|---|---|---|
| **Playable Heroes** | `assets/sprites/characters/{max,axel,blaze,skate}/` | 50 anims each (`84–105` unique RGBA8 frames per hero), contact `sheet.png`, and `manifest.json` with exact `(pivot_x, pivot_y)` ground origins |
| **Enemies & Bosses** | `assets/sprites/enemies/<slug>/` | All 21 classes (`galsia`, `donovan`, `jack`, `barbon`, `electra`, `signal`, `biker`, `ninja_*`, `big_ben`, `hakuyo`, `raven`, `jet`, `zamza`, `r_bear`, `abadede`, `particle`, `mr_x`, `shiva`, `vehelits`) + `manifest.json` |
| **Weapons & Pickups** | `assets/sprites/{weapons,items}/` | `knife.png`, `pipe.png`, `katana.png`, `kunai.png`, `money_bag.png`, `gold_bar.png`, `extra_life_1up.png`, `apple.png`, `chicken.png` |
| **FX & Common Atlas** | `assets/sprites/fx/` | `common_objects_atlas.png` (`0x1BBE80` decompressed gameplay sprite pool) |
| **Palettes** | `assets/palettes/` | `16×1` CRAM LUT `.png`s for heroes, all enemy tiers, and UI + `palettes.json` |
| **UI & Menus** | `assets/ui/{fonts,hud,menus}/` | `hud_font_8x8.png`, `hud_portraits_and_bars.png`, `char_select_portraits_atlas.png`, `title_screen_tiles_atlas.png`, `stage_clear_letters_atlas.png`, `ui_manifest.json` |
