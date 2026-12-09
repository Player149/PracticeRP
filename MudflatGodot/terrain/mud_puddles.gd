extends RefCounted

const CELL := 0.06
const RADIUS := 7
const LIMIT := 128
const CARDINAL := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]

var terrain: Node3D
var pools := {}
var buckets := {}
var dirty := {}
var material := StandardMaterial3D.new()

func _init(owner_terrain: Node3D) -> void:
	terrain = owner_terrain
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.29, 0.39, 0.32, 0.72)
	material.roughness = 0.29
	material.cull_mode = BaseMaterial3D.CULL_DISABLED

func clear() -> void:
	for pool: Dictionary in pools.values():
		pool.node.free()
	pools.clear()
	buckets.clear()
	dirty.clear()

func seed_at(point: Vector3, wetness: float) -> void:
	var key := Vector2i((Vector2(point.x, point.z) / CELL).round())
	for existing: Vector2i in _nearby(Vector2(key)):
		if (existing - key).length_squared() <= 12:
			dirty[existing] = true
			return
	if pools.size() >= LIMIT:
		return
	var node := MeshInstance3D.new()
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	terrain.add_child(node)
	pools[key] = {"node": node, "cap": point.y - 0.017, "depth": lerpf(0.025, 0.075, wetness), "level": INF}
	var bucket := _bucket(Vector2(key))
	if not buckets.has(bucket):
		buckets[bucket] = []
	buckets[bucket].append(key)
	dirty[key] = true

func invalidate(key: Vector2i) -> void:
	var location: Vector2 = Vector2(key) * terrain.SAMPLE / CELL
	for origin: Vector2i in _nearby(location):
		var distance: Vector2 = (Vector2(origin) - location).abs()
		if maxf(distance.x, distance.y) <= RADIUS + 1:
			dirty[origin] = true

func _bucket(point: Vector2) -> Vector2i:
	return Vector2i((point / (RADIUS + 1.0)).floor())

func _nearby(point: Vector2) -> Array:
	var center := _bucket(point)
	var result := []
	for z in range(-1, 2):
		for x in range(-1, 2):
			result.append_array(buckets.get(center + Vector2i(x, z), []))
	return result

func advance(sea: MeshInstance3D, delta: float) -> void:
	if not dirty.is_empty():
		var key: Vector2i = dirty.keys()[0]
		dirty.erase(key)
		_rebuild(key)
	for key: Vector2i in pools:
		var pool: Dictionary = pools[key]
		var position := Vector3(key.x * CELL, pool.level, key.y * CELL)
		var chunk: Vector2i = terrain.chunk_at(position)
		pool.node.visible = pool.node.mesh != null and terrain.chunks.has(chunk) and (
			sea == null or not sea.connected_at(position) or sea.position.y < pool.level)
		if pool.node.visible:
			pool.node.position.y = move_toward(pool.node.position.y, 0.0, 0.06 * delta)

func _rebuild(key: Vector2i) -> void:
	var pool: Dictionary = pools[key]
	var heights := {}
	var bottom := key
	for z in range(-RADIUS, RADIUS + 1):
		for x in range(-RADIUS, RADIUS + 1):
			var cell := key + Vector2i(x, z)
			var height: float = terrain.height_at(cell.x * CELL, cell.y * CELL)
			heights[cell] = height
			if maxi(absi(x), absi(z)) <= 2 and height < float(heights.get(bottom, INF)):
				bottom = cell
	var floor_height: float = heights[bottom]
	var level := minf(pool.cap, floor_height + float(pool.depth))
	var cells: Array[Vector2i] = []
	for attempt in 4:
		if level - floor_height < 0.008:
			break
		cells = _basin(bottom, level, heights)
		if not cells.is_empty():
			break
		level -= 0.011
	pool.level = level
	var was_empty: bool = pool.node.mesh == null
	pool.node.mesh = _mesh(cells, heights, level) if not cells.is_empty() else null
	if was_empty and pool.node.mesh != null:
		pool.node.position.y = -minf(0.026, (level - floor_height) * 0.65)

func _basin(bottom: Vector2i, level: float, heights: Dictionary) -> Array[Vector2i]:
	var cells: Array[Vector2i] = [bottom]
	var visited := {bottom: true}
	var index := 0
	while index < cells.size():
		var cell := cells[index]
		index += 1
		for direction: Vector2i in CARDINAL:
			var adjacent := cell + direction
			if not heights.has(adjacent):
				return []
			if not visited.has(adjacent) and float(heights[adjacent]) < level:
				visited[adjacent] = true
				cells.append(adjacent)
	return cells

func _mesh(cells: Array[Vector2i], heights: Dictionary, level: float) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var squares := {}
	for cell in cells:
		for offset: Vector2i in [Vector2i.ZERO, Vector2i.LEFT, Vector2i.UP, -Vector2i.ONE]:
			squares[cell + offset] = true
	for key: Vector2i in squares:
		var corners := [key, key + Vector2i.RIGHT, key + Vector2i.ONE, key + Vector2i.DOWN]
		for triangle in [[0, 1, 2], [0, 2, 3]]:
			var polygon := PackedVector3Array()
			for i in 3:
				var a: Vector2i = corners[triangle[i]]
				var b: Vector2i = corners[triangle[(i + 1) % 3]]
				var a_height := float(heights[a])
				var b_height := float(heights[b])
				var from := Vector3(a.x * CELL, level, a.y * CELL)
				var to := Vector3(b.x * CELL, level, b.y * CELL)
				if a_height < level:
					polygon.append(from)
				if (a_height < level) != (b_height < level):
					polygon.append(from.lerp(to, (level - a_height) / (b_height - a_height)))
			for i in range(1, polygon.size() - 1):
				for vertex: Vector3 in [polygon[0], polygon[i], polygon[i + 1]]:
					surface.set_normal(Vector3.UP)
					surface.add_vertex(vertex)
	return surface.commit()
