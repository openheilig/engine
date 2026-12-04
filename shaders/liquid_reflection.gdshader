shader_type canvas_item;
render_mode unshaded, blend_add;

uniform sampler2DArray frames : filter_linear, repeat_enable;
uniform float frame_count = 1.0;
global uniform int native_liquid_tick;
global uniform int native_liquid_reflection_light;
global uniform int native_liquid_detail;

varying float intensity;
varying flat float frame_index;

void vertex() {
	// 80E3EB2 multiplies the clamped depth byte by the solar byte, then >> 8.
	intensity = float((int(round(COLOR.a * 255.0)) * native_liquid_reflection_light) >> 8) / 255.0;
	frame_index = floor(float(native_liquid_tick) * frame_count * 0.0009765625);
}

void fragment() {
	if (native_liquid_detail < 2 || intensity <= 0.0) {
		discard;
	}
	// 80E3F34 sets GL_ONE/GL_ONE; texture alpha is not a blend operand.
	COLOR = vec4(texture(frames, vec3(UV, frame_index)).rgb * intensity, 1.0);
}
