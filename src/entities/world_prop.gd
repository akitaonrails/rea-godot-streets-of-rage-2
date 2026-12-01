class_name WorldProp
extends Node2D
## Destructible Streets of Rage 2 stage prop ($FCCA, @rom 0x010C28..0x010D5E).
##
## Hardware behavior (@rom 0x010C38..0x010D58):
##   - Breaks immediately on 1 single hit (`hp = 1`), spawning its contained pickup item!
##   - Transitions to `anim = 0x02` (`_tex_damaged`), launches in a 40-frame (`$28`)
##     blinking parabolic debris arc (`vel_y = +2.0`, `vel_x = ±1.0`, `gravity = 0.25`,
##     `0.5x` ground bounce), and frees itself when `debris_timer` expires.

const DROP_TABLE: Dictionary = {
	0: {"slug": "knife", "is_weapon": true, "value": 16},
	1: {"slug": "pipe", "is_weapon": true, "value": 24},
	2: {"slug": "pipe", "is_weapon": true, "value": 24},
	3: {"slug": "katana", "is_weapon": true, "value": 28},
	4: {"slug": "kunai", "is_weapon": true, "value": 18},
	5: {"slug": "money_bag", "is_weapon": false, "value": 1000},
	6: {"slug": "gold_bar", "is_weapon": false, "value": 5000},
	7: {"slug": "extra_life", "is_weapon": false, "value": 1},
	8: {"slug": "apple", "is_weapon": false, "value": 32},
	9: {"slug": "chicken", "is_weapon": false, "value": 104},
}

const DEBRIS_GRAVITY_PX: float = 0.25

var rom_oid: String = "0x4C"
var pos_x: float = 0.0
var pos_y: float = 0.0
var pos_z: float = 168.0
var vel_x: float = 0.0
var vel_y: float = 0.0
var hp: int = 1
var drop_id: int = 2
var solid_obstacle: bool = false
var broken: bool = false
var debris_timer: int = 0
var _piv_x: float = 16.0
var _piv_y: float = 48.0

var _sprite: Sprite2D
var _tex_intact: Texture2D
var _tex_damaged: Texture2D

signal prop_broken(prop: WorldProp, drop_info: Dictionary)


func init_prop(
	oid_hex: String,
	x: float,
	z: float,
	p_drop_id: int,
	spr_intact: String = "",
	spr_dmg: String = "",
	piv_x: int = -1,
	piv_y: int = -1,
	is_solid: bool = false
) -> void:
	rom_oid = oid_hex
	pos_x = x
	pos_y = 0.0
	pos_z = z
	drop_id = p_drop_id
	solid_obstacle = is_solid
	hp = 1
	broken = false
	debris_timer = 0

	var intact_res := ("res://" + spr_intact) if spr_intact != "" else "res://assets/sprites/props/prop_phone_booth.png"
	var dmg_res := ("res://" + spr_dmg) if spr_dmg != "" else ("res://assets/sprites/props/prop_phone_booth_dmg.png" if spr_intact == "" else "")
	_tex_intact = AssetRegistry.load_texture(intact_res)
	_tex_damaged = AssetRegistry.load_texture(dmg_res) if dmg_res != "" else null
	if _sprite == null:
		_sprite = Sprite2D.new()
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_sprite.centered = false
		add_child(_sprite)
	_sprite.texture = _tex_intact
	if _tex_intact != null:
		_piv_x = float(piv_x) if piv_x >= 0 else roundf(_tex_intact.get_width() * 0.5)
		_piv_y = float(piv_y) if piv_y >= 0 else float(_tex_intact.get_height())
		_sprite.position = Vector2(-_piv_x, -_piv_y)

	position = Vector2(roundf(pos_x), roundf(pos_z))
	z_index = FixedMath.depth_to_z_index(pos_z)
	queue_redraw()


func step_prop() -> void:
	if not broken:
		return
	# @rom 0x010D14..0x010D5E: 40-frame blinking parabolic debris arc with 0.5x bounce
	debris_timer -= 1
	if debris_timer <= 0:
		queue_free()
		return
	pos_x += vel_x
	pos_y += vel_y
	vel_y -= DEBRIS_GRAVITY_PX
	if pos_y <= 0.0:
		pos_y = 0.0
		vel_y = absf(vel_y) * 0.5
		vel_x *= 0.5
	position = Vector2(roundf(pos_x), roundf(pos_z))
	if _sprite != null:
		_sprite.position = Vector2(-_piv_x, -_piv_y - roundf(pos_y))
		_sprite.visible = (debris_timer % 2) == 0


func take_hit(attacker_x: float = -99999.0) -> bool:
	if broken:
		return false
	hp = 0
	broken = true
	debris_timer = 40 # @rom 0x010C70: move.w #$28, $72(a2)
	vel_y = 2.0       # @rom 0x010C7C: move.l #$fffe0000, $2e(a2)
	vel_x = -1.0 if (attacker_x > -90000.0 and attacker_x > pos_x) else 1.0
	if _sprite != null and _tex_damaged != null:
		_sprite.texture = _tex_damaged
		_piv_x = roundf(_tex_damaged.get_width() * 0.5)
		_piv_y = float(_tex_damaged.get_height())
		_sprite.position = Vector2(-_piv_x, -_piv_y)
	queue_redraw()
	var drop: Dictionary = DROP_TABLE.get(drop_id % 10, DROP_TABLE[2])
	prop_broken.emit(self, drop)
	return true


func _draw() -> void:
	if not broken:
		draw_rect(Rect2(-15, -3, 30, 6), Color(0, 0, 0, 0.45))
