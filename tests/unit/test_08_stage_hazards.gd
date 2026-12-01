extends Node
## Regression tests for Parity Pass C:
## - Stage 6 Area 0 beach wind drift
## - Stage 7 Area 0 munitions factory conveyor belt push
## - Stage 4/7/8 elevator vertical Plane B parallax scroll


func test_stage7_conveyor_belt_pushes_grounded_fighters() -> bool:
	var stg := StageController.new()
	stg.manual_step_only = true
	stg.session = GameSession.new()
	add_child(stg)
	stg.load_stage_area(7, 0)
	stg.active_enemies.clear()
	stg.next_wave_queue.clear()
	stg.p1.pos_x = 120.0
	stg.test_input_p1 = 0

	var start_x := stg.p1.pos_x
	for _f in range(20):
		stg.step_simulation_frame()

	if stg.p1.pos_x <= start_x + 10.0:
		printerr("Expected Stage 7 Area 0 conveyor to push grounded player rightward (%.2f -> %.2f)" % [start_x, stg.p1.pos_x])
		stg.free()
		return false

	stg.free()
	return true


func test_stage6_beach_wind_drift() -> bool:
	var stg := StageController.new()
	stg.manual_step_only = true
	stg.session = GameSession.new()
	add_child(stg)
	stg.load_stage_area(6, 0)
	stg.active_enemies.clear()
	stg.next_wave_queue.clear()
	stg.p1.pos_x = 160.0
	stg.test_input_p1 = 0

	var start_x := stg.p1.pos_x
	for _f in range(20):
		stg.step_simulation_frame()

	if stg.p1.pos_x >= start_x - 3.0:
		printerr("Expected Stage 6 Area 0 beach wind to drift grounded player leftward (%.2f -> %.2f)" % [start_x, stg.p1.pos_x])
		stg.free()
		return false

	stg.free()
	return true


func test_elevator_vertical_parallax_scroll() -> bool:
	var stg := StageController.new()
	stg.manual_step_only = true
	stg.session = GameSession.new()
	add_child(stg)
	stg.load_stage_area(7, 1)
	stg.active_enemies.clear()
	stg.next_wave_queue.clear()
	stg.test_input_p1 = 0

	var y0 := stg._plane_b_root.position.y
	for _f in range(12):
		stg.step_simulation_frame()
	var y1 := stg._plane_b_root.position.y

	if y0 == y1:
		printerr("Expected Stage 7 Area 1 elevator Plane B to scroll vertically (y0=%.1f, y1=%.1f)" % [y0, y1])
		stg.free()
		return false

	stg.free()
	return true
