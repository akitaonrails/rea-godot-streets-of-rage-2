class_name EnemyAI
extends RefCounted
## Class-specific enemy & boss AI behaviors, crowd/slot flanking, and attack selection.
##
## @rom 0x1EF49C (Enemy Wave Scripts), 0x002AA6+ (Enemy Attack Hitbox Tables).
## All 21 enemy classes share crowd/slot spacing (max 2 non-boss active attackers)
## while bosses & specialists override range, lunge, guard-counter, and projectiles.


static func get_desired_range(enemy_slug: String, is_boss: bool) -> float:
	match enemy_slug:
		"mr_x": return 135.0
		"particle": return 120.0
		"jack", "ninja_kunai": return 105.0
		"signal", "jet", "zamza", "abadede": return 88.0
		"electra": return 72.0
		"big_ben": return 68.0
		_: return 48.0 if is_boss else 38.0


static func get_rush_multiplier(enemy_slug: String) -> float:
	match enemy_slug:
		"signal": return 3.0
		"jet", "zamza", "biker": return 2.4
		"abadede", "r_bear": return 2.0
		"barbon", "shiva": return 1.8
		_: return 0.0


static func choose_valid_attack(enemy_data: Dictionary, cycle_idx: int) -> Dictionary:
	## Pick only ROM attacks with reach_x > 0 (skips Barbon's 0-reach anim_0x32 & Jack's 0-reach jump_down).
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


static func step_approach(
	en: EnemyFighter,
	target: PlayerFighter,
	z_min: float,
	z_max: float,
	cam_min_x: float,
	cam_max_x: float,
	other_enemies: Array
) -> void:
	if target == null:
		en.play_anim(RomProvenance.ENEMY_ANIM_IDLE, true, false)
		en.step_animation()
		return

	en.facing = 1 if target.pos_x >= en.pos_x else -1
	var dist_x := absf(target.pos_x - en.pos_x)
	var dz := target.pos_z - en.pos_z
	var my_dist := dist_x + absf(dz) * 1.4

	# Crowd/slot flanking: at most 2 non-boss enemies engage simultaneously; outer peers circle & separate.
	var closer_peers := 0
	var active_attackers := 0
	var sep_x := 0.0
	var sep_z := 0.0
	for oe in other_enemies:
		if not is_instance_valid(oe) or oe == en or not (oe is EnemyFighter) or oe.hp <= 0:
			continue
		if oe.state in [EnemyFighter.State.ATTACK_WINDUP, EnemyFighter.State.ATTACK_ACTIVE]:
			active_attackers += 1
		if oe.state in [EnemyFighter.State.APPROACH, EnemyFighter.State.IDLE_PAUSE, EnemyFighter.State.ATTACK_WINDUP, EnemyFighter.State.ATTACK_ACTIVE]:
			var od: float = absf(target.pos_x - oe.pos_x) + absf(target.pos_z - oe.pos_z) * 1.4
			if od < my_dist - 4.0:
				closer_peers += 1
			var pdx: float = en.pos_x - oe.pos_x
			var pdz: float = en.pos_z - oe.pos_z
			if absf(pdx) < 22.0 and absf(pdz) < 12.0:
				sep_x += (1.0 if pdx >= 0.0 else -1.0) * 0.45
				sep_z += (1.0 if pdz >= 0.0 else -1.0) * 0.25

	var is_outer_circle := (not en.is_boss) and (closer_peers >= 2 or active_attackers >= 2)

	# Donovan & Zamza iconic anti-air uppercut when player jumps nearby
	if en.enemy_slug in ["donovan", "zamza"] and target.pos_y > 12.0 and dist_x <= 48.0 and absf(dz) <= 12.0 and en.ai_cooldown <= 10:
		en.begin_enemy_attack(true)
		return

	var desired_range := get_desired_range(en.enemy_slug, en.is_boss)
	var ring_range := desired_range + 64.0 if is_outer_circle else desired_range
	var target_z := clampf(target.pos_z + (float(en.flank_side) * 24.0 if is_outer_circle else 0.0), z_min, z_max)
	var desired_x := target.pos_x + float(en.flank_side) * ring_range
	var dx := desired_x - en.pos_x
	var move_dz := target_z - en.pos_z

	if en.enemy_slug == "jet":
		# Deterministic 60Hz hover oscillation (replaced by full 0x00DE00 Jet state machine in M3)
		en.pos_y = 22.0 + sin(float(en.ai_tick) * 0.1) * 4.0

	var in_strike_x := dist_x <= (desired_range + 12.0)
	if en.enemy_slug == "jack":
		in_strike_x = (dist_x >= 56.0 and dist_x <= 220.0) or dist_x <= 40.0
	var in_strike_z := absf(dz) <= (16.0 if en.enemy_slug in ["jack", "mr_x", "particle"] else 10.0)

	if not is_outer_circle and in_strike_x and in_strike_z and en.ai_cooldown <= 0:
		en.last_attack_was_ranged = (en.enemy_slug == "jack" and dist_x >= 56.0) or (en.enemy_slug in ["mr_x", "particle", "ninja_kunai"])
		en.begin_enemy_attack(false)
		return

	var moved := false
	if en.enemy_slug == "jack" and dist_x < 52.0 and en.ai_cooldown > 0:
		en.pos_x = clampf(en.pos_x - float(en.facing) * en.walk_vx * 1.1, cam_min_x - 12.0, cam_max_x + 12.0)
		moved = true
	elif absf(dx) > 6.0:
		en.pos_x = clampf(en.pos_x + signf(dx) * en.walk_vx + sep_x, cam_min_x - 24.0, cam_max_x + 24.0)
		moved = true
	elif absf(sep_x) > 0.05:
		en.pos_x = clampf(en.pos_x + sep_x, cam_min_x - 24.0, cam_max_x + 24.0)

	if absf(move_dz) > 3.0:
		en.pos_z = clampf(en.pos_z + signf(move_dz) * en.walk_vz + sep_z, z_min, z_max)
		moved = true
	elif absf(sep_z) > 0.05:
		en.pos_z = clampf(en.pos_z + sep_z, z_min, z_max)

	en.play_anim(RomProvenance.ENEMY_ANIM_WALK if (moved and en._anim_map.has(RomProvenance.ENEMY_ANIM_WALK)) else RomProvenance.ENEMY_ANIM_IDLE, true, false)
	en.step_animation()


static func fire_class_projectile(en: EnemyFighter) -> void:
	match en.enemy_slug:
		"mr_x":
			en.burst_shots_left = 2 # +1 immediate = 3-round Thompson SMG burst
			en.burst_shot_timer = 5
			en.projectile_fired.emit("bullet", en.pos_x + float(en.facing) * 20.0, 48.0, en.pos_z, en.facing, 6.0, 12, false)
			en.sfx_requested.emit("gun_shot")
		"particle":
			en.projectile_fired.emit("laser", en.pos_x + float(en.facing) * 20.0, 48.0, en.pos_z, en.facing, 6.5, 16, true)
			en.sfx_requested.emit("laser_beam")
		"big_ben":
			en.projectile_fired.emit("fire", en.pos_x + float(en.facing) * 20.0, 42.0, en.pos_z, en.facing, 3.2, 16, true)
			en.sfx_requested.emit("special_burst")
		"jack", "ninja_kunai":
			if en.enemy_slug == "jack" and not en.last_attack_was_ranged:
				en.sfx_requested.emit("knife_slash")
				return
			if en.enemy_slug == "jack" and en.hp * 2 <= en.max_hp:
				en.burst_shots_left = 1 # Double-knife volley below 50% HP
				en.burst_shot_timer = 10
			en.projectile_fired.emit("knife" if en.enemy_slug == "jack" else "kunai", en.pos_x + float(en.facing) * 18.0, 44.0, en.pos_z, en.facing, 4.8, 14, true)
			en.sfx_requested.emit("knife_slash")
		_:
			en.sfx_requested.emit("punch_swing")
