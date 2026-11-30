class_name InputConfig
extends RefCounted
## Persistent Keyboard + Gamepad configuration & remapping for P1 and P2.
## Supports simultaneous Keyboard + Joypad (D-Pad, Left Stick with deadzone, face buttons, Start),
## interactive key/button rebinding, and JSON persistence to user://controls.json.

const CONFIG_PATH: String = "user://controls.json"
const STICK_DEADZONE: float = 0.35

const ACTIONS: Array[String] = ["up", "down", "left", "right", "attack", "jump", "special", "start"]

const ACTION_LABELS: Dictionary = {
	"up": "UP",
	"down": "DOWN",
	"left": "LEFT",
	"right": "RIGHT",
	"attack": "ATTACK (B)",
	"jump": "JUMP (C)",
	"special": "SPECIAL (A)",
	"start": "START / PAUSE",
}

const ACTION_BITS: Dictionary = {
	"up": InputBuffer.BIT_UP,
	"down": InputBuffer.BIT_DOWN,
	"left": InputBuffer.BIT_LEFT,
	"right": InputBuffer.BIT_RIGHT,
	"attack": InputBuffer.BIT_B,
	"jump": InputBuffer.BIT_C,
	"special": InputBuffer.BIT_A,
	"start": InputBuffer.BIT_START,
}

# Default bindings per player: {"keys": [Key...], "joy_buttons": [JoyButton...]}
var bindings: Dictionary = {}
var joy_device: Dictionary = {1: 0, 2: 1} # player_index -> joypad device index


func _init() -> void:
	reset_defaults()
	load_from_disk()


func reset_defaults() -> void:
	joy_device = {1: 0, 2: 1}
	bindings = {
		1: {
			"up": {"keys": [KEY_UP, KEY_W], "joy_buttons": [JOY_BUTTON_DPAD_UP]},
			"down": {"keys": [KEY_DOWN, KEY_S], "joy_buttons": [JOY_BUTTON_DPAD_DOWN]},
			"left": {"keys": [KEY_LEFT, KEY_A], "joy_buttons": [JOY_BUTTON_DPAD_LEFT]},
			"right": {"keys": [KEY_RIGHT, KEY_D], "joy_buttons": [JOY_BUTTON_DPAD_RIGHT]},
			"attack": {"keys": [KEY_J, KEY_Z], "joy_buttons": [JOY_BUTTON_A, JOY_BUTTON_X]},
			"jump": {"keys": [KEY_K, KEY_X], "joy_buttons": [JOY_BUTTON_B]},
			"special": {"keys": [KEY_L, KEY_C], "joy_buttons": [JOY_BUTTON_Y, JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]},
			"start": {"keys": [KEY_ENTER], "joy_buttons": [JOY_BUTTON_START]},
		},
		2: {
			"up": {"keys": [KEY_I], "joy_buttons": [JOY_BUTTON_DPAD_UP]},
			"down": {"keys": [KEY_K], "joy_buttons": [JOY_BUTTON_DPAD_DOWN]},
			"left": {"keys": [KEY_J], "joy_buttons": [JOY_BUTTON_DPAD_LEFT]},
			"right": {"keys": [KEY_L], "joy_buttons": [JOY_BUTTON_DPAD_RIGHT]},
			"attack": {"keys": [KEY_U], "joy_buttons": [JOY_BUTTON_A, JOY_BUTTON_X]},
			"jump": {"keys": [KEY_O], "joy_buttons": [JOY_BUTTON_B]},
			"special": {"keys": [KEY_P], "joy_buttons": [JOY_BUTTON_Y, JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]},
			"start": {"keys": [KEY_BACKSPACE], "joy_buttons": [JOY_BUTTON_START]},
		},
	}


func rebind_key(player_idx: int, action: String, keycode: int, persist: bool = true) -> void:
	if not bindings.has(player_idx) or not bindings[player_idx].has(action):
		return
	bindings[player_idx][action]["keys"] = [keycode]
	if persist:
		save_to_disk()


func rebind_joy_button(player_idx: int, action: String, button_idx: int, persist: bool = true) -> void:
	if not bindings.has(player_idx) or not bindings[player_idx].has(action):
		return
	bindings[player_idx][action]["joy_buttons"] = [button_idx]
	if persist:
		save_to_disk()


func poll_player_mask(player_idx: int) -> int:
	if not bindings.has(player_idx):
		return 0
	var pbind: Dictionary = bindings[player_idx]
	var mask: int = 0
	var dev: int = int(joy_device.get(player_idx, player_idx - 1))
	var pads: Array[int] = Input.get_connected_joypads()
	var has_pad: bool = dev in pads

	for action in ACTIONS:
		var bit: int = int(ACTION_BITS[action])
		var entry: Dictionary = pbind[action]
		var pressed := false

		for k in entry.get("keys", []):
			if Input.is_key_pressed(int(k)):
				pressed = true
				break

		if not pressed and has_pad:
			for jb in entry.get("joy_buttons", []):
				if Input.is_joy_button_pressed(dev, int(jb)):
					pressed = true
					break

		if pressed:
			mask |= bit

	# Left Analog Stick support for directions
	if has_pad:
		var ax := Input.get_joy_axis(dev, JOY_AXIS_LEFT_X)
		var ay := Input.get_joy_axis(dev, JOY_AXIS_LEFT_Y)
		if ax < -STICK_DEADZONE:
			mask |= InputBuffer.BIT_LEFT
		elif ax > STICK_DEADZONE:
			mask |= InputBuffer.BIT_RIGHT
		if ay < -STICK_DEADZONE:
			mask |= InputBuffer.BIT_UP
		elif ay > STICK_DEADZONE:
			mask |= InputBuffer.BIT_DOWN

	return mask


func format_binding_display(player_idx: int, action: String) -> String:
	var entry: Dictionary = bindings.get(player_idx, {}).get(action, {})
	var keys: Array = entry.get("keys", [])
	var jbs: Array = entry.get("joy_buttons", [])
	var k_str := OS.get_keycode_string(int(keys[0])) if not keys.is_empty() else "-"
	var j_str := joy_button_name(int(jbs[0])) if not jbs.is_empty() else "-"
	return "%-6s / %s" % [k_str.to_upper(), j_str]


static func joy_button_name(btn: int) -> String:
	match btn:
		JOY_BUTTON_A: return "PAD A"
		JOY_BUTTON_B: return "PAD B"
		JOY_BUTTON_X: return "PAD X"
		JOY_BUTTON_Y: return "PAD Y"
		JOY_BUTTON_START: return "START"
		JOY_BUTTON_BACK: return "SELECT"
		JOY_BUTTON_LEFT_SHOULDER: return "L1/LB"
		JOY_BUTTON_RIGHT_SHOULDER: return "R1/RB"
		JOY_BUTTON_DPAD_UP: return "D-UP"
		JOY_BUTTON_DPAD_DOWN: return "D-DOWN"
		JOY_BUTTON_DPAD_LEFT: return "D-LEFT"
		JOY_BUTTON_DPAD_RIGHT: return "D-RIGHT"
		_: return "BTN %d" % btn


func get_connected_pad_label(player_idx: int) -> String:
	var dev: int = int(joy_device.get(player_idx, player_idx - 1))
	var pads: Array[int] = Input.get_connected_joypads()
	if dev in pads:
		var n := Input.get_joy_name(dev)
		return "PAD %d: %s" % [dev, n.substr(0, 22)]
	return "PAD %d: NOT CONNECTED" % dev


func save_to_disk(path: String = CONFIG_PATH) -> bool:
	var payload := {
		"version": 1,
		"joy_device": {"1": joy_device[1], "2": joy_device[2]},
		"bindings": {"1": bindings[1], "2": bindings[2]},
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(payload, "\t"))
	return true


func load_from_disk(path: String = CONFIG_PATH) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	var d: Dictionary = parsed
	if d.has("joy_device"):
		for k in ["1", "2"]:
			if d["joy_device"].has(k):
				joy_device[int(k)] = int(d["joy_device"][k])
	if d.has("bindings"):
		for k in ["1", "2"]:
			if d["bindings"].has(k):
				var pi := int(k)
				for action in ACTIONS:
					if d["bindings"][k].has(action):
						bindings[pi][action] = d["bindings"][k][action]
	return true
