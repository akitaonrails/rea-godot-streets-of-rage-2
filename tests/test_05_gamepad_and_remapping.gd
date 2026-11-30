extends Node
## Unit tests for Gamepad + Keyboard InputConfig, remapping, persistence, and Controls menu.


func test_input_config_defaults_and_rebind_persistence() -> bool:
	var cfg := InputConfig.new()
	cfg.reset_defaults()
	if not cfg.format_binding_display(1, "attack").contains("PAD A"):
		return false

	cfg.rebind_key(1, "attack", KEY_SPACE)
	cfg.rebind_joy_button(1, "attack", JOY_BUTTON_RIGHT_SHOULDER)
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
