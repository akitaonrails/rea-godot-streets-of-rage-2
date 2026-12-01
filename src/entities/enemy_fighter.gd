class_name EnemyFighter
extends Entity25D
## 1:1 Streets of Rage 2 enemy & boss fighter state machine.
##
## @rom 0x1EF49C (Scene wave spawns), 0x00513A (Thrown collateral damage),
## @rom 0x002AA6+ (Enemy attack hitboxes). All AI & class patterns live in EnemyAI.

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
var last_attack_was_ranged: bool = false
var ai_tick: int = 0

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
	# Authentic SoR2 pacing: Round 1 Galsia (~39 HP) dies in 1 full Axel 4-hit combo; bosses stay chunky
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


## Exact M68000 per-instance wave HP calculation (@rom 0x00E0A4..0x00E19E).
func apply_rom_wave_hp(hp_byte: int, difficulty_id: int) -> void:
	var segments: int = (hp_byte & 0x0F) + ((hp_byte >> 4) * 12)
	match difficulty_id:
		0: # Very Easy (0x00E0F0: lsr.w #1)
			segments >>= 1
		1: # Easy (0x00E0E6: d0 - (d0 >> 2))
			segments -= (segments >> 2)
		2: # Normal (1.0x)
			pass
		3: # Hard (0x00E0DC: d0 + (d0 >> 2))
			segments += (segments >> 2)
		4: # Hardest (0x00E0D2: d0 + (d0 >> 1))
			segments += (segments >> 1)
		_: # Mania (0x00E0CC: d0 * 2)
			segments *= 2
	var eb: int = segments / 12
	var rem: int = segments % 12
	if eb > 0 and rem == 0:
		rem = 12
		eb -= 1
	extra_bars = mini(4, eb)
	max_hp = (rem + 1) * 8 + extra_bars * 104
	hp = max_hp
	display_hp = float(hp)


func can_be_grabbed() -> bool:
	return state in [State.APPROACH, State.IDLE_PAUSE, State.HITSTUN, State.ATTACK_WINDUP] and pos_y <= 0.0 and hp > 0


func set_grabbed(by_player: Node, _from_front: bool) -> void:
	grabber = by_player
	state = State.GRABBED
	play_anim(RomProvenance.ENEMY_ANIM_GRABBED if _anim_map.has(RomProvenance.ENEMY_ANIM_GRABBED) else RomProvenance.ENEMY_ANIM_HIT_GUT, true, true)
	sync_transform_to_screen()


func release_grab() -> void:
	grabber = null
	if state == State.GRABBED:
		state = State.IDLE_PAUSE
		state_timer = 14
		ai_cooldown = maxi(ai_cooldown, 24)
		play_anim(RomProvenance.ENEMY_ANIM_IDLE, true, true)


func receive_throw(damage: int, throw_dir: int, collateral_dmg: int) -> void:
	grabber = null
	hp = maxi(0, hp - damage)
	thrown_collateral_dmg = collateral_dmg
	state = State.THROWN
	knocked_down_bounced = false
	vel_x = float(throw_dir) * 3.25
	vel_y = 4.75
	vel_z = 0.0
	play_anim(RomProvenance.ENEMY_ANIM_KNOCKDOWN if _anim_map.has(RomProvenance.ENEMY_ANIM_KNOCKDOWN) else RomProvenance.ENEMY_ANIM_LYING, false, true)


func step_enemy(players: Array, z_min: float, z_max: float, cam_min_x: float, cam_max_x: float, other_enemies: Array) -> void:
	if step_common_timers():
		return
	ai_tick += 1
	if ai_cooldown > 0:
		ai_cooldown -= 1
	if guard_frames > 0:
		guard_frames -= 1

	var target: PlayerFighter = _find_nearest_player(players)

	match state:
		State.APPROACH:
			EnemyAI.step_approach(self, target, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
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
				EnemyAI.fire_class_projectile(self)
		State.ATTACK_ACTIVE:
			step_animation()
			var rush_mult := EnemyAI.get_rush_multiplier(enemy_slug)
			if rush_mult > 0.0:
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
				if enemy_slug == "jack" and last_attack_was_ranged:
					state_timer = 24
					ai_cooldown = 96
					flank_side = -flank_side
				else:
					state_timer = 16 if is_boss else 34
					ai_cooldown = 32 if is_boss else 55
				play_anim(RomProvenance.ENEMY_ANIM_IDLE, true, true)
		State.GRABBED:
			if grabber == null or not is_instance_valid(grabber):
				state = State.IDLE_PAUSE
				state_timer = 14
				play_anim(RomProvenance.ENEMY_ANIM_IDLE, true, true)
			else:
				step_animation()
		State.THROWN:
			step_animation()
			# @rom 0x00513A: Thrown-body collateral collision (16 dmg / 32 Max)
			for oe in other_enemies:
				if is_instance_valid(oe) and oe != self and oe is EnemyFighter and oe.hp > 0 and oe.state not in [State.KNOCKDOWN, State.LYING, State.KO_FADE, State.THROWN]:
					if absf(pos_x - oe.pos_x) <= 22.0 and absf(pos_z - oe.pos_z) <= 12.0:
						oe.take_hit(thrown_collateral_dmg, true, pos_x)
			if step_knockdown_arc(z_min, z_max, cam_min_x - 32.0, cam_max_x + 32.0):
				_on_knockdown_landed()
		State.HITSTUN:
			step_animation()
			state_timer -= 1
			if state_timer <= 0:
				consecutive_hits = 0
				state = State.APPROACH
				play_anim(RomProvenance.ENEMY_ANIM_IDLE, true, true)
		State.KNOCKDOWN:
			step_animation()
			if step_knockdown_arc(z_min, z_max, cam_min_x - 32.0, cam_max_x + 32.0):
				_on_knockdown_landed()
		State.LYING:
			lie_timer -= 1
			if lie_timer == 14 and _anim_map.has(RomProvenance.ENEMY_ANIM_WAKEUP):
				play_anim(RomProvenance.ENEMY_ANIM_WAKEUP, false, true)
			step_animation()
			if lie_timer <= 0:
				invuln_frames = 20
				ai_cooldown = 36 if is_boss else 54
				state = State.IDLE_PAUSE
				state_timer = 14 if is_boss else 22
				play_anim(RomProvenance.ENEMY_ANIM_IDLE, true, true)
		State.KO_FADE:
			state_timer -= 1
			if _body_sprite != null:
				_body_sprite.visible = (state_timer % 4) < 2
			if state_timer <= 0:
				queue_free()
				return

	sync_transform_to_screen()


func begin_enemy_attack(is_anti_air: bool = false) -> void:
	state = State.ATTACK_WINDUP
	state_timer = 6 if is_anti_air else (10 if is_boss else 14)
	active_attack_dmg = 16 if (is_boss or is_anti_air) else 10
	active_attack_reach = 72.0 if enemy_slug == "electra" else (56.0 if is_boss else 42.0)
	active_attack_kd = is_boss or is_anti_air or enemy_slug in ["signal", "electra", "biker", "barbon", "shiva"]

	var chosen := EnemyAI.choose_valid_attack(enemy_data, _attack_cycle_idx)
	if not chosen.is_empty():
		_attack_cycle_idx += 1
		var hbs: Array = chosen.get("hitboxes", [])
		active_attack_dmg = clampi(int(hbs[0].get("damage", active_attack_dmg)), 8, 28)
		active_attack_reach = maxf(40.0, absf(float(hbs[0].get("reach_x", active_attack_reach))))
		active_attack_kd = bool(hbs[0].get("knockdown", active_attack_kd)) or is_anti_air or enemy_slug in ["barbon", "shiva"]
		play_anim(int(chosen.get("anim_id", RomProvenance.ENEMY_ANIM_ATTACK_DEFAULT)), false, true)
	else:
		play_anim(RomProvenance.ENEMY_ANIM_ATTACK_DEFAULT if _anim_map.has(RomProvenance.ENEMY_ANIM_ATTACK_DEFAULT) else RomProvenance.ENEMY_ANIM_IDLE, false, true)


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
	# Barbon & Shiva guard-block + counter-kick; all bosses counter-breakout after 3 hits
	var is_frontal := (signf(attacker_x - pos_x) == float(facing)) or absf(attacker_x - pos_x) < 8.0
	if enemy_slug in ["barbon", "shiva"] and not knockdown and (state == State.APPROACH or consecutive_hits >= 2) and is_frontal and guard_frames == 0:
		guard_frames = 20
		consecutive_hits = 0
		hitstop_frames = 4
		ai_cooldown = 0
		sfx_requested.emit("pipe_hit")
		begin_enemy_attack(true)
		return false
	if is_boss and not knockdown and consecutive_hits >= 3:
		consecutive_hits = 0
		invuln_frames = 14
		ai_cooldown = 0
		begin_enemy_attack(true)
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
		play_anim(RomProvenance.ENEMY_ANIM_KNOCKDOWN if _anim_map.has(RomProvenance.ENEMY_ANIM_KNOCKDOWN) else RomProvenance.ENEMY_ANIM_LYING, false, true)
		sfx_requested.emit("ko_fall" if hp <= 0 else "hit_knockdown")
	else:
		state = State.HITSTUN
		state_timer = int(res["hitstun_frames"])
		var hit_anim := RomProvenance.ENEMY_ANIM_HIT_HEAD if (consecutive_hits % 2 == 1) else RomProvenance.ENEMY_ANIM_HIT_GUT
		play_anim(hit_anim if _anim_map.has(hit_anim) else RomProvenance.ENEMY_ANIM_HIT_GUT, false, true)
		sfx_requested.emit("hit_light")
	return true


func _on_knockdown_landed() -> void:
	if hp <= 0:
		state = State.KO_FADE
		state_timer = 36
		enemy_defeated.emit(self)
	else:
		state = State.LYING
		lie_timer = lie_duration
		play_anim(RomProvenance.ENEMY_ANIM_LYING if _anim_map.has(RomProvenance.ENEMY_ANIM_LYING) else RomProvenance.ENEMY_ANIM_KNOCKDOWN, false, true)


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
