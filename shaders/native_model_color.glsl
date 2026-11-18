#[compute]
#version 450

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba16f, set = 0, binding = 0) uniform image2D color_buffer;
layout(push_constant, std430) uniform Parameters {
	vec4 extent_and_decode;
} parameters;

vec3 to_encoded(vec3 c) {
	return mix(c * 12.92, 1.055 * pow(max(c, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055,
		step(vec3(0.0031308), c));
}

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void main() {
	ivec2 point = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(point, ivec2(parameters.extent_and_decode.xy)))) { return; }
	vec4 color = imageLoad(color_buffer, point);
	// Accumulator RGB is not associated with alpha after additive emission.
	// Never unpremultiply, erase alpha-zero RGB or change coverage alpha.
	color.rgb = parameters.extent_and_decode.z > 0.5
		? to_linear(clamp(color.rgb, vec3(0.0), vec3(1.0))) : to_encoded(color.rgb);
	imageStore(color_buffer, point, color);
}
