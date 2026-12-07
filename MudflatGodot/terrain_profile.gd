@tool
extends Marker3D
## Move/rotate this marker in world.tscn to author the initial terrain plane.
var previous := Transform3D()
var initialized := false
func _process(_delta: float) -> void:
	if not Engine.is_editor_hint():
		return
	if initialized and global_transform.is_equal_approx(previous):
		return
	initialized=true
	previous=global_transform
	var field := get_parent().get_node_or_null("Field")
	if field==null:
		return
	var n := global_basis.y.normalized()
	if n.y<0.15:
		return
	for chunk in field.get_children():
		var surface := chunk.get_node_or_null("Surface")
		if surface==null:
			continue
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var corners := [Vector3(-2.25,0,-2.25),Vector3(2.25,0,-2.25),Vector3(2.25,0,2.25),Vector3(-2.25,0,2.25)]
		for i in [0,1,2,0,2,3]:
			var p: Vector3=chunk.to_global(corners[i])
			p.y=global_position.y-(n.x*(p.x-global_position.x)+n.z*(p.z-global_position.z))/n.y
			st.set_normal(n)
			st.add_vertex(chunk.to_local(p))
		surface.mesh=st.commit()
