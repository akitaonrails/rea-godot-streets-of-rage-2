class_name WorldProp
extends Node2D
## Destructible Streets of Rage 2 stage prop (oil drum, phone booth, barrier, bar table)
## spawned from stage_meta.json props and dropping its ROM 0x1F0CEE contained item on break.

const DROP_TABLE: Dictionary = {
	0: {"slug": "money_bag", "is_weapon": false, "value": 1000},
	1: {"slug": "gold_bar", "is_weapon": false, "value": 5000},
	2: {"slug": "apple", "is_weapon": false, "value": 32},
	3: {"slug": "chicken", "is_weapon": false, "value": 104},
	4: {"slug": "knife", "is_weapon": true, "value": 16},
	5: {"slug": "pipe", "is_weapon": true, "value": 24},
	6: {"slug": "extra_life", "is_weapon": false, "value": 1},
	8: {"slug": "apple", "is_weapon": false, "value": 32},
	9: {"slug": "chicken", "is_weapon": false, "value": 104},
}

var rom_oid: String = "0x4C"
var pos_x: float = 0.0
var pos_z: float = 168.0
var hp: int = 2
var drop_id: int = 2
var flash_frames: int = 0
var broken: bool = false

signal prop_broken(prop: WorldProp, drop_info: Dictionary)


func init_prop(oid_hex: String, x: float, z: float, p_drop_id: int) -> void:
	rom_oid = oid_hex
	pos_x = x
	pos_z = z
	drop_id = p_drop_id
	hp = 2
	broken = false
	position = Vector2(roundf(pos_x), roundf(pos_z))
	z_index = FixedMath.depth_to_z_index(pos_z)
	queue_redraw()


func step_prop() -> void:
	if flash_frames > 0:
		flash_frames -= 1
		queue_redraw()


func take_hit() -> bool:
	if broken:
		return false
	hp -= 1
	flash_frames = 6
	queue_redraw()
	if hp <= 0:
		broken = true
		var drop: Dictionary = DROP_TABLE.get(drop_id % 10, DROP_TABLE[2])
		prop_broken.emit(self, drop)
		queue_free()
		return true
	return true


func _draw() -> void:
	# Crisp Mega Drive pixel-art oil drum / phone booth / crate representation
	var base_col := Color(0.85, 0.25, 0.18, 1.0) if rom_oid == "0x4C" else Color(0.22, 0.55, 0.85, 1.0)
	if flash_frames > 0:
		base_col = Color(1.0, 1.0, 1.0, 1.0)
	# Shadow
	draw_rect(Rect2(-12, -2, 24, 5), Color(0, 0, 0, 0.45))
	# Body
	draw_rect(Rect2(-10, -32, 20, 32), Color(0.1, 0.1, 0.14, 1.0))
	draw_rect(Rect2(-9, -31, 18, 30), base_col)
	# Metallic bands / glass highlight
	draw_rect(Rect2(-9, -22, 18, 3), Color(0.95, 0.88, 0.3, 1.0))
	draw_rect(Rect2(-9, -11, 18, 3), Color(0.95, 0.88, 0.3, 1.0))
	draw_rect(Rect2(-7, -30, 3, 28), Color(1.0, 1.0, 1.0, 0.3))
