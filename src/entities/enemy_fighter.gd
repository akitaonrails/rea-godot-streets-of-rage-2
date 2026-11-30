class_name EnemyFighter
extends Entity25D
## 1:1 Streets of Rage 2 enemy & boss fighter driven by ROM enemies.json,
## difficulty-scaled multi-bar HP, flanking slot AI, and boss signature behaviors.

enum State {
	APPROACH,
	IDLE_PAUSE,
	ATTACK_WINDUP,
	ATTACK_ACTIVE,
	BOSS_SPECIAL,
	GRABBED,
	THROWN,
	HITSTUN,
	KNOCKDOWN,
	LYING,
	KO_FADE,
}

var rom_eid: String = "0x08"
var enemy_slug: String = "galsia"
var hud_name: String = "GALSIA"
var is_boss: bool = false
var throwable_by_all: bool = true
var ko_score: int = 100
var extra_bars: int = 0

var walk_vx: float = 0.75
var walk_vz: float = 0.45
var enemy_data: Dictionary = {}
var state: State = State.APPROACH
var state_timer: int = 0
var ai_cooldown: int = 30
var flank_side: int = 1 # +1 right of player, -1 left of player
var active_attack_dmg: int = 10
var active_attack_reach: float = 42.0
var active_attack_kd: bool = false
var hit_players_this_swing: Array = []
var thrown_collateral_dmg: int = 16
var grabber: Node = null
var guard_frames: int = 0
var consecutive_hits: int = 0
var burst_shots_left: int = 0
var burst_shot_timer: int = 0
var _attack_cycle_idx: int = 0
var _last_attack_was_ranged: bool = false

signal enemy_defeated(enemy: EnemyFighter)
signal sfx_requested(slug: String)
signal projectile_fired(kind: String, x: float, y: float, z: float, dir: int, speed: float, dmg: int, kd: bool)


func init_enemy(eid_hex: String, custom_name: String, difficulty_name: String, tier_idx: int = 0) -> void:
	rom_eid = eid_hex.to_upper()
	enemy_data = AssetRegistry.get_enemy_by_eid(rom_eid)
	if enemy_data.is_empty():
		enemy_data = AssetRegistry.get_enemy_by_slug("galsia")
	enemy_slug = String(enemy_data.get("slug", "galsia"))
	hud_name = custom_name if custom_name != "" else String(enemy_data.get("class_name", "GALSIA")).to_upper()
	is_boss = bool(enemy_data.get("is_boss", false))
	throwable_by_all = bool(enemy_data.get("throwable_by_all", true))
	ko_score = int(enemy_data.get("ko_score", 100))
	lie_duration = int(enemy_data.get("knockdown_lie_frames", 100 if is_boss else 60))

	var hp_info: Dictionary = enemy_data.get("hp_by_difficulty", {}).get(difficulty_name, {"total_hp": 56, "extra_bars": 0})
	var raw_hp := int(hp_info.get("total_hp", 56))
	# Authentic SoR2 pacing: Round 1 Galsia (~39 HP) dies in 1 full Axel 4-hit combo; bosses stay chunky but fair
	max_hp = maxi(24, roundi(float(raw_hp) * (0.80 if is_boss else 0.70)))
	extra_bars = int(hp_info.get("extra_bars", 0))
	hp = max_hp
	display_hp = float(hp)

	walk_vx = float(enemy_data.get("walk_vx_px", 0.75))
	walk_vz = float(enemy_data.get("walk_vz_px", 0.45))

	var hb: Dictionary = enemy_data.get("hurtbox", {})
	hurt_half_w = float(hb.get("half_width_x", 14))
	hurt_height_y = float(hb.get("height_y", 80))
	hurt_z_tol = float(hb.get("z_tolerance", 6))

	load_sprite_set("enemies", enemy_slug)

	# Apply tier CRAM palette LUT swap if tier_idx > 0
	var pals: Dictionary = AssetRegistry.load_json("res://assets/palettes/palettes.json")
	var e_pals: Array = pals.get("enemies", {}).get(enemy_slug, [])
	if tier_idx > 0 and e_pals.size() > 1:
		var base_lut := "res://" + String(e_pals[0]["lut"])
		var target_lut := "res://" + String(e_pals[tier_idx % e_pals.size()]["lut"])
		apply_palette_lut(base_lut, target_lut)

	flank_side = 1 if (tier_idx % 2 == 0) else -1
	state = State.APPROACH
	ai_cooldown = 25
	sync_transform_to_screen()


func can_be_grabbed() -> bool:
	return state in [State.APPROACH, State.IDLE_PAUSE, State.HITSTUN, State.ATTACK_WINDUP] and pos_y <= 0.0 and hp > 0


func set_grabbed(by_player: Node, _from_front: bool) -> void:
	grabber = by_player
	state = State.GRABBED
	play_anim(0x0C if _anim_map.has(0x0C) else 0x10, true, true)
	sync_transform_to_screen()


func release_grab() -> void:
	grabber = null
	if state == State.GRABBED:
		state = State.IDLE_PAUSE
		state_timer = 14
		ai_cooldown = maxi(ai_cooldown, 24)
		play_anim(0x00, true, true)


func receive_throw(damage: int, throw_dir: int, collateral_dmg: int) -> void:
	grabber = null
	hp = maxi(0, hp - damage)
	thrown_collateral_dmg = collateral_dmg
	state = State.THROWN
	knocked_down_bounced = false
	vel_x = float(throw_dir) * 3.25
	vel_y = 4.75
	vel_z = 0.0
	play_anim(0x14 if _anim_map.has(0x14) else 0x16, false, true)


func step_enemy(players: Array, z_min: float, z_max: float, cam_min_x: float, cam_max_x: float, other_enemies: Array) -> void:
	if step_common_timers():
		return

	if ai_cooldown > 0:
		ai_cooldown -= 1
	if guard_frames > 0:
		guard_frames -= 1

	var target: PlayerFighter = _find_nearest_player(players)

	match state:
		State.APPROACH:
			_step_approach_ai(target, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		State.IDLE_PAUSE:
			step_animation()
			state_timer -= 1
			if state_timer <= 0:
				state = State.APPROACH
		State.ATTACK_WINDUP:
			step_animation()
			state_timer -= 1
			if state_timer <= 0:
				state = State.ATTACK_ACTIVE
				state_timer = 14 if enemy_slug in ["signal", "jet", "zamza", "abadede", "biker"] else 10
				hit_players_this_swing.clear()
				_fire_class_projectile_if_applicable()
		State.ATTACK_ACTIVE:
			step_animation()
			if enemy_slug in ["signal", "jet", "zamza", "abadede", "r_bear", "biker", "barbon", "shiva"]:
				var rush_mult := 3.0 if enemy_slug == "signal" else (2.4 if enemy_slug in ["jet", "zamza", "biker"] else (1.8 if enemy_slug in ["barbon", "shiva"] else 2.0))
				pos_x = clampf(pos_x + float(facing) * (walk_vx * rush_mult), cam_min_x, cam_max_x)
			if burst_shots_left > 0:
				burst_shot_timer -= 1
				if burst_shot_timer <= 0:
					burst_shots_left -= 1
					burst_shot_timer = 5 if enemy_slug == "mr_x" else 10
					if enemy_slug == "jack":
						projectile_fired.emit("knife", pos_x + float(facing) * 18.0, 44.0, pos_z, facing, 4.8, 14, true)
						sfx_requested.emit("knife_slash")
					else:
						projectile_fired.emit("bullet", pos_x + float(facing) * 20.0, 48.0, pos_z, facing, 6.0, 12, false)
						sfx_requested.emit("gun_shot")
			state_timer -= 1
			if state_timer <= 0:
				state = State.IDLE_PAUSE
				if enemy_slug == "jack" and _last_attack_was_ranged:
					# Jack repositions & circles for ~1.6s after throwing knives (no infinite throw loop!)
					state_timer = 24
					ai_cooldown = 96
					flank_side = -flank_side
				else:
					state_timer = 16 if is_boss else 34
					ai_cooldown = 32 if is_boss else 55
				play_anim(0x00, true, true)
		State.GRABBED:
			if grabber == null or not is_instance_valid(grabber):
				state = State.IDLE_PAUSE
				state_timer = 14
				play_anim(0x00, true, true)
			else:
				step_animation()
		State.THROWN:
			step_animation()
			# Thrown-body collateral collision against other enemies (ROM 0x00513A: 16 dmg / 32 Max)
			for oe in other_enemies:
				if is_instance_valid(oe) and oe != self and oe is EnemyFighter and oe.hp > 0 and oe.state not in [State.KNOCKDOWN, State.LYING, State.KO_FADE, State.THROWN]:
					if absf(pos_x - oe.pos_x) <= 22.0 and absf(pos_z - oe.pos_z) <= 12.0:
						oe.take_hit(thrown_collateral_dmg, true, pos_x)
			if step_knockdown_arc(z_min, z_max, cam_min_x - 32.0, cam_max_x + 32.0):
				if hp <= 0:
					_enter_ko_fade()
				else:
					state = State.LYING
					lie_timer = lie_duration
					play_anim(0x16 if _anim_map.has(0x16) else 0x14, false, true)
		State.HITSTUN:
			step_animation()
			state_timer -= 1
			if state_timer <= 0:
				consecutive_hits = 0
				state = State.APPROACH
				play_anim(0x00, true, true)
		State.KNOCKDOWN:
			step_animation()
			if step_knockdown_arc(z_min, z_max, cam_min_x - 32.0, cam_max_x + 32.0):
				if hp <= 0:
					_enter_ko_fade()
				else:
					state = State.LYING
					lie_timer = lie_duration
					play_anim(0x16 if _anim_map.has(0x16) else 0x14, false, true)
		State.LYING:
			lie_timer -= 1
			if lie_timer == 14 and _anim_map.has(0x18):
				play_anim(0x18, false, true) # Authentic sitting-up wakeup animation!
			step_animation()
			if lie_timer <= 0:
				invuln_frames = 20
				ai_cooldown = 36 if is_boss else 54 # Authentic post-wakeup delay (no frame-1 wakeup attack!)
				state = State.IDLE_PAUSE
				state_timer = 14 if is_boss else 22
				play_anim(0x00, true, true)
		State.KO_FADE:
			state_timer -= 1
			if _body_sprite != null:
				_body_sprite.visible = (state_timer % 4) < 2
			if state_timer <= 0:
				queue_free()
				return

	sync_transform_to_screen()


func _find_nearest_player(players: Array) -> PlayerFighter:
	var best: PlayerFighter = null
	var best_dist := 1e9
	for p in players:
		if p is PlayerFighter and p.hp > 0 and p.state != PlayerFighter.State.KO:
			var d := absf(p.pos_x - pos_x) + absf(p.pos_z - pos_z) * 1.5
			if d < best_dist:
				best_dist = d
				best = p
	return best


func _step_approach_ai(target: PlayerFighter, z_min: float, z_max: float, cam_min_x: float, cam_max_x: float, other_enemies: Array = []) -> void:
	if target == null:
		play_anim(0x00, true, false)
		step_animation()
		return

	facing = 1 if target.pos_x >= pos_x else -1
	var dist_x := absf(target.pos_x - pos_x)
	var dz := target.pos_z - pos_z
	var my_dist := dist_x + absf(dz) * 1.4

	# Authentic SoR2 Crowd / Slot AI: at most 2 non-boss enemies rush in simultaneously;
	# outer-ring enemies circle, flank left/right, and wait for an opening instead of stacking!
	var closer_peers := 0
	var active_attackers := 0
	var sep_x := 0.0
	var sep_z := 0.0
	for oe in other_enemies:
		if not is_instance_valid(oe) or oe == self or not (oe is EnemyFighter) or oe.hp <= 0:
			continue
		if oe.state in [State.ATTACK_WINDUP, State.ATTACK_ACTIVE]:
			active_attackers += 1
		if oe.state in [State.APPROACH, State.IDLE_PAUSE, State.ATTACK_WINDUP, State.ATTACK_ACTIVE]:
			var od: float = absf(target.pos_x - oe.pos_x) + absf(target.pos_z - oe.pos_z) * 1.4
			if od < my_dist - 4.0:
				closer_peers += 1
			# Soft crowd separation so enemies spread naturally across the street
			var pdx: float = pos_x - oe.pos_x
			var pdz: float = pos_z - oe.pos_z
			if absf(pdx) < 22.0 and absf(pdz) < 12.0:
				sep_x += (1.0 if pdx >= 0.0 else -1.0) * 0.45
				sep_z += (1.0 if pdz >= 0.0 else -1.0) * 0.25

	var is_outer_circle := (not is_boss) and (closer_peers >= 2 or active_attackers >= 2)

	# Donovan & Zamza iconic anti-air reaction when player jumps nearby
	if enemy_slug in ["donovan", "zamza"] and target.pos_y > 12.0 and dist_x <= 48.0 and absf(dz) <= 12.0 and ai_cooldown <= 10:
		_begin_enemy_attack(true)
		return

	# Ranged/dash engagement distances per class
	var desired_range := 40.0
	match enemy_slug:
		"mr_x": desired_range = 135.0
		"particle": desired_range = 120.0
		"jack", "ninja_kunai": desired_range = 105.0
		"signal", "jet", "zamza", "abadede": desired_range = 88.0
		"electra": desired_range = 72.0
		"big_ben": desired_range = 68.0
		_: desired_range = 48.0 if is_boss else 38.0

	var ring_range := desired_range + 64.0 if is_outer_circle else desired_range
	var target_z := target.pos_z + (float(flank_side) * 24.0 if is_outer_circle else 0.0)
	target_z = clampf(target_z, z_min, z_max)
	var desired_x := target.pos_x + float(flank_side) * ring_range
	var dx := desired_x - pos_x
	var move_dz := target_z - pos_z

	# Jet hovers above ground
	if enemy_slug == "jet":
		pos_y = 22.0 + sin(float(Time.get_ticks_msec()) * 0.006) * 4.0

	var in_strike_x := dist_x <= (desired_range + 12.0)
	if enemy_slug == "jack":
		# Jack's iconic behavior: throw spinning knives at mid/long range (56..220px), backstep if cornered!
		in_strike_x = (dist_x >= 56.0 and dist_x <= 220.0) or dist_x <= 40.0
	var in_strike_z := absf(dz) <= (16.0 if enemy_slug in ["jack", "mr_x", "particle"] else 10.0)

	if not is_outer_circle and in_strike_x and in_strike_z and ai_cooldown <= 0:
		_last_attack_was_ranged = (enemy_slug == "jack" and dist_x >= 56.0) or (enemy_slug in ["mr_x", "particle", "ninja_kunai"])
		_begin_enemy_attack(false)
		return

	var moved := false
	if enemy_slug == "jack" and dist_x < 52.0 and ai_cooldown > 0:
		pos_x = clampf(pos_x - float(facing) * walk_vx * 1.1, cam_min_x - 12.0, cam_max_x + 12.0)
		moved = true
	elif absf(dx) > 6.0:
		pos_x = clampf(pos_x + signf(dx) * walk_vx + sep_x, cam_min_x - 24.0, cam_max_x + 24.0)
		moved = true
	elif absf(sep_x) > 0.05:
		pos_x = clampf(pos_x + sep_x, cam_min_x - 24.0, cam_max_x + 24.0)

	if absf(move_dz) > 3.0:
		pos_z = clampf(pos_z + signf(move_dz) * walk_vz + sep_z, z_min, z_max)
		moved = true
	elif absf(sep_z) > 0.05:
		pos_z = clampf(pos_z + sep_z, z_min, z_max)

	play_anim(0x02 if (moved and _anim_map.has(0x02)) else 0x00, true, false)
	step_animation()


func _fire_class_projectile_if_applicable() -> void:
	match enemy_slug:
		"mr_x":
			burst_shots_left = 2 # +1 immediate = 3-round Thompson burst!
			burst_shot_timer = 5
			projectile_fired.emit("bullet", pos_x + float(facing) * 20.0, 48.0, pos_z, facing, 6.0, 12, false)
			sfx_requested.emit("gun_shot")
		"particle":
			projectile_fired.emit("laser", pos_x + float(facing) * 20.0, 48.0, pos_z, facing, 6.5, 16, true)
			sfx_requested.emit("laser_beam")
		"big_ben":
			projectile_fired.emit("fire", pos_x + float(facing) * 20.0, 42.0, pos_z, facing, 3.2, 16, true)
			sfx_requested.emit("special_burst")
		"jack", "ninja_kunai":
			if enemy_slug == "jack" and not _last_attack_was_ranged:
				# Close-range melee knife slash (do NOT throw knives at point-blank!)
				sfx_requested.emit("knife_slash")
				return
			if enemy_slug == "jack" and hp * 2 <= max_hp:
				burst_shots_left = 1 # Double-knife volley when below 50% HP
				burst_shot_timer = 10
			projectile_fired.emit("knife" if enemy_slug == "jack" else "kunai", pos_x + float(facing) * 18.0, 44.0, pos_z, facing, 4.8, 14, true)
			sfx_requested.emit("knife_slash")
		_:
			sfx_requested.emit("punch_swing")


func _begin_enemy_attack(is_anti_air: bool = false) -> void:
	state = State.ATTACK_WINDUP
	state_timer = 6 if is_anti_air else (10 if is_boss else 14)
	active_attack_dmg = 16 if (is_boss or is_anti_air) else 10
	active_attack_reach = 72.0 if enemy_slug == "electra" else (56.0 if is_boss else 42.0)
	active_attack_kd = is_boss or is_anti_air or enemy_slug in ["signal", "electra", "biker", "barbon", "shiva"]

	# Pick ONLY valid ROM attacks with reach_x > 0 (avoids Barbon's 0-reach guard anim_0x32 & Jack's 0-reach jump_down!)
	var attacks: Dictionary = enemy_data.get("attacks", {})
	var valid_moves: Array[Dictionary] = []
	for k in attacks.keys():
		var mv: Dictionary = attacks[k]
		var hbs: Array = mv.get("hitboxes", [])
		if not hbs.is_empty() and absf(float(hbs[0].get("reach_x", 0.0))) > 0.0:
			valid_moves.append(mv)
	if not valid_moves.is_empty():
		var chosen: Dictionary = valid_moves[_attack_cycle_idx % valid_moves.size()]
		_attack_cycle_idx += 1
		var hbs: Array = chosen.get("hitboxes", [])
		active_attack_dmg = clampi(int(hbs[0].get("damage", active_attack_dmg)), 8, 28)
		active_attack_reach = maxf(40.0, absf(float(hbs[0].get("reach_x", active_attack_reach))))
		active_attack_kd = bool(hbs[0].get("knockdown", active_attack_kd)) or is_anti_air or enemy_slug in ["barbon", "shiva"]
		play_anim(int(chosen.get("anim_id", 0x30)), false, true)
	else:
		play_anim(0x30 if _anim_map.has(0x30) else 0x00, false, true)


func get_active_hitbox() -> Dictionary:
	if state != State.ATTACK_ACTIVE:
		return {}
	return {
		"reach_x": active_attack_reach,
		"offset_y": 48.0,
		"damage": active_attack_dmg,
		"knockdown": active_attack_kd,
	}


func take_hit(damage: int, knockdown: bool, attacker_x: float) -> bool:
	if state in [State.KNOCKDOWN, State.LYING, State.KO_FADE, State.THROWN] or invuln_frames > 0:
		return false
	# Barbon & Shiva iconic guard-block against frontal non-knockdown standing jabs,
	# AND boss anti-stunlock counter-attack after 2 consecutive hits so bosses cannot be passively corner-trapped!
	var is_frontal := (signf(attacker_x - pos_x) == float(facing)) or absf(attacker_x - pos_x) < 8.0
	if enemy_slug in ["barbon", "shiva"] and not knockdown and (state == State.APPROACH or consecutive_hits >= 2) and is_frontal and guard_frames == 0:
		guard_frames = 20
		consecutive_hits = 0
		hitstop_frames = 4
		ai_cooldown = 0
		sfx_requested.emit("pipe_hit")
		_begin_enemy_attack(true) # Immediate heavy counter-kick!
		return false
	if is_boss and not knockdown and consecutive_hits >= 3:
		consecutive_hits = 0
		invuln_frames = 14
		ai_cooldown = 0
		_begin_enemy_attack(true) # Boss armored counter-breakout!
		return false
	consecutive_hits += 1
	var res := CombatResolver.resolve_strike(damage, knockdown, pos_y > 0.0 and enemy_slug != "jet", false, attacker_x, pos_x)
	hp = maxi(0, hp - int(res["damage"]))
	hitstop_frames = int(res["hitstop_frames"])
	flash_frames = 6

	if hp <= 0 or bool(res["knockdown"]):
		state = State.KNOCKDOWN
		knocked_down_bounced = false
		vel_y = float(res["launch_vy"])
		vel_x = (3.0 if hp <= 0 else 2.0) * float(res["push_dir"])
		play_anim(0x14 if _anim_map.has(0x14) else 0x16, false, true) # Airborne launch tumble!
		sfx_requested.emit("ko_fall" if hp <= 0 else "hit_knockdown")
	else:
		state = State.HITSTUN
		state_timer = int(res["hitstun_frames"])
		var hit_anim := 0x12 if (consecutive_hits % 2 == 1) else 0x10 # Alternate head-snap (0x12) & gut-hunch (0x10)!
		play_anim(hit_anim if _anim_map.has(hit_anim) else 0x10, false, true)
		sfx_requested.emit("hit_light")
	return true


func _enter_ko_fade() -> void:
	state = State.KO_FADE
	state_timer = 36
	enemy_defeated.emit(self)
