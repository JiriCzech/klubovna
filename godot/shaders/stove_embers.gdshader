// The bed of coals on the stove's grate (`StoveView`): `glow` 0 = dead black coals, 1 = a full glowing bed.
// Each lump breathes at its own pace; the hollows between the lumps glow brightest. Unshaded.
shader_type spatial;
render_mode unshaded;

uniform float glow : hint_range(0.0, 1.0) = 0.0;
uniform float flame : hint_range(0.0, 1.0) = 0.0;
uniform float room_light : hint_range(0.0, 1.0) = 0.0;
uniform float fire_time = 0.0;

varying vec3 local_pos;
varying vec3 local_normal;

float hash(vec3 p) {
	uvec3 q = uvec3(ivec3(floor(p))) * uvec3(1597334673u, 3812015801u, 2798796415u);
	uint n = q.x ^ q.y ^ q.z;
	n = (n ^ (n >> 15u)) * 2246822519u;        // scramble: a plain xor of the three leaves a checker pattern
	n = (n ^ (n >> 13u)) * 3266489917u;
	n ^= n >> 16u;
	return float(n) * (1.0 / 4294967295.0);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1.0, 0.0, 0.0)), f.x), mix(hash(i + vec3(0.0, 1.0, 0.0)), hash(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
			mix(mix(hash(i + vec3(0.0, 0.0, 1.0)), hash(i + vec3(1.0, 0.0, 1.0)), f.x), mix(hash(i + vec3(0.0, 1.0, 1.0)), hash(i + vec3(1.0, 1.0, 1.0)), f.x), f.y), f.z);
}

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
}

void fragment() {
	float lump = noise(local_pos * 28.0);
	float fine = noise(local_pos * 95.0);
	// The fire dies from the edges of the bed towards its middle, and from the tops of the lumps into the hollows.
	float middle = 1.0 - smoothstep(0.02, 0.24, length(local_pos.xz));
	float hollow = 1.0 - smoothstep(0.012, 0.045, local_pos.y);
	float alive = smoothstep(1.0 - glow * 1.25, 1.0 - glow * 1.25 + 0.45, 0.35 * middle + 0.30 * hollow + 0.35 * lump);
	float breathe = 0.72 + 0.28 * sin(fire_time * 0.8 + lump * 6.0);
	// A grey-black crust on the tops of the lumps; the glow sits in their sides and in the hollows between them.
	float crust = smoothstep(0.25, 0.9, local_normal.y) * (0.5 + 0.5 * fine);
	float hot = alive * breathe * (0.55 + 0.45 * fine) * (1.0 - 0.8 * crust * (1.0 - 0.5 * glow));
	vec3 coal = vec3(0.022, 0.018, 0.016) + vec3(0.10, 0.095, 0.09) * fine * (1.0 - alive) * 0.6;      // ash-grey flecks on dead coals
	vec3 dim = coal * (room_light * 0.07 + flame * vec3(0.8, 0.35, 0.1));
	vec3 ember = mix(vec3(0.42, 0.03, 0.004), vec3(1.6, 0.46, 0.05), hot * hot);
	ALBEDO = dim + ember * hot;
}
