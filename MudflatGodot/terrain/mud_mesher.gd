@tool
extends RefCounted

# The diagonal on each cube face is shared by its neighbor.
const CORNERS := [
	Vector3i(0, 0, 0), Vector3i(1, 0, 0), Vector3i(1, 0, 1), Vector3i(0, 0, 1),
	Vector3i(0, 1, 0), Vector3i(1, 1, 0), Vector3i(1, 1, 1), Vector3i(0, 1, 1),
]
const TETRAHEDRA := [[0, 5, 1, 6], [0, 1, 2, 6], [0, 2, 3, 6], [0, 3, 7, 6], [0, 7, 4, 6], [0, 4, 5, 6]]

var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var collision := PackedVector3Array()
var indices := PackedInt32Array()
var vertex_lookup := {}
var cases := []
var smooth := false

func build(cells: Array, origin: Vector2i, sample: float, cell_size: int) -> Dictionary:
	var started := Time.get_ticks_usec()
	for cell: Dictionary in cells:
		if not cell.columns.is_empty():
			smooth = true
			_prepare_cases()
			break
	for cell: Dictionary in cells:
		if cell.columns.is_empty():
			_flat_cell(cell, origin, sample, cell_size)
		else:
			_volume_cell(cell, origin, sample, cell_size, 1, false)
			_volume_cell(cell, origin, sample, cell_size, 2, true)
	if smooth:
		for i in normals.size():
			normals[i] = normals[i].normalized()
	return {"vertices": vertices, "normals": normals, "indices": indices, "collision": collision, "usec": Time.get_ticks_usec() - started}

func _flat_cell(cell: Dictionary, origin: Vector2i, sample: float, size: int) -> void:
	var p: Vector2 = Vector2(cell.origin - origin) * sample
	var span := size * sample
	var h: PackedFloat32Array = cell.heights
	var a := Vector3(p.x, h[0], p.y)
	var b := Vector3(p.x + span, h[1], p.y)
	var c := Vector3(p.x, h[2], p.y + span)
	var d := Vector3(p.x + span, h[3], p.y + span)
	_emit(a, b, d, Vector3.UP, false)
	_emit(a, d, c, Vector3.UP, false)
	collision.append_array(PackedVector3Array([a, b, d, a, d, c]))

func _volume_cell(cell: Dictionary, origin: Vector2i, sample: float, size: int, step: int, for_collision: bool) -> void:
	var h: PackedFloat32Array = cell.heights
	var low := floori(minf(h[0], minf(h[1], minf(h[2], h[3]))) / sample) - 2
	var high := ceili(maxf(h[0], maxf(h[1], maxf(h[2], h[3]))) / sample) + 2
	var columns: Dictionary = cell.columns
	for column: Dictionary in columns.values():
		for y: int in column:
			low = mini(low, y - 2)
			high = maxi(high, y + 2)
	low = floori(float(low) / step) * step
	high = ceili(float(high) / step) * step
	var width := size / step + 1
	var layers := (high - low) / step + 1
	var plane := width * width
	var values := PackedFloat32Array()
	values.resize(plane * layers)
	var crossing_low := PackedInt32Array()
	var crossing_high := PackedInt32Array()
	crossing_low.resize(plane)
	crossing_high.resize(plane)
	crossing_low.fill(layers)
	crossing_high.fill(-1)
	for z in width:
		for x in width:
			var horizontal := Vector2i(x, z) * step
			var f := Vector2(horizontal) / size
			var ground := h[0] + (h[1] - h[0]) * f.x + (h[3] - h[1]) * f.y if x >= z else h[0] + (h[3] - h[2]) * f.x + (h[2] - h[0]) * f.y
			var column: Dictionary = columns.get(horizontal, {})
			var column_index := z * width + x
			for y in layers:
				var grid_y := low + y * step
				var value := grid_y * sample - ground + float(column.get(grid_y, 0.0))
				values[y * plane + column_index] = value
				if value <= 0.0:
					crossing_high[column_index] = y
				else:
					crossing_low[column_index] = mini(crossing_low[column_index], y)
	var offsets := PackedInt32Array([0, 1, width + 1, width, plane, plane + 1, plane + width + 1, plane + width])
	var cube := PackedFloat32Array()
	cube.resize(8)
	var points := PackedVector3Array()
	points.resize(8)
	var relative: Vector2i = cell.origin - origin
	for z in width - 1:
		for x in width - 1:
			var index := z * width + x
			var start := mini(crossing_low[index], mini(crossing_low[index + 1], mini(crossing_low[index + width], crossing_low[index + width + 1])))
			var finish := maxi(crossing_high[index], maxi(crossing_high[index + 1], maxi(crossing_high[index + width], crossing_high[index + width + 1])))
			for y in range(maxi(0, start - 1), mini(layers - 1, finish + 1)):
				var mask := 0
				for i in 8:
					cube[i] = values[y * plane + index + offsets[i]]
					if cube[i] <= 0.0:
						mask |= 1 << i
				if mask == 0 or mask == 255:
					continue
				var base := Vector3(relative.x + x * step, low + y * step, relative.y + z * step) * sample
				for i in 8:
					points[i] = base + Vector3(CORNERS[i]) * (sample * step)
				for tet: Array in TETRAHEDRA:
					_polygonize(tet, points, cube, mask, for_collision)

func _prepare_cases() -> void:
	for mask in 16:
		var inside := PackedInt32Array()
		var outside := PackedInt32Array()
		for i in 4:
			if (mask & (1 << i)) != 0:
				inside.append(i)
			else:
				outside.append(i)
		cases.append([inside, outside])


func _polygonize(tet: Array, points: PackedVector3Array, values: PackedFloat32Array, mask: int, for_collision: bool) -> void:
	var tetra_mask := 0
	for i in 4:
		tetra_mask |= ((mask >> int(tet[i])) & 1) << i
	if tetra_mask == 0 or tetra_mask == 15:
		return
	var inside: PackedInt32Array = cases[tetra_mask][0]
	var outside: PackedInt32Array = cases[tetra_mask][1]
	var outward := points[tet[outside[0]]] - points[tet[inside[0]]]
	if inside.size() == 2:
		var a := _edge(tet[inside[0]], tet[outside[0]], points, values)
		var b := _edge(tet[inside[0]], tet[outside[1]], points, values)
		var c := _edge(tet[inside[1]], tet[outside[0]], points, values)
		var d := _edge(tet[inside[1]], tet[outside[1]], points, values)
		_emit(a, b, d, outward, for_collision)
		_emit(a, d, c, outward, for_collision)
	else:
		var single: int = tet[inside[0]] if inside.size() == 1 else tet[outside[0]]
		var other := outside if inside.size() == 1 else inside
		_emit(_edge(single, tet[other[0]], points, values), _edge(single, tet[other[1]], points, values),
			_edge(single, tet[other[2]], points, values), outward, for_collision)

func _edge(a: int, b: int, points: PackedVector3Array, values: PackedFloat32Array) -> Vector3:
	return points[a].lerp(points[b], values[a] / (values[a] - values[b]))

func _emit(a: Vector3, b: Vector3, c: Vector3, outward: Vector3, for_collision: bool) -> void:
	var cross := (b - a).cross(c - a)
	if cross.length_squared() < 1e-16:
		return
	if cross.dot(outward) > 0.0:
		var swap := b
		b = c
		c = swap
		cross = -cross
	if for_collision:
		collision.append(a)
		collision.append(b)
		collision.append(c)
	else:
		var normal := -cross.normalized()
		_append_render_vertex(a, normal)
		_append_render_vertex(b, normal)
		_append_render_vertex(c, normal)

func _append_render_vertex(vertex: Vector3, normal: Vector3) -> void:
	if not smooth:
		vertices.append(vertex)
		normals.append(normal)
		return
	var key := Vector3i((vertex * 10000.0).round())
	var index := int(vertex_lookup.get(key, -1))
	if index >= 0 and normals[index].dot(normal) > -0.1:
		normals[index] += normal
	else:
		index = vertices.size()
		vertices.append(vertex)
		normals.append(normal)
		vertex_lookup[key] = index
	indices.append(index)
