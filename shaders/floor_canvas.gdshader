shader_type canvas_item;
render_mode unshaded, blend_mix;

// A,R,G,B retail bytes: no source_color conversion before encoded-space blending.
uniform sampler2DArray tex : filter_linear, repeat_enable;

// Canvas triangle arrays have no UV2. The input color carries scalar corner
// light in R, the independent mask UV in GB, and the art/mask layers packed in
// A as art * LAYER_STRIDE + mask + 1 (mask 0 = none); neither is a display color.
// Per-vertex layers let one material and one draw cover a sector's whole run.
const int LAYER_STRIDE = 4096;
varying float corner_light;
varying vec2 mask_uv;
varying flat int art_layer;
varying flat int mask_layer;

void vertex() {
	corner_light = COLOR.r;
	mask_uv = COLOR.gb;
	int packed = int(round(COLOR.a));
	art_layer = packed / LAYER_STRIDE;
	mask_layer = packed % LAYER_STRIDE - 1;
}

void fragment() {
	vec4 art = texture(tex, vec3(UV, float(art_layer)));
	float coverage = art.r;
	if (mask_layer >= 0) {
		coverage = texture(tex, vec3(mask_uv, float(mask_layer))).r;
	}
	COLOR = vec4(art.gba * corner_light, coverage);
}
