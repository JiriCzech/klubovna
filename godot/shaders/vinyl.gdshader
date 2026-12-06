// A vinyl record (a flat cylinder round its centre, the faces along local Y): black grooved vinyl with a glossy
// lead-in and run-out, a sheen that runs round the grooves, and the paper label from the record art atlas.
// The top face (+Y) is side A, the bottom face side B: turning the record over is a rotation of the mesh.
shader_type spatial;
render_mode cull_back;

uniform sampler2D art : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 label_a = vec4(0.0, 0.5, 0.125, 0.125);   // atlas rect (x, y, w, h) of side A's label
uniform vec4 label_b = vec4(0.125, 0.5, 0.125, 0.125);
uniform float label_radius = 0.05;
uniform float record_radius = 0.1515;
uniform float music_in = 0.146;
uniform float music_out = 0.064;
uniform float dust = 0.0;                                // 0 clean .. 1 the dusty record

varying vec3 local_pos;
varying vec3 local_normal;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
}

void fragment() {
	float r = length(local_pos.xz);
	vec3 color = vec3(0.010);
	float roughness = 0.35;
	float anisotropy = 0.0;
	if (abs(local_normal.y) > 0.5) {
		bool top = local_normal.y > 0.0;
		if (r < label_radius) {
			// Seen from its own side, each label reads the right way round.
			vec2 p = local_pos.xz / label_radius;
			if (!top) {
				p.y = -p.y;
			}
			vec4 rect = top ? label_a : label_b;
			color = texture(art, rect.xy + (p * 0.5 + 0.5) * rect.zw).rgb;
			roughness = 0.75;
		} else {
			bool music = r < music_in && r > music_out;
			// The grooves: a fine ring pattern that fades out where it would shimmer (far away).
			float rings = 0.5 + 0.5 * sin(r * 6.2831853 * 900.0);
			rings = mix(rings, 0.5, clamp(fwidth(r) * 900.0 * 2.0, 0.0, 1.0));
			roughness = music ? mix(0.26, 0.46, rings) : 0.16;
			color = vec3(music ? 0.014 : 0.008);
			anisotropy = music ? 0.65 : 0.25;
			if (r > record_radius - 0.0025) {
				color = vec3(0.018);
				roughness = 0.3;
			}
			float speck = hash(floor(local_pos.xz * 1400.0));
			if (speck > 1.0 - dust * 0.06) {
				color = vec3(0.30, 0.29, 0.27);
				roughness = 0.9;
				anisotropy = 0.0;
			}
			color = mix(color, vec3(0.20, 0.19, 0.18), dust * 0.12);
		}
	}
	ALBEDO = color;
	ROUGHNESS = roughness;
	SPECULAR = 0.55;
	// The sheen runs round the record: the flow is the tangent of the circle through this point.
	ANISOTROPY = anisotropy;
	vec2 around = r > 0.0001 ? normalize(vec2(-local_pos.z, local_pos.x)) : vec2(1.0, 0.0);
	ANISOTROPY_FLOW = around;
}
