# 03 — Combat Collision, Hitboxes, Hitstop & Difficulty Scaling

Extracted into [`assets/data/combat_tables.json`](file:///home/akitaonrails/Projects/rea-godot-streets-of-rage-2/assets/data/combat_tables.json).

---

## 1. Binary Hitbox Table Lookup (`0x004940`)

Each entity type `$0C` has a relative directory offset at `0x004940 + $0C`. For attack animations (`anim_id >= 0x30`), each remaining frame counter `$18` (`frame_count..1`) indexes a 4-byte record:

| Byte | Type | Meaning |
|---|---|---|
| `0` | `s8` | Horizontal reach half-extent (`reach_x = value * 2` pixels, negative = behind attacker for Back Attack / 360° specials) |
| `1` | `s8` | Vertical hitbox offset `Y` from entity ground origin |
| `2` | `u8` | `bit 7` = Knockdown flag (`1` = launch); `bits 0..6` = base HP damage |
| `3` | `u8` | Hit sound effect ID |

---

## 2. Collision & Damage Rules

- **Z-Depth Check (`0x0053EA`)**: Hit connects only if `|att_z - def_z| <= att_z_tol + def_z_tol` (`4 + 6 = 10` px player vs enemy; `4 + 4 = 8` px PvP).
- **Hitstop Freeze (`0x004DE8`)**: Both attacker and defender freeze for `min(8, (damage // 4) + 4)` frames (range `4..8` frames).
- **Co-op Friendly Fire (`0x004DCE`)**: In 2P Co-op (`$FC18 != 2`), player-to-player strikes deal `damage >> 2` (`25%`).
- **Airborne Juggle (`0x004E82`)**: Any hit on an airborne target (`$5E != 0`) forces knockdown (`bset #6, $49`).
- **Knockdown & Bounce Physics (`0x0054C8`, `0x00BBA0`, `0x00E81C`)**:
  - Launch `VY0 = -5.234375 px/f` (`0xFFFAC400`), `VX = 2.0 px/f` (`3.0 px/f` on KO), gravity `+0.25 px/f²`.
  - First ground impact bounces at `VY = -1.75 px/f` (`0xFFFE4000`) and halves `VX`.
  - Lying duration: `60` frames (standard) / `100` frames (bosses & Shiva).
- **Invulnerability (`0x00C452`)**: `120` frames on spawn, `60` frames on wakeup (`30` frames in Duel mode).

---

## 3. Difficulty Multipliers (`$FFFC6A`, `0x00E0B6..0x00E146`)

| `$FFFC6A` | Difficulty | Enemy HP Multiplier | AI Level Bonus (`$DF`) | Stage Clear Bonus |
|---|---|---|---|---|
| `0` | Very Easy | `0.50×` | `+0` | `0` |
| `2` | Easy | `0.75×` | `+1` | `5,000` |
| `4` | Normal | `1.00×` | `+2` | `10,000` |
| `6` | Hard | `1.25×` | `+3` | `20,000` |
| `8` | Hardest | `1.50×` | `+4` | `30,000` |
| `10` | Mania | `2.00×` | `+20` | `40,000` |

Enemy multi-bar HP formula: `bars, rem = divmod(scaled_segs, 12)` (if `bars > 0 and rem == 0: rem = 12; bars -= 1`; `bars = min(4, bars)`), `total_hp = (rem + 1) * 8 + bars * 104`.
