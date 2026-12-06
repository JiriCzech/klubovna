// Soft light on the snow under a lamp or a lit window: its vertex colour is added on top of the ground.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

uniform float energy = 1.0;

void fragment() {
	ALBEDO = COLOR.rgb * energy;
}
