class_name AIStreetRegulars
extends RefCounted
## M68000 AI state machines for Streets of Rage 2 street regulars:
##   - galsia (0x08) & donovan (0x0A): @rom 0x013A5A..0x014425
##   - electra (0x10):                 @rom 0x0158F8..0x01634F
##   - signal (0x12):                  @rom 0x016350..0x016B69
##   - biker (0x14):                   @rom 0x01C110..0x01D58D


## @rom 0x013DAA..0x0142E6: Galsia (jab, knife straight-arm charge, pipe smash) & Donovan (2-hit jab, anti-air uppercut, pipe smash).
static func step_galsia_donovan(
	en: EnemyFighter,
	target: PlayerFighter,
	prng: RomPrng,
	z_min: float,
	z_max: float,
	cam_min_x: float,
	cam_max_x: float,
	other_enemies: Array
) -> void:
	var dx: float = absf(target.pos_x - en.pos_x)
	var dz: float = absf(target.pos_z - en.pos_z)
	var d0_dist: float = dx + dz

	# @rom 0x013DB2..0x013DC0 & 0x0141E2..0x014274: Galsia holding knife charges straight-arm (anim 0x38 = 56)
	if en.rom_eid == "0x08" and en.held_weapon_slug == "knife":
		EnemyAICommon.update_facing_to_target(en, target, true)
		if dz <= 10.0 and dx <= 120.0 and en.ai_cooldown <= 0:
			en.start_rom_attack(0x38, 12, 1.65, 48)
			return
		en.ai_submode = 2
		en.ai_speed_q4 = maxi(12, int(en.personality_row.get("direct_spd_base_q4", 12)))
		en.ai_dir8 = EnemyAICommon.steer_direct(en, target)
		EnemyAICommon.apply_dir8_step(en, 0x02, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		return

	EnemyAICommon.update_facing_to_target(en, target)

	# @rom 0x014024..0x014054: Donovan iconic anti-air uppercut (anim 0x3C = 60) when player jumps nearby
	if en.rom_eid == "0x0A" and target.pos_y > 8.0 and dx <= 48.0 and dz <= 12.0 and en.ai_cooldown <= 8:
		EnemyAICommon.update_facing_to_target(en, target, true)
		en.start_rom_attack(0x3C, 4, 0.0, 42)
		return

	# @rom 0x013EFA..0x013F46: Pre-strike hesitation submode ($ce == 8)
	# Galsia/Donovan pauses in front of player for ($fc + rand($fd)) frames before throwing jab 0x3A,
	# giving an approaching player the authentic Mega Drive window to walk in and Front-Grab!
	var strike_x: float = 72.0 if en.held_weapon_slug == "pipe" else 44.0
	if en.ai_submode == 8:
		if dz > 7.0 or dx > strike_x:
			EnemyAICommon.roll_personality_submode(en, prng)
			return
		en.play_anim(0x00, true, false)
		en.step_animation()
		en.ai_timer -= 1
		if en.ai_timer < 0:
			en.ai_submode = 2
			EnemyAICommon.update_facing_to_target(en, target, true)
			if en.rom_eid == "0x0A" and (en._attack_cycle_idx & 1) == 1 and dx <= 38.0:
				en.start_rom_attack(0x3C, 6, 0.0, 46)
			else:
				en.start_rom_attack(0x3A, 5, 0.0, 38)
		return

	# @rom 0x013ECE..0x013EEA & 0x014008..0x01407C: Enter strike or pre-strike hesitation ($ce = 8)
	if dz <= 7.0 and dx <= strike_x and en.ai_cooldown <= 0:
		EnemyAICommon.update_facing_to_target(en, target, true)
		if en.held_weapon_slug == "pipe":
			# @rom 0x01406E: Pipe overhead smash (anim 0x3E = 62, immediate windup)
			var p_windup: int = maxi(6, (int(en.personality_row.get("atk_param_fc", 17)) + prng.rand_u8(int(en.personality_row.get("atk_param_fd", 20)))) >> 1)
			en.start_rom_attack(0x3E, p_windup, 0.0, 52)
		else:
			# @rom 0x01403C..0x014052: $ce = 8, $d0 = $fc + rand($fd)
			en.ai_submode = 8
			en.ai_timer = int(en.personality_row.get("atk_param_fc", 17)) + prng.rand_u8(int(en.personality_row.get("atk_param_fd", 20)))
			en.play_anim(0x00, true, false)
		return

	# @rom 0x013DDC..0x013DE8: Too close (< 24px) while on cooldown -> step back
	if d0_dist < 24.0 and en.ai_submode != 5:
		EnemyAICommon.enter_submode_retreat(en, prng)

	if EnemyAICommon.step_standard_submode(en, target, 0x02, z_min, z_max, cam_min_x, cam_max_x, other_enemies):
		if d0_dist > 200.0:
			EnemyAICommon.enter_submode_far_chase(en, prng)
		elif d0_dist > 184.0:
			EnemyAICommon.enter_submode_flank(en, prng)
		else:
			EnemyAICommon.roll_personality_submode(en, prng)


## @rom 0x0165B2..0x016B69: Signal (long slide tackle 0x36 = 54 + close shoulder throw 0x30 = 48).
static func step_signal(
	en: EnemyFighter,
	target: PlayerFighter,
	prng: RomPrng,
	z_min: float,
	z_max: float,
	cam_min_x: float,
	cam_max_x: float,
	other_enemies: Array
) -> void:
	EnemyAICommon.update_facing_to_target(en, target)
	var dx: float = absf(target.pos_x - en.pos_x)
	var dz: float = absf(target.pos_z - en.pos_z)

	if dz <= 7.0 and en.ai_cooldown <= 0:
		if dx <= 22.0 and target.pos_y <= 0.0:
			# @rom 0x016860: Point-blank shoulder throw (anim 0x30 = 48, 16 dmg, knockdown)
			EnemyAICommon.update_facing_to_target(en, target, true)
			en.start_rom_attack(0x30, 6, 0.0, 54, "", 0.0, 16, true)
			return
		elif dx >= 32.0 and dx <= 76.0:
			# @rom 0x016958: Signature sliding kick (anim 0x36 = 54, reach 58, rush 2.5 px/f, kd)
			EnemyAICommon.update_facing_to_target(en, target, true)
			en.start_rom_attack(0x36, 8, 2.5, 56)
			return

	if EnemyAICommon.step_standard_submode(en, target, 0x02, z_min, z_max, cam_min_x, cam_max_x, other_enemies):
		if dx + dz > 160.0:
			EnemyAICommon.enter_submode_direct(en, prng)
		else:
			EnemyAICommon.roll_personality_submode(en, prng)


## @rom 0x015B04..0x01634F: Electra (whip lash 0x34 = 52 + high-voltage electric whip 0x38 = 56).
static func step_electra(
	en: EnemyFighter,
	target: PlayerFighter,
	prng: RomPrng,
	z_min: float,
	z_max: float,
	cam_min_x: float,
	cam_max_x: float,
	other_enemies: Array
) -> void:
	EnemyAICommon.update_facing_to_target(en, target)
	var dx: float = absf(target.pos_x - en.pos_x)
	var dz: float = absf(target.pos_z - en.pos_z)

	if dz <= 7.0 and en.ai_cooldown <= 0:
		if dx >= 48.0 and dx <= 85.0:
			# @rom 0x015E72: Long-reach electric whip shock (anim 0x38 = 56, reach 80, dmg 24, kd)
			EnemyAICommon.update_facing_to_target(en, target, true)
			en.start_rom_attack(0x38, 10, 0.0, 58, "", 0.0, 20, true)
			return
		elif dx <= 54.0:
			# @rom 0x015E32: Snap whip lash (anim 0x34 = 52, reach 54, dmg 8, kd)
			EnemyAICommon.update_facing_to_target(en, target, true)
			en.start_rom_attack(0x34, 8, 0.0, 44)
			return

	if dx < 28.0 and en.ai_submode != 5:
		EnemyAICommon.enter_submode_retreat(en, prng)

	if EnemyAICommon.step_standard_submode(en, target, 0x04, z_min, z_max, cam_min_x, cam_max_x, other_enemies):
		if dx + dz > 160.0:
			EnemyAICommon.enter_submode_direct(en, prng)
		else:
			EnemyAICommon.roll_personality_submode(en, prng)


## @rom 0x01C5CA..0x01D58D: Biker / Storm / Fog (pipe smash 0x3C = 60, charging tackle 0x3A = 58, headbutt 0x38 = 56).
static func step_biker(
	en: EnemyFighter,
	target: PlayerFighter,
	prng: RomPrng,
	z_min: float,
	z_max: float,
	cam_min_x: float,
	cam_max_x: float,
	other_enemies: Array
) -> void:
	EnemyAICommon.update_facing_to_target(en, target)
	var dx: float = absf(target.pos_x - en.pos_x)
	var dz: float = absf(target.pos_z - en.pos_z)

	if dz <= 7.0 and en.ai_cooldown <= 0:
		EnemyAICommon.update_facing_to_target(en, target, true)
		if en.held_weapon_slug == "pipe" and dx <= 74.0:
			en.start_rom_attack(0x3C, 9, 0.0, 50)
			return
		elif dx >= 52.0 and dx <= 96.0:
			en.start_rom_attack(0x3A, 8, 2.0, 52)
			return
		elif dx <= 46.0:
			en.start_rom_attack(0x38, 6, 0.0, 38)
			return

	if EnemyAICommon.step_standard_submode(en, target, 0x04, z_min, z_max, cam_min_x, cam_max_x, other_enemies):
		EnemyAICommon.roll_personality_submode(en, prng)
