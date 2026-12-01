class_name RomProvenance
extends RefCounted
## Single source of truth for Streets of Rage 2 (USA Retail, GM MK-1054 -00)
## M68000 / VDP / Z80 ROM addresses, hardware VDP priority Z-indices,
## visually verified animation IDs, and stage-specific environmental constants.
##
## Purpose: Every gameplay constant or VDP rule in Godot references this file
## (or carries an inline `@rom 0xXXXXXX` tag) so 1:1 parity adjustments can be
## traced directly back to the Mega Drive ROM without guessing.

# ==============================================================================
# M68000 ROM ADDRESS MAP (USA Retail SHA-1: 8b656eec9692d88bbbb84787142aa732b44ce0be)
# ==============================================================================
const ROM_MODE_TABLE := "0x00118C"            # Title / Menu / Char Select / In-Game / Stage Clear / Ending
const ROM_CHUNK_SEQ_FG := "0x003DE4"          # Plane A 256x256 chunk ID sequences (packed 0x003F40..0x004093)
const ROM_CHUNK_SEQ_BG := "0x003DF6"          # Plane B 256x256 chunk ID sequences
const ROM_COMBAT_FRIENDLY_FIRE := "0x004DCE"  # 2P Co-op 25% friendly fire / 2P Duel 100% PvP
const ROM_THROWN_COLLATERAL := "0x00513A"     # Thrown body collateral damage (16 dmg / 32 Max)
const ROM_STAGE7_CONVEYOR := "0x0076EE"       # Stage 7 ($FC42=0x0C, sec<=2) Munitions Factory conveyor belts
const ROM_STAGE_LOADER := "0x00910C"          # Stage VRAM/CRAM/Chunk loader entry
const ROM_STAGE_FLAGS := "0x009384"           # Per-section enable_m0, enable_m1, $FC2C width_chunks, swap_planes
const ROM_PLANE_A_TILES := "0x0094B2"         # Plane A LZ tiles -> VRAM 0x0000
const ROM_PLANE_B_TILES := "0x0095E0"         # Plane B LZ tiles -> VRAM 0x2300
const ROM_CHUNK_BANK := "0x00970E"            # 32x32-tile chunk bank -> RAM $FF0000
const ROM_STAGE_CRAM := "0x00983C"            # Stage CRAM Lines 2 & 3
const ROM_SECTION_INIT := "0x0098DC"          # Per-(stage, section) init jump table (0x00997C, 0x009A16, 0x009A82...)
const ROM_STAGE_EFFECTS := "0x003162"         # Per-(stage, section) VDP scroll/rain/parallax jump table
const ROM_BASE_CRAM := "0x00A5E0"             # Shared CRAM Lines 0 & 1 (Heroes, HUD, common enemies)
const ROM_DEF_SPECIAL_IFRAMES := "0x00ADB6"   # Defensive Special invulnerability & HP cost on hit
const ROM_JUMP_PHYSICS := "0x00BDB0"          # 4-frame pre-jump squat & ±0.25 px/f² mid-air accel
const ROM_UKEMI_LANDING := "0x00C32A"         # UP + Jump (C) safe knockdown recovery
const ROM_SPAWN_WAKEUP_IFRAMES := "0x00C452"  # Spawn (120f) and wakeup (60f / 30f Duel) invulnerability
const ROM_SCENE_SCRIPTS := "0x1EF49C"         # Per-section VRAM/CRAM patches, wave spawns & props

# ==============================================================================
# MEGA DRIVE VDP HARDWARE PRIORITY Z-INDICES
# Hardware order: Backdrop < Plane B P=0 < Plane A P=0 < Plane B P=1 < Plane A P=1 < Sprites P=1
# Entities use dynamic Y-sorted Z in [100..600]; explicit overlays draw above entities.
# ==============================================================================
const VDP_Z_BACKDROP: int = -400
const VDP_Z_PLANE_B_LOW: int = -300
const VDP_Z_PLANE_A_LOW: int = -200
const VDP_Z_PLANE_B_HIGH: int = -75           # When $FC5E = 0x8000 (sprites P=1 above planes)
const VDP_Z_PLANE_A_HIGH: int = -50           # When $FC5E = 0x8000 (sprites P=1 above planes)
const VDP_Z_FG_PLANE_B_HIGH: int = 1750       # When $FC5E = 0x0000 (P=1 Plane B foreground railings/ropes/fence above sprites)
const VDP_Z_FG_PLANE_A_HIGH: int = 1800       # When $FC5E = 0x0000 (P=1 Plane A foreground pillars/archways above sprites)
const VDP_Z_STAGE1_FENCE: int = 1800          # Stage 1 Area 0 upper-street chain-link fence (x < 520)
const VDP_Z_OVERLAY: int = 1850               # Stage 1 Area 1 Bar light cones & Area 2 falling rain

# ==============================================================================
# VISUALLY VERIFIED ROM ANIMATION IDS — HEROES (Max, Axel, Blaze, Skate)
# ==============================================================================
const HERO_ANIM_IDLE: int = 0x00
const HERO_ANIM_WALK: int = 0x02
const HERO_ANIM_JUMP: int = 0x04              # @rom 0x00BDB0 / WRAM $FFEF0E=0x04 (3f Max/Axel/Blaze, 12f Skate somersault)
const HERO_ANIM_VAULT: int = 0x06
const HERO_ANIM_GRAB_FRONT: int = 0x08
const HERO_ANIM_GRAB_BACK: int = 0x0A
const HERO_ANIM_HITSTUN: int = 0x10
const HERO_ANIM_KNOCKDOWN: int = 0x14
const HERO_ANIM_LYING: int = 0x16
const HERO_ANIM_WAKEUP: int = 0x18
const HERO_ANIM_PICKUP: int = 0x1C
const HERO_ANIM_SQUAT_DASH: int = 0x1E        # @rom 0x00C1F8 3-frame landing squat & Skate dash
const HERO_ANIM_VICTORY: int = 0x22
const HERO_ANIM_THROW_FRONT: int = 0x30       # @rom 0x00CA74 Front / Shoulder Throw (NOT 0x26 victim anim!)
const HERO_ANIM_THROW_BACK: int = 0x32        # @rom 0x00CD9C Back Throw / German Suplex (NOT 0x28 victim anim!)
const HERO_ANIM_GRAB_KNEE_1: int = 0x42       # @rom 0x00CB52 word 0/1 Grab Knee 1 & 2
const HERO_ANIM_GRAB_KNEE_FINISHER: int = 0x44 # @rom 0x00CB52 word 2 Heavy 3rd Knee Finisher
const HERO_ANIM_GRAB_KNEE: int = 0x4E         # @rom 0x00CB20 Grab Headbutt / Max Bearhug / Blaze Flip-Kick
const HERO_ANIM_MAX_SLAM: int = 0x50          # @rom 0x00CE3A Max Jumping Body Slam
const HERO_ANIM_MAX_ATOMIC_DROP: int = 0x52   # @rom 0x00CE7C Max Atomic Drop / Skate Vault Slam

# ==============================================================================
# VISUALLY VERIFIED ROM ANIMATION IDS — ENEMIES & BOSSES (All 21 classes)
# ==============================================================================
const ENEMY_ANIM_IDLE: int = 0x00
const ENEMY_ANIM_WALK: int = 0x02
const ENEMY_ANIM_GRABBED: int = 0x0C          # @rom 0x00556E Front-grabbed victim pose
const ENEMY_ANIM_GRABBED_BACK: int = 0x0E     # @rom 0x005584 Back-grabbed victim pose
const ENEMY_ANIM_HIT_GUT: int = 0x10
const ENEMY_ANIM_HIT_HEAD: int = 0x12
const ENEMY_ANIM_KNOCKDOWN: int = 0x14
const ENEMY_ANIM_LYING: int = 0x16
const ENEMY_ANIM_WAKEUP: int = 0x18
const ENEMY_ANIM_ATTACK_DEFAULT: int = 0x30

# ==============================================================================
# STAGE-SPECIFIC ENVIRONMENTAL RULES (ROM 0x0076EE, Conveyor, Elevators)
# ==============================================================================
const STAGE7_CONVEYOR_PUSH_X: float = 0.75    # Round 7 Area 0 factory conveyor belt (px/frame)
const STAGE6_WIND_PUSH_X: float = -0.25       # Round 6 Area 0 periodic sea wind (px/frame)
const STAGE6_WIND_CYCLE_FRAMES: int = 180
const STAGE6_WIND_ACTIVE_FRAMES: int = 120


static func is_elevator_area(stage_num: int, area_idx: int) -> bool:
	return (stage_num == 4 and area_idx == 2) or (stage_num == 7 and area_idx == 1) or (stage_num == 8 and area_idx == 1)
