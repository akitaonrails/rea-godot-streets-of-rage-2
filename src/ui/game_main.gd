class_name GameMain
extends Node
## Master Streets of Rage 2 Arcade Shell (ROM Mode Table 0x00118C):
##   TITLE -> MAIN MENU (1P / 2P / DUEL / OPTIONS + SOUND TEST / RANKING)
##   -> CHAR SELECT (MAX / AXEL / BLAZE / SKATE with live ROM sprites & stat bars)
##   -> GAMEPLAY (Rounds 1..8) -> STAGE CLEAR BONUS TALLY -> ENDING / GAME OVER / RANKING.

const HERO_ORDER: Array[String] = ["max", "axel", "blaze", "skate"]
const DIFF_NAMES: Array[String] = ["VERY EASY", "EASY", "NORMAL", "HARD", "HARDEST", "MANIA"]

var session: GameSession = GameSession.new()
var sound_driver: SoundDriver
var stage_controller: StageController
var ui_layer: CanvasLayer
var ui_root: Control

var menu_cursor: int = 0
var char_cursor_p1: int = 1 # Default Axel
var char_cursor_p2: int = 2 # Default Blaze
var sound_test_idx: int = 0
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
	_input_cooldown = 10

	# Clean up stage if leaving gameplay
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
	stage_controller.sound_driver = sound_driver
	stage_controller.stage_completed.connect(_on_stage_completed)
	stage_controller.all_players_ko.connect(func() -> void: enter_mode(GameSession.Mode.GAME_OVER))
	add_child(stage_controller)
	stage_controller.load_stage_area(session.current_stage, 0)


func _on_stage_completed(_stg: int) -> void:
	var bonus := session.compute_stage_clear_bonus()
	session.add_score(1, int(bonus["total"]))
	enter_mode(GameSession.Mode.STAGE_CLEAR)


func _physics_process(_delta: float) -> void:
	if _input_cooldown > 0:
		_input_cooldown -= 1
		return
	if session.mode in [GameSession.Mode.IN_GAME, GameSession.Mode.DUEL]:
		if Input.is_key_pressed(KEY_ESCAPE):
			enter_mode(GameSession.Mode.MAIN_MENU)
		return
	_handle_menu_input()


func _pressed_up() -> bool: return Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_W)
func _pressed_down() -> bool: return Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S)
func _pressed_left() -> bool: return Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A)
func _pressed_right() -> bool: return Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D)
func _pressed_confirm() -> bool: return Input.is_key_pressed(KEY_ENTER) or Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_J) or Input.is_key_pressed(KEY_Z)
func _pressed_back() -> bool: return Input.is_key_pressed(KEY_ESCAPE) or Input.is_key_pressed(KEY_K) or Input.is_key_pressed(KEY_X)


func _handle_menu_input() -> void:
	match session.mode:
		GameSession.Mode.TITLE:
			if _pressed_confirm():
				sound_driver.play_sfx("menu_confirm")
				enter_mode(GameSession.Mode.MAIN_MENU)
		GameSession.Mode.MAIN_MENU:
			if _pressed_up():
				menu_cursor = (menu_cursor + 4) % 5
				sound_driver.play_sfx("menu_cursor")
				_input_cooldown = 10
				_rebuild_menu_ui()
			elif _pressed_down():
				menu_cursor = (menu_cursor + 1) % 5
				sound_driver.play_sfx("menu_cursor")
				_input_cooldown = 10
				_rebuild_menu_ui()
			elif _pressed_confirm():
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
			if _pressed_up():
				menu_cursor = (menu_cursor + 3) % 4
				sound_driver.play_sfx("menu_cursor")
				_input_cooldown = 10
				_rebuild_menu_ui()
			elif _pressed_down():
				menu_cursor = (menu_cursor + 1) % 4
				sound_driver.play_sfx("menu_cursor")
				_input_cooldown = 10
				_rebuild_menu_ui()
			elif _pressed_left() or _pressed_right():
				var delta := 1 if _pressed_right() else -1
				if menu_cursor == 0:
					session.starting_lives = clampi(session.starting_lives + delta, 1, 9)
				elif menu_cursor == 1:
					session.difficulty_id = (session.difficulty_id + delta + 6) % 6
				elif menu_cursor == 2 and not _bgm_list.is_empty():
					sound_test_idx = (sound_test_idx + delta + _bgm_list.size()) % _bgm_list.size()
				sound_driver.play_sfx("menu_cursor")
				_input_cooldown = 10
				_rebuild_menu_ui()
			elif _pressed_confirm():
				if menu_cursor == 2 and not _bgm_list.is_empty():
					sound_driver.play_bgm(String(_bgm_list[sound_test_idx]["slug"]), true)
					_input_cooldown = 12
				elif menu_cursor == 3:
					enter_mode(GameSession.Mode.MAIN_MENU)
			elif _pressed_back():
				enter_mode(GameSession.Mode.MAIN_MENU)
		GameSession.Mode.CHAR_SELECT:
			if _pressed_left():
				char_cursor_p1 = (char_cursor_p1 + 3) % 4
				sound_driver.play_sfx("menu_cursor")
				_input_cooldown = 10
				_rebuild_menu_ui()
			elif _pressed_right():
				char_cursor_p1 = (char_cursor_p1 + 1) % 4
				sound_driver.play_sfx("menu_cursor")
				_input_cooldown = 10
				_rebuild_menu_ui()
			elif _pressed_confirm():
				sound_driver.play_sfx("menu_confirm")
				var p1_slug := HERO_ORDER[char_cursor_p1]
				var p2_slug := HERO_ORDER[(char_cursor_p1 + 1) % 4]
				session.start_new_campaign(session.num_players, p1_slug, p2_slug, session.is_duel_mode)
				enter_mode(GameSession.Mode.DUEL if session.is_duel_mode else GameSession.Mode.IN_GAME)
			elif _pressed_back():
				enter_mode(GameSession.Mode.MAIN_MENU)
		GameSession.Mode.STAGE_CLEAR:
			if _pressed_confirm():
				if session.current_stage < 8:
					session.current_stage += 1
					session.current_area = 0
					enter_mode(GameSession.Mode.IN_GAME)
				else:
					session.record_high_score("P1 ", session.p1_score, session.p1_char)
					enter_mode(GameSession.Mode.ENDING)
		GameSession.Mode.GAME_OVER, GameSession.Mode.ENDING, GameSession.Mode.RANKING:
			if _pressed_confirm() or _pressed_back():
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
	bg.color = Color(0.04, 0.04, 0.14, 1.0)
	ui_root.add_child(bg)

	# Background city silhouette from Stage 1 Plane B for authentic arcade atmosphere
	var city := Sprite2D.new()
	city.centered = false
	city.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	city.texture = AssetRegistry.load_texture("res://assets/stages/stage_1/area_0/plane_b.png")
	city.modulate = Color(0.55, 0.55, 0.72, 0.85)
	ui_root.add_child(city)

	match session.mode:
		GameSession.Mode.TITLE:
			_add_lbl("STREETS OF RAGE 2", Vector2(46, 48), 18, Color(1.0, 0.85, 0.15))
			_add_lbl("1:1 GODOT REIMPLEMENTATION", Vector2(68, 76), 9, Color(0.75, 0.9, 1.0))
			_add_lbl("PRESS ENTER / J / Z TO START", Vector2(64, 148), 10, Color(1.0, 0.95, 0.3))
			_add_lbl("ROM: GM MK-1054 -00  |  60 HZ  |  320x224", Vector2(44, 198), 8, Color(0.7, 0.75, 0.85))
		GameSession.Mode.MAIN_MENU:
			_add_lbl("STREETS OF RAGE 2", Vector2(56, 26), 16, Color(1.0, 0.85, 0.15))
			var items := ["1 PLAYER", "2 PLAYERS", "DUEL", "OPTIONS", "RANKING"]
			for i in range(items.size()):
				var sel := (i == menu_cursor)
				var prefix := "> " if sel else "  "
				_add_lbl(prefix + items[i], Vector2(106, 74 + i * 22), 11, Color(1.0, 0.95, 0.25) if sel else Color.WHITE)
		GameSession.Mode.OPTIONS:
			_add_lbl("OPTIONS", Vector2(124, 22), 14, Color(1.0, 0.85, 0.15))
			var bgm_label := String(_bgm_list[sound_test_idx]["title"]) if not _bgm_list.is_empty() else "NONE"
			var rows := [
				"PLAYERS (LIVES) : %d" % session.starting_lives,
				"DIFFICULTY      : %s" % DIFF_NAMES[session.difficulty_id],
				"SOUND TEST [%02d] : %s" % [sound_test_idx, bgm_label.substr(0, 18)],
				"EXIT TO MENU",
			]
			for i in range(rows.size()):
				var sel := (i == menu_cursor)
				_add_lbl(("> " if sel else "  ") + rows[i], Vector2(28, 68 + i * 26), 9, Color(1.0, 0.95, 0.25) if sel else Color.WHITE)
			_add_lbl("LEFT/RIGHT: CHANGE  |  ENTER: PLAY BGM / EXIT", Vector2(24, 196), 8, Color(0.75, 0.85, 1.0))
		GameSession.Mode.CHAR_SELECT:
			_add_lbl("SELECT PLAYER", Vector2(102, 14), 13, Color(1.0, 0.9, 0.2))
			for i in range(HERO_ORDER.size()):
				var slug := HERO_ORDER[i]
				var sel := (i == char_cursor_p1)
				var x0 := 14 + i * 74
				var box := ColorRect.new()
				box.position = Vector2(x0, 40)
				box.size = Vector2(68, 92)
				box.color = Color(0.25, 0.18, 0.05, 0.85) if sel else Color(0.06, 0.08, 0.18, 0.75)
				ui_root.add_child(box)

				var sp := Sprite2D.new()
				sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
				sp.position = Vector2(x0 + 34, 92)
				var m := AssetRegistry.get_sprite_manifest("characters", slug)
				var anims: Array = m.get("animations", [])
				if not anims.is_empty() and not anims[0]["frames"].is_empty():
					var f0: Dictionary = anims[0]["frames"][0]
					sp.texture = AssetRegistry.load_texture("res://assets/sprites/characters/%s/%s" % [slug, String(f0["file"])])
				ui_root.add_child(sp)
				_add_lbl(slug.to_upper(), Vector2(x0 + 14, 118), 9, Color(1.0, 0.95, 0.2) if sel else Color.WHITE)

			var cdata := AssetRegistry.get_character(HERO_ORDER[char_cursor_p1])
			var ratings: Dictionary = cdata.get("stat_ratings", {})
			_add_lbl(
				"%s  |  PWR:%s  SPD:%s  JMP:%s  STM:%s" % [
					String(cdata.get("full_name", "")),
					"*" .repeat(int(ratings.get("power", 3))),
					"*" .repeat(int(ratings.get("speed", 3))),
					"*" .repeat(int(ratings.get("jump", 3))),
					"*" .repeat(int(ratings.get("stamina", 3))),
				],
				Vector2(18, 152),
				8,
				Color(0.9, 0.95, 1.0)
			)
			_add_lbl("ARROWS/WASD: SELECT  |  ENTER/J/Z: FIGHT!", Vector2(36, 188), 8, Color(1.0, 0.9, 0.3))
		GameSession.Mode.STAGE_CLEAR:
			var b := session.compute_stage_clear_bonus()
			_add_lbl("ROUND %d CLEAR!" % session.current_stage, Vector2(96, 36), 14, Color(1.0, 0.9, 0.2))
			_add_lbl("CLEAR BONUS      : %06d PTS" % int(b["clear_bonus"]), Vector2(56, 78), 10)
			_add_lbl("TIME BONUS       : %06d PTS" % int(b["time_bonus"]), Vector2(56, 98), 10)
			_add_lbl("DIFFICULTY BONUS : %06d PTS" % int(b["difficulty_bonus"]), Vector2(56, 118), 10)
			_add_lbl("TOTAL SCORE      : %06d PTS" % session.p1_score, Vector2(56, 146), 11, Color(1.0, 0.95, 0.3))
			_add_lbl("PRESS ENTER FOR NEXT ROUND", Vector2(72, 184), 9, Color(0.8, 0.95, 1.0))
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
			_add_lbl("PRESS ENTER FOR MAIN MENU", Vector2(76, 162), 9, Color(0.85, 0.9, 1.0))
		GameSession.Mode.ENDING:
			_add_lbl("CONGRATULATIONS!", Vector2(78, 56), 15, Color(1.0, 0.92, 0.25))
			_add_lbl("MR. X HAS BEEN DEFEATED!", Vector2(74, 92), 10, Color.WHITE)
			_add_lbl("FINAL SCORE: %06d" % session.p1_score, Vector2(94, 124), 11, Color(0.5, 1.0, 0.6))
			_add_lbl("PRESS ENTER FOR MAIN MENU", Vector2(76, 170), 9)
