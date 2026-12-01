extends SceneTree
## Headless Godot 4.7 differential trace runner.
## Usage:
##   GODOT_MCP_DISABLE_SERVER=1 godot --headless --path . -s res://tests/run_trace.gd -- \
##     --inputs res://tests/traces/round1_walk_jump_wave1.inputs \
##     --output tests/traces/round1_walk_jump_wave1.godot.jsonl \
##     [--stage 1] [--area 0] [--char axel]


static func _libretro_to_sor2_mask(lr_mask: int) -> int:
	# Libretro joypad bits -> InputBuffer bits (ROM 0x0019CC):
	# B=0x0001 -> BIT_B(0x10), Y=0x0002 -> BIT_A(0x40), START=0x0008 -> BIT_START(0x80),
	# UP=0x0010 -> BIT_UP(0x01), DOWN=0x0020 -> BIT_DOWN(0x02),
	# LEFT=0x0040 -> BIT_LEFT(0x04), RIGHT=0x0080 -> BIT_RIGHT(0x08),
	# A=0x0100 -> BIT_C(0x20, Jump)
	var out := 0
	if (lr_mask & 0x0010) != 0:
		out |= InputBuffer.BIT_UP
	if (lr_mask & 0x0020) != 0:
		out |= InputBuffer.BIT_DOWN
	if (lr_mask & 0x0040) != 0:
		out |= InputBuffer.BIT_LEFT
	if (lr_mask & 0x0080) != 0:
		out |= InputBuffer.BIT_RIGHT
	if (lr_mask & 0x0001) != 0:
		out |= InputBuffer.BIT_B
	if (lr_mask & 0x0100) != 0:
		out |= InputBuffer.BIT_C
	if (lr_mask & 0x0002) != 0:
		out |= InputBuffer.BIT_A
	if (lr_mask & 0x0008) != 0:
		out |= InputBuffer.BIT_START
	return out


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var inputs_path := "res://tests/traces/round1_walk_jump_wave1.inputs"
	var output_path := "tests/traces/round1_walk_jump_wave1.godot.jsonl"
	var stage_num := 1
	var area_idx := 0
	var char_slug := "axel"

	var i := 0
	while i < args.size():
		match args[i]:
			"--inputs":
				if i + 1 < args.size():
					inputs_path = args[i + 1]
					i += 1
			"--output":
				if i + 1 < args.size():
					output_path = args[i + 1]
					i += 1
			"--stage":
				if i + 1 < args.size():
					stage_num = int(args[i + 1])
					i += 1
			"--area":
				if i + 1 < args.size():
					area_idx = int(args[i + 1])
					i += 1
			"--char":
				if i + 1 < args.size():
					char_slug = args[i + 1]
					i += 1
		i += 1

	var in_file := FileAccess.open(inputs_path, FileAccess.READ)
	if in_file == null:
		printerr("run_trace: cannot open inputs %s" % inputs_path)
		quit(2)
		return

	var out_abs := output_path if output_path.begins_with("/") else ProjectSettings.globalize_path("res://" + output_path)
	var out_file := FileAccess.open(out_abs, FileAccess.WRITE)
	if out_file == null:
		printerr("run_trace: cannot open output %s" % out_abs)
		quit(3)
		return

	var session := GameSession.new()
	session.start_new_campaign(1, char_slug)
	session.current_stage = stage_num
	session.current_area = area_idx

	var stage := StageController.new()
	stage.manual_step_only = true
	stage.session = session
	root.add_child(stage)
	stage.load_stage_area(stage_num, area_idx)

	var frame_idx := 0
	while not in_file.eof_reached():
		var raw_line := in_file.get_line().strip_edges()
		if raw_line == "" or raw_line.begins_with("#"):
			continue
		var comment_pos := raw_line.find("#")
		if comment_pos >= 0:
			raw_line = raw_line.substr(0, comment_pos).strip_edges()
		var parts := raw_line.split(" ", false)
		if parts.size() < 2:
			parts = raw_line.replace("\t", " ").split(" ", false)
		if parts.size() < 2:
			continue
		var hold_frames := int(parts[0])
		var lr_mask := parts[1].hex_to_int() if parts[1].begins_with("0x") else int(parts[1])
		var sor2_mask := _libretro_to_sor2_mask(lr_mask)

		for _f in range(hold_frames):
			stage.test_input_p1 = sor2_mask
			stage.step_simulation_frame()

			var p1 := stage.p1
			var p1_dict := {
				"facing": p1.facing,
				"anim": p1.current_anim_id,
				"x_q16": int(round(p1.pos_x * 65536.0)),
				"y_q16": int(round(p1.pos_y * 65536.0)),
				"z_q16": int(round(p1.pos_z * 65536.0)),
				"vx_q16": int(round(p1.vel_x * 65536.0)),
				"vy_q16": int(round(-p1.vel_y * 65536.0)),
				"hp": p1.hp,
				"wpn_flag": 1 if p1.held_weapon_slug != "" else 0,
				"hitstop": p1.hitstop_frames,
			}
			var enemies_arr := []
			for s_idx in range(stage.active_enemies.size()):
				var en: EnemyFighter = stage.active_enemies[s_idx]
				if not is_instance_valid(en):
					continue
				enemies_arr.append({
					"slot": s_idx,
					"type_id": en.rom_eid.hex_to_int(),
					"facing": en.facing,
					"anim": en.current_anim_id,
					"x_q16": int(round(en.pos_x * 65536.0)),
					"y_q16": int(round(en.pos_y * 65536.0)),
					"z_q16": int(round(en.pos_z * 65536.0)),
					"hp": en.hp,
				})
			var row := {
				"frame": frame_idx,
				"input": lr_mask,
				"cam_x": int(round(stage.camera_x)),
				"cam_y": int(round(stage.camera_y)),
				"p1": p1_dict,
				"enemies": enemies_arr,
			}
			out_file.store_line(JSON.stringify(row))
			frame_idx += 1

	out_file.close()
	in_file.close()
	stage.free()
	print("run_trace: wrote %d frames to %s" % [frame_idx, out_abs])
	quit(0)
