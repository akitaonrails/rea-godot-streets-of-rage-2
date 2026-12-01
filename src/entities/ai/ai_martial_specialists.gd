class_name AIMartialSpecialists
extends RefCounted
## M68000 AI state machines for Streets of Rage 2 martial artists & heavy specialists:
##   - big_ben (0x18):                                    @rom 0x016B6A..0x01751B
##   - hakuyo (0x1A):                                     @rom 0x0184D2..0x01907D
##   - raven (0x1E):                                      @rom 0x01907E..0x0199BF
##   - ninja_unarmed (0x16), katana (0x34), kunai (0x36): @rom 0x01A976..0x01C10F


## @rom 0x016DD6..0x01751B: Big Ben (jumping belly splash 0x36 = 54, fire breath 0x38 = 56, heavy slap 0x32 = 50).
static func step_big_ben(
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
		if dx >= 62.0 and dx <= 110.0:
			if (en._attack_cycle_idx & 1) == 0:
				# @rom 0x0172EA: Jumping belly splash (anim 0x36 = 54, airborne arc + forward rush)
				en.start_rom_attack(0x36, 8, 2.2, 60, "", 0.0, 20, true, 3.75)
			else:
				# @rom 0x0173DC: Flame breath stream (anim 0x38 = 56, spawns fire projectile)
				en.start_rom_attack(0x38, 10, 0.0, 64, "fire", 3.2, 16, true)
			return
		elif dx <= 50.0:
			en.start_rom_attack(0x32, 8, 0.0, 48)
			return

	if EnemyAICommon.step_standard_submode(en, target, 0x04, z_min, z_max, cam_min_x, cam_max_x, other_enemies):
		if dx + dz > 160.0:
			EnemyAICommon.enter_submode_direct(en, prng)
		else:
			EnemyAICommon.roll_personality_submode(en, prng)


## @rom 0x018752..0x01907D: Hakuyo Kung-Fu master (flying kick 0x38 = 56, palm/high-kick 0x30/0x32/0x34).
static func step_hakuyo(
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
		if dx >= 58.0 and dx <= 96.0:
			# @rom 0x018B7C: Flying jump kick (anim 0x38 = 56, airborne lunge)
			en.start_rom_attack(0x38, 6, 2.4, 46, "", 0.0, 8, true, 3.25)
			return
		elif dx <= 56.0:
			var seq_anim: int = 0x30 if (en._attack_cycle_idx % 3 == 0) else (0x34 if (en._attack_cycle_idx % 3 == 1) else 0x32)
			en.start_rom_attack(seq_anim, 5, 0.0, 34)
			return

	if EnemyAICommon.step_standard_submode(en, target, 0x06, z_min, z_max, cam_min_x, cam_max_x, other_enemies):
		EnemyAICommon.roll_personality_submode(en, prng)


## @rom 0x01930A..0x0199BF: Raven (rapid 5-hit kick/claw flurry 0x30..0x38).
static func step_raven(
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

	if dz <= 7.0 and dx <= 56.0 and en.ai_cooldown <= 0:
		EnemyAICommon.update_facing_to_target(en, target, true)
		var flurry: Array[int] = [0x30, 0x32, 0x34, 0x36, 0x38]
		var anim_id: int = flurry[en._attack_cycle_idx % flurry.size()]
		var is_last: bool = (anim_id == 0x38)
		en.start_rom_attack(anim_id, 4, 0.8, 42 if is_last else 12, "", 0.0, 8 if is_last else 4, is_last)
		return

	if EnemyAICommon.step_standard_submode(en, target, 0x06, z_min, z_max, cam_min_x, cam_max_x, other_enemies):
		EnemyAICommon.roll_personality_submode(en, prng)


## @rom 0x01AD20..0x01C10F: Ninja Unarmed (0x16), Katana (0x34), and Kunai (0x36).
static func step_ninja(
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
		if en.held_weapon_slug == "katana" and dx <= 88.0:
			# @rom 0x01B700+: Katana 3-slash techniques (0x42 = 66, 0x44 = 68, 0x46 = 70)
			var kat_anims: Array[int] = [0x42, 0x44, 0x46]
			var ka: int = kat_anims[en._attack_cycle_idx % kat_anims.size()]
			en.start_rom_attack(ka, 6, 1.0, 44)
			return
		elif en.held_weapon_slug == "kunai" and dx >= 76.0 and dx <= 196.0:
			# @rom 0x01BA28: Kunai throw (speed 6.0 px/f, dmg 14, kd)
			en.start_rom_attack(0x48, 7, 0.0, 56, "kunai", 6.0, 14, true)
			return
		elif dx >= 56.0 and dx <= 96.0:
			# Flying dropkick (anim 0x36 = 54)
			en.start_rom_attack(0x36, 5, 2.5, 42, "", 0.0, 8, true, 3.0)
			return
		elif dx <= 48.0:
			var u_anims: Array[int] = [0x3A, 0x3C, 0x3E]
			var ua: int = u_anims[en._attack_cycle_idx % u_anims.size()]
			en.start_rom_attack(ua, 4, 0.0, 30)
			return

	if EnemyAICommon.step_standard_submode(en, target, 0x06, z_min, z_max, cam_min_x, cam_max_x, other_enemies):
		if not EnemyAICommon.roll_personality_submode(en, prng):
			# @rom 0x01B4A0: Handspring flip reposition
			EnemyAICommon.enter_submode_flank(en, prng)
			en.ai_speed_q4 = 32
