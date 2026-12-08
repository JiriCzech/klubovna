// A live screen in the room (the arcade, the PC's monitor): the picture of a SubViewport with scan lines,
// a soft dark edge and a dark glass when the power is off. `energy` sets how bright white enters the tone
// mapper (see ArcadeMachine / RetroPc).
//
// The arcade also uses the neon extras (all off by default, so the PC is unchanged): `bloom` (a halo round
// bright pixels, from the linear copy of the picture), `curve` (the tube's bulge; the corners go dark like a
// bezel), `mask` (a fine RGB phosphor stripe), `flicker`, and `squeeze` (the picture shrinking to a bright line
// when the power goes, 1 = full picture).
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
uniform vec2 texel = vec2(0.005, 0.0041667);    // one pixel of the picture in UV (1 / its size)
uniform float bloom = 0.0;
uniform float curve = 0.0;
uniform float mask = 0.0;
uniform float flicker = 0.0;
uniform float squeeze = 1.0;
uniform float sheen_level = 0.012;   // the faint room reflection on the glass

vec3 halo(vec2 uv) {
	vec3 sum = vec3(0.0);
	for (int ring = 1; ring <= 2; ring++) {
		float reach = float(ring) * 1.8;
		for (int i = 0; i < 8; i++) {
			float a = float(i) * 0.785398 + float(ring) * 0.39;
			sum += texture(screen_tex_smooth, uv + vec2(cos(a), sin(a)) * texel * reach).rgb * (ring == 1 ? 0.6 : 0.4);
		}
	}
	return sum / 8.0;
}

void fragment() {
	vec2 uv = UV;
	vec2 d = uv - vec2(0.5);
	if (curve > 0.0) {
		d *= 1.0 + curve * dot(d, d);
		uv = d + vec2(0.5);
	}
	// Power going: the picture squeezes towards the middle line and gets brighter as it shrinks.
	float squeezed = max(squeeze, 0.004);
	uv.y = 0.5 + (uv.y - 0.5) / squeezed;
	bool inside = uv.x >= 0.0 && uv.x <= 1.0 && uv.y >= 0.0 && uv.y <= 1.0;
	vec3 picture = use_smooth ? texture(screen_tex_smooth, uv).rgb : texture(screen_tex, uv).rgb;
	if (bloom > 0.0) {
		vec3 near = halo(uv);
		picture += max(near - vec3(0.12), vec3(0.0)) * bloom;
	}
	float scan = 0.5 + 0.5 * cos(uv.y * lines * 6.2831853);
	picture *= 1.0 - line_depth * (1.0 - scan);
	if (mask > 0.0) {
		float stripe = mod(floor(uv.x / texel.x * 3.0), 3.0);
		vec3 tint = stripe < 0.5 ? vec3(1.0, 0.75, 0.75) : (stripe < 1.5 ? vec3(0.75, 1.0, 0.75) : vec3(0.75, 0.75, 1.0));
		picture *= mix(vec3(1.0), tint, mask);
	}
	if (flicker > 0.0) {
		picture *= 1.0 + flicker * sin(TIME * 47.0) * sin(TIME * 3.1);
	}
	picture /= mix(1.0, squeezed, 0.85);
	float edge = clamp(1.0 - dot(d * vec2(1.1, 1.3), d * vec2(1.1, 1.3)) * 1.25, 0.0, 1.0);
	if (curve > 0.0) {
		// A soft dark rim inside the bulged corners.
		vec2 rim = smoothstep(vec2(0.0), vec2(0.018), uv) * smoothstep(vec2(0.0), vec2(0.018), vec2(1.0) - uv);
		edge *= rim.x * rim.y;
	}
	if (!inside) {
		picture = vec3(0.0);
	}
	// A faint reflection of the room on the glass, so a dark screen is not a hole.
	float sheen = sheen_level * smoothstep(0.9, 0.1, UV.y + UV.x * 0.4);
	ALBEDO = mix(glass, picture * edge * energy, power) + vec3(sheen);
}
