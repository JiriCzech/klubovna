// The world outside in the zombie finale: the moonlight baked into the vertex colours stays as emission (the look of
// `exterior.gdshader`), and real lights (the muzzle flash, the torch, the porch lantern, the fire) light it on top.
// The colour under the moon stands for the surface's reflectance. The distance haze is the environment's depth fog.
shader_type spatial;
render_mode cull_back, diffuse_lambert, ambient_light_disabled;

uniform float energy = 0.62;
uniform float reflectance = 2.4;
uniform float albedo_max = 0.85;

void fragment() {
	ALBEDO = min(COLOR.rgb * reflectance, vec3(albedo_max));
	EMISSION = COLOR.rgb * energy;
	ROUGHNESS = 0.95;
	SPECULAR = 0.12;
}
