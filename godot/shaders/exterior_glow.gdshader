// Lit windows and lamps outside: their vertex colour times `energy` (above the glow threshold, so they bloom).
// Far ones dim a little in the haze but stay warm points of light.
shader_type spatial;
render_mode unshaded, fog_disabled;

uniform float energy = 3.0;
uniform float haze_density = 0.006;

varying float view_distance;

void vertex() {
	view_distance = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

void fragment() {
	ALBEDO = COLOR.rgb * energy * mix(1.0, 0.45, 1.0 - exp(-view_distance * haze_density));
}
