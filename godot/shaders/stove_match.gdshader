// A match that burns down (`StoveMatches`, `StoveStation`). The match lies along +x, its head at the far end
// (`tip`). `burnt` 0..1 is the share of its length, from the head, that the flame has eaten: that part is black,
// thinner and curls up; what is burnt longest crumbles away. A glowing rim sits where the flame is (`glow`).
shader_type spatial;
render_mode cull_disabled;

uniform float burnt : hint_range(0.0, 1.0) = 0.0;
uniform float glow : hint_range(0.0, 1.0) = 0.0;
uniform float tip = 0.048;
// Charred stick longer than this (m) behind the flame has fallen off; the curl of the charred part (1/m).
uniform float keep = 0.021;
uniform float curl = 13.0;

varying float past;         // metres beyond the burning front (positive = burnt)

void vertex() {
	past = VERTEX.x - tip * (1.0 - burnt);
	if (burnt > 0.0) {
		float gone = max(past, 0.0);
		float thin = mix(1.0, 0.55, smoothstep(0.0, 0.006, gone));
		VERTEX.y *= thin;
		VERTEX.z = VERTEX.z * thin + gone * gone * curl;
	}
}

void fragment() {
	float charred = 0.0;
	float scorched = 0.0;
	if (burnt > 0.0) {
		if (past > keep) {
			discard;
		}
		charred = smoothstep(-0.0022, 0.0006, past);
		scorched = smoothstep(-0.010, -0.0022, past) * (1.0 - charred);
	}
	vec3 fresh = COLOR.rgb * mix(vec3(1.0), vec3(0.50, 0.34, 0.22), scorched);
	ALBEDO = mix(fresh, vec3(0.022, 0.018, 0.016), charred);
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
	float rim = exp(-pow((past + 0.0008) / 0.0017, 2.0));
	EMISSION = vec3(2.4, 0.62, 0.10) * rim * glow * step(0.0001, burnt);
}
