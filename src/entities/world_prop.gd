class_name WorldProp
extends Node2D
## Destructible Streets of Rage 2 stage prop (ROM Arcade Machine / Phone Booth 0x4C, etc.)
## rendered with real extracted ROM sprites (intact & damaged) and dropping ROM 0x1F0CEE items.

# @rom 0x1F00CE FCCA 18-byte object drop_id (low 7 bits; bit 7 = 2P-only container)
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

var rom_oid: String = "0x4C"
var pos_x: float = 0.0
var pos_z: float = 168.0
var hp: int = 2
var drop_id: int = 2
var solid_obstacle: bool = false
var flash_frames: int = 0
var broken: bool = false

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
	pos_z = z
	drop_id = p_drop_id
	solid_obstacle = is_solid
	hp = 2
	broken = false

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
		var ox := float(piv_x) if piv_x >= 0 else roundf(_tex_intact.get_width() * 0.5)
		var oy := float(piv_y) if piv_y >= 0 else float(_tex_intact.get_height())
		_sprite.position = Vector2(-ox, -oy)

	position = Vector2(roundf(pos_x), roundf(pos_z))
	z_index = FixedMath.depth_to_z_index(pos_z)
	queue_redraw()


func step_prop() -> void:
	if flash_frames > 0:
		flash_frames -= 1
		if _sprite != null:
			_sprite.modulate = Color(2.5, 2.5, 2.5, 1.0) if (flash_frames % 2 == 1) else Color.WHITE


func take_hit() -> bool:
	if broken:
		return false
	hp -= 1
	flash_frames = 8
	if _sprite != null:
		_sprite.modulate = Color(2.5, 2.5, 2.5, 1.0)
		if hp == 1 and _tex_damaged != null:
			_sprite.texture = _tex_damaged
	if hp <= 0:
		broken = true
		var drop: Dictionary = DROP_TABLE.get(drop_id % 10, DROP_TABLE[2])
		prop_broken.emit(self, drop)
		queue_free()
		return true
	return true


func _draw() -> void:
	# Ground shadow under real ROM sprite
	draw_rect(Rect2(-15, -3, 30, 6), Color(0, 0, 0, 0.45))
