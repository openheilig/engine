shader_type canvas_item;
render_mode unshaded, blend_add;

// Native780 flags19: sourceONE,destONE (83B41F2), NOT SRC_ALPHA,ONE.
// Godot's additive path uses SRC_ALPHA; alpha1 reproduces sourceONE exactly.
// Keep vertex diffuse separately because canvas COLOR includes texture alpha.
varying vec4 native_diffuse;
void vertex() {
	native_diffuse = COLOR;
}
void fragment() {
	COLOR = vec4(texture(TEXTURE, UV).rgb * native_diffuse.rgb, 1.0);
}
