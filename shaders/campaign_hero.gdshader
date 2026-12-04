shader_type spatial;
render_mode unshaded, cull_back, fog_disabled;

#include "res://shaders/gear_fx.gdshaderinc"

uniform sampler2D skin : filter_linear, repeat_enable;
uniform vec3 plain_color = vec3(1.0);
uniform bool textured = true;
instance uniform bool highlighted = false;
varying vec3 vertex_light;

vec3 directional(vec3 n, vec3 l, vec3 color, float ambient) {
	float diffuse = max(dot(n, l), 0.0);
	float specular = diffuse > 0.0
		? pow(max(dot(n, normalize(l + vec3(0.0, 0.0, 1.0))), 0.0), 38.4) : 0.0;
	return color * (ambient + diffuse + specular);
}

void vertex() {
	vec3 n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	// 859F4B4: opposing cave-blue directions. 85A0460 zeros the second
	// light for unselected models except while the pointer is over them.
	// Match the fixed-function pass's dim fill before adding the hover light.
	vertex_light = 0.28 * directional(n, vec3(0.408248, 0.816497, -0.408248), vec3(0.6, 0.9, 1.0), 0.1);
	if (highlighted) {
		vertex_light += vec3(0.12) + directional(n, vec3(0.0, 0.707107, 0.707107), vec3(0.65, 0.8, 1.0), 0.0);
	}
	vertex_light = min(vertex_light, vec3(1.0));
}

void fragment() {
	vec4 texel = textured ? texture(skin, UV) : vec4(plain_color, 1.0);
	if (gear_mode != 0) {
		texel = gear_color(UV, texel, vertex_light);
	} else {
		texel.rgb *= vertex_light;
	}
	if (texel.a <= 64.0 / 255.0) { discard; }
	vec3 encoded = texel.rgb;
	ALBEDO = mix(encoded / 12.92, pow((encoded + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), encoded));
}
