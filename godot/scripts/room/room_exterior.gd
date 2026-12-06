class_name RoomExterior
extends Node3D
## What moves outside: snow falling in front of the window and the door, and smoke from the chimneys of the
## cottage and the village. The ground, houses and trees are part of the room model (exterior materials);
## this node only adds the particles, from room.json "exterior" {snowfall: [[corner, corner]], chimneys: [point]}.

const SNOW_HEIGHT: float = 7.0
const SNOW_PER_M2: float = 7.0
const SNOW_FALL_SPEED: float = 0.75
const SNOW_SIZE: float = 0.028
const SNOW_COLOR: Color = Color(0.50, 0.56, 0.68)
const WIND: Vector3 = Vector3(0.18, 0.0, 0.06)
const SMOKE_COLOR: Color = Color(0.20, 0.23, 0.30, 0.30)
const SMOKE_LIFETIME: float = 9.0

var snow_systems: Array[GPUParticles3D] = []
var smoke_systems: Array[GPUParticles3D] = []


func setup(info: Dictionary) -> void:
	var flake: QuadMesh = QuadMesh.new()
	flake.size = Vector2.ONE * SNOW_SIZE
	flake.material = _soft_material(SNOW_COLOR, BaseMaterial3D.BILLBOARD_PARTICLES)
	for pair: Array in info.get("snowfall", []):
		var a: Vector3 = ClubhouseRoom._vec(pair[0])
		var b: Vector3 = ClubhouseRoom._vec(pair[1])
		snow_systems.append(_snowfall(a, b, flake))
	var puff: QuadMesh = QuadMesh.new()
	puff.size = Vector2.ONE
	puff.material = _soft_material(SMOKE_COLOR, BaseMaterial3D.BILLBOARD_PARTICLES)
	for point: Array in info.get("chimneys", []):
		smoke_systems.append(_smoke(ClubhouseRoom._vec(point), puff))


func _snowfall(a: Vector3, b: Vector3, flake: QuadMesh) -> GPUParticles3D:
	var low: Vector3 = Vector3(minf(a.x, b.x), 0.0, minf(a.z, b.z))
	var size: Vector3 = Vector3(absf(a.x - b.x), SNOW_HEIGHT, absf(a.z - b.z))
	var lifetime: float = SNOW_HEIGHT / SNOW_FALL_SPEED
	var process: ParticleProcessMaterial = ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(size.x * 0.5, 0.2, size.z * 0.5)
	process.direction = Vector3.DOWN
	process.spread = 8.0
	process.initial_velocity_min = SNOW_FALL_SPEED * 0.8
	process.initial_velocity_max = SNOW_FALL_SPEED * 1.2
	process.gravity = WIND
	process.damping_min = 0.15
	process.damping_max = 0.3
	process.turbulence_enabled = true
	process.turbulence_noise_strength = 0.6
	process.turbulence_noise_scale = 2.5
	process.turbulence_influence_min = 0.02
	process.turbulence_influence_max = 0.06
	process.scale_min = 0.6
	process.scale_max = 1.4
	var snow: GPUParticles3D = GPUParticles3D.new()
	snow.name = "Snowfall"
	snow.amount = clampi(int(size.x * size.z * SNOW_PER_M2), 100, 4000)
	snow.lifetime = lifetime
	snow.preprocess = lifetime
	snow.process_material = process
	snow.draw_pass_1 = flake
	snow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	snow.position = low + Vector3(size.x * 0.5, SNOW_HEIGHT, size.z * 0.5)
	snow.visibility_aabb = AABB(Vector3(-size.x * 0.5 - 2.0, -SNOW_HEIGHT - 0.5, -size.z * 0.5 - 2.0), size + Vector3(4.0, 1.0, 4.0))
	add_child(snow)
	return snow


func _smoke(top: Vector3, puff: QuadMesh) -> GPUParticles3D:
	var far: float = clampf(top.length() / 40.0, 1.0, 2.5)
	var process: ParticleProcessMaterial = ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.1 * far
	process.direction = Vector3.UP
	process.spread = 12.0
	process.initial_velocity_min = 0.35
	process.initial_velocity_max = 0.55
	process.gravity = WIND * 1.6 + Vector3.UP * 0.05
	process.damping_min = 0.05
	process.damping_max = 0.1
	process.scale_min = 0.5 * far
	process.scale_max = 0.8 * far
	var grow: Curve = Curve.new()
	grow.add_point(Vector2(0.0, 0.5))
	grow.add_point(Vector2(1.0, 3.2))
	var grow_texture: CurveTexture = CurveTexture.new()
	grow_texture.curve = grow
	process.scale_curve = grow_texture
	var fade: Gradient = Gradient.new()
	fade.set_color(0, Color(1.0, 1.0, 1.0, 0.0))
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	fade.add_point(0.15, Color(1.0, 1.0, 1.0, 1.0))
	fade.add_point(0.6, Color(1.0, 1.0, 1.0, 0.5))
	var fade_texture: GradientTexture1D = GradientTexture1D.new()
	fade_texture.gradient = fade
	process.color_ramp = fade_texture
	var smoke: GPUParticles3D = GPUParticles3D.new()
	smoke.name = "ChimneySmoke"
	smoke.amount = 18
	smoke.lifetime = SMOKE_LIFETIME
	smoke.preprocess = SMOKE_LIFETIME
	smoke.process_material = process
	smoke.draw_pass_1 = puff
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	smoke.position = top
	smoke.visibility_aabb = AABB(Vector3(-6.0, -1.0, -6.0), Vector3(12.0, 12.0, 12.0) * far)
	add_child(smoke)
	return smoke


## Unshaded soft round sprite: the colour fades to the edge (a radial gradient), with the vertex colour's alpha.
func _soft_material(color: Color, billboard: BaseMaterial3D.BillboardMode) -> StandardMaterial3D:
	var dot: Gradient = Gradient.new()
	dot.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	dot.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var texture: GradientTexture2D = GradientTexture2D.new()
	texture.gradient = dot
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 64
	texture.height = 64
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = billboard
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = color
	mat.albedo_texture = texture
	mat.disable_fog = true
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	return mat
