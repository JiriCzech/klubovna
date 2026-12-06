// The world outside the window: unlit, its moonlight is already in the vertex colours (see
// `blender/scripts/room_engine/exterior.py`). Far things fade into the night haze, which matches the sky's
// horizon colour.
shader_type spatial;
render_mode unshaded, cull_back, fog_disabled;

uniform float energy = 1.0;
uniform vec3 haze_color : source_color = vec3(0.05, 0.07, 0.12);
uniform float haze_density = 0.010;
uniform float haze_max = 0.85;

varying float view_distance;

void vertex() {
	view_distance = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

void fragment() {
	float haze = haze_max * (1.0 - exp(-max(view_distance - 8.0, 0.0) * haze_density));
	ALBEDO = mix(COLOR.rgb * energy, haze_color, haze);
}
