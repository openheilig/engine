shader_type canvas_item;
render_mode unshaded;

uniform sampler2D basin : filter_linear, repeat_disable;
uniform sampler2D reflection_map : filter_linear, repeat_disable;
uniform bool reflection_enabled = true;
uniform float ripple_time = 0.0;
uniform bool planar_uv = false;
uniform sampler2D height_field : filter_linear, repeat_disable;

// shortcut: the selectors still use analytic waves; bind their own basin grid
// when sharing the native disturbance and reset schedule with the title.
vec2 ripple_slope(vec2 p, vec2 origin, float time) {
	vec2 delta = p - origin;
	float radius = max(length(delta), 0.001);
	float front = radius - 17.0 * time;
	float envelope = exp(-0.023 * front * front) * max(1.0 - time * 0.25, 0.0);
	return delta / radius * (0.16 * envelope * sin(front * 1.65));
}

vec3 refracted(vec3 normal, vec3 incoming) {
	// 84FE570 fills negative dot entries with the grazing-angle sample.
	const float eta = 0.75018758;
	float c = floor(max(dot(normal, incoming), 0.0) * 255.0) / 256.0;
	return -eta * incoming - (sqrt(1.0 - eta * eta * (1.0 - c * c)) - eta * c) * normal;
}

vec2 project_dome(vec2 p, vec3 normal) {
	vec3 from = vec3(p.x, -20.0, p.y);
	float c = dot(from, from) - 1225.0;
	if (c >= 0.0) { return p; }
	vec3 ray = refracted(normal, vec3(0.0, 1.0, 0.0));
	float b = dot(from, ray);
	return p + ray.xz * (sqrt(b * b - c) - b);
}

float jacobian(vec2 p) {
	vec2 dx = dFdx(p);
	vec2 dy = dFdy(p);
	return abs(dx.x * dy.y - dx.y * dy.x);
}

void fragment() {
	// Inverse of cConsoleFX's selector-specific projection (8541A2E):
	// 69.7 horizontal degrees, .75x vertical, 1.63 radians, 47.9 / 12.4.
	float a = 1.63;
	float ray_y = (UV.y * 2.0 - 1.0) * tan(radians(69.7 * 0.75 * 0.5));
	float denominator = cos(a) + ray_y * sin(a);
	float z = (ray_y * 47.9 - 12.4) / max(denominator, 0.0001);
	float depth = 47.9 - z * sin(a);
	float x = (UV.x * 2.0 - 1.0) * depth * tan(radians(69.7 * 0.5));
	if (!planar_uv && (denominator <= 0.0 || max(abs(x), abs(z)) > 32.0 || depth < 10.0)) { discard; }
	vec2 p = planar_uv ? (UV - vec2(0.5)) * 64.0 : vec2(x, z);
	vec2 slope;
	if (planar_uv) {
		vec2 uv = UV * (63.0/64.0) + 0.5/64.0;
		const vec2 step_size = vec2(1.0/64.0,0.0);
		slope = vec2(texture(height_field,uv-step_size).r-texture(height_field,uv+step_size).r,
			texture(height_field,uv-step_size.yx).r-texture(height_field,uv+step_size.yx).r);
	} else {
		slope = ripple_slope(p, vec2(-10.0, 3.0), mod(ripple_time, 3.8));
		slope += ripple_slope(p, vec2(13.0, 8.0), mod(ripple_time + 1.6, 4.4));
	}
	vec3 n = normalize(vec3(slope.x, 1.0, slope.y));
	vec3 transmission = refracted(n, normalize(vec3(-p.x, -60.0, -p.y)));
	vec3 base = texture(basin, (p + transmission.xz * 20.0) / 64.0 + 0.5).rgb;
	vec2 projected = project_dome(p, n);
	if (reflection_enabled) {
		// Native draws reflected UVs on displaced vertices. Invert that
		// displacement locally; sampling at projected would send them away.
		vec4 reflected = texture(reflection_map, (2.0 * p - projected) / 64.0 + 0.5);
		base = mix(base, reflected.rgb, reflected.a);
	}
	// 84FF1D8 bins the squared projected cell area for the additive pass.
	float area = jacobian(projected) / max(jacobian(p), 0.00001);
	area *= 4096.0 / 3969.0;
	float bin = floor(4.0 * area * area);
	if (bin < 16.0) {
		base = min(base + vec3(floor(196.0 / (bin + 1.0)) / 255.0), vec3(1.0));
	}
	COLOR = vec4(base, 1.0);
}
