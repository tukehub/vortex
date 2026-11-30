shader_type spatial;
render_mode unshaded, cull_disabled;
// Chevrons on a board coloured by how hard the bend is (vertex COLOR.rgb:
// amber, orange, red), repeating along the band. UV.x grows in the race
// direction, one chevron per unit, so every chevron points the way to go.
// A brighter band of light runs along the board the same way, faster on
// harder bends (COLOR.a), like the chase lights on a circuit's corner boards.

uniform sampler2D sign_face : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float sweep_speed = 1.4;

void fragment() {
	vec3 face = texture(sign_face, UV).rgb;
	// The source board is amber with black chevrons: keep the black, recolour the rest.
	float board = smoothstep(0.3, 0.6, face.r);
	float chase = smoothstep(0.7, 1.0, fract(UV.x * 0.25 - TIME * sweep_speed * (0.5 + COLOR.a)));
	vec3 lit = COLOR.rgb * (0.9 + 0.55 * chase);
	ALBEDO = mix(face * 0.35, lit, board);
}
