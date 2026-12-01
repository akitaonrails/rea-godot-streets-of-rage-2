extends Node
## Regression tests for recent 1:1 parity bug fixes:
## - Exact ROM stage widths (Stage 2 Bridge 3072px, Truck Interior 512px)
## - Visible held weapon sprite on PlayerFighter
## - Grab walk-away release + post-grab cooldown
## - Enemy hitstun anim (0x12/0x10, never idle 0x04) & post-wakeup cooldown
## - Barbon valid-reach attack (reach_x > 0) & Jack non-looping knife cooldown
## - GameMain.skip_sub_level() progression


func test_stage2_exact_rom_widths_no_overflow() -> bool:
	var bridge := AssetRegistry.get_stage_area_meta(2, 0)
	var truck := AssetRegistry.get_stage_area_meta(2, 1)
	var ok_bridge := int(bridge.get("width_px", 0)) == 3072
	var ok_truck := int(truck.get("width_px", 0)) == 512
	if not (ok_bridge and ok_truck):
		printerr("Stage 2 widths wrong: bridge=%s truck=%s" % [bridge.get("width_px"), truck.get("width_px")])
	return ok_bridge and ok_truck


func test_held_weapon_sprite_visible_when_equipped() -> bool:
	var p := PlayerFighter.new()
	add_child(p)
	p.init_character(1, "axel")
	var hidden_empty := (p._weapon_sprite != null and not p._weapon_sprite.visible)
	p.held_weapon_slug = "pipe"
	p._update_weapon_sprite()
	var shown_pipe := (p._weapon_sprite != null and p._weapon_sprite.visible and p._weapon_sprite.texture != null)
	p.free()
	return hidden_empty and shown_pipe


func test_grab_walk_away_release_and_cooldown() -> bool:
	var p := PlayerFighter.new()
	var en := EnemyFighter.new()
	add_child(p)
	add_child(en)
	p.init_character(1, "axel")
	en.init_enemy("0x08", "GALSIA", "NORMAL", 0)
	p.pos_x = 100.0
	p.pos_z = 176.0
	en.pos_x = 118.0
	en.pos_z = 176.0
	p.facing = 1
	p._enter_front_grab(en, 0.0, 320.0)
	var grabbed_ok := (p.state == PlayerFighter.State.GRAB_FRONT and en.state == EnemyFighter.State.GRABBED)
	# Hold opposite direction (LEFT) for 10 frames -> should cleanly release with grab_cooldown > 0
	for _i in range(12):
		p.step_player(InputBuffer.BIT_LEFT, 136.0, 212.0, 0.0, 320.0, [en])
	var released_ok := (p.state in [PlayerFighter.State.IDLE, PlayerFighter.State.WALK] and p.grabbed_enemy == null and p.grab_cooldown > 0)
	p.free()
	en.free()
	return grabbed_ok and released_ok


func test_enemy_hitstun_anim_and_post_wakeup_cooldown() -> bool:
	var en := EnemyFighter.new()
	add_child(en)
	en.init_enemy("0x08", "GALSIA", "NORMAL", 0)
	en.invuln_frames = 0
	en.take_hit(8, false, en.pos_x - 20.0)
	var hit_anim_ok := (en.current_anim_id == RomProvenance.ENEMY_ANIM_HIT_HEAD or en.current_anim_id == RomProvenance.ENEMY_ANIM_HIT_GUT)
	# Simulate waking up from LYING -> must have post-wakeup ai_cooldown > 0 and enter IDLE_PAUSE
	en.hitstop_frames = 0
	en.state = EnemyFighter.State.LYING
	en.lie_timer = 1
	en.ai_cooldown = 0
	en.step_enemy([], 136.0, 212.0, 0.0, 320.0, [])
	var wakeup_ok := (en.state == EnemyFighter.State.IDLE_PAUSE and en.ai_cooldown >= 30)
	en.free()
	return hit_anim_ok and wakeup_ok


func test_barbon_valid_reach_and_jack_knife_cooldown() -> bool:
	var barbon := EnemyFighter.new()
	add_child(barbon)
	barbon.init_enemy("0x0E", "BARBON", "NORMAL", 0)
	var chosen := EnemyAI.choose_valid_attack(barbon.enemy_data, 0)
	var hbs: Array = chosen.get("hitboxes", [])
	var barbon_ok := (not hbs.is_empty() and absf(float(hbs[0].get("reach_x", 0.0))) > 0.0)
	barbon.free()

	var jack := EnemyFighter.new()
	add_child(jack)
	jack.init_enemy("0x0C", "JACK", "NORMAL", 0)
	jack.state = EnemyFighter.State.ATTACK_ACTIVE
	jack.state_timer = 1
	jack.last_attack_was_ranged = true
	jack.step_enemy([], 136.0, 212.0, 0.0, 320.0, [])
	var jack_ok := (jack.state == EnemyFighter.State.IDLE_PAUSE and jack.ai_cooldown >= 60)
	jack.free()
	return barbon_ok and jack_ok


func test_select_skip_sub_level_advances_area() -> bool:
	var gm := GameMain.new()
	add_child(gm)
	gm.session.start_new_campaign(1, "axel", "blaze", false)
	gm.enter_mode(GameSession.Mode.IN_GAME)
	var a0 := gm.stage_controller.area_idx
	gm.skip_sub_level()
	var a1 := gm.stage_controller.area_idx
	gm.free()
	return a0 == 0 and a1 == 1


func test_weapon_grip_anchor_and_combo_turn_cancel() -> bool:
	var p := PlayerFighter.new()
	add_child(p)
	p.init_character(1, "axel")
	p.held_weapon_slug = "pipe"
	p._update_weapon_sprite()
	# Grip must be anchored at handle end (centered=false, offset=(-6,-4)), not floating centered across torso
	var grip_ok := (not p._weapon_sprite.centered and p._weapon_sprite.offset == Vector2(-6.0, -4.0))
	# Holding opposite direction during attack cancels combo_queued and turns player around cleanly
	p.held_weapon_slug = ""
	p.facing = 1
	p._start_combo_attack()
	p.combo_queued = true
	p.state_timer = 1
	p.step_player(InputBuffer.BIT_LEFT, 136.0, 212.0, 0.0, 320.0, [])
	var turned_ok := (p.state == PlayerFighter.State.IDLE and p.facing == -1 and not p.combo_queued)
	p.free()
	return grip_ok and turned_ok


func test_exact_rom_props_and_placed_enemies_stage1() -> bool:
	var sc := StageController.new()
	sc.manual_step_only = true
	sc.session = GameSession.new()
	sc.session.start_new_campaign(1, "axel", "blaze", false)
	add_child(sc)
	sc.load_stage_area(1, 0)
	# First Stage 1 prop must be Phone Booth #1 at exact ROM x=356, drop_id=5 (money_bag), and NO fake hardcoded knife at x=240
	var prop_ok := (not sc.active_props.is_empty() and absf(sc.active_props[0].pos_x - 356.0) < 1.0 and sc.active_props[0].drop_id == 5)
	var no_fake_knife := sc.active_pickups.is_empty()
	# Must contain pre-placed world enemies (is_placed=true) and filter out Hardest/Mania spawn_tier > 2 on 1P Normal
	var has_placed := false
	var tier_ok := true
	for e in sc.next_wave_queue:
		if bool(e.get("is_placed", false)):
			has_placed = true
		if int(e.get("spawn_tier", 0)) > 2:
			tier_ok = false
	sc.free()
	return prop_ok and no_fake_knife and has_placed and tier_ok
