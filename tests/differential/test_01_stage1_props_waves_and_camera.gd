extends Node
## Differential Oracle Lockstep Test 01 (Milestone M1):
## Verifies Stage 1 Area 0 spawn coordinates, $FCCA props/secret 1UP, $00E0A4 wave HP,
## and $00385C camera scroll lockstep directly against hardware WRAM trace.


func test_stage1_spawn_props_hp_and_camera_lockstep() -> bool:
	var fh := FileAccess.open("res://tests/traces/round1_walk_jump_wave1.oracle.jsonl", FileAccess.READ)
	if fh == null:
		return false
	var oracle_rows: Array[Dictionary] = []
	while not fh.eof_reached():
		var line := fh.get_line().strip_edges()
		if line != "":
			var parsed: Variant = JSON.parse_string(line)
			if typeof(parsed) == TYPE_DICTIONARY:
				oracle_rows.append(parsed)
	fh.close()

	var sc := StageController.new()
	sc.manual_step_only = true
	sc.session = GameSession.new()
	sc.session.start_new_campaign(1, "axel", "blaze", false)
	add_child(sc)
	sc.load_stage_area(1, 0)

	# 1. Exact P1 spawn Q16.16 coordinates against hardware WRAM $FFEF20 / $FFEF24
	var f0: Dictionary = oracle_rows[0]
	var sim_x0 := int(round(sc.p1.pos_x * 65536.0))
	var sim_z0 := int(round(sc.p1.pos_z * 65536.0))
	if sim_x0 != int(f0["p1"]["x_q16"]) or sim_z0 != int(f0["p1"]["z_q16"]):
		printerr("P1 spawn mismatch: sim=(%d,%d) vs oracle=(%d,%d)" % [sim_x0, sim_z0, int(f0["p1"]["x_q16"]), int(f0["p1"]["z_q16"])])
		sc.free()
		return false

	# 2. Exact $FCCA objects (Secret 1UP at 24,216 and Phone Booth #1 at 356,152) against hardware WRAM $FFF700..$FFF780
	var objs: Array = f0.get("objects", [])
	if objs.size() < 2 or sc.active_pickups.is_empty() or sc.active_props.is_empty():
		printerr("Missing opening objects/props")
		sc.free()
		return false
	var obj0_x := int(round(sc.active_pickups[0].pos_x * 65536.0))
	var obj0_z := int(round(sc.active_pickups[0].pos_z * 65536.0))
	var obj1_x := int(round(sc.active_props[0].pos_x * 65536.0))
	var obj1_z := int(round(sc.active_props[0].pos_z * 65536.0))
	if obj0_x != int(objs[0]["x_q16"]) or obj0_z != int(objs[0]["z_q16"]):
		printerr("Secret 1UP mismatch: sim=(%d,%d) vs oracle=(%d,%d)" % [obj0_x, obj0_z, int(objs[0]["x_q16"]), int(objs[0]["z_q16"])])
		sc.free()
		return false
	if obj1_x != int(objs[1]["x_q16"]) or obj1_z != int(objs[1]["z_q16"]) or sc.active_props[0].drop_id != int(objs[1]["drop_id"]):
		printerr("Phone Booth #1 mismatch: sim=(%d,%d,drop=%d) vs oracle=(%d,%d,drop=%d)" % [obj1_x, obj1_z, sc.active_props[0].drop_id, int(objs[1]["x_q16"]), int(objs[1]["z_q16"]), int(objs[1]["drop_id"])])
		sc.free()
		return false

	# 3. Opening Galsia HP (24) matches hardware WRAM $FFF280
	var ens: Array = f0.get("enemies", [])
	if sc.active_enemies.is_empty() or sc.active_enemies[0].hp != int(ens[0]["hp"]):
		printerr("Opening Galsia HP mismatch: sim=%d vs oracle=%d" % [sc.active_enemies[0].hp if not sc.active_enemies.is_empty() else -1, int(ens[0]["hp"])])
		sc.free()
		return false

	# 4. Exact frame-by-frame camera scroll onset & +2 px/f rate (frames 0..150, with enemies cleared so no auto-grab interrupts walk)
	sc.active_enemies.clear()
	sc.next_wave_queue.clear()
	for idx in range(151):
		var lr_mask := int(oracle_rows[idx]["input"])
		var sor2_mask := 0
		if (lr_mask & 0x0080) != 0:
			sor2_mask |= InputBuffer.BIT_RIGHT
		if (lr_mask & 0x0100) != 0:
			sor2_mask |= InputBuffer.BIT_C
		if (lr_mask & 0x0001) != 0:
			sor2_mask |= InputBuffer.BIT_B
		sc.test_input_p1 = sor2_mask
		sc.step_simulation_frame()
		# Check camera_x lockstep across frames 0..150!
		if int(round(sc.camera_x)) != int(oracle_rows[idx]["cam_x"]):
			printerr("Camera X diverged at frame %d: sim=%d vs oracle=%d (p1.x=%.2f)" % [idx, int(round(sc.camera_x)), int(oracle_rows[idx]["cam_x"]), sc.p1.pos_x])
			sc.free()
			return false

	sc.free()
	return true
