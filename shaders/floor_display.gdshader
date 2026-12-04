shader_type spatial;
// An opaque, far-plane background. Normal depth writes/testing keep opaque
// objects in front regardless of submission order; the floor itself used no depth.
render_mode unshaded, cull_disabled, fog_disabled;

uniform sampler2D image : filter_nearest, repeat_disable;
uniform float night = 0.0;
uniform vec3 weather = vec3(0.0); // Rain, fog and snow strength.
uniform float weather_time = 0.0;

float noise_cell(vec2 p) {
	vec3 h = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	return fract((h.x + h.y) * h.z);
}

float particles(vec2 p, float t, bool snow) {
	float spacing = snow ? 18.0 : 22.0;
	p.x += snow ? 3.0 * sin(p.y / 85.0 + t) : -0.23 * p.y;
	p.y -= t * (snow ? 32.0 : 365.0);
	vec2 cell = floor(p / spacing);
	vec2 offset = vec2(noise_cell(cell), noise_cell(cell + 7.0)) * 0.6 + 0.2;
	vec2 d = (fract(p / spacing) - offset) * spacing;
	return snow ? 1.0 - smoothstep(0.5, 1.9, length(d))
		: (1.0 - smoothstep(0.3, 1.1, abs(d.x))) * (1.0 - smoothstep(0.0, 6.0, abs(d.y)));
}

vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void fragment() {
	// The RGBA8 viewport holds the already-composited, encoded retail RGB.
	// Decode exactly once before Forward+ applies its normal output transfer.
	vec3 rgb = texture(image, UV).rgb * mix(vec3(1.0), vec3(0.43, 0.49, 0.65), night);
	vec2 p = SCREEN_UV * VIEWPORT_SIZE * (768.0 / VIEWPORT_SIZE.y);
	if (weather.x > 0.0) {
		rgb *= 1.0 - 0.28 * weather.x;
		rgb = mix(rgb, vec3(0.72, 0.80, 0.86), weather.x * particles(p, weather_time, false));
	}
	if (weather.y > 0.0) {
		vec2 q = p / 164.0 + weather_time * vec2(0.045, 0.028);
		vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(q));
		vec2 i = floor(q);
		float mist = mix(mix(noise_cell(i), noise_cell(i + vec2(1,0)), f.x),
			mix(noise_cell(i + vec2(0,1)), noise_cell(i + vec2(1)), f.x), f.y);
		rgb = mix(rgb, vec3(0.65, 0.70, 0.72) * (1.0 - 0.48 * night), weather.y * (0.25 + 0.65 * mist));
	}
	if (weather.z > 0.0) {
		rgb = mix(rgb, vec3(0.94, 0.96, 1.0), sqrt(weather.z) * particles(p, weather_time, true));
	}
	ALBEDO = srgb_to_linear(rgb);
}
