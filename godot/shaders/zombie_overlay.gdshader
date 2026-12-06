// What death and the days after it leave on a character (`CharacterZombie`): drawn as a second pass over every
// material of the character, a hair above the surface. On cloth: torn patches that show grey flesh with dark frayed
// edges, dried and fresh blood, dirt. On skin: bruises, veins and blood. Patterns come from noise over the parts'
// metric UVs (one UV unit is one metre), so a patch is as big on a sleeve as on a back. `decay` 0..1 grows them.
// This is not real cut cloth: the garment's mesh stays whole, the holes are painted.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_lambert_wrap, specular_schlick_ggx;

uniform float decay : hint_range(0.0, 1.0) = 1.0;
// 1 = cloth (tears, dirt), 0 = skin (bruises, veins).
uniform float cloth : hint_range(0.0, 1.0) = 1.0;
uniform vec2 offset = vec2(0.0);
uniform vec3 flesh_color : source_color = vec3(0.42, 0.40, 0.33);
uniform vec3 wound_color : source_color = vec3(0.30, 0.07, 0.06);
uniform vec3 blood_old : source_color = vec3(0.17, 0.025, 0.018);
uniform vec3 blood_fresh : source_color = vec3(0.34, 0.015, 0.012);
uniform vec3 dirt_color : source_color = vec3(0.16, 0.13, 0.10);
uniform vec3 bruise_color : source_color = vec3(0.26, 0.22, 0.30);
uniform float push = 0.0018;

void vertex() {
	VERTEX += NORMAL * push;
}

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float sum = 0.0;
	float amp = 0.55;
	for (int i = 0; i < 4; i++) {
		sum += value_noise(p) * amp;
		p = p * 2.07 + vec2(1.7, 9.2);
		amp *= 0.5;
	}
	return sum;
}

void fragment() {
	vec2 p = UV + offset;
	float fine = value_noise(p * 55.0);
	float grow = clamp(decay, 0.0, 1.0);

	vec3 color = vec3(0.0);
	float alpha = 0.0;
	float rough = 0.9;

	// Dirt: broad, soft, on cloth mostly.
	float dirt = smoothstep(0.50, 0.80, fbm(p * 2.2 + 41.7)) * grow * mix(0.35, 0.75, cloth);
	color = dirt_color;
	alpha = dirt;

	// Bruises and veins on skin.
	float bruise = (1.0 - cloth) * smoothstep(0.56, 0.78, fbm(p * 3.1 + 7.3)) * grow * 0.75;
	color = mix(color, bruise_color, bruise / max(alpha + bruise, 0.001));
	alpha = max(alpha, bruise);
	float vein_line = 1.0 - abs(value_noise(p * 16.0 + 3.1) * 2.0 - 1.0);
	float vein = (1.0 - cloth) * smoothstep(0.93, 0.985, vein_line) * smoothstep(0.45, 0.7, fbm(p * 1.6 + 2.0)) * grow * 0.55;
	color = mix(color, vec3(0.20, 0.23, 0.30), vein);
	alpha = max(alpha, vein);

	// Blood: old and dried with fresher middles, spattered at the edges.
	float blood_field = fbm(p * 3.6 + 17.3) + fine * 0.12;
	// Patches, not a coat: even at full decay most of the surface stays clean of blood.
	float blood_edge = 0.80 - 0.14 * grow;
	float blood = smoothstep(blood_edge, blood_edge + 0.025, blood_field) * smoothstep(0.0, 0.25, grow);
	float fresh = smoothstep(blood_edge + 0.06, blood_edge + 0.12, blood_field);
	color = mix(color, mix(blood_old, blood_fresh, fresh), blood);
	alpha = max(alpha, blood * 0.96);
	rough = mix(rough, mix(0.55, 0.25, fresh), blood);

	// Tears in the cloth: grey flesh with a dark frayed rim and a wound in the middle.
	float tear_field = fbm(p * 6.0 + 93.1) + (fine - 0.5) * 0.10;
	float tear_edge = 0.79 - 0.13 * grow;
	float rim = cloth * smoothstep(tear_edge - 0.045, tear_edge - 0.015, tear_field) * step(0.02, grow);
	float hole = cloth * smoothstep(tear_edge, tear_edge + 0.012, tear_field) * step(0.02, grow);
	float wound = smoothstep(tear_edge + 0.05, tear_edge + 0.09, tear_field);
	color = mix(color, vec3(0.05, 0.035, 0.03), rim * (1.0 - hole));
	alpha = max(alpha, rim * 0.92);
	color = mix(color, mix(flesh_color, wound_color, wound), hole);
	alpha = max(alpha, hole);
	rough = mix(rough, 0.6, hole);

	if (alpha < 0.02) {
		discard;
	}
	ALBEDO = color;
	ALPHA = clamp(alpha, 0.0, 1.0);
	ROUGHNESS = rough;
	SPECULAR = 0.35;
}
