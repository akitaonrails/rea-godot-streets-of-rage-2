class_name AIBosses
extends RefCounted
## M68000 AI state machines for all 10 Streets of Rage 2 sub-bosses & stage bosses:
##   - jack (0x0C):     @rom 0x014426..0x014DB1
##   - barbon (0x0E):   @rom 0x014DB2..0x0158F7
##   - jet (0x20):      @rom 0x0199C0..0x01A975
##   - zamza (0x22):    @rom 0x01751C..0x0184D1
##   - r_bear (0x24):   @rom 0x011DB0..0x012947
##   - abadede (0x26):  @rom 0x012948..0x013A59
##   - particle (0x2C): @rom 0x01D58E..0x01E673
##   - mr_x (0x30):     @rom 0x01E674..0x01F625
##   - shiva (0x32):    @rom 0x01F626..0x0207F1
##   - vehelits (0x3A): @rom 0x0207F2..0x020BF0


## @rom 0x014664..0x014DB1: Jack (1-knife inventory: slash <120px, 1x knife throw >=120px, unarmed jab/slide, off-axis 0x08 knife-juggle draw).
static func step_jack(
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
	var d0_dist: float = dx + dz

	if en.ai_cooldown <= 0:
		if dz <= 7.0:
			EnemyAICommon.update_facing_to_target(en, target, true)
			if en.held_weapon_slug == "knife":
				if dx < 120.0:
					# @rom 0x014922 -> 0x014C98: Close lunging knife slash (anim 0x3E = 62, keeps knife)
					en.start_rom_attack(0x3E, 8, 2.0, 42)
				else:
					# @rom 0x01492A -> 0x014CF0: Single horizontal knife throw (anim 0x40 = 64, 8.0 px/f, consumes knife!)
					en.held_weapon_slug = ""
					en.start_rom_attack(0x40, 8, 0.0, 56, "knife", 8.0, 16, true)
					EnemyAICommon.enter_submode_flank(en, prng)
				return
			else:
				if d0_dist < 24.0:
					# @rom 0x01490C -> 0x01481C: Unarmed sweep/slide kick (anim 0x3C = 60)
					en.start_rom_attack(0x3C, 6, 1.8, 44)
					return
				elif dx <= 50.0:
					# @rom 0x01492E -> 0x0147DE: Unarmed jab -> slide kick (0x3A / 0x3C)
					var u_anim: int = 0x3A if (en._attack_cycle_idx & 1) == 0 else 0x3C
					en.start_rom_attack(u_anim, 6, 1.2 if u_anim == 0x3C else 0.0, 34)
					return
		elif en.held_weapon_slug == "" and dx >= 80.0:
			# @rom 0x01493A..0x014B28: Step off Z-lane & toss/catch a fresh knife (anim 0x08)
			en.begin_weapon_draw("knife", 0x08, 26, 10 + prng.rand_range(24))
			return

	# If unarmed and mid-range on same Z-lane, step off-axis so he can draw or close in (@rom 0x014966)
	if en.held_weapon_slug == "" and dz <= 7.0 and dx > 50.0 and en.ai_submode not in [1, 4]:
		EnemyAICommon.enter_submode_flank(en, prng)

	if EnemyAICommon.step_standard_submode(en, target, 0x04, z_min, z_max, cam_min_x, cam_max_x, other_enemies):
		if d0_dist > 184.0:
			EnemyAICommon.enter_submode_far_chase(en, prng)
		else:
			EnemyAICommon.roll_personality_submode(en, prng)


## @rom 0x015058..0x0158F7: Barbon (preemptive/reactive high block, 3-kick & lunging roundhouse combo, anti-air spin kick, choke slam).
static func step_barbon(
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
	var d0_dist: float = dx + dz

	if dz <= 8.0:
		# @rom 0x0152F6..0x015348: Preemptive high guard (anim 0x1C = 28) if player attacks toward Barbon
		var player_attacking: bool = target.state in [PlayerFighter.State.ATTACK, PlayerFighter.State.BLITZ]
		var facing_each_other: bool = (target.facing != en.facing)
		if dx >= 20.0 and dx < 62.0 and player_attacking and facing_each_other and en.guard_frames <= 0:
			en.enter_guard_stance(15 + prng.rand_range(25), 0.0)
			return

		# @rom 0x015304 -> 0x015242: Anti-air lunging roundhouse kick (anim 0x3E = 62)
		if target.pos_y > 8.0 and dx <= 74.0 and en.ai_cooldown <= 6:
			EnemyAICommon.update_facing_to_target(en, target, true)
			en.start_rom_attack(0x3E, 5, 2.0, 30)
			return

		if en.ai_cooldown <= 0:
			EnemyAICommon.update_facing_to_target(en, target, true)
			# @rom 0x01535A..0x015388: Point-blank neck-choke slam (anim 0x30 = 48 -> throw)
			if dx < 22.0 and target.pos_y <= 0.0 and prng.rand_range(256) < maxi(64, int(en.personality_row.get("atk_param_fc", 96))):
				en.start_rom_attack(0x30, 6, 0.0, 38, "", 0.0, 20, true)
				return
			# @rom 0x015180..0x015276: 3-kick combo (0x3A -> 0x3A -> 0x3C axe kick or 0x3E lunging spin kick)
			if dx <= 62.0:
				var step_mod: int = en._attack_cycle_idx % 3
				if step_mod < 2:
					en.start_rom_attack(0x3A, 4 + prng.rand_range(4), 0.5, 10)
				else:
					en.start_rom_attack(0x3C if dx <= 54.0 else 0x3E, 6, 1.8 if dx > 54.0 else 0.6, 34)
				return
			elif dx <= 76.0:
				# @rom 0x015242 -> 0x01562A: Lunging spinning roundhouse kick (anim 0x3E = 62)
				en.start_rom_attack(0x3E, 6, 2.2, 36)
				return

	if EnemyAICommon.step_standard_submode(en, target, 0x04, z_min, z_max, cam_min_x, cam_max_x, other_enemies):
		if d0_dist > 160.0:
			# @rom 0x0152C4: Fast approach ($d6 = 21/16 px/f)
			en.ai_submode = 2
			en.ai_speed_q4 = 21
			en.ai_timer = 15 + prng.rand_range(20)
		else:
			EnemyAICommon.roll_personality_submode(en, prng)


## @rom 0x019CE8..0x01A975: Jet (airborne jetpack hover pos_y=26 + high-speed swoop dive 0x34 = 52 + air knee 0x30 = 48).
static func step_jet(
	en: EnemyFighter,
	target: PlayerFighter,
	prng: RomPrng,
	z_min: float,
	z_max: float,
	cam_min_x: float,
	cam_max_x: float,
	other_enemies: Array
) -> void:
	# @rom 0x01A0C6: Maintain jetpack hover altitude (26px) with deterministic 4-px bob
	var bob_table: Array[float] = [24.0, 25.0, 26.0, 27.0, 28.0, 27.0, 26.0, 25.0]
	en.pos_y = bob_table[(en.ai_tick >> 3) & 7]

	EnemyAICommon.update_facing_to_target(en, target)
	var dx: float = absf(target.pos_x - en.pos_x)
	var dz: float = absf(target.pos_z - en.pos_z)

	if dz <= 8.0 and en.ai_cooldown <= 0:
		EnemyAICommon.update_facing_to_target(en, target, true)
		if dx >= 56.0 and dx <= 196.0:
			# @rom 0x01A26E: High-speed jetpack swoop dive (anim 0x34 = 52, drops to hit height)
			en.pos_y = 8.0
			en.start_rom_attack(0x34, 6, 3.2, 48)
			return
		elif dx <= 48.0:
			en.pos_y = 10.0
			en.start_rom_attack(0x30, 5, 1.8, 38)
			return

	if EnemyAICommon.step_standard_submode(en, target, 0x06, z_min, z_max, cam_min_x, cam_max_x, other_enemies):
		EnemyAICommon.roll_personality_submode(en, prng)


## @rom 0x01783C..0x0184D1: Zamza (claw roll 0x32 = 50, diving claw 0x38 = 56, anti-air rising claw 0x3A = 58, close slash 0x34 = 52).
static func step_zamza(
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

	# Iconic anti-air rising claw when player jumps
	if target.pos_y > 10.0 and dx <= 56.0 and dz <= 12.0 and en.ai_cooldown <= 8:
		EnemyAICommon.update_facing_to_target(en, target, true)
		en.start_rom_attack(0x3A, 4, 1.6, 38, "", 0.0, 12, true, 3.5)
		return

	if dz <= 7.0 and en.ai_cooldown <= 0:
		EnemyAICommon.update_facing_to_target(en, target, true)
		if dx >= 68.0 and dx <= 160.0:
			if (en._attack_cycle_idx & 1) == 0:
				en.start_rom_attack(0x32, 6, 3.0, 44)
			else:
				en.start_rom_attack(0x38, 6, 2.8, 46, "", 0.0, 12, true, 3.75)
			return
		elif dx <= 50.0:
			en.start_rom_attack(0x34, 5, 0.8, 32)
			return

	if EnemyAICommon.step_standard_submode(en, target, 0x0C, z_min, z_max, cam_min_x, cam_max_x, other_enemies):
		EnemyAICommon.roll_personality_submode(en, prng)


## @rom 0x01201A..0x012947: R. Bear (jab-straight-uppercut 0x30/0x32/0x34, rolling jump headbutt 0x38 = 56, bearhug 0x3A = 58).
static func step_r_bear(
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

	if dz <= 8.0 and en.ai_cooldown <= 0:
		EnemyAICommon.update_facing_to_target(en, target, true)
		if dx <= 32.0 and (en._attack_cycle_idx % 3 == 2):
			# @rom 0x01236A: Bearhug backbreaker (anim 0x3A = 58)
			en.start_rom_attack(0x3A, 6, 0.0, 46, "", 0.0, 20, true)
			return
		elif dx >= 68.0 and dx <= 144.0:
			# @rom 0x0124A2: Rolling jump headbutt (anim 0x38 = 56)
			en.start_rom_attack(0x38, 7, 2.4, 48, "", 0.0, 16, true, 3.25)
			return
		elif dx <= 65.0:
			var b_seq: Array[int] = [0x30, 0x32, 0x34]
			var ba: int = b_seq[en._attack_cycle_idx % b_seq.size()]
			en.start_rom_attack(ba, 5, 0.6, 36 if ba == 0x34 else 12)
			return

	if EnemyAICommon.step_standard_submode(en, target, 0x06, z_min, z_max, cam_min_x, cam_max_x, other_enemies):
		EnemyAICommon.roll_personality_submode(en, prng)


## @rom 0x012C00..0x013A59: Abadede (charging lariat 0x3A = 58, double-fist hammer 0x40 = 64, jab 0x32 = 50).
static func step_abadede(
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

	if dz <= 9.0 and en.ai_cooldown <= 0:
		EnemyAICommon.update_facing_to_target(en, target, true)
		if dx >= 72.0 and dx <= 168.0:
			# @rom 0x01342A: Super-armor charging clothesline (anim 0x3A = 58, rush 2.8 px/f, knockdown)
			en.start_rom_attack(0x3A, 8, 2.8, 48, "", 0.0, 20, true)
			return
		elif dx <= 52.0:
			var ab_anim: int = 0x40 if (en._attack_cycle_idx & 1) == 1 else 0x32
			en.start_rom_attack(ab_anim, 6, 0.5, 36 if ab_anim == 0x40 else 16)
			return

	if EnemyAICommon.step_standard_submode(en, target, 0x06, z_min, z_max, cam_min_x, cam_max_x, other_enemies):
		EnemyAICommon.roll_personality_submode(en, prng)


## @rom 0x01D812..0x01E673: Particle robot (laser beam at >=86px + rocket arm punch 0x34/0x38 up close).
static func step_particle(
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

	if dz <= 8.0 and en.ai_cooldown <= 0:
		EnemyAICommon.update_facing_to_target(en, target, true)
		if dx >= 80.0 and dx <= 220.0:
			# @rom 0x01E100: Optic/chest laser beam
			en.start_rom_attack(0x38, 9, 0.0, 52, "laser", 6.5, 16, true)
			return
		elif dx <= 56.0:
			en.start_rom_attack(0x34, 6, 1.2, 38)
			return

	if EnemyAICommon.step_standard_submode(en, target, 0x04, z_min, z_max, cam_min_x, cam_max_x, other_enemies):
		EnemyAICommon.roll_personality_submode(en, prng)


## @rom 0x01E8BC..0x01F625: Mr. X (dx < 58 overhead rifle-butt smash 0x30 = 48; dx >= 58 3-round Tommy-gun burst 0x36 = 54 + arena sprint).
static func step_mr_x(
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

	# @rom 0x01EB38..0x01EB50: On-lane combat split at dx == 58 ($3A)
	if dz <= 8.0 and en.ai_cooldown <= 0:
		EnemyAICommon.update_facing_to_target(en, target, true)
		if dx < 58.0:
			# @rom 0x01EBA6: Rifle-butt overhead smash (anim 0x30 = 48, knockdown)
			en.start_rom_attack(0x30, 6, 0.8, 34, "", 0.0, 18, true)
		else:
			# @rom 0x01EB72..0x01ED60: Sweeping Thompson SMG 3-round burst (anim 0x36 = 54)
			en.burst_shots_left = 2
			en.burst_shot_timer = 5
			en.start_rom_attack(0x36, 8, 0.0, 48, "bullet", 6.0, 12, false)
		return

	if EnemyAICommon.step_standard_submode(en, target, 0x04, z_min, z_max, cam_min_x, cam_max_x, other_enemies):
		if not EnemyAICommon.roll_personality_submode(en, prng):
			# @rom 0x01EB5E: Throne-room sprint ($d6 = 32 -> 2.0 px/f) to opposite side of screen
			en.ai_submode = 1
			en.ai_speed_q4 = 32
			en.ai_dir8 = 2 if (en.pos_x - cam_min_x) < 128.0 else 6
			en.ai_timer = 40


## @rom 0x01F800..0x0207F1: Shiva (frontal block, Final Crash blitz 0x38 = 56, 3-palm combo 0x30/0x32/0x34, crescent kick 0x3A = 58).
static func step_shiva(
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

	if dz <= 9.0 and en.ai_cooldown <= 0:
		EnemyAICommon.update_facing_to_target(en, target, true)
		if dx >= 78.0 and dx <= 168.0:
			# @rom 0x01FF80: Final Crash flying blitz (anim 0x38 = 56, rush 3.2 px/f, 16dmg, kd)
			en.start_rom_attack(0x38, 6, 3.2, 40, "", 0.0, 18, true)
			return
		elif target.pos_y > 8.0 and dx <= 72.0:
			# Anti-air crescent kick
			en.start_rom_attack(0x38, 4, 1.4, 30, "", 0.0, 14, true)
			return
		elif dx <= 68.0:
			var sh_seq: Array[int] = [0x30, 0x32, 0x38]
			var sa: int = sh_seq[en._attack_cycle_idx % sh_seq.size()]
			var is_fin: bool = (sa == 0x38)
			en.start_rom_attack(sa, 4, 1.4 if is_fin else 0.6, 32 if is_fin else 10)
			return

	if EnemyAICommon.step_standard_submode(en, target, 0x04, z_min, z_max, cam_min_x, cam_max_x, other_enemies):
		EnemyAICommon.roll_personality_submode(en, prng)


## @rom 0x020822..0x020BF0: Vehelits flying alien boss (80-frame 3D undulating flight in anim 0x30 = 48).
static func step_vehelits(
	en: EnemyFighter,
	_target: PlayerFighter,
	prng: RomPrng,
	z_min: float,
	z_max: float,
	cam_min_x: float,
	cam_max_x: float
) -> void:
	# @rom 0x0209E0..0x020A78: Pick a new 3D waypoint every 80 frames ($50)
	if en.ai_timer <= 0:
		var tx: float = cam_min_x + float(prng.rand_range(288))
		var tz: float = clampf(z_min + float(prng.rand_range(maxi(8, int(z_max - z_min)))), z_min, z_max)
		var ty: float = 8.0 + float(prng.rand_range(28))
		en.vel_x = (tx - en.pos_x) / 80.0
		en.vel_z = (tz - en.pos_z) / 80.0
		en.vel_y = (ty - en.pos_y) / 80.0
		en.ai_timer = 80
		en.facing = 1 if en.vel_x >= 0.0 else -1

	en.ai_timer -= 1
	en.pos_x = clampf(en.pos_x + en.vel_x, cam_min_x - 16.0, cam_max_x + 16.0)
	en.pos_z = clampf(en.pos_z + en.vel_z, z_min, z_max)
	en.pos_y = clampf(en.pos_y + en.vel_y, 4.0, 40.0)
	en.active_attack_reach = 32.0
	en.active_attack_dmg = 16
	en.active_attack_kd = true
	en.play_anim(0x30, true, false)
