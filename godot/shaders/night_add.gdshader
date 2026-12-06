// Soft light on the snow under a lamp or a lit window in the zombie finale (`exterior_add.gdshader` with a fade into
// the fog): added on top of the ground, fainter with distance, as the fog would hide it.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

uniform float energy = 1.0;
uniform float fade_begin = 5.0;
uniform float fade_end = 50.0;

varying float view_distance;

void vertex() {
	view_distance = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

void fragment() {
	ALBEDO = COLOR.rgb * energy * (1.0 - 0.92 * smoothstep(fade_begin, fade_end, view_distance));
}
