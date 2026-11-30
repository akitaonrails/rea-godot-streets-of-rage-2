# 01 — M68000 Memory Map, Master Loop & Entity Layout

**Target Binary**: `roms/streets_of_rage_2.gen` (`STREETS OF RAGE 2` USA, `GM MK-1054 -00`, 2,097,152 bytes, SHA-1 `8b656eec9692d88bbbb84787142aa732b44ce0be`)  
**REA Evidence IDs**:
- `ev_76342d68a40f7455005ceea8cd03ca7aed1b8acea9dcca1bb4c70fb6bfcb0bf6` (`rea analyze`, Ghidra 12.1.2 `68000:BE:32:default`)
- `ev_625491e94272cd20c92524bf753de470a3593a071ac030a3bbdf8d19cebc18e6` (`rea decompile-all`, 279 M68k procedures)

---

## 1. Master Mode Dispatch (`0x00046A..0x000492` & `0x00118C`)

Work RAM `$FFFC00.w` holds a pending mode request (`$FFFF` = none); `$FFFC02.w` holds the active mode masked with `0x7C` and dispatched through the longword jump table at `0x00118C` (with matching VBlank handlers at `0x0011B8`):

| Mode (`$FFFC02`) | Entry PC | VBlank PC | Screen / Subsystem |
|---|---|---|---|
| `0x00` | `0x00574C` | `0x0011E4` | SEGA Logo |
| `0x04` | `0x005A42` | `0x0011E4` | Opening Story Intro |
| `0x08` | `0x005DB4` | `0x00093E` | Title Screen & Attract Demo |
| `0x0C` | `0x00670A` | `0x0011E4` | Main Menu (1P / 2P / Duel / Options) |
| `0x10` | `0x00F830` | `0x0011E4` | Options Menu |
| `0x14` | `0x00762C` | `0x00093E` | **In-Game Gameplay Loop** (Init `0x007BD8`) |
| `0x18` | `0x0069BE` | `0x0011E4` | Character Select |
| `0x1C` | `0x021FD4` | `0x023564` | Ending & Credits |
| `0x20` | `0x01010E` | `0x00093E` | 2P Duel Mode |
| `0x24` | `0x022F34` | `0x023564` | Finale Sequence |
| `0x28` | `0x006264` | `0x0011E4` | High-Score Ranking (`0x000360` default table) |

---

## 2. Per-Frame 60 Hz Gameplay Execution Order (`0x00762C`)

1. `0x001A18`: Wait for VBlank, step animations & build VDP Sprite Attribute Table (`$FFEC80` via `0x020BDC`).
2. `0x0076EE`: Environmental drift (Stage 6 beach/wind push when `$FFFC42 == 0x0C`).
3. `0x00B4CC` + `0x0077D4`: Player 1 (`$FFEF00`, input `$FFFC6E`) and Player 2 (`$FFF000`, input `$FFFC70`) update.
4. `0x00DD8A`: Enemy & Boss AI loop (`$FFF100..$FFF6FF`, 6 slots × `$100` bytes).
5. `0x001DAE`: Enemy HUD bar & sprite depth sorting.
6. `0x010AF0`: Secondary objects — Weapons, Items, Breakables, Projectiles (`$FFF700..$FFF9FF`, 6 slots × `$80` bytes).
7. `0x00385C` & `0x003162`: Camera scrolling, scroll locks, wave spawning, and Plane A/B tilemap streaming.
8. `0x007B20` & `0x008188`: Screen shake, HUD refresh, stage timer BCD countdown, and Stage Clear / Boss Defeat check.

---

## 3. Entity RAM Struct Layout (`$100` Bytes for Fighters, `$80` for Objects)

| Offset | Type | Field |
|---|---|---|
| `+$00` | `u16` | Primary State ID (`0x00` inactive, `0x02` idle/walk/AI, `0x04` hitstun, `0x06` KO fall, `0x08` lying, `0x0A` knockdown, `0x0C`/`0x0E` grabbed F/B, `0x10`/`0x12` thrown F/B, `0x14` attack, `0x18` jump, `0x1A`/`0x1C` grabbing F/B, `0x1E`/`0x20` throwing F/B, `0x22` vault, `0x24` def-special, `0x26` blitz, `0x28` off-special, `0x2C` pickup, `0x2E`/`0x30` weapon throw/swing) |
| `+$02` / `+$06` | `s32` | Projected Screen X (`$20 + $5A`) and Screen Y (`$24 + $5E`, where `$5E <= 0` is altitude) |
| `+$0A` | `u16` | Base VDP tile attribute (palette line bits `13..14`, priority bit `15`, base VRAM tile) |
| `+$0C` | `u16` | Entity Type ID (`0x00..0x06` heroes, `0x08..0x3A` enemies/bosses, `0x3C..0x94` weapons/items/props) |
| `+$0E` | `u16` | Animation ID (even word; bit `0` = facing right `1` / left `0`) |
| `+$12..$1E` | mixed | Anim script pointer (`$12`), tick countdown (`$16`), frames left (`$18`), flags (`$1E`: bit 0 ended, bit 4 visible, bit 5 DPLC DMA pending, bit 7 12-byte DMA frame) |
| `+$20` / `+$24` | `s32` | World X and World Z (`16.16` fixed-point) |
| `+$28` | `u16` | Active attack word (`bit 15` = knockdown, `bits 0..6` = damage) |
| `+$2A` / `+$2E` | `s32` | Launch/Jump VX and VY (`16.16` fixed-point) |
| `+$32..$38` | mixed | Weapon/item flags (`$32`), drop table index (`$33`), held weapon pointer (`$34`), held weapon ID (`$38`) |
| `+$40` / `+$44` | `s32` | Per-frame DX and DZ (`16.16`, zeroed after integration) |
| `+$48` / `+$49` / `+$4A` | `u8` | Move flags (`$48`), combat flags (`$49`: bit 6 KD, bit 7 vulnerable), hitstop freeze timer (`$4A`) |
| `+$50` | `u16` | Invulnerability (`i-frame`) timer |
| `+$5A` / `+$5E` | `s32` | Visual X offset (`$5A`) and Altitude Y (`$5E`, negative = above ground) |
| `+$62..$6A` | `s16` | Active hitbox `(reach_x, offset_y)` and hurtbox `(half_w, height, z_tol)` |
| `+$78..$7F` | `char[8]` | 8-byte ASCII HUD Name |
| `+$80` / `+$82` | `u16` | Current bar HP (`104` max) and Lives / Extra Enemy HP Bars (`0..4`) |
| `+$96..$98` | BCD | 6-digit BCD Score (or enemy KO points) |
| `+$9C..$9F` | mixed | Combo stage (`0,2,4,6`), combo window (`16`f), hit-confirm flag |
| `+$A6` / `+$A8` | mixed | Defensive special hit flag (`$A6`), interpolated HUD HP (`$A8`) |
