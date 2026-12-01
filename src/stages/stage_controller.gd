class_name StageController
extends Node2D
## Runs any Streets of Rage 2 Round (1..8) & Playable Sub-Area at deterministic 60 Hz:
##   - @rom 0x00910C / 0x009384: Verbatim 2D chunk-grid VDP layers & CRAM backdrop
##   - @rom 0x00385C / 0x003996: Per-section camera scroll bounds & 2:1 diagonal alley scroll
##   - @rom 0x00D6CC / 0x00D890: Per-section walkable Z-floor & diagonal alley wall collision
##   - @rom 0x00DED4 / 0x00DF6E / 0x00E0A4: Verbatim $FCD2/$FCD6 wave streams, $FCD0 spawn cooldown, BCD timer & exact enemy HP
##   - @rom 0x00E21A: Verbatim $FCCA destructible world props & pre-placed items

const MAX_ACTIVE_ENEMIES: int = 6

var session: GameSession
var input_config: InputConfig
var sound_driver: SoundDriver
var hud: ArcadeHUD

var stage_num: int = 1
var area_idx: int = 0
var area_meta: Dictionary = {}
var stage_width_px: float = 1536.0
var stage_height_px: float = 224.0
var z_min: float = 152.0
var z_max: float = 216.0
var parallax_ratio_x: float = 0.5

var camera_x: float = 0.0
var camera_y: float = 0.0
var camera_lock_active: bool = false
var next_wave_queue: Array[Dictionary] = []
var area_cleared: bool = false
var area_clear_delay: int = 0
var banner_timer: int = 90
var timer_sub_ticks: int = 0
var frame_counter: int = 0

# Verbatim M68k section & wave state ($FC44, $FCD0, $FC3C, $FCD2, $FCD6)
var _sections: Array = []
var _cur_sec_idx: int = 0
var _fcd2_stream: Array[Dictionary] = []
var _fcd6_stream: Array[Dictionary] = []
var _spawn_cooldown_fcd0: int = 0
var _bcd_timer_u16: int = 0x9900
var rom_prng: RomPrng = RomPrng.new()

var p1: PlayerFighter
var p2: PlayerFighter
var active_enemies: Array[EnemyFighter] = []
var active_pickups: Array[PickupItem] = []
var active_props: Array[WorldProp] = []
var active_projectiles: Array[Projectile] = []
var active_fx: Array[VisualFX] = []
var last_hit_enemy: EnemyFighter = null

# True 2P Duel Mode state (Best of 3 rounds, locked 1-screen arena)
var duel_p1_wins: int = 0
var duel_p2_wins: int = 0
var duel_round_reset_timer: int = 0
var duel_banner: String = ""

# Optional test input overrides (when >= 0, bypasses OS Input polling for deterministic testing)
var test_input_p1: int = -1
var test_input_p2: int = -1
var manual_step_only: bool = false

var vdp_renderer: StageVdpRenderer
var _plane_b_root: Node2D
var _plane_overlay: Sprite2D
var _entities_root: Node2D

signal area_completed(stage: int, area: int)
signal stage_completed(stage: int)
signal all_players_ko()


func _ready() -> void:
	_ensure_scene_nodes()
	if input_config == null:
		input_config = InputConfig.new()
	if session == null:
		session = GameSession.new()
		load_stage_area(session.current_stage, session.current_area)


func _ensure_scene_nodes() -> void:
	if vdp_renderer != null:
		return
	vdp_renderer = StageVdpRenderer.new()
	vdp_renderer.name = "VdpRenderer"
	add_child(vdp_renderer)
	vdp_renderer.ensure_layers()
	_plane_b_root = vdp_renderer.plane_b_root
	_plane_overlay = vdp_renderer.plane_overlay
	_entities_root = vdp_renderer.entities_root

	if sound_driver == null:
		sound_driver = SoundDriver.new()
		sound_driver.name = "SoundDriver"
		add_child(sound_driver)

	if hud == null:
		hud = ArcadeHUD.new()
		hud.name = "ArcadeHUD"
		add_child(hud)


func load_stage_area(stg: int, area: int) -> void:
	_ensure_scene_nodes()
	stage_num = clampi(stg, 1, 8)
	area_idx = maxi(0, area)
	session.current_stage = stage_num
	session.current_area = area_idx
	session.stage_timer_seconds = 99
	_bcd_timer_u16 = 0x9900
	timer_sub_ticks = 0
	banner_timer = 90
	area_cleared = false
	area_clear_delay = 0
	camera_x = 0.0
	camera_y = 0.0
	camera_lock_active = false
	last_hit_enemy = null
	_cur_sec_idx = 0
	_spawn_cooldown_fcd0 = 0
	rom_prng.reset(RomPrng.INITIAL_SEED_FCDA)

	for c in _entities_root.get_children():
		c.queue_free()
	active_enemies.clear()
	active_pickups.clear()
	active_props.clear()
	active_projectiles.clear()
	active_fx.clear()
	p1 = null
	p2 = null
	duel_round_reset_timer = 0
	duel_banner = ""

	area_meta = AssetRegistry.get_stage_area_meta(stage_num, area_idx)
	stage_width_px = maxf(320.0, float(area_meta.get("width_px", 1536)))
	stage_height_px = maxf(224.0, float(area_meta.get("height_px", 224)))
	var wz: Dictionary = area_meta.get("walkable_z", {"min": 152, "max": 216})
	z_min = float(wz.get("min", 152))
	z_max = float(wz.get("max", 216))
	parallax_ratio_x = float(area_meta.get("parallax_ratio_x", 0.5))
	_sections = area_meta.get("sections", [])

	vdp_renderer.load_area_textures(stage_num, area_idx, stage_width_px, area_meta)

	# Build verbatim $FCD2 (stream 0) and $FCD6 (stream 1) wave streams filtered by 0x00DF9A difficulty + 2P gate
	_fcd2_stream.clear()
	_fcd6_stream.clear()
	next_wave_queue.clear()
	var fc6a: int = session.difficulty_id * 2
	var two_p_bonus: int = 2 if session.num_players >= 2 else 0
	var raw_waves: Array = area_meta.get("waves", area_meta.get("enemies", []))
	for w in raw_waves:
		var rec: Dictionary = w.duplicate()
		var stier := int(rec.get("spawn_tier", 0))
		var d1_gate := stier * 2
		if d1_gate > 0 and two_p_bonus > 0:
			d1_gate = maxi(0, d1_gate - two_p_bonus)
		if d1_gate > fc6a:
			continue
		if int(rec.get("stream", 0)) == 0:
			_fcd2_stream.append(rec)
		else:
			_fcd6_stream.append(rec)
		if int(rec.get("trigger_type", 0)) != 3:
			next_wave_queue.append(rec)

	# Spawn Players (@rom 0x008496 walk-in from x=-40.0 until pos_x >= 72.0 -> 72.0 Max, 72.5 Axel/Blaze, 72.125 Skate)
	var init_z_p1 := 176.0 if session.is_duel_mode else clampf(216.0, z_min, z_max)
	var init_z_p2 := 176.0 if session.is_duel_mode else clampf(192.0, z_min, z_max)
	p1 = PlayerFighter.new()
	p1.name = "Player1"
	p1.pos_z = init_z_p1
	p1.facing = 1
	p1.is_duel_mode = session.is_duel_mode
	p1.init_character(1, session.p1_char)
	p1.pos_x = 90.0 if session.is_duel_mode else (-40.0 + ceilf(112.0 / maxf(0.25, p1.walk_vx)) * p1.walk_vx)
	p1.sync_transform_to_screen()
	p1.sfx_requested.connect(func(s: String) -> void: sound_driver.play_sfx(s))
	p1.voice_requested.connect(func(v: String) -> void: sound_driver.play_voice(v))
	p1.weapon_thrown.connect(_on_player_weapon_thrown)
	p1.weapon_dropped.connect(_on_player_weapon_dropped)
	p1.player_ko.connect(_on_player_ko)
	_entities_root.add_child(p1)

	if session.num_players == 2 or session.is_duel_mode:
		p2 = PlayerFighter.new()
		p2.name = "Player2"
		p2.pos_x = 230.0 if session.is_duel_mode else 56.5
		p2.pos_z = init_z_p2
		p2.facing = -1 if session.is_duel_mode else 1
		p2.is_duel_mode = session.is_duel_mode
		p2.init_character(2, session.p2_char)
		p2.sfx_requested.connect(func(s: String) -> void: sound_driver.play_sfx(s))
		p2.voice_requested.connect(func(v: String) -> void: sound_driver.play_voice(v))
		p2.weapon_thrown.connect(_on_player_weapon_thrown)
		p2.weapon_dropped.connect(_on_player_weapon_dropped)
		p2.player_ko.connect(_on_player_ko)
		_entities_root.add_child(p2)

	if session.is_duel_mode:
		_fcd2_stream.clear()
		_fcd6_stream.clear()
		next_wave_queue.clear()
		camera_lock_active = true
		p1.invuln_frames = 30
		p2.invuln_frames = 30
		sound_driver.play_bgm("duel_theme")
	else:
		# Spawn ALL destructible ROM stage props at their exact ROM (x, z) coordinates (@rom 0x00E21A)
		for prec in area_meta.get("props", []):
			if bool(prec.get("two_player_only", false)) and session.num_players < 2:
				continue
			var prop := WorldProp.new()
			prop.init_prop(
				String(prec.get("rom_oid", "0x4C")),
				float(prec.get("x", 220.0)),
				float(prec.get("z", 168.0)),
				int(prec.get("drop_id", 8)) & 0x7F,
				String(prec.get("sprite_intact", "")),
				String(prec.get("sprite_damaged", "")),
				int(prec.get("pivot_x", -1)),
				int(prec.get("pivot_y", -1)),
				bool(prec.get("solid_obstacle", false))
			)
			prop.prop_broken.connect(_on_prop_broken)
			_entities_root.add_child(prop)
			active_props.append(prop)

		# Spawn pre-placed ROM items (e.g. Stage 1 hidden 1UP at x=24, z=216 per $FCCA oid>=0x8C)
		for irec in area_meta.get("placed_items", []):
			_spawn_pickup(
				String(irec.get("slug", "extra_life")),
				bool(irec.get("is_weapon", false)),
				int(irec.get("value", 1)),
				float(irec.get("x", 24.0)),
				float(irec.get("z", 216.0)),
				3,
				0,
				bool(irec.get("hidden", false))
			)

		var area_bgm := String(area_meta.get("bgm_slug", ""))
		if area_bgm != "":
			sound_driver.play_bgm(area_bgm)
		else:
			sound_driver.play_stage_bgm(stage_num)

		# Step initial wave triggers once on area load so opening Wave 0 enemies appear immediately
		_process_wave_spawner()

	_update_camera_and_parallax()


func _spawn_pickup(
	slug: String,
	is_weapon: bool,
	val: int,
	x: float,
	z: float,
	drops_left: int = 3,
	delay_frames: int = 18,
	hidden_flag: bool = false
) -> void:
	var item := PickupItem.new()
	item.init_item(slug, is_weapon, val, x, z, drops_left, delay_frames, hidden_flag)
	_entities_root.add_child(item)
	active_pickups.append(item)


func spawn_projectile(kind: String, x: float, y: float, z: float, dir: int, speed: float, dmg: int, kd: bool, is_player_owned: bool, p_idx: int = 1) -> Projectile:
	var proj := Projectile.new()
	proj.init_projectile(kind, x, y, z, dir, speed, dmg, kd, is_player_owned, p_idx)
	_entities_root.add_child(proj)
	active_projectiles.append(proj)
	return proj


func _on_player_weapon_thrown(player: PlayerFighter, wslug: String, x: float, y: float, z: float, dir: int) -> void:
	var spd := 6.0 if wslug == "kunai" else (8.0 if wslug == "knife" else 5.0)
	var dmg := 22 if wslug == "kunai" else (20 if wslug == "knife" else 28)
	spawn_projectile(wslug, x, y, z, dir, spd, dmg, true, true, player.player_index)


func _on_player_weapon_dropped(wslug: String, drops_left: int, x: float, z: float) -> void:
	# @rom 0x004CA6: weapon clattering onto street emits 0x042F
	sound_driver.play_sfx("weapon_drop")
	var fbounds := _get_floor_z_bounds_at_x(x)
	_spawn_pickup(wslug, true, 16, clampf(x, camera_x + 16.0, camera_x + 304.0), clampf(z, fbounds.x, fbounds.y), drops_left)


func _on_prop_broken(prop: WorldProp, drop_info: Dictionary) -> void:
	sound_driver.play_sfx("barrel_break")
	_spawn_fx(prop.pos_x, 18.0, prop.pos_z, true)
	_spawn_pickup(
		String(drop_info.get("slug", "apple")),
		bool(drop_info.get("is_weapon", false)),
		int(drop_info.get("value", 32)),
		prop.pos_x,
		prop.pos_z
	)


func _spawn_fx(x: float, y: float, z: float, heavy: bool = false) -> void:
	var fx := VisualFX.new()
	fx.init_spark(x, y, z, heavy)
	_entities_root.add_child(fx)
	active_fx.append(fx)


func _physics_process(_delta: float) -> void:
	if manual_step_only:
		return
	step_simulation_frame()


func _get_current_sec_dict() -> Dictionary:
	if _sections.is_empty():
		return {
			"sec": 0,
			"max_cam_x": int(maxf(0.0, stage_width_px - 320.0)),
			"diag_x": 0,
			"max_cam_y": 0,
			"vert_mode": 0,
			"floor": {"z_min0": int(z_min), "z_min1": int(z_min), "x_left0": 0, "x_left1": 0, "x_right0": 0, "x_right1": 0, "flags": 0},
		}
	return _sections[clampi(_cur_sec_idx, 0, _sections.size() - 1)]


## Exact M68000 walkable floor Z-bounds at world X (@rom 0x00D804..0x00D860, table 0x00D890).
func _get_floor_z_bounds_at_x(world_x: float) -> Vector2:
	var sdict := _get_current_sec_dict()
	var flr: Dictionary = sdict.get("floor", {})
	var d1_top: float = float(flr.get("z_min0", int(z_min)))
	var d6_flags: int = int(flr.get("flags", 0))
	if (d6_flags & 1) != 0:
		if world_x >= float(flr.get("x_left0", 0)):
			d1_top = float(flr.get("z_min1", int(d1_top)))
	elif (d6_flags & 2) != 0:
		if world_x >= float(flr.get("x_right1", 0)):
			d1_top = float(flr.get("z_min1", int(d1_top)))
	var d2_bot: float = camera_y + 216.0
	return Vector2(minf(d1_top, d2_bot), d2_bot)


## Exact M68000 diagonal & vertical wall X-clamp at world Z (@rom 0x00D6CC..0x00D784, table 0x00D890).
func _clamp_x_to_section_walls(world_x: float, world_z: float, cam_min_x: float, cam_max_x: float) -> float:
	var sdict := _get_current_sec_dict()
	var flr: Dictionary = sdict.get("floor", {})
	var z0: float = float(flr.get("z_min0", int(z_min)))
	var d6_flags: int = int(flr.get("flags", 0))
	var x := world_x

	if (d6_flags & 1) != 0:
		var xl0 := float(flr.get("x_left0", 0))
		var xl1 := float(flr.get("x_left1", 0))
		if (d6_flags & 4) != 0:
			if x < xl0:
				x = xl0
		elif x >= xl0 and x < xl1:
			var diag_left := xl1 - 2.0 * (world_z - z0)
			if diag_left < cam_max_x and x < diag_left:
				x = diag_left
	if x < cam_min_x:
		x = cam_min_x

	if (d6_flags & 2) != 0:
		var xr0 := float(flr.get("x_right0", 0))
		var xr1 := float(flr.get("x_right1", 0))
		if x >= xr0 and x < xr1:
			var diag_right := xr0 + 2.0 * (world_z - z0)
			if diag_right < cam_max_x and x > diag_right:
				x = diag_right
	if x > cam_max_x:
		x = cam_max_x
	return x


func _step_bcd_timer() -> void:
	# @rom 0x0076C2..0x0076E4: $FC3C high byte is BCD seconds (0x99..0x00), low byte is BCD 0x00..0x59 sub-ticks
	if area_cleared or _bcd_timer_u16 == 0:
		return
	var hi: int = (_bcd_timer_u16 >> 8) & 0xFF
	var lo: int = _bcd_timer_u16 & 0xFF
	if lo == 0:
		if hi == 0:
			_bcd_timer_u16 = 0
			session.stage_timer_seconds = 0
			return
		lo = 0x59
		if (hi & 0x0F) == 0:
			hi = ((hi - 0x10) & 0xF0) | 0x09
		else:
			hi -= 1
	else:
		if (lo & 0x0F) == 0:
			lo = ((lo - 0x10) & 0xF0) | 0x09
		else:
			lo -= 1
	_bcd_timer_u16 = (hi << 8) | lo
	session.stage_timer_seconds = ((hi >> 4) * 10) + (hi & 0x0F)


func step_simulation_frame() -> void:
	frame_counter += 1
	if banner_timer > 0:
		banner_timer -= 1

	# @rom 0x00D6CC..0x00D6D8 exact screen X margins: cam_x + 16 .. cam_x + 304
	var cam_min_x := camera_x + 16.0
	var cam_max_x := camera_x + 304.0
	var players: Array = [p1] if p2 == null else [p1, p2]

	# 1. Stage-specific environmental push (@rom 0x0076EE Stage 7 conveyor, 0x003162 Stage 6 wind)
	_apply_stage_hazards(players, cam_min_x, cam_max_x)

	# 2. Step Players (@rom 0x00766A..0x00768E)
	if p1 != null:
		var m1 := test_input_p1 if test_input_p1 >= 0 else _poll_p1_keyboard()
		var zb1 := _get_floor_z_bounds_at_x(p1.pos_x)
		# Allow stepping downward into diagonal corridors when vert_mode == 1 and camera_y can scroll
		var sdict := _get_current_sec_dict()
		var max_cy := float(sdict.get("max_cam_y", 0))
		var z_bot_1 := maxf(zb1.y, max_cy + 216.0) if int(sdict.get("vert_mode", 0)) == 1 else zb1.y
		p1.step_player(m1, zb1.x, z_bot_1, cam_min_x, cam_max_x, active_enemies)
		p1.pos_x = _clamp_x_to_section_walls(p1.pos_x, p1.pos_z, cam_min_x, cam_max_x)
		p1.sync_transform_to_screen()
	if p2 != null:
		var m2 := test_input_p2 if test_input_p2 >= 0 else _poll_p2_keyboard()
		var zb2 := _get_floor_z_bounds_at_x(p2.pos_x)
		var sdict2 := _get_current_sec_dict()
		var max_cy2 := float(sdict2.get("max_cam_y", 0))
		var z_bot_2 := maxf(zb2.y, max_cy2 + 216.0) if int(sdict2.get("vert_mode", 0)) == 1 else zb2.y
		p2.step_player(m2, zb2.x, z_bot_2, cam_min_x, cam_max_x, active_enemies)
		p2.pos_x = _clamp_x_to_section_walls(p2.pos_x, p2.pos_z, cam_min_x, cam_max_x)
		p2.sync_transform_to_screen()

	# 3. Step & collect ground pickups/weapons (@rom 0x00497C)
	var kept_pickups: Array[PickupItem] = []
	for item in active_pickups:
		if not is_instance_valid(item):
			continue
		item.step_item()
		var collected := false
		for p in players:
			if p is PlayerFighter and p.hp > 0 and item.try_collect(p, session, true):
				# @rom 0x001BEE (0x0428 1UP), 0x004AA0 (0x0429 weapon/treasure), 0x004B02 (0x0427 food)
				if item.item_slug == "extra_life":
					sound_driver.play_sfx("extra_life_1up")
				elif item.is_weapon or item.item_slug in ["money_bag", "gold_bar"]:
					sound_driver.play_sfx("pickup_item")
				else:
					sound_driver.play_sfx("pickup_food")
				collected = true
				break
		if not collected:
			kept_pickups.append(item)
	active_pickups = kept_pickups

	# 4. Step Enemies (@rom 0x007692 -> 0x00DD8A)
	var alive_enemies: Array[EnemyFighter] = []
	for en in active_enemies:
		if is_instance_valid(en):
			var ezb := _get_floor_z_bounds_at_x(en.pos_x)
			en.step_enemy(players, ezb.x, ezb.y, cam_min_x, cam_max_x, active_enemies, rom_prng)
			if is_instance_valid(en):
				alive_enemies.append(en)
	active_enemies = alive_enemies

	# 5. Verbatim $FCD2 / $FCD6 Wave Spawner & Section Clear Check (@rom 0x00DED4..0x00E216)
	_process_wave_spawner()

	# 6. Step Destructible Props (@rom 0x010AF0..0x010D5E: intact idle + 40f blinking debris arc)
	var kept_props: Array[WorldProp] = []
	for prop in active_props:
		if is_instance_valid(prop) and not prop.is_queued_for_deletion():
			prop.step_prop()
			if is_instance_valid(prop) and not prop.is_queued_for_deletion():
				kept_props.append(prop)
	active_props = kept_props

	# 7. Step Projectiles
	var kept_proj: Array[Projectile] = []
	for pr in active_projectiles:
		if not is_instance_valid(pr):
			continue
		if not pr.step_projectile(cam_min_x, cam_max_x):
			continue
		var hit_something := false
		if pr.from_player:
			for en in active_enemies:
				if en.hp > 0 and absf(pr.pos_z - en.pos_z) <= 12.0 and absf(pr.pos_x - en.pos_x) <= (en.hurt_half_w + 8.0) and pr.pos_y <= en.hurt_height_y + 12.0:
					if en.take_hit(pr.damage, pr.knockdown, pr.pos_x):
						last_hit_enemy = en
						session.add_score(pr.owner_player_idx, 100)
						_spawn_fx(pr.pos_x, pr.pos_y, pr.pos_z, true)
						hit_something = true
						break
		else:
			for p in players:
				if p is PlayerFighter and p.hp > 0 and absf(pr.pos_z - p.pos_z) <= 12.0 and absf(pr.pos_x - p.pos_x) <= (p.hurt_half_w + 6.0) and pr.pos_y <= p.hurt_height_y + 12.0:
					if p.take_hit(pr.damage, pr.knockdown, pr.pos_x, false):
						_spawn_fx(pr.pos_x, pr.pos_y, pr.pos_z, pr.knockdown)
						hit_something = true
						break
		if hit_something:
			pr.queue_free()
		else:
			kept_proj.append(pr)
	active_projectiles = kept_proj

	# 8. Resolve Combat Collisions (@rom 0x004B92..0x0052B2)
	_resolve_all_combat(players)

	# 9. Step Visual FX
	var kept_fx: Array[VisualFX] = []
	for fx in active_fx:
		if is_instance_valid(fx):
			fx.step_fx()
			if is_instance_valid(fx):
				kept_fx.append(fx)
	active_fx = kept_fx

	# 10. Update Camera & Scroll Locks (@rom 0x0076A0 -> 0x00385C)
	_update_camera_and_parallax()

	# 11. Check Section / Area / Stage Completion (@rom 0x00DEF8..0x00DF68, 0x0081DA)
	_check_area_completion()

	# 12. Step BCD Stage Timer (@rom 0x0076C2..0x0076E4)
	_step_bcd_timer()

	var banner := ""
	if duel_banner != "":
		banner = duel_banner
	elif banner_timer > 0:
		banner = "DUEL!  P1 %d - %d P2" % [duel_p1_wins, duel_p2_wins] if session.is_duel_mode else ("ROUND %d" % stage_num)
	elif area_cleared:
		var manifest := AssetRegistry.get_stages_manifest()
		var stg_entry: Dictionary = manifest.get("stages", [])[stage_num - 1]
		if area_idx + 1 >= int(stg_entry.get("area_count", 1)):
			banner = "STAGE %d CLEAR!" % stage_num

	var show_go := (not camera_lock_active) and active_enemies.is_empty() and (camera_x < stage_width_px - 324.0)
	hud.update_hud(session, p1, p2, last_hit_enemy, show_go, banner)


func _process_wave_spawner() -> void:
	# Support tests clearing `next_wave_queue` directly to suppress spawns
	if next_wave_queue.is_empty():
		_fcd2_stream.clear()
		_fcd6_stream.clear()
		return

	var cur_sec := int(_get_current_sec_dict().get("sec", 0))
	_step_single_wave_stream(_fcd2_stream, cur_sec)
	_step_single_wave_stream(_fcd6_stream, cur_sec)


## Exact M68000 single-stream ($FCD2 or $FCD6) wave evaluator (@rom 0x00DF6E..0x00E216).
func _step_single_wave_stream(stream_arr: Array[Dictionary], cur_sec: int) -> void:
	while not stream_arr.is_empty():
		if _spawn_cooldown_fcd0 > 0:
			_spawn_cooldown_fcd0 -= 1
			return
		var rec: Dictionary = stream_arr[0]
		var rec_sec: int = int(rec.get("section", 0))
		if rec_sec < cur_sec:
			stream_arr.pop_front()
			next_wave_queue.erase(rec)
			continue
		if rec_sec > cur_sec:
			return

		var trig_type: int = int(rec.get("trigger_type", 0))
		if trig_type == 3:
			# @rom 0x00DFE2: wait command ($FCD0 = delay * 2)
			_spawn_cooldown_fcd0 = int(rec.get("delay_frames", 15)) * 2
			stream_arr.pop_front()
			continue

		var trig_word: int = int(rec.get("trigger_word", 0))
		var triggered := false
		match trig_type:
			0: # Immediate / placed spawn (@rom 0x00DFEE)
				triggered = true
			1: # Player world_x > trigger_word (@rom 0x00DFFE)
				if p1 != null and p1.hp > 0 and p1.pos_x > float(trig_word):
					triggered = true
				elif p2 != null and p2.hp > 0 and p2.pos_x > float(trig_word):
					triggered = true
			2: # BCD timer OR active enemy count (@rom 0x00E024)
				if trig_word < 7:
					triggered = (active_enemies.size() <= trig_word)
				else:
					var bcd_thresh: int = trig_word & 0xFF00
					var cnt_thresh: int = trig_word & 0x00FF
					triggered = (_bcd_timer_u16 <= bcd_thresh) or (active_enemies.size() <= cnt_thresh)

		if not triggered or active_enemies.size() >= MAX_ACTIVE_ENEMIES:
			return

		stream_arr.pop_front()
		next_wave_queue.erase(rec)
		_spawn_enemy_from_record(rec)
		_spawn_cooldown_fcd0 = 50 # @rom 0x00E20C: move.w #$32, $fcd0.w


func _spawn_enemy_from_record(rec: Dictionary) -> void:
	var diff_name := String(session.get_difficulty_dict().get("name", "NORMAL"))
	var en := EnemyFighter.new()
	var eid_hex := String(rec.get("rom_eid", "0x08"))
	var ename := String(rec.get("name", ""))
	var pal_line := int(rec.get("pal_line", 0))
	var tier := int(rec.get("tier", 0))
	var spawn_mode := int(rec.get("spawn_mode", 0))
	en.slot_index = _find_free_enemy_slot()
	en.init_enemy(eid_hex, ename, diff_name, pal_line, tier, spawn_mode, session.difficulty_id, session.num_players >= 2)
	if rec.has("hp_byte"):
		en.apply_rom_wave_hp(int(rec.get("hp_byte", 2)), session.difficulty_id)
	var hb_arr: Array = rec.get("hurtbox", [])
	if hb_arr.size() >= 3 and int(hb_arr[0]) > 0:
		en.hurt_half_w = float(hb_arr[0])
		en.hurt_height_y = float(hb_arr[1])
		en.hurt_z_tol = float(hb_arr[2])
	if rec.has("ko_score"):
		en.ko_score = int(rec.get("ko_score", en.ko_score))

	# @rom 0x00E05C..0x00E072 & 0x00E5CA: world vs camera-relative spawn coordinates
	var raw_sx := float(rec.get("spawn_x", 360))
	var raw_sz := float(rec.get("spawn_z", 0))
	var is_cam_rel := bool(rec.get("is_camera_relative", false))
	var from_left := false
	if is_cam_rel:
		en.pos_x = camera_x + raw_sx
		from_left = (raw_sx < 0.0)
		if raw_sz == 0.0:
			en.pos_z = p1.pos_z if (p1 != null and p1.hp > 0) else (camera_y + 192.0)
		else:
			en.pos_z = raw_sz + (camera_y if raw_sz <= 224.0 else 0.0)
	else:
		en.pos_x = raw_sx
		en.pos_z = raw_sz if raw_sz > 0.0 else (camera_y + 192.0)
		from_left = (p1 != null and en.pos_x < p1.pos_x)

	var ezb := _get_floor_z_bounds_at_x(en.pos_x)
	en.pos_z = clampf(en.pos_z, ezb.x, ezb.y)
	en.facing = 1 if from_left else -1
	en.sync_transform_to_screen()
	en.enemy_defeated.connect(_on_enemy_defeated)
	en.sfx_requested.connect(func(s: String) -> void: sound_driver.play_sfx(s))
	en.weapon_dropped.connect(_on_player_weapon_dropped)
	en.projectile_fired.connect(func(kind: String, x: float, y: float, z: float, dir: int, spd: float, dmg: int, kd: bool) -> void:
		spawn_projectile(kind, x, y, z, dir, spd, dmg, kd, false, 0)
	)
	_entities_root.add_child(en)
	active_enemies.append(en)
	if en.is_boss:
		sound_driver.play_bgm("revenge_of_mr_x" if en.enemy_slug == "mr_x" else "never_return_alive")


func _find_free_enemy_slot() -> int:
	var used := {}
	for e in active_enemies:
		if is_instance_valid(e):
			used[e.slot_index] = true
	for s in range(MAX_ACTIVE_ENEMIES):
		if not used.has(s):
			return s
	return active_enemies.size() % MAX_ACTIVE_ENEMIES


func _resolve_all_combat(players: Array) -> void:
	for p in players:
		if not (p is PlayerFighter) or p.hp <= 0:
			continue
		var hb: Dictionary = p.get_active_hitbox()
		if hb.is_empty():
			continue
		for en in active_enemies:
			if en.hp <= 0 or en in p.hit_targets_this_swing:
				continue
			if CombatResolver.check_hit_overlap(
				p.pos_x, p.pos_y, p.pos_z, p.facing,
				float(hb.get("reach_x", 44.0)), float(hb.get("offset_y", 52.0)),
				en.pos_x, en.pos_y, en.pos_z, en.hurt_half_w, en.hurt_height_y, false
			):
				var dmg := int(hb.get("damage", 8))
				var kd := bool(hb.get("knockdown", false))
				if en.take_hit(dmg, kd, p.pos_x):
					p.register_hit_landed(en)
					p.hitstop_frames = CombatResolver.compute_hitstop_frames(dmg)
					session.add_score(p.player_index, 10)
					last_hit_enemy = en
					sound_driver.play_sfx("heavy_knockdown" if kd else "punch_hit")
					_spawn_fx((p.pos_x + en.pos_x) * 0.5, en.pos_y + 44.0, en.pos_z, kd)
					if p.held_weapon_slug != "" and p.current_move_key.begins_with("weapon_"):
						pass

		for prop in active_props:
			if not is_instance_valid(prop) or prop.broken or prop in p.hit_targets_this_swing:
				continue
			if absf(p.pos_z - prop.pos_z) <= 16.0 and CombatResolver.check_hit_overlap(
				p.pos_x, p.pos_y, p.pos_z, p.facing,
				float(hb.get("reach_x", 44.0)), float(hb.get("offset_y", 52.0)),
				prop.pos_x, 0.0, prop.pos_z, 18.0, 56.0, false
			):
				if prop.take_hit(p.pos_x):
					p.register_hit_landed(prop)
					p.hitstop_frames = 4
					sound_driver.play_sfx("punch_hit")
					_spawn_fx(prop.pos_x, 28.0, prop.pos_z, false)

	for i in range(active_enemies.size()):
		var en: EnemyFighter = active_enemies[i]
		if not is_instance_valid(en):
			continue
		if en.state == EnemyFighter.State.THROWN:
			for j in range(active_enemies.size()):
				if i == j:
					continue
				var other: EnemyFighter = active_enemies[j]
				if is_instance_valid(other) and other.hp > 0 and other.state != EnemyFighter.State.THROWN:
					if absf(en.pos_z - other.pos_z) <= 12.0 and absf(en.pos_x - other.pos_x) <= 22.0:
						if other.take_hit(en.thrown_collateral_dmg, true, en.pos_x):
							# @rom 0x0051F6: thrown enemy bowling into bystander emits 0x0425
							sound_driver.play_sfx("thrown_body_hit")
							_spawn_fx(other.pos_x, 32.0, other.pos_z, true)

		var ehb: Dictionary = en.get_active_hitbox()
		if ehb.is_empty():
			continue
		for p in players:
			if not (p is PlayerFighter) or p.hp <= 0 or p in en.hit_players_this_swing:
				continue
			if CombatResolver.check_hit_overlap(
				en.pos_x, en.pos_y, en.pos_z, en.facing,
				float(ehb.get("reach_x", 40.0)), float(ehb.get("offset_y", 48.0)),
				p.pos_x, p.pos_y, p.pos_z, p.hurt_half_w, p.hurt_height_y, false
			):
				var edmg := int(ehb.get("damage", 10))
				var ekd := bool(ehb.get("knockdown", false))
				if p.take_hit(edmg, ekd, en.pos_x, false):
					en.hit_players_this_swing.append(p)
					en.hitstop_frames = CombatResolver.compute_hitstop_frames(edmg)
					_spawn_fx((en.pos_x + p.pos_x) * 0.5, p.pos_y + 44.0, p.pos_z, ekd)

	if p1 != null and p2 != null and p1.hp > 0 and p2.hp > 0:
		for pair in [[p1, p2], [p2, p1]]:
			var att: PlayerFighter = pair[0]
			var def: PlayerFighter = pair[1]
			var phb: Dictionary = att.get_active_hitbox()
			if phb.is_empty() or def in att.hit_targets_this_swing:
				continue
			if CombatResolver.check_hit_overlap(
				att.pos_x, att.pos_y, att.pos_z, att.facing,
				float(phb.get("reach_x", 40.0)), float(phb.get("offset_y", 52.0)),
				def.pos_x, def.pos_y, def.pos_z, def.hurt_half_w, def.hurt_height_y, true
			):
				var pdmg := int(phb.get("damage", 8))
				var pkd := bool(phb.get("knockdown", false))
				var is_ff := not session.is_duel_mode
				if def.take_hit(pdmg, pkd, att.pos_x, is_ff):
					att.register_hit_landed(def)
					att.hitstop_frames = CombatResolver.compute_hitstop_frames(pdmg)
					_spawn_fx((att.pos_x + def.pos_x) * 0.5, def.pos_y + 44.0, def.pos_z, pkd)


## Exact M68000 camera X/Y tracking (@rom 0x00385C..0x003994, table 0x003996).
func _update_camera_and_parallax() -> void:
	if p1 == null:
		return
	var sdict := _get_current_sec_dict()
	var sec_max_cam_x := float(sdict.get("max_cam_x", 0))
	var sec_diag_x := float(sdict.get("diag_x", 0))
	var sec_max_cam_y := float(sdict.get("max_cam_y", 0))
	var sec_vert_mode := int(sdict.get("vert_mode", 0))

	if not session.is_duel_mode:
		# Horizontal scroll: +1 px/frame ($FC22 -= 1) when all alive players have int(pos_x) - cam_x >= 128 (@rom 0x003932..0x003962)
		var can_scroll_x := (camera_x < sec_max_cam_x)
		if can_scroll_x:
			if p1 != null and p1.hp > 0 and (int(p1.pos_x) - int(camera_x)) < 128:
				can_scroll_x = false
			if p2 != null and p2.hp > 0 and (int(p2.pos_x) - int(camera_x)) < 128:
				can_scroll_x = false
		if can_scroll_x:
			camera_x = minf(sec_max_cam_x, camera_x + 1.0)

		# Diagonal / vertical scroll: +1 px/frame ($FC26 += 1) when vert_mode == 1, cam_x >= diag_x + 2*cam_y, and int(pos_z) - cam_y >= 128 (@rom 0x003886..0x0038E4)
		if sec_vert_mode == 1 and camera_y < sec_max_cam_y and camera_x >= (sec_diag_x + 2.0 * camera_y):
			var can_scroll_y := true
			if p1 != null and p1.hp > 0 and (int(p1.pos_z) - int(camera_y)) < 128:
				can_scroll_y = false
			if p2 != null and p2.hp > 0 and (int(p2.pos_z) - int(camera_y)) < 128:
				can_scroll_y = false
			if can_scroll_y:
				camera_y = minf(sec_max_cam_y, camera_y + 1.0)

		camera_lock_active = (camera_x >= sec_max_cam_x) and (not active_enemies.is_empty() or _has_waves_for_sec(int(sdict.get("sec", 0))))

	var sec_pb_ratio := float(sdict.get("plane_b_ratio_x", parallax_ratio_x))
	var sec_spr_above := bool(sdict.get("sprites_above_planes", area_meta.get("sprites_above_planes", true)))
	vdp_renderer.apply_scroll(stage_num, area_idx, camera_x, camera_y, sec_pb_ratio, frame_counter, sec_spr_above)


## Evaluate expected diagonal camera_y at world/camera X from 0x003996 section descriptors.
func _eval_camera_path_y(cx: float) -> float:
	var cy := 0.0
	for s in _sections:
		if int(s.get("vert_mode", 0)) == 1:
			var dx := float(s.get("diag_x", 0))
			var my := float(s.get("max_cam_y", 0))
			cy = maxf(cy, clampf((cx - dx) * 0.5, 0.0, my))
	return cy


func _has_waves_for_sec(sec_id: int) -> bool:
	if not _fcd2_stream.is_empty() and int(_fcd2_stream[0].get("section", -1)) == sec_id:
		return true
	if not _fcd6_stream.is_empty() and int(_fcd6_stream[0].get("section", -1)) == sec_id:
		return true
	return false


func _apply_stage_hazards(players: Array, cam_min_x: float, cam_max_x: float) -> void:
	if session.is_duel_mode:
		return
	var env_push_x := 0.0
	if stage_num == 7 and area_idx == 0:
		# @rom 0x0076EE..0x0077D4 ($FC42 == 0x0C, $FC44 <= 0x04) Munitions Factory conveyor belts
		env_push_x = RomProvenance.STAGE7_CONVEYOR_PUSH_X
	elif stage_num == 6 and area_idx == 0:
		# @rom 0x003162 ($FC42 == 0x0A, $FC44 == 0x00) Round 6 Island Beach periodic sea-wind drift
		if (frame_counter % RomProvenance.STAGE6_WIND_CYCLE_FRAMES) < RomProvenance.STAGE6_WIND_ACTIVE_FRAMES:
			env_push_x = RomProvenance.STAGE6_WIND_PUSH_X
	if env_push_x == 0.0:
		return
	for p in players:
		if p is PlayerFighter and p.hp > 0 and p.pos_y <= 0.0:
			p.pos_x = clampf(p.pos_x + env_push_x, cam_min_x, cam_max_x)
			p.sync_transform_to_screen()
	for en in active_enemies:
		if is_instance_valid(en) and en.hp > 0 and en.pos_y <= 0.0:
			en.pos_x = clampf(en.pos_x + env_push_x, cam_min_x - 24.0, cam_max_x + 24.0)
			en.sync_transform_to_screen()


## Exact M68000 section & area completion check (@rom 0x00DEF8..0x00DF68, 0x0081DA..0x008230).
func _check_area_completion() -> void:
	if session.is_duel_mode:
		if duel_round_reset_timer > 0:
			duel_round_reset_timer -= 1
			if duel_round_reset_timer == 0:
				if duel_p1_wins >= 2 or duel_p2_wins >= 2:
					stage_completed.emit(stage_num)
				else:
					load_stage_area(stage_num, area_idx)
		return

	if area_cleared:
		area_clear_delay -= 1
		if area_clear_delay <= 0:
			var manifest := AssetRegistry.get_stages_manifest()
			var stg_entry: Dictionary = manifest.get("stages", [])[stage_num - 1]
			var area_count := int(stg_entry.get("area_count", 1))
			if area_idx + 1 < area_count:
				area_completed.emit(stage_num, area_idx)
				load_stage_area(stage_num, area_idx + 1)
			else:
				stage_completed.emit(stage_num)
		return

	var sdict := _get_current_sec_dict()
	var sec_id := int(sdict.get("sec", 0))
	var sec_max_x := float(sdict.get("max_cam_x", 0))
	var sec_max_y := float(sdict.get("max_cam_y", 0))
	var sec_vert := int(sdict.get("vert_mode", 0))

	if not active_enemies.is_empty() or _has_waves_for_sec(sec_id):
		return
	if camera_x < sec_max_x:
		return
	if sec_vert == 1 and camera_y < sec_max_y:
		return

	# Seamless in-area section advance (@rom 0x0081FC..0x00821E -> 0x00839C / 0x00839E)
	if _cur_sec_idx + 1 < _sections.size():
		var heal_amt := int(sdict.get("heal_on_clear", 0))
		if heal_amt > 0:
			if p1 != null and p1.hp > 0:
				p1.hp = mini(p1.max_hp, p1.hp + heal_amt)
			if p2 != null and p2.hp > 0:
				p2.hp = mini(p2.max_hp, p2.hp + heal_amt)
		_cur_sec_idx += 1
		_bcd_timer_u16 = 0x9900
		session.stage_timer_seconds = 99
		var next_bgm := String(_get_current_sec_dict().get("bgm_slug", ""))
		if next_bgm != "":
			sound_driver.play_bgm(next_bgm)
		sound_driver.play_sfx("go_arrow_beep")
		_process_wave_spawner()
		return

	var manifest := AssetRegistry.get_stages_manifest()
	var stg_entry: Dictionary = manifest.get("stages", [])[stage_num - 1]
	var area_count := int(stg_entry.get("area_count", 1))
	area_cleared = true
	if area_idx + 1 < area_count:
		area_clear_delay = 24
	else:
		area_clear_delay = 90
		sound_driver.play_bgm("stage_clear", true)


func _on_enemy_defeated(enemy: EnemyFighter) -> void:
	session.add_score(1, enemy.ko_score)
	if last_hit_enemy == enemy:
		last_hit_enemy = null


func _on_player_ko(player: PlayerFighter) -> void:
	if session.is_duel_mode:
		if player.player_index == 1:
			duel_p2_wins += 1
			duel_banner = "P2 WINS ROUND! (%d-%d)" % [duel_p1_wins, duel_p2_wins]
		else:
			duel_p1_wins += 1
			duel_banner = "P1 WINS ROUND! (%d-%d)" % [duel_p1_wins, duel_p2_wins]
		duel_round_reset_timer = 90
		sound_driver.play_bgm("stage_clear", true)
		return

	if player.player_index == 1:
		session.p1_lives -= 1
		if session.p1_lives >= 0:
			player.hp = player.max_hp
			player.display_hp = float(player.hp)
			player.state = PlayerFighter.State.IDLE
			player.invuln_frames = 120
			player.play_anim(0x00, true, true)
			return
	else:
		session.p2_lives -= 1
		if session.p2_lives >= 0:
			player.hp = player.max_hp
			player.display_hp = float(player.hp)
			player.state = PlayerFighter.State.IDLE
			player.invuln_frames = 120
			player.play_anim(0x00, true, true)
			return

	var p1_dead := (p1 == null or p1.state == PlayerFighter.State.KO)
	var p2_dead := (p2 == null or p2.state == PlayerFighter.State.KO)
	if p1_dead and p2_dead:
		all_players_ko.emit()


func _poll_p1_keyboard() -> int:
	if input_config == null:
		input_config = InputConfig.new()
	return input_config.poll_player_mask(1)


func _poll_p2_keyboard() -> int:
	if input_config == null:
		input_config = InputConfig.new()
	return input_config.poll_player_mask(2)


func get_runtime_digest() -> Dictionary:
	return {
		"stage": stage_num,
		"area": area_idx,
		"section": int(_get_current_sec_dict().get("sec", 0)),
		"camera_x": roundf(camera_x),
		"camera_y": roundf(camera_y),
		"camera_locked": camera_lock_active,
		"p1": {"char": p1.char_slug, "x": roundf(p1.pos_x), "y": roundf(p1.pos_y), "z": roundf(p1.pos_z), "hp": p1.hp, "state": p1.state} if p1 != null else {},
		"active_enemies": active_enemies.size(),
		"remaining_wave_spawns": next_wave_queue.size(),
		"score": session.p1_score,
	}
