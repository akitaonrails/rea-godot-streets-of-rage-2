class_name ArcadeHUD
extends CanvasLayer
## Exact 320x224 Streets of Rage 2 Arcade HUD:
##   - 1UP / 2UP name, lives, score, yellow/red interpolated lifebars (104 max HP)
##   - Multi-layer Boss / Active Enemy lifebar (red -> yellow -> green -> blue -> purple + stars)
##   - 2-digit countdown timer at top center
##   - Flashing "GO!" advance arrow on wave clear

var _root_ctrl: Control
var _p1_name: Label
var _p1_score: Label
var _p1_lives: Label
var _p1_bar_bg: ColorRect
var _p1_bar_fill: ColorRect
var _p2_panel: Control
var _p2_name: Label
var _p2_score: Label
var _p2_lives: Label
var _p2_bar_fill: ColorRect
var _timer_lbl: Label
var _enemy_panel: Control
var _enemy_name: Label
var _enemy_bars_lbl: Label
var _enemy_bar_bg: ColorRect
var _enemy_bar_fill: ColorRect
var _go_label: Label
var _round_banner: Label
var _go_blink_ticks: int = 0
var _show_go: bool = false

const MULTI_BAR_COLORS: Array[Color] = [
	Color(0.95, 0.85, 0.15, 1.0), # Bar 0: Yellow (final bar)
	Color(0.20, 0.88, 0.25, 1.0), # Bar 1: Green
	Color(0.20, 0.55, 0.98, 1.0), # Bar 2: Blue
	Color(0.82, 0.25, 0.92, 1.0), # Bar 3: Purple
	Color(0.98, 0.45, 0.12, 1.0), # Bar 4: Orange/Extra
]


func _ready() -> void:
	layer = 10
	_build_hud()


func _make_label(text: String, pos: Vector2, font_size: int = 8, col: Color = Color.WHITE) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.position = pos
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 1)
	return lbl


func _build_hud() -> void:
	if _root_ctrl != null:
		return
	_root_ctrl = Control.new()
	_root_ctrl.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root_ctrl)

	# Top translucent strip for crisp arcade readability
	var top_strip := ColorRect.new()
	top_strip.position = Vector2(0, 0)
	top_strip.size = Vector2(320, 32)
	top_strip.color = Color(0.0, 0.0, 0.08, 0.45)
	_root_ctrl.add_child(top_strip)

	# Player 1 HUD (top-left)
	_p1_name = _make_label("AXEL", Vector2(8, 2), 8, Color(1.0, 0.95, 0.25))
	_root_ctrl.add_child(_p1_name)
	_p1_lives = _make_label("x3", Vector2(50, 2), 8, Color.WHITE)
	_root_ctrl.add_child(_p1_lives)
	_p1_score = _make_label("000000", Vector2(72, 2), 8, Color.WHITE)
	_root_ctrl.add_child(_p1_score)

	var p1_border := ColorRect.new()
	p1_border.position = Vector2(7, 13)
	p1_border.size = Vector2(106, 8)
	p1_border.color = Color.WHITE
	_root_ctrl.add_child(p1_border)

	_p1_bar_bg = ColorRect.new()
	_p1_bar_bg.position = Vector2(8, 14)
	_p1_bar_bg.size = Vector2(104, 6)
	_p1_bar_bg.color = Color(0.75, 0.08, 0.08, 1.0)
	_root_ctrl.add_child(_p1_bar_bg)

	_p1_bar_fill = ColorRect.new()
	_p1_bar_fill.position = Vector2(8, 14)
	_p1_bar_fill.size = Vector2(104, 6)
	_p1_bar_fill.color = Color(0.98, 0.88, 0.12, 1.0)
	_root_ctrl.add_child(_p1_bar_fill)

	# Timer (top-center)
	_timer_lbl = _make_label("99", Vector2(150, 4), 12, Color(1.0, 0.95, 0.35))
	_root_ctrl.add_child(_timer_lbl)

	# Player 2 HUD (top-right, hidden in 1P mode)
	_p2_panel = Control.new()
	_p2_panel.visible = false
	_root_ctrl.add_child(_p2_panel)
	_p2_name = _make_label("BLAZE", Vector2(204, 2), 8, Color(0.45, 0.9, 1.0))
	_p2_panel.add_child(_p2_name)
	_p2_lives = _make_label("x3", Vector2(246, 2), 8, Color.WHITE)
	_p2_panel.add_child(_p2_lives)
	_p2_score = _make_label("000000", Vector2(266, 2), 8, Color.WHITE)
	_p2_panel.add_child(_p2_score)
	var p2_border := ColorRect.new()
	p2_border.position = Vector2(203, 13)
	p2_border.size = Vector2(106, 8)
	p2_border.color = Color.WHITE
	_p2_panel.add_child(p2_border)
	var p2_bg := ColorRect.new()
	p2_bg.position = Vector2(204, 14)
	p2_bg.size = Vector2(104, 6)
	p2_bg.color = Color(0.75, 0.08, 0.08, 1.0)
	_p2_panel.add_child(p2_bg)
	_p2_bar_fill = ColorRect.new()
	_p2_bar_fill.position = Vector2(204, 14)
	_p2_bar_fill.size = Vector2(104, 6)
	_p2_bar_fill.color = Color(0.98, 0.88, 0.12, 1.0)
	_p2_panel.add_child(_p2_bar_fill)

	# Active Enemy / Boss HUD Bar (below P1 bar)
	_enemy_panel = Control.new()
	_enemy_panel.visible = false
	_root_ctrl.add_child(_enemy_panel)
	_enemy_name = _make_label("GALSIA", Vector2(8, 22), 7, Color(1.0, 0.85, 0.85))
	_enemy_panel.add_child(_enemy_name)
	_enemy_bars_lbl = _make_label("", Vector2(68, 22), 7, Color(1.0, 0.9, 0.2))
	_enemy_panel.add_child(_enemy_bars_lbl)
	_enemy_bar_bg = ColorRect.new()
	_enemy_bar_bg.position = Vector2(8, 31)
	_enemy_bar_bg.size = Vector2(104, 5)
	_enemy_bar_bg.color = Color(0.55, 0.05, 0.05, 1.0)
	_enemy_panel.add_child(_enemy_bar_bg)
	_enemy_bar_fill = ColorRect.new()
	_enemy_bar_fill.position = Vector2(8, 31)
	_enemy_bar_fill.size = Vector2(104, 5)
	_enemy_bar_fill.color = Color(0.95, 0.85, 0.15, 1.0)
	_enemy_panel.add_child(_enemy_bar_fill)

	# Flashing GO! advance arrow (right side)
	_go_label = _make_label("GO! >>>", Vector2(246, 48), 11, Color(1.0, 0.92, 0.15))
	_go_label.visible = false
	_root_ctrl.add_child(_go_label)

	# Center Round Banner
	_round_banner = _make_label("", Vector2(76, 92), 12, Color(1.0, 0.95, 0.3))
	_round_banner.visible = false
	_root_ctrl.add_child(_round_banner)


func update_hud(session: GameSession, p1: PlayerFighter, p2: PlayerFighter, active_enemy: EnemyFighter, show_go: bool, banner_text: String = "") -> void:
	if _root_ctrl == null:
		_build_hud()

	if p1 != null:
		_p1_name.text = p1.char_slug.to_upper()
		_p1_lives.text = "x%d" % maxi(0, session.p1_lives)
		_p1_score.text = "%06d" % session.p1_score
		_p1_bar_fill.size.x = clampf(p1.display_hp, 0.0, 104.0)

	if p2 != null and session.num_players == 2:
		_p2_panel.visible = true
		_p2_name.text = p2.char_slug.to_upper()
		_p2_lives.text = "x%d" % maxi(0, session.p2_lives)
		_p2_score.text = "%06d" % session.p2_score
		_p2_bar_fill.size.x = clampf(p2.display_hp, 0.0, 104.0)
	else:
		_p2_panel.visible = false

	_timer_lbl.text = "%02d" % clampi(session.stage_timer_seconds, 0, 99)

	if active_enemy != null and is_instance_valid(active_enemy) and active_enemy.hp > 0:
		_enemy_panel.visible = true
		_enemy_name.text = active_enemy.hud_name
		var cur_hp := maxi(0, int(roundf(active_enemy.display_hp)))
		var full_bars := int((cur_hp - 1) / 104) if cur_hp > 0 else 0
		var bar_rem := cur_hp - full_bars * 104
		_enemy_bar_fill.size.x = clampf(float(bar_rem), 0.0, 104.0)
		_enemy_bar_fill.color = MULTI_BAR_COLORS[mini(full_bars, MULTI_BAR_COLORS.size() - 1)]
		_enemy_bar_bg.color = MULTI_BAR_COLORS[mini(full_bars - 1, MULTI_BAR_COLORS.size() - 1)] if full_bars > 0 else Color(0.55, 0.05, 0.05, 1.0)
		_enemy_bars_lbl.text = ("*" .repeat(mini(full_bars, 4))) if full_bars > 0 else ""
	else:
		_enemy_panel.visible = false

	_show_go = show_go
	if _show_go:
		_go_blink_ticks += 1
		_go_label.visible = ((_go_blink_ticks / 12) % 2) == 0
	else:
		_go_blink_ticks = 0
		_go_label.visible = false

	_round_banner.visible = banner_text != ""
	_round_banner.text = banner_text
