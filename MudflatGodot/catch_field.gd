extends Node3D

const SPECIES := ["바지락", "칠게", "낙지", "황금 조개"]
const VALUES := [30, 50, 95, 400]
const COLORS := [Color("dcc8a6"), Color("c76d49"), Color("945d7f"), Color("ffd365")]
const CLUE_COLOR := Color("30241d")

var terrain
var day := 1
var seed_value := 0
var spots := {}
var clue_mesh := SphereMesh.new()
var catch_mesh := SphereMesh.new()
var materials: Array[StandardMaterial3D] = []

func _ready() -> void:
	clue_mesh.radius = 0.055
	clue_mesh.height = 0.025
	clue_mesh.radial_segments = 8
	clue_mesh.rings = 4
	catch_mesh.radius = 0.08
	catch_mesh.height = 0.11
	catch_mesh.radial_segments = 8
	catch_mesh.rings = 4
	for color: Color in COLORS + [CLUE_COLOR]:
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		materials.append(material)

func reset(new_day: int, world_seed: int) -> void:
	for node in get_children():
		node.free()
	spots.clear()
	day = new_day
	seed_value = world_seed

func load_chunk(key: Vector2i) -> void:
	if not spots.has(key):
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(Vector3i(key.x, key.y, seed_value))
		var location: Vector2 = (Vector2(key) + Vector2(rng.randf_range(0.22, 0.78), rng.randf_range(0.22, 0.78))) * terrain.CHUNK_SIZE
		if location.y >= terrain.DIG_LIMIT_Z:
			return
		var roll := rng.randf()
		var wetness: float = terrain.profile.wetness_at(location.x, location.y)
		var kind := 0 if wetness < 0.46 else (1 if wetness < 0.69 else 2)
		if roll < 0.35:
			kind = -1
		elif day >= 3 and roll > 0.97:
			kind = 3
		spots[key] = {
			"point": Vector3(location.x, terrain.height_at(location.x, location.y), location.y),
			"kind": kind, "started": false, "exposed": false, "taken": false, "node": null,
		}
	var spot: Dictionary = spots[key]
	if spot.taken or (spot.started and not spot.exposed):
		return
	_show_model(spot)

func unload_chunk(key: Vector2i) -> void:
	if spots.has(key):
		_remove_model(spots[key])

func record_dig(key: Vector2i, point: Vector3) -> void:
	if not spots.has(key):
		return
	var spot: Dictionary = spots[key]
	if spot.taken or spot.started:
		return
	spot.started = true
	spot.point = point - Vector3(0, 0.135, 0)
	_remove_model(spot)

func refresh_near(point: Vector3) -> void:
	var chunk: Vector2i = terrain.chunk_at(point)
	for z in range(-1, 2):
		for x in range(-1, 2):
			var key := chunk + Vector2i(x, z)
			if not spots.has(key) or not terrain.chunks.has(key):
				continue
			var spot: Dictionary = spots[key]
			if not spot.started or spot.kind < 0 or spot.taken:
				continue
			var origin: Vector3 = spot.point
			var exposed: bool = terrain.density_at(origin + Vector3.UP * 0.025) >= 0.0
			if exposed and not spot.exposed:
				_show_model(spot)
			elif not exposed and spot.exposed:
				_remove_model(spot)
			spot.exposed = exposed

func aimed_at(camera: Camera3D) -> Dictionary:
	var chunk: Vector2i = terrain.chunk_at(camera.global_position)
	var best := 0.96
	var result := {}
	for z in range(-1, 2):
		for x in range(-1, 2):
			var spot: Dictionary = spots.get(chunk + Vector2i(x, z), {})
			if spot.is_empty() or not spot.exposed or spot.taken or not is_instance_valid(spot.node):
				continue
			var offset: Vector3 = spot.point + Vector3.UP * 0.06 - camera.global_position
			if offset.length() > 3.2:
				continue
			var alignment := -camera.global_basis.z.dot(offset.normalized())
			if alignment > best:
				best = alignment
				result = spot
	return result

func model_for(kind: int) -> MeshInstance3D:
	var model := MeshInstance3D.new()
	model.mesh = catch_mesh
	model.material_override = materials[kind]
	return model

func _show_model(spot: Dictionary) -> void:
	var model := model_for(spot.kind) if spot.started else model_for(COLORS.size())
	if not spot.started:
		model.mesh = clue_mesh
	add_child(model)
	model.position = spot.point
	if not spot.started:
		model.position.y += 0.012
	spot.node = model

func _remove_model(spot: Dictionary) -> void:
	if is_instance_valid(spot.node):
		spot.node.queue_free()
	spot.node = null
