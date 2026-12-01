extends Node
## Regression tests for Parity Pass B:
## - Exact ROM wave ordering (Round 1 opens with Galsias)
## - Destructible WorldProp barrels/phone booths dropping ROM items
## - Boss & class-specific AI: Barbon guard-block, Mr. X Thompson bullet burst, Donovan anti-air


func test_round1_opens_with_galsia_waves() -> bool:
	var stg := StageController.new()
	stg.manual_step_only = true
	stg.session = GameSession.new()
	add_child(stg)
	stg.load_stage_area(1, 0)
	stg.test_input_p1 = 0
	stg.step_simulation_frame()

	if stg.active_enemies.is_empty():
		printerr("Round 1 Area 0 spawned 0 opening enemies")
		stg.free()
		return false
	var first_name := stg.active_enemies[0].hud_name
	if first_name != "GALSIA":
		printerr("Expected Round 1 first enemy to be GALSIA, got: %s" % first_name)
		stg.free()
		return false
	if stg.active_props.is_empty():
		printerr("Expected Round 1 Area 0 to spawn destructible WorldProps")
		stg.free()
		return false

	stg.free()
	return true


func test_smashing_world_prop_drops_item() -> bool:
	var stg := StageController.new()
	stg.manual_step_only = true
	stg.session = GameSession.new()
	add_child(stg)
	stg.load_stage_area(1, 0)
	stg.active_enemies.clear()
	stg.next_wave_queue.clear()

	if stg.active_props.is_empty():
		stg.free()
		return false

	var prop: WorldProp = stg.active_props[0]
	var initial_pickups := stg.active_pickups.size()
	stg.p1.pos_x = prop.pos_x - 24.0
	stg.p1.pos_z = prop.pos_z
	stg.p1.facing = 1

	# @rom 0x010C38: Land 1 single punch -> immediately breaks prop, drops item, and launches 40f debris arc!
	stg.test_input_p1 = InputBuffer.BIT_B
	stg.step_simulation_frame()
	stg.test_input_p1 = 0
	for _f in range(14):
		stg.step_simulation_frame()

	if not prop.broken:
		printerr("Expected WorldProp to break on 1 single punch (hp=%d)" % prop.hp)
		stg.free()
		return false
	if stg.active_pickups.size() <= initial_pickups:
		printerr("Expected broken WorldProp to immediately spawn a PickupItem drop")
		stg.free()
		return false

	# Step remaining frames of 40-frame debris arc -> prop frees itself and leaves active_props
	for _f in range(36):
		stg.step_simulation_frame()
	if prop in stg.active_props:
		printerr("Expected broken WorldProp debris to expire after 40 frames")
		stg.free()
		return false

	stg.free()
	return true


func test_barbon_blocks_frontal_standing_jab() -> bool:
	var barbon := EnemyFighter.new()
	add_child(barbon)
	barbon.init_enemy("0x0E", "BARBON", "NORMAL", 0)
	barbon.pos_x = 180.0
	barbon.pos_z = 172.0
	barbon.facing = -1
	barbon.state = EnemyFighter.State.APPROACH
	var hp_before := barbon.hp

	# Frontal standing non-knockdown jab from x=150 (in front of Barbon facing -1)
	var hit_jab := barbon.take_hit(8, false, 150.0)
	if hit_jab:
		printerr("Expected Barbon to guard-block frontal non-knockdown jab")
		barbon.free()
		return false
	if barbon.hp != hp_before or barbon.guard_frames <= 0:
		printerr("Expected Barbon HP unchanged (%d vs %d) and guard_frames > 0 (%d)" % [barbon.hp, hp_before, barbon.guard_frames])
		barbon.free()
		return false

	# Knockdown strike breaks through Barbon's guard
	var hit_kd := barbon.take_hit(18, true, 150.0)
	if not hit_kd or barbon.hp >= hp_before:
		printerr("Expected knockdown strike to break through Barbon's guard")
		barbon.free()
		return false

	barbon.free()
	return true


func test_mr_x_fires_bullet_projectiles() -> bool:
	var stg := StageController.new()
	stg.manual_step_only = true
	stg.session = GameSession.new()
	add_child(stg)
	stg.load_stage_area(1, 0)
	stg.active_enemies.clear()
	stg.next_wave_queue.clear()

	var mrx := EnemyFighter.new()
	mrx.init_enemy("0x30", "MR.X", "NORMAL", 0)
	mrx.pos_x = 200.0
	mrx.pos_z = stg.p1.pos_z
	mrx.facing = -1
	mrx.ai_cooldown = 0
	mrx.projectile_fired.connect(func(kind: String, x: float, y: float, z: float, dir: int, spd: float, dmg: int, kd: bool) -> void:
		stg.spawn_projectile(kind, x, y, z, dir, spd, dmg, kd, false, 0)
	)
	stg._entities_root.add_child(mrx)
	stg.active_enemies.append(mrx)

	stg.p1.pos_x = 70.0
	stg.test_input_p1 = 0
	var saw_bullet := false
	for _f in range(60):
		stg.step_simulation_frame()
		for pr in stg.active_projectiles:
			if pr.kind == "bullet":
				saw_bullet = true
				break
		if saw_bullet:
			break

	if not saw_bullet:
		printerr("Expected Mr. X to fire Thompson 'bullet' projectile at mid-range player")
		stg.free()
		return false

	stg.free()
	return true


func test_donovan_anti_air_reacts_to_jumping_player() -> bool:
	var don := EnemyFighter.new()
	add_child(don)
	don.init_enemy("0x0A", "DONOVAN", "NORMAL", 0)
	don.pos_x = 180.0
	don.pos_z = 172.0
	don.facing = -1
	don.ai_cooldown = 0

	var p := PlayerFighter.new()
	add_child(p)
	p.init_character(1, "axel")
	p.pos_x = 148.0
	p.pos_z = 172.0
	p.pos_y = 24.0
	p.state = PlayerFighter.State.JUMP_AIR

	don.step_enemy([p], 136.0, 212.0, 14.0, 306.0, [don])
	if don.state != EnemyFighter.State.ATTACK_WINDUP:
		printerr("Expected Donovan to trigger anti-air ATTACK_WINDUP against jumping player, got state %d" % don.state)
		p.free()
		don.free()
		return false

	p.free()
	don.free()
	return true


func test_stage1_full_length_bar_lights_and_jack_knives() -> bool:
	var stg := StageController.new()
	stg.manual_step_only = true
	stg.session = GameSession.new()
	add_child(stg)
	stg.load_stage_area(1, 0)
	if stg.stage_width_px < 3000.0:
		printerr("Expected Stage 1 Area 0 full width >= 3000px, got %.1f" % stg.stage_width_px)
		stg.free()
		return false
	if absf(stg._eval_camera_path_y(1600.0) - 256.0) > 1.0:
		printerr("Expected Stage 1 Area 0 diagonal camera_y == 256 at x=1600")
		stg.free()
		return false

	# Verify Jack throws spinning 'knife' projectiles at mid-range
	stg.active_enemies.clear()
	stg.next_wave_queue.clear()
	var jack := EnemyFighter.new()
	jack.init_enemy("0x0C", "JACK", "NORMAL", 0)
	jack.pos_x = 210.0
	jack.pos_z = stg.p1.pos_z
	jack.facing = -1
	jack.ai_cooldown = 0
	jack.projectile_fired.connect(func(kind: String, x: float, y: float, z: float, dir: int, spd: float, dmg: int, kd: bool) -> void:
		stg.spawn_projectile(kind, x, y, z, dir, spd, dmg, kd, false, 0)
	)
	stg._entities_root.add_child(jack)
	stg.active_enemies.append(jack)
	stg.p1.pos_x = 70.0
	stg.test_input_p1 = 0
	var saw_knife := false
	for _f in range(45):
		stg.step_simulation_frame()
		for pr in stg.active_projectiles:
			if pr.kind == "knife":
				saw_knife = true
				break
		if saw_knife:
			break
	if not saw_knife:
		printerr("Expected Jack (0x0C) to throw 'knife' projectile at mid-range player")
		stg.free()
		return false

	# Verify Stage 1 Area 1 (Inside the Bar) is 1536px with light-cone overlay texture
	stg.load_stage_area(1, 1)
	if stg.stage_width_px != 1536.0 or stg._plane_overlay.texture == null:
		printerr("Expected Stage 1 Area 1 Bar to be 1536px with plane_overlay light cones")
		stg.free()
		return false

	stg.free()
	return true
