extends RefCounted
## Verifies Mega Drive hardware-accurate display, tick rate, and audio bus configuration.


func test_viewport_is_megadrive_h40_v28() -> bool:
	var w: int = ProjectSettings.get_setting("display/window/size/viewport_width")
	var h: int = ProjectSettings.get_setting("display/window/size/viewport_height")
	return w == 320 and h == 224


func test_physics_tick_rate_is_60hz() -> bool:
	var hz: int = ProjectSettings.get_setting("physics/common/physics_ticks_per_second")
	return hz == 60


func test_nearest_pixel_texture_filter() -> bool:
	var filter_mode: int = ProjectSettings.get_setting("rendering/textures/canvas_textures/default_texture_filter")
	return filter_mode == 0


func test_audio_buses_present() -> bool:
	var bgm_idx := AudioServer.get_bus_index("BGM")
	var sfx_idx := AudioServer.get_bus_index("SFX")
	var voice_idx := AudioServer.get_bus_index("Voice")
	return bgm_idx >= 0 and sfx_idx >= 0 and voice_idx >= 0
