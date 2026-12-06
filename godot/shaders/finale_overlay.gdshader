shader_type canvas_item;
// The finale's fear over the whole view: a dark red edge that closes in while the player is held (`grab`), a red
// flash on a bite (`flash`), a slow pulse with the heartbeat, a light grain, and black over everything (`fade`).

uniform float grab : hint_range(0.0, 1.0) = 0.0;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform float fade : hint_range(0.0, 1.0) = 0.0;
uniform float pulse : hint_range(0.0, 1.0) = 0.0;
uniform float aspect = 1.7778;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 centred = (UV - 0.5) * vec2(aspect, 1.0);
	float dist = length(centred) / (0.5 * length(vec2(aspect, 1.0)));
	float reach = mix(0.80, 0.18, grab) - pulse * 0.06 * grab;
	float edge = smoothstep(reach, reach + 0.55, dist);
	float grain = (hash(UV * 913.0 + TIME * 0.7) - 0.5) * 0.06 * grab;
	vec3 red = vec3(0.32, 0.0, 0.01);
	float amount = clamp(edge * (0.35 + 0.6 * grab) * step(0.001, grab) + flash * (0.25 + 0.55 * edge), 0.0, 0.92);
	vec3 color = mix(red, vec3(0.0), clamp(edge * grab * 0.6, 0.0, 1.0)) + grain;
	float alpha = amount;
	color = mix(color, vec3(0.0), fade);
	alpha = max(alpha, fade);
	COLOR = vec4(color, alpha);
}
