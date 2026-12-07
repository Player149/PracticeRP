extends RefCounted
## Worker-only scalar field mesher: plane minus spherical volumes.
## No nodes, physics-server calls, or rendering-server calls on the worker.
const TETS := [[0,5,1,6],[0,1,2,6],[0,2,3,6],[0,3,7,6],[0,7,4,6],[0,4,5,6]]
const CUBE := [Vector3(0,0,0),Vector3(1,0,0),Vector3(1,0,1),Vector3(0,0,1),Vector3(0,1,0),Vector3(1,1,0),Vector3(1,1,1),Vector3(0,1,1)]
var holes: Array
var plane_origin: Vector3
var plane_normal: Vector3
var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var chunk_origin: Vector3

func density(p: Vector3) -> float:
	var d := plane_normal.dot(p-plane_origin)
	for hole in holes:
		d = maxf(d,hole.w-p.distance_to(Vector3(hole.x,hole.y,hole.z)))
	return d

func normal_at(p: Vector3) -> Vector3:
	var e := 0.008
	return Vector3(density(p+Vector3(e,0,0))-density(p-Vector3(e,0,0)),density(p+Vector3(0,e,0))-density(p-Vector3(0,e,0)),density(p+Vector3(0,0,e))-density(p-Vector3(0,0,e))).normalized()

func edge(a: Vector3,b: Vector3,da: float,db: float) -> Vector3:
	return a.lerp(b,clampf(da/(da-db),0,1))

func triangle(a: Vector3,b: Vector3,c: Vector3) -> void:
	if (b-a).cross(c-a).length_squared() < 0.0000000001:
		return
	var n := normal_at((a+b+c)/3.0)
	# Godot uses clockwise front faces.
	if (b-a).cross(c-a).dot(n) > 0:
		var tmp := b
		b = c
		c = tmp
	for p in [a,b,c]:
		vertices.append(p-chunk_origin)
		normals.append(normal_at(p))

func tetra(points: Array[Vector3],values: Array[float],indices: Array) -> void:
	var inside: Array[int] = []
	var outside: Array[int] = []
	for index in indices:
		if values[index] < 0:
			inside.append(index)
		else:
			outside.append(index)
	if inside.is_empty() or outside.is_empty():
		return
	if inside.size() == 1 or outside.size() == 1:
		var single: int = inside[0] if inside.size()==1 else outside[0]
		var others: Array[int] = outside if inside.size()==1 else inside
		var p: Array[Vector3] = []
		for index in others:
			p.append(edge(points[single],points[index],values[single],values[index]))
		triangle(p[0],p[1],p[2])
	else:
		var a := edge(points[inside[0]],points[outside[0]],values[inside[0]],values[outside[0]])
		var b := edge(points[inside[0]],points[outside[1]],values[inside[0]],values[outside[1]])
		var c := edge(points[inside[1]],points[outside[0]],values[inside[1]],values[outside[0]])
		var d := edge(points[inside[1]],points[outside[1]],values[inside[1]],values[outside[1]])
		triangle(a,b,c)
		triangle(b,d,c)

func build(origin: Vector3, point: Vector3, normal: Vector3, cuts: Array, cell: float) -> Dictionary:
	var start := Time.get_ticks_usec()
	chunk_origin=origin
	plane_origin=point
	plane_normal=normal
	holes=cuts
	var low := 999.0
	var high := -999.0
	for x in [-2.25,2.25]:
		for z in [-2.25,2.25]:
			var y: float = point.y-(normal.x*(origin.x+x-point.x)+normal.z*(origin.z+z-point.z))/normal.y
			low=minf(low,y)
			high=maxf(high,y)
	for hole in holes:
		low=minf(low,hole.y-hole.w)
	# Common global lattice prevents cracks between chunks.
	var first_y := int(floor((low-cell)/cell))
	var last_y := int(ceil((high+cell)/cell))
	var count := int(round(4.5/cell))
	for y in range(first_y,last_y):
		for z in count:
			for x in count:
				var base := Vector3(origin.x-2.25+x*cell,y*cell,origin.z-2.25+z*cell)
				var points: Array[Vector3]=[]
				var values: Array[float]=[]
				var any_in := false
				var any_out := false
				for corner in CUBE:
					var p: Vector3 = base+corner*cell
					var d := density(p)
					points.append(p)
					values.append(d)
					any_in = any_in or d<0
					any_out = any_out or d>=0
				if any_in and any_out:
					for tet in TETS:
						tetra(points,values,tet)
	return {"vertices":vertices,"normals":normals,"worker_ms":(Time.get_ticks_usec()-start)/1000.0}
