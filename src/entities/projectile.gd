class_name Projectile
extends Node2D
## 2.5D flying projectile for thrown weapons (Knife, Kunai, Pipe, Katana)
## and enemy/boss attacks (Mr. X bullets, Jack knives, Big Ben fire, Particle laser).

var kind: String = "knife"
var pos_x: float = 0.0
var pos_y: float = 44.0
var pos_z: float = 176.0
var vel_x: float = 5.0
var damage: int = 20
var knockdown: bool = true
var from_player: bool = true
var owner_player_idx: int = 1
var ttl_frames: int = 90
var _sprite: Sprite2D


func init_projectile(
	p_kind: String,
	x: float,
	y: float,
	z: float,
	dir: int,
	speed: float,
	dmg: int,
	kd: bool,
	is_player_owned: bool,
	p_idx: int = 1
) -> void:
	kind = p_kind
	pos_x = x
	pos_y = y
	pos_z = z
	vel_x = float(dir) * speed
	damage = dmg
	knockdown = kd
	from_player = is_player_owned
	owner_player_idx = p_idx
	ttl_frames = 45 if p_kind == "fire" else 90

	if p_kind in ["knife", "kunai", "pipe", "katana"]:
		_sprite = Sprite2D.new()
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_sprite.texture = AssetRegistry.load_texture("res://assets/sprites/weapons/%s.png" % p_kind)
		_sprite.flip_h = (dir < 0)
		add_child(_sprite)
	_sync_pos()


func step_projectile(cam_min_x: float, cam_max_x: float) -> bool:
	pos_x += vel_x
	ttl_frames -= 1
	if _sprite != null and kind in ["knife", "kunai"]:
		_sprite.rotation += 0.38 * signf(vel_x)
	_sync_pos()
	if _sprite == null:
		queue_redraw()
	if ttl_frames <= 0 or pos_x < cam_min_x - 48.0 or pos_x > cam_max_x + 48.0:
		queue_free()
		return false
	return true


func _sync_pos() -> void:
	position = Vector2(roundf(pos_x), roundf(pos_z - pos_y))
	z_index = FixedMath.depth_to_z_index(pos_z) + 2


func _draw() -> void:
	if _sprite != null:
		return
	match kind:
		"bullet":
			draw_rect(Rect2(-4, -1, 8, 2), Color(1.0, 0.95, 0.35, 1.0))
		"laser":
			draw_rect(Rect2(-14, -2, 28, 4), Color(0.35, 0.95, 1.0, 1.0))
		"fire":
			draw_circle(Vector2.ZERO, 7.0, Color(1.0, 0.45, 0.1, 0.9))
			draw_circle(Vector2.ZERO, 4.0, Color(1.0, 0.92, 0.3, 0.95))
		_:
			draw_rect(Rect2(-3, -2, 6, 4), Color.WHITE)
