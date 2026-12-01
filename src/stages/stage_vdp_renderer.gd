class_name StageVdpRenderer
extends Node2D
## Mega Drive VDP Plane Renderer for Streets of Rage 2 stages.
##
## @rom 0x00910C (Stage Loader), 0x0094B2 (Plane A tiles), 0x0095E0 (Plane B tiles),
## @rom 0x00970E (256x256 chunk bank), 0x003DE4 / 0x003DF6 (FG / BG chunk sequences).
##
## Hardware VDP layer order (see RomProvenance.VDP_Z_*):
##   Backdrop (-400) < Plane B Low (-300) < Plane A Low (-200)
##   < Plane B High (-75) < Plane A High (-50) < Sprites/Entities (Y-sorted 100..600)
##   < Stage 1 Upper-Street Fence (1800) < Explicit Overlays: Bar Lights / Rain (1850).

var backdrop: ColorRect
var plane_b_root: Node2D
var plane_b_high_root: Node2D
var world_root: Node2D
var plane_a_low: Sprite2D
var entities_root: Node2D
var plane_overlay: Sprite2D
var plane_a_high: Sprite2D


func ensure_layers() -> void:
	if world_root != null:
		return
	backdrop = ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.position = Vector2.ZERO
	backdrop.size = Vector2(320, 224)
	backdrop.z_index = RomProvenance.VDP_Z_BACKDROP
	add_child(backdrop)

	plane_b_root = Node2D.new()
	plane_b_root.name = "PlaneB"
	plane_b_root.z_index = RomProvenance.VDP_Z_PLANE_B_LOW
	add_child(plane_b_root)

	plane_b_high_root = Node2D.new()
	plane_b_high_root.name = "PlaneBHigh"
	plane_b_high_root.z_index = RomProvenance.VDP_Z_PLANE_B_HIGH
	add_child(plane_b_high_root)

	world_root = Node2D.new()
	world_root.name = "WorldRoot"
	add_child(world_root)

	plane_a_low = Sprite2D.new()
	plane_a_low.name = "PlaneALow"
	plane_a_low.centered = false
	plane_a_low.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	plane_a_low.z_index = RomProvenance.VDP_Z_PLANE_A_LOW
	world_root.add_child(plane_a_low)

	entities_root = Node2D.new()
	entities_root.name = "Entities"
	world_root.add_child(entities_root)

	plane_overlay = Sprite2D.new()
	plane_overlay.name = "PlaneOverlay"
	plane_overlay.centered = false
	plane_overlay.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	plane_overlay.z_index = RomProvenance.VDP_Z_OVERLAY
	plane_overlay.modulate = Color(1.0, 1.0, 1.0, 0.72)
	world_root.add_child(plane_overlay)

	plane_a_high = Sprite2D.new()
	plane_a_high.name = "PlaneAHigh"
	plane_a_high.centered = false
	plane_a_high.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	plane_a_high.z_index = RomProvenance.VDP_Z_PLANE_A_HIGH
	world_root.add_child(plane_a_high)


var _is_elevator: bool = false


func load_area_textures(stage_num: int, area_idx: int, stage_width_px: float, area_meta: Dictionary) -> void:
	ensure_layers()
	_is_elevator = bool(area_meta.get("is_elevator", RomProvenance.is_elevator_area(stage_num, area_idx)))
	var bd: Array = area_meta.get("backdrop_rgba", [0, 0, 16, 255])
	backdrop.color = Color8(int(bd[0]), int(bd[1]), int(bd[2]), 255)

	for c in plane_b_root.get_children():
		c.queue_free()
	for c in plane_b_high_root.get_children():
		c.queue_free()

	var files: Dictionary = area_meta.get("files", {})
	var pb_tex := AssetRegistry.load_texture("res://" + String(files.get("plane_b", "")))
	if pb_tex != null:
		var tiles_needed := int(ceil((stage_width_px + 512.0) / maxf(1.0, float(pb_tex.get_width()))))
		for i in range(maxi(2, mini(8, tiles_needed))):
			var sp := _make_plane_sprite(pb_tex, float(i * pb_tex.get_width()))
			plane_b_root.add_child(sp)

	var pbh_path := String(files.get("plane_b_high", ""))
	if pbh_path != "":
		var pbh_tex := AssetRegistry.load_texture("res://" + pbh_path)
		if pbh_tex != null:
			# @rom 0x009220 ($FC2C = 12 chunks, non-repeating 2D map in Stage 1 sec 0; replaced by full $FC2C grid in M1)
			var max_tiles := 1 if (stage_num == 1 and area_idx == 0) else maxi(2, mini(8, int(ceil((stage_width_px + 512.0) / maxf(1.0, float(pbh_tex.get_width()))))))
			for i in range(max_tiles):
				var sp := _make_plane_sprite(pbh_tex, float(i * pbh_tex.get_width()))
				plane_b_high_root.add_child(sp)

	plane_a_low.texture = AssetRegistry.load_texture("res://" + String(files.get("plane_a_low", "")))
	plane_a_high.texture = AssetRegistry.load_texture("res://" + String(files.get("plane_a_high", "")))
	var ov_path := String(files.get("plane_overlay", ""))
	plane_overlay.texture = AssetRegistry.load_texture("res://" + ov_path) if ov_path != "" else null


func apply_scroll(stage_num: int, area_idx: int, camera_x: float, camera_y: float, parallax_ratio_x: float, frame_counter: int) -> void:
	world_root.position = Vector2(-roundf(camera_x), -roundf(camera_y))
	plane_b_root.position.x = -roundf(camera_x * parallax_ratio_x)

	# @rom 0x00321E..0x003224 Stage 1 sec 0 Plane B P=1 chain-link fence scrolls at 2.0x ($FC1A = $FC22 * 2)
	if stage_num == 1 and area_idx == 0:
		plane_b_high_root.z_index = RomProvenance.VDP_Z_STAGE1_FENCE
		plane_b_high_root.position = Vector2(-roundf(camera_x * 2.0), -roundf(camera_y))
		plane_b_high_root.visible = (camera_x < 400.0 and camera_y < 40.0)
	else:
		plane_b_high_root.z_index = RomProvenance.VDP_Z_PLANE_B_HIGH
		plane_b_high_root.position.x = -roundf(camera_x * parallax_ratio_x)
		plane_b_high_root.visible = true

	# @rom 0x003162 / 0x009A82 Stage 1 sec 6 animated diagonal rain vs sec 4 Bar light cones
	if stage_num == 1 and area_idx == 2 and plane_overlay.texture != null:
		plane_overlay.modulate = Color(0.85, 0.95, 1.0, 0.78)
		plane_overlay.position = Vector2(-fmod(float(frame_counter) * 1.5, 48.0), fmod(float(frame_counter) * 4.5, 48.0) - 48.0)
	else:
		plane_overlay.modulate = Color(1.0, 1.0, 1.0, 0.72)
		plane_overlay.position = Vector2.ZERO

	# @rom 0x003162 Elevator vertical Plane B scroll (Stage 4 Area 2, Stage 7 Area 1, Stage 8 Area 1)
	if _is_elevator:
		plane_b_root.position.y = -roundf(fmod(float(frame_counter) * 0.5, 32.0))
		plane_b_high_root.position.y = plane_b_root.position.y
	else:
		plane_b_root.position.y = -roundf(camera_y)
		# @rom 0x003162 Plane B P=1 vertical scroll
		if not (stage_num == 1 and area_idx == 0):
			plane_b_high_root.position.y = -roundf(camera_y)


static func _make_plane_sprite(tex: Texture2D, x_offset: float) -> Sprite2D:
	var sp := Sprite2D.new()
	sp.centered = false
	sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sp.texture = tex
	sp.position = Vector2(x_offset, 0.0)
	return sp
