shader_type canvas_item;
render_mode unshaded;

uniform sampler2D edge_art : filter_linear, repeat_disable;
uniform sampler2D edge_tones : filter_linear, repeat_disable;
uniform bool gold = false;
uniform bool selector = false;
uniform bool right = false;
// Canvas px the panel spans outward from the seam.
uniform float wing_width = 170.667;
uniform float band_height = 0.0;
// Top or bottom band instead of a side wing.
uniform bool band = false;
uniform bool bottom = false;

float hash21(vec2 v) {
	vec3 p = fract(vec3(v.xyx) * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1, 0)), f.x),
		mix(hash21(i + vec2(0, 1)), hash21(i + vec2(1)), f.x), f.y);
}

float strata(vec2 p) {
	return 0.54 * noise(p) + 0.26 * noise(p * 2.19 + 21.0)
		+ 0.13 * noise(p * 4.93 - 9.0) + 0.07 * noise(p * 9.07 + 13.0);
}

vec3 water(vec2 p, vec3 tint) {
	float ripple = noise(p * vec2(0.033, 0.29) + vec2(sin(TIME * 0.85), 0.0));
	float broken_light = noise(p * vec2(0.023, 0.15) - vec2(TIME * 0.09, 0));
	return tint * (0.50 + strata(p * vec2(0.032, 0.14)) * 0.70)
		+ vec3(0.19, 0.21, 0.18) * smoothstep(0.49, 0.89, ripple) * broken_light;
}

// A pointed leaf with a central crease and a broken edge highlight.
vec4 leaf(vec2 p, vec2 base, vec2 tip, float breadth, vec3 tint) {
	vec2 long_axis = tip - base;
	vec2 d = p - base;
	float u = dot(d, long_axis) / dot(long_axis, long_axis);
	float v = dot(d, normalize(vec2(long_axis.y, -long_axis.x)));
	float width = breadth * pow(max(0.0, 4.0 * u * (1.0 - u)), 0.83) * (1.15 - 0.46 * u);
	float texture = strata(p * vec2(0.17, 0.11));
	float mask = smoothstep(-1.3, 0.8, width - abs(v) + (texture - 0.5) * 3.0)
		* step(0.0, u) * step(u, 1.0);
	float fold = smoothstep(-2.0, 10.0, v + 1.2) * 0.36
		+ 0.16 * exp(-abs(v) * 0.43);
	return vec4(tint * (0.65 + fold + texture * 0.39), mask);
}

vec3 basic_side(vec2 p, float seed) {
	float clouds = strata(vec2(p.x * 0.016, p.y * 0.025) + seed);
	vec3 sky = mix(vec3(0.65, 0.67, 0.85), vec3(0.91, 0.92, 0.98),
		0.58 * clouds + 0.40 * clamp(p.y / 150.0, 0.0, 1.0));
	float treetops = (right ? 147.0 : 151.0) + 32.0 * (strata(vec2(p.x * 0.034 + seed, 7.3)) - 0.45);
	float branches = strata(p * vec2(0.064, 0.050) + seed);
	float canopy = strata(p * vec2(0.035, 0.027) + seed + branches * 1.8);
	vec3 forest = mix(vec3(0.066, 0.13, 0.041), vec3(0.41, 0.52, 0.24), canopy * canopy);
	float haze = 1.0 - smoothstep(treetops, treetops + 120.0, p.y);
	forest = mix(forest, vec3(0.55, 0.64, 0.48), haze * 0.66);
	forest += vec3(0.12, 0.14, 0.072) * smoothstep(0.50, 0.78, branches);
	float leaves = noise(p * vec2(0.36, 0.27) + branches * 4.0);
	forest += vec3(0.15, 0.18, 0.093) * (smoothstep(0.54, 0.89, leaves) - 0.21)
		* smoothstep(treetops, treetops + 38.0, p.y);
	vec3 color = mix(sky, forest, smoothstep(treetops - 2.5, treetops + 5.0, p.y + branches * 18.0));
	float bend = right ? 150.0 : 132.0;
	vec2 slab = (p - vec2(bend, right ? 500.0 : 531.0)) / vec2(105.0, right ? 77.0 : 55.0);
	slab.x += 0.71 * slab.y;
	float outline = 1.0 - max(abs(slab.x) * 0.86 + abs(slab.y) * 0.63, abs(slab.y))
		+ (strata(p * 0.052 + seed) - 0.5) * 0.34;
	float stone = strata(vec2(p.x + p.y * 0.53, p.y - p.x * 0.21) * 0.09 + seed);
	vec3 stone_color = mix(vec3(0.22, 0.22, 0.16), vec3(0.70, 0.65, 0.49), stone);
	stone_color *= 1.22 - 0.43 * clamp(slab.y + 0.47, 0.0, 1.0);
	color = mix(color, stone_color, smoothstep(-0.02, 0.07, outline));
	if (right) {
		vec2 foot = vec2(196.0, 600.0);
		vec4 a = leaf(p, foot, vec2(91, 365), 29.0, vec3(0.12, 0.24, 0.08));
		vec4 b = leaf(p, foot, vec2(37, 474), 42.0, vec3(0.21, 0.33, 0.09));
		vec4 c = leaf(p, foot, vec2(111, 593), 27.0, vec3(0.16, 0.24, 0.052));
		color = mix(color, a.rgb, a.a);
		color = mix(color, b.rgb, b.a);
		color = mix(color, c.rgb, c.a);
	}
	float shoreline = (right ? 655.0 : 629.0) + 12.0 * (strata(vec2(p.x * 0.04, seed)) - 0.5);
	return mix(color, water(p, vec3(0.41, 0.42, 0.34)), smoothstep(shoreline - 11.0, shoreline + 8.0, p.y));
}

vec3 gold_side(vec2 p, float seed) {
	float warp = 32.0 * (strata(p * vec2(0.023, 0.015) + seed) - 0.5);
	vec2 rock = vec2(p.x + p.y * (right ? -0.29 : 0.31) + warp, p.y + warp * 1.4);
	float folds = strata(rock * vec2(0.044, 0.021) + seed);
	float fissures = abs(noise(rock * vec2(0.085, 0.019) + seed) - 0.48);
	float grain = strata(p * vec2(0.17, 0.14) + seed);
	float crevice = smoothstep(0.018, 0.115, fissures);
	vec3 slate = mix(vec3(0.035, 0.064, 0.073), vec3(0.27, 0.34, 0.38),
		pow(folds, 1.8) * (0.39 + 0.99 * crevice));
	slate *= 0.58 + grain * 0.83;
	float moss = smoothstep(0.48, 0.69, strata(rock * vec2(0.055, 0.031) + seed * 2.36))
		* smoothstep(0.39, 0.62, grain);
	float ledge = smoothstep(462.0, 578.0, p.y + warp * 2.0) * (1.0 - smoothstep(630.0, 670.0, p.y));
	slate += vec3(0.085, 0.094, 0.055) * ledge * (0.50 + folds);
	slate = mix(slate, vec3(0.13, 0.25, 0.073) * (0.78 + grain),
		moss * (right ? 0.69 : 0.41) * (0.60 + ledge * 0.4));
	float shoreline = 675.0 + (right ? -10.0 : 0.0) + warp * 0.36;
	return mix(slate, water(p, vec3(0.17, 0.23, 0.24)), smoothstep(shoreline - 11.0, shoreline + 12.0, p.y));
}

vec3 selector_side(vec2 p, float seed) {
	float warp = (strata(p * vec2(0.026, 0.018) + seed) - 0.5) * 47.0;
	vec2 rock = vec2(p.x + p.y * (right ? -0.27 : 0.36) + warp, p.y + warp * 1.4);
	float facets = strata(rock * vec2(0.051, 0.038) + seed);
	float chips = strata(rock * vec2(0.19, 0.16) - seed);
	float splits = abs(noise(rock * vec2(0.069, 0.018) + seed) - 0.47);
	float surface = (0.32 + 0.68 * smoothstep(0.013, 0.14, splits)) * facets * (0.41 + 0.86 * chips);
	vec3 low = gold ? vec3(0.022, 0.042, 0.070) : vec3(0.018, 0.021, 0.024);
	vec3 high = gold ? vec3(0.29, 0.39, 0.51)
		: (right ? vec3(0.23, 0.25, 0.125) : vec3(0.20, 0.25, 0.27));
	vec3 color = mix(low, high, surface);
	float mist_top = gold ? (right ? 386.0 : 351.0) : (right ? 562.0 : 438.0);
	float mist_end = gold ? 572.0 : 691.0;
	float drift = 48.0 * (strata(vec2(p.x * 0.016 - TIME * 0.045, p.y * 0.032) + seed) - 0.5);
	float mist = smoothstep(mist_top - 95.0, mist_top + 26.0, p.y + drift)
		* (1.0 - smoothstep(mist_end - 98.0, mist_end + 72.0, p.y + drift));
	vec3 haze = gold ? vec3(0.57, 0.69, 0.79) : vec3(0.49, 0.51, 0.45);
	float ground = smoothstep(mist_end - 71.0, mist_end + 10.0, p.y);
	vec3 basin = water(p, gold ? vec3(0.085, 0.16, 0.22) : vec3(0.37, 0.36, 0.31));
	color = mix(color, basin, ground);
	color = mix(color, haze * (0.78 + chips * 0.26), mist * (gold ? 0.86 : 0.43));
	if (right && !gold) {
		vec4 a = leaf(p, vec2(164, 151), vec2(22, 43), 23.0, vec3(0.13, 0.18, 0.059));
		vec4 b = leaf(p, vec2(176, 267), vec2(48, 170), 28.0, vec3(0.12, 0.19, 0.067));
		color = mix(color, a.rgb, a.a * 0.74);
		color = mix(color, b.rgb, b.a * 0.68);
	}
	return color;
}


void fragment() {
	// Scenery continues outward in canvas px; d keeps the seam blends tuned
	// for the 16:9 wing (170.667 px) and saturates beyond it.
	float d;
	vec3 color;
	if (band) {
		float t = (bottom ? UV.y : 1.0 - UV.y) * band_height;
		vec2 p = vec2(UV.x * 1024.0, bottom ? 768.0 + t : -t);
		d = t / 170.667;
		float seed = bottom ? 23.91 : 61.74;
		vec3 authored = selector ? selector_side(p, seed) : (gold ? gold_side(p, seed) : basic_side(p, seed));
		vec3 tones = texture(edge_tones, vec2(UV.x, 0.5)).rgb;
		float match_strength = selector ? 0.70 : (gold ? 0.57 : 0.62);
		color = mix(authored, tones, match_strength * (1.0 - smoothstep(0.0, 0.85, d)));
		color += (hash21(floor(p * 1.24) + seed) - 0.5) * 0.04;
		color = mix(texture(edge_art, vec2(UV.x, 0.0)).rgb, color, smoothstep(0.0, 0.031, d));
		if (selector) {
			color *= 1.0 - 0.26 * smoothstep(0.24, 1.0, d);
		}
	} else {
		vec2 p = vec2((right ? UV.x : 1.0 - UV.x) * wing_width, UV.y * 768.0);
		d = p.x / 170.667;
		float seed = right ? 41.38 : 8.27;
		float grain = hash21(floor(p * 1.24) + seed) - 0.5;
		vec3 authored;
		if (selector) {
			authored = selector_side(p, seed);
			vec3 tones = texture(edge_tones, vec2(0.5, UV.y)).rgb;
			float fog_bank = smoothstep(0.39, 0.53, UV.y) * (1.0 - smoothstep(0.72, 0.84, UV.y));
			float match_strength = gold ? 0.70 + 0.23 * fog_bank : 0.70;
			color = mix(authored, tones, match_strength * (1.0 - smoothstep(0.0, 0.85, d)));
			color += grain * 0.038;
			if (d < 0.027) {
				vec3 near_edge = texture(edge_art, vec2(0.0, UV.y)).rgb;
				color = mix(near_edge, color, smoothstep(0.0, 0.027, d));
			}
			color *= 1.0 - 0.26 * smoothstep(0.24, 1.0, d);
		} else if (gold) {
			authored = gold_side(p, seed);
			vec3 near_edge = texture(edge_art, vec2(0.0, UV.y)).rgb;
			float row = UV.y + (noise(p * vec2(0.035, 0.057) + seed) - 0.5) * 0.035;
			// Grade the new landscape with a regional palette, not a pulled-out final column.
			vec3 palette = (texture(edge_art, vec2(0.37, row - 0.024)).rgb
				+ texture(edge_art, vec2(0.79, row - 0.012)).rgb
				+ texture(edge_art, vec2(0.54, row)).rgb
				+ texture(edge_art, vec2(0.88, row + 0.013)).rgb
				+ texture(edge_art, vec2(0.26, row + 0.025)).rgb) * 0.20;
			color = mix(authored, palette, 0.57 * (1.0 - smoothstep(0.0, 0.80, d)));
			color += grain * 0.055;
			color = mix(near_edge, color, smoothstep(0.0, 0.022, d));
		} else {
			authored = basic_side(p, seed);
			// Blend broad color without drawing a row of retail pixels across the new scenery.
			vec3 tones = texture(edge_tones, vec2(0.5, UV.y)).rgb;
			color = mix(authored, tones, 0.62 * (1.0 - smoothstep(0.0, 0.65, d)));
			color += grain * mix(0.017, 0.044, smoothstep(132.0, 185.0, p.y));
			if (d < 0.031) {
				vec3 near_edge = texture(edge_art, vec2(0.0, UV.y)).rgb;
				color = mix(near_edge, color, smoothstep(0.0, 0.031, d));
			}
		}
	}
	color *= (1.0 - (gold ? 0.24 : 0.11) * smoothstep(0.43, 1.0, d));
	COLOR = vec4(color, 1.0);
}
