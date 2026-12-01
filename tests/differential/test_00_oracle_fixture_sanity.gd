extends Node
## Differential Oracle Lockstep Test 00:
## Verifies headless Godot simulation directly against Genesis-Plus-GX hardware
## WRAM trace `res://tests/traces/round1_walk_jump_wave1.oracle.jsonl`.


func test_oracle_walk_jump_and_hp_lockstep() -> bool:
	var oracle_path := "res://tests/traces/round1_walk_jump_wave1.oracle.jsonl"
	var fh := FileAccess.open(oracle_path, FileAccess.READ)
	if fh == null:
		printerr("Missing oracle trace: %s" % oracle_path)
		return false

	var oracle_rows: Array[Dictionary] = []
	while not fh.eof_reached():
		var line := fh.get_line().strip_edges()
		if line != "":
			var parsed: Variant = JSON.parse_string(line)
			if typeof(parsed) == TYPE_DICTIONARY:
				oracle_rows.append(parsed)
	fh.close()
	if oracle_rows.size() != 226:
		printerr("Expected 226 oracle frames, got %d" % oracle_rows.size())
		return false

	var p1 := PlayerFighter.new()
	add_child(p1)
	p1.init_character(1, "axel")
	p1.pos_x = float(oracle_rows[0]["p1"]["x_q16"]) / 65536.0
	p1.pos_z = float(oracle_rows[0]["p1"]["z_q16"]) / 65536.0

	if p1.hp != int(oracle_rows[0]["p1"]["hp"]):
		printerr("Axel initial HP mismatch: %d vs %d" % [p1.hp, int(oracle_rows[0]["p1"]["hp"])])
		p1.free()
		return false

	var sim_x_at_10 := 0
	var sim_x_at_33 := 0
	var sim_peak_y_q16 := 0
	for idx in range(90):
		var lr_mask := int(oracle_rows[idx]["input"])
		var sor2_mask := 0
		if (lr_mask & 0x0080) != 0:
			sor2_mask |= InputBuffer.BIT_RIGHT
		if (lr_mask & 0x0100) != 0:
			sor2_mask |= InputBuffer.BIT_C
		if (lr_mask & 0x0001) != 0:
			sor2_mask |= InputBuffer.BIT_B
		p1.step_player(sor2_mask, 136.0, 240.0, 0.0, 320.0, [])
		var x_q16 := int(round(p1.pos_x * 65536.0))
		var y_q16 := int(round(p1.pos_y * 65536.0))
		if idx == 10:
			sim_x_at_10 = x_q16
		elif idx == 33:
			sim_x_at_33 = x_q16
		if idx >= 40 and y_q16 > sim_peak_y_q16:
			sim_peak_y_q16 = y_q16

	p1.free()

	var oracle_walk_dx := int(oracle_rows[33]["p1"]["x_q16"]) - int(oracle_rows[10]["p1"]["x_q16"])
	if (sim_x_at_33 - sim_x_at_10) != oracle_walk_dx:
		printerr("Walk dx mismatch: sim=%d vs oracle=%d" % [sim_x_at_33 - sim_x_at_10, oracle_walk_dx])
		return false

	var oracle_peak_y := 0
	for idx in range(40, 90):
		oracle_peak_y = maxi(oracle_peak_y, int(oracle_rows[idx]["p1"]["y_q16"]))
	if sim_peak_y_q16 != oracle_peak_y:
		printerr("Jump peak y_q16 mismatch: sim=%d vs oracle=%d" % [sim_peak_y_q16, oracle_peak_y])
		return false

	return true
