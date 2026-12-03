shader_type canvas_item;
// Blurs and darkens what is already on screen behind a menu.
// The blur reads a lower mip level of the screen copy, so it costs one texture read per tap.

uniform sampler2D screen_copy : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform float strength : hint_range(0.0, 5.0) = 2.6;
uniform float darken : hint_range(0.0, 1.0) = 0.45;

void fragment() {
	vec2 step_uv = SCREEN_PIXEL_SIZE * exp2(strength);
	vec3 sum = textureLod(screen_copy, SCREEN_UV, strength).rgb * 2.0;
	sum += textureLod(screen_copy, SCREEN_UV + vec2(step_uv.x, 0.0), strength).rgb;
	sum += textureLod(screen_copy, SCREEN_UV - vec2(step_uv.x, 0.0), strength).rgb;
	sum += textureLod(screen_copy, SCREEN_UV + vec2(0.0, step_uv.y), strength).rgb;
	sum += textureLod(screen_copy, SCREEN_UV - vec2(0.0, step_uv.y), strength).rgb;
	COLOR = vec4(sum / 6.0 * (1.0 - darken), 1.0);
}
