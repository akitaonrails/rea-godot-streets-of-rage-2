extends Node
## Differential Oracle Lockstep Test 02 (Milestone M2):
## Verifies strict frame-by-frame Q16.16 lockstep across ALL FOUR HEROES
## (Max, Axel, Blaze, Skate — including Skate's 3.25 px/f rollerblade dash
## and 3-frame 0x1E landing recovery squat) against hardware WRAM traces.


func _verify_hero_trace(trace_name: String, slug: String, max_frames: int) -> bool:
	var fh := FileAccess.open("res://tests/traces/%s.oracle.jsonl" % trace_name, FileAccess.READ)
	if fh == null:
		printerr("Missing oracle trace %s" % trace_name)
		return false
	var rows: Array[Dictionary] = []
	while not fh.eof_reached():
		var line := fh.get_line().strip_edges()
		if line != "":
			var parsed: Variant = JSON.parse_string(line)
			if typeof(parsed) == TYPE_DICTIONARY:
				rows.append(parsed)
	fh.close()

	var sc := StageController.new()
	sc.manual_step_only = true
	sc.session = GameSession.new()
	sc.session.start_new_campaign(1, slug, "blaze", false)
	add_child(sc)
	sc.load_stage_area(1, 0)
	sc.active_enemies.clear()
	sc.next_wave_queue.clear()

	var limit := mini(rows.size(), max_frames)
	for idx in range(limit):
		var lr_mask := int(rows[idx]["input"])
		var sor2_mask := 0
		if (lr_mask & 0x0040) != 0:
			sor2_mask |= InputBuffer.BIT_LEFT
		if (lr_mask & 0x0080) != 0:
			sor2_mask |= InputBuffer.BIT_RIGHT
		if (lr_mask & 0x0100) != 0:
			sor2_mask |= InputBuffer.BIT_C
		if (lr_mask & 0x0001) != 0:
			sor2_mask |= InputBuffer.BIT_B
		sc.test_input_p1 = sor2_mask
		sc.step_simulation_frame()

		var op1: Dictionary = rows[idx]["p1"]
		var sx := int(round(sc.p1.pos_x * 65536.0))
		var sy := int(round(sc.p1.pos_y * 65536.0))
		var sz := int(round(sc.p1.pos_z * 65536.0))
		if sx != int(op1["x_q16"]) or sy != int(op1["y_q16"]) or sz != int(op1["z_q16"]) or sc.p1.facing != int(op1["facing"]):
			printerr("%s (%s) diverged at frame %d: sim=(%d,%d,%d,f=%d) vs oracle=(%d,%d,%d,f=%d)" % [
				trace_name, slug, idx, sx, sy, sz, sc.p1.facing,
				int(op1["x_q16"]), int(op1["y_q16"]), int(op1["z_q16"]), int(op1["facing"])
			])
			sc.free()
			return false

	sc.free()
	return true


func test_all_four_heroes_strict_q16_lockstep() -> bool:
	if not _verify_hero_trace("round1_walk_jump_wave1", "axel", 150):
		return false
	if not _verify_hero_trace("blaze_walk_jump", "blaze", 102):
		return false
	if not _verify_hero_trace("max_walk_jump", "max", 102):
		return false
	if not _verify_hero_trace("skate_dash_jump", "skate", 117):
		return false
	return true
