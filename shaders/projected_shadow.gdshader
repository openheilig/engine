shader_type spatial;
render_mode blend_mix, unshaded, depth_draw_always, cull_disabled, world_vertex_coords, fog_disabled, shadows_disabled;
// cGranny::renderShadow (LGP 0x080FDBDC): the posed body flattened onto the
// actor's ground plane by retail matrix rows z=(0.5,-0.5,0), t=(-h/2,h/2,h),
// constant black diffuse. Retail masks overlaps with renderstate it sets up
// first; stencil_mode does not draw in this capture target, so depth writes on
// the shared plane stand in for it (coplanar overlap can still darken).
// Alpha is provisional (renderstate values unread; see parity ledger).
instance uniform bool native_encoded_target : instance_index(0) = false;
uniform mat4 shadow_xform;
uniform float shadow_alpha = 0.5;

void vertex() {
	VERTEX = (shadow_xform * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	ALBEDO = vec3(0.0);
	ALPHA = shadow_alpha;
}
