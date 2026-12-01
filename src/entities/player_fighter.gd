class_name PlayerFighter
extends Entity25D
## Playable Streets of Rage 2 hero (Max, Axel, Blaze, Skate) with 1:1 ROM physics,
## 4-hit combo chain, Blitz (→→B), Defensive/Offensive Specials (A / →+A), Back Attack (B+C),
## Front/Back Grab, Pummel, Vault, Throws/Suplex, Weapon Swing/Throw, and Ukemi.

enum State {
	IDLE,
	WALK,
	DASH,
	JUMP_SQUAT,
	JUMP_AIR,
	JUMP_LAND,
	ATTACK,
	BLITZ,
	DEF_SPECIAL,
	OFF_SPECIAL,
	BACK_ATTACK,
	GRAB_FRONT,
	GRAB_BACK,
	GRAB_PUMMEL,
	VAULT,
	MAX_GRAB_JUMP,
	THROW,
	HITSTUN,
	KNOCKDOWN,
	LYING,
	KO,
}

# @rom 0x00561A (Front Grab) & 0x005692 (Back Grab) exact per-hero snap distances in pixels
const FRONT_GRAB_SNAP_PX: Dictionary = {"max": 32.0, "axel": 40.0, "blaze": 32.0, "skate": 24.0}
const BACK_GRAB_SNAP_PX: Dictionary = {"max": 24.0, "axel": 16.0, "blaze": 16.0, "skate": 24.0}

var player_index: int = 1 # 1 or 2
var char_slug: String = "axel"
var char_data: Dictionary = {}
var state: State = State.IDLE
var input_buf: InputBuffer = InputBuffer.new()

# Physics from ROM characters.json
var walk_vx: float = 1.25
var walk_vz: float = 0.625
var dash_vx: float = 0.0
var jump_vy0: float = 4.75

# Combat state
var combo_stage: int = 0 # 0..3
var combo_window_timer: int = 0
var combo_queued: bool = false
var current_move_key: String = ""
var current_move_data: Dictionary = {}
var hit_targets_this_swing: Array = []
var _last_hitbox_frame_idx: int = -1
var def_special_connected: bool = false
var air_attack_used: bool = false
var state_timer: int = 0

# Grab & Weapon state
var grabbed_enemy: Node = null
var grab_hits_done: int = 0
var grab_cooldown: int = 0
var grab_away_frames: int = 0
var _vault_anchor_x: float = 0.0
var _vault_saved_frac_x: float = 0.0
var _vault_count: int = 0
var _max_jump_from_back: bool = false
var _max_slam_pending: bool = false
var _pummel_is_finisher: bool = false
var _pummel_damage: int = 8
var _pummel_hit_applied: bool = false
var _pummel_hit_frame: int = 0
var _active_throw_traj: Dictionary = {}
var _is_back_throw: bool = false
var _throw_released: bool = false
var _throw_enemy_start_x: float = 0.0
var _throw_hop_active: bool = false
var held_weapon_slug: String = ""
var held_weapon_drops_left: int = 3
var _weapon_sprite: Sprite2D = null

# Visually verified ROM non-attack animation IDs (canonical source: RomProvenance.HERO_ANIM_*)
const ANIM_IDLE: int = RomProvenance.HERO_ANIM_IDLE
const ANIM_WALK: int = RomProvenance.HERO_ANIM_WALK
const ANIM_VICTORY: int = RomProvenance.HERO_ANIM_VICTORY
const ANIM_VAULT: int = RomProvenance.HERO_ANIM_VAULT
const ANIM_GRAB_FRONT: int = RomProvenance.HERO_ANIM_GRAB_FRONT
const ANIM_GRAB_BACK: int = RomProvenance.HERO_ANIM_GRAB_BACK
const ANIM_HITSTUN: int = RomProvenance.HERO_ANIM_HITSTUN
const ANIM_KNOCKDOWN: int = RomProvenance.HERO_ANIM_KNOCKDOWN
const ANIM_LYING: int = RomProvenance.HERO_ANIM_LYING
const ANIM_WAKEUP: int = RomProvenance.HERO_ANIM_WAKEUP
const ANIM_PICKUP: int = RomProvenance.HERO_ANIM_PICKUP
const ANIM_SQUAT_DASH: int = RomProvenance.HERO_ANIM_SQUAT_DASH
const ANIM_JUMP: int = RomProvenance.HERO_ANIM_JUMP

var is_duel_mode: bool = false

# Signals for StageController & SoundDriver
signal sfx_requested(slug: String)
signal voice_requested(voice_id: String)
signal weapon_thrown(player: PlayerFighter, weapon_slug: String, x: float, y: float, z: float, dir: int)
signal weapon_dropped(weapon_slug: String, drops_left: int, x: float, z: float)
signal player_ko(player: PlayerFighter)


func init_character(p_index: int, slug: String) -> void:
	player_index = p_index
	char_slug = slug
	char_data = AssetRegistry.get_character(slug)
	if char_data.is_empty():
		char_data = AssetRegistry.get_character("axel")
		char_slug = "axel"

	max_hp = int(char_data.get("max_hp", 104))
	hp = max_hp
	display_hp = float(hp)

	var hb: Dictionary = char_data.get("hurtbox", {})
	hurt_half_w = float(hb.get("half_width_x", 14))
	hurt_height_y = float(hb.get("height_y", 80))
	hurt_z_tol = float(hb.get("z_tolerance", 4))

	var phys: Dictionary = char_data.get("physics", {})
	walk_vx = float(phys.get("walk_vx_px", 1.25))
	walk_vz = float(phys.get("walk_vz_px", 0.625))
	dash_vx = float(phys.get("dash_vx_px", 0.0)) if phys.get("dash_vx_px") != null else 0.0
	jump_vy0 = absf(float(phys.get("jump_vy0_px", -4.75)))

	load_sprite_set("characters", char_slug)
	if _weapon_sprite == null:
		_weapon_sprite = Sprite2D.new()
		_weapon_sprite.name = "HeldWeaponSprite"
		_weapon_sprite.centered = false
		_weapon_sprite.z_index = 1
		_weapon_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_weapon_sprite.visible = false
		add_child(_weapon_sprite)
	state = State.IDLE
	invuln_frames = 120 # @rom 0x00C452 spawn i-frames
	sync_transform_to_screen()
	_update_weapon_sprite()


func _update_weapon_sprite() -> void:
	if _weapon_sprite == null:
		return
	if held_weapon_slug == "" or state in [State.KNOCKDOWN, State.LYING, State.KO, State.GRAB_FRONT, State.GRAB_BACK, State.GRAB_PUMMEL, State.VAULT, State.MAX_GRAB_JUMP, State.THROW]:
		_weapon_sprite.visible = false
		return
	# @rom 0x011060..0x011120 discrete VDP weapon poses + 0x011024 hand-attachment table (zero rotation)
	sync_held_weapon_sprite(_weapon_sprite, held_weapon_slug)


func sync_transform_to_screen() -> void:
	super.sync_transform_to_screen()
	# @rom 0x005610: addq.w #1, d0 -> hero renders 1 Z-unit in front of grabbed/vaulted/thrown enemy
	if state in [State.GRAB_FRONT, State.GRAB_BACK, State.GRAB_PUMMEL, State.VAULT, State.MAX_GRAB_JUMP, State.THROW]:
		z_index = FixedMath.depth_to_z_index(pos_z) + 1


func step_player(input_mask: int, z_min: float, z_max: float, cam_min_x: float, cam_max_x: float, enemies: Array) -> void:
	input_buf.step_frame(input_mask)

	if grab_cooldown > 0:
		grab_cooldown -= 1

	if step_common_timers():
		_update_weapon_sprite()
		return

	if combo_window_timer > 0:
		combo_window_timer -= 1
		if combo_window_timer == 0:
			combo_stage = 0

	match state:
		State.IDLE, State.WALK, State.DASH:
			_step_ground_neutral(z_min, z_max, cam_min_x, cam_max_x, enemies)
		State.JUMP_SQUAT:
			step_animation()
			state_timer -= 1
			if state_timer <= 0:
				state = State.JUMP_AIR
				vel_y = jump_vy0
				air_attack_used = false
				sfx_requested.emit("jump_whoosh")
		State.JUMP_AIR:
			_step_jump_air(z_min, z_max, cam_min_x, cam_max_x)
		State.JUMP_LAND:
			# @rom 0x00C1EC..0x00C254: 3-frame landing recovery squat (0x1E) before returning to IDLE
			step_animation()
			state_timer -= 1
			if state_timer <= 0:
				state = State.IDLE
				play_anim(ANIM_IDLE, true, true)
		State.ATTACK, State.BLITZ, State.DEF_SPECIAL, State.OFF_SPECIAL, State.BACK_ATTACK:
			_step_attack_state(z_min, z_max, cam_min_x, cam_max_x)
		State.GRAB_FRONT, State.GRAB_BACK:
			_step_grab_state(enemies, cam_min_x, cam_max_x)
		State.GRAB_PUMMEL:
			_step_grab_pummel_state()
		State.VAULT:
			_step_vault_state(cam_min_x, cam_max_x)
		State.MAX_GRAB_JUMP:
			_step_max_grab_jump_state(cam_min_x, cam_max_x)
		State.THROW:
			_step_throw_state(cam_min_x, cam_max_x)
		State.HITSTUN:
			# Authentic SoR2 emergency escape: Defensive Special (A) cancels out of hitstun!
			if hp > 8 and input_buf.is_defensive_special_pressed():
				def_special_connected = false
				is_vulnerable = false
				_start_move("defensive_special", State.DEF_SPECIAL)
				_emit_defensive_special_audio()
				sync_transform_to_screen()
				_update_weapon_sprite()
				return
			step_animation()
			state_timer -= 1
			if state_timer <= 0:
				state = State.IDLE
				play_anim(ANIM_IDLE, true, true)
		State.KNOCKDOWN:
			step_animation()
			# Ukemi safe landing (ROM 0x00C32A: UP + C right before landing)
			if pos_y > 0.0 and pos_y < 14.0 and vel_y < 0.0 and input_buf.is_held(InputBuffer.BIT_UP) and input_buf.is_just_pressed(InputBuffer.BIT_C):
				pos_y = 0.0
				vel_x = 0.0
				vel_y = 0.0
				invuln_frames = 30
				state = State.IDLE
				play_anim(ANIM_IDLE, true, true)
			elif step_knockdown_arc(z_min, z_max, cam_min_x, cam_max_x):
				if hp <= 0:
					state = State.KO
					play_anim(ANIM_LYING, false, true)
					player_ko.emit(self)
				else:
					state = State.LYING
					lie_timer = 45
					play_anim(ANIM_LYING, false, true)
		State.LYING:
			lie_timer -= 1
			if lie_timer == 12:
				play_anim(ANIM_WAKEUP, false, true)
			if lie_timer <= 0:
				invuln_frames = 30 if is_duel_mode else 60 # ROM 0x00C452 wakeup i-frames
				state = State.IDLE
				play_anim(ANIM_IDLE, true, true)
		State.KO:
			pass

	sync_transform_to_screen()
	_update_weapon_sprite()


func _step_ground_neutral(z_min: float, z_max: float, cam_min_x: float, cam_max_x: float, enemies: Array) -> void:
	is_vulnerable = true

	# 1. Check Back Attack (B + C chord)
	if input_buf.consume_back_attack_chord():
		_start_move("back_attack", State.BACK_ATTACK)
		return

	# 2. Check Blitz Attack (→ → + B)
	var blitz_dir := input_buf.consume_blitz_attack()
	if blitz_dir != 0:
		facing = blitz_dir
		_start_move("blitz_attack", State.BLITZ)
		_emit_blitz_audio()
		return

	# 3. Check Specials (A = Defensive, → + A = Offensive; requires HP > 8)
	if hp > 8:
		if input_buf.is_offensive_special_pressed():
			var h := input_buf.get_horizontal_axis()
			if h != 0:
				facing = h
			_start_move("offensive_special", State.OFF_SPECIAL)
			_emit_offensive_special_audio()
			return
		elif input_buf.is_defensive_special_pressed():
			def_special_connected = false
			is_vulnerable = false # ROM 0x00ADB6: invulnerable during defensive special
			_start_move("defensive_special", State.DEF_SPECIAL)
			_emit_defensive_special_audio()
			return

	# 4. Check Jump (C) (@rom 0x00BDB0: 5-frame squat with anim 0x04)
	if input_buf.is_just_pressed(InputBuffer.BIT_C):
		var was_dashing := (state == State.DASH)
		state = State.JUMP_SQUAT
		state_timer = 4 # 5 total squat ticks (frame of press + 4 countdown ticks)
		var cur_spd := dash_vx if (was_dashing and dash_vx > 0.0) else walk_vx
		vel_x = float(input_buf.get_horizontal_axis()) * cur_spd
		vel_z = 0.0
		play_anim(ANIM_JUMP, false, true)
		return

	# 5. Check Attack / Dash Attack / Weapon Swing or Throw (B)
	if input_buf.is_just_pressed(InputBuffer.BIT_B):
		if state == State.DASH and dash_vx > 0.0 and held_weapon_slug == "":
			_start_move("blitz_attack", State.BLITZ)
			_emit_blitz_audio()
			return
		if held_weapon_slug != "":
			_start_weapon_attack(enemies)
		else:
			_start_combo_attack()
		return

	# 6. Movement & Turn-around (@rom 0x00C054..0x00C0AE: turning resets combo stage & window!)
	var hx := input_buf.get_horizontal_axis()
	var vz := input_buf.get_vertical_axis()
	var dash_dir := input_buf.get_double_tap_held_dir()
	if hx != 0:
		if hx != facing:
			combo_stage = 0
			combo_window_timer = 0
		facing = hx

	# @rom 0x00C06C / 0x00C09A: short post-jab stationary window ($9e) prevents drifting mid-combo while keeping turn/jump/special instant!
	if combo_window_timer > 0 and dash_dir == 0:
		state = State.IDLE
		play_anim(ANIM_IDLE, true, false)
		step_animation()
		return

	if dash_vx > 0.0 and dash_dir != 0 and hx == dash_dir:
		state = State.DASH
		pos_x = clampf(pos_x + float(hx) * dash_vx, cam_min_x, cam_max_x)
		pos_z = clampf(pos_z + float(vz) * walk_vz, z_min, z_max)
		play_anim(ANIM_SQUAT_DASH, true, false)
		step_animation()
	elif hx != 0 or vz != 0:
		pos_x = clampf(pos_x + float(hx) * walk_vx, cam_min_x, cam_max_x)
		pos_z = clampf(pos_z + float(vz) * walk_vz, z_min, z_max)
		state = State.WALK
		play_anim(ANIM_WALK, true, false)
		step_animation()

		# @rom 0x0052B4..0x005418: Auto-grab check on contact with non-invulnerable grounded enemy
		if grab_cooldown <= 0 and held_weapon_slug == "":
			for en in enemies:
				if en != null and is_instance_valid(en) and en.invuln_frames == 0 and en.has_method("can_be_grabbed") and en.can_be_grabbed():
					var dx_en: float = en.pos_x - pos_x
					var dz_en: float = absf(en.pos_z - pos_z)
					var z_tol_sum: float = hurt_z_tol + float(en.hurt_z_tol)
					if dz_en <= maxf(14.0, z_tol_sum) and absf(dx_en) <= maxf(21.0, float(en.hurt_half_w) + 6.0) and (hx == 0 or absf(dx_en) <= 10.0 or signf(dx_en) == float(facing)):
						if hx == 0 and absf(dx_en) > 1.0:
							facing = 1 if dx_en >= 0.0 else -1
						# @rom 0x0055AC..0x0055EA: Same facing = Back Grab (0x0A), opposite facing = Front Grab (0x08)
						var from_front: bool = (en.facing != facing)
						_enter_grab(en, from_front, cam_min_x, cam_max_x)
						return
	else:
		state = State.IDLE
		play_anim(ANIM_IDLE, true, false)
		step_animation()


func _step_jump_air(z_min: float, z_max: float, cam_min_x: float, cam_max_x: float) -> void:
	# @rom 0x00C1BA..0x00C1E2: Mid-air horizontal accel ±0.25 px/f² clamped to ±2.0 px/f
	var hx := input_buf.get_horizontal_axis()
	if hx != 0:
		vel_x = clampf(vel_x + float(hx) * 0.25, -2.0, 2.0)

	if not air_attack_used and input_buf.is_just_pressed(InputBuffer.BIT_B):
		air_attack_used = true
		var move_key := "jump_down_attack" if input_buf.is_held(InputBuffer.BIT_DOWN) else ("jump_kick_neutral" if absf(vel_x) < 0.1 else "jump_kick_forward")
		_select_move_data(move_key)
		sfx_requested.emit("punch_swing")

	pos_x = clampf(pos_x + vel_x, cam_min_x, cam_max_x)
	pos_z = clampf(pos_z + vel_z, z_min, z_max)
	pos_y += vel_y
	vel_y -= GRAVITY_PX
	step_animation()

	if pos_y <= 0.0:
		# @rom 0x00C1EC..0x00C254: Enter 3-frame 0x1E landing squat + 0x0422 landing thud (@rom 0x00C1FE)
		pos_y = 0.0
		vel_x = 0.0
		vel_y = 0.0
		vel_z = 0.0
		current_move_key = ""
		current_move_data = {}
		hit_targets_this_swing.clear()
		state = State.JUMP_LAND
		state_timer = 3
		play_anim(ANIM_SQUAT_DASH, false, true)
		sfx_requested.emit("jump_land")


func _start_combo_attack() -> void:
	var keys := ["combo_1_jab", "combo_2_jab", "combo_3_strike", "combo_4_finisher"]
	var k: String = keys[clampi(combo_stage, 0, keys.size() - 1)]
	_start_move(k, State.ATTACK)
	sfx_requested.emit("punch_swing")


func _start_weapon_attack(enemies: Array = []) -> void:
	# Authentic SoR2 Knife/Kunai behavior:
	# Blaze stabs up close; Axel/Max/Skate throw Knife/Kunai when no enemy is within 48px (or when holding forward)
	var enemy_close := false
	for en in enemies:
		if en != null and is_instance_valid(en) and en.hp > 0:
			if absf(en.pos_x - pos_x) <= 52.0 and absf(en.pos_z - pos_z) <= 12.0:
				enemy_close = true
				break

	var should_throw := false
	if held_weapon_slug in ["knife", "kunai"]:
		if char_slug == "blaze":
			should_throw = (not enemy_close) and (input_buf.get_horizontal_axis() == facing)
		else:
			should_throw = not enemy_close
	elif input_buf.is_held(InputBuffer.BIT_RIGHT if facing > 0 else InputBuffer.BIT_LEFT) and input_buf.is_held(InputBuffer.BIT_DOWN):
		should_throw = true

	if should_throw:
		var wslug := held_weapon_slug
		held_weapon_slug = ""
		_start_move("weapon_throw_knife" if wslug in ["knife", "kunai"] else "weapon_throw_heavy", State.ATTACK)
		# @rom 0x00C6C6..0x00C6E0: spawn_dx = ±36..60 px, spawn_y = 52.0 px (-$34)
		weapon_thrown.emit(self, wslug, pos_x + float(facing) * 36.0, pos_y + 52.0, pos_z, facing)
		sfx_requested.emit("knife_slash")
		return

	var key := "weapon_knife_stab"
	match held_weapon_slug:
		"pipe": key = "weapon_pipe_swing"
		"katana": key = "weapon_katana_swing"
		"kunai": key = "weapon_kunai_stab"
	_start_move(key, State.ATTACK)
	# @rom 0x00BFD0 (0x0423 pipe/katana heavy swing) vs @rom 0x00BD50 (0x0424 knife/kunai slash)
	sfx_requested.emit("pipe_swing" if held_weapon_slug in ["pipe", "katana"] else "knife_slash")


func _emit_defensive_special_audio() -> void:
	# @rom 0x00AE0E: per-hero Defensive Special SFX (Max=0x0431, Axel=0x0430, Blaze=0x0432, Skate=0x0433)
	sfx_requested.emit("special_def_" + char_slug)


func _emit_offensive_special_audio() -> void:
	# @rom 0x00AE3E..0x00AE7C: per-hero Offensive Special Z80 PCM voice callout + YM2612 SFX
	match char_slug:
		"max":
			voice_requested.emit("voice_max_thunder_tackle")
			sfx_requested.emit("blitz_whoosh")
		"axel":
			voice_requested.emit("voice_axel_grand_upper")
			sfx_requested.emit("special_def_axel")
		"blaze":
			voice_requested.emit("voice_blaze_hishou")
			sfx_requested.emit("special_def_blaze")
		"skate":
			voice_requested.emit("voice_skate_inline_rush")
			sfx_requested.emit("skate_dash")
		_:
			sfx_requested.emit("special_def_axel")


func _emit_blitz_audio() -> void:
	# @rom 0x00BE5C..0x00BEA0: per-hero Blitz (→→B) Z80 PCM voice callout + YM2612 SFX
	match char_slug:
		"max":
			sfx_requested.emit("blitz_whoosh")
		"axel":
			voice_requested.emit("voice_axel_grand_upper")
			sfx_requested.emit("punch_swing")
		"blaze":
			voice_requested.emit("voice_blaze_kikou_shou")
			sfx_requested.emit("punch_swing")
		"skate":
			sfx_requested.emit("skate_dash")
			sfx_requested.emit("jump_whoosh")
		_:
			sfx_requested.emit("blitz_whoosh")


func _select_move_data(move_key: String) -> void:
	current_move_key = move_key
	var moves: Dictionary = char_data.get("moves", {})
	current_move_data = moves.get(move_key, {})
	hit_targets_this_swing.clear()
	_last_hitbox_frame_idx = -1
	var anim_id := int(current_move_data.get("anim_id", 0x3A))
	play_anim(anim_id, false, true)


func _start_move(move_key: String, target_state: State) -> void:
	state = target_state
	combo_queued = false
	_select_move_data(move_key)
	state_timer = maxi(8, int(current_move_data.get("total_frames", 14)))


func _step_attack_state(z_min: float, z_max: float, cam_min_x: float, cam_max_x: float) -> void:
	# Allow Defensive Special (A) emergency cancel out of normal attacks when flanked from behind!
	if state == State.ATTACK and hp > 8 and input_buf.is_defensive_special_pressed():
		def_special_connected = false
		is_vulnerable = false
		combo_queued = false
		combo_stage = 0
		_start_move("defensive_special", State.DEF_SPECIAL)
		_emit_defensive_special_audio()
		return

	# @rom 0x00C468..0x00C4B6: NEVER auto-chain into next jab without passing through IDLE!
	# Returning to IDLE after every swing guarantees instant turn-around, B+C back-attack, jump, or special.
	var hx_atk := input_buf.get_horizontal_axis()
	if state == State.ATTACK and hx_atk == -facing:
		combo_queued = false

	# Forward momentum during Blitz & Offensive Special
	if state == State.BLITZ:
		pos_x = clampf(pos_x + float(facing) * 2.25, cam_min_x, cam_max_x)
	elif state == State.OFF_SPECIAL:
		pos_x = clampf(pos_x + float(facing) * 1.25, cam_min_x, cam_max_x)

	step_animation()
	state_timer -= 1
	if state_timer <= 0 or anim_finished:
		if state == State.DEF_SPECIAL and def_special_connected:
			hp = maxi(1, hp - 8)
		elif state == State.OFF_SPECIAL:
			hp = maxi(1, hp - 8)

		is_vulnerable = true
		var was_attack := (state == State.ATTACK)
		var was_finisher := (current_move_key == "combo_4_finisher" or current_move_key.begins_with("weapon_"))
		var had_hit := not hit_targets_this_swing.is_empty()
		current_move_key = ""
		current_move_data = {}
		hit_targets_this_swing.clear()
		combo_queued = false

		if was_attack and had_hit and not was_finisher and hx_atk != -facing:
			combo_stage = (combo_stage + 1) % 4
			combo_window_timer = 8 # @rom 0x00C024: $9e(a2) short stationary chain window
		elif was_attack:
			combo_stage = 0
			combo_window_timer = 0

		if hx_atk != 0:
			facing = hx_atk
		state = State.IDLE
		play_anim(ANIM_IDLE, true, true)


func _get_grab_snap_px(from_front: bool) -> float:
	var throws: Dictionary = char_data.get("throws", {})
	if from_front:
		return float(throws.get("front_grab_snap_px", FRONT_GRAB_SNAP_PX.get(char_slug, 32.0)))
	return float(throws.get("back_grab_snap_px", BACK_GRAB_SNAP_PX.get(char_slug, 16.0)))


func _enter_front_grab(enemy: Node, cam_min_x: float = 0.0, cam_max_x: float = 99999.0) -> void:
	_enter_grab(enemy, true, cam_min_x, cam_max_x)


func _enter_grab(enemy: Node, from_front: bool, cam_min_x: float = 0.0, cam_max_x: float = 99999.0) -> void:
	# @rom 0x00559C..0x005618: Latch Front Grab (0x08) or Back Grab (0x0A) with exact per-hero snap distance
	grabbed_enemy = enemy
	grab_hits_done = 0
	grab_away_frames = 0
	_vault_count = 0
	pos_y = 0.0
	vel_x = 0.0
	vel_y = 0.0
	state = State.GRAB_FRONT if from_front else State.GRAB_BACK
	state_timer = 180
	var snap_dx := _get_grab_snap_px(from_front)
	pos_x = clampf(floorf(enemy.pos_x) - float(facing) * snap_dx + fposmod(pos_x, 1.0), cam_min_x, cam_max_x)
	pos_z = enemy.pos_z
	enemy.facing = -facing if from_front else facing
	enemy.set_grabbed(self, from_front)
	play_anim(ANIM_GRAB_FRONT if from_front else ANIM_GRAB_BACK, true, true)


func _release_grab_cleanly() -> void:
	if grabbed_enemy != null and is_instance_valid(grabbed_enemy):
		grabbed_enemy.release_grab()
	grabbed_enemy = null
	grab_away_frames = 0
	grab_hits_done = 0
	_vault_count = 0
	pos_y = 0.0
	vel_y = 0.0
	is_vulnerable = true
	grab_cooldown = 12
	state = State.IDLE
	play_anim(ANIM_IDLE, true, true)


func _step_grab_state(_enemies: Array, cam_min_x: float = 0.0, cam_max_x: float = 99999.0) -> void:
	if grabbed_enemy == null or not is_instance_valid(grabbed_enemy) or grabbed_enemy.hp <= 0 or grabbed_enemy.state != EnemyFighter.State.GRABBED:
		_release_grab_cleanly()
		return

	state_timer -= 1
	if state_timer <= 0:
		_release_grab_cleanly()
		return

	# @rom 0x00CBC8..0x00CC46 & 0x00CC5A..0x00CC94: BOTH Offensive (→+A) and Defensive (A) Specials break out of grabs!
	if hp > 8:
		if state == State.GRAB_FRONT and input_buf.is_offensive_special_pressed():
			var h_sp := input_buf.get_horizontal_axis()
			_release_grab_cleanly()
			if h_sp != 0:
				facing = h_sp
			_start_move("offensive_special", State.OFF_SPECIAL)
			_emit_offensive_special_audio()
			return
		elif input_buf.is_defensive_special_pressed():
			_release_grab_cleanly()
			def_special_connected = false
			is_vulnerable = false
			_start_move("defensive_special", State.DEF_SPECIAL)
			_emit_defensive_special_audio()
			return

	# @rom 0x00CA44..0x00CB34 & 0x00CD00..0x00CD24:
	# Walk-away release checks ONLY horizontal opposite direction (`andi.w #$c00, d2`).
	# Holding UP/DOWN never breaks a grab; holding `-facing` continuously for 20 frames (`$14`) releases cleanly!
	var hx_away := input_buf.get_horizontal_axis()
	if hx_away == -facing and not input_buf.is_just_pressed(InputBuffer.BIT_B):
		grab_away_frames += 1
	else:
		grab_away_frames = 0
	if grab_away_frames >= 20:
		_release_grab_cleanly()
		return

	# Keep grabbed enemy anchored at exact ROM 0x00561A / 0x005692 snap distance
	var grab_dist := _get_grab_snap_px(state == State.GRAB_FRONT)
	grabbed_enemy.pos_x = pos_x + float(facing) * grab_dist
	grabbed_enemy.pos_z = pos_z
	grabbed_enemy.pos_y = 0.0

	# @rom 0x00CB58..0x00CBC6 & 0x00CC96..0x00CCFE: Jump (C) vaults over enemy (Axel/Blaze/Skate) or Grab-Jumps (Max)!
	if input_buf.is_just_pressed(InputBuffer.BIT_C):
		if char_slug == "max":
			# @rom 0x00CB7C..0x00CBB0: Max jumps straight up carrying the grabbed enemy ($2e = -$40000)
			_max_jump_from_back = (state == State.GRAB_BACK)
			_max_slam_pending = false
			is_vulnerable = false
			vel_y = 4.0
			vel_x = 0.0
			state = State.MAX_GRAB_JUMP
			play_anim(ANIM_VAULT, false, true)
			sfx_requested.emit("jump_whoosh")
			return

		# @rom 0x00CBB2..0x00CBC6: Axel/Blaze/Skate anchor at enemy's shoulders (x=enemy.x, pos_y=+64 / $5e=$ffc0)
		# and step all 5 discrete VDP handstand-somersault frames (0x06, 28 ticks) OVER the enemy's head!
		_vault_saved_frac_x = fposmod(pos_x, 1.0)
		_vault_anchor_x = grabbed_enemy.pos_x
		pos_x = _vault_anchor_x
		pos_y = 64.0
		pos_z = grabbed_enemy.pos_z
		is_vulnerable = false
		if state == State.GRAB_BACK:
			grabbed_enemy.set_grabbed(self, true) # @rom 0x00CCF8: ori.w #$c, $e(a3)
		state = State.VAULT
		play_anim(ANIM_VAULT, false, true)
		sfx_requested.emit("jump_whoosh")
		return

	if input_buf.is_just_pressed(InputBuffer.BIT_B):
		var hx := input_buf.get_horizontal_axis()
		var throws: Dictionary = char_data.get("throws", {})
		var can_throw_heavy := bool(throws.get("can_throw_heavy_enemies", false))
		var target_throwable: bool = grabbed_enemy.throwable_by_all or can_throw_heavy

		if state == State.GRAB_BACK:
			# @rom 0x00CD26..0x00CDA8: Back Grab + B -> Back Throw / German Suplex (0x32)!
			if target_throwable:
				_begin_rom_throw(true, cam_min_x, cam_max_x)
			else:
				_start_grab_pummel(RomProvenance.HERO_ANIM_GRAB_KNEE_FINISHER, 18, true, 1)
			return

		if hx == -facing and target_throwable:
			# @rom 0x00CA4E..0x00CA92: Front Grab + AWAY + B -> Shoulder / Judo Throw (0x30)!
			_begin_rom_throw(false, cam_min_x, cam_max_x)
			return

		if hx == facing or grab_hits_done > 0 or char_slug == "skate":
			# @rom 0x00CB3A..0x00CB56: 3-Knee Pummel sequence [0x42, 0x42, 0x44]
			grab_hits_done += 1
			var is_third := grab_hits_done >= 3
			var knee_anim := RomProvenance.HERO_ANIM_GRAB_KNEE_FINISHER if is_third else RomProvenance.HERO_ANIM_GRAB_KNEE_1
			var knee_dmg := 16 if is_third else (10 if char_slug == "max" else 8)
			var hit_fi := 1 if is_third else 0
			_start_grab_pummel(knee_anim, knee_dmg, is_third, hit_fi)
			return

		# @rom 0x00CAB2..0x00CB2C: Neutral B in Front Grab -> Headbutt / Flip-Kick / Bearhug (0x4E)!
		var headbutt_dmg := 22 if char_slug == "axel" else (20 if char_slug == "blaze" else 18)
		_start_grab_pummel(RomProvenance.HERO_ANIM_GRAB_KNEE, headbutt_dmg, true, 1)
		return

	step_animation()
	if anim_finished and state == State.GRAB_FRONT:
		play_anim(ANIM_GRAB_FRONT, true, true)
	elif anim_finished and state == State.GRAB_BACK:
		play_anim(ANIM_GRAB_BACK, true, true)


func _start_grab_pummel(anim_id: int, dmg: int, is_finisher: bool, hit_frame: int) -> void:
	state = State.GRAB_PUMMEL
	_pummel_is_finisher = is_finisher
	_pummel_damage = dmg
	_pummel_hit_applied = false
	_pummel_hit_frame = hit_frame
	vel_y = 3.0 if (char_slug == "blaze" and anim_id == RomProvenance.HERO_ANIM_GRAB_KNEE) else 0.0
	play_anim(anim_id, false, true)
	var dur_sum := 14
	if _anim_map.has(anim_id):
		dur_sum = 0
		for fr in _anim_map[anim_id].get("frames", []):
			dur_sum += maxi(1, int(fr.get("duration", 6)))
	state_timer = clampi(dur_sum, 8, 34)
	if char_slug == "skate" and anim_id == RomProvenance.HERO_ANIM_GRAB_KNEE:
		# @rom 0x00CB06: Skate Migraine yell (0x022B)
		voice_requested.emit("voice_skate_headbutt")
	sfx_requested.emit("punch_swing")


func _step_grab_pummel_state() -> void:
	# @rom 0x00C58E..0x00C5E4: Step knee/headbutt animation; return to GRAB_FRONT after knees 1 & 2, release on 3rd/headbutt
	step_animation()
	state_timer -= 1
	if vel_y != 0.0 or pos_y > 0.0:
		pos_y += vel_y
		vel_y -= GRAVITY_PX
		if pos_y <= 0.0:
			pos_y = 0.0
			vel_y = 0.0

	if not _pummel_hit_applied and anim_frame_idx >= _pummel_hit_frame:
		_pummel_hit_applied = true
		if grabbed_enemy != null and is_instance_valid(grabbed_enemy) and grabbed_enemy.hp > 0:
			if _pummel_is_finisher or grabbed_enemy.hp <= _pummel_damage:
				_pummel_is_finisher = true
				grabbed_enemy.release_grab()
				grabbed_enemy.take_hit(_pummel_damage, true, pos_x)
				grabbed_enemy = null
				sfx_requested.emit("hit_knockdown")
			else:
				grabbed_enemy.take_grab_pummel(_pummel_damage, pos_x)
				sfx_requested.emit("hit_heavy")

	if anim_finished or state_timer <= 0:
		pos_y = 0.0
		vel_y = 0.0
		if _pummel_is_finisher or grabbed_enemy == null or not is_instance_valid(grabbed_enemy) or grabbed_enemy.hp <= 0 or grabbed_enemy.state != EnemyFighter.State.GRABBED:
			grab_cooldown = 16
			_release_grab_cleanly()
		else:
			state = State.GRAB_FRONT
			state_timer = 180
			grab_away_frames = 0
			grabbed_enemy.pos_x = pos_x + float(facing) * _get_grab_snap_px(true)
			play_anim(ANIM_GRAB_FRONT, true, true)


func _step_vault_state(cam_min_x: float, cam_max_x: float) -> void:
	# @rom 0x00CF68..0x00D0D0: Step 5-frame shoulder-pivot handstand somersault (0x06) at (enemy.x, pos_y=64)
	is_vulnerable = false
	if grabbed_enemy != null and is_instance_valid(grabbed_enemy) and grabbed_enemy.hp > 0:
		_vault_anchor_x = grabbed_enemy.pos_x
		pos_z = grabbed_enemy.pos_z
	pos_x = _vault_anchor_x
	pos_y = 64.0

	# @rom 0x00D020..0x00D072: Skate mid-vault B press slams enemy directly from shoulders!
	if char_slug == "skate" and anim_frame_idx >= 1 and input_buf.is_just_pressed(InputBuffer.BIT_B):
		pos_y = 0.0
		facing = -facing
		if grabbed_enemy != null and is_instance_valid(grabbed_enemy) and grabbed_enemy.hp > 0:
			var snap_sk := _get_grab_snap_px(grabbed_enemy.facing != facing)
			pos_x = clampf(floorf(grabbed_enemy.pos_x) - float(facing) * snap_sk + _vault_saved_frac_x, cam_min_x, cam_max_x)
			grabbed_enemy.launch_from_throw(24, float(-facing) * 2.5, 2.5, 16)
			grabbed_enemy = null
		_active_throw_traj = {}
		_throw_released = true
		_throw_hop_active = false
		grab_cooldown = 16
		state = State.THROW
		state_timer = 20
		play_anim(RomProvenance.HERO_ANIM_MAX_ATOMIC_DROP, false, true)
		# @rom 0x00D040: Skate mid-vault slam yell (0x022C) + body slam thud (0x0426)
		voice_requested.emit("voice_skate_vault_slam")
		sfx_requested.emit("body_slam")
		return

	step_animation()
	if not anim_finished:
		return

	# @rom 0x00CF82..0x00D01E: Vault finished -> flip facing, snap to opposite side, latch Back/Front Grab (or release on 2nd vault)
	is_vulnerable = true
	pos_y = 0.0
	facing = -facing
	grab_away_frames = 0
	if grabbed_enemy != null and is_instance_valid(grabbed_enemy) and grabbed_enemy.hp > 0:
		var same_dir: bool = (grabbed_enemy.facing == facing)
		var snap_d: float = _get_grab_snap_px(not same_dir)
		pos_x = clampf(floorf(grabbed_enemy.pos_x) - float(facing) * snap_d + _vault_saved_frac_x, cam_min_x, cam_max_x)
		if _vault_count == 0:
			_vault_count = 1
			state = State.GRAB_BACK if same_dir else State.GRAB_FRONT
			state_timer = 180
			grabbed_enemy.set_grabbed(self, not same_dir)
			play_anim(ANIM_GRAB_BACK if same_dir else ANIM_GRAB_FRONT, true, true)
		else:
			_release_grab_cleanly()
	else:
		_release_grab_cleanly()


func _step_max_grab_jump_state(cam_min_x: float, cam_max_x: float) -> void:
	# @rom 0x00CDB2..0x00CF66: Max jumps carrying grabbed enemy; pressing B executes Jumping Body Slam (0x50) / Atomic Drop (0x52)
	is_vulnerable = false
	var hx := input_buf.get_horizontal_axis()
	if hx != 0:
		vel_x = clampf(vel_x + float(hx) * 0.25, -2.0, 2.0)
	pos_x = clampf(pos_x + vel_x, cam_min_x, cam_max_x)
	pos_y += vel_y
	vel_y -= GRAVITY_PX
	step_animation()

	if not _max_slam_pending and pos_y > 4.0 and input_buf.is_just_pressed(InputBuffer.BIT_B):
		_max_slam_pending = true
		play_anim(RomProvenance.HERO_ANIM_MAX_ATOMIC_DROP if _max_jump_from_back else RomProvenance.HERO_ANIM_MAX_SLAM, false, true)
		sfx_requested.emit("punch_swing")

	if grabbed_enemy != null and is_instance_valid(grabbed_enemy) and grabbed_enemy.hp > 0:
		var snap_m := _get_grab_snap_px(not _max_jump_from_back)
		grabbed_enemy.pos_x = clampf(pos_x + float(facing) * snap_m, cam_min_x - 16.0, cam_max_x + 16.0)
		grabbed_enemy.pos_y = maxf(0.0, pos_y)
		grabbed_enemy.pos_z = pos_z
		grabbed_enemy.sync_transform_to_screen()

	if pos_y <= 0.0:
		pos_y = 0.0
		vel_x = 0.0
		vel_y = 0.0
		if _max_slam_pending and grabbed_enemy != null and is_instance_valid(grabbed_enemy) and grabbed_enemy.hp > 0:
			var slam_dmg := int(char_data.get("throws", {}).get("max_slam_damage", 40))
			grabbed_enemy.pos_y = 0.0
			grabbed_enemy.launch_from_throw(slam_dmg, float(-facing if _max_jump_from_back else facing) * 2.0, 2.5, 32)
			grabbed_enemy = null
			_active_throw_traj = {}
			_throw_released = true
			_throw_hop_active = false
			grab_cooldown = 16
			state = State.THROW
			state_timer = 14
			# @rom 0x00CF1A: Max slam yell (0x0215) + body slam thud (0x0426)
			voice_requested.emit("voice_throw_max")
			sfx_requested.emit("body_slam")
		else:
			_release_grab_cleanly()


func _begin_rom_throw(is_back: bool, cam_min_x: float, cam_max_x: float) -> void:
	# @rom 0x00CA6E..0x00CAB0 (Front 0x30) & 0x00CD5A..0x00CDA8 (Back 0x32)
	var throws: Dictionary = char_data.get("throws", {})
	var traj: Dictionary = throws.get("back_throw" if is_back else "front_throw", {})
	var victim_anim := int(traj.get("victim_anim_id", 0x24))
	if not grabbed_enemy.begin_being_thrown(self, victim_anim):
		# Target flipped out of throw (e.g. Shiva @rom 0x0201DA)
		grabbed_enemy = null
		grab_cooldown = 16
		is_vulnerable = true
		state = State.IDLE
		play_anim(ANIM_IDLE, true, true)
		return

	is_vulnerable = false
	_is_back_throw = is_back
	_active_throw_traj = traj
	_throw_released = false
	_throw_hop_active = false
	_throw_enemy_start_x = grabbed_enemy.pos_x
	state = State.THROW
	var throw_anim := int(traj.get("anim_id", RomProvenance.HERO_ANIM_THROW_BACK if is_back else RomProvenance.HERO_ANIM_THROW_FRONT))
	play_anim(throw_anim, false, true)
	state_timer = maxi(20, int(traj.get("total_frames", 50)))
	_apply_throw_frame_attachment(cam_min_x, cam_max_x)
	# @rom 0x00CDAA: per-hero throw yell (Max=0x0215, Axel=0x0206, Blaze=0x0227, Skate=0x0207)
	voice_requested.emit("voice_throw_" + char_slug)
	sfx_requested.emit("punch_swing")


func _apply_throw_frame_attachment(cam_min_x: float, cam_max_x: float) -> void:
	if _throw_released:
		return
	if grabbed_enemy == null or not is_instance_valid(grabbed_enemy) or _active_throw_traj.is_empty():
		_throw_released = true
		return
	var rel_fi := int(_active_throw_traj.get("release_frame_index", 1))
	var tframes: Array = _active_throw_traj.get("frames", [])
	var lookup_idx := clampi(anim_frame_idx, 0, maxi(0, tframes.size() - 1))
	if lookup_idx < tframes.size():
		var entry: Dictionary = tframes[lookup_idx]
		var dx_rel := float(entry.get("dx_from_enemy", 0))
		var py_rel := float(entry.get("pos_y", 0))
		grabbed_enemy.pos_x = clampf(_throw_enemy_start_x + float(facing) * dx_rel, cam_min_x - 24.0, cam_max_x + 24.0)
		grabbed_enemy.pos_y = maxf(0.0, py_rel)
		grabbed_enemy.pos_z = pos_z
		grabbed_enemy.sync_transform_to_screen()
	if anim_frame_idx >= rel_fi:
		_release_thrown_enemy()


func _release_thrown_enemy() -> void:
	if _throw_released:
		return
	_throw_released = true
	if grabbed_enemy != null and is_instance_valid(grabbed_enemy):
		var dmg := int(_active_throw_traj.get("damage", 24))
		var lvx := float(_active_throw_traj.get("launch_vx_px", -3.0)) * float(facing)
		var lvy := float(_active_throw_traj.get("launch_vy_px", 2.75))
		var col_dmg := int(char_data.get("throws", {}).get("thrown_body_collateral_damage", 16))
		if _is_back_throw:
			grabbed_enemy.facing = -facing
		grabbed_enemy.launch_from_throw(dmg, lvx, lvy, col_dmg)
		grabbed_enemy = null
		# @rom 0x00C352: Back suplex pavement slam uses 0x0426 body_slam; front throw uses knockdown impact
		sfx_requested.emit("body_slam" if _is_back_throw else "hit_knockdown")
		# @rom 0x00C9D2..0x00CA1E: Axel hops backward off German Suplex impact!
		if _is_back_throw and char_slug == "axel":
			_throw_hop_active = true
			vel_y = 3.0


func _step_throw_state(cam_min_x: float, cam_max_x: float) -> void:
	is_vulnerable = false
	step_animation()
	state_timer -= 1
	if not _throw_released:
		_apply_throw_frame_attachment(cam_min_x, cam_max_x)
	elif _throw_hop_active:
		pos_x = clampf(pos_x - float(facing) * 1.5, cam_min_x, cam_max_x)
		pos_y += vel_y
		vel_y -= GRAVITY_PX
		if pos_y <= 0.0:
			pos_y = 0.0
			vel_y = 0.0
			_throw_hop_active = false

	if (anim_finished or state_timer <= 0) and not _throw_hop_active:
		if not _throw_released:
			_release_thrown_enemy()
		pos_y = 0.0
		vel_y = 0.0
		is_vulnerable = true
		grab_cooldown = 16
		state = State.IDLE
		play_anim(ANIM_IDLE, true, true)


## Returns active hitbox dict for the current animation frame, or {} if none active.
func get_active_hitbox() -> Dictionary:
	if current_move_data.is_empty():
		return {}
	var hbs: Array = current_move_data.get("hitboxes", [])
	var chosen: Dictionary = {}
	for h in hbs:
		var fi := int(h.get("frame_index", -1))
		if fi == anim_frame_idx:
			if hbs.size() > 1 and fi != _last_hitbox_frame_idx:
				hit_targets_this_swing.clear()
				_last_hitbox_frame_idx = fi
			chosen = h
			break
	if chosen.is_empty():
		if state == State.JUMP_AIR and air_attack_used and not hbs.is_empty():
			chosen = hbs[0]
		elif not hbs.is_empty() and state in [State.ATTACK, State.BLITZ, State.DEF_SPECIAL, State.OFF_SPECIAL, State.BACK_ATTACK]:
			if anim_frame_idx >= 1 and anim_frame_idx <= maxi(1, int(current_move_data.get("frame_count", 3)) - 1):
				chosen = hbs[0]
	if chosen.is_empty():
		return {}
	# Enforce authentic SoR2 4-hit combo rhythm: Hits 1-3 stun (no early knockdown on hit 3), Hit 4 ALWAYS knocks down!
	if current_move_key == "combo_4_finisher":
		var out := chosen.duplicate()
		out["knockdown"] = true
		return out
	if current_move_key == "combo_3_strike" and char_slug in ["axel", "blaze"]:
		var out := chosen.duplicate()
		out["knockdown"] = false
		return out
	return chosen


func register_hit_landed(target: Object) -> void:
	hit_targets_this_swing.append(target)
	if state == State.DEF_SPECIAL:
		def_special_connected = true


func take_hit(damage: int, knockdown: bool, attacker_x: float, is_coop_ff: bool = false) -> bool:
	if not is_vulnerable or invuln_frames > 0 or state in [State.KNOCKDOWN, State.LYING, State.KO]:
		return false
	if grabbed_enemy != null and is_instance_valid(grabbed_enemy):
		grabbed_enemy.release_grab()
		grabbed_enemy = null

	var res := CombatResolver.resolve_strike(damage, knockdown, pos_y > 0.0, is_coop_ff, attacker_x, pos_x)
	hp = maxi(0, hp - int(res["damage"]))
	hitstop_frames = int(res["hitstop_frames"])
	flash_frames = 6
	current_move_key = ""
	current_move_data = {}

	# ROM $72 weapon drop-on-hit: taking damage knocks held weapon onto the street (despawns after 3 drops)
	if held_weapon_slug != "":
		var dropped := held_weapon_slug
		held_weapon_slug = ""
		held_weapon_drops_left -= 1
		if held_weapon_drops_left > 0:
			weapon_dropped.emit(dropped, held_weapon_drops_left, pos_x - float(facing) * 14.0, pos_z)

	if hp <= 0 or bool(res["knockdown"]):
		state = State.KNOCKDOWN
		knocked_down_bounced = false
		vel_y = float(res["launch_vy"])
		vel_x = (3.0 if hp <= 0 else 2.0) * float(res["push_dir"])
		play_anim(ANIM_KNOCKDOWN, false, true)
		if hp <= 0:
			# @rom 0x00BC78: per-hero Z80 PCM KO scream (Max=0x0223, Axel=0x0234, Blaze=0x0217, Skate=0x0218)
			voice_requested.emit("voice_ko_" + char_slug)
		sfx_requested.emit("hit_knockdown")
	else:
		state = State.HITSTUN
		state_timer = int(res["hitstun_frames"])
		play_anim(ANIM_HITSTUN, false, true)
		sfx_requested.emit("hit_light")
	return true
