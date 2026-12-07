extends SceneTree
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	var game = load("res://main.tscn").instantiate()
	game.save_path = "user://mudflat_smoke_test.json"
	root.add_child(game)
	game.set_process(false)
	game.player.set_physics_process(false)
	game.bag.clear()
	game.money = 0
	game.level = 0
	await physics_frame
	await physics_frame
	assert(game.spots.size() == 81)
	for chunk in game.field.get_children():
		assert(not chunk.active and chunk.cells.is_empty())
	var chunk = game.field.get_node("Chunk_4_4")
	var surface: float = chunk.ground_y(0)
	var query := PhysicsRayQueryParameters3D.create(Vector3(0,2,0),Vector3(0,-5,0))
	var before = game.get_world_3d().direct_space_state.intersect_ray(query)
	assert(not before.is_empty())
	assert(absf(before.position.y-surface)<0.04)
	game.action_target = chunk.get_meta("spot_index")
	game.action_point = before.position
	game.action_normal = Vector3.UP
	game._apply_dig()
	while game.terrain_busy():
		await process_frame
	assert(chunk.active)
	var kind: int = game.spots[game.action_target].kind
	assert(kind >= -1)
	await physics_frame
	await physics_frame
	var after = game.get_world_3d().direct_space_state.intersect_ray(query)
	assert(not after.is_empty() and after.position.y < before.position.y-0.15)
	game.action_point = after.position
	game._apply_dig()
	while game.terrain_busy():
		await process_frame
	assert(game.spots[game.action_target].kind == kind)
	# Excavation across a chunk seam must activate both sides.
	game.action_point = Vector3(2.24,surface,0)
	game._apply_dig()
	while game.terrain_busy():
		await process_frame
	assert(game.field.get_node("Chunk_5_4").active)
	print("Voxel rebuild ms: ",chunk.last_rebuild_ms)
	# Force an exposed fixture to test the inventory/animation pipeline independently.
	var spot: Dictionary = game.spots[game.action_target]
	spot.kind = 0
	spot.taken = false
	if not is_instance_valid(spot.creature):
		spot.creature = Node3D.new()
		spot.node.add_child(spot.creature)
	spot.node.global_position = Vector3(0,1,20)
	game.player.position = Vector3(0,0.5,21)
	game.target = game.action_target
	game._collect()
	assert(game.bag.is_empty() and game.equipment.busy)
	while game.equipment.busy:
		await process_frame
	assert(game.bag.size()==1)
	game._collect()
	assert(game.bag.size()==1)
	game._shop_action("채집물 전부 판매")
	assert(game.money==30)
	game.money=1000
	game._shop_action("호미 강화")
	assert(game.level==1 and game.money==880)
	game._shop_action("다음 날 (채집통 유지)")
	for c in game.field.get_children():
		if c.has_method("excavate"):
			assert(not c.active)
	game.player.set_physics_process(true)
	game.paused=false
	for i in 60:
		await physics_frame
	assert(game.player.is_on_floor())
	var jump := InputEventAction.new()
	jump.action="jump"
	jump.pressed=true
	game.player._unhandled_input(jump)
	assert(game.player.velocity.y==game.player.jump_velocity)
	print("PASS: lazy volume, real collision hole, seam excavation, cached roll, pickup, sale, upgrade, reset, jump")
	game.queue_free()
	await process_frame
	quit()
