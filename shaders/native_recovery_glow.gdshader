shader_type spatial;
render_mode blend_premul_alpha, unshaded, depth_draw_never, cull_front, fog_disabled;

// LGP8106E7A, Gold ENG40CA20/RUS40CB60: the actual posed mesh/UV stream,
// white texture, linear filtering/repeat, ONE/ONE, LEQUAL and no depth write.
// Add RGB without changing the model crop's existing body coverage alpha.
// The private target brackets transparent draws with encoded/linear conversion.
uniform sampler2D glow_texture : filter_linear, repeat_enable;
uniform float uv_scroll;
instance uniform bool native_encoded_target : instance_index(0) = false;

vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void fragment() {
	vec3 encoded = texture(glow_texture, UV + vec2(uv_scroll)).rgb;
	ALBEDO = native_encoded_target ? encoded : srgb_to_linear(encoded);
	// Premultiplied ONE/(ONE-alpha), alpha0: RGB ONE/ONE, coverage unchanged.
	// Do not use PREMUL_ALPHA_FACTOR: unshaded RGB must remain unattenuated.
	ALPHA = 0.0;
}
