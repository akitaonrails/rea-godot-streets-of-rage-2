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
var facing_right: bool = true
var _sprite: Sprite2D
var _anim_frames: Array = []
var _anim_idx: int = 0
var _anim_ticks: int = 0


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
	facing_right = (dir >= 0)
	vel_x = float(dir) * speed
	damage = dmg
	knockdown = kd
	from_player = is_player_owned
	owner_player_idx = p_idx
	ttl_frames = 45 if p_kind == "fire" else 90

	if p_kind in ["knife", "kunai", "pipe", "katana", "shuriken"]:
		# @rom 0x00C718 weapon throw table: knife/kunai fly point-first (0x0C); pipe/katana/shuriken spin via 8-frame VDP anim 0x14
		var w_info: Dictionary = AssetRegistry.get_weapons_manifest().get("weapons", {}).get(p_kind, {})
		var throw_meta: Dictionary = w_info.get("throw", {})
		var throw_anim_id: int = int(throw_meta.get("anim_id", 0x0C))
		if is_player_owned and throw_meta.has("vx_right_px"):
			vel_x = float(dir) * float(throw_meta.get("vx_right_px", speed))
			ttl_frames = int(throw_meta.get("ttl_frames", ttl_frames))
		_anim_frames = w_info.get("animations", {}).get(str(throw_anim_id), [])
		_sprite = Sprite2D.new()
		_sprite.centered = false
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(_sprite)
		_apply_weapon_frame()
	_sync_pos()


func _apply_weapon_frame() -> void:
	if _sprite == null or _anim_frames.is_empty():
		return
	var f: Dictionary = _anim_frames[_anim_idx % _anim_frames.size()]
	var tex := AssetRegistry.load_texture("res://" + String(f.get("file", "")))
	if tex != null:
		_sprite.texture = tex
	_sprite.flip_h = not facing_right
	var w: float = float(f.get("width", 16))
	var px: float = float(f.get("pivot_x", 8))
	var py: float = float(f.get("pivot_y", 8))
	_sprite.offset = Vector2(-px, -py) if facing_right else Vector2(-(w - px), -py)


func step_projectile(cam_min_x: float, cam_max_x: float) -> bool:
	pos_x += vel_x
	ttl_frames -= 1
	if _sprite != null and _anim_frames.size() > 1:
		var dur: int = maxi(1, int(_anim_frames[_anim_idx % _anim_frames.size()].get("duration", 2)))
		_anim_ticks += 1
		if _anim_ticks >= dur:
			_anim_ticks = 0
			_anim_idx = (_anim_idx + 1) % _anim_frames.size()
			_apply_weapon_frame()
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
