extends Node3D
## Volumetric 25 cm cells. Ordinary mesh until first excavation.
const CELL := 0.25
const N := 18
const YMIN := -6.0
const NY := 26
var cells := PackedByteArray()
var active := false
var collision: CollisionShape3D
var last_rebuild_ms := 0.0
const DIRS := [Vector3i(1,0,0),Vector3i(-1,0,0),Vector3i(0,1,0),Vector3i(0,-1,0),Vector3i(0,0,1),Vector3i(0,0,-1)]
const FACES := [
 [Vector3(1,0,0),Vector3(1,1,0),Vector3(1,1,1),Vector3(1,0,1)],
 [Vector3(0,0,1),Vector3(0,1,1),Vector3(0,1,0),Vector3(0,0,0)],
 [Vector3(0,1,1),Vector3(1,1,1),Vector3(1,1,0),Vector3(0,1,0)],
 [Vector3(0,0,0),Vector3(1,0,0),Vector3(1,0,1),Vector3(0,0,1)],
 [Vector3(1,0,1),Vector3(1,1,1),Vector3(0,1,1),Vector3(0,0,1)],
 [Vector3(0,0,0),Vector3(0,1,0),Vector3(1,1,0),Vector3(1,0,0)]]

func ground_y(world_z: float) -> float:
	return (world_z-20.0)*0.06

func reset_ground() -> void:
	active = false
	cells.clear()
	if not is_instance_valid(collision):
		var body := StaticBody3D.new()
		body.name = "TerrainBody"
		add_child(body)
		body.set_meta("chunk",self)
		collision = CollisionShape3D.new()
		body.add_child(collision)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners := [Vector3(-2.25,0,-2.25),Vector3(2.25,0,-2.25),Vector3(2.25,0,2.25),Vector3(-2.25,0,2.25)]
	for i in [0,1,2,0,2,3]:
		var p: Vector3 = corners[i]
		p.y = ground_y(global_position.z+p.z)-global_position.y
		st.add_vertex(p)
	st.generate_normals()
	_install(st.commit())

func _index(x: int,y: int,z: int) -> int:
	return x+N*(z+N*y)

func _center(x: int,y: int,z: int) -> Vector3:
	return Vector3(-2.25+(x+0.5)*CELL,YMIN+(y+0.5)*CELL,-2.25+(z+0.5)*CELL)+Vector3(global_position.x,0,global_position.z)

func activate() -> void:
	if active:
		return
	cells.resize(N*N*NY)
	for y in NY:
		for z in N:
			for x in N:
				var p := _center(x,y,z)
				cells[_index(x,y,z)] = int(p.y < ground_y(p.z))
	active = true

func excavate(center: Vector3, radius: float) -> bool:
	activate()
	var changed := false
	for y in NY:
		for z in N:
			for x in N:
				var p := _center(x,y,z)
				if p.distance_squared_to(center) < radius*radius and cells[_index(x,y,z)] == 1:
					cells[_index(x,y,z)] = 0
					changed = true
	return changed

func solid(x: int,y: int,z: int) -> bool:
	if y < 0:
		return true
	if y >= NY:
		return false
	if x >= 0 and x < N and z >= 0 and z < N:
		return cells[_index(x,y,z)] == 1 if active else _center(x,y,z).y < ground_y(_center(x,y,z).z)
	var p := _center(x,y,z)
	for other in get_parent().get_children():
		if other == self or not other.has_method("solid"):
			continue
		var local: Vector3 = p-other.global_position
		if absf(local.x) < 2.25 and absf(local.z) < 2.25:
			return other.solid(int(floor((local.x+2.25)/CELL)),y,int(floor((local.z+2.25)/CELL)))
	return p.y < ground_y(p.z)

func rebuild() -> void:
	var start := Time.get_ticks_usec()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for y in NY:
		for z in N:
			for x in N:
				if not solid(x,y,z):
					continue
				var origin := Vector3(-2.25+x*CELL,YMIN+y*CELL-global_position.y,-2.25+z*CELL)
				for face in 6:
					var d: Vector3i = DIRS[face]
					if solid(x+d.x,y+d.y,z+d.z):
						continue
					for i in [0,2,1,0,3,2]:
						st.set_normal(Vector3(d))
						st.add_vertex(origin+FACES[face][i]*CELL)
	_install(st.commit())
	last_rebuild_ms = (Time.get_ticks_usec()-start)/1000.0

func _install(mesh: ArrayMesh) -> void:
	$Surface.mesh = mesh
	collision.shape = mesh.create_trimesh_shape()
