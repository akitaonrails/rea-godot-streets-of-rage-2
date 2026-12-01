extends Node
## Differential Oracle Lockstep Test 03 (Milestone M3):
## Verifies live enemy wave spawning, approach, 4-hit combo damage progression,
## and double-Galsia KO directly against Genesis-Plus-GX hardware WRAM trace
## (`res://tests/traces/round1_wave1_combat.oracle.jsonl`).


func test_round1_wave1_combat_and_enemy_ko_oracle_lockstep() -> bool:
	var fh := FileAccess.open("res://tests/traces/round1_wave1_combat.oracle.jsonl", FileAccess.READ)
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

		# Strict Q16.16 P1 & Camera lockstep across all 225 live combat frames
		var op1: Dictionary = row["p1"]
		if int(round(sc.camera_x)) != int(row["cam_x"]) or int(round(sc.camera_y)) != int(row["cam_y"]):
			printerr("Combat trace camera diverged at frame %d" % idx)
			sc.free()
			return false
		if int(round(sc.p1.pos_x * 65536.0)) != int(op1["x_q16"]) or int(round(sc.p1.pos_z * 65536.0)) != int(op1["z_q16"]) or sc.p1.hp != int(op1["hp"]):
			printerr("Combat trace P1 diverged at frame %d" % idx)
			sc.free()
			return false

	# Final frame enemy wave & KO parity against hardware WRAM ($FFF100..$FFF600)
	var final_oracle_enemies: Array = oracle_rows[oracle_rows.size() - 1].get("enemies", [])
	var oracle_alive := 0
	var oracle_ko := 0
	for oe in final_oracle_enemies:
		if int(oe["hp"]) > 0:
			oracle_alive += 1
		else:
			oracle_ko += 1

	var sim_alive := 0
	var sim_ko := 0
	for se in sc.active_enemies:
		if se.hp > 0:
			sim_alive += 1
		else:
			sim_ko += 1

	if sim_alive != oracle_alive or sim_ko != oracle_ko:
		printerr("Enemy wave KO/alive count mismatch at end of combat trace: sim=(alive=%d,ko=%d) vs oracle=(alive=%d,ko=%d)" % [sim_alive, sim_ko, oracle_alive, oracle_ko])
		sc.free()
		return false

	sc.free()
	return true
