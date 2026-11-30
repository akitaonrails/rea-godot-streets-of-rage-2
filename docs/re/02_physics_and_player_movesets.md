# 02 — Physics & Playable Character Movesets

Extracted deterministically by [`tools/extract_game_data.py`](file:///home/akitaonrails/Projects/rea-godot-streets-of-rage-2/tools/extract_game_data.py) into [`assets/data/characters.json`](file:///home/akitaonrails/Projects/rea-godot-streets-of-rage-2/assets/data/characters.json).

---

## 1. Internal Character IDs & Core Physics (`0x007ED6`, `0x00BDF4`, `0x00C0EA`)

| ROM `$0C` | Character | Max HP | Hurtbox `(X, Y, Z)` | Walk `VX` (`px/f`) | Walk `VZ` (`px/f`) | Dash `VX` | Jump `VY0` (`px/f`) |
|---|---|---|---|---|---|---|---|
| `0x00` | **Max Thunder** | `104` | `(16, 88, 4)` | `1.000` (`0x00010000`) | `0.500` (`0x00008000`) | — | `-4.750` (`0xFFFB4000`) |
| `0x02` | **Axel Stone** | `104` | `(14, 80, 4)` | `1.250` (`0x00014000`) | `0.625` (`0x0000A000`) | — | `-4.750` (`0xFFFB4000`) |
| `0x04` | **Blaze Fielding** | `104` | `(14, 72, 4)` | `1.500` (`0x00018000`) | `0.750` (`0x0000C000`) | — | `-5.000` (`0xFFFB0000`) |
| `0x06` | **Skate (Sammy)** | `104` | `(10, 64, 4)` | `1.625` (`0x0001A000`) | `0.8125` (`0x0000D000`) | `3.250` | `-5.000` (`0xFFFB0000`) |

- **Universal Jump Arc (`0x00BDB0..0x00C254`)**: `4`-frame pre-jump squat (`$3A = 4`), gravity `+0.25 px/f²` (`0x00004000`), mid-air horizontal acceleration `±0.25 px/f²` clamped to `±2.00 px/f` (`0x00020000`).

---

## 2. Special Attack Rules (`0x00ADB6`, `0x00AECA`, `0x00CBC8`)

- Minimum HP gate: `HP > 8` (`cmpi.w #8, $80(a2); bls` — specials cannot self-KO).
- **Defensive Special (`A`, State `0x24`, Anim `0x46`)**: Invulnerable during startup/active (`bclr #7, $49`). Drains **`8` HP ONLY if at least one hit connected (`$A6 != 0`)**; **`0` HP on whiff**.
- **Offensive Special (`→ + A`, State `0x28`, Anim `0x4A`)**: **Unconditionally drains `8` HP** upon completion, hit or whiff.

---

## 3. Grab, Vault, Throw & Suplex Damage (`0x00D460`, `0x00D550`, `0x00D558`, `0x0051CC`)

| Character | Front Throw | Back Throw / Suplex | Special Slam | Thrown-Body Collateral | Heavy Enemy Throw |
|---|---|---|---|---|---|
| **Max** | `34` | `62` (Atomic Drop) | `40` | `32` | Yes (can throw Big Ben / R. Bear) |
| **Axel** | `24` | `28` | — | `16` | Standard enemies only |
| **Blaze** | `28` | `32` | — | `16` | Standard enemies only |
| **Skate** | `30` | `30` | — | `16` | Standard enemies only |

- **Vault (`C` while front-grabbing)**: Jumps over grabbed target into back-grab state (`0x1C`).
- **Ukemi Safe Landing (`0x00C32A`)**: Holding `UP + C` upon hitting the ground from a throw cancels throw impact damage (`0` HP lost) and lands upright.
