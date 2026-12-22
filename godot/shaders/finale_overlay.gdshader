shader_type canvas_item;
// The finale's fear over the whole view: a dark red edge that closes in while the player is held (`grab`), a red
// flash on a bite (`flash`), lingering blood-smeared rim after bites (`wounds`), a slow pulse with the heartbeat,
// a light grain, and black over everything (`fade`).

uniform float grab : hint_range(0.0, 1.0) = 0.0;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform float fade : hint_range(0.0, 1.0) = 0.0;
uniform float pulse : hint_range(0.0, 1.0) = 0.0;
uniform float wounds : hint_range(0.0, 1.0) = 0.0;
uniform float aspect = 1.7778;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 centred = (UV - 0.5) * vec2(aspect, 1.0);
	float dist = length(centred) / (0.5 * length(vec2(aspect, 1.0)));
	float angle = atan(centred.y, centred.x);
	float splatter = sin(angle * 7.0 + 1.3) * 0.06 + sin(angle * 13.0 - 0.8) * 0.035;
	float reach = mix(0.80, 0.16, grab) - pulse * 0.07 * grab;
	float edge = smoothstep(reach, reach + 0.52, dist + splatter * grab);
	float wound_reach = mix(0.95, 0.58, wounds) - pulse * 0.04 * wounds;
	float wound_edge = smoothstep(wound_reach, wound_reach + 0.36, dist + splatter * 1.4) * wounds;
	float grain = (hash(UV * 913.0 + TIME * 0.7) - 0.5) * 0.07 * max(grab, wounds * 0.35);
	vec3 red = vec3(0.42, 0.01, 0.015);
	vec3 dark_blood = vec3(0.26, 0.006, 0.01);
	float grab_a = edge * (0.38 + 0.60 * grab) * step(0.001, grab);
	float wound_a = wound_edge * (0.32 + 0.24 * pulse) * step(0.001, wounds);
	float flash_a = flash * (0.30 + 0.58 * edge);
	float amount = clamp(max(grab_a, wound_a) + flash_a, 0.0, 0.94);
	vec3 color = mix(red, dark_blood, clamp(edge * grab * 0.55 + wound_edge * 0.45, 0.0, 1.0)) + grain;
	float alpha = amount;
	color = mix(color, vec3(0.0), fade);
	alpha = max(alpha, fade);
	COLOR = vec4(color, alpha);
}
