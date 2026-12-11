// Wood, kindling and paper in the stove's firebox (`StoveView`): the vertex colour is the fresh look, `burnt` chars
// it from uneven patches, `heat` makes the charred cracks glow, `vanish` eats it away (burnt paper, the last of a
// piece). Unshaded: the firebox is a dark hole, lit by `room_light` (a little) and by the fire (`flame`).
shader_type spatial;
render_mode unshaded, cull_disabled;

uniform float burnt : hint_range(0.0, 1.0) = 0.0;
uniform float heat : hint_range(0.0, 1.0) = 0.0;
uniform float flame : hint_range(0.0, 1.0) = 0.0;
uniform float vanish : hint_range(0.0, 1.0) = 0.0;
uniform float room_light : hint_range(0.0, 1.0) = 0.0;
uniform float fire_time = 0.0;
// Size of the char patches and the glowing cracks (1/m).
uniform float grain = 26.0;
// The fresh look: the vertex colour times the wood texture (`textured`), with lines of print (`newsprint`), or
// mottled like ash (`mottle`).
uniform sampler2D wood_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float textured : hint_range(0.0, 1.0) = 0.0;
uniform float newsprint : hint_range(0.0, 1.0) = 0.0;
uniform float mottle : hint_range(0.0, 1.0) = 0.0;
// World direction out of the stove's door: the room's light falls in from there, so the shapes read.
uniform vec3 door_dir = vec3(0.0, 0.0, 1.0);
// A match held at the thing: round `spot_at` (the mesh's own coordinates) it chars, glows and is lit by `spot`.
uniform vec3 spot_at = vec3(0.0);
uniform float spot : hint_range(0.0, 1.0) = 0.0;

varying vec3 local_pos;
varying vec3 local_normal;
varying vec3 world_normal;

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
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	float patches = noise(local_pos * grain) * 0.6 + noise(local_pos * grain * 2.7) * 0.4;
	if (patches < vanish * 1.05 - 0.02) {
		discard;
	}
	float near_match = spot * (1.0 - smoothstep(0.012, 0.045 + 0.085 * spot, distance(local_pos, spot_at)));
	float charred = smoothstep(patches - 0.18, patches + 0.18, max(burnt, near_match) * 1.35);
	vec3 wood = COLOR.rgb * mix(vec3(1.0), texture(wood_tex, UV).rgb * 1.5, textured);
	// Newsprint: lines of grey "words" in columns, on every facet of the crumpled sheet.
	float line = step(0.45, fract(dot(local_pos, vec3(0.35, 1.0, 0.25)) * 210.0));
	float words = step(0.32, noise(vec3(dot(local_pos, vec3(1.0, -0.3, 0.6)) * 260.0, floor(dot(local_pos, vec3(0.35, 1.0, 0.25)) * 210.0), 3.0)));
	float column = step(0.12, fract(dot(local_pos, vec3(1.0, -0.3, 0.6)) * 28.0));
	wood *= mix(1.0, 0.50, newsprint * line * words * column);
	wood *= mix(1.0, 0.32 + 0.38 * noise(local_pos * 90.0), mottle);
	vec3 coal = vec3(0.018, 0.015, 0.013);
	vec3 surface = mix(wood, coal, charred);
	// Light: the room's, falling in through the door from the front and above; the fire's from below and around.
	vec3 normal = FRONT_FACING ? world_normal : -world_normal;
	float facing = dot(normal, normalize(door_dir + vec3(0.0, 0.7, 0.0)));
	float shade = 0.22 + 0.78 * pow(clamp(facing * 0.5 + 0.5, 0.0, 1.0), 1.6);
	float up = 0.5 + 0.5 * local_normal.y;
	vec3 lit = surface * (room_light * 0.30 * shade + flame * vec3(0.85, 0.36, 0.11) * (0.35 + 0.65 * (1.0 - up)) * (0.6 + 0.4 * shade)
			+ near_match * vec3(0.95, 0.50, 0.18));
	// Glowing cracks in the charred parts, slowly breathing; the rim that is being eaten glows brightest.
	// Cracks: thin lines where two fields of noise meet, so they wander like the checks in charred wood.
	float meet = abs(noise(local_pos * grain * 1.7) - noise(local_pos.zxy * grain * 2.1 + vec3(5.1, fire_time * 0.05, 2.3)));
	float cracks = 1.0 - smoothstep(0.0, 0.10, meet);
	float breathe = 0.75 + 0.25 * sin(fire_time * 1.3 + patches * 17.0);
	float rim = smoothstep(0.12, 0.0, patches - vanish * 1.05) * step(0.001, vanish);
	vec3 glow = vec3(1.5, 0.36, 0.05) * max(heat, step(0.02, near_match)) * breathe * (charred * cracks * 1.4 + rim * 1.1);
	ALBEDO = lit + glow;
}
