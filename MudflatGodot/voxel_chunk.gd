extends Node3D
## Editable scene plane + local volumetric SDF cuts, meshed off the main thread.
@export_range(0.15,0.45,0.05) var requested_cell_size := 0.25
var cells := PackedByteArray() # Compatibility: no dense whole-map allocation.
var active := false
var collision: CollisionShape3D
var holes: Array = []
var worker: Thread
var builder: RefCounted
var revision := 0
var building_revision := -1
var last_rebuild_ms := 0.0
var last_worker_ms := 0.0
var needs_rebuild := false
var rebuilding := false
var plane_point := Vector3.ZERO
var plane_normal := Vector3.UP
static var last_install_frame := -1

func ground_y(world_z: float,world_x: float=0.0) -> float:
	var profile: Node3D = get_parent().get_parent().get_node("TerrainProfile")
	var n := profile.global_basis.y.normalized()
	return profile.global_position.y-(n.x*(world_x-profile.global_position.x)+n.z*(world_z-profile.global_position.z))/maxf(n.y,0.15)

func reset_ground() -> void:
	revision += 1
	holes.clear()
	active=false
	needs_rebuild=false
	var profile: Node3D = get_parent().get_parent().get_node("TerrainProfile")
	plane_point=profile.global_position
	plane_normal=profile.global_basis.y.normalized()
	if plane_normal.y<0.15:
		plane_normal=Vector3.UP
	if not is_instance_valid(collision):
		var body := StaticBody3D.new()
		body.name="TerrainBody"
		body.set_meta("chunk",self)
		add_child(body)
		collision=CollisionShape3D.new()
		body.add_child(collision)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners := [Vector3(-2.25,0,-2.25),Vector3(2.25,0,-2.25),Vector3(2.25,0,2.25),Vector3(-2.25,0,2.25)]
	for i in [0,1,2,0,2,3]:
		var p: Vector3=corners[i]
		p.y=ground_y(global_position.z+p.z,global_position.x+p.x)-global_position.y
		st.set_normal(plane_normal)
		st.add_vertex(p)
	var mesh := st.commit()
	$Surface.mesh=mesh
	collision.shape=mesh.create_trimesh_shape()

func excavate(center: Vector3,radius: float) -> bool:
	# Ignore exact repeat cuts; do not regenerate unchanged geometry.
	for hole in holes:
		if Vector3(hole.x,hole.y,hole.z).distance_to(center)<0.03 and hole.w>=radius:
			return false
	if center.y-radius>ground_y(center.z,center.x):
		return false
	holes.append(Vector4(center.x,center.y,center.z,radius))
	active=true
	revision+=1
	return true

func rebuild() -> void:
	needs_rebuild=true
	rebuilding=true

func _process(_delta: float) -> void:
	if worker != null and not worker.is_alive():
		if last_install_frame == Engine.get_process_frames():
			return
		var result = worker.wait_to_finish()
		worker=null
		builder=null
		if not result is Dictionary:
			rebuilding=false
			return
		if building_revision==revision:
			var start := Time.get_ticks_usec()
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX]=result.vertices
			arrays[Mesh.ARRAY_NORMAL]=result.normals
			var mesh := ArrayMesh.new()
			if not result.vertices.is_empty():
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
				var shape := ConcavePolygonShape3D.new()
				shape.set_faces(result.vertices)
				collision.shape=shape
			else:
				collision.shape=null
			$Surface.mesh=mesh
			last_rebuild_ms=(Time.get_ticks_usec()-start)/1000.0
			last_worker_ms=result.worker_ms
			last_install_frame=Engine.get_process_frames()
		rebuilding=needs_rebuild
	if worker==null and needs_rebuild:
		needs_rebuild=false
		building_revision=revision
		builder=preload("res://smooth_volume.gd").new()
		var cell: float = 4.5/round(4.5/requested_cell_size)
		worker=Thread.new()
		var err := worker.start(builder.build.bind(global_position,plane_point,plane_normal,holes.duplicate(),cell))
		if err != OK:
			push_error("Terrain worker could not start")
			worker=null
			rebuilding=false

func _exit_tree() -> void:
	if worker != null:
		worker.wait_to_finish()
