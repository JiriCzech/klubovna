class_name CharacterWounds
extends RefCounted
## Wounds and blood for the zombie finale: a bullet hole, a bite or a cut as a decal on the bone that was hit (it moves
## with the body), a spray of blood from the hit, and stains on the snow. The textures are drawn here, once.
##
## Decals reach only `ClubhouseRoom.LAYER_DYNAMIC` (characters and loose things): the arena and the room are not
## painted by a wound; stains are the other way round.

enum Kind { BULLET, BITE, CUT }

const MAX_PER_RIG: int = 16
const MAX_STAINS: int = 96
const TEXTURE_SIZE: int = 64
const SIZES: Dictionary[int, float] = {Kind.BULLET: 0.075, Kind.BITE: 0.15, Kind.CUT: 0.17}
const BLOOD_DARK: Color = Color(0.24, 0.014, 0.012)
const BLOOD_RED: Color = Color(0.56, 0.025, 0.018)

static var _textures: Dictionary[int, Texture2D] = {}
static var _stain_texture: Texture2D = null
static var _stain_mesh: QuadMesh = null
static var _drop_mesh: QuadMesh = null
static var _mist_mesh: QuadMesh = null
static var _chunk_mesh: QuadMesh = null
static var _stains: Array = []


## Removes references to blood stains that were freed (e.g. after a scene reload).
static func _prune_stains() -> void:
	var live: Array = []
	for entry: Variant in _stains:
		if is_instance_valid(entry):
			live.append(entry)
	_stains = live


## Takes every wound off `rig` (a body that is used again for somebody new).
static func clear(rig: CharacterRig) -> void:
	var skel: Skeleton3D = rig.get_skeleton() if rig != null else null
	if skel == null:
		return
	for child: Node in skel.get_children():
		if child is BoneAttachment3D and String(child.name).begins_with("Wounds_"):
			for decal: Node in child.get_children():
				decal.queue_free()


## Removes wound decals attached to the head, jaw, or eyes (called when a head shot bursts the head).
static func clear_head(rig: CharacterRig) -> void:
	var skel: Skeleton3D = rig.get_skeleton() if rig != null else null
	if skel == null:
		return
	for child: Node in skel.get_children():
		if not (child is BoneAttachment3D):
			continue
		var holder_name: String = String(child.name)
		if holder_name == "Wounds_Head" or holder_name.begins_with("Wounds_LeftEye") \
				or holder_name.begins_with("Wounds_RightEye") or holder_name.begins_with("Wounds_Jaw"):
			for decal: Node in child.get_children():
				decal.queue_free()


## A wound on `rig` where the hit landed (world point, the surface's outward normal there). `bone_name` empty: the bone
## nearest to the point. Returns the decal, or null when the rig has no skeleton.
static func add(rig: CharacterRig, world_point: Vector3, world_normal: Vector3, kind: Kind, bone_name: String = "") -> Decal:
	var skel: Skeleton3D = rig.get_skeleton() if rig != null else null
	if skel == null:
		return null
	var bone: int = skel.find_bone(bone_name) if not bone_name.is_empty() else nearest_bone(skel, world_point)
	if bone < 0:
		return null
	var holder_name: String = "Wounds_" + skel.get_bone_name(bone)
	var holder: BoneAttachment3D = skel.get_node_or_null(holder_name) as BoneAttachment3D
	if holder == null:
		holder = BoneAttachment3D.new()
		holder.name = holder_name
		holder.bone_idx = bone
		skel.add_child(holder)
	var existing: int = 0
	for child: Node in skel.get_children():
		if child is BoneAttachment3D and String(child.name).begins_with("Wounds_"):
			existing += child.get_child_count()
	if existing >= MAX_PER_RIG:
		return null
	var decal: Decal = Decal.new()
	decal.texture_albedo = texture(kind)
	var size: float = SIZES[kind] * randf_range(0.85, 1.2)
	decal.size = Vector3(size, 0.18, size)
	decal.cull_mask = ClubhouseRoom.LAYER_DYNAMIC
	decal.upper_fade = 0.2
	decal.lower_fade = 0.2
	decal.albedo_mix = 1.0
	holder.add_child(decal)
	var up: Vector3 = world_normal.normalized() if world_normal.length() > 0.001 else Vector3.UP
	var side: Vector3 = up.cross(Vector3.UP if absf(up.y) < 0.95 else Vector3.RIGHT).normalized()
	var wanted: Transform3D = Transform3D(Basis(side, up, side.cross(up)).rotated(up, randf() * TAU), world_point)
	var bone_world: Transform3D = skel.global_transform * skel.get_bone_global_pose(bone)
	decal.transform = bone_world.affine_inverse() * wanted
	return decal


## How many wounds the rig carries.
static func count(rig: CharacterRig) -> int:
	var skel: Skeleton3D = rig.get_skeleton() if rig != null else null
	if skel == null:
		return 0
	var total: int = 0
	for child: Node in skel.get_children():
		if child is BoneAttachment3D and String(child.name).begins_with("Wounds_"):
			total += child.get_child_count()
	return total


## The bone whose joint (or the middle of the bone to its first child) is nearest to a world point.
static func nearest_bone(skel: Skeleton3D, world_point: Vector3) -> int:
	var local: Vector3 = skel.global_transform.affine_inverse() * world_point
	var best: int = -1
	var best_gap: float = INF
	for bone: int in range(skel.get_bone_count()):
		var bone_name: String = skel.get_bone_name(bone)
		if bone_name.contains("Thumb") or bone_name.contains("Index") or bone_name.contains("Middle") or bone_name.contains("Ring") \
				or bone_name.contains("Little") or bone_name.contains("Eye") or bone_name.contains("Drawstring") or bone_name.contains("Hood"):
			continue
		var head: Vector3 = skel.get_bone_global_pose(bone).origin
		var gap: float = head.distance_to(local)
		var children: PackedInt32Array = skel.get_bone_children(bone)
		if not children.is_empty():
			gap = minf(gap, ((head + skel.get_bone_global_pose(children[0]).origin) * 0.5).distance_to(local))
		if gap < best_gap:
			best_gap = gap
			best = bone
	return best


## Blood thrown from a hit at `point` along `direction` (world). `mist` adds a fine red cloud (a head shot).
static func spray(parent: Node, point: Vector3, direction: Vector3, amount: int, mist: bool = false) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var drops: GPUParticles3D = _burst(_drops(), amount, 0.9, direction, 1.4, 3.8, 32.0, 9.8)
	parent.add_child(drops)
	drops.global_position = point
	drops.emitting = true
	if mist:
		var cloud: GPUParticles3D = _burst(_mist(), 10, 0.7, direction, 0.5, 1.4, 60.0, 0.6)
		parent.add_child(cloud)
		cloud.global_position = point
		cloud.emitting = true


## Dense crimson mist, blood spray, neck fountain, and flying dark-red pieces for a bursting head kill.
static func head_burst(parent: Node, point: Vector3, direction: Vector3) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var dir: Vector3 = direction.normalized() if direction.length() > 0.001 else Vector3.UP
	var drops: GPUParticles3D = _burst(_drops(), 44, 1.05, dir, 2.0, 5.2, 48.0, 10.5)
	parent.add_child(drops)
	drops.global_position = point
	drops.emitting = true
	var fountain: GPUParticles3D = _burst(_drops(), 18, 0.85, (Vector3.UP * 0.85 + dir * 0.35).normalized(), 1.6, 3.6, 34.0, 11.0)
	parent.add_child(fountain)
	fountain.global_position = point + Vector3.DOWN * 0.08
	fountain.emitting = true
	var cloud: GPUParticles3D = _burst(_mist(), 24, 0.95, dir, 0.5, 1.85, 72.0, 0.45)
	parent.add_child(cloud)
	cloud.global_position = point
	cloud.emitting = true
	var chunk_dir: Vector3 = (dir * 0.65 + Vector3.UP * 0.35).normalized()
	var chunks: GPUParticles3D = _burst(_chunks(), 10, 1.15, chunk_dir, 2.2, 4.9, 52.0, 12.5)
	parent.add_child(chunks)
	chunks.global_position = point
	chunks.emitting = true


## A persistent blood stain quad on the ground/snow (unshaded so it stays visible over `exterior_night`'s emission).
## The oldest valid stain goes when `max_stains` is reached.
static func stain(parent: Node, point: Vector3, size: float, max_stains: int = MAX_STAINS) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var limit: int = maxi(max_stains, 1)
	_prune_stains()
	while _stains.size() >= limit:
		var old: Variant = _stains.pop_front()
		if is_instance_valid(old):
			(old as Node3D).queue_free()
	var ground_pos: Vector3 = point
	var ground_normal: Vector3 = Vector3.UP
	var world_3d: World3D = (parent as Node3D).get_world_3d() if parent is Node3D else null
	if world_3d != null:
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
				point + Vector3.UP * 0.8, point + Vector3.DOWN * 1.4)
		query.collision_mask = ClubhouseRoom.PHYSICS_WORLD
		var hit: Dictionary = world_3d.direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			ground_pos = hit["position"]
			ground_normal = (hit["normal"] as Vector3).normalized()
	var patch: MeshInstance3D = MeshInstance3D.new()
	patch.name = "BloodStain"
	patch.mesh = _get_stain_mesh()
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	patch.layers = ClubhouseRoom.LAYER_STATIC | 4 | 8
	parent.add_child(patch)
	var up: Vector3 = ground_normal if ground_normal.length() > 0.01 else Vector3.UP
	var side: Vector3 = up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	var basis: Basis = Basis(side, up, side.cross(up)).rotated(up, randf() * TAU)
	patch.global_transform = Transform3D(basis.scaled(Vector3(size, size, size)), ground_pos + up * 0.018)
	_stains.append(patch)


## Creates a standalone persistent blood stain mesh (not tracked in the combat ring buffer; caller frees it).
static func create_stain_mesh(size: float, at: Vector3, normal: Vector3 = Vector3.UP, yaw: float = 0.0) -> MeshInstance3D:
	var patch: MeshInstance3D = MeshInstance3D.new()
	patch.name = "BloodStain"
	patch.mesh = _get_stain_mesh()
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	patch.layers = ClubhouseRoom.LAYER_STATIC | 4 | 8
	var up: Vector3 = normal.normalized() if normal.length() > 0.01 else Vector3.UP
	var side: Vector3 = up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	var basis: Basis = Basis(side, up, side.cross(up)).rotated(up, yaw)
	patch.transform = Transform3D(basis.scaled(Vector3(size, size, size)), at + up * 0.022)
	return patch


## Queues all active ground blood stains for removal without clearing static texture/mesh caches (safe mid-frame).
static func clear_scene_stains() -> void:
	for entry: Variant in _stains:
		if is_instance_valid(entry):
			(entry as Node3D).queue_free()
	_stains.clear()


## Frees all ground blood stains and static caches (used by tests before quitting).
static func clear_all_stains() -> void:
	for entry: Variant in _stains:
		if is_instance_valid(entry):
			(entry as Node3D).free()
	_stains.clear()
	_textures.clear()
	_stain_texture = null
	_stain_mesh = null
	_drop_mesh = null
	_mist_mesh = null
	_chunk_mesh = null


## Number of valid blood stains currently in the tree.
static func active_stain_count() -> int:
	var total: int = 0
	for entry: Variant in _stains:
		if is_instance_valid(entry) and (entry as Node3D).is_inside_tree():
			total += 1
	return total


static func texture(kind: Kind) -> Texture2D:
	if not _textures.has(kind):
		_textures[kind] = _draw_texture(kind)
	return _textures[kind]


static func _burst(mesh: QuadMesh, amount: int, lifetime: float, direction: Vector3, speed_min: float, speed_max: float,
		spread: float, gravity: float) -> GPUParticles3D:
	var process: ParticleProcessMaterial = ParticleProcessMaterial.new()
	process.direction = direction.normalized() if direction.length() > 0.001 else Vector3.UP
	process.spread = spread
	process.initial_velocity_min = speed_min
	process.initial_velocity_max = speed_max
	process.gravity = Vector3.DOWN * gravity
	process.damping_min = 0.4
	process.damping_max = 1.2
	process.scale_min = 0.5
	process.scale_max = 1.5
	var fade: Gradient = Gradient.new()
	fade.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	fade.add_point(0.7, Color(1.0, 1.0, 1.0, 0.9))
	var fade_texture: GradientTexture1D = GradientTexture1D.new()
	fade_texture.gradient = fade
	process.color_ramp = fade_texture
	var particles: GPUParticles3D = GPUParticles3D.new()
	particles.name = "Blood"
	particles.one_shot = true
	particles.explosiveness = 0.92
	particles.amount = maxi(amount, 1)
	particles.lifetime = lifetime
	particles.process_material = process
	particles.draw_pass_1 = mesh
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.visibility_aabb = AABB(Vector3(-3.0, -3.0, -3.0), Vector3(6.0, 6.0, 6.0))
	particles.finished.connect(particles.queue_free)
	return particles


static func _drops() -> QuadMesh:
	if _drop_mesh == null:
		_drop_mesh = QuadMesh.new()
		_drop_mesh.size = Vector2.ONE * 0.032
		_drop_mesh.material = _particle_material(BLOOD_RED)
	return _drop_mesh


static func _mist() -> QuadMesh:
	if _mist_mesh == null:
		_mist_mesh = QuadMesh.new()
		_mist_mesh.size = Vector2.ONE * 0.22
		var mat: StandardMaterial3D = _particle_material(Color(BLOOD_RED, 0.58))
		_mist_mesh.material = mat
	return _mist_mesh


static func _chunks() -> QuadMesh:
	if _chunk_mesh == null:
		_chunk_mesh = QuadMesh.new()
		_chunk_mesh.size = Vector2.ONE * 0.068
		_chunk_mesh.material = _particle_material(Color(0.28, 0.016, 0.014, 0.96))
	return _chunk_mesh


static func _get_stain_mesh() -> QuadMesh:
	if _stain_mesh == null:
		if _stain_texture == null:
			_stain_texture = _draw_texture(-1)
		_stain_mesh = QuadMesh.new()
		_stain_mesh.size = Vector2.ONE
		_stain_mesh.orientation = PlaneMesh.FACE_Y
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.78, 0.72, 0.72, 0.90)
		mat.albedo_texture = _stain_texture
		mat.disable_fog = false
		_stain_mesh.material = mat
	return _stain_mesh


static func _particle_material(color: Color) -> StandardMaterial3D:
	var dot: Gradient = Gradient.new()
	dot.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	dot.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	dot.add_point(0.55, Color(1.0, 1.0, 1.0, 0.95))
	var round_texture: GradientTexture2D = GradientTexture2D.new()
	round_texture.gradient = dot
	round_texture.fill = GradientTexture2D.FILL_RADIAL
	round_texture.fill_from = Vector2(0.5, 0.5)
	round_texture.fill_to = Vector2(1.0, 0.5)
	round_texture.width = 32
	round_texture.height = 32
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = color
	mat.albedo_texture = round_texture
	return mat


## Draws a wound (or, for kind -1, a stain) into a small texture: dark at the middle, a red rim, spatters.
static func _draw_texture(kind: int) -> Texture2D:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7151 + kind * 31
	var image: Image = Image.create(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.seed = 31 + kind
	noise.frequency = 0.09
	var half: float = TEXTURE_SIZE * 0.5
	var spots: Array[Vector3] = []
	match kind:
		Kind.BULLET:
			spots.append(Vector3(0.0, 0.0, 0.42))
			for _i: int in range(6):
				var angle: float = rng.randf() * TAU
				var dist: float = rng.randf_range(0.45, 0.85)
				spots.append(Vector3(cos(angle) * dist, sin(angle) * dist, rng.randf_range(0.05, 0.12)))
		Kind.BITE:
			for i: int in range(9):
				var angle: float = lerpf(-2.4, 2.4, float(i) / 8.0)
				spots.append(Vector3(sin(angle) * 0.55, cos(angle) * 0.38 - 0.1, rng.randf_range(0.13, 0.19)))
			spots.append(Vector3(0.0, 0.05, 0.35))
		Kind.CUT:
			for i: int in range(9):
				var t: float = float(i) / 8.0
				spots.append(Vector3(lerpf(-0.75, 0.75, t), lerpf(-0.2, 0.25, t) + rng.randf_range(-0.04, 0.04), 0.16))
		_:
			spots.append(Vector3(0.0, 0.0, 0.62))
			for _i: int in range(9):
				var angle: float = rng.randf() * TAU
				var dist: float = rng.randf_range(0.4, 0.9)
				spots.append(Vector3(cos(angle) * dist, sin(angle) * dist, rng.randf_range(0.06, 0.2)))
	for y: int in range(TEXTURE_SIZE):
		for x: int in range(TEXTURE_SIZE):
			var u: float = (float(x) + 0.5 - half) / half
			var v: float = (float(y) + 0.5 - half) / half
			var wobble: float = noise.get_noise_2d(float(x), float(y)) * 0.12
			var cover: float = 0.0
			var core: float = 0.0
			for spot: Vector3 in spots:
				var gap: float = Vector2(u - spot.x, v - spot.y).length() + wobble
				cover = maxf(cover, 1.0 - smoothstep(spot.z * 0.75, spot.z, gap))
				core = maxf(core, 1.0 - smoothstep(spot.z * 0.2, spot.z * 0.55, gap))
			if cover <= 0.001:
				continue
			var color: Color = BLOOD_RED.lerp(BLOOD_DARK, 0.35 + 0.4 * (noise.get_noise_2d(float(x) * 3.0, float(y) * 3.0) * 0.5 + 0.5))
			if kind == Kind.BULLET or kind == Kind.BITE:
				color = color.lerp(Color(0.04, 0.0, 0.0), core * 0.9)
			image.set_pixel(x, y, Color(color, cover))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
