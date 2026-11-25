shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

// LGP 8101454 uses GL_ONE, GL_ONE for its second pass.
varying vec3 pulse;

void vertex() {
	pulse = COLOR.rgb;
}

void fragment() {
	COLOR = vec4(texture(TEXTURE, UV).rgb * pulse, 0.0);
}
