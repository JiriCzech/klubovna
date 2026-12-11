// A sheet of flames in the stove's firebox (`StoveView` stands a few of them among the wood): additive, drawn on
// a quad with u across and v down (Godot's QuadMesh). `level` 0..1 is how high the flames stand.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform float level : hint_range(0.0, 1.0) = 1.0;
uniform float energy = 1.0;
uniform float fire_time = 0.0;
uniform float seed = 0.0;
// How fast the flames climb (sheets of noise per second) and how many tongues stand side by side.
uniform float climb = 1.5;
uniform float tongues = 3.2;

float hash(vec2 p) {
	uvec2 q = uvec2(ivec2(floor(p))) * uvec2(1597334673u, 3812015801u);
	uint n = (q.x ^ q.y) * 1597334673u;
	return float(n) * (1.0 / 4294967295.0);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	return noise(p) * 0.55 + noise(p * 2.1 + vec2(7.3, 1.9)) * 0.30 + noise(p * 4.3 + vec2(2.1, 9.4)) * 0.15;
}

void fragment() {
	float h = 1.0 - UV.y;                       // 0 at the foot of the flames, 1 at the top of the sheet
	float x = UV.x - 0.5;
	float reach = max(level, 0.02);
	// Tongues: noise that climbs, pulled thinner towards the top and towards the sides.
	float sway = (noise(vec2(h * 2.0 - fire_time * 0.9, seed)) - 0.5) * 0.16 * h;
	float n = fbm(vec2((UV.x + sway) * tongues + seed * 13.0, h * 2.6 - fire_time * climb + seed * 5.0));
	float body = n * 1.25 + 0.42 - h / reach * 1.15 - abs(x) * (1.5 + 2.2 * h);
	float a = smoothstep(0.0, 0.30, body);
	a *= smoothstep(0.0, 0.06, h) * smoothstep(0.5, 0.40, abs(x));
	float core = smoothstep(0.25, 0.95, body);
	vec3 color = mix(vec3(1.0, 0.24, 0.03), vec3(1.0, 0.62, 0.14), smoothstep(0.05, 0.45, body));
	color = mix(color, vec3(1.0, 0.80, 0.38), core * 0.5);
	ALBEDO = color * a * energy * (0.35 + 0.65 * smoothstep(0.0, 0.25, level));
}
