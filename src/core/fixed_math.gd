class_name FixedMath
extends RefCounted
## Deterministic 16.16 fixed-point math, 2.5D Mega Drive coordinate projection,
## and Motorola 68000 LCG/shift-add PRNG helpers.

const ONE_16_16: int = 65536
const HALF_16_16: int = 32768

## Hardware-measured YM7101 3-bit CRAM -> 8-bit sRGB DAC levels.
const VDP_DAC_LEVELS: PackedInt32Array = [0, 52, 87, 116, 144, 172, 206, 255]


static func float_to_fixed(v: float) -> int:
	return int(round(v * float(ONE_16_16)))


static func fixed_to_float(fx: int) -> float:
	return float(fx) / float(ONE_16_16)


static func fixed_to_pixel(fx: int) -> int:
	# M68k stores integer pixel word in upper 16 bits of 32-bit position longword:
	# arithmetic shift right by 16 matches reading the upper signed 16-bit word $20(a5).
	return fx >> 16


static func pixel_to_fixed(px: int) -> int:
	return px << 16


## Projects 2.5D world coordinates (world_x, world_y altitude >= 0, world_z ground lane)
## to Mega Drive 2D screen space (320x224).
static func project_body_to_screen(world_x: float, world_y: float, world_z: float) -> Vector2i:
	return Vector2i(int(round(world_x)), int(round(world_z - world_y)))


static func project_shadow_to_screen(world_x: float, world_z: float) -> Vector2i:
	return Vector2i(int(round(world_x)), int(round(world_z)))


static func depth_to_z_index(world_z: float) -> int:
	return clampi(int(round(world_z)), -1024, 4095)


## Converts a 16-bit Mega Drive CRAM word (0000BBB0GGG0RRR0) into Godot Color.
static func cram_word_to_color(cram_word: int, is_index_zero: bool = false) -> Color:
	if is_index_zero:
		return Color(0.0, 0.0, 0.0, 0.0)
	var r3 := (cram_word >> 1) & 0x07
	var g3 := (cram_word >> 5) & 0x07
	var b3 := (cram_word >> 9) & 0x07
	return Color8(VDP_DAC_LEVELS[r3], VDP_DAC_LEVELS[g3], VDP_DAC_LEVELS[b3], 255)


## Deterministic PRNG state for repeatable AI / item drop tests.
var rng_state: int = 0x2A6D365A


func seed_rng(seed_val: int) -> void:
	rng_state = seed_val & 0x7FFFFFFF
	if rng_state == 0:
		rng_state = 0x2A6D365A


func next_u16() -> int:
	rng_state = ((rng_state * 1103515245) + 12345) & 0x7FFFFFFF
	return (rng_state >> 15) & 0xFFFF
