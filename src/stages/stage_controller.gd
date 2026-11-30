class_name StageController
extends Node2D
## Runs any Streets of Rage 2 Round (1..8) & Area (0..N) at deterministic 60 Hz:
##   - Renders VDP Backdrop, Parallax Plane B, Plane A Low (P=0), Entities (Z-sorted), Plane A High (P=1)
##   - Enforces walkable Z-bounds, camera scroll locks, and max-6 simultaneous ROM enemy wave spawning
##   - Runs 1:1 CombatResolver hit/hurt/grab/throw collision between Players, Enemies, and Pickups
##   - Supports both live keyboard/gamepad input and deterministic injected test masks

const MAX_ACTIVE_ENEMIES: int = 6

var session: GameSession
var input_config: InputConfig
var sound_driver: SoundDriver
var hud: ArcadeHUD

var stage_num: int = 1
var area_idx: int = 0
var area_meta: Dictionary = {}
var stage_width_px: float = 1536.0
var z_min: float = 136.0
var z_max: float = 212.0
var parallax_ratio_x: float = 0.5

var camera_x: float = 0.0
var camera_y: float = 0.0
var camera_path: Array = []
var camera_lock_active: bool = false
var pending_locks_x: Array[float] = []
var next_wave_queue: Array[Dictionary] = []
var area_cleared: bool = false
var area_clear_delay: int = 0
var banner_timer: int = 90
var timer_sub_ticks: int = 0
var frame_counter: int = 0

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

var _world_root: Node2D
var _backdrop: ColorRect
var _plane_b_root: Node2D
var _plane_b_high_root: Node2D
var _plane_a_low: Sprite2D
var _entities_root: Node2D
var _plane_overlay: Sprite2D
var _plane_a_high: Sprite2D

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
	if _world_root != null:
		return
	_backdrop = ColorRect.new()
	_backdrop.name = "Backdrop"
	_backdrop.position = Vector2.ZERO
	_backdrop.size = Vector2(320, 224)
	_backdrop.z_index = -300
	add_child(_backdrop)

	_plane_b_root = Node2D.new()
	_plane_b_root.name = "PlaneB"
	_plane_b_root.z_index = -200
	add_child(_plane_b_root)

	_plane_b_high_root = Node2D.new()
	_plane_b_high_root.name = "PlaneBHigh"
	_plane_b_high_root.z_index = 1800
	add_child(_plane_b_high_root)

	_world_root = Node2D.new()
	_world_root.name = "WorldRoot"
	add_child(_world_root)

	_plane_a_low = Sprite2D.new()
	_plane_a_low.name = "PlaneALow"
	_plane_a_low.centered = false
	_plane_a_low.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_plane_a_low.z_index = -100
	_world_root.add_child(_plane_a_low)

	_entities_root = Node2D.new()
	_entities_root.name = "Entities"
	_world_root.add_child(_entities_root)

	_plane_overlay = Sprite2D.new()
	_plane_overlay.name = "PlaneOverlay"
	_plane_overlay.centered = false
	_plane_overlay.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_plane_overlay.z_index = 1850
	_plane_overlay.modulate = Color(1.0, 1.0, 1.0, 0.72)
	_world_root.add_child(_plane_overlay)

	_plane_a_high = Sprite2D.new()
	_plane_a_high.name = "PlaneAHigh"
	_plane_a_high.centered = false
	_plane_a_high.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# True Mega Drive VDP rule: P=1 Sprites (z=0..1500) draw IN FRONT of P=1 Plane A (z=-50), fixing Stage 2 Bridge!
	_plane_a_high.z_index = -50
	_world_root.add_child(_plane_a_high)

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
	timer_sub_ticks = 0
	banner_timer = 90
	area_cleared = false
	area_clear_delay = 0
	camera_x = 0.0
	camera_y = 0.0
	camera_path = []
	camera_lock_active = false
	last_hit_enemy = null

	# Clear existing entities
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
	var wz: Dictionary = area_meta.get("walkable_z", {"min": 136, "max": 212})
	z_min = float(wz.get("min", 136))
	z_max = float(wz.get("max", 212))
	parallax_ratio_x = float(area_meta.get("parallax_ratio_x", 0.5))

	var bd: Array = area_meta.get("backdrop_rgba", [0, 0, 16, 255])
	_backdrop.color = Color8(int(bd[0]), int(bd[1]), int(bd[2]), 255)

	# Load Plane B Low (P=0 behind Plane A) and Plane B High (P=1 foreground parallax like Stage 1 fence/lamps!)
	for c in _plane_b_root.get_children():
		c.queue_free()
	for c in _plane_b_high_root.get_children():
		c.queue_free()
	var files: Dictionary = area_meta.get("files", {})
	var pb_tex := AssetRegistry.load_texture("res://" + String(files.get("plane_b", "")))
	if pb_tex != null:
		var tiles_needed := int(ceil((stage_width_px + 512.0) / maxf(1.0, float(pb_tex.get_width()))))
		for i in range(maxi(2, mini(8, tiles_needed))):
			var sp := Sprite2D.new()
			sp.centered = false
			sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			sp.texture = pb_tex
			sp.position = Vector2(float(i * pb_tex.get_width()), 0.0)
			_plane_b_root.add_child(sp)
	var pbh_path := String(files.get("plane_b_high", ""))
	if pbh_path != "":
		var pbh_tex := AssetRegistry.load_texture("res://" + pbh_path)
		if pbh_tex != null:
			# Stage 1 Area 0 foreground chain-link fence ONLY spans the flat upper street (0..768px)!
			var max_tiles := 1 if (stage_num == 1 and area_idx == 0) else maxi(2, mini(8, int(ceil((stage_width_px + 512.0) / maxf(1.0, float(pbh_tex.get_width()))))))
			for i in range(max_tiles):
				var sp := Sprite2D.new()
				sp.centered = false
				sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
				sp.texture = pbh_tex
				sp.position = Vector2(float(i * pbh_tex.get_width()), 0.0)
				_plane_b_high_root.add_child(sp)

	_plane_a_low.texture = AssetRegistry.load_texture("res://" + String(files.get("plane_a_low", "")))
	_plane_a_high.texture = AssetRegistry.load_texture("res://" + String(files.get("plane_a_high", "")))
	var ov_path := String(files.get("plane_overlay", ""))
	_plane_overlay.texture = AssetRegistry.load_texture("res://" + ov_path) if ov_path != "" else null
	camera_path = area_meta.get("camera_path", [])

	# Prepare wave spawn queue & camera scroll locks (using ROM effective_trigger_x order)
	next_wave_queue.clear()
	var raw_enemies: Array = area_meta.get("enemies", [])
	for idx in range(raw_enemies.size()):
		var e_rec: Dictionary = raw_enemies[idx].duplicate()
		var eff_tx := float(e_rec.get("effective_trigger_x", e_rec.get("trigger_x", 0)))
		if eff_tx > stage_width_px - 320.0:
			eff_tx = float(idx) / maxf(1.0, float(raw_enemies.size())) * maxf(0.0, stage_width_px - 340.0)
		e_rec["_norm_trigger_x"] = eff_tx
		next_wave_queue.append(e_rec)
	next_wave_queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["_norm_trigger_x"]) < float(b["_norm_trigger_x"]))

	pending_locks_x.clear()
	var lock_step := 320.0
	var lx := 240.0
	while lx < stage_width_px - 340.0:
		pending_locks_x.append(lx)
		lx += lock_step
	pending_locks_x.append(maxf(0.0, stage_width_px - 320.0))

	# Spawn Players (1P / 2P Co-op / True 2P Duel Arena)
	p1 = PlayerFighter.new()
	p1.name = "Player1"
	p1.pos_x = 90.0 if session.is_duel_mode else 72.0
	p1.pos_z = 176.0 if session.is_duel_mode else 172.0
	p1.facing = 1
	p1.is_duel_mode = session.is_duel_mode
	p1.init_character(1, session.p1_char)
	p1.sfx_requested.connect(func(s: String) -> void: sound_driver.play_sfx(s))
	p1.voice_requested.connect(func(v: String) -> void: sound_driver.play_voice(v))
	p1.weapon_thrown.connect(_on_player_weapon_thrown)
	p1.weapon_dropped.connect(_on_player_weapon_dropped)
	p1.player_ko.connect(_on_player_ko)
	_entities_root.add_child(p1)

	if session.num_players == 2 or session.is_duel_mode:
		p2 = PlayerFighter.new()
		p2.name = "Player2"
		p2.pos_x = 230.0 if session.is_duel_mode else 56.0
		p2.pos_z = 176.0 if session.is_duel_mode else 192.0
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
		next_wave_queue.clear()
		pending_locks_x.clear()
		camera_lock_active = true
		p1.invuln_frames = 30
		p2.invuln_frames = 30
		sound_driver.play_bgm("duel_theme")
	else:
		# Spawn destructible ROM stage props at their real ROM (x, z) street positions!
		var raw_props: Array = area_meta.get("props", [])
		var placed_x: Array[float] = []
		var max_props := mini(8, raw_props.size())
		for pidx in range(max_props):
			var prec: Dictionary = raw_props[pidx]
			var px := clampf(float(prec.get("x", 220 + pidx * 200)), 160.0, maxf(180.0, stage_width_px - 80.0))
			for prev_x in placed_x:
				if absf(px - prev_x) < 48.0:
					px = clampf(prev_x + 72.0, 160.0, maxf(180.0, stage_width_px - 80.0))
			placed_x.append(px)
			var road_y := _eval_camera_path_y(px)
			var raw_z := float(prec.get("z", z_min + 12.0 + road_y))
			var pz := clampf(raw_z, z_min + road_y, z_max + road_y)
			var prop := WorldProp.new()
			prop.init_prop(String(prec.get("rom_oid", "0x4C")), px, pz, int(prec.get("drop_id", 2)))
			prop.prop_broken.connect(_on_prop_broken)
			_entities_root.add_child(prop)
			active_props.append(prop)
		# Spawn initial ground pickup/weapon
		_spawn_pickup("knife", true, 16, minf(stage_width_px - 80.0, 240.0), 188.0)
		if stage_num == 1 and area_idx == 1:
			sound_driver.play_bgm("in_the_bar")
		else:
			sound_driver.play_stage_bgm(stage_num)
	_update_camera_and_parallax()


func _spawn_pickup(slug: String, is_weapon: bool, val: int, x: float, z: float, drops_left: int = 3) -> void:
	var item := PickupItem.new()
	item.init_item(slug, is_weapon, val, x, z, drops_left)
	_entities_root.add_child(item)
	active_pickups.append(item)


func spawn_projectile(kind: String, x: float, y: float, z: float, dir: int, speed: float, dmg: int, kd: bool, is_player_owned: bool, p_idx: int = 1) -> Projectile:
	var proj := Projectile.new()
	proj.init_projectile(kind, x, y, z, dir, speed, dmg, kd, is_player_owned, p_idx)
	_entities_root.add_child(proj)
	active_projectiles.append(proj)
	return proj


func _on_player_weapon_thrown(player: PlayerFighter, wslug: String, x: float, y: float, z: float, dir: int) -> void:
	var spd := 5.5 if wslug == "kunai" else (5.0 if wslug == "knife" else 4.25)
	var dmg := 22 if wslug == "kunai" else (20 if wslug == "knife" else 28)
	spawn_projectile(wslug, x, y, z, dir, spd, dmg, true, true, player.player_index)


func _on_player_weapon_dropped(wslug: String, drops_left: int, x: float, z: float) -> void:
	_spawn_pickup(wslug, true, 16, clampf(x, camera_x + 16.0, camera_x + 304.0), clampf(z, z_min, z_max), drops_left)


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


func step_simulation_frame() -> void:
	frame_counter += 1
	if banner_timer > 0:
		banner_timer -= 1

	# Stage 60Hz countdown timer (1 second every 60 frames)
	timer_sub_ticks += 1
	if timer_sub_ticks >= 60:
		timer_sub_ticks = 0
		if session.stage_timer_seconds > 0 and not area_cleared:
			session.stage_timer_seconds -= 1

	var cam_min_x := camera_x + 14.0
	var cam_max_x := camera_x + 306.0
	var cur_z_min := z_min + camera_y
	var cur_z_max := z_max + camera_y
	# In Stage 1 Area 0 diagonal alley (x=660..1360), allow walking freely downward to drive camera_y!
	if not camera_path.is_empty() and p1 != null and p1.pos_x >= 660.0 and camera_y < 256.0:
		cur_z_max = minf(z_max + 256.0, z_max + camera_y + 96.0)
	var players: Array = [p1] if p2 == null else [p1, p2]

	# Step Players
	if p1 != null:
		var m1 := test_input_p1 if test_input_p1 >= 0 else _poll_p1_keyboard()
		p1.step_player(m1, cur_z_min, cur_z_max, cam_min_x, cam_max_x, active_enemies)
	if p2 != null:
		var m2 := test_input_p2 if test_input_p2 >= 0 else _poll_p2_keyboard()
		p2.step_player(m2, cur_z_min, cur_z_max, cam_min_x, cam_max_x, active_enemies)

	# Step & collect ground pickups/weapons (requires Attack/B press after spawn bounce delay, just like SoR2!)
	var kept_pickups: Array[PickupItem] = []
	for item in active_pickups:
		if not is_instance_valid(item):
			continue
		item.step_item()
		var collected := false
		for p in players:
			if p is PlayerFighter and p.hp > 0 and item.try_collect(p, session, true):
				sound_driver.play_sfx("pickup_food" if not item.is_weapon else "pickup_item")
				collected = true
				break
		if not collected:
			kept_pickups.append(item)
	active_pickups = kept_pickups

	# Spawn wave enemies whose trigger_x <= camera_x + 280 (capped at 6 active simultaneously)
	_process_wave_spawner()

	# Step Destructible Props
	var kept_props: Array[WorldProp] = []
	for prop in active_props:
		if is_instance_valid(prop) and not prop.broken:
			prop.step_prop()
			kept_props.append(prop)
	active_props = kept_props

	# Step Enemies (each enemy stays planted on the street Z-band at its own world X!)
	var alive_enemies: Array[EnemyFighter] = []
	for en in active_enemies:
		if is_instance_valid(en):
			var en_road_y := _eval_camera_path_y(en.pos_x) if not camera_path.is_empty() else 0.0
			en.step_enemy(players, z_min + en_road_y, z_max + en_road_y, cam_min_x, cam_max_x, active_enemies)
			if is_instance_valid(en):
				alive_enemies.append(en)
	active_enemies = alive_enemies

	# Step Projectiles (Player thrown weapons & Enemy/Boss bullets/fire/lasers)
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

	# Resolve Combat Collisions (Player -> Enemy, Enemy -> Player, and 2P PvP / Friendly Fire)
	_resolve_all_combat(players)

	# Stage-specific environmental hazards (Stage 6 beach wind, Stage 7 conveyor belt)
	_apply_stage_hazards(players, cam_min_x, cam_max_x)

	# Step Visual FX
	var kept_fx: Array[VisualFX] = []
	for fx in active_fx:
		if is_instance_valid(fx):
			fx.step_fx()
			if is_instance_valid(fx):
				kept_fx.append(fx)
	active_fx = kept_fx

	# Update Camera & Scroll Locks
	_update_camera_and_parallax()

	# Check Area / Stage Clear
	_check_area_completion()

	var banner := ""
	if duel_banner != "":
		banner = duel_banner
	elif banner_timer > 0:
		banner = "DUEL!  P1 %d - %d P2" % [duel_p1_wins, duel_p2_wins] if session.is_duel_mode else ("ROUND %d" % stage_num)
	elif area_cleared and area_idx == 2:
		banner = "STAGE %d CLEAR!" % stage_num

	var show_go := (not camera_lock_active) and active_enemies.is_empty() and (camera_x < stage_width_px - 324.0)
	hud.update_hud(session, p1, p2, last_hit_enemy, show_go, banner)


func _process_wave_spawner() -> void:
	var diff_name := String(session.get_difficulty_dict().get("name", "NORMAL"))
	while active_enemies.size() < MAX_ACTIVE_ENEMIES and not next_wave_queue.is_empty():
		var nxt: Dictionary = next_wave_queue[0]
		if float(nxt.get("_norm_trigger_x", 0.0)) > camera_x + 220.0:
			break
		next_wave_queue.pop_front()
		var en := EnemyFighter.new()
		var eid_hex := String(nxt.get("rom_eid", "0x08"))
		var ename := String(nxt.get("name", ""))
		var tier := int(nxt.get("tier", 0))
		en.init_enemy(eid_hex, ename, diff_name, tier)
		# Enter cleanly from right or left screen edge per ROM spawn_from_left
		var from_left := bool(nxt.get("spawn_from_left", int(nxt.get("stream", 0)) == 1)) and camera_x > 32.0
		en.pos_x = (camera_x - 16.0) if from_left else (camera_x + 332.0)
		var spawn_road_y := _eval_camera_path_y(en.pos_x)
		en.pos_z = clampf(float(nxt.get("spawn_z", 176.0)) + spawn_road_y, z_min + spawn_road_y, z_max + spawn_road_y)
		en.facing = 1 if from_left else -1
		en.enemy_defeated.connect(_on_enemy_defeated)
		en.sfx_requested.connect(func(s: String) -> void: sound_driver.play_sfx(s))
		en.projectile_fired.connect(func(kind: String, x: float, y: float, z: float, dir: int, spd: float, dmg: int, kd: bool) -> void:
			spawn_projectile(kind, x, y, z, dir, spd, dmg, kd, false, 0)
		)
		_entities_root.add_child(en)
		active_enemies.append(en)
		if en.is_boss:
			sound_driver.play_bgm("revenge_of_mr_x" if en.enemy_slug == "mr_x" else "never_return_alive")


func _resolve_all_combat(players: Array) -> void:
	# 1. Players hitting Enemies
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
					last_hit_enemy = en
					session.add_score(p.player_index, 50)
					_spawn_fx((p.pos_x + en.pos_x) * 0.5, maxf(p.pos_y, en.pos_y) + 46.0, en.pos_z, kd or dmg >= 16)
		# Players hitting Destructible Props
		for prop in active_props:
			if not is_instance_valid(prop) or prop.broken or prop in p.hit_targets_this_swing:
				continue
			if CombatResolver.check_hit_overlap(
				p.pos_x, p.pos_y, p.pos_z, p.facing,
				float(hb.get("reach_x", 44.0)), float(hb.get("offset_y", 52.0)),
				prop.pos_x, 0.0, prop.pos_z, 14.0, 48.0, false
			):
				if prop.take_hit():
					p.register_hit_landed(prop)
					p.hitstop_frames = 3
					sound_driver.play_sfx("hit_light")
					_spawn_fx(prop.pos_x, 22.0, prop.pos_z, false)

	# 2. Enemies hitting Players
	for en in active_enemies:
		if en.hp <= 0:
			continue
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


	# 3. Player vs Player (100% damage in 2P Duel; 25% friendly fire in 2P Co-op per ROM 0x004DCE)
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


func _update_camera_and_parallax() -> void:
	if p1 == null:
		return
	var lead_x := p1.pos_x
	if p2 != null and p2.hp > 0:
		lead_x = maxf(lead_x, p2.pos_x)

	# Check camera scroll lock
	if not pending_locks_x.is_empty():
		var next_lock: float = pending_locks_x[0]
		if camera_x >= next_lock and (not active_enemies.is_empty() or (not next_wave_queue.is_empty() and float(next_wave_queue[0]["_norm_trigger_x"]) <= next_lock + 220.0)):
			camera_lock_active = true
		elif camera_lock_active and active_enemies.is_empty():
			camera_lock_active = false
			pending_locks_x.pop_front()
			sound_driver.play_sfx("go_arrow_beep")

	if not camera_lock_active:
		var target_cam := clampf(lead_x - 140.0, camera_x, maxf(0.0, stage_width_px - 320.0))
		camera_x = move_toward(camera_x, target_cam, 2.5)

	# Evaluate 2D diagonal camera_y path smoothly (zero clipping at start/end, enemies stay planted on ground!)
	if not camera_path.is_empty():
		var path_y := _eval_camera_path_y(camera_x)
		var lead_z := p1.pos_z
		if p2 != null and p2.hp > 0:
			lead_z = maxf(lead_z, p2.pos_z)
		var alley_blend := clampf((lead_x - 700.0) / 140.0, 0.0, 1.0)
		var z_driven_y := alley_blend * clampf(lead_z - 176.0, 0.0, 256.0)
		var target_cam_y := maxf(camera_y, maxf(path_y, z_driven_y))
		camera_y = move_toward(camera_y, target_cam_y, 1.8)
		# Keep camera_x smoothly synced along the diagonal corridor when walking DOWN
		if camera_y > 2.0 and camera_y < 254.0 and not camera_lock_active:
			var diag_x := lerpf(768.0, 1280.0, camera_y / 256.0)
			if camera_x < diag_x:
				camera_x = move_toward(camera_x, diag_x, 2.0)
	else:
		camera_y = 0.0

	_world_root.position = Vector2(-roundf(camera_x), -roundf(camera_y))
	_plane_b_root.position.x = -roundf(camera_x * parallax_ratio_x)
	if stage_num == 1 and area_idx == 0:
		# Anchor Stage 1 Area 0 foreground chain-link fence strictly to the upper street (x < 520) so it NEVER covers the diagonal alley!
		_plane_b_high_root.z_index = 1800
		_plane_b_high_root.position = Vector2(-roundf(camera_x), -roundf(camera_y))
		_plane_b_high_root.visible = (camera_x < 520.0 and camera_y < 40.0)
	else:
		_plane_b_high_root.z_index = -75
		_plane_b_high_root.position.x = -roundf(camera_x * parallax_ratio_x)
		_plane_b_high_root.visible = true
	# Animate falling diagonal rain in Stage 1 Area 2 (Rainy Back Alley)!
	if stage_num == 1 and area_idx == 2 and _plane_overlay != null and _plane_overlay.texture != null:
		_plane_overlay.modulate = Color(0.85, 0.95, 1.0, 0.78)
		_plane_overlay.position = Vector2(-fmod(float(frame_counter) * 1.5, 48.0), fmod(float(frame_counter) * 4.5, 48.0) - 48.0)
	elif _plane_overlay != null:
		_plane_overlay.modulate = Color(1.0, 1.0, 1.0, 0.72)
		_plane_overlay.position = Vector2.ZERO
	# Elevator vertical background scroll (Stage 4 Area 1, Stage 7 Area 1, Stage 8 Area 0)
	if (stage_num == 4 and area_idx == 1) or (stage_num == 7 and area_idx == 1) or (stage_num == 8 and area_idx == 0):
		_plane_b_root.position.y = -roundf(fmod(float(frame_counter) * 0.5, 32.0))
		_plane_b_high_root.position.y = _plane_b_root.position.y
	else:
		_plane_b_root.position.y = -roundf(camera_y)
		if not (stage_num == 1 and area_idx == 0):
			_plane_b_high_root.position.y = -roundf(camera_y)


func _eval_camera_path_y(cx: float) -> float:
	if camera_path.size() < 2:
		return 0.0
	for i in range(camera_path.size() - 1):
		var a: Dictionary = camera_path[i]
		var b: Dictionary = camera_path[i + 1]
		var ax := float(a.get("x", 0.0))
		var bx := float(b.get("x", 0.0))
		if cx <= bx or i == camera_path.size() - 2:
			var t := clampf((cx - ax) / maxf(1.0, bx - ax), 0.0, 1.0)
			return lerpf(float(a.get("y", 0.0)), float(b.get("y", 0.0)), t)
	return float(camera_path[-1].get("y", 0.0))


func _apply_stage_hazards(players: Array, cam_min_x: float, cam_max_x: float) -> void:
	if session.is_duel_mode:
		return
	var env_push_x := 0.0
	if stage_num == 7 and area_idx == 0:
		# Round 7 Munitions Factory conveyor belt pushes grounded fighters rightward (+0.75 px/f)
		env_push_x = 0.75
	elif stage_num == 6 and area_idx == 0:
		# Round 6 Island Beach periodic sea-wind drift (ROM 0x0076EE)
		if (frame_counter % 180) < 120:
			env_push_x = -0.25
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

	if active_enemies.is_empty() and next_wave_queue.is_empty() and camera_x >= maxf(0.0, stage_width_px - 328.0):
		var manifest := AssetRegistry.get_stages_manifest()
		var stg_entry: Dictionary = manifest.get("stages", [])[stage_num - 1]
		var area_count := int(stg_entry.get("area_count", 1))
		area_cleared = true
		if area_idx + 1 < area_count:
			area_clear_delay = 24 # Quick seamless transition to next sub-area (no placeholder Area Clear screen)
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
		"camera_x": roundf(camera_x),
		"camera_locked": camera_lock_active,
		"p1": {"char": p1.char_slug, "x": roundf(p1.pos_x), "y": roundf(p1.pos_y), "z": roundf(p1.pos_z), "hp": p1.hp, "state": p1.state} if p1 != null else {},
		"active_enemies": active_enemies.size(),
		"remaining_wave_spawns": next_wave_queue.size(),
		"score": session.p1_score,
	}
