extends MeshInstance3D

const ORIGIN := Vector2(-24.0, -24.0)
const GRID := Vector2i(80, 88)
const CELL := 0.6
const LOW := -3.0
const LEVEL_STEP := 0.05
const LEVEL_COUNT := 96

var levels := PackedFloat32Array()
var mask_job: Thread
var active_seed := 0
var queued_profile := {}
var water_material: ShaderMaterial

func _ready() -> void:
	water_material = (mesh.material as ShaderMaterial).duplicate()
	material_override = water_material

func reset(seed_value: int, amplitude: float, depth: float) -> void:
	active_seed = seed_value
	levels = PackedFloat32Array()
	water_material.set_shader_parameter("mask_ready", false)
	queued_profile = {"seed": seed_value, "amplitude": amplitude, "depth": depth}
	_start_job()

func _process(_delta: float) -> void:
	if mask_job == null or mask_job.is_alive():
		return
	var result: Dictionary = mask_job.wait_to_finish()
	mask_job = null
	if queued_profile.is_empty() and result.seed == active_seed:
		levels = result.levels
		var image := Image.create_from_data(GRID.x, GRID.y, false, Image.FORMAT_RF, levels.to_byte_array())
		water_material.set_shader_parameter("flood_levels", ImageTexture.create_from_image(image))
		water_material.set_shader_parameter("mask_ready", true)
	_start_job()

func connected_at(point: Vector3) -> bool:
	var key := Vector2i(((Vector2(point.x, point.z) - ORIGIN) / CELL).floor())
	if key.x < 0 or key.x >= GRID.x or key.y < 0:
		return true
	if key.y >= GRID.y or levels.is_empty():
		return false
	return levels[key.y * GRID.x + key.x] <= global_position.y

func _start_job() -> void:
	if mask_job != null or queued_profile.is_empty():
		return
	var job := Thread.new()
	var config := queued_profile
	queued_profile = {}
	if job.start(_build_mask.bind(config), Thread.PRIORITY_LOW) == OK:
		mask_job = job
	else:
		var result := _build_mask(config)
		levels = result.levels
		var image := Image.create_from_data(GRID.x, GRID.y, false, Image.FORMAT_RF, levels.to_byte_array())
		water_material.set_shader_parameter("flood_levels", ImageTexture.create_from_image(image))
		water_material.set_shader_parameter("mask_ready", true)

func _build_mask(config: Dictionary) -> Dictionary:
	var profile = preload("res://terrain/mud_profile.gd").new(config.seed, config.amplitude, config.depth)
	var count := GRID.x * GRID.y
	var elevations := PackedInt32Array()
	var visited := PackedByteArray()
	var result := PackedFloat32Array()
	elevations.resize(count)
	visited.resize(count)
	result.resize(count)
	var buckets := []
	for i in LEVEL_COUNT:
		buckets.append([])
	for z in GRID.y:
		for x in GRID.x:
			var p := ORIGIN + (Vector2(x, z) + Vector2(0.5, 0.5)) * CELL
			var index := z * GRID.x + x
			var level := clampi(ceili((profile.height_at(p.x, p.y) - LOW) / LEVEL_STEP), 0, LEVEL_COUNT - 1)
			elevations[index] = level
			if z == 0 or x == 0 or x == GRID.x - 1:
				buckets[level].append(index)
				visited[index] = 1
	# Visit height bands in rising order. A cell floods at the lowest sea level
	# that can reach it from an ocean-facing edge without crossing higher ground.
	for level in LEVEL_COUNT:
		var queue: Array = buckets[level]
		var head := 0
		while head < queue.size():
			var index: int = queue[head]
			head += 1
			result[index] = LOW + level * LEVEL_STEP
			var x := index % GRID.x
			var z := index / GRID.x
			for direction: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				var neighbor := Vector2i(x, z) + direction
				if neighbor.x < 0 or neighbor.y < 0 or neighbor.x >= GRID.x or neighbor.y >= GRID.y:
					continue
				var adjacent := neighbor.y * GRID.x + neighbor.x
				if visited[adjacent] != 0:
					continue
				visited[adjacent] = 1
				buckets[maxi(level, elevations[adjacent])].append(adjacent)
	return {"seed": config.seed, "levels": result}

func _exit_tree() -> void:
	if mask_job != null:
		mask_job.wait_to_finish()
