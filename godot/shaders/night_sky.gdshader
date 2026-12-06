// The winter night sky seen through the window and the door: a dark blue gradient that meets the exterior's
// haze at the horizon, stars, and the moon with a soft halo where the room's moonlight
// comes from.
shader_type sky;

uniform vec3 horizon_color : source_color = vec3(0.05, 0.07, 0.12);
uniform vec3 zenith_color : source_color = vec3(0.006, 0.010, 0.026);
uniform vec3 moon_direction = vec3(0.80, 0.56, -0.22);   // towards the moon (Godot coordinates)
uniform vec3 moon_color : source_color = vec3(0.92, 0.95, 1.0);
uniform float moon_size = 0.9997;                        // cosine of the disc's angular radius
uniform float moon_energy = 6.0;
uniform float halo_energy = 0.35;
uniform float star_energy = 2.4;
uniform float sky_energy = 1.0;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

vec3 stars(vec3 dir) {
	vec3 cell = floor(dir * 180.0);
	float h = hash(cell);
	if (h < 0.985) {
		return vec3(0.0);
	}
	vec3 centre = (cell + vec3(hash(cell + 1.3), hash(cell + 2.7), hash(cell + 4.1))) / 180.0;
	float d = length(dir - normalize(centre));
	float size = 0.0016 + 0.0016 * hash(cell + 7.7);
	// No TIME here: a sky that changes every frame would redraw its radiance every frame.
	float brightness = pow((h - 0.985) / 0.015, 3.0) * (0.6 + 0.4 * hash(cell + 9.1));
	vec3 tint = mix(vec3(0.75, 0.85, 1.0), vec3(1.0, 0.9, 0.75), hash(cell + 5.5));
	return tint * brightness * smoothstep(size, 0.0, d);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float up = clamp(dir.y, 0.0, 1.0);
	vec3 color = mix(horizon_color, zenith_color, pow(up, 0.45));
	// Below the horizon (hidden by the ground, seen only through gaps) stays the haze colour.
	if (dir.y < 0.0) {
		color = horizon_color;
	}
	vec3 to_moon = normalize(moon_direction);
	float c = dot(dir, to_moon);
	color += stars(dir) * star_energy * smoothstep(0.02, 0.25, up) * (1.0 - smoothstep(0.990, 0.999, c));
	color += moon_color * halo_energy * pow(max(c, 0.0), 220.0);
	color += moon_color * halo_energy * 0.25 * pow(max(c, 0.0), 12.0);
	float disc = smoothstep(moon_size - 0.00004, moon_size + 0.00004, c);
	// A few darker patches on the disc (maria).
	vec3 face = dir - to_moon * c;
	float maria = 0.82 + 0.18 * sin(face.x * 2400.0 + 1.0) * sin(face.z * 2000.0 - 0.5) * sin(face.y * 1700.0);
	color = mix(color, moon_color * moon_energy * maria, disc);
	COLOR = color * sky_energy;
}
