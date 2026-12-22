// Static room surfaces: albedo / normal / ORM textures plus baked light from seven lightmaps (UV2), one per light
// the game switches on its own.
// The lightmaps hold diffuse lighting without surface colour, in the same units as the real-time
// lights, so the baked part is albedo * lightmap written to EMISSION. Ambient light is switched
// off because the bake already contains it.
shader_type spatial;
render_mode ambient_light_disabled;

uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float normal_scale = 1.0;
uniform float roughness_scale = 1.0;
uniform float specular = 0.5;

uniform sampler2D lightmap_base : hint_default_black, filter_linear, repeat_disable;
uniform sampler2D lightmap_key : hint_default_black, filter_linear, repeat_disable;
uniform sampler2D lightmap_fire : hint_default_black, filter_linear, repeat_disable;
uniform sampler2D lightmap_fairy : hint_default_black, filter_linear, repeat_disable;
uniform sampler2D lightmap_floor : hint_default_black, filter_linear, repeat_disable;
uniform sampler2D lightmap_neon : hint_default_black, filter_linear, repeat_disable;
uniform sampler2D lightmap_arcade : hint_default_black, filter_linear, repeat_disable;
uniform float base_energy = 1.0;    // moonlight
uniform float key_energy = 1.0;     // bounced light of the pendant lamp (follows the lamp level)
uniform float fire_energy = 1.0;    // the stove (follows the fire and its flicker)
uniform vec3 fire_tint = vec3(1.0);  // the fire's colour against the baked full fire (young flames paler, coals redder)
uniform float fairy_energy = 1.0;   // the fairy lights
uniform float floor_energy = 1.0;   // the floor lamp
uniform float neon_energy = 1.0;    // the neon sign
uniform vec3 even_light = vec3(0.0); // everywhere the same: the lamps' light bounced about, in the dark what the eyes still find
uniform float arcade_energy = 1.0;  // the arcade's screen, marquee and neon edge (follows its plug)

void fragment() {
	vec3 orm = texture(orm_tex, UV).rgb;
	vec3 albedo = texture(albedo_tex, UV).rgb * COLOR.rgb;
	ALBEDO = albedo;
	ROUGHNESS = clamp(orm.g * roughness_scale, 0.04, 1.0);
	SPECULAR = specular;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = normal_scale;
	AO = orm.r;
	AO_LIGHT_AFFECT = 0.5;
	vec3 baked = texture(lightmap_base, UV2).rgb * base_energy + texture(lightmap_key, UV2).rgb * key_energy
			+ texture(lightmap_fire, UV2).rgb * fire_tint * fire_energy + texture(lightmap_fairy, UV2).rgb * fairy_energy
			+ texture(lightmap_floor, UV2).rgb * floor_energy + texture(lightmap_neon, UV2).rgb * neon_energy
			+ texture(lightmap_arcade, UV2).rgb * arcade_energy
			+ even_light;
	EMISSION = albedo * baked * orm.r;
}
