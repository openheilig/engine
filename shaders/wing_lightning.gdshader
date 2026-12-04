shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_front, depth_draw_never, shadows_disabled, fog_disabled;

global uniform int native_gear_tick;
uniform sampler2D skin : filter_linear, repeat_enable;
instance uniform bool native_encoded_target : instance_index(0) = false;

void fragment() {
	// Gold 406510 scrolls the first Granny batch, then leaves the matrix
	// at identity for the second half of the 2048 ms cycle.
	float ms = float(native_gear_tick & 2047);
	vec2 offset = vec2(0.0);
	if (ms < 1024.0) {
		offset = vec2(ms / 128.0, pow(mod(ms, 512.0) / 512.0, 1.3));
	}
	vec3 rgb = texture(skin, UV + offset).rgb;
	ALBEDO = native_encoded_target ? rgb
		: mix(rgb / 12.92, pow((rgb + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), rgb));
	ALPHA = 0.0; // Native ONE/ONE over the normal batches.
}
