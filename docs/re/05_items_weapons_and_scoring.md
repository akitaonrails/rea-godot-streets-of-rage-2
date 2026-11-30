# 05 — Weapons, Pickups & Scoring Rules

Extracted into [`assets/data/weapons_items.json`](file:///home/akitaonrails/Projects/rea-godot-streets-of-rage-2/assets/data/weapons_items.json).

---

## 1. Weapons (`$FFF700..$FFF9FF`, `0x010AF0`)

| ROM `$0C` | Weapon | Melee Damage | Throw Damage | Throw `VX` | Drop Despawn Limit |
|---|---|---|---|---|---|
| `0x3C` | **Knife** | `16` (stab) | `20` | `5.0 px/f` | 3 drops |
| `0x3E` | **Lead Pipe** | `24` | `24` | `4.0 px/f` | 3 drops |
| `0x42` | **Katana** | `38` | `32` | `4.5 px/f` | 3 drops |
| `0x44` | **Kunai** | `16` | `22` | `5.5 px/f` | 3 drops |

*Note*: Axel/Blaze/Max/Skate each have unique Knife behavior (e.g., Blaze stabs, Skate/Axel throw or slash depending on proximity to enemy). Weapons disappear after being dropped 3 times (`$72` counter).

---

## 2. Pickups (`0x0049DC..0x004B17`)

| ROM `$0C` | Item | Effect |
|---|---|---|
| `0x8C` | **Money Bag** | `+1,000` points |
| `0x8E` | **Gold Bar** | `+5,000` points |
| `0x90` | **1UP** | `+1` life |
| `0x92` | **Apple** | Restores `+32` HP (`0x20`, capped at `104`) |
| `0x94` | **Roast Chicken** | Restores full `104` HP (`0x68`) |

---

## 3. Extra Lives & Stage Clear Bonuses

- **Extra Life BCD Table (`0x00A572`)**: `20,000`, `50,000`, `150,000`, `250,000`, `350,000`, `450,000`, `550,000`, `650,000`, `750,000`, `850,000`, `950,000`.
- **Stage Clear Base Bonus (`0x008AEA`)**: `5,000 × round_number` (`5,000` for Round 1 up to `40,000` for Round 8).
- **Time Bonus (`0x008B10`)**: `100 × remaining_seconds`.
- **Difficulty Bonus (`0x008B5A`)**: `0` (Very Easy), `5,000` (Easy), `10,000` (Normal), `20,000` (Hard), `30,000` (Hardest), `40,000` (Mania).
