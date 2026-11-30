class_name InputBuffer
extends RefCounted
## Frame-accurate Mega Drive 3/6-button joypad state & command recognizer.
## Bit layout matches ROM 0x0019CC ($FFFC08/$FFFC6E):
##   Bit 0 (0x01): UP
##   Bit 1 (0x02): DOWN
##   Bit 2 (0x04): LEFT
##   Bit 3 (0x08): RIGHT
##   Bit 4 (0x10): B (Attack)
##   Bit 5 (0x20): C (Jump)
##   Bit 6 (0x40): A (Special)
##   Bit 7 (0x80): START

const BIT_UP: int = 0x01
const BIT_DOWN: int = 0x02
const BIT_LEFT: int = 0x04
const BIT_RIGHT: int = 0x08
const BIT_B: int = 0x10
const BIT_C: int = 0x20
const BIT_A: int = 0x40
const BIT_START: int = 0x80
const MASK_DPAD: int = 0x0F

## Maximum 60Hz frames between two horizontal taps (LEFT, neutral, LEFT or RIGHT, neutral, RIGHT)
## to trigger a Blitz Attack (Grand Upper / Kikou Shou / Slide / Corkscrew Kick).
const DOUBLE_TAP_WINDOW_FRAMES: int = 14
## Chord tolerance frames for pressing B+C together (Back Attack).
const CHORD_TOLERANCE_FRAMES: int = 3

var held_mask: int = 0
var prev_held_mask: int = 0
var pressed_mask: int = 0
var released_mask: int = 0

# Double-tap state tracking
var _last_horiz_dir: int = 0 # -1 left, +1 right
var _horiz_tap_timer: int = 0
var _horiz_armed_dir: int = 0
var _double_tap_active_dir: int = 0 # -1 or +1 while second tap is held

# B+C simultaneous press grace tracking
var _b_press_age: int = 999
var _c_press_age: int = 999
var _chord_consumed: bool = false


func reset() -> void:
	held_mask = 0
	prev_held_mask = 0
	pressed_mask = 0
	released_mask = 0
	_last_horiz_dir = 0
	_horiz_tap_timer = 0
	_horiz_armed_dir = 0
	_double_tap_active_dir = 0
	_b_press_age = 999
	_c_press_age = 999
	_chord_consumed = false


## Advance one 60Hz tick with raw Mega Drive button mask.
func step_frame(new_mask: int) -> void:
	# Sanitize opposing cardinal directions (hardware D-pad cannot press L+R or U+D cleanly)
	if (new_mask & (BIT_LEFT | BIT_RIGHT)) == (BIT_LEFT | BIT_RIGHT):
		new_mask &= ~(BIT_LEFT | BIT_RIGHT)
	if (new_mask & (BIT_UP | BIT_DOWN)) == (BIT_UP | BIT_DOWN):
		new_mask &= ~(BIT_UP | BIT_DOWN)

	prev_held_mask = held_mask
	held_mask = new_mask & 0xFF
	pressed_mask = held_mask & (~prev_held_mask & 0xFF)
	released_mask = prev_held_mask & (~held_mask & 0xFF)

	# Update B / C chord ages
	if (pressed_mask & BIT_B) != 0:
		_b_press_age = 0
		_chord_consumed = false
	elif _b_press_age < 999:
		_b_press_age += 1

	if (pressed_mask & BIT_C) != 0:
		_c_press_age = 0
		_chord_consumed = false
	elif _c_press_age < 999:
		_c_press_age += 1

	# Update horizontal double-tap state machine (dir -> neutral -> same dir within window)
	if _horiz_tap_timer > 0:
		_horiz_tap_timer -= 1
		if _horiz_tap_timer == 0:
			_horiz_armed_dir = 0

	var cur_h := get_horizontal_axis()
	var prev_h := 0
	if (prev_held_mask & BIT_LEFT) != 0:
		prev_h = -1
	elif (prev_held_mask & BIT_RIGHT) != 0:
		prev_h = 1

	if cur_h == 0:
		_double_tap_active_dir = 0
	elif cur_h != prev_h:
		# Fresh horizontal press
		if _horiz_armed_dir == cur_h and _horiz_tap_timer > 0:
			_double_tap_active_dir = cur_h
			_horiz_armed_dir = 0
			_horiz_tap_timer = 0
		else:
			_horiz_armed_dir = cur_h
			_horiz_tap_timer = DOUBLE_TAP_WINDOW_FRAMES
			_double_tap_active_dir = 0


func get_horizontal_axis() -> int:
	if (held_mask & BIT_LEFT) != 0:
		return -1
	if (held_mask & BIT_RIGHT) != 0:
		return 1
	return 0


func get_vertical_axis() -> int:
	if (held_mask & BIT_UP) != 0:
		return -1
	if (held_mask & BIT_DOWN) != 0:
		return 1
	return 0


func is_held(bit: int) -> bool:
	return (held_mask & bit) != 0


func is_just_pressed(bit: int) -> bool:
	return (pressed_mask & bit) != 0


## True when B+C were pressed simultaneously (or within CHORD_TOLERANCE_FRAMES) for Back Attack.
func consume_back_attack_chord() -> bool:
	if _chord_consumed:
		return false
	if is_held(BIT_B) and is_held(BIT_C):
		if _b_press_age <= CHORD_TOLERANCE_FRAMES and _c_press_age <= CHORD_TOLERANCE_FRAMES and (_b_press_age == 0 or _c_press_age == 0):
			_chord_consumed = true
			return true
	return false


## Returns -1 (left) or +1 (right) if player is currently holding a double-tap horizontal dash (Skate).
func get_double_tap_held_dir() -> int:
	return _double_tap_active_dir


## Returns -1 (left) or +1 (right) if player triggered Blitz (→ → + B), and consumes double-tap.
func consume_blitz_attack() -> int:
	if _double_tap_active_dir != 0 and is_just_pressed(BIT_B):
		var dir := _double_tap_active_dir
		_double_tap_active_dir = 0
		return dir
	return 0


## True if Offensive Special (D-Pad Left/Right held + A just pressed), vs Defensive Special (neutral/up/down + A).
func is_offensive_special_pressed() -> bool:
	return is_just_pressed(BIT_A) and get_horizontal_axis() != 0


func is_defensive_special_pressed() -> bool:
	return is_just_pressed(BIT_A) and get_horizontal_axis() == 0
