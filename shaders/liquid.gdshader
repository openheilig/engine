shader_type canvas_item;
// FloorView places reflection/water commands after terrain and before sprites.
// No spatial depth/transparent queue may reorder this encoded-space stream.
render_mode unshaded, blend_mix;

// One layer per frame; tile UVs select quarters for the surface and halves
// for reflection. Linear repeat filtering joins adjacent cells.
uniform sampler2DArray frames : filter_linear, repeat_enable;
uniform float frame_count = 1.0;
// LGP 80E3EB2 uses a shared 2ms bucket from the sampled native scene clock.
global uniform int native_liquid_tick;
global uniform int native_liquid_detail;
global uniform bool native_liquid_exterior_day;

// NOT the channel rotation floor_canvas.gdshader has to undo. That one exists
// because SectorView._image uploads FORMAT_RGBA4444 and lets the shader sort
// the channels out; liquid frames are decoded to ordinary RGBA8 on the CPU
// (Liquid._build, render=false), so .rgb is already red, green, blue.
varying vec4 corner_modulation;
varying flat float frame_index;

void vertex() {
	corner_modulation = COLOR;
	frame_index = native_liquid_detail == 0 ? 0.0
		: floor(float(native_liquid_tick) * frame_count * 0.0009765625);
}

void fragment() {
	vec4 c = texture(frames, vec3(UV, frame_index));
	// Explicit vertex varying avoids CanvasItem's implicit default texture
	// modulation. RGBA8 liquid frames need no terrain channel rotation and no
	// source_color/linear conversion inside the encoded-color canvas target.
	// LGP 80E3EB2 chooses white for the unlit daytime surface.
	vec3 tint = native_liquid_exterior_day ? vec3(1.0) : corner_modulation.rgb;
	COLOR = vec4(c.rgb * tint, c.a * corner_modulation.a);
}
