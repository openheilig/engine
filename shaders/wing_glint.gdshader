shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler2D sprite : filter_linear, repeat_disable;
instance uniform bool native_encoded_target : instance_index(0) = false;

void fragment() {
	vec3 rgb = texture(sprite, UV).rgb;
	ALBEDO = native_encoded_target ? rgb
		: mix(rgb / 12.92, pow((rgb + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), rgb));
	ALPHA = 0.0; // 8108F9A: RGB ONE/ONE without adding model coverage.
}
