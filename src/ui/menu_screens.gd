class_name MenuScreens
extends RefCounted
## Authentic Sega Mega Drive UI screen builders for Streets of Rage 2.
##
## @rom 0x00118C (Arcade Mode Table: Title, Main Menu, Options, Char Select,
## Stage Clear, Ranking, Game Over, Ending) + In-Game Pause & Controls Config.


static func add_label(parent: Control, text: String, pos: Vector2, size_px: int = 10, col: Color = Color.WHITE) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.position = pos
	lbl.add_theme_font_size_override("font_size", size_px)
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 1))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 1)
	parent.add_child(lbl)
	return lbl


static func build_pause_overlay(ui_root: Control, is_paused: bool, pause_cursor: int) -> void:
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

	add_label(ui_root, "PAUSED", Vector2(126, 74), 14, Color(1.0, 0.9, 0.2))
	var opts := ["RESUME", "QUIT TO MENU"]
	for i in range(opts.size()):
		var sel := (i == pause_cursor)
		add_label(ui_root, ("> " if sel else "  ") + opts[i], Vector2(106, 102 + i * 18), 10, Color(1, 0.95, 0.3) if sel else Color(0.9, 0.92, 0.98))
	add_label(ui_root, "START: RESUME", Vector2(122, 142), 7, Color(0.65, 0.8, 1.0))


static func build_screen(gm: GameMain) -> void:
	var ui_root := gm.ui_root
	for c in ui_root.get_children():
		c.queue_free()
	if gm.session.mode in [GameSession.Mode.IN_GAME, GameSession.Mode.DUEL]:
		return

	var bg := ColorRect.new()
	bg.size = Vector2(320, 224)
	bg.color = Color(0.0, 0.0, 0.0, 1.0)
	ui_root.add_child(bg)

	match gm.session.mode:
		GameSession.Mode.TITLE:
			_build_title(ui_root)
		GameSession.Mode.MAIN_MENU:
			_build_main_menu(ui_root, gm.menu_cursor)
		GameSession.Mode.OPTIONS:
			_build_options(ui_root, gm)
		GameSession.Mode.CONTROLS:
			_build_controls(ui_root, gm)
		GameSession.Mode.CHAR_SELECT:
			_build_char_select(ui_root, gm.char_cursor_p1)
		GameSession.Mode.STAGE_CLEAR:
			_build_stage_clear(ui_root, gm.session)
		GameSession.Mode.RANKING:
			_build_ranking(ui_root, gm.session)
		GameSession.Mode.GAME_OVER:
			add_label(ui_root, "GAME OVER", Vector2(106, 86), 18, Color(1.0, 0.25, 0.2))
			add_label(ui_root, "FINAL SCORE: %06d" % gm.session.p1_score, Vector2(96, 122), 10)
			add_label(ui_root, "PRESS START / A FOR MAIN MENU", Vector2(64, 162), 9, Color(0.85, 0.9, 1.0))
		GameSession.Mode.ENDING:
			add_label(ui_root, "CONGRATULATIONS!", Vector2(78, 56), 15, Color(1.0, 0.92, 0.25))
			add_label(ui_root, "MR. X HAS BEEN DEFEATED!", Vector2(74, 92), 10, Color.WHITE)
			add_label(ui_root, "FINAL SCORE: %06d" % gm.session.p1_score, Vector2(94, 124), 11, Color(0.5, 1.0, 0.6))
			add_label(ui_root, "PRESS START / A FOR MAIN MENU", Vector2(64, 170), 9)


static func _build_title(ui_root: Control) -> void:
	var title_sp := Sprite2D.new()
	title_sp.centered = false
	title_sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	title_sp.texture = AssetRegistry.load_texture("res://assets/ui/menus/title_screen_authentic.png")
	ui_root.add_child(title_sp)
	add_label(ui_root, "PRESS START BUTTON", Vector2(88, 158), 11, Color(0.85, 0.92, 1.0))


static func _build_main_menu(ui_root: Control, cursor: int) -> void:
	var items := ["1 PLAYER", "2 PLAYERS", "DUEL", "OPTIONS", "RANKING"]
	for i in range(items.size()):
		var sel := (i == cursor)
		var col := Color(1.0, 0.92, 0.3) if sel else Color(0.75, 0.82, 1.0)
		add_label(ui_root, ("► " if sel else "  ") + items[i], Vector2(106, 78 + i * 20), 11, col)


static func _build_options(ui_root: Control, gm: GameMain) -> void:
	add_label(ui_root, "OPTIONS", Vector2(126, 28), 12, Color(0.85, 0.9, 1.0))
	var bgm_label := String(gm._bgm_list[gm.sound_test_idx]["title"]) if not gm._bgm_list.is_empty() else "NONE"
	var rows := [
		"PLAYERS       %02d" % gm.session.starting_lives,
		"LEVEL         %s" % GameMain.DIFF_NAMES[gm.session.difficulty_id],
		"CONTROLS      CONFIG",
		"BGM  %02d  %s" % [gm.sound_test_idx, bgm_label.substr(0, 16)],
		"EXIT",
	]
	for i in range(rows.size()):
		var sel := (i == gm.menu_cursor)
		var col := Color(1.0, 0.92, 0.25) if sel else Color(0.5, 0.58, 0.78)
		add_label(ui_root, ("> " if sel else "  ") + rows[i], Vector2(46, 62 + i * 22), 10, col)
	add_label(ui_root, "LEFT/RIGHT: CHANGE  |  A/ENTER: OPEN / PLAY", Vector2(26, 196), 8, Color(0.65, 0.75, 0.95))


static func _build_controls(ui_root: Control, gm: GameMain) -> void:
	add_label(ui_root, "CONTROLS CONFIG", Vector2(90, 10), 13, Color(1.0, 0.85, 0.15))
	add_label(ui_root, gm.input_config.get_connected_pad_label(gm.controls_player_tab), Vector2(22, 28), 7, Color(0.55, 0.95, 0.72))

	var tab_sel := (gm.menu_cursor == 0)
	add_label(
		ui_root,
		"%s PLAYER : < PLAYER %d >" % [">" if tab_sel else " ", gm.controls_player_tab],
		Vector2(22, 42), 9,
		Color(1.0, 0.95, 0.25) if tab_sel else Color(0.85, 0.92, 1.0)
	)
	for idx in range(InputConfig.ACTIONS.size()):
		var act := InputConfig.ACTIONS[idx]
		var sel := (gm.menu_cursor == idx + 1)
		var is_wait := (gm.awaiting_rebind_action == act)
		var val_txt := "PRESS KEY OR PAD BTN..." if is_wait else gm.input_config.format_binding_display(gm.controls_player_tab, act)
		var col := Color(1.0, 0.4, 0.25) if is_wait else (Color(1.0, 0.95, 0.25) if sel else Color.WHITE)
		add_label(ui_root, "%s %-13s : %s" % [">" if sel else " ", String(InputConfig.ACTION_LABELS[act]), val_txt], Vector2(22, 60 + idx * 14), 8, col)

	var rst_i := InputConfig.ACTIONS.size() + 1
	var bak_i := InputConfig.ACTIONS.size() + 2
	add_label(ui_root, "%s RESET DEFAULTS" % (">" if gm.menu_cursor == rst_i else " "), Vector2(22, 178), 8, Color(1.0, 0.95, 0.25) if gm.menu_cursor == rst_i else Color(0.95, 0.75, 0.55))
	add_label(ui_root, "%s BACK TO OPTIONS" % (">" if gm.menu_cursor == bak_i else " "), Vector2(166, 178), 8, Color(1.0, 0.95, 0.25) if gm.menu_cursor == bak_i else Color.WHITE)
	add_label(ui_root, "A/ENTER: REBIND KEY OR PAD  |  B/ESC: BACK", Vector2(28, 202), 7, Color(0.75, 0.85, 1.0))


static func _build_char_select(ui_root: Control, char_cursor_p1: int) -> void:
	var hdr := Sprite2D.new()
	hdr.centered = false
	hdr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	hdr.texture = AssetRegistry.load_texture("res://assets/ui/menus/select_player_header.png")
	ui_root.add_child(hdr)

	for i in range(GameMain.HERO_ORDER.size()):
		var slug := GameMain.HERO_ORDER[i]
		var sel := (i == char_cursor_p1)
		var x0 := 32 + i * 64
		add_label(ui_root, slug.to_upper(), Vector2(x0 + 16, 28), 8, Color(0.9, 0.95, 1.0) if sel else Color(0.65, 0.72, 0.88))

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

	var sel_slug := GameMain.HERO_ORDER[char_cursor_p1]
	var cdata := AssetRegistry.get_character(sel_slug)
	var ratings: Dictionary = cdata.get("stat_ratings", {})
	add_label(ui_root, sel_slug.to_upper(), Vector2(24, 114), 14, Color(1.0, 0.82, 0.15))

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
		var stars: int = clampi(int(stat_rows[si][1]), 1, 5)
		add_label(ui_root, "★".repeat(stars), Vector2(96, 134 + si * 16), 9, Color(1.0, 0.85, 0.15))
		add_label(ui_root, String(stat_rows[si][0]), Vector2(146, 134 + si * 16), 9, Color(0.85, 0.9, 1.0))


static func _build_stage_clear(ui_root: Control, session: GameSession) -> void:
	var b := session.compute_stage_clear_bonus()
	add_label(ui_root, "STAGE %d CLEAR" % session.current_stage, Vector2(96, 26), 14, Color(1.0, 0.88, 0.18))
	var v_sp := Sprite2D.new()
	v_sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	v_sp.position = Vector2(56, 134)
	var vm := AssetRegistry.get_sprite_manifest("characters", session.p1_char)
	for an in vm.get("animations", []):
		if int(an.get("anim_id", -1)) == RomProvenance.HERO_ANIM_VICTORY and not an.get("frames", []).is_empty():
			var vf: Dictionary = an["frames"][an["frames"].size() - 1]
			v_sp.texture = AssetRegistry.load_texture("res://assets/sprites/characters/%s/%s" % [session.p1_char, String(vf["file"])])
			break
	ui_root.add_child(v_sp)
	add_label(ui_root, "CLEAR BONUS", Vector2(104, 72), 10, Color(0.75, 0.85, 1.0))
	add_label(ui_root, "%06d" % int(b["clear_bonus"]), Vector2(216, 72), 10, Color(1.0, 0.92, 0.3))
	add_label(ui_root, "TIME BONUS", Vector2(104, 94), 10, Color(0.75, 0.85, 1.0))
	add_label(ui_root, "%06d" % int(b["time_bonus"]), Vector2(216, 94), 10, Color(1.0, 0.92, 0.3))
	add_label(ui_root, "LEVEL BONUS", Vector2(104, 116), 10, Color(0.75, 0.85, 1.0))
	add_label(ui_root, "%06d" % int(b["difficulty_bonus"]), Vector2(216, 116), 10, Color(1.0, 0.92, 0.3))
	add_label(ui_root, "TOTAL SCORE", Vector2(104, 146), 11, Color.WHITE)
	add_label(ui_root, "%06d" % session.p1_score, Vector2(210, 146), 11, Color(1.0, 0.95, 0.35))
	add_label(ui_root, "PRESS START FOR NEXT STAGE", Vector2(68, 192), 9, Color(0.75, 0.88, 1.0))


static func _build_ranking(ui_root: Control, session: GameSession) -> void:
	add_label(ui_root, "THE BEST 10 PLAYERS", Vector2(82, 14), 12, Color(1.0, 0.9, 0.2))
	for i in range(mini(10, session.high_scores.size())):
		var hs: Dictionary = session.high_scores[i]
		add_label(
			ui_root,
			"%2d.  %06d   RD %d   %-3s   %s" % [i + 1, int(hs["score"]), int(hs["round"]), String(hs["name"]), String(hs["char"])],
			Vector2(42, 40 + i * 16), 8,
			Color(1.0, 0.95, 0.4) if i == 0 else Color.WHITE
		)
