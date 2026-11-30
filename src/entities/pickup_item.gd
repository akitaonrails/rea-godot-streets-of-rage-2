class_name PickupItem
extends Node2D
## Ground weapon or food/score/1UP pickup entity (ROM $FFF700..$FFF9FF).

var item_slug: String = "apple"
var is_weapon: bool = false
var value: int = 32
var drops_left: int = 3
var pos_x: float = 0.0
var pos_z: float = 176.0
var _sprite: Sprite2D


func init_item(slug: String, weapon: bool, val: int, x: float, z: float, p_drops_left: int = 3) -> void:
	item_slug = slug
	is_weapon = weapon
	value = val
	drops_left = p_drops_left
	pos_x = x
	pos_z = z
	position = Vector2(roundf(pos_x), roundf(pos_z))
	z_index = FixedMath.depth_to_z_index(pos_z)

	_sprite = Sprite2D.new()
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var folder := "weapons" if is_weapon else "items"
	var fname := "extra_life_1up" if slug == "extra_life" else slug
	var tex := AssetRegistry.load_texture("res://assets/sprites/%s/%s.png" % [folder, fname])
	if tex != null:
		_sprite.texture = tex
		_sprite.offset = Vector2(0.0, -float(tex.get_height()) * 0.5)
	add_child(_sprite)


func try_collect(player: PlayerFighter, session: GameSession) -> bool:
	if absf(player.pos_x - pos_x) > 22.0 or absf(player.pos_z - pos_z) > 12.0 or player.pos_y > 12.0:
		return false
	if is_weapon:
		if player.held_weapon_slug == "":
			player.held_weapon_slug = item_slug
			player.held_weapon_drops_left = drops_left
			queue_free()
			return true
		return false

	match item_slug:
		"apple":
			player.hp = mini(player.max_hp, player.hp + 32)
		"chicken":
			player.hp = player.max_hp
		"money_bag":
			session.add_score(player.player_index, 1000)
		"gold_bar":
			session.add_score(player.player_index, 5000)
		"extra_life":
			if player.player_index == 1:
				session.p1_lives += 1
			else:
				session.p2_lives += 1
	queue_free()
	return true
