shader_type spatial;
// The printed sides of a playing card: colour print from the edition's atlas, foil that answers to
// the light and to the angle it is seen from, and a fine linen finish on the paper.
//
// UV  = the card's place in the atlas, UV2 = 0..1 across the card itself.

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// Same layout as the atlas: red = gold foil, green = rainbow foil.
uniform sampler2D foil : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D linen : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float linen_tiles = 13.5;
uniform float linen_depth : hint_range(0.0, 1.0) = 0.3;
uniform float paper_roughness : hint_range(0.0, 1.0) = 0.68;
uniform float foil_roughness : hint_range(0.0, 1.0) = 0.26;
uniform float foil_metallic : hint_range(0.0, 1.0) = 0.3;
// Mirror-like reflection of the lamp: little on the matt paper (it would grey the dark card), more on the foil.
uniform float paper_specular : hint_range(0.0, 1.0) = 0.12;
uniform float foil_specular : hint_range(0.0, 1.0) = 0.6;
// How strongly the rainbow foil changes colour with the viewing angle.
uniform float shimmer : hint_range(0.0, 1.0) = 0.5;
// Brightness of the print (1 = as drawn).
uniform float gain = 1.0;
// A little light of its own, so the print keeps its colours under the warm lamp.
uniform float base_glow : hint_range(0.0, 1.0) = 0.06;
// More of it the more a card stands up: a card held up shows its face away from the lamp above the table.
uniform float held_glow : hint_range(0.0, 1.0) = 0.5;
// A card lying flat takes this share of the lamp right above the table (the lamp would grey a dark card).
uniform float table_dim : hint_range(0.0, 1.0) = 0.45;

vec3 turn_hue(vec3 color, float angle) {
	vec3 axis = vec3(0.57735);
	return color * cos(angle) + cross(axis, color) * sin(angle) + axis * dot(axis, color) * (1.0 - cos(angle));
}

void fragment() {
	vec3 print = texture(atlas, UV).rgb * gain;
	vec2 mask = texture(foil, UV).rg;
	float metal = clamp(max(mask.r, mask.g), 0.0, 1.0);
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	// Seen from about 45 degrees the rainbow foil shows the colours it was drawn in; tilting the card turns them.
	print = mix(print, clamp(turn_hue(print, (facing - 0.72) * shimmer * 9.0), 0.0, 1.0), mask.g);
	float upward = clamp((INV_VIEW_MATRIX * vec4(normalize(NORMAL), 0.0)).y, 0.0, 1.0);
	ALBEDO = print * mix(1.0, table_dim, upward);
	METALLIC = metal * foil_metallic;
	ROUGHNESS = mix(paper_roughness, foil_roughness, metal);
	SPECULAR = mix(paper_specular, foil_specular, metal);
	NORMAL_MAP = texture(linen, UV2 * vec2(linen_tiles, linen_tiles * 1.4)).rgb;
	NORMAL_MAP_DEPTH = linen_depth * (1.0 - 0.6 * metal);
	EMISSION = print * (base_glow + held_glow * (1.0 - upward));
}
