shader_type canvas_item;
// FloorView places reflection/water commands after terrain and before sprites.
// No spatial depth/transparent queue may reorder this encoded-space stream.
render_mode unshaded, blend_mix;

// One layer per animation frame -- 50 for most liquids, 20 for C_LAVA and
// A_SCHWEFEL. repeat_enable because the surface tiles in screen space: the UVs
// are the quad's own pixel coordinates over 128, and cells share lattice
// corners, so the water runs continuously across a sector instead of restarting
// per cell.
uniform sampler2DArray frames : filter_linear, repeat_enable;
uniform float frame_count = 1.0;
// The whole frame set loops once per cycle regardless of length -- retail's
// frame pick is ((ms >> 1) & 0x3FF) * count / 1024, i.e. a fixed 2048 ms
// cycle (row 1011). 50-frame sets run at ~24.4 fps, 20-frame ones at ~9.8.
uniform float cycle_ms = 2048.0;

// NOT the channel rotation floor_canvas.gdshader has to undo. That one exists
// because SectorView._image uploads FORMAT_RGBA4444 and lets the shader sort
// the channels out; liquid frames are decoded to ordinary RGBA8 on the CPU
// (Liquid._build, render=false), so .rgb is already red, green, blue.
varying vec4 corner_modulation;

void vertex() {
	corner_modulation = COLOR;
}

void fragment() {
	// fract before floor, so the frame index cannot drift out of range however
	// long TIME has been running.
	float f = floor(fract(TIME * 1000.0 / cycle_ms) * frame_count);
	vec4 c = texture(frames, vec3(UV, f));
	// Explicit vertex varying avoids CanvasItem's implicit default texture
	// modulation. RGBA8 liquid frames need no terrain channel rotation and no
	// source_color/linear conversion inside the encoded-color canvas target.
	COLOR = vec4(c.rgb * corner_modulation.rgb, c.a * corner_modulation.a);
}
