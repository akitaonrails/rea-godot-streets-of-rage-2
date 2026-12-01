extends Node
## Parity Pass A tests: Skate continuous rollerblade dash (3.25 px/f), weapon drop-on-hit
## & knife throw projectile, 2P Co-op 25% friendly fire, and True 2P Duel Mode Best-of-3.


func test_skate_continuous_rollerblade_dash_speed() -> bool:
	var p := PlayerFighter.new()
	p.init_character(1, "skate")
	p.pos_x = 40.0
	p.invuln_frames = 0
	# Double-tap RIGHT and hold
	p.step_player(InputBuffer.BIT_RIGHT, 136.0, 212.0, 14.0, 306.0, [])
	p.step_player(0, 136.0, 212.0, 14.0, 306.0, [])
	var x_before := p.pos_x
	p.step_player(InputBuffer.BIT_RIGHT, 136.0, 212.0, 14.0, 306.0, [])
	var is_dashing := (p.state == PlayerFighter.State.DASH)
	var delta_x := p.pos_x - x_before
	p.free()
	return is_dashing and absf(delta_x - 3.25) < 0.01


func test_weapon_throw_projectile_and_drop_on_hit() -> bool:
	var sc := StageController.new()
	sc.manual_step_only = true
	sc.session = GameSession.new()
	sc.session.start_new_campaign(1, "axel")
	add_child(sc)
	sc.load_stage_area(1, 0)
	sc.p1.invuln_frames = 0

	# Give Axel a knife and take a hit -> knife drops onto the street with 2 drops left
	sc.p1.held_weapon_slug = "knife"
	sc.p1.held_weapon_drops_left = 3
	var pickups_before := sc.active_pickups.size()
	sc.p1.take_hit(8, false, sc.p1.pos_x + 20.0)
	var dropped_ok := (sc.p1.held_weapon_slug == "") and (sc.active_pickups.size() == pickups_before + 1)

	# Give Axel a knife with no nearby enemies and press B -> spawns flying knife projectile
	sc.p1.state = PlayerFighter.State.IDLE
	sc.p1.hitstop_frames = 0
	sc.p1.held_weapon_slug = "knife"
	sc.active_enemies.clear()
	sc.test_input_p1 = InputBuffer.BIT_B
	sc.step_simulation_frame()
	var threw_ok := (sc.active_projectiles.size() == 1) and (sc.active_projectiles[0].kind == "knife")
	sc.free()
	return dropped_ok and threw_ok


func test_coop_friendly_fire_and_true_duel_mode() -> bool:
	# 1. Co-op friendly fire deals 25% damage
	var sc := StageController.new()
	sc.manual_step_only = true
	sc.session = GameSession.new()
	sc.session.start_new_campaign(2, "axel", "blaze", false)
	add_child(sc)
	sc.load_stage_area(1, 0)
	sc.p1.invuln_frames = 0
	sc.p2.invuln_frames = 0
	sc.p1.pos_x = 100.0
	sc.p2.pos_x = 124.0
	sc.p2.pos_z = sc.p1.pos_z
	var p2_start_hp := sc.p2.hp
	sc.test_input_p1 = InputBuffer.BIT_B
	for _i in range(6):
		sc.step_simulation_frame()
		sc.test_input_p1 = 0
	var coop_ff_ok := (sc.p2.hp < p2_start_hp) and (p2_start_hp - sc.p2.hp <= 4)
	sc.free()

	# 2. True Duel Mode locks camera, spawns 0 mobs, deals 100% damage, and tracks round wins
	var sc2 := StageController.new()
	sc2.manual_step_only = true
	sc2.session = GameSession.new()
	sc2.session.start_new_campaign(2, "axel", "blaze", true)
	add_child(sc2)
	sc2.load_stage_area(1, 0)
	var duel_setup_ok := sc2.camera_lock_active and sc2.next_wave_queue.is_empty() and sc2.p2 != null and sc2.p2.is_duel_mode
	sc2.p2.invuln_frames = 0
	sc2.p2.hp = 4
	sc2.p2.take_hit(10, true, sc2.p1.pos_x, false)
	for _i in range(80):
		sc2.step_simulation_frame()
	var duel_win_ok := sc2.duel_p1_wins == 1
	sc2.free()
	return coop_ff_ok and duel_setup_ok and duel_win_ok


func test_normal_jump_anim_and_enemy_grab_vault() -> bool:
	var p := PlayerFighter.new()
	add_child(p)
	p.init_character(1, "axel")
	p.pos_x = 100.0
	p.pos_z = 172.0

	# 1. Normal jump uses ROM 0x04 (jump squat + air arc) -> 0x1E (3f landing squat), NOT 0x06 (vault)
	p.step_player(InputBuffer.BIT_C, 136.0, 212.0, 14.0, 306.0, [])
	var squat_ok := (p.state == PlayerFighter.State.JUMP_SQUAT and p.current_anim_id == 0x04)
	for _i in range(5):
		p.step_player(0, 136.0, 212.0, 14.0, 306.0, [])
	var air_ok := (p.state == PlayerFighter.State.JUMP_AIR and p.current_anim_id == 0x04)

	# Land back on ground
	for _i in range(45):
		p.step_player(0, 136.0, 212.0, 14.0, 306.0, [])

	# 2. Walking into standing enemy cleanly triggers Front Grab (0x08) and Vault (0x06)
	var en := EnemyFighter.new()
	add_child(en)
	en.init_enemy("0x08", "GALSIA", "NORMAL", 0)
	en.pos_x = p.pos_x + 20.0
	en.pos_z = p.pos_z
	p.step_player(InputBuffer.BIT_RIGHT, 136.0, 212.0, 14.0, 306.0, [en])
	var grab_ok := (p.state == PlayerFighter.State.GRAB_FRONT and p.current_anim_id == 0x08 and en.state == EnemyFighter.State.GRABBED)

	p.step_player(InputBuffer.BIT_C, 136.0, 212.0, 14.0, 306.0, [en])
	var vault_ok := (p.state == PlayerFighter.State.VAULT and p.current_anim_id == 0x06)

	en.free()
	p.free()
	return squat_ok and air_ok and grab_ok and vault_ok
