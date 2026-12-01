extends Node
## Unit tests for Gamepad + Keyboard InputConfig, remapping, persistence, and Controls menu.


func test_input_config_defaults_and_rebind_persistence() -> bool:
	var cfg := InputConfig.new()
	cfg.reset_defaults()
	if not cfg.format_binding_display(1, "attack").contains("PAD A"):
		return false

	cfg.rebind_key(1, "attack", KEY_SPACE, false)
	cfg.rebind_joy_button(1, "attack", JOY_BUTTON_RIGHT_SHOULDER, false)
	var tmp_path := "user://test_controls_roundtrip.json"
	if not cfg.save_to_disk(tmp_path):
		return false

	var cfg2 := InputConfig.new()
	cfg2.reset_defaults()
	if not cfg2.load_from_disk(tmp_path):
		return false

	var disp := cfg2.format_binding_display(1, "attack")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_path))
	return disp.contains("SPACE") and disp.contains("R1/RB")


func test_controls_menu_mode_renders_cleanly() -> bool:
	var gm := GameMain.new()
	add_child(gm)
	gm.enter_mode(GameSession.Mode.CONTROLS)
	var ok := (gm.session.mode == GameSession.Mode.CONTROLS) and (gm.ui_root.get_child_count() > 10)
	gm.free()
	return ok


func test_in_game_start_pause_toggle() -> bool:
	var gm := GameMain.new()
	add_child(gm)
	gm.enter_mode(GameSession.Mode.IN_GAME)
	gm.set_paused(true)
	var paused_ok := gm.is_paused and gm.stage_controller.manual_step_only and gm.ui_root.get_child_count() > 0
	gm.set_paused(false)
	var resumed_ok := (not gm.is_paused) and (not gm.stage_controller.manual_step_only)
	gm.free()
	return paused_ok and resumed_ok
