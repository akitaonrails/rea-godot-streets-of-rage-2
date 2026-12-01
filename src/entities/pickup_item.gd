class_name PickupItem
extends Node2D
## Ground weapon or food/score/1UP pickup entity (ROM $FFF700..$FFF9FF).

var item_slug: String = "apple"
var is_weapon: bool = false
var value: int = 32
var drops_left: int = 3
var pos_x: float = 0.0
var pos_z: float = 176.0
var pickup_delay: int = 18
var is_hidden: bool = false
var _sprite: Sprite2D


func init_item(slug: String, weapon: bool, val: int, x: float, z: float, p_drops_left: int = 3, delay_frames: int = 18, hidden_flag: bool = false) -> void:
	item_slug = slug
	is_weapon = weapon
	value = val
	drops_left = p_drops_left
	pos_x = x
	pos_z = z
	pickup_delay = delay_frames
	is_hidden = hidden_flag
	position = Vector2(roundf(pos_x), roundf(pos_z))
	z_index = FixedMath.depth_to_z_index(pos_z)

	_sprite = Sprite2D.new()
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.visible = not is_hidden
	var folder := "weapons" if is_weapon else "items"
	var fname := "extra_life_1up" if slug == "extra_life" else slug
	var tex := AssetRegistry.load_texture("res://assets/sprites/%s/%s.png" % [folder, fname])
	if tex != null:
		_sprite.texture = tex
		_sprite.offset = Vector2(0.0, -float(tex.get_height()) * 0.5)
	add_child(_sprite)


func step_item() -> void:
	if pickup_delay > 0:
		pickup_delay -= 1
		# Small pop-up bounce arc when dropped from a broken prop so player clearly sees it!
		var arc := sin((float(pickup_delay) / 18.0) * PI) * 14.0
		position = Vector2(roundf(pos_x), roundf(pos_z - arc))
	else:
		position = Vector2(roundf(pos_x), roundf(pos_z))


func try_collect(player: PlayerFighter, session: GameSession, require_button: bool = true) -> bool:
	if pickup_delay > 0:
		return false
	if absf(player.pos_x - pos_x) > 24.0 or absf(player.pos_z - pos_z) > 14.0 or player.pos_y > 12.0:
		return false
	if require_button and not player.input_buf.is_just_pressed(InputBuffer.BIT_B):
		return false
	if is_weapon:
		if player.held_weapon_slug == "":
			player.held_weapon_slug = item_slug
			player.held_weapon_drops_left = drops_left
			player.play_anim(PlayerFighter.ANIM_PICKUP, false, true)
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
	player.play_anim(PlayerFighter.ANIM_PICKUP, false, true)
	queue_free()
	return true
