// A live screen in the room (the arcade, the PC's monitor): the picture of a SubViewport with scan lines,
// a soft dark edge and a dark glass when the power is off. `energy` sets how bright white enters the tone
// mapper (see ArcadeMachine / RetroPc).
shader_type spatial;
render_mode unshaded, shadows_disabled;

uniform sampler2D screen_tex : source_color, filter_nearest;
uniform sampler2D screen_tex_smooth : source_color, filter_linear;
uniform bool use_smooth = false;      // the PC: linear filtering ("smooth" is a reserved word)
uniform float energy = 1.0;
uniform float power = 1.0;            // 0 = switched off (dark glass), 1 = on
uniform float lines = 240.0;          // scan lines across the height
uniform float line_depth = 0.28;      // how dark the gaps between the lines are
uniform vec3 glass = vec3(0.010, 0.011, 0.013);

void fragment() {
	vec3 picture = use_smooth ? texture(screen_tex_smooth, UV).rgb : texture(screen_tex, UV).rgb;
	float scan = 0.5 + 0.5 * cos(UV.y * lines * 6.2831853);
	picture *= 1.0 - line_depth * (1.0 - scan);
	vec2 d = UV - vec2(0.5);
	float edge = clamp(1.0 - dot(d * vec2(1.1, 1.3), d * vec2(1.1, 1.3)) * 1.25, 0.0, 1.0);
	// A faint reflection of the room on the glass, so a dark screen is not a hole.
	float sheen = 0.012 * smoothstep(0.9, 0.1, UV.y + UV.x * 0.4);
	ALBEDO = mix(glass, picture * edge * energy, power) + vec3(sheen);
}
