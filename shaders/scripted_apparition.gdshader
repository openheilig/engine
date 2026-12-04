shader_type spatial;
render_mode unshaded, blend_add, cull_front, depth_draw_never, fog_disabled;

uniform sampler2D skin : filter_linear, repeat_enable;
uniform float intensity = 0.0;
uniform vec3 tint = vec3(1.0);
instance uniform bool native_encoded_target : instance_index(0) = false;

void fragment() {
	// 8107982 uses ONE,ONE on encoded texture RGB modulated by the fade byte.
	vec3 rgb = texture(skin, UV).rgb * intensity * tint;
	ALBEDO = native_encoded_target ? rgb : mix(rgb / 12.92,
		pow((rgb + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), rgb));
	ALPHA = 1.0;
}
