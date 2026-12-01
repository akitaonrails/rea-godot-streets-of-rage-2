class_name EnemyFighter
extends Entity25D
## 1:1 Streets of Rage 2 M68000 enemy & boss fighter state machine.
##
## @rom 0x00DDA6..0x00DE4F (Master 21-class state jump table)
## @rom 0x00E050..0x00E212 (24-byte $FCD2/$FCD6 wave spawn init)
## @rom 0x004FB2..0x00513A (0x0048E6 enemy hitbox lookup & thrown collateral)
## @rom 0x011DB0..0x020BF0 (18 M68000 enemy & boss AI modules)

enum State {
	APPROACH,
	IDLE_PAUSE,
	ATTACK_WINDUP,
	ATTACK_ACTIVE,
	GUARD_BLOCK,
	WEAPON_DRAW,
	GRABBED,
	BEING_THROWN,
	THROWN,
	HITSTUN,
	KNOCKDOWN,
	LYING,
	KO_FADE,
}

var rom_eid: String = "0x08"
var enemy_slug: String = "galsia"
var module_id: String = "galsia_donovan"
var hud_name: String = "GALSIA"
var is_boss: bool = false
var throwable_by_all: bool = true
var ko_score: int = 100
var extra_bars: int = 0
var slot_index: int = 0

var walk_vx: float = 0.75
var walk_vz: float = 0.45
var enemy_data: Dictionary = {}
var ai_class_info: Dictionary = {}
var verified_attacks: Dictionary = {}
var personality_row: Dictionary = {}

# M68000 AI entity RAM ($ce, $d0, $d2, $d4, $d6, $df)
var ai_submode: int = 2
var ai_timer: int = 20
var ai_dir8: int = 6
var ai_param_d4: int = 80
var ai_speed_q4: int = 12
var ai_df_index: int = 2

var state: State = State.APPROACH
var state_timer: int = 0
var ai_cooldown: int = 24
var flank_side: int = 1
var active_attack_anim: int = 58
var active_attack_dmg: int = 8
var active_attack_reach: float = 44.0
var active_attack_offset_y: float = 48.0
var active_attack_kd: bool = false
var active_rush_vx: float = 0.0
var active_cooldown_after: int = 38
var pending_proj_kind: String = ""
var pending_proj_spd: float = 0.0
var pending_proj_dmg: int = 0
var pending_proj_kd: bool = false
var pending_launch_vy: float = 0.0
var pending_draw_weapon: String = ""

var hit_players_this_swing: Array = []
var thrown_collateral_dmg: int = 16
var grabber: Node = null
var guard_frames: int = 0
var guard_slide_vx: float = 0.0
var consecutive_hits: int = 0
var burst_shots_left: int = 0
var burst_shot_timer: int = 0
var _attack_cycle_idx: int = 0
var ai_tick: int = 0

# Discrete VDP held weapon (knife / pipe / katana / kunai via @rom 0x011024)
var held_weapon_slug: String = ""
var held_weapon_drops_left: int = 3
var _weapon_sprite: Sprite2D = null
var _fallback_prng: RomPrng = RomPrng.new()

signal enemy_defeated(enemy: EnemyFighter)
signal sfx_requested(slug: String)
signal projectile_fired(kind: String, x: float, y: float, z: float, dir: int, speed: float, dmg: int, kd: bool)
signal weapon_dropped(weapon_slug: String, drops_left: int, x: float, z: float)


func _setup_visuals() -> void:
	super._setup_visuals()
	if _weapon_sprite == null:
		_weapon_sprite = Sprite2D.new()
		_weapon_sprite.name = "HeldWeaponSprite"
		_weapon_sprite.centered = false
		_weapon_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_weapon_sprite.visible = false
		add_child(_weapon_sprite)


func init_enemy(
	eid_hex: String,
	custom_name: String,
	difficulty_name: String,
	pal_idx: int = 0,
	aggro_tier: int = 0,
	spawn_mode: int = 0,
	difficulty_id: int = 2,
	two_player: bool = false
) -> void:
	rom_eid = "0x" + eid_hex.strip_edges().trim_prefix("0x").trim_prefix("0X").to_upper()
	enemy_data = AssetRegistry.get_enemy_by_eid(rom_eid)
	if enemy_data.is_empty():
		enemy_data = AssetRegistry.get_enemy_by_slug("galsia")
	enemy_slug = String(enemy_data.get("slug", "galsia"))
	hud_name = custom_name if custom_name != "" else String(enemy_data.get("class_name", "GALSIA")).to_upper()
	is_boss = bool(enemy_data.get("is_boss", false))
	throwable_by_all = bool(enemy_data.get("throwable_by_all", true))
	ko_score = int(enemy_data.get("ko_score", 100))
	lie_duration = int(enemy_data.get("knockdown_lie_frames", 100 if is_boss else 60))

	var hp_info: Dictionary = enemy_data.get("hp_by_difficulty", {}).get(difficulty_name, {"total_hp": 24, "extra_bars": 0})
	max_hp = maxi(8, int(hp_info.get("total_hp", 24)))
	extra_bars = int(hp_info.get("extra_bars", 0))
	hp = max_hp
	display_hp = float(hp)

	var hb: Dictionary = enemy_data.get("hurtbox", {})
	hurt_half_w = float(hb.get("half_width_x", 14))
	hurt_height_y = float(hb.get("height_y", 72))
	hurt_z_tol = float(hb.get("z_tolerance", 6))

	# Load M68000 AI class & 32-byte personality row (@rom 0x00E11A..0x00E146)
	ai_class_info = AssetRegistry.get_enemy_ai_class(rom_eid)
	module_id = String(ai_class_info.get("module_id", "galsia_donovan"))
	verified_attacks = ai_class_info.get("verified_attacks", {})
	var mod_dict: Dictionary = AssetRegistry.get_enemy_ai_module(module_id)
	var rows: Array = mod_dict.get("personality_rows", [])
	var diff_add: int = 20 if difficulty_id >= 5 else difficulty_id
	ai_df_index = aggro_tier + diff_add + (2 if two_player else 0)
	if not rows.is_empty():
		var clamped_df: int = clampi(ai_df_index, 0, rows.size() - 1)
		personality_row = rows[clamped_df]
		ai_speed_q4 = maxi(6, int(personality_row.get("direct_spd_base_q4", 12)))
		walk_vx = float(ai_speed_q4) / 16.0
		walk_vz = walk_vx * 0.625
	else:
		personality_row = {}
		walk_vx = float(enemy_data.get("walk_vx_px", 0.75))
		walk_vz = float(enemy_data.get("walk_vz_px", 0.45))

	# Spawn weapon assignment (@rom 0x013B78 pipe, 0x014276 knife, 0x01AA30 katana/kunai, 0x01446A Jack knife)
	held_weapon_slug = String(ai_class_info.get("default_weapon", ""))
	if module_id == "galsia_donovan":
		if spawn_mode == 3 and rom_eid == "0x08":
			held_weapon_slug = "knife"
		elif spawn_mode == 4:
			held_weapon_slug = "pipe"
	elif module_id == "biker" and spawn_mode == 4:
		held_weapon_slug = "pipe"

	if module_id == "jet":
		pos_y = 26.0
	elif module_id == "vehelits":
		pos_y = 24.0

	load_sprite_set("enemies", enemy_slug)

	# Apply CRAM palette LUT swap from rec[3] bits 4..5 (@rom 0x00E14A)
	var pals: Dictionary = AssetRegistry.load_json("res://assets/palettes/palettes.json")
	var e_pals: Array = pals.get("enemies", {}).get(enemy_slug, [])
	if pal_idx > 0 and e_pals.size() > 1:
		var base_lut := "res://" + String(e_pals[0]["lut"])
		var target_lut := "res://" + String(e_pals[pal_idx % e_pals.size()]["lut"])
		apply_palette_lut(base_lut, target_lut)

	flank_side = 1 if (slot_index % 2 == 0) else -1
	facing = -1
	ai_submode = 2
	ai_timer = maxi(12, int(personality_row.get("direct_frames", 20)))
	state = State.APPROACH
	ai_cooldown = 20
	sync_transform_to_screen()


func sync_transform_to_screen() -> void:
	super.sync_transform_to_screen()
	if _weapon_sprite != null:
		if state in [State.GRABBED, State.BEING_THROWN, State.THROWN, State.KNOCKDOWN, State.LYING, State.KO_FADE]:
			_weapon_sprite.visible = false
		else:
			sync_held_weapon_sprite(_weapon_sprite, held_weapon_slug)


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
	if module_id in ["vehelits", "jet"] and pos_y > 4.0:
		return false
	if module_id in ["abadede", "particle"]:
		# @rom 0x0137A4 / 0x01E3F8: Abadede & Particle break out of front grabs
		return false
	return state in [State.APPROACH, State.IDLE_PAUSE, State.HITSTUN, State.ATTACK_WINDUP, State.GUARD_BLOCK] and pos_y <= 0.0 and hp > 0


func set_grabbed(by_player: Node, from_front: bool) -> void:
	grabber = by_player
	state = State.GRABBED
	var grab_anim := RomProvenance.ENEMY_ANIM_GRABBED if from_front else RomProvenance.ENEMY_ANIM_GRABBED_BACK
	if not _anim_map.has(grab_anim):
		grab_anim = RomProvenance.ENEMY_ANIM_GRABBED if _anim_map.has(RomProvenance.ENEMY_ANIM_GRABBED) else RomProvenance.ENEMY_ANIM_HIT_GUT
	play_anim(grab_anim, true, true)
	sync_transform_to_screen()


func take_grab_pummel(damage: int, attacker_x: float) -> void:
	# @rom 0x00CB14..0x00CB2C & 0x00C286..0x00C2AE: Non-finisher grab knee keeps enemy latched in State.GRABBED
	if hp <= damage:
		grabber = null
		take_hit(damage, true, attacker_x)
		return
	hp = maxi(1, hp - damage)
	hitstop_frames = 4
	flash_frames = 6
	play_anim(RomProvenance.ENEMY_ANIM_HIT_GUT if _anim_map.has(RomProvenance.ENEMY_ANIM_HIT_GUT) else RomProvenance.ENEMY_ANIM_GRABBED, false, true)
	sfx_requested.emit("hit_light")


func release_grab() -> void:
	grabber = null
	pos_y = 0.0
	if state in [State.GRABBED, State.BEING_THROWN]:
		state = State.IDLE_PAUSE
		state_timer = 14
		ai_cooldown = maxi(ai_cooldown, 24)
		play_anim(RomProvenance.ENEMY_ANIM_IDLE, true, true)
		sync_transform_to_screen()


func begin_being_thrown(by_player: Node, victim_anim_id: int) -> bool:
	# @rom 0x0201DA..0x0202AE: Shiva flips out of player throws onto his feet!
	if module_id == "shiva":
		grabber = null
		invuln_frames = 20
		state = State.IDLE_PAUSE
		state_timer = 12
		ai_cooldown = 8
		pos_x -= float(facing) * 36.0
		pos_y = 0.0
		play_anim(0x3E if _anim_map.has(0x3E) else RomProvenance.ENEMY_ANIM_IDLE, false, true)
		sync_transform_to_screen()
		return false

	# @rom 0x00C86C..0x00C898: Enter overhead throw-victim state (0x10 front / 0x12 back)
	grabber = by_player
	state = State.BEING_THROWN
	var use_anim := victim_anim_id
	if not _anim_map.has(use_anim):
		use_anim = RomProvenance.ENEMY_ANIM_GRABBED if _anim_map.has(RomProvenance.ENEMY_ANIM_GRABBED) else RomProvenance.ENEMY_ANIM_HIT_GUT
	play_anim(use_anim, false, true)
	sync_transform_to_screen()
	return true


func launch_from_throw(damage: int, launch_vx: float, launch_vy: float, collateral_dmg: int) -> void:
	# @rom 0x00D3A8..0x00D3E6 -> 0x00C2B6: Release from hero's hands into thrown arc / ground slam
	grabber = null
	_drop_held_weapon_on_knockdown()
	hp = maxi(0, hp - damage)
	thrown_collateral_dmg = collateral_dmg
	state = State.THROWN
	vel_x = launch_vx
	vel_z = 0.0
	if pos_y <= 0.0 and launch_vy <= 0.0:
		# @rom 0x00C38A: Direct pavement slam (Back Suplex / Max Backbreaker) triggers immediate ground bounce
		pos_y = 0.0
		vel_y = 2.0
		knocked_down_bounced = true
	else:
		vel_y = launch_vy
		knocked_down_bounced = false
	play_anim(RomProvenance.ENEMY_ANIM_KNOCKDOWN if _anim_map.has(RomProvenance.ENEMY_ANIM_KNOCKDOWN) else RomProvenance.ENEMY_ANIM_LYING, false, true)
	sync_transform_to_screen()


func receive_throw(damage: int, throw_dir: int, collateral_dmg: int) -> void:
	if not begin_being_thrown(null, 0x24):
		return
	launch_from_throw(damage, float(throw_dir) * 3.25, 3.25, collateral_dmg)


func start_rom_attack(
	anim_id: int,
	windup_frames: int,
	rush_vx_px: float,
	cooldown_after: int,
	proj_kind: String = "",
	proj_spd: float = 0.0,
	override_dmg: int = 0,
	override_kd: bool = false,
	launch_vy: float = 0.0
) -> void:
	state = State.ATTACK_WINDUP
	state_timer = maxi(1, windup_frames)
	active_attack_anim = anim_id
	active_rush_vx = rush_vx_px
	active_cooldown_after = cooldown_after
	pending_proj_kind = proj_kind
	pending_proj_spd = proj_spd
	pending_launch_vy = launch_vy
	_attack_cycle_idx += 1

	var mv: Dictionary = verified_attacks.get(str(anim_id), {})
	var hbs: Array = mv.get("hitboxes", [])
	if not hbs.is_empty():
		var hb0: Dictionary = hbs[0]
		active_attack_reach = maxf(24.0, absf(float(hb0.get("reach_x", 44.0))))
		active_attack_offset_y = float(hb0.get("offset_y", 48.0))
		active_attack_dmg = override_dmg if override_dmg > 0 else maxi(4, int(hb0.get("damage", 8)))
		active_attack_kd = override_kd or bool(hb0.get("knockdown", false))
	else:
		active_attack_reach = 48.0 if is_boss else 42.0
		active_attack_offset_y = 48.0
		active_attack_dmg = override_dmg if override_dmg > 0 else (14 if is_boss else 8)
		active_attack_kd = override_kd or is_boss

	pending_proj_dmg = override_dmg if override_dmg > 0 else active_attack_dmg
	pending_proj_kd = override_kd or active_attack_kd
	play_anim(anim_id if _anim_map.has(anim_id) else RomProvenance.ENEMY_ANIM_ATTACK_DEFAULT, false, true)


func begin_enemy_attack(is_anti_air: bool = false) -> void:
	var chosen := EnemyAI.choose_valid_attack(enemy_data, _attack_cycle_idx)
	var anim_id := int(chosen.get("anim_id", RomProvenance.ENEMY_ANIM_ATTACK_DEFAULT))
	start_rom_attack(anim_id, 5 if is_anti_air else (8 if is_boss else 10), 0.0, 32 if is_boss else 46, "", 0.0, 0, is_anti_air)


func begin_weapon_draw(weapon_slug: String, draw_anim: int, draw_frames: int, cooldown_after: int) -> void:
	state = State.WEAPON_DRAW
	state_timer = maxi(8, draw_frames)
	pending_draw_weapon = weapon_slug
	active_cooldown_after = cooldown_after
	play_anim(draw_anim if _anim_map.has(draw_anim) else RomProvenance.ENEMY_ANIM_IDLE, false, true)
	sfx_requested.emit("knife_slash")


func enter_guard_stance(duration: int, slide_back_vx: float) -> void:
	state = State.GUARD_BLOCK
	guard_frames = maxi(8, duration)
	state_timer = guard_frames
	guard_slide_vx = slide_back_vx
	play_anim(0x1C if _anim_map.has(0x1C) else RomProvenance.ENEMY_ANIM_IDLE, false, true)


func step_enemy(
	players: Array,
	z_min: float,
	z_max: float,
	cam_min_x: float,
	cam_max_x: float,
	other_enemies: Array,
	shared_prng: RomPrng = null
) -> void:
	if step_common_timers():
		return
	var prng: RomPrng = shared_prng if shared_prng != null else _fallback_prng
	ai_tick += 1
	if ai_cooldown > 0:
		ai_cooldown -= 1
	if guard_frames > 0:
		guard_frames -= 1

	var target: PlayerFighter = _find_nearest_player(players)

	match state:
		State.APPROACH:
			EnemyAI.step_active_ai(self, target, prng, z_min, z_max, cam_min_x, cam_max_x, other_enemies)
		State.IDLE_PAUSE:
			step_animation()
			state_timer -= 1
			if state_timer <= 0:
				state = State.APPROACH
		State.GUARD_BLOCK:
			step_animation()
			# @rom 0x015800..0x015824: Decelerating backward block slide
			if absf(guard_slide_vx) > 0.01:
				pos_x = clampf(pos_x + guard_slide_vx, cam_min_x - 16.0, cam_max_x + 16.0)
				var decel: float = 0.4375 # $7000 in Q16.16
				if guard_slide_vx > 0.0:
					guard_slide_vx = maxf(0.0, guard_slide_vx - decel)
				else:
					guard_slide_vx = minf(0.0, guard_slide_vx + decel)
			state_timer -= 1
			if state_timer <= 0:
				# @rom 0x0157F0 / 0x0207BE: Immediate counter-attack out of guard!
				ai_cooldown = 0
				state = State.APPROACH
				if target != null and absf(target.pos_x - pos_x) <= 72.0 and absf(target.pos_z - pos_z) <= 10.0:
					start_rom_attack(0x3A if _anim_map.has(0x3A) else 0x38, 3, 1.0, 28)
		State.WEAPON_DRAW:
			step_animation()
			state_timer -= 1
			if state_timer <= 0:
				held_weapon_slug = pending_draw_weapon
				pending_draw_weapon = ""
				ai_cooldown = active_cooldown_after
				state = State.IDLE_PAUSE
				state_timer = 8
				play_anim(RomProvenance.ENEMY_ANIM_IDLE, true, true)
		State.ATTACK_WINDUP:
			step_animation()
			state_timer -= 1
			if state_timer <= 0:
				state = State.ATTACK_ACTIVE
				var mv: Dictionary = verified_attacks.get(str(active_attack_anim), {})
				var tot_f: int = int(mv.get("total_frames", 14))
				state_timer = clampi(tot_f, 10, 22)
				hit_players_this_swing.clear()
				if pending_launch_vy > 0.0:
					vel_y = pending_launch_vy
				if pending_proj_kind != "":
					_fire_pending_projectile()
				elif held_weapon_slug == "pipe":
					sfx_requested.emit("pipe_swing")
				else:
					sfx_requested.emit("knife_slash" if held_weapon_slug in ["knife", "katana", "kunai"] else "punch_swing")
		State.ATTACK_ACTIVE:
			step_animation()
			if absf(active_rush_vx) > 0.01:
				pos_x = clampf(pos_x + float(facing) * active_rush_vx, cam_min_x - 8.0, cam_max_x + 8.0)
			if vel_y != 0.0 or (pos_y > 0.0 and module_id not in ["jet", "vehelits"]):
				pos_y += vel_y
				vel_y -= GRAVITY_PX
				if pos_y <= 0.0:
					pos_y = 0.0
					vel_y = 0.0
			if burst_shots_left > 0:
				burst_shot_timer -= 1
				if burst_shot_timer <= 0:
					burst_shots_left -= 1
					burst_shot_timer = 5
					projectile_fired.emit("bullet", pos_x + float(facing) * 20.0, 48.0, pos_z, facing, 6.0, 12, false)
					sfx_requested.emit("gun_shot")
			state_timer -= 1
			if state_timer <= 0:
				if module_id == "jet":
					pos_y = 26.0
				elif module_id != "vehelits":
					pos_y = 0.0
				vel_y = 0.0
				state = State.IDLE_PAUSE
				state_timer = 12 if is_boss else 20
				ai_cooldown = active_cooldown_after
				play_anim(RomProvenance.ENEMY_ANIM_IDLE, true, true)
		State.GRABBED:
			if grabber == null or not is_instance_valid(grabber):
				state = State.IDLE_PAUSE
				state_timer = 14
				play_anim(RomProvenance.ENEMY_ANIM_IDLE, true, true)
			else:
				step_animation()
				if anim_finished:
					play_anim(RomProvenance.ENEMY_ANIM_GRABBED if _anim_map.has(RomProvenance.ENEMY_ANIM_GRABBED) else RomProvenance.ENEMY_ANIM_HIT_GUT, true, true)
		State.BEING_THROWN:
			if grabber == null or not is_instance_valid(grabber):
				release_grab()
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
			if module_id == "vehelits":
				# @rom 0x020AE2..0x020B4A: Vehelits 20-frame blink recoil
				pos_x = clampf(pos_x + vel_x, cam_min_x - 16.0, cam_max_x + 16.0)
			step_animation()
			state_timer -= 1
			if state_timer <= 0:
				consecutive_hits = 0
				vel_x = 0.0
				state = State.APPROACH
				play_anim(0x30 if module_id == "vehelits" else RomProvenance.ENEMY_ANIM_IDLE, true, true)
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
				if module_id == "jet":
					pos_y = 26.0 # @rom 0x01A0C6 Jetpack takeoff on wakeup
				play_anim(RomProvenance.ENEMY_ANIM_IDLE, true, true)
		State.KO_FADE:
			state_timer -= 1
			if _body_sprite != null:
				_body_sprite.visible = (state_timer % 4) < 2
			if state_timer <= 0:
				queue_free()
				return

	sync_transform_to_screen()


func _fire_pending_projectile() -> void:
	var kind := pending_proj_kind
	pending_proj_kind = ""
	var spawn_y := 48.0 if kind in ["bullet", "laser"] else 44.0
	projectile_fired.emit(kind, pos_x + float(facing) * 20.0, spawn_y, pos_z, facing, pending_proj_spd, pending_proj_dmg, pending_proj_kd)
	match kind:
		"bullet": sfx_requested.emit("gun_shot")
		"laser": sfx_requested.emit("laser_beam")
		"fire": sfx_requested.emit("fire_breath")
		_: sfx_requested.emit("knife_slash")


func _drop_held_weapon_on_knockdown() -> void:
	if held_weapon_slug != "" and module_id in ["galsia_donovan", "jack", "biker", "ninja"]:
		var dropped := held_weapon_slug
		held_weapon_slug = ""
		weapon_dropped.emit(dropped, held_weapon_drops_left, pos_x, pos_z)


func get_active_hitbox() -> Dictionary:
	# @rom 0x02099C: Vehelits flying ram is active throughout APPROACH flight
	if module_id == "vehelits" and state == State.APPROACH and invuln_frames <= 0:
		return {
			"reach_x": 32.0,
			"offset_y": 40.0,
			"damage": 16,
			"knockdown": true,
		}
	if state != State.ATTACK_ACTIVE or pending_proj_spd > 0.0 and active_attack_anim in [0x36, 0x38, 0x40, 0x48] and module_id in ["jack", "mr_x", "particle", "ninja"]:
		return {}
	return {
		"reach_x": active_attack_reach,
		"offset_y": active_attack_offset_y,
		"damage": active_attack_dmg,
		"knockdown": active_attack_kd,
	}


func take_hit(damage: int, knockdown: bool, attacker_x: float) -> bool:
	if state in [State.KNOCKDOWN, State.LYING, State.KO_FADE, State.THROWN, State.BEING_THROWN] or invuln_frames > 0:
		return false

	# @rom 0x01572E (Barbon) & 0x02076A (Shiva): Frontal high-guard block + backward slide + counter!
	var is_frontal := (signf(attacker_x - pos_x) == float(facing)) or absf(attacker_x - pos_x) < 8.0
	if module_id in ["barbon", "shiva"] and not knockdown and (state in [State.APPROACH, State.GUARD_BLOCK] or consecutive_hits >= 2) and is_frontal:
		consecutive_hits = 0
		hitstop_frames = 4
		var slide_dir := -1.0 if attacker_x >= pos_x else 1.0
		enter_guard_stance(18, slide_dir * 3.0)
		sfx_requested.emit("pipe_hit")
		return false

	# @rom 0x013180 (Abadede super-armor) & boss combo-breakout counter after 3 hits
	if is_boss and module_id != "vehelits" and not knockdown and consecutive_hits >= (2 if module_id == "abadede" else 3):
		consecutive_hits = 0
		invuln_frames = 14
		ai_cooldown = 0
		start_rom_attack(0x3A if _anim_map.has(0x3A) else 0x38, 4, 2.0, 32, "", 0.0, 18, true)
		return false

	consecutive_hits += 1
	var is_air_hit := pos_y > 0.0 and module_id not in ["jet", "vehelits"]
	var res := CombatResolver.resolve_strike(damage, knockdown, is_air_hit, false, attacker_x, pos_x)
	hp = maxi(0, hp - int(res["damage"]))
	hitstop_frames = int(res["hitstop_frames"])
	flash_frames = 6

	# @rom 0x020A7A..0x020B4A: Vehelits blink-recoil when non-lethally struck
	if module_id == "vehelits" and hp > 0:
		invuln_frames = 20
		state = State.HITSTUN
		state_timer = 20
		vel_x = float(res["push_dir"]) * 4.0
		sfx_requested.emit("hit_light")
		return true

	if hp <= 0 or bool(res["knockdown"]):
		_drop_held_weapon_on_knockdown()
		state = State.KNOCKDOWN
		knocked_down_bounced = false
		vel_y = float(res["launch_vy"])
		vel_x = (3.0 if hp <= 0 else 2.0) * float(res["push_dir"])
		play_anim(RomProvenance.ENEMY_ANIM_KNOCKDOWN if _anim_map.has(RomProvenance.ENEMY_ANIM_KNOCKDOWN) else RomProvenance.ENEMY_ANIM_LYING, false, true)
		if hp <= 0:
			# @rom 0x00E800 (0x020B Electra), 0x013216 (0x022E heavy boss roar), 0x00E6DA (0x020A KO scream)
			var ko_sfx := "ko_female" if module_id == "electra" else ("boss_roar" if module_id in ["abadede", "zamza", "rbear"] else "ko_fall")
			sfx_requested.emit(ko_sfx)
		else:
			sfx_requested.emit("hit_knockdown")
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
