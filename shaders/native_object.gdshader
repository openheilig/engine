shader_type spatial;
render_mode unshaded, cull_front, fog_disabled, depth_draw_always;

#include "res://shaders/gear_fx.gdshaderinc"

// Native scene initialization creates the directional light from (1,-1,-3).
// LGP sub_80E7416 selects ambient by item category; the caller supplies it.
// Material shininess is 30 * 1.28 (sub_8053F3C).
uniform mat3 native_view_vector_from_world = mat3(1.0);
uniform mat3 native_view_normal_from_world = mat3(1.0);
uniform vec3 light_direction;
uniform vec3 half_vector;
uniform float ambient_value = 1.0;
uniform sampler2D skin : filter_linear, repeat_enable;
// Private model target owns this per-mesh flag, including late gear admission.
instance uniform bool native_encoded_target : instance_index(0) = false;
instance uniform float native_hover_ambient : instance_index(1) = -1.0;
instance uniform vec4 native_pistol_light : instance_index(2) = vec4(0.0);
varying vec3 vertex_light;

float pistol_light_term(vec3 normal, vec3 delta) {
	float distance_squared = dot(delta, delta);
	if (distance_squared <= 0.0) { return 0.0; }
	vec3 direction = delta * inversesqrt(distance_squared);
	float diffuse = dot(normal, direction);
	if (!(diffuse > 0.0)) { return 0.0; }
	vec3 half_direction = direction + vec3(0.0, 0.0, 1.0);
	float half_squared = dot(half_direction, half_direction);
	float specular = half_squared > 0.0
		? pow(max(dot(normal, half_direction) * inversesqrt(half_squared), 0.0), 38.4) : 0.0;
	return (diffuse + specular) / (1.0 + 0.000125 * distance_squared);
}

void vertex() {
	if (ambient_value == 1.0 && native_hover_ambient < 0.0 && native_pistol_light.w <= 0.0) {
		vertex_light = vec3(1.0);
	} else {
		// NORMAL is already skinned. Undo only the synthetic world projection,
		// retaining each body's or socket mesh's own actor transform.
		vec3 normal = normalize(native_view_normal_from_world * MODEL_NORMAL_MATRIX * NORMAL);
		float diffuse = dot(normal, light_direction);
		float specular = diffuse > 0.0
			? pow(max(dot(normal, half_vector), 0.0), 38.4) : 0.0;
		float ambient = native_hover_ambient >= 0.0 ? native_hover_ambient : ambient_value;
		float light_sum = ambient + max(diffuse, 0.0) + specular;
		if (native_pistol_light.w > 0.0) {
			vec3 position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
			vec3 delta = native_view_vector_from_world * (native_pistol_light.xyz - position);
			light_sum += pistol_light_term(normal, delta);
		}
		vertex_light = vec3(clamp(light_sum, 0.0, 1.0));
	}
}

vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void fragment() {
	// ModelView requests decode_texture(..., false): ordinary RGBA8.
	// Filter encoded RGB, apply native lighting, then enter Godot's linear space.
	vec4 texel = texture(skin, UV);
	if (gear_mode != 0) {
		texel = gear_color(UV, texel, vertex_light);
	} else {
		if (texel.a <= 64.0 / 255.0) { discard; }
		texel.rgb *= vertex_light;
	}
	if (texel.a <= 0.0) { discard; }
	ALBEDO = native_encoded_target ? texel.rgb : srgb_to_linear(texel.rgb);
	ALPHA = texel.a;
}
