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
	# @rom 0x003996 Stage 2 sec 3 max_cam_x=2720 -> 320+2720=3040px; sec 4 max_cam_x=192 -> 320+192=512px
	var ok_bridge := int(bridge.get("width_px", 0)) == 3040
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
	# Holding UP or DOWN must NEVER break a grab (@rom 0x00CA46: andi.w #$c00, d2)
	for _i in range(15):
		p.step_player(InputBuffer.BIT_UP, 136.0, 212.0, 0.0, 320.0, [en])
	var vert_hold_ok := (p.state == PlayerFighter.State.GRAB_FRONT and en.state == EnemyFighter.State.GRABBED)

	# Forward + B executes Knee 1 (0x42) and Knee 2 (0x42) via GRAB_PUMMEL, returning to GRAB_FRONT latched!
	var hp_before := en.hp
	p.step_player(InputBuffer.BIT_RIGHT | InputBuffer.BIT_B, 136.0, 212.0, 0.0, 320.0, [en])
	var knee1_anim_ok := (p.state == PlayerFighter.State.GRAB_PUMMEL and p.current_anim_id == 0x42)
	for _i in range(14):
		p.step_player(0, 136.0, 212.0, 0.0, 320.0, [en])
	var knee_latch_ok := (knee1_anim_ok and p.state == PlayerFighter.State.GRAB_FRONT and en.state == EnemyFighter.State.GRABBED and en.hp < hp_before)

	# Hold opposite direction (LEFT) for 20 frames (@rom 0x00CB2E: $14) -> cleanly releases with grab_cooldown > 0
	for _i in range(21):
		p.step_player(InputBuffer.BIT_LEFT, 136.0, 212.0, 0.0, 320.0, [en])
	var released_ok := (p.state in [PlayerFighter.State.IDLE, PlayerFighter.State.WALK] and p.grabbed_enemy == null and p.grab_cooldown > 0)

	# Front Grab + AWAY + B plays real Shoulder Throw (0x30, NOT victim 0x26!) and lifts enemy into BEING_THROWN
	p.grab_cooldown = 0
	en.hp = 40
	p.facing = 1
	p._enter_front_grab(en, 0.0, 320.0)
	p.step_player(InputBuffer.BIT_LEFT | InputBuffer.BIT_B, 136.0, 212.0, 0.0, 320.0, [en])
	var front_throw_ok := (p.state == PlayerFighter.State.THROW and p.current_anim_id == 0x30 and en.state == EnemyFighter.State.BEING_THROWN)

	p.free()
	en.free()
	return grabbed_ok and vert_hold_ok and knee_latch_ok and released_ok and front_throw_ok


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


func test_barbon_valid_reach() -> bool:
	var barbon := EnemyFighter.new()
	add_child(barbon)
	barbon.init_enemy("0x0E", "BARBON", "NORMAL", 0)
	var chosen := EnemyAI.choose_valid_attack(barbon.enemy_data, 0)
	var hbs: Array = chosen.get("hitboxes", [])
	var barbon_ok := (not hbs.is_empty() and absf(float(hbs[0].get("reach_x", 0.0))) > 0.0)
	barbon.free()
	return barbon_ok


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


func test_combo_turn_cancel() -> bool:
	var p := PlayerFighter.new()
	add_child(p)
	p.init_character(1, "axel")
	p.facing = 1
	p._start_combo_attack()
	p.combo_queued = true
	p.state_timer = 1
	p.step_player(InputBuffer.BIT_LEFT, 136.0, 212.0, 0.0, 320.0, [])
	var turned_ok := (p.state == PlayerFighter.State.IDLE and p.facing == -1 and not p.combo_queued)
	p.free()
	return turned_ok


func test_exact_rom_props_and_placed_enemies_stage1() -> bool:
	var sc := StageController.new()
	sc.manual_step_only = true
	sc.session = GameSession.new()
	sc.session.start_new_campaign(1, "axel", "blaze", false)
	add_child(sc)
	sc.load_stage_area(1, 0)
	# First Stage 1 prop must be Phone Booth #1 at exact ROM x=356, z=152, drop_id=5 (money_bag),
	# pre-placed hidden 1UP at (24, 216) must exist, and NO fake hardcoded weapon at x=240!
	var prop_ok := (not sc.active_props.is_empty() and absf(sc.active_props[0].pos_x - 356.0) < 1.0 and absf(sc.active_props[0].pos_z - 152.0) < 1.0 and sc.active_props[0].drop_id == 5)
	var no_fake_knife := true
	var has_secret_1up := false
	for item in sc.active_pickups:
		if item.is_weapon:
			no_fake_knife = false
		if item.item_slug == "extra_life" and item.is_hidden and absf(item.pos_x - 24.0) < 1.0:
			has_secret_1up = true
	# Must contain pre-placed world enemies (is_placed=true) and filter out Hardest/Mania spawn_tier > 2 on 1P Normal
	var has_placed := false
	var tier_ok := true
	for e in sc.next_wave_queue:
		if bool(e.get("is_placed", false)):
			has_placed = true
		if int(e.get("spawn_tier", 0)) > 2:
			tier_ok = false
	sc.free()
	return prop_ok and no_fake_knife and has_secret_1up and has_placed and tier_ok


func test_per_hero_special_and_blitz_audio_routing() -> bool:
	var sd := SoundDriver.new()
	add_child(sd)
	sd._ensure_initialized()
	var required_sfx := [
		"special_def_axel", "special_def_max", "special_def_blaze", "special_def_skate",
		"punch_hit", "heavy_knockdown", "weapon_drop", "blitz_whoosh", "skate_dash",
		"pipe_swing", "jump_land", "body_slam", "thrown_body_hit", "fire_breath",
		"menu_cursor", "menu_confirm",
	]
	for slug in required_sfx:
		if not sd._sfx_by_slug.has(slug):
			printerr("Missing SFX slug in SoundDriver: %s" % slug)
			sd.free()
			return false
		var st := sd._load_stream("res://" + String(sd._sfx_by_slug[slug]["file"]))
		if st == null:
			printerr("Failed to load AudioStreamWAV for SFX: %s" % slug)
			sd.free()
			return false

	var expected_off_voice := {
		"axel": "voice_axel_grand_upper",
		"max": "voice_max_thunder_tackle",
		"blaze": "voice_blaze_hishou",
		"skate": "voice_skate_inline_rush",
	}
	for hero: String in ["axel", "max", "blaze", "skate"]:
		var vid: String = String(expected_off_voice[hero])
		if not sd._voice_by_id.has(vid) or sd._load_stream("res://" + String(sd._voice_by_id[vid]["file"])) == null:
			printerr("Missing or unloadable hero voice: %s" % vid)
			sd.free()
			return false

		var p := PlayerFighter.new()
		add_child(p)
		p.init_character(1, hero)
		var got_sfx: Array[String] = []
		var got_voices: Array[String] = []
		p.sfx_requested.connect(func(s: String) -> void: got_sfx.append(s))
		p.voice_requested.connect(func(v: String) -> void: got_voices.append(v))

		# Defensive Special (A) -> exact per-hero special_def_<hero> (@rom 0x00AE0E)
		p.step_player(InputBuffer.BIT_A, 136.0, 212.0, 0.0, 320.0, [])
		var def_ok: bool = (got_sfx.size() == 1 and got_sfx[0] == "special_def_" + hero)

		# Reset to IDLE and trigger Offensive Special (RIGHT + A) -> exact voice + SFX (@rom 0x00AE3E..0x00AE7C)
		p.state = PlayerFighter.State.IDLE
		p.hp = p.max_hp
		got_sfx.clear()
		got_voices.clear()
		p.step_player(0, 136.0, 212.0, 0.0, 320.0, [])
		p.step_player(InputBuffer.BIT_RIGHT | InputBuffer.BIT_A, 136.0, 212.0, 0.0, 320.0, [])
		var off_ok: bool = (got_voices.size() == 1 and got_voices[0] == vid and not got_sfx.is_empty())
		p.free()
		if not (def_ok and off_ok):
			printerr("Hero special audio mismatch for %s: def_ok=%s off_ok=%s sfx=%s voices=%s" % [hero, def_ok, off_ok, got_sfx, got_voices])
			sd.free()
			return false

	sd.free()
	return true
