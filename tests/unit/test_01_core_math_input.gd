extends RefCounted
## Unit tests for 16.16 fixed-point math, 2.5D projection, CRAM DAC colors, and Mega Drive input buffer.


func test_fixed_16_16_roundtrip_and_negative_shift() -> bool:
	var fx := FixedMath.float_to_fixed(1.5)
	if fx != 98304:
		return false
	if FixedMath.fixed_to_pixel(fx) != 1:
		return false
	var neg_fx := FixedMath.float_to_fixed(-2.25)
	if FixedMath.fixed_to_pixel(neg_fx) != -3:
		return false
	return absf(FixedMath.fixed_to_float(fx) - 1.5) < 0.0001


func test_25d_projection_and_shadow() -> bool:
	var body := FixedMath.project_body_to_screen(120.0, 24.0, 180.0)
	var shadow := FixedMath.project_shadow_to_screen(120.0, 180.0)
	return body == Vector2i(120, 156) and shadow == Vector2i(120, 180) and FixedMath.depth_to_z_index(180.0) == 180


func test_cram_color_dac_conversion() -> bool:
	var transparent := FixedMath.cram_word_to_color(0x0EEE, true)
	var white := FixedMath.cram_word_to_color(0x0EEE, false)
	var pure_red := FixedMath.cram_word_to_color(0x000E, false)
	return transparent.a == 0.0 and white.r8 == 255 and white.g8 == 255 and white.b8 == 255 and pure_red.r8 == 255 and pure_red.g8 == 0


func test_blitz_double_tap_forward_b() -> bool:
	var buf := InputBuffer.new()
	# Frame 1: Tap RIGHT
	buf.step_frame(InputBuffer.BIT_RIGHT)
	if buf.consume_blitz_attack() != 0:
		return false
	# Frames 2-4: Neutral
	buf.step_frame(0)
	buf.step_frame(0)
	buf.step_frame(0)
	# Frame 5: Second RIGHT + B -> Grand Upper!
	buf.step_frame(InputBuffer.BIT_RIGHT | InputBuffer.BIT_B)
	return buf.consume_blitz_attack() == 1


func test_blitz_window_expires_if_too_slow() -> bool:
	var buf := InputBuffer.new()
	buf.step_frame(InputBuffer.BIT_RIGHT)
	for _i in range(20):
		buf.step_frame(0)
	buf.step_frame(InputBuffer.BIT_RIGHT | InputBuffer.BIT_B)
	return buf.consume_blitz_attack() == 0


func test_back_attack_b_plus_c_chord() -> bool:
	var buf := InputBuffer.new()
	buf.step_frame(InputBuffer.BIT_B)
	buf.step_frame(InputBuffer.BIT_B | InputBuffer.BIT_C)
	if not buf.consume_back_attack_chord():
		return false
	# Should not re-trigger while held
	buf.step_frame(InputBuffer.BIT_B | InputBuffer.BIT_C)
	return not buf.consume_back_attack_chord()
