// The fire behind the stove window, drawn by code on one flat quad.
// Layers from the back: glowing wall of the firebox, two sheets of flames, two charred logs, embers,
// low flames in front of the logs, sparks.
// Each layer is shifted with the viewing angle, so the fire sits inside the stove, not on its door.
shader_type spatial;
render_mode unshaded;

// Overall brightness: fire level x flicker (set by the room).
uniform float energy = 1.0;
// 0 = cold stove, 1 = full fire: how high the flames stand.
uniform float level = 1.0;
// Seconds. Driven by the room, so the fire can be frozen for repeatable screenshots.
uniform float fire_time = 0.0;
// Depth of the firebox in window heights.
uniform float box_depth = 0.75;

// Integer hash of a lattice point. A hash built on sin() gave different values for the same corner
// reached from two neighbouring cells (rounding), which cut the flames into blocks.
float hash(vec2 p) {
	uvec2 q = uvec2(ivec2(floor(p))) * uvec2(1597334673u, 3812015801u);
	uint n = (q.x ^ q.y) * 1597334673u;
	return float(n) * (1.0 / 4294967295.0);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float value = 0.0;
	float gain = 0.5;
	for (int i = 0; i < 3; i++) {
		value += gain * noise(p);
		p = p * 2.03 + vec2(17.0, 5.0);
		gain *= 0.5;
	}
	return value / 0.875;
}

// One sheet of flames. p.x 0..1 across the firebox, p.y 0 at the grate. Returns 0 outside, 1 in the core.
float flames(vec2 p, float t, float seed, float height) {
	float x = p.x + (noise(vec2(p.y * 2.5 - t * 1.3, seed)) - 0.5) * 0.24 * p.y;
	float tongue = 0.42 + 0.58 * noise(vec2(x * 4.2 + seed * 3.1, t * 0.9 + seed));
	float lick = fbm(vec2(x * 5.5 + seed, p.y * 2.4 - t * 2.3));
	float top = max(height * tongue * (0.72 + 0.55 * lick), 0.001);
	// Hot only near the grate: most of a flame is orange and red, which also keeps its colour on screen.
	float rise = 1.0 - clamp(p.y / top, 0.0, 1.0);
	float heat = pow(rise, 1.6) * 0.84 + (lick - 0.5) * 0.40 * smoothstep(0.0, 0.25, rise);
	float sides = smoothstep(0.0, 0.14, x) * smoothstep(1.0, 0.86, x);
	return clamp(heat, 0.0, 1.0) * sides * step(0.0, p.y);
}

vec3 fire_color(float heat) {
	vec3 color = vec3(0.50, 0.05, 0.008) * smoothstep(0.0, 0.22, heat);
	color = mix(color, vec3(1.0, 0.36, 0.04), smoothstep(0.18, 0.52, heat));
	color = mix(color, vec3(1.25, 0.80, 0.26), smoothstep(0.50, 0.86, heat));
	return mix(color, vec3(1.6, 1.35, 0.90), smoothstep(0.88, 1.0, heat));
}

// A log lying across the grate: 1 inside. `c` centre, `r` half length and half thickness, `turn` radians.
float log_shape(vec2 p, vec2 c, vec2 r, float turn) {
	vec2 d = p - c;
	d = vec2(d.x * cos(turn) + d.y * sin(turn), -d.x * sin(turn) + d.y * cos(turn)) / r;
	return smoothstep(1.0, 0.86, length(vec2(pow(abs(d.x), 2.5), abs(d.y))));
}

void fragment() {
	// Tangent frame from the derivatives of position and UV: no tangents needed on the mesh.
	vec3 dpx = dFdx(VERTEX);
	vec3 dpy = dFdy(VERTEX);
	vec2 dux = dFdx(UV);
	vec2 duy = dFdy(UV);
	vec3 n = normalize(NORMAL);
	vec3 dp2perp = cross(dpy, n);
	vec3 dp1perp = cross(n, dpx);
	vec3 t = dp2perp * dux.x + dp1perp * duy.x;
	vec3 b = dp2perp * dux.y + dp1perp * duy.y;
	float inv = inversesqrt(max(max(dot(t, t), dot(b, b)), 1e-12));
	vec3 view = normalize(VIEW);
	// How far a point one window height behind the glass moves across the window.
	vec2 slide = -vec2(dot(view, t), dot(view, b)) * inv / max(dot(view, n), 0.3);

	float burn = clamp(level, 0.0, 1.0);
	float time = fire_time;

	// Back wall and the side walls of the firebox, lit from below.
	vec2 wall_uv = UV + slide * box_depth;
	vec2 wall = vec2(wall_uv.x, 1.0 - wall_uv.y);
	float inside = step(0.0, wall.x) * step(wall.x, 1.0);
	vec3 color = vec3(0.11, 0.022, 0.006) * (1.15 - 0.85 * clamp(wall.y, 0.0, 1.0)) * mix(0.55, 1.0, inside) * (0.35 + 0.65 * burn);

	// Flames at the back and in the middle of the firebox.
	vec2 back_uv = UV + slide * box_depth * 0.66;
	vec2 back = vec2(back_uv.x, 1.0 - back_uv.y);
	float heat = flames(vec2(back.x, back.y - 0.10), time * 0.85, 3.7, 0.70 * burn) * 0.80;
	color = mix(color, fire_color(heat), smoothstep(0.0, 0.35, heat));
	vec2 mid_uv = UV + slide * box_depth * 0.46;
	vec2 mid = vec2(mid_uv.x, 1.0 - mid_uv.y);
	heat = flames(vec2(mid.x, mid.y - 0.08), time, 1.3, 1.0 * burn);
	color = mix(color, fire_color(heat), smoothstep(0.0, 0.30, heat));

	// Two charred logs in front of them, with glowing cracks.
	vec2 log_uv = UV + slide * box_depth * 0.30;
	vec2 at = vec2(log_uv.x, 1.0 - log_uv.y);
	float logs = max(log_shape(at, vec2(0.42, 0.17), vec2(0.37, 0.080), 0.08), log_shape(at, vec2(0.64, 0.29), vec2(0.30, 0.066), -0.32));
	float crack = smoothstep(0.74, 0.88, noise(at * vec2(34.0, 13.0) + vec2(0.0, time * 0.05)));
	float pulse = 0.55 + 0.45 * noise(vec2(at.x * 6.0, time * 0.8));
	vec3 log_color = vec3(0.022, 0.010, 0.007) + vec3(1.0, 0.26, 0.03) * crack * pulse * (0.25 + 0.75 * burn);
	color = mix(color, log_color, logs);

	// Bed of embers on the grate.
	float bed = smoothstep(0.17, 0.03, at.y) * step(0.0, at.x) * step(at.x, 1.0);
	float coal = noise(at * vec2(18.0, 14.0)) * (0.60 + 0.40 * noise(at * vec2(7.0, 5.0) + vec2(time * 0.6, time * 0.35)));
	color = mix(color, mix(vec3(0.30, 0.025, 0.004), vec3(1.0, 0.34, 0.04), coal * coal) * (0.30 + 0.70 * burn), bed * smoothstep(0.0, 0.08, burn));

	// Low flames licking round the logs, right behind the glass.
	vec2 front_uv = UV + slide * box_depth * 0.16;
	vec2 front = vec2(front_uv.x, 1.0 - front_uv.y);
	heat = flames(vec2(front.x, front.y - 0.04), time * 1.15, 7.9, 0.52 * burn);
	heat *= smoothstep(0.38, 0.62, noise(vec2(front.x * 3.2 + 4.0, time * 0.35)));      // separate tongues, not a sheet
	color = mix(color, fire_color(heat), smoothstep(0.05, 0.45, heat) * 0.85);

	// A few sparks rising.
	for (int i = 0; i < 4; i++) {
		float phase = time * (0.55 + 0.13 * float(i)) + float(i) * 0.37;
		float life = fract(phase);
		float seed = floor(phase) + float(i) * 11.0;
		vec2 spark = vec2(0.15 + 0.70 * hash(vec2(seed, 1.0)) + 0.05 * sin(life * 9.0 + seed), 0.20 + life * (0.55 + 0.40 * hash(vec2(seed, 2.0))));
		color += vec3(1.3, 0.62, 0.16) * smoothstep(0.011, 0.002, distance(mid, spark)) * (1.0 - life) * burn;
	}

	// Soot on the glass towards the frame.
	float frame = min(min(UV.x, 1.0 - UV.x), min(UV.y, 1.0 - UV.y));
	color *= mix(0.45, 1.0, smoothstep(0.0, 0.10, frame));

	ALBEDO = color * energy;
}
