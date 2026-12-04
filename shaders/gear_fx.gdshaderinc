// LGP 80FCD4A / Gold 406510: unlit animated underlay, then the lit skin.
global uniform int native_gear_tick;
uniform int gear_mode = 0;
uniform sampler2D gear_texture : filter_linear, repeat_enable;
uniform sampler2D gear_glow : filter_linear, repeat_enable;

vec4 gear_color(vec2 uv, vec4 skin_texel, vec3 light) {
	float ms = float(native_gear_tick);
	vec2 scroll = vec2(0.0);
	if (gear_mode == 1) {
		scroll = vec2(ms * 0.00006103515625);
	} else if (gear_mode == 2) {
		scroll.y = ms * 0.00048828125;
	} else {
		scroll.x = ms * (gear_mode == 3 ? 0.00048828125 : 0.0009765625);
	}
	vec4 fx = texture(gear_texture, uv + scroll);
	vec3 base = skin_texel.rgb * light;
	if (gear_mode == 1) {
		vec3 glow = texture(gear_glow, uv + vec2(ms * 0.000030518509)).rgb;
		// 406510 and 810A7C0 restore SRC_ALPHA/ONE_MINUS_SRC_ALPHA for the lit skin.
		vec3 underlay = min(fx.rgb + glow, vec3(1.0));
		return vec4(mix(underlay, base, skin_texel.a), 1.0);
	}
	float under = fx.a * (1.0 - skin_texel.a);
	float coverage = skin_texel.a + under;
	return vec4((base * skin_texel.a + fx.rgb * under) / max(coverage, 0.00001), coverage);
}
