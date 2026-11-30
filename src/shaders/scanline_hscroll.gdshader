shader_type canvas_item;

// Reproduces Sega Mega Drive VDP per-scanline HScroll perspective shearing
// (used on street floors, bridges, and conveyors where lower scanlines scroll faster than upper scanlines).
uniform float camera_x = 0.0;
uniform float texture_width = 1024.0;
uniform float shear_top_y = 0.60;
uniform float shear_bottom_y = 1.00;
uniform float top_parallax_factor = 1.0;
uniform float bottom_parallax_factor = 1.0;

void fragment() {
	vec2 uv = UV;
	if (uv.y > shear_top_y && bottom_parallax_factor != top_parallax_factor) {
		float t = clamp((uv.y - shear_top_y) / max(0.001, shear_bottom_y - shear_top_y), 0.0, 1.0);
		float extra_factor = mix(top_parallax_factor, bottom_parallax_factor, t) - top_parallax_factor;
		uv.x = fract(uv.x + (camera_x * extra_factor) / max(1.0, texture_width));
	}
	COLOR = texture(TEXTURE, uv) * COLOR;
}
