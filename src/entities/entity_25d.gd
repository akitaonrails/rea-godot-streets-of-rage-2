class_name Entity25D
extends Node2D
## Base 2.5D belt-scroller entity matching Streets of Rage 2 RAM struct ($100 bytes).
## Logical coordinates:
##   pos_x: horizontal stage position (pixels)
##   pos_y: altitude above ground (>= 0, positive = UP; rendered at screen_y = pos_z - pos_y)
##   pos_z: ground-lane depth (screen Y pixels, also drives z_index depth sorting)

const GRAVITY_PX: float = 0.25
const PALETTE_SHADER := preload("res://src/shaders/palette_swap.gdshader")

var pos_x: float = 0.0
var pos_y: float = 0.0
var pos_z: float = 176.0
var vel_x: float = 0.0
var vel_y: float = 0.0
var vel_z: float = 0.0
var facing: int = 1 # +1 right, -1 left

var max_hp: int = 104
var hp: int = 104
var display_hp: float = 104.0
var hurt_half_w: float = 14.0
var hurt_height_y: float = 80.0
var hurt_z_tol: float = 4.0

var hitstop_frames: int = 0
var invuln_frames: int = 0
var flash_frames: int = 0
var knocked_down_bounced: bool = false
var lie_timer: int = 0
var lie_duration: int = 60
var is_vulnerable: bool = true

# Animation playback state (exact 60Hz integer tick durations from ROM manifest.json)
var sprite_category: String = "characters"
var sprite_slug: String = "axel"
var _anim_map: Dictionary = {} # int anim_id -> Dictionary
var current_anim_id: int = 0
var anim_frame_idx: int = 0
var anim_frame_ticks: int = 0
var anim_loop: bool = true
var anim_finished: bool = false

var _shadow_node: Polygon2D
var _body_sprite: Sprite2D
var _shader_mat: ShaderMaterial


func _ready() -> void:
	_setup_visuals()


func _setup_visuals() -> void:
	if _shadow_node != null:
		return
	_shadow_node = Polygon2D.new()
	_shadow_node.name = "Shadow"
	_shadow_node.z_index = -2
	var pts := PackedVector2Array()
	for i in range(12):
		var ang := (float(i) / 12.0) * TAU
		pts.append(Vector2(cos(ang) * 14.0, sin(ang) * 4.5))
	_shadow_node.polygon = pts
	_shadow_node.color = Color(0.0, 0.0, 0.0, 0.48)
	add_child(_shadow_node)

	_body_sprite = Sprite2D.new()
	_body_sprite.name = "BodySprite"
	_body_sprite.centered = false
	_body_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_shader_mat = ShaderMaterial.new()
	_shader_mat.shader = PALETTE_SHADER
	_body_sprite.material = _shader_mat
	add_child(_body_sprite)


func load_sprite_set(category: String, slug: String) -> void:
	_setup_visuals()
	sprite_category = category
	sprite_slug = slug
	_anim_map.clear()
	var manifest := AssetRegistry.get_sprite_manifest(category, slug)
	for anim_entry in manifest.get("animations", []):
		_anim_map[int(anim_entry["anim_id"])] = anim_entry
	if _anim_map.has(0):
		play_anim(0, true, true)
	elif not _anim_map.is_empty():
		var first_id: int = int(_anim_map.keys()[0])
		play_anim(first_id, true, true)


func apply_palette_lut(base_lut_res: String, target_lut_res: String) -> void:
	_setup_visuals()
	var base_tex := AssetRegistry.load_texture(base_lut_res)
	var target_tex := AssetRegistry.load_texture(target_lut_res)
	if base_tex != null and target_tex != null:
		_shader_mat.set_shader_parameter("use_palette_lut", true)
		_shader_mat.set_shader_parameter("base_palette", base_tex)
		_shader_mat.set_shader_parameter("target_palette", target_tex)


func play_anim(anim_id: int, loop: bool = true, force_restart: bool = false) -> void:
	if not _anim_map.has(anim_id):
		if _anim_map.has(0):
			anim_id = 0
		elif not _anim_map.is_empty():
			anim_id = int(_anim_map.keys()[0])
		else:
			return
	if current_anim_id == anim_id and not force_restart:
		anim_loop = loop
		return
	current_anim_id = anim_id
	anim_frame_idx = 0
	anim_frame_ticks = 0
	anim_loop = loop
	anim_finished = false
	_apply_current_frame_visual()


func step_animation() -> void:
	if not _anim_map.has(current_anim_id):
		return
	var anim: Dictionary = _anim_map[current_anim_id]
	var frames: Array = anim.get("frames", [])
	if frames.is_empty():
		return
	var cur_frame: Dictionary = frames[mini(anim_frame_idx, frames.size() - 1)]
	var dur: int = maxi(1, int(cur_frame.get("duration", 6)))
	anim_frame_ticks += 1
	if anim_frame_ticks >= dur:
		anim_frame_ticks = 0
		anim_frame_idx += 1
		if anim_frame_idx >= frames.size():
			if anim_loop:
				anim_frame_idx = 0
			else:
				anim_frame_idx = frames.size() - 1
				anim_finished = true
		_apply_current_frame_visual()


func _apply_current_frame_visual() -> void:
	if _body_sprite == null or not _anim_map.has(current_anim_id):
		return
	var anim: Dictionary = _anim_map[current_anim_id]
	var frames: Array = anim.get("frames", [])
	if frames.is_empty():
		return
	var f: Dictionary = frames[mini(anim_frame_idx, frames.size() - 1)]
	var tex_path := "res://assets/sprites/%s/%s/%s" % [sprite_category, sprite_slug, String(f["file"])]
	var tex := AssetRegistry.load_texture(tex_path)
	if tex != null:
		_body_sprite.texture = tex
	var w: float = float(f.get("width", 32))
	var px: float = float(f.get("pivot_x", w * 0.5))
	var py: float = float(f.get("pivot_y", 64.0))
	_body_sprite.flip_h = (facing < 0)
	if facing >= 0:
		_body_sprite.offset = Vector2(-px, -py)
	else:
		_body_sprite.offset = Vector2(-(w - px), -py)


func sync_transform_to_screen() -> void:
	position = Vector2(roundf(pos_x), roundf(pos_z))
	z_index = FixedMath.depth_to_z_index(pos_z)
	if _body_sprite != null:
		_body_sprite.position = Vector2(0.0, -roundf(pos_y))
		_body_sprite.flip_h = (facing < 0)
		if _anim_map.has(current_anim_id):
			var frames: Array = _anim_map[current_anim_id].get("frames", [])
			if not frames.is_empty():
				var f: Dictionary = frames[mini(anim_frame_idx, frames.size() - 1)]
				var w: float = float(f.get("width", 32))
				var px: float = float(f.get("pivot_x", w * 0.5))
				var py: float = float(f.get("pivot_y", 64.0))
				_body_sprite.offset = Vector2(-px, -py) if facing >= 0 else Vector2(-(w - px), -py)
		if flash_frames > 0:
			_shader_mat.set_shader_parameter("flash_color", Color(1.0, 1.0, 1.0, 0.75))
		else:
			_shader_mat.set_shader_parameter("flash_color", Color(1.0, 1.0, 1.0, 0.0))
		# Invulnerability blink (every 2 frames)
		_body_sprite.visible = (invuln_frames == 0) or ((invuln_frames / 2) % 2 == 0)


## Exact M68000 held-weapon VDP sprite attachment (@rom 0x011060..0x011120, table 0x011024).
## Zero sprite rotation — selects discrete ROM weapon poses (0x00..0x0E) + exact VDP pivots.
func sync_held_weapon_sprite(weapon_sprite: Sprite2D, weapon_slug: String) -> void:
	if weapon_sprite == null:
		return
	if weapon_slug == "":
		weapon_sprite.visible = false
		return
	var anchors_root: Dictionary = AssetRegistry.get_weapon_anchors().get("wielders", {})
	var wielder_entry: Dictionary = anchors_root.get(sprite_slug, {})
	var anim_frames: Array = wielder_entry.get("animations", {}).get(str(current_anim_id), [])
	if anim_frames.is_empty():
		weapon_sprite.visible = false
		return
	var rec: Dictionary = anim_frames[mini(anim_frame_idx, anim_frames.size() - 1)]
	var pose_raw: int = int(rec.get("pose_raw", -1))
	if pose_raw < 0:
		weapon_sprite.visible = false
		return

	# @rom 0x0110A0..0x011100 exact bit decoding of d0 / d1 / d2
	var d0: int = pose_raw * 2
	var dx: int = int(rec.get("dx_left", 0))
	var dy: int = int(rec.get("dy", 0))
	if facing >= 0:
		dx = -dx
		d0 |= 1
	var z_behind: bool = (d0 & 0x10) != 0
	d0 &= ~0x10
	if (d0 & 0x20) != 0:
		d0 &= ~0x20
		d0 = (d0 + 8) & 0x0F
		d0 ^= 1
	var weapon_anim_id: int = d0 & 0xFE
	var weapon_facing_right: bool = (d0 & 1) != 0

	var w_manifest: Dictionary = AssetRegistry.get_weapons_manifest().get("weapons", {}).get(weapon_slug, {})
	var w_frames: Array = w_manifest.get("animations", {}).get(str(weapon_anim_id), [])
	if w_frames.is_empty():
		weapon_sprite.visible = false
		return
	var wf: Dictionary = w_frames[0]
	var tex := AssetRegistry.load_texture("res://" + String(wf.get("file", "")))
	if tex == null:
		weapon_sprite.visible = false
		return

	weapon_sprite.texture = tex
	weapon_sprite.visible = true
	weapon_sprite.z_index = -1 if z_behind else 1
	weapon_sprite.flip_h = not weapon_facing_right
	var ww: float = float(wf.get("width", 16))
	var wpx: float = float(wf.get("pivot_x", 8))
	var wpy: float = float(wf.get("pivot_y", 8))
	weapon_sprite.offset = Vector2(-wpx, -wpy) if weapon_facing_right else Vector2(-(ww - wpx), -wpy)
	weapon_sprite.position = Vector2(float(dx), -roundf(pos_y) + float(dy))


func step_common_timers() -> bool:
	if invuln_frames > 0:
		invuln_frames -= 1
	if flash_frames > 0:
		flash_frames -= 1
	# Smooth HUD HP interpolation (ROM 0x00DD8A: -1/f drain, +2/f fill)
	if display_hp > float(hp):
		display_hp = maxf(float(hp), display_hp - 1.0)
	elif display_hp < float(hp):
		display_hp = minf(float(hp), display_hp + 2.0)
	if hitstop_frames > 0:
		hitstop_frames -= 1
		sync_transform_to_screen()
		return true # Frozen in hitstop this tick
	return false


func step_knockdown_arc(z_min: float, z_max: float, min_x: float, max_x: float) -> bool:
	pos_x = clampf(pos_x + vel_x, min_x, max_x)
	pos_z = clampf(pos_z + vel_z, z_min, z_max)
	pos_y += vel_y
	vel_y -= GRAVITY_PX
	if pos_y <= 0.0:
		pos_y = 0.0
		if not knocked_down_bounced:
			knocked_down_bounced = true
			vel_y = 1.75 # ROM 0xFFFE4000 bounce
			vel_x *= 0.5
			return false
		else:
			vel_x = 0.0
			vel_y = 0.0
			vel_z = 0.0
			return true # Landed completely -> enter LYING
	return false
