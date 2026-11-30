shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never, fog_disabled;
// The shield: an energy shell hugging the car. Bright at its rim (fresnel),
// nearly clear where you look through it at the car, with a slow hexagon
// lattice crawling over it and a ripple running out from where a blow struck.

uniform vec3 tint : source_color = vec3(0.45, 0.85, 1.0);
// 0..1: fades in when raised and flickers as it runs out (CarVisual).
uniform float strength = 1.0;
// Unit direction of the last blocked hit, in the shell's own space.
uniform vec3 hit_dir = vec3(0.0, 0.0, -1.0);
// 0 at the blow, 1 when its ripple has crossed the shell; above 1: none.
uniform float hit_t = 2.0;

varying vec3 local_dir;

void vertex() {
	local_dir = normalize(VERTEX);
}

float hex_lines(vec2 p) {
	p *= vec2(1.0, 1.1547);
	vec2 a = mod(p, vec2(1.0, 1.7320508)) - vec2(0.5, 0.8660254);
	vec2 b = mod(p - vec2(0.5, 0.8660254), vec2(1.0, 1.7320508)) - vec2(0.5, 0.8660254);
	vec2 g = dot(a, a) < dot(b, b) ? a : b;
	g = abs(g);
	float edge = max(dot(g, normalize(vec2(1.0, 1.7320508))), g.x);
	return smoothstep(0.42, 0.5, edge);
}

void fragment() {
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = pow(1.0 - facing, 2.6);
	vec2 cell = vec2(atan(local_dir.x, local_dir.z) * 2.2, local_dir.y * 6.0 + TIME * 0.35);
	float lattice = hex_lines(cell * 1.6) * (0.25 + 0.75 * rim);
	float shimmer = 0.85 + 0.15 * sin(TIME * 11.0 + local_dir.y * 9.0);
	float ripple = 0.0;
	if (hit_t <= 1.0) {
		float away = acos(clamp(dot(local_dir, hit_dir), -1.0, 1.0)) / 3.14159;
		ripple = smoothstep(0.12, 0.0, abs(away - hit_t)) * (1.0 - hit_t) * 2.5;
		ripple += smoothstep(0.25, 0.0, away) * (1.0 - hit_t) * 1.2;
	}
	float glow = (0.05 + rim * 1.1 + lattice * 0.35) * shimmer + ripple;
	ALBEDO = tint * glow * strength * 1.6;
}
