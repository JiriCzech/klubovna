// Glowing things: neon tubes, bulbs, screens. Colour comes from the vertex colour (and a texture
// for screens); `energy` above 1 feeds the glow.
shader_type spatial;
render_mode unshaded;

uniform sampler2D tex : source_color, hint_default_white, filter_linear_mipmap;
uniform float energy = 1.0;

void fragment() {
	ALBEDO = texture(tex, UV).rgb * COLOR.rgb * energy;
}
