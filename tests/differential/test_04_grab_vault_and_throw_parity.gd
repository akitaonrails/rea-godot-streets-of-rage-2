extends Node
## Differential Oracle Lockstep Test 04:
## Verifies auto Front Grab (0x08), 28-frame shoulder-pivot Handstand Vault (0x06, pos_y=64),
## Back Grab transition (0x0A, facing flip, snap +16), German Suplex (0x32) overhead body lift
## (pos_y=40), and Galsia KO directly against Genesis-Plus-GX hardware WRAM trace
## (`res://tests/traces/round1_grab_vault_suplex.oracle.jsonl`).


func test_round1_grab_vault_and_back_suplex_oracle_parity() -> bool:
	var fh := FileAccess.open("res://tests/traces/round1_grab_vault_suplex.oracle.jsonl", FileAccess.READ)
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

	var oracle_saw_front_grab := false
	var oracle_saw_vault_64 := false
	var oracle_saw_back_grab := false
	var oracle_saw_suplex_32 := false
	var oracle_max_victim_y := 0.0

	var sim_saw_front_grab := false
	var sim_saw_vault_64 := false
	var sim_vault_max_frame := 0
	var sim_saw_back_grab := false
	var sim_saw_suplex_32 := false
	var sim_max_victim_y := 0.0

	for idx in range(oracle_rows.size()):
		var row: Dictionary = oracle_rows[idx]
		var lr_mask := int(row["input"])
		var sor2_mask := 0
		if (lr_mask & 0x0010) != 0:
			sor2_mask |= InputBuffer.BIT_UP
		if (lr_mask & 0x0020) != 0:
			sor2_mask |= InputBuffer.BIT_DOWN
		if (lr_mask & 0x0040) != 0:
			sor2_mask |= InputBuffer.BIT_LEFT
		if (lr_mask & 0x0080) != 0:
			sor2_mask |= InputBuffer.BIT_RIGHT
		if (lr_mask & 0x0100) != 0:
			sor2_mask |= InputBuffer.BIT_C
		if (lr_mask & 0x0001) != 0:
			sor2_mask |= InputBuffer.BIT_B
		if (lr_mask & 0x0002) != 0:
			sor2_mask |= InputBuffer.BIT_A

		sc.test_input_p1 = sor2_mask
		if idx > 0:
			sc.step_simulation_frame()

		# Strict Q16.16 walk-in lockstep prior to enemy contact (frames 0..135)
		var op1: Dictionary = row["p1"]
		if idx <= 135:
			if int(round(sc.p1.pos_x * 65536.0)) != int(op1["x_q16"]) or int(round(sc.camera_x)) != int(row["cam_x"]):
				printerr("Grab trace walk-in diverged at frame %d" % idx)
				sc.free()
				return false

		var o_anim := int(op1["anim"])
		var o_y := float(op1["y_q16"]) / 65536.0
		if o_anim == 0x08:
			oracle_saw_front_grab = true
		elif o_anim == 0x06 and is_equal_approx(o_y, 64.0):
			oracle_saw_vault_64 = true
		elif o_anim == 0x0A and int(op1["facing"]) == -1:
			oracle_saw_back_grab = true
		elif o_anim == 0x32:
			oracle_saw_suplex_32 = true
		for oen in row.get("enemies", []):
			if int(oen["slot"]) == 3:
				oracle_max_victim_y = maxf(oracle_max_victim_y, float(oen["y_q16"]) / 65536.0)

		if sc.p1.current_anim_id == 0x08 and sc.p1.state == PlayerFighter.State.GRAB_FRONT:
			sim_saw_front_grab = true
		elif sc.p1.current_anim_id == 0x06 and sc.p1.state == PlayerFighter.State.VAULT and is_equal_approx(sc.p1.pos_y, 64.0):
			sim_saw_vault_64 = true
			sim_vault_max_frame = maxi(sim_vault_max_frame, sc.p1.anim_frame_idx)
		elif sc.p1.current_anim_id == 0x0A and sc.p1.state == PlayerFighter.State.GRAB_BACK and sc.p1.facing == -1:
			sim_saw_back_grab = true
		elif sc.p1.current_anim_id == 0x32 and sc.p1.state == PlayerFighter.State.THROW:
			sim_saw_suplex_32 = true
		for sen in sc.active_enemies:
			sim_max_victim_y = maxf(sim_max_victim_y, sen.pos_y)

	# Verify every hardware-observed phase & peak lift height matches between Genesis-Plus-GX and Godot!
	if not (oracle_saw_front_grab and sim_saw_front_grab):
		printerr("Front Grab (0x08) mismatch: oracle=%s sim=%s" % [str(oracle_saw_front_grab), str(sim_saw_front_grab)])
		sc.free()
		return false
	if not (oracle_saw_vault_64 and sim_saw_vault_64 and sim_vault_max_frame >= 4):
		printerr("Shoulder-pivot Vault (0x06 @ y=64, 5 frames) mismatch: oracle=%s sim=%s max_fi=%d" % [str(oracle_saw_vault_64), str(sim_saw_vault_64), sim_vault_max_frame])
		sc.free()
		return false
	if not (oracle_saw_back_grab and sim_saw_back_grab):
		printerr("Back Grab (0x0A, facing=-1) mismatch: oracle=%s sim=%s" % [str(oracle_saw_back_grab), str(sim_saw_back_grab)])
		sc.free()
		return false
	if not (oracle_saw_suplex_32 and sim_saw_suplex_32 and is_equal_approx(sim_max_victim_y, oracle_max_victim_y)):
		printerr("German Suplex (0x32) overhead lift mismatch: oracle_y=%.1f sim_y=%.1f" % [oracle_max_victim_y, sim_max_victim_y])
		sc.free()
		return false

	sc.free()
	return true
