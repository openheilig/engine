shader_type canvas_item;
render_mode unshaded, blend_add;

uniform sampler2DArray frames : filter_linear, repeat_enable;
uniform float frame_count = 1.0;
global uniform int native_liquid_tick;

varying vec4 corner_modulation;
varying flat float frame_index;

void vertex() {
	corner_modulation = COLOR;
	frame_index = floor(float(native_liquid_tick) * frame_count * 0.0009765625);
}

void fragment() {
	// LGP 80E3F34 sets GL_ONE/GL_ONE. Keep depth intensity in RGB;
	// texture alpha must not participate in the additive blend.
	vec3 rgb = texture(frames, vec3(UV, frame_index)).rgb;
	COLOR = vec4(rgb * corner_modulation.rgb * corner_modulation.a, 1.0);
}
