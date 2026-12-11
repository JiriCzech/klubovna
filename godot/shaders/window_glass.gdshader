// A window's glass on a winter night, seen from both sides: a faint cold sheen that grows at glancing angles, and frost
// creeping in from the corners and the lower edge of each pane. `panes` is the sash's grid (columns, rows); UV runs
// over the whole glass.
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec2 panes = vec2(2.0, 3.0);
uniform vec2 glass_size = vec2(1.6, 1.0);
uniform vec3 sheen_color : source_color = vec3(0.10, 0.13, 0.20);
uniform float sheen = 0.07;
uniform float sheen_glancing = 0.38;
uniform vec3 frost_color : source_color = vec3(0.34, 0.40, 0.52);
uniform float frost = 0.62;
uniform float frost_reach = 0.085;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void fragment() {
	vec2 cell = UV * panes;
	vec2 pane = fract(cell);
	vec2 pane_size = glass_size / panes;
	// Metres from this pane's nearest side edge, its lower edge and its nearest corner.
	float side = min(pane.x, 1.0 - pane.x) * pane_size.x;
	float low = (1.0 - pane.y) * pane_size.y;
	float high = pane.y * pane_size.y;
	float corner = length(vec2(side, min(low, high)));
	vec2 grain = UV * glass_size;
	float rough = 0.55 * noise(grain * 38.0 + floor(cell) * 7.3) + 0.30 * noise(grain * 95.0) + 0.15 * noise(grain * 210.0);
	float reach = frost_reach * (0.55 + 0.9 * rough);
	float ice = 1.0 - smoothstep(reach * 0.35, reach * 1.9, corner);
	ice = max(ice, 0.8 * (1.0 - smoothstep(reach * 0.15, reach * 0.9, low)));
	ice = max(ice, 0.35 * (1.0 - smoothstep(0.0, reach * 0.45, side)));
	ice *= 0.55 + 0.45 * rough;
	float glancing = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 3.0);
	float shine = sheen + sheen_glancing * glancing;
	ALBEDO = mix(sheen_color, frost_color, clamp(ice * 1.4, 0.0, 1.0));
	ALPHA = clamp(max(shine, frost * ice), 0.0, 0.85);
}
