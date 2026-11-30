# 04 — Enemies, Bosses & AI Architecture

Extracted into [`assets/data/enemies.json`](file:///home/akitaonrails/Projects/rea-godot-streets-of-rage-2/assets/data/enemies.json) from `0x00DE00` (AI dispatch table), `0x020EAC` (animation banks), `0x004940` (hitboxes), and `0x1EFC56` (143 official 8-char HUD names).

---

## 1. Roster & ROM Type IDs

| ROM `$0C` | Class | Role | Normal HP | Walk `VX` | Throwable | Representative HUD Names (`0x1EFC56`) |
|---|---|---|---|---|---|---|
| `0x08` | Galsia | Mob | `56` | `0.75` | Yes | `GALSIA`, `BRASH`, `JOSEPH`, `B.T`, `JONATHAN`, `GARAM`, `SURGER` |
| `0x0A` | Donovan | Mob | `64` | `0.75` | Yes | `DONOVAN`, `MARTIN`, `GONZALEZ`, `Z`, `BROWN`, `GUDDEN`, `REID` |
| `0x0C` | Jack | Sub-Boss | `96` | `1.125` | Yes | `JACK`, `BEANO`, `SOYA` |
| `0x0E` | Barbon | Stage 1 Boss | `208` | `1.00` | Yes | `BARBON`, `WAYNE`, `VULTURE` |
| `0x10` | Electra | Mob | `80` | `1.00` | Yes | `ELECTRA`, `L.LISA`, `NORA`, `SUG.Q`, `CASKA`, `REINE`, `BLOODY` |
| `0x12` | Signal | Mob | `72` | `1.125` | Yes | `Y.SIGNAL`, `R.SIGNAL`, `B.SIGNAL`, `G.SIGNAL`, `P.SIGNAL`, `D.SIGNAL` |
| `0x14` | Biker | Mob | `64` | `2.50` | No | `FOG`, `HAIL`, `FROST`, `MIST`, `GALE`, `STORM`, `TYPHOON`, `TORNADO` |
| `0x16`/`0x34`/`0x36` | Ninja | Mob | `88` | `1.375` | Yes | `KUSANAGI`, `HANZOU`, `RYUOHIN`, `RANZOU`, `YAGASIRA`, `SETSURA` |
| `0x18` | Big Ben | Heavy | `128` | `0.625` | Max only | `BIG-BEN`, `BIG-GO`, `HEART`, `BALLOON`, `BONGO`, `GOURMAND`, `TITAN` |
| `0x1A` | Hakuyo | Mob | `88` | `1.125` | Yes | `HAKUYO`, `SUZAKU`, `RYOKUROU`, `SEIRYU`, `BYATCKO`, `ASHURAH` |
| `0x1E` | Raven | Mob | `96` | `1.125` | Yes | `EAGLE`, `RAVEN`, `CONDOR`, `FALCON`, `PHOENIX`, `GALUDA`, `SHRIKE` |
| `0x20` | Jet | Stage 2 Boss | `208` | `1.75` | Yes | `JET`, `MACH`, `STEALTH`, `GRIPHIS`, `BOMBER`, `SPITFIRE`, `TOMCAT` |
| `0x22` | Zamza | Stage 3 Boss | `264` | `1.50` | Yes | `ZAMZA`, `SOUTHER`, `NAIL` |
| `0x24` | R. Bear | Stage 5 Boss | `312` | `0.875` | Max only | `R.BEAR`, `BEAR JR.` |
| `0x26` | Abadede | Stage 4 Boss | `312` | `1.125` | Yes | `ABADEDE`, `Z.KUSANO` |
| `0x2C` | Particle | Stage 7 Boss | `208` | `0.875` | No | `PARTICLE`, `MOLECULE`, `ISOTOPE`, `URANIUM`, `OXYGEN`, `MERCURY` |
| `0x30` | Mr. X | Stage 8 Final Boss | `416` | `1.25` | Yes | `MR.X` |
| `0x32` | Shiva | Stage 8 Sub-Boss | `368` | `1.625` | Yes | `SHIVA` |
| `0x3A` | Vehelits | Stage 3 Alien | `240` | `0.75` | No | `VEHELITS` |

---

## 2. AI Architecture (`0x00DD8A`)
- Active enemy slots (`$FFF100..$FFF6FF`, max 6 simultaneous) coordinate flanking targets left/right of the closest alive player, using AI aggression level `$DF` (`base_ai + (difficulty >> 1)` + `+2` in 2P co-op; `+20` in Mania).
- Bosses override standard approach routines with signature states: Barbon's guard/counter-kick, Jet's airborne swoop & grab, Zamza's spinning claw rush & anti-air slash, Abadede's lariat/shoulder tackle, R. Bear's invincible headbutt/bearhug, Particle's laser/rocket-punch, Shiva's Final Crash & jump-block, and Mr. X's Thompson submachine gun bursts + stock bash.
