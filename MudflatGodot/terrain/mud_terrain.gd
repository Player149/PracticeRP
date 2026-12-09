@tool
extends Node3D

const Profile = preload("res://terrain/mud_profile.gd")
const Mesher = preload("res://terrain/mud_mesher.gd")
const Puddles = preload("res://terrain/mud_puddles.gd")
const MAX_DIG_DEPTH := 1.2
const MAX_MESH_JOBS := 2
const SAMPLE := 0.05
const PATCH_CELLS := 32
const BASE_STEP := 8
const COARSE_PER_PATCH := PATCH_CELLS / BASE_STEP
const PATCHES_PER_CHUNK := 3
const CHUNK_SIZE := SAMPLE * PATCH_CELLS * PATCHES_PER_CHUNK
const MIN_CHUNK := Vector2i(-5, -5)
const MAX_CHUNK := Vector2i(4, 5)
const DIG_LIMIT_Z := 20.0
signal chunk_loaded(key: Vector2i)
signal chunk_unloaded(key: Vector2i)

const CARDINAL := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]

@export var world_seed := 9047:
	set(value):
		world_seed = value
		_queue_preview()
@export var editor_preview := true:
	set(value):
		editor_preview = value
		_queue_preview()
@export_range(0, 2) var preview_radius := 1:
	set(value):
		preview_radius = value
		_queue_preview()
@export_range(0.0, 2.0, 0.05) var relief_amplitude := 0.58:
	set(value):
		relief_amplitude = value
		_queue_preview()
@export_range(0.0, 1.5, 0.05) var channel_depth := 0.46:
	set(value):
		channel_depth = value
		_queue_preview()
@export_range(1, 4) var load_radius := 2
@export_range(0.0, 1.0, 0.01) var flow_threshold := 0.64
@export_range(0.0, 1.0, 0.01) var seep_threshold := 0.66

var puddles: Puddles
var profile
var chunks := {}
var patches := {}
var mesh_jobs := {}
var last_meshing_usec := 0
var edits := {}
var base_samples := {}
var dirty := {}
var refined_patches := {}
var settling := {}
var load_queue: Array[Vector2i] = []
var focus_chunk := Vector2i(999, 999)
var material := StandardMaterial3D.new()
var settle_clock := 0.0
var last_patch_usec := 0
var preview_pending := false

func _ready() -> void:
	if not Engine.is_editor_hint():
		puddles = Puddles.new(self)
	material.albedo_color = Color(0.38, 0.29, 0.22)
	material.roughness = 0.92
	_queue_preview()

func _queue_preview() -> void:
	if Engine.is_editor_hint() and is_inside_tree() and not preview_pending:
		preview_pending = true
		call_deferred("_refresh_preview")

func _refresh_preview() -> void:
	preview_pending = false
	_clear()
	if not editor_preview:
		return
	profile = Profile.new(world_seed, relief_amplitude, channel_depth)
	for z in range(-preview_radius, preview_radius + 1):
		for x in range(-preview_radius, preview_radius + 1):
			_load_chunk(Vector2i(x, z + 3), false)

func chunk_at(point: Vector3) -> Vector2i:
	return Vector2i(floori(point.x / CHUNK_SIZE), floori(point.z / CHUNK_SIZE))

func inside_world(chunk: Vector2i) -> bool:
	return chunk.x >= MIN_CHUNK.x and chunk.x <= MAX_CHUNK.x and chunk.y >= MIN_CHUNK.y and chunk.y <= MAX_CHUNK.y

func reset(seed_value: int, spawn: Vector3) -> void:
	_clear()
	profile = Profile.new(seed_value, relief_amplitude, channel_depth)
	update_focus(spawn)
	var nearby := mini(9, load_queue.size())
	for i in range(nearby):
		_load_chunk(load_queue.pop_front())

func _clear() -> void:
	if puddles != null:
		puddles.clear()
	_join_mesh_jobs()
	for chunk in chunks.values():
		chunk.free()
	chunks.clear()
	patches.clear()
	edits.clear()
	base_samples.clear()
	dirty.clear()
	refined_patches.clear()
	last_patch_usec = 0
	last_meshing_usec = 0
	settling.clear()
	load_queue.clear()
	focus_chunk = Vector2i(999, 999)
	settle_clock = 0.0

func update_focus(point: Vector3) -> void:
	var next := chunk_at(point)
	if next == focus_chunk:
		return
	focus_chunk = next
	load_queue.clear()
	for key: Vector2i in chunks.keys():
		var distance := (key - next).abs()
		if maxi(distance.x, distance.y) > load_radius + 1:
			_unload_chunk(key)
	for z in range(-load_radius, load_radius + 1):
		for x in range(-load_radius, load_radius + 1):
			var key := next + Vector2i(x, z)
			if inside_world(key) and not chunks.has(key):
				load_queue.append(key)
	load_queue.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (a - next).length_squared() < (b - next).length_squared())

func advance(delta: float) -> void:
	settle_clock += delta
	if settle_clock >= 0.08:
		_settle_once()
		settle_clock = 0.0
	_update_patches()
	if not load_queue.is_empty():
		_load_chunk(load_queue.pop_front())

func advance_puddles(sea: MeshInstance3D, delta: float) -> void:
	if puddles != null:
		puddles.advance(sea, delta)

func height_at(x: float, z: float) -> float:
	var grid := Vector2(x, z) / SAMPLE
	var cell := Vector2i(grid.floor())
	return _triangle_height(_surface(cell), _surface(cell + Vector2i.RIGHT),
		_surface(cell + Vector2i.DOWN), _surface(cell + Vector2i.ONE), grid - Vector2(cell))

func _surface(key: Vector2i) -> float:
	var base := _base_height(key)
	if not edits.has(key):
		return base
	var column: Dictionary = edits[key]
	var top := ceili(base / SAMPLE) + 1
	var bottom := floori(base / SAMPLE) - 1
	for y: int in column:
		top = maxi(top, y + 1)
		bottom = mini(bottom, y - 1)
	var above := _density_at_sample(base, column, top)
	for y in range(top - 1, bottom - 1, -1):
		var value := _density_at_sample(base, column, y)
		if value <= 0.0:
			return (y + value / (value - above)) * SAMPLE
		above = value
	return base

func density_at(point: Vector3) -> float:
	var grid := point / SAMPLE
	var anchor := Vector3i(grid.floor())
	var f := grid - Vector3(anchor)
	var key := Vector2i(anchor.x, anchor.z)
	var a := _sample_vertical(key, anchor.y, f.y)
	var b := _sample_vertical(key + Vector2i.RIGHT, anchor.y, f.y)
	var c := _sample_vertical(key + Vector2i.DOWN, anchor.y, f.y)
	var d := _sample_vertical(key + Vector2i.ONE, anchor.y, f.y)
	return _triangle_height(a, b, c, d, Vector2(f.x, f.z))

func _sample_vertical(key: Vector2i, y: int, fraction: float) -> float:
	var base := _base_height(key)
	var column: Dictionary = edits.get(key, {})
	return lerpf(_density_at_sample(base, column, y), _density_at_sample(base, column, y + 1), fraction)

func _density_at_sample(base: float, column: Dictionary, y: int) -> float:
	return y * SAMPLE - base + float(column.get(y, 0.0))

func _base_height(key: Vector2i) -> float:
	var coarse := _floor_div(key, BASE_STEP)
	var blend := Vector2(key - coarse * BASE_STEP) / BASE_STEP
	return _triangle_height(_base(coarse), _base(coarse + Vector2i.RIGHT), _base(coarse + Vector2i.DOWN),
		_base(coarse + Vector2i.ONE), blend)

func _base(key: Vector2i) -> float:
	if not base_samples.has(key):
		base_samples[key] = profile.height_at(key.x * SAMPLE * BASE_STEP, key.y * SAMPLE * BASE_STEP)
	return base_samples[key]

func _triangle_height(a: float, b: float, c: float, d: float, blend: Vector2) -> float:
	if blend.x >= blend.y:
		return a + (b - a) * blend.x + (d - b) * blend.y
	return a + (d - c) * blend.x + (c - a) * blend.y

func brush_normal(point: Vector3, collision_normal: Vector3) -> Vector3:
	var x := Vector3.RIGHT * SAMPLE
	var y := Vector3.UP * SAMPLE
	var z := Vector3.BACK * SAMPLE
	var gradient := Vector3(
		density_at(point + x) - density_at(point - x),
		density_at(point + y) - density_at(point - y),
		density_at(point + z) - density_at(point - z)
	).normalized()
	if gradient.dot(collision_normal) >= 0.55:
		return collision_normal.lerp(gradient, 0.72).normalized()
	return collision_normal


func flows_at(point: Vector3) -> bool:
	return profile.wetness_at(point.x, point.z) >= flow_threshold

func excavate(point: Vector3, pull: Vector3, normal := Vector3.UP, size := 1.0) -> bool:
	if point.z >= DIG_LIMIT_Z:
		return false
	var axis := pull.slide(normal).normalized()
	if axis.is_zero_approx():
		axis = Vector3.BACK.slide(normal).normalized()
	if axis.is_zero_approx():
		axis = Vector3.RIGHT
	var width_axis := normal.cross(axis).normalized()
	var scale := clampf(size, 0.65, 2.0)
	var blend_width := 0.026 * scale
	var center := point + (axis * 0.025 + normal * 0.04) * scale
	var middle := Vector3i((center / SAMPLE).round())
	var radius := ceili(0.17 * scale / SAMPLE) + 1
	var changes := {}
	var gaps: Array[Vector3i] = []
	for z in range(middle.z - radius, middle.z + radius + 1):
		for x in range(middle.x - radius, middle.x + radius + 1):
			var key := Vector2i(x, z)
			if not _editable(key):
				continue
			var base := _base_height(key)
			var column: Dictionary = edits.get(key, {})
			for y in range(middle.y - radius, middle.y + radius + 1):
				if y * SAMPLE < base - MAX_DIG_DEPTH:
					continue
				var local := (Vector3(x, y, z) * SAMPLE - center) / scale
				var shape := Vector3(local.dot(axis) / 0.16, local.dot(width_axis) / 0.105, local.dot(normal) / 0.115)
				var carve := (1.0 - shape.length()) * 0.115 * scale
				if carve <= -0.018:
					continue
				var density := _density_at_sample(base, column, y)
				var blend := maxf(blend_width - absf(density - carve), 0.0) / blend_width
				var cut := maxf(density, carve) + blend * blend * blend_width * 0.25
				if cut > density + 0.0002:
					var sample := Vector3i(x, y, z)
					changes[sample] = cut - (y * SAMPLE - base)
					if cut > 0.004 and y * SAMPLE < base:
						gaps.append(sample)
	if changes.is_empty():
		return false
	var touched := {}
	for sample: Vector3i in changes:
		var key := Vector2i(sample.x, sample.z)
		if not edits.has(key):
			edits[key] = {}
		edits[key][sample.y] = changes[sample]
		touched[key] = true
	for key: Vector2i in touched:
		_mark_column(key)
	var wetness: float = profile.wetness_at(point.x, point.z)
	if not gaps.is_empty():
		if wetness >= flow_threshold:
			for gap in gaps:
				_queue_fall_above(gap, 5)
		if puddles != null and wetness >= seep_threshold:
			puddles.seed_at(point, wetness)
	return true

func _editable(key: Vector2i) -> bool:
	return key.y * SAMPLE < DIG_LIMIT_Z and inside_world(chunk_at(Vector3(key.x * SAMPLE, 0, key.y * SAMPLE)))

func _voxel_density(point: Vector3i) -> float:
	var column := Vector2i(point.x, point.z)
	return _density_at_sample(_base_height(column), edits.get(column, {}), point.y)

func _queue_fall_above(gap: Vector3i, ticks: int) -> void:
	var above := gap + Vector3i.UP
	settling[above] = maxi(int(settling.get(above, 0)), ticks)
	for direction: Vector2i in CARDINAL:
		var source := above + Vector3i(direction.x, 0, direction.y)
		settling[source] = maxi(int(settling.get(source, 0)), ticks)

func _settle_once() -> void:
	var moves := {}
	var next := {}
	var processed := 0
	for source: Vector3i in settling.keys():
		var ticks: int = settling[source]
		settling.erase(source)
		processed += 1
		var key := Vector2i(source.x, source.z)
		var solid := _voxel_density(source)
		if solid < -0.003 and not moves.has(source) and _editable(key) and flows_at(Vector3(source) * SAMPLE):
			var destination := _fall_destination(source, moves)
			if destination != source:
				var empty := _voxel_density(destination)
				var transfer := minf(empty - solid, 0.095)
				moves[source] = transfer
				moves[destination] = -transfer
				if ticks > 1:
					next[source] = ticks - 1
					next[destination] = ticks - 1
		if processed >= 96:
			break
	for sample: Vector3i in moves:
		var key := Vector2i(sample.x, sample.z)
		if not edits.has(key):
			edits[key] = {}
		var column: Dictionary = edits[key]
		column[sample.y] = float(column.get(sample.y, 0.0)) + moves[sample]
		_mark_column(key)
	for sample: Vector3i in next:
		var ticks: int = next[sample]
		_queue_fall_above(sample, ticks)
		settling[sample] = maxi(int(settling.get(sample, 0)), ticks)

func _fall_destination(source: Vector3i, moves: Dictionary) -> Vector3i:
	var below := source + Vector3i.DOWN
	if _void_for_mud(below, moves):
		var lower := below + Vector3i.DOWN
		return lower if _void_for_mud(lower, moves) else below
	# Crumbs at an exposed rim can fall diagonally through an open side.
	# Require an extra layer of clearance so undug slopes remain stable.
	for direction: Vector2i in CARDINAL:
		var side := source + Vector3i(direction.x, 0, direction.y)
		var drop := side + Vector3i.DOWN
		var bottom := drop + Vector3i.DOWN
		if _void_for_mud(side, moves) and _void_for_mud(drop, moves) and _void_for_mud(bottom, moves):
			return bottom
	return source

func _void_for_mud(point: Vector3i, moves: Dictionary) -> bool:
	var key := Vector2i(point.x, point.z)
	var column: Dictionary = edits.get(key, {})
	# Work inside excavated space and avoid displacing soil into untouched air.
	return column.has(point.y) and not moves.has(point) and point.y * SAMPLE < _base_height(key) and _voxel_density(point) > 0.004


func _mark_column(key: Vector2i) -> void:
	if puddles != null:
		puddles.invalidate(key)
	var first := _floor_div(key - Vector2i.ONE, BASE_STEP)
	var last := _floor_div(key, BASE_STEP)
	for z in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var cell := Vector2i(x, z)
			var patch := _floor_div(cell, COARSE_PER_PATCH)
			if not refined_patches.has(patch):
				refined_patches[patch] = {}
			refined_patches[patch][cell] = true
			if patches.has(patch):
				dirty[patch] = true

func _floor_div(point: Vector2i, divisor: int) -> Vector2i:
	return Vector2i(floori(float(point.x) / divisor), floori(float(point.y) / divisor))


func _load_chunk(key: Vector2i, with_collision := true) -> void:
	var chunk := Node3D.new()
	chunk.name = "Chunk_%d_%d" % [key.x, key.y]
	add_child(chunk)
	chunks[key] = chunk
	var first := key * PATCHES_PER_CHUNK
	for z in PATCHES_PER_CHUNK:
		for x in PATCHES_PER_CHUNK:
			var patch := first + Vector2i(x, z)
			var mesh_node := MeshInstance3D.new()
			mesh_node.position = Vector3(patch.x * PATCH_CELLS * SAMPLE, 0, patch.y * PATCH_CELLS * SAMPLE)
			mesh_node.material_override = material
			chunk.add_child(mesh_node)
			patches[patch] = mesh_node
			if with_collision:
				var body := StaticBody3D.new()
				body.set_meta("mud_chunk", key)
				mesh_node.add_child(body)
				body.add_child(CollisionShape3D.new())
			_build_base_patch(patch, with_collision)
			if with_collision and refined_patches.has(patch):
				dirty[patch] = true
	if with_collision:
		chunk_loaded.emit(key)

func _unload_chunk(key: Vector2i) -> void:
	for z in PATCHES_PER_CHUNK:
		for x in PATCHES_PER_CHUNK:
			var patch := key * PATCHES_PER_CHUNK + Vector2i(x, z)
			patches.erase(patch)
			dirty.erase(patch)
	chunks[key].queue_free()
	chunks.erase(key)
	chunk_unloaded.emit(key)

func _snapshot(key: Vector2i, include_edits: bool) -> Array:
	var first := key * COARSE_PER_PATCH
	var refined: Dictionary = refined_patches.get(key, {}) if include_edits else {}
	var cells := []
	for z in COARSE_PER_PATCH:
		for x in COARSE_PER_PATCH:
			var cell := first + Vector2i(x, z)
			var origin := cell * BASE_STEP
			var columns := {}
			if refined.has(cell):
				for iz in BASE_STEP + 1:
					for ix in BASE_STEP + 1:
						var local := Vector2i(ix, iz)
						var sample := origin + local
						if edits.has(sample):
							var column: Dictionary = edits[sample]
							columns[local] = column.duplicate()
			cells.append({
				"origin": origin, "columns": columns,
				"heights": PackedFloat32Array([_base(cell), _base(cell + Vector2i.RIGHT),
					_base(cell + Vector2i.DOWN), _base(cell + Vector2i.ONE)]),
			})
	return cells

func _build_base_patch(key: Vector2i, with_collision: bool) -> void:
	var data := Mesher.new().build(_snapshot(key, false), key * PATCH_CELLS, SAMPLE, BASE_STEP)
	_install_patch(key, data, with_collision)

func _update_patches() -> void:
	for key: Vector2i in mesh_jobs.keys():
		var job: Dictionary = mesh_jobs[key]
		var thread: Thread = job.thread
		if thread.is_alive():
			continue
		var data: Dictionary = thread.wait_to_finish()
		mesh_jobs.erase(key)
		if is_instance_id_valid(job.node_id) and patches.get(key) == instance_from_id(job.node_id):
			var start := Time.get_ticks_usec()
			_install_patch(key, data, true)
			last_patch_usec = Time.get_ticks_usec() - start
			last_meshing_usec = data.usec
		break
	if mesh_jobs.size() >= MAX_MESH_JOBS:
		return
	for key: Vector2i in dirty.keys():
		if mesh_jobs.has(key):
			continue
		var thread := Thread.new()
		var mesher := Mesher.new()
		var task := mesher.build.bind(_snapshot(key, true), key * PATCH_CELLS, SAMPLE, BASE_STEP)
		if thread.start(task) == OK:
			mesh_jobs[key] = {"thread": thread, "mesher": mesher, "node_id": patches[key].get_instance_id()}
		else:
			_install_patch(key, task.call(), true)
		dirty.erase(key)
		break

func _install_patch(key: Vector2i, data: Dictionary, with_collision: bool) -> void:
	var node: MeshInstance3D = patches[key]
	var mesh := ArrayMesh.new()
	if not data.vertices.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = data.vertices
		arrays[Mesh.ARRAY_NORMAL] = data.normals
		if not data.indices.is_empty():
			arrays[Mesh.ARRAY_INDEX] = data.indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if with_collision:
		var collider := node.get_child(0).get_child(0) as CollisionShape3D
		if data.collision.is_empty():
			collider.shape = null
		else:
			var shape := ConcavePolygonShape3D.new()
			shape.set_faces(data.collision)
			collider.shape = shape
	node.mesh = mesh

func _join_mesh_jobs() -> void:
	for job: Dictionary in mesh_jobs.values():
		job.thread.wait_to_finish()
	mesh_jobs.clear()

func _exit_tree() -> void:
	_join_mesh_jobs()
