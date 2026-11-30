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
	for c in ui_root.get_children():
		c.queue_free()
	if not is_paused:
		return
	var dim := ColorRect.new()
	dim.position = Vector2.ZERO
	dim.size = Vector2(320, 224)
	dim.color = Color(0.0, 0.0, 0.08, 0.62)
	ui_root.add_child(dim)

	var box := ColorRect.new()
	box.position = Vector2(88, 66)
	box.size = Vector2(144, 92)
	box.color = Color(0.04, 0.06, 0.16, 0.94)
	ui_root.add_child(box)

	var border := ReferenceRect.new()
	border.position = Vector2(88, 66)
	border.size = Vector2(144, 92)
	border.border_color = Color(1.0, 0.85, 0.25)
	border.border_width = 2.0
	border.editor_only = false
	ui_root.add_child(border)

	_add_lbl("PAUSED", Vector2(126, 74), 14, Color(1.0, 0.9, 0.2))
	var opts := ["RESUME", "QUIT TO MENU"]
	for i in range(opts.size()):
		var sel := (i == pause_cursor)
		_add_lbl(("> " if sel else "  ") + opts[i], Vector2(106, 102 + i * 18), 10, Color(1, 0.95, 0.3) if sel else Color(0.9, 0.92, 0.98))
	_add_lbl("START: RESUME", Vector2(122, 142), 7, Color(0.65, 0.8, 1.0))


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


func _add_lbl(text: String, pos: Vector2, size_px: int = 10, col: Color = Color.WHITE) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.position = pos
	lbl.add_theme_font_size_override("font_size", size_px)
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 1))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 1)
	ui_root.add_child(lbl)
	return lbl


func _rebuild_menu_ui() -> void:
	for c in ui_root.get_children():
		c.queue_free()

	if session.mode in [GameSession.Mode.IN_GAME, GameSession.Mode.DUEL]:
		return

	var bg := ColorRect.new()
	bg.size = Vector2(320, 224)
	bg.color = Color(0.0, 0.0, 0.0, 1.0)
	ui_root.add_child(bg)

	match session.mode:
		GameSession.Mode.TITLE:
			var title_sp := Sprite2D.new()
			title_sp.centered = false
			title_sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			title_sp.texture = AssetRegistry.load_texture("res://assets/ui/menus/title_screen_authentic.png")
			ui_root.add_child(title_sp)
			_add_lbl("PRESS START BUTTON", Vector2(88, 158), 11, Color(0.85, 0.92, 1.0))
		GameSession.Mode.MAIN_MENU:
			var items := ["1 PLAYER", "2 PLAYERS", "DUEL", "OPTIONS", "RANKING"]
			for i in range(items.size()):
				var sel := (i == menu_cursor)
				var prefix := "► " if sel else "  "
				var col := Color(1.0, 0.92, 0.3) if sel else Color(0.75, 0.82, 1.0)
				_add_lbl(prefix + items[i], Vector2(106, 78 + i * 20), 11, col)
		GameSession.Mode.OPTIONS:
			_add_lbl("OPTIONS", Vector2(126, 28), 12, Color(0.85, 0.9, 1.0))
			var bgm_label := String(_bgm_list[sound_test_idx]["title"]) if not _bgm_list.is_empty() else "NONE"
			var rows := [
				"PLAYERS       %02d" % session.starting_lives,
				"LEVEL         %s" % DIFF_NAMES[session.difficulty_id],
				"CONTROLS      CONFIG",
				"BGM  %02d  %s" % [sound_test_idx, bgm_label.substr(0, 16)],
				"EXIT",
			]
			for i in range(rows.size()):
				var sel := (i == menu_cursor)
				var col := Color(1.0, 0.92, 0.25) if sel else Color(0.5, 0.58, 0.78)
				_add_lbl(("> " if sel else "  ") + rows[i], Vector2(46, 62 + i * 22), 10, col)
			_add_lbl("LEFT/RIGHT: CHANGE  |  A/ENTER: OPEN / PLAY", Vector2(26, 196), 8, Color(0.65, 0.75, 0.95))
		GameSession.Mode.CONTROLS:
			_add_lbl("CONTROLS CONFIG", Vector2(90, 10), 13, Color(1.0, 0.85, 0.15))
			_add_lbl(input_config.get_connected_pad_label(controls_player_tab), Vector2(22, 28), 7, Color(0.55, 0.95, 0.72))

			var tab_sel := (menu_cursor == 0)
			_add_lbl(
				("%s PLAYER : < PLAYER %d >" % [">" if tab_sel else " ", controls_player_tab]),
				Vector2(22, 42),
				9,
				Color(1.0, 0.95, 0.25) if tab_sel else Color(0.85, 0.92, 1.0)
			)

			for idx in range(InputConfig.ACTIONS.size()):
				var act := InputConfig.ACTIONS[idx]
				var row_i := idx + 1
				var sel := (menu_cursor == row_i)
				var is_wait := (awaiting_rebind_action == act)
				var val_txt := "PRESS KEY OR PAD BTN..." if is_wait else input_config.format_binding_display(controls_player_tab, act)
				var col := Color(1.0, 0.4, 0.25) if is_wait else (Color(1.0, 0.95, 0.25) if sel else Color.WHITE)
				_add_lbl(
					"%s %-13s : %s" % [">" if sel else " ", String(InputConfig.ACTION_LABELS[act]), val_txt],
					Vector2(22, 60 + idx * 14),
					8,
					col
				)

			var rst_i := InputConfig.ACTIONS.size() + 1
			var bak_i := InputConfig.ACTIONS.size() + 2
			_add_lbl(("%s RESET DEFAULTS" % (">" if menu_cursor == rst_i else " ")), Vector2(22, 178), 8, Color(1.0, 0.95, 0.25) if menu_cursor == rst_i else Color(0.95, 0.75, 0.55))
			_add_lbl(("%s BACK TO OPTIONS" % (">" if menu_cursor == bak_i else " ")), Vector2(166, 178), 8, Color(1.0, 0.95, 0.25) if menu_cursor == bak_i else Color.WHITE)
			_add_lbl("A/ENTER: REBIND KEY OR PAD  |  B/ESC: BACK", Vector2(28, 202), 7, Color(0.75, 0.85, 1.0))
		GameSession.Mode.CHAR_SELECT:
			var hdr := Sprite2D.new()
			hdr.centered = false
			hdr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			hdr.texture = AssetRegistry.load_texture("res://assets/ui/menus/select_player_header.png")
			ui_root.add_child(hdr)

			for i in range(HERO_ORDER.size()):
				var slug := HERO_ORDER[i]
				var sel := (i == char_cursor_p1)
				var x0 := 32 + i * 64
				_add_lbl(slug.to_upper(), Vector2(x0 + 16, 28), 8, Color(0.9, 0.95, 1.0) if sel else Color(0.65, 0.72, 0.88))

				var port := Sprite2D.new()
				port.centered = false
				port.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
				port.position = Vector2(x0, 40)
				port.texture = AssetRegistry.load_texture("res://assets/ui/menus/portrait_%s.png" % slug)
				port.modulate = Color(1.0, 1.0, 1.0, 1.0) if sel else Color(0.45, 0.45, 0.5, 1.0)
				ui_root.add_child(port)

				if sel:
					var frame := ReferenceRect.new()
					frame.position = Vector2(x0, 40)
					frame.size = Vector2(64, 64)
					frame.border_color = Color(1.0, 1.0, 1.0)
					frame.border_width = 1.5
					frame.editor_only = false
					ui_root.add_child(frame)

			var sel_slug := HERO_ORDER[char_cursor_p1]
			var cdata := AssetRegistry.get_character(sel_slug)
			var ratings: Dictionary = cdata.get("stat_ratings", {})
			_add_lbl(sel_slug.to_upper(), Vector2(24, 114), 14, Color(1.0, 0.82, 0.15))

			var hero_sp := Sprite2D.new()
			hero_sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			hero_sp.position = Vector2(58, 178)
			var m := AssetRegistry.get_sprite_manifest("characters", sel_slug)
			var anims: Array = m.get("animations", [])
			if not anims.is_empty() and not anims[0]["frames"].is_empty():
				var f0: Dictionary = anims[0]["frames"][0]
				hero_sp.texture = AssetRegistry.load_texture("res://assets/sprites/characters/%s/%s" % [sel_slug, String(f0["file"])])
			ui_root.add_child(hero_sp)

			var stat_rows := [
				["POWER", int(ratings.get("power", 3))],
				["TECHNIQUE", int(ratings.get("technique", 3))],
				["SPEED", int(ratings.get("speed", 3))],
				["JUMP", int(ratings.get("jump", 3))],
				["STAMINA", int(ratings.get("stamina", 3))],
			]
			for si in range(stat_rows.size()):
				var sname: String = stat_rows[si][0]
				var stars: int = clampi(int(stat_rows[si][1]), 1, 5)
				_add_lbl("★".repeat(stars), Vector2(96, 134 + si * 16), 9, Color(1.0, 0.85, 0.15))
				_add_lbl(sname, Vector2(146, 134 + si * 16), 9, Color(0.85, 0.9, 1.0))
		GameSession.Mode.STAGE_CLEAR:
			var b := session.compute_stage_clear_bonus()
			_add_lbl("STAGE %d CLEAR" % session.current_stage, Vector2(96, 26), 14, Color(1.0, 0.88, 0.18))
			# Show hero in authentic ROM Victory pose (0x04) on the left!
			var v_sp := Sprite2D.new()
			v_sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			v_sp.position = Vector2(56, 134)
			var vm := AssetRegistry.get_sprite_manifest("characters", session.p1_char)
			for an in vm.get("animations", []):
				if int(an.get("anim_id", -1)) == 0x04 and not an.get("frames", []).is_empty():
					var vf: Dictionary = an["frames"][an["frames"].size() - 1]
					v_sp.texture = AssetRegistry.load_texture("res://assets/sprites/characters/%s/%s" % [session.p1_char, String(vf["file"])])
					break
			ui_root.add_child(v_sp)
			_add_lbl("CLEAR BONUS", Vector2(104, 72), 10, Color(0.75, 0.85, 1.0))
			_add_lbl("%06d" % int(b["clear_bonus"]), Vector2(216, 72), 10, Color(1.0, 0.92, 0.3))
			_add_lbl("TIME BONUS", Vector2(104, 94), 10, Color(0.75, 0.85, 1.0))
			_add_lbl("%06d" % int(b["time_bonus"]), Vector2(216, 94), 10, Color(1.0, 0.92, 0.3))
			_add_lbl("LEVEL BONUS", Vector2(104, 116), 10, Color(0.75, 0.85, 1.0))
			_add_lbl("%06d" % int(b["difficulty_bonus"]), Vector2(216, 116), 10, Color(1.0, 0.92, 0.3))
			_add_lbl("TOTAL SCORE", Vector2(104, 146), 11, Color.WHITE)
			_add_lbl("%06d" % session.p1_score, Vector2(210, 146), 11, Color(1.0, 0.95, 0.35))
			_add_lbl("PRESS START FOR NEXT STAGE", Vector2(68, 192), 9, Color(0.75, 0.88, 1.0))
		GameSession.Mode.RANKING:
			_add_lbl("THE BEST 10 PLAYERS", Vector2(82, 14), 12, Color(1.0, 0.9, 0.2))
			for i in range(mini(10, session.high_scores.size())):
				var hs: Dictionary = session.high_scores[i]
				_add_lbl(
					"%2d.  %06d   RD %d   %-3s   %s" % [i + 1, int(hs["score"]), int(hs["round"]), String(hs["name"]), String(hs["char"])],
					Vector2(42, 40 + i * 16),
					8,
					Color(1.0, 0.95, 0.4) if i == 0 else Color.WHITE
				)
		GameSession.Mode.GAME_OVER:
			_add_lbl("GAME OVER", Vector2(106, 86), 18, Color(1.0, 0.25, 0.2))
			_add_lbl("FINAL SCORE: %06d" % session.p1_score, Vector2(96, 122), 10)
			_add_lbl("PRESS START / A FOR MAIN MENU", Vector2(64, 162), 9, Color(0.85, 0.9, 1.0))
		GameSession.Mode.ENDING:
			_add_lbl("CONGRATULATIONS!", Vector2(78, 56), 15, Color(1.0, 0.92, 0.25))
			_add_lbl("MR. X HAS BEEN DEFEATED!", Vector2(74, 92), 10, Color.WHITE)
			_add_lbl("FINAL SCORE: %06d" % session.p1_score, Vector2(94, 124), 11, Color(0.5, 1.0, 0.6))
			_add_lbl("PRESS START / A FOR MAIN MENU", Vector2(64, 170), 9)
