#[vertex]
#version 450

void main() {
	vec2 corner = vec2((gl_VertexIndex << 1) & 2, gl_VertexIndex & 2);
	gl_Position = vec4(corner * 2.0 - 1.0, 0.0, 1.0);
}

#[fragment]
#version 450

layout(set = 0, binding = 0) uniform sampler2D source_color_buffer;
layout(location = 0) out vec4 output_color;
layout(push_constant, std430) uniform Parameters {
	ivec4 mode;
} parameters;

vec3 to_encoded(vec3 c) {
	return mix(c * 12.92, 1.055 * pow(max(c, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055,
		step(vec3(0.0031308), c));
}

void main() {
	vec4 color = texelFetch(source_color_buffer, ivec2(gl_FragCoord.xy), 0);
	if (parameters.mode.x == 0) {
		color.rgb = to_encoded(color.rgb);
	} else if (parameters.mode.x == 1) {
		// HDR2D keeps this capture linear at output; these are already encoded
		// native framebuffer values. Clamp RGB but never erase alpha-zero RGB.
		color.rgb = clamp(color.rgb, vec3(0.0), vec3(1.0));
	}
	output_color = color;
}
