shader_type canvas_item;

// Hardware-accurate Mega Drive 16-color CRAM palette swap & flash shader.
// Modes:
//   use_palette_lut = false: renders texture RGBA directly (canonical default palette).
//   use_palette_lut = true:  matches source RGB against base_palette (16x1) and maps to target_palette (16x1).
uniform bool use_palette_lut = false;
uniform sampler2D base_palette : filter_nearest, repeat_disable;
uniform sampler2D target_palette : filter_nearest, repeat_disable;
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 0.0);
uniform float brightness : hint_range(0.0, 2.0) = 1.0;

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	if (tex.a < 0.01) {
		discard;
	}

	vec4 out_col = tex;
	if (use_palette_lut) {
		float best_dist = 999.0;
		int best_idx = 1;
		for (int i = 1; i < 16; i++) {
			vec2 lut_uv = vec2((float(i) + 0.5) / 16.0, 0.5);
			vec4 ref_col = texture(base_palette, lut_uv);
			vec3 diff = tex.rgb - ref_col.rgb;
			float d = dot(diff, diff);
			if (d < best_dist) {
				best_dist = d;
				best_idx = i;
			}
		}
		if (best_dist < 0.002) {
			vec2 target_uv = vec2((float(best_idx) + 0.5) / 16.0, 0.5);
			out_col.rgb = texture(target_palette, target_uv).rgb;
		}
	}

	out_col.rgb = mix(out_col.rgb * brightness, flash_color.rgb, flash_color.a);
	COLOR = out_col * COLOR;
}
