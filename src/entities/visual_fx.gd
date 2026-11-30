class_name VisualFX
extends Node2D
## Crisp pixel hit-spark / impact burst effect spawned on combat connections.

var _ttl: int = 8
var _max_ttl: int = 8
var _color: Color = Color(1.0, 0.95, 0.45, 1.0)


func init_spark(world_x: float, world_y: float, world_z: float, heavy: bool = false) -> void:
	position = Vector2(roundf(world_x), roundf(world_z - world_y))
	z_index = FixedMath.depth_to_z_index(world_z) + 5
	_max_ttl = 10 if heavy else 7
	_ttl = _max_ttl
	_color = Color(1.0, 0.65, 0.2, 1.0) if heavy else Color(1.0, 0.98, 0.55, 1.0)
	queue_redraw()


func step_fx() -> void:
	_ttl -= 1
	queue_redraw()
	if _ttl <= 0:
		queue_free()


func _draw() -> void:
	var t := 1.0 - (float(_ttl) / float(maxi(1, _max_ttl)))
	var r := 4.0 + t * 12.0
	draw_circle(Vector2.ZERO, r * 0.45, Color(1.0, 1.0, 1.0, 1.0 - t * 0.6))
	for i in range(6):
		var a := float(i) * (TAU / 6.0) + t * 0.4
		var p1 := Vector2(cos(a), sin(a)) * (r * 0.35)
		var p2 := Vector2(cos(a), sin(a)) * r
		draw_line(p1, p2, _color, 2.0)
