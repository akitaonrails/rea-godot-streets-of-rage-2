class_name EnemyAI
extends RefCounted
## Master M68000 0x00DDA6 / 0x00DDF0 Enemy & Boss AI Module Dispatcher.
##
## @rom 0x00DDA6..0x00DE4F (Master 21-class jump table)
## @rom 0x011DB0..0x020BF0 (18 contiguous M68000 AI modules)
## Dispatches by module_id extracted into assets/data/enemy_ai_tables.json.


static func choose_valid_attack(enemy_data: Dictionary, cycle_idx: int) -> Dictionary:
	var eid_hex := String(enemy_data.get("rom_eid", "0x08"))
	var cls_info: Dictionary = AssetRegistry.get_enemy_ai_class(eid_hex)
	var verified: Dictionary = cls_info.get("verified_attacks", {})
	if not verified.is_empty():
		var keys: Array = verified.keys()
		keys.sort()
		return verified[keys[cycle_idx % keys.size()]]

	var attacks: Dictionary = enemy_data.get("attacks", {})
	var valid_moves: Array[Dictionary] = []
	for k in attacks.keys():
		var mv: Dictionary = attacks[k]
		var hbs: Array = mv.get("hitboxes", [])
		if not hbs.is_empty() and absf(float(hbs[0].get("reach_x", 0.0))) > 0.0:
			valid_moves.append(mv)
	if valid_moves.is_empty():
		return {}
	return valid_moves[cycle_idx % valid_moves.size()]


static func step_active_ai(
	en: EnemyFighter,
	target: PlayerFighter,
	prng: RomPrng,
	z_min: float,
	z_max: float,
	cam_min_x: float,
	cam_max_x: float,
	other_enemies: Array
) -> void:
	if en.module_id == "vehelits":
		AIBosses.step_vehelits(en, target, prng, z_min, z_max, cam_min_x, cam_max_x)
		en.step_animation()
		return

	if target == null:
		en.play_anim(RomProvenance.ENEMY_ANIM_IDLE, true, false)
		en.step_animation()
		return

	match en.module_id:
		"galsia_donovan":
			AIStreetRegulars.step_galsia_donovan(en, target, prng, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		"signal":
			AIStreetRegulars.step_signal(en, target, prng, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		"electra":
			AIStreetRegulars.step_electra(en, target, prng, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		"biker":
			AIStreetRegulars.step_biker(en, target, prng, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		"big_ben":
			AIMartialSpecialists.step_big_ben(en, target, prng, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		"hakuyo":
			AIMartialSpecialists.step_hakuyo(en, target, prng, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		"raven":
			AIMartialSpecialists.step_raven(en, target, prng, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		"ninja":
			AIMartialSpecialists.step_ninja(en, target, prng, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		"jack":
			AIBosses.step_jack(en, target, prng, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		"barbon":
			AIBosses.step_barbon(en, target, prng, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		"jet":
			AIBosses.step_jet(en, target, prng, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		"zamza":
			AIBosses.step_zamza(en, target, prng, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		"r_bear":
			AIBosses.step_r_bear(en, target, prng, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		"abadede":
			AIBosses.step_abadede(en, target, prng, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		"particle":
			AIBosses.step_particle(en, target, prng, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		"mr_x":
			AIBosses.step_mr_x(en, target, prng, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		"shiva":
			AIBosses.step_shiva(en, target, prng, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		_:
			AIStreetRegulars.step_galsia_donovan(en, target, prng, z_min, z_max, cam_min_x, cam_max_x, other_enemies)

	if en.state == EnemyFighter.State.APPROACH:
		en.step_animation()
