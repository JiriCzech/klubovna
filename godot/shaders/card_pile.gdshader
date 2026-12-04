shader_type spatial;
render_mode cull_disabled;
// The side of a pile of cards: the paper edges of the cards with thin shadows between them.
// The mesh is one unit high; `cards` says how many cards the pile holds.

uniform vec3 paper : source_color = vec3(0.80, 0.78, 0.72);
uniform vec3 shade : source_color = vec3(0.36, 0.34, 0.33);
instance uniform float cards = 10.0;

varying float level;

void vertex() {
	level = VERTEX.y + 0.5;
}

void fragment() {
	// One line per three cards: a single card is thinner than a pixel from the seat.
	float lines = max(cards / 3.0, 1.0);
	float along = level * lines;
	float gap = smoothstep(0.30, 0.48, abs(fract(along) - 0.5));
	// Far away the lines are finer than a pixel: fade to their average instead of flickering.
	gap = mix(gap, 0.3, clamp(fwidth(along) * 1.6, 0.0, 1.0));
	ALBEDO = mix(paper, shade, gap * 0.7);
	ROUGHNESS = 0.85;
}
