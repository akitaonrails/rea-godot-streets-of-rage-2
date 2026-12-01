class_name EnemyAICommon
extends RefCounted
## Shared Streets of Rage 2 M68000 Enemy & Boss AI Core.
##
## @rom 0x00EF90..0x00F616:
##   - 0x00EF90..0x00F038: 8-direction compass vectors & Q12.4 ($d6 / 16 px/f) movement
##   - 0x00F06A..0x00F0DE: Facing & offscreen return-to-screen steering
##   - 0x00F0E0..0x00F230: 32-byte ($e0..$ff) personality probability & timer selector
##   - 0x00F342..0x00F484: Target acquisition ($d8/$dc lock timer, dx/dz/facing)
##   - 0x00F496..0x00F51E: Direct 8-way approach steering
##   - 0x00F520..0x00F5B1: CW/CCW perpendicular flank steering (0x00F5A2 LUT)
##   - 0x00F5B2..0x00F616: Slot-indexed ($FFF100 + slot*$100) perimeter ring spacing

# @rom 0x00EF90: 8 compass directions (dz_sign, dx_sign)
const DIR8_DZ: Array[int] = [-1, -1, 0, 1, 1, 1, 0, -1]
const DIR8_DX: Array[int] = [0, 1, 1, 1, 0, -1, -1, -1]

# @rom 0x00F5A2: 16-byte CW/CCW tangent direction lookup
const FLANK_LUT_00F5A2: Array[int] = [2, 6, 3, 7, 4, 0, 5, 1, 6, 2, 7, 3, 0, 4, 1, 5]


## @rom 0x00F06A..0x00F086: Face target on 8-frame boundary (or immediately if force=true).
static func update_facing_to_target(en: EnemyFighter, target: PlayerFighter, force: bool = false) -> void:
	if target == null:
		return
	if force or (en.ai_tick & 7) == 0:
		en.facing = 1 if target.pos_x >= en.pos_x else -1


## @rom 0x00F0E0..0x00F230: Roll 0..99 against $e0..$e4 personality probabilities.
## Sets ai_submode ($ce), ai_timer ($d0), ai_dir8 ($d2), ai_param_d4 ($d4), ai_speed_q4 ($d6).
## Returns true if modes 0..4 matched, false (Carry=1) if class fallback should run.
static func roll_personality_submode(en: EnemyFighter, prng: RomPrng) -> bool:
	var row: Dictionary = en.personality_row
	if row.is_empty():
		enter_submode_direct(en, prng)
		return true

	var roll: int = prng.rand_range(100)
	roll -= int(row.get("prob_idle", 15))
	if roll < 0:
		enter_submode_idle(en, prng)
		return true
	roll -= int(row.get("prob_wander", 10))
	if roll < 0:
		enter_submode_wander(en, prng)
		return true
	roll -= int(row.get("prob_direct", 35))
	if roll < 0:
		enter_submode_direct(en, prng)
		return true
	roll -= int(row.get("prob_ring", 20))
	if roll < 0:
		enter_submode_ring(en, prng)
		return true
	roll -= int(row.get("prob_flank", 99))
	if roll < 0:
		enter_submode_flank(en, prng)
		return true
	return false


## @rom 0x00F11A: $ce = 0 (stand idle for $e6 + rand($e7) frames).
static func enter_submode_idle(en: EnemyFighter, prng: RomPrng) -> void:
	var row: Dictionary = en.personality_row
	en.ai_submode = 0
	en.ai_timer = int(row.get("idle_base", 12)) + prng.rand_u8(int(row.get("idle_rand", 12)))


## @rom 0x00F130: $ce = 1 (random 8-way wander).
static func enter_submode_wander(en: EnemyFighter, prng: RomPrng) -> void:
	var row: Dictionary = en.personality_row
	en.ai_submode = 1
	en.ai_speed_q4 = maxi(6, int(row.get("wander_spd_base_q4", 8)) + prng.rand_u8(int(row.get("wander_spd_rand_q4", 4))))
	en.ai_dir8 = prng.rand_range(8)
	en.ai_timer = int(row.get("wander_frames_base", 16)) + prng.rand_u8(int(row.get("wander_frames_rand", 16)))


## @rom 0x00F162: $ce = 2 (direct 8-way approach toward target).
static func enter_submode_direct(en: EnemyFighter, prng: RomPrng) -> void:
	var row: Dictionary = en.personality_row
	en.ai_submode = 2
	en.ai_speed_q4 = maxi(6, int(row.get("direct_spd_base_q4", 12)) + prng.rand_u8(int(row.get("direct_spd_rand_q4", 4))))
	en.ai_timer = maxi(10, int(row.get("direct_frames", 24)))


## @rom 0x00F182: $ce = 3 (perimeter ring spacing at $ef + rand($f0)).
static func enter_submode_ring(en: EnemyFighter, prng: RomPrng) -> void:
	var row: Dictionary = en.personality_row
	en.ai_submode = 3
	en.ai_timer = int(row.get("ring_frames_base", 20)) + prng.rand_u8(int(row.get("ring_frames_rand", 20)))
	en.ai_param_d4 = int(row.get("ring_radius_base", 80)) + prng.rand_u8(int(row.get("ring_radius_rand", 24)))
	en.ai_speed_q4 = maxi(6, int(row.get("ring_spd_q4", 10)))


## @rom 0x00F1B4: $ce = 4 (CW/CCW perpendicular flank).
static func enter_submode_flank(en: EnemyFighter, prng: RomPrng) -> void:
	var row: Dictionary = en.personality_row
	en.ai_submode = 4
	en.ai_speed_q4 = maxi(6, int(row.get("flank_spd_base_q4", 10)) + prng.rand_u8(int(row.get("flank_spd_rand_q4", 4))))
	en.ai_param_d4 = prng.rand_range(2)
	en.ai_timer = int(row.get("flank_frames_base", 18)) + prng.rand_u8(int(row.get("flank_frames_rand", 18)))


## @rom 0x00F1E8: $ce = 5 (retreat away from target).
static func enter_submode_retreat(en: EnemyFighter, prng: RomPrng) -> void:
	var row: Dictionary = en.personality_row
	en.ai_submode = 5
	en.ai_speed_q4 = maxi(8, int(row.get("retreat_spd_base_q4", 12)) + prng.rand_u8(int(row.get("retreat_spd_rand_q4", 4))))
	en.ai_timer = maxi(10, int(row.get("retreat_frames_base", 16)) + prng.rand_u8(int(row.get("retreat_frames_rand", 16))))


## @rom 0x00F212: $ce = 6 (long-range angled close-in when d0 > 0xC8).
static func enter_submode_far_chase(en: EnemyFighter, prng: RomPrng) -> void:
	en.ai_submode = 6
	en.ai_speed_q4 = 0x18 # 1.5 px/frame
	en.ai_timer = 0x1E    # 30 frames
	en.ai_param_d4 = prng.rand_range(3) - 1


## @rom 0x00F496..0x00F51E: Direct 8-way compass direction toward target.
static func steer_direct(en: EnemyFighter, target: PlayerFighter) -> int:
	if target == null:
		return 4
	var raw_dx: float = target.pos_x - en.pos_x
	var raw_dz: float = target.pos_z - en.pos_z
	var d2: float = absf(raw_dx)
	var d3: float = absf(raw_dz)
	var x_pos: bool = raw_dx >= 0.0
	var z_pos: bool = raw_dz >= 0.0

	if d3 <= 2.0:
		return 2 if x_pos else 6
	if z_pos:
		if d2 <= 16.0:
			return 4
		return 3 if x_pos else 5
	else:
		if d2 <= 16.0:
			return 0
		return 1 if x_pos else 7


## @rom 0x00F520..0x00F5B1: CW/CCW tangent flank steering via 0x00F5A2 LUT.
static func steer_flank(en: EnemyFighter, target: PlayerFighter, side_bit: int) -> int:
	var base_dir: int = steer_direct(en, target) & 7
	var idx: int = base_dir * 2 + (side_bit & 1)
	return FLANK_LUT_00F5A2[idx]


## @rom 0x00F5B2..0x00F616: Slot-indexed perimeter ring spacing.
## Returns compass direction 0..7, or -1 when already within 3px of ring radius.
static func steer_ring(en: EnemyFighter, target: PlayerFighter, base_radius: int) -> int:
	if target == null:
		return -1
	var slot_offset: int = en.slot_index * 8 - 20
	var desired_r: int = maxi(28, base_radius + slot_offset)
	en.ai_speed_q4 = maxi(6, int(en.personality_row.get("ring_spd_q4", 10)))
	var dist: int = int(absf(target.pos_x - en.pos_x) + absf(target.pos_z - en.pos_z))
	if abs(dist - desired_r) <= 3:
		en.ai_speed_q4 = 6
	if dist == desired_r:
		return -1
	var x_pos: bool = (target.pos_x - en.pos_x) >= 0.0
	if dist > desired_r:
		# Too far: step horizontally toward player
		return 2 if x_pos else 6
	else:
		# Too close: step horizontally away from player
		return 6 if x_pos else 2


## @rom 0x00EF90..0x00F038 + 0x00552C: Apply Q12.4 8-way step + peer separation.
static func apply_dir8_step(
	en: EnemyFighter,
	walk_back_anim: int,
	z_min: float,
	z_max: float,
	cam_min_x: float,
	cam_max_x: float,
	other_enemies: Array
) -> void:
	var dir_idx: int = en.ai_dir8 & 7
	var spd_px: float = float(en.ai_speed_q4) / 16.0
	var vx: float = float(DIR8_DX[dir_idx]) * spd_px
	var vz: float = float(DIR8_DZ[dir_idx]) * (spd_px * 0.625)

	# @rom 0x00552C: Subtle entity body separation so two enemies don't pixel-stack
	for oe in other_enemies:
		if is_instance_valid(oe) and oe != en and oe is EnemyFighter and oe.hp > 0:
			var pdx: float = en.pos_x - oe.pos_x
			var pdz: float = en.pos_z - oe.pos_z
			if absf(pdx) < 18.0 and absf(pdz) < 8.0:
				vx += (0.25 if pdx >= 0.0 else -0.25)
				vz += (0.125 if pdz >= 0.0 else -0.125)

	var prev_x: float = en.pos_x
	var prev_z: float = en.pos_z
	en.pos_x = clampf(en.pos_x + vx, cam_min_x - 24.0, cam_max_x + 24.0)
	en.pos_z = clampf(en.pos_z + vz, z_min, z_max)

	# @rom 0x00F028..0x00F034: If clamped against bounds, clear $d0 to re-pick mode immediately
	if is_equal_approx(en.pos_x, prev_x) and is_equal_approx(en.pos_z, prev_z):
		en.ai_timer = 0
		en.play_anim(RomProvenance.ENEMY_ANIM_IDLE, true, false)
		return

	var moving_backward: bool = (en.facing > 0 and vx < -0.01) or (en.facing < 0 and vx > 0.01)
	var walk_anim: int = walk_back_anim if (moving_backward and en._anim_map.has(walk_back_anim)) else RomProvenance.ENEMY_ANIM_WALK
	en.play_anim(walk_anim if en._anim_map.has(walk_anim) else RomProvenance.ENEMY_ANIM_IDLE, true, false)


## Execute standard sub-modes 0..6 movement for one tick; returns true when $d0 expired.
static func step_standard_submode(
	en: EnemyFighter,
	target: PlayerFighter,
	walk_back_anim: int,
	z_min: float,
	z_max: float,
	cam_min_x: float,
	cam_max_x: float,
	other_enemies: Array
) -> bool:
	match en.ai_submode:
		0: # Idle stand (@rom 0x013E5A)
			en.play_anim(RomProvenance.ENEMY_ANIM_IDLE, true, false)
		1: # Random wander (@rom 0x013EC4)
			apply_dir8_step(en, walk_back_anim, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		2: # Direct approach (@rom 0x013EBA)
			en.ai_dir8 = steer_direct(en, target)
			apply_dir8_step(en, walk_back_anim, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		3: # Perimeter ring (@rom 0x013E80)
			var rdir: int = steer_ring(en, target, en.ai_param_d4)
			if rdir < 0:
				en.play_anim(RomProvenance.ENEMY_ANIM_IDLE, true, false)
			else:
				en.ai_dir8 = rdir
				apply_dir8_step(en, walk_back_anim, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		4: # CW/CCW flank (@rom 0x013E70)
			en.ai_dir8 = steer_flank(en, target, en.ai_param_d4)
			apply_dir8_step(en, walk_back_anim, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		5: # Retreat (@rom 0x013E96)
			en.ai_dir8 = steer_direct(en, target) ^ 4
			apply_dir8_step(en, walk_back_anim, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		_: # Angled far chase (@rom 0x013EA8)
			en.ai_dir8 = (steer_direct(en, target) + en.ai_param_d4) & 7
			apply_dir8_step(en, walk_back_anim, z_min, z_max, cam_min_x, cam_max_x, other_enemies)

	en.ai_timer -= 1
	return en.ai_timer < 0
