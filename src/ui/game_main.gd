class_name GameMain
extends Node
## Master Streets of Rage 2 Arcade Shell (ROM Mode Table 0x00118C):
##   TITLE -> MAIN MENU (1P / 2P / DUEL / OPTIONS [PLAYERS, DIFFICULTY, CONTROLS, SOUND TEST] / RANKING)
##   -> CHAR SELECT (MAX / AXEL / BLAZE / SKATE with live ROM sprites & stat bars)
##   -> GAMEPLAY (Rounds 1..8 & 2P Duel) -> STAGE CLEAR BONUS TALLY -> ENDING / GAME OVER / RANKING.
## Full simultaneous Keyboard + Gamepad support across all menus and gameplay.

const HERO_ORDER: Array[String] = ["max", "axel", "blaze", "skate"]
const DIFF_NAMES: Array[String] = ["VERY EASY", "EASY", "NORMAL", "HARD", "HARDEST", "MANIA"]

var session: GameSession = GameSession.new()
var input_config: InputConfig = InputConfig.new()
var sound_driver: SoundDriver
var stage_controller: StageController
var ui_layer: CanvasLayer
var ui_root: Control

var menu_cursor: int = 0
var char_cursor_p1: int = 1 # Default Axel
var char_cursor_p2: int = 2 # Default Blaze
var sound_test_idx: int = 0
var controls_player_tab: int = 1 # 1 or 2
var awaiting_rebind_action: String = "" # Non-empty while listening for a key or joypad button
var is_paused: bool = false
var pause_cursor: int = 0
var _prev_pause_btn: bool = false
var _prev_select_btn: bool = false
var _bgm_list: Array = []
var _input_cooldown: int = 0


func _ready() -> void:
	_ensure_ui()
	enter_mode(GameSession.Mode.TITLE)


func _ensure_ui() -> void:
	if ui_root != null:
		return
	sound_driver = SoundDriver.new()
	sound_driver.name = "SoundDriver"
	add_child(sound_driver)

	_bgm_list = AssetRegistry.get_audio_manifest().get("bgm", [])

	ui_layer = CanvasLayer.new()
	ui_layer.name = "MenuLayer"
	ui_layer.layer = 20
	add_child(ui_layer)

	ui_root = Control.new()
	ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui_layer.add_child(ui_root)


func enter_mode(new_mode: GameSession.Mode) -> void:
	_ensure_ui()
	session.mode = new_mode
	menu_cursor = 0
	awaiting_rebind_action = ""
	is_paused = false
	pause_cursor = 0
	_prev_pause_btn = false
	_prev_select_btn = false
	if sound_driver != null:
		sound_driver.set_bgm_paused(false)
	_input_cooldown = 12

	if new_mode != GameSession.Mode.IN_GAME and new_mode != GameSession.Mode.DUEL:
		if stage_controller != null:
			stage_controller.queue_free()
			stage_controller = null

	_rebuild_menu_ui()

	match new_mode:
		GameSession.Mode.TITLE, GameSession.Mode.MAIN_MENU:
			sound_driver.play_bgm("title_theme")
		GameSession.Mode.CHAR_SELECT:
			sound_driver.play_bgm("player_select")
		GameSession.Mode.STAGE_CLEAR:
			sound_driver.play_bgm("stage_clear", true)
		GameSession.Mode.GAME_OVER:
			sound_driver.play_bgm("game_over", true)
		GameSession.Mode.ENDING:
			sound_driver.play_bgm("good_end", true)
		GameSession.Mode.RANKING:
			sound_driver.play_bgm("ranking_theme")
		GameSession.Mode.IN_GAME, GameSession.Mode.DUEL:
			_launch_gameplay()


func _launch_gameplay() -> void:
	for c in ui_root.get_children():
		c.queue_free()
	if stage_controller != null:
		stage_controller.queue_free()
	stage_controller = StageController.new()
	stage_controller.name = "StageController"
	stage_controller.session = session
	stage_controller.input_config = input_config
	stage_controller.sound_driver = sound_driver
	stage_controller.stage_completed.connect(_on_stage_completed)
	stage_controller.all_players_ko.connect(func() -> void: enter_mode(GameSession.Mode.GAME_OVER))
	add_child(stage_controller)
	stage_controller.load_stage_area(session.current_stage, 0)


func _on_stage_completed(_stg: int) -> void:
	var bonus := session.compute_stage_clear_bonus()
	session.add_score(1, int(bonus["total"]))
	enter_mode(GameSession.Mode.STAGE_CLEAR)


func _input(event: InputEvent) -> void:
	if session.mode != GameSession.Mode.CONTROLS or awaiting_rebind_action == "":
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kev := event as InputEventKey
		if kev.keycode == KEY_ESCAPE:
			awaiting_rebind_action = ""
			_input_cooldown = 12
			_rebuild_menu_ui()
			return
		input_config.rebind_key(controls_player_tab, awaiting_rebind_action, kev.keycode)
		sound_driver.play_sfx("menu_confirm")
		awaiting_rebind_action = ""
		_input_cooldown = 14
		_rebuild_menu_ui()
		get_viewport().set_input_as_handled()
	elif event is InputEventJoypadButton and event.pressed:
		var jev := event as InputEventJoypadButton
		input_config.rebind_joy_button(controls_player_tab, awaiting_rebind_action, jev.button_index)
		sound_driver.play_sfx("menu_confirm")
		awaiting_rebind_action = ""
		_input_cooldown = 14
		_rebuild_menu_ui()
		get_viewport().set_input_as_handled()


func set_paused(paused: bool) -> void:
	if not (session.mode in [GameSession.Mode.IN_GAME, GameSession.Mode.DUEL]):
		return
	is_paused = paused
	pause_cursor = 0
	if stage_controller != null:
		stage_controller.manual_step_only = is_paused
	if sound_driver != null:
		sound_driver.set_bgm_paused(is_paused)
	sound_driver.play_sfx("menu_confirm")
	_rebuild_pause_overlay()


func _rebuild_pause_overlay() -> void:
	MenuScreens.build_pause_overlay(ui_root, is_paused, pause_cursor)


func _physics_process(_delta: float) -> void:
	if _input_cooldown > 0:
		_input_cooldown -= 1
		return
	if session.mode in [GameSession.Mode.IN_GAME, GameSession.Mode.DUEL]:
		var m1 := input_config.poll_player_mask(1)
		var m2 := input_config.poll_player_mask(2)
		var start_held := ((m1 | m2) & InputBuffer.BIT_START) != 0 or Input.is_key_pressed(KEY_ESCAPE)
		if start_held and not _prev_pause_btn:
			set_paused(not is_paused)
			_prev_pause_btn = true
			_input_cooldown = 12
			return
		_prev_pause_btn = start_held
		# Gamepad SELECT/BACK (JOY_BUTTON_BACK) or F8: skip ahead one sub-level (area -> next stage) for rapid testing!
		var select_held := _is_select_skip_held()
		if select_held and not _prev_select_btn and not is_paused and session.mode == GameSession.Mode.IN_GAME:
			skip_sub_level()
			_prev_select_btn = true
			_input_cooldown = 15
			return
		_prev_select_btn = select_held
		if is_paused:
			if (m1 & InputBuffer.BIT_UP) != 0 or (m1 & InputBuffer.BIT_DOWN) != 0:
				pause_cursor = 1 - pause_cursor
				sound_driver.play_sfx("menu_cursor")
				_input_cooldown = 10
				_rebuild_pause_overlay()
			elif (m1 & InputBuffer.BIT_B) != 0:
				if pause_cursor == 0:
					set_paused(false)
					_input_cooldown = 12
				else:
					enter_mode(GameSession.Mode.MAIN_MENU)
		return
	if awaiting_rebind_action != "":
		return
	_handle_menu_input()


func _is_select_skip_held() -> bool:
	if Input.is_key_pressed(KEY_F8):
		return true
	for joy_id in Input.get_connected_joypads():
		if Input.is_joy_button_pressed(joy_id, JOY_BUTTON_BACK):
			return true
	return false


func skip_sub_level() -> void:
	if stage_controller == null:
		return
	var manifest := AssetRegistry.get_stages_manifest()
	var stages: Array = manifest.get("stages", [])
	var cur_stg: int = stage_controller.stage_num
	var cur_area: int = stage_controller.area_idx
	var area_count: int = 1
	if cur_stg >= 1 and cur_stg <= stages.size():
		area_count = int(stages[cur_stg - 1].get("area_count", 1))
	if cur_area + 1 < area_count:
		stage_controller.load_stage_area(cur_stg, cur_area + 1)
	elif cur_stg < stages.size():
		session.current_stage = cur_stg + 1
		stage_controller.load_stage_area(session.current_stage, 0)
	else:
		session.current_stage = 1
		stage_controller.load_stage_area(1, 0)
	if sound_driver != null:
		sound_driver.play_sfx("menu_confirm")


func _poll_menu_mask() -> int:
	var mask := input_config.poll_player_mask(1)
	if Input.is_key_pressed(KEY_SPACE):
		mask |= InputBuffer.BIT_START
	return mask


func _is_back_pressed(mask: int) -> bool:
	return Input.is_key_pressed(KEY_ESCAPE) or (mask & InputBuffer.BIT_C) != 0


func _is_confirm_pressed(mask: int) -> bool:
	return (mask & (InputBuffer.BIT_START | InputBuffer.BIT_B)) != 0


func _handle_menu_input() -> void:
	var m := _poll_menu_mask()
	var up := (m & InputBuffer.BIT_UP) != 0
	var down := (m & InputBuffer.BIT_DOWN) != 0
	var left := (m & InputBuffer.BIT_LEFT) != 0
	var right := (m & InputBuffer.BIT_RIGHT) != 0
	var confirm := _is_confirm_pressed(m)
	var back := _is_back_pressed(m)

	match session.mode:
		GameSession.Mode.TITLE:
			if confirm:
				sound_driver.play_sfx("menu_confirm")
				enter_mode(GameSession.Mode.MAIN_MENU)
		GameSession.Mode.MAIN_MENU:
			if up:
				menu_cursor = (menu_cursor + 4) % 5
				sound_driver.play_sfx("menu_cursor")
				_input_cooldown = 10
				_rebuild_menu_ui()
			elif down:
				menu_cursor = (menu_cursor + 1) % 5
				sound_driver.play_sfx("menu_cursor")
				_input_cooldown = 10
				_rebuild_menu_ui()
			elif confirm:
				sound_driver.play_sfx("menu_confirm")
				match menu_cursor:
					0:
						session.num_players = 1
						session.is_duel_mode = false
						enter_mode(GameSession.Mode.CHAR_SELECT)
					1:
						session.num_players = 2
						session.is_duel_mode = false
						enter_mode(GameSession.Mode.CHAR_SELECT)
					2:
						session.num_players = 2
						session.is_duel_mode = true
						enter_mode(GameSession.Mode.CHAR_SELECT)
					3:
						enter_mode(GameSession.Mode.OPTIONS)
					4:
						enter_mode(GameSession.Mode.RANKING)
		GameSession.Mode.OPTIONS:
			if up:
				menu_cursor = (menu_cursor + 4) % 5
				sound_driver.play_sfx("menu_cursor")
				_input_cooldown = 10
				_rebuild_menu_ui()
			elif down:
				menu_cursor = (menu_cursor + 1) % 5
				sound_driver.play_sfx("menu_cursor")
				_input_cooldown = 10
				_rebuild_menu_ui()
			elif left or right:
				var delta := 1 if right else -1
				if menu_cursor == 0:
					session.starting_lives = clampi(session.starting_lives + delta, 1, 9)
				elif menu_cursor == 1:
					session.difficulty_id = (session.difficulty_id + delta + 6) % 6
				elif menu_cursor == 3 and not _bgm_list.is_empty():
					sound_test_idx = (sound_test_idx + delta + _bgm_list.size()) % _bgm_list.size()
				sound_driver.play_sfx("menu_cursor")
				_input_cooldown = 10
				_rebuild_menu_ui()
			elif confirm:
				if menu_cursor == 2:
					sound_driver.play_sfx("menu_confirm")
					enter_mode(GameSession.Mode.CONTROLS)
				elif menu_cursor == 3 and not _bgm_list.is_empty():
					sound_driver.play_bgm(String(_bgm_list[sound_test_idx]["slug"]), true)
					_input_cooldown = 12
				elif menu_cursor == 4:
					enter_mode(GameSession.Mode.MAIN_MENU)
			elif back:
				enter_mode(GameSession.Mode.MAIN_MENU)
		GameSession.Mode.CONTROLS:
			var total_rows := InputConfig.ACTIONS.size() + 3 # Player tab + 8 actions + Reset + Back
			if up:
				menu_cursor = (menu_cursor + total_rows - 1) % total_rows
				sound_driver.play_sfx("menu_cursor")
				_input_cooldown = 9
				_rebuild_menu_ui()
			elif down:
				menu_cursor = (menu_cursor + 1) % total_rows
				sound_driver.play_sfx("menu_cursor")
				_input_cooldown = 9
				_rebuild_menu_ui()
			elif (left or right) and menu_cursor == 0:
				controls_player_tab = 2 if controls_player_tab == 1 else 1
				sound_driver.play_sfx("menu_cursor")
				_input_cooldown = 10
				_rebuild_menu_ui()
			elif confirm:
				if menu_cursor == 0:
					controls_player_tab = 2 if controls_player_tab == 1 else 1
					sound_driver.play_sfx("menu_cursor")
					_input_cooldown = 10
					_rebuild_menu_ui()
				elif menu_cursor >= 1 and menu_cursor <= InputConfig.ACTIONS.size():
					awaiting_rebind_action = InputConfig.ACTIONS[menu_cursor - 1]
					sound_driver.play_sfx("menu_cursor")
					_input_cooldown = 12
					_rebuild_menu_ui()
				elif menu_cursor == InputConfig.ACTIONS.size() + 1:
					input_config.reset_defaults()
					input_config.save_to_disk()
					sound_driver.play_sfx("menu_confirm")
					_input_cooldown = 12
					_rebuild_menu_ui()
				else:
					enter_mode(GameSession.Mode.OPTIONS)
			elif back:
				enter_mode(GameSession.Mode.OPTIONS)
		GameSession.Mode.CHAR_SELECT:
			if left:
				char_cursor_p1 = (char_cursor_p1 + 3) % 4
				sound_driver.play_sfx("menu_cursor")
				_input_cooldown = 10
				_rebuild_menu_ui()
			elif right:
				char_cursor_p1 = (char_cursor_p1 + 1) % 4
				sound_driver.play_sfx("menu_cursor")
				_input_cooldown = 10
				_rebuild_menu_ui()
			elif confirm:
				sound_driver.play_sfx("menu_confirm")
				var p1_slug := HERO_ORDER[char_cursor_p1]
				var p2_slug := HERO_ORDER[(char_cursor_p1 + 1) % 4]
				session.start_new_campaign(session.num_players, p1_slug, p2_slug, session.is_duel_mode)
				enter_mode(GameSession.Mode.DUEL if session.is_duel_mode else GameSession.Mode.IN_GAME)
			elif back:
				enter_mode(GameSession.Mode.MAIN_MENU)
		GameSession.Mode.STAGE_CLEAR:
			if confirm:
				if session.current_stage < 8:
					session.current_stage += 1
					session.current_area = 0
					enter_mode(GameSession.Mode.IN_GAME)
				else:
					session.record_high_score("P1 ", session.p1_score, session.p1_char)
					enter_mode(GameSession.Mode.ENDING)
		GameSession.Mode.GAME_OVER, GameSession.Mode.ENDING, GameSession.Mode.RANKING:
			if confirm or back:
				enter_mode(GameSession.Mode.MAIN_MENU)


func _rebuild_menu_ui() -> void:
	MenuScreens.build_screen(self)
