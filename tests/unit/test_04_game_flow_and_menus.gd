extends Node
## Tests full arcade menu state machine, Stage Clear bonus calculation, extra-life thresholds,
## and high-score ranking seeded from ROM 0x000360 (Milestone 7).


func test_game_session_extra_life_and_stage_clear_bonus() -> bool:
	var gs := GameSession.new()
	gs.start_new_campaign(1, "axel")
	var initial_lives := gs.p1_lives
	var earned := gs.add_score(1, 20000)
	if not earned or gs.p1_lives != initial_lives + 1:
		return false
	gs.current_stage = 1
	gs.stage_timer_seconds = 50
	gs.difficulty_id = 2 # Normal -> 10,000 bonus
	var b := gs.compute_stage_clear_bonus()
	return int(b["clear_bonus"]) == 5000 and int(b["time_bonus"]) == 5000 and int(b["difficulty_bonus"]) == 10000 and int(b["total"]) == 20000


func test_game_main_transitions_across_all_modes() -> bool:
	var gm := GameMain.new()
	add_child(gm)
	for mode in [
		GameSession.Mode.TITLE,
		GameSession.Mode.MAIN_MENU,
		GameSession.Mode.OPTIONS,
		GameSession.Mode.CHAR_SELECT,
		GameSession.Mode.IN_GAME,
		GameSession.Mode.STAGE_CLEAR,
		GameSession.Mode.RANKING,
		GameSession.Mode.ENDING,
	]:
		gm.enter_mode(mode)
		if gm.session.mode != mode:
			gm.free()
			return false
	var has_yk := String(gm.session.high_scores[0]["name"]) == "Y.K"
	gm.free()
	return has_yk
