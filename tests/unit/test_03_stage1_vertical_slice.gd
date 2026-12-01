extends Node
## Integration test for playable Round 1 vertical slice: loading, movement, wave spawn,
## Axel Grand Upper blitz combat, and all 4 heroes + 8 stages loading cleanly.


func test_round1_loads_spawns_waves_and_steps_combat() -> bool:
	var sc := StageController.new()
	sc.manual_step_only = true
	sc.session = GameSession.new()
	sc.session.start_new_campaign(1, "axel")
	add_child(sc)
	sc.load_stage_area(1, 0)

	if sc.p1 == null or sc.p1.char_slug != "axel":
		sc.queue_free()
		return false
	var start_x := sc.p1.pos_x

	# Walk right for 40 frames -> player advances & wave enemies spawn
	sc.test_input_p1 = InputBuffer.BIT_RIGHT
	for _i in range(40):
		sc.step_simulation_frame()

	var moved_ok := sc.p1.pos_x > start_x + 30.0
	var spawned_ok := sc.active_enemies.size() > 0

	# Move first enemy into Axel's melee range and execute Grand Upper (→ → B)
	var target: EnemyFighter = sc.active_enemies[0]
	var init_hp := target.hp
	target.pos_x = sc.p1.pos_x + 28.0
	target.pos_z = sc.p1.pos_z
	sc.test_input_p1 = 0
	sc.step_simulation_frame()
	sc.test_input_p1 = InputBuffer.BIT_RIGHT
	sc.step_simulation_frame()
	sc.test_input_p1 = 0
	sc.step_simulation_frame()
	sc.test_input_p1 = InputBuffer.BIT_RIGHT | InputBuffer.BIT_B
	for _i in range(15):
		sc.step_simulation_frame()
		sc.test_input_p1 = 0

	var hit_ok := target.hp < init_hp and sc.session.p1_score > 0
	sc.free()
	return moved_ok and spawned_ok and hit_ok


func test_all_four_heroes_and_all_eight_stages_load() -> bool:
	var sc := StageController.new()
	sc.manual_step_only = true
	sc.session = GameSession.new()
	add_child(sc)

	for hero in ["max", "axel", "blaze", "skate"]:
		sc.session.start_new_campaign(1, hero)
		sc.load_stage_area(1, 0)
		if sc.p1 == null or sc.p1.char_slug != hero or sc.p1.hp != 104:
			sc.free()
			return false

	for stg in range(1, 9):
		sc.load_stage_area(stg, 0)
		sc.step_simulation_frame()
		if sc.stage_num != stg or sc.stage_width_px < 320.0:
			sc.free()
			return false

	sc.free()
	return true
