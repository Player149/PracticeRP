extends SceneTree

const Game = preload("res://game.gd")
const Terrain = preload("res://terrain/mud_terrain.gd")

func _initialize() -> void:
	call_deferred("run")
	create_timer(22.0).timeout.connect(func(): quit(1))

func run() -> void:
	var game = load("res://main.tscn").instantiate()
	game.save_path = ""
	root.add_child(game)
	game.set_process(false)
	game.player.set_physics_process(false)
	var terrain: Terrain = game.terrain
	var spawn := Vector3(4.7, 0.0, 12.2)
	game.player.position = Vector3(4.8, terrain.height_at(spawn.x, spawn.z), 13.2)
	await _frames(48)
	var query := PhysicsRayQueryParameters3D.create(Vector3(4.8, 2, 12.2), Vector3(4.8, -3, 12.2))
	query.exclude = [game.player.get_rid()]
	var physics = game.get_world_3d().direct_space_state
	var before = physics.intersect_ray(query)
	assert(not before.is_empty())
	var initial_height: float = before.position.y
	var seam_point: Vector3 = before.position
	terrain.flow_threshold = 1.0
	terrain.seep_threshold = 0.0
	game.water.position.y = -3.0
	assert(terrain.excavate(seam_point, Vector3.BACK))
	terrain.seep_threshold = 1.0
	await _frames(4)
	assert(not game.water.levels.is_empty())
	assert(terrain.puddles.pools.size() == 1)
	var pool: Dictionary = terrain.puddles.pools.values()[0]
	assert(pool.node.mesh != null and pool.node.visible)
	var pool_level: float = pool.level
	game.water.position.y = pool_level - 0.1
	await _frames(2)
	assert(is_equal_approx(pool.level, pool_level) and pool.node.visible)
	game.water.position.y = -1.2

	assert(not terrain.edits.has(Vector2i(104, 244)))
	await _wait_for_mesh(terrain)
	await _frames(2)
	var after = physics.intersect_ray(query)
	assert(not after.is_empty() and after.position.y < initial_height - 0.025)
	assert(absf(after.position.y - terrain.height_at(4.8, 12.2)) < 0.033)
	# A directed cut under the surface can leave a roof above an empty voxel.
	var cavity := Vector3(4.8, initial_height - 0.42, 12.2)
	assert(terrain.excavate(cavity, Vector3.BACK, Vector3.RIGHT, 1.5))
	assert(terrain.density_at(cavity) > 0.0)
	assert(terrain.density_at(cavity + Vector3.UP * 0.21) < 0.0)
	await _wait_for_mesh(terrain)
	await _frames(2)
	var roof_query := PhysicsRayQueryParameters3D.create(cavity, cavity + Vector3.UP * 0.26)
	var roof = physics.intersect_ray(roof_query)
	assert(not roof.is_empty() and roof.normal.y < 0.0)
	var held_height := terrain.height_at(4.8, 12.2)
	assert(terrain.settling.is_empty())
	await _frames(26)
	assert(is_equal_approx(held_height, terrain.height_at(4.8, 12.2)))

	# Force wet soil for this fixture, and cut progressively deeper at the seam.
	terrain.flow_threshold = 0.0
	# Cut an enclosed pocket in wet soil and observe the ceiling falling into air.
	var wet_origin := Vector3(5.4, snappedf(initial_height - 0.43, terrain.SAMPLE), 12.2)
	assert(terrain.excavate(wet_origin, Vector3.BACK, Vector3.RIGHT, 1.6))
	var void_density := {}
	var center_sample := Vector3i((wet_origin / terrain.SAMPLE).round())
	for y in range(-4, 5):
		var sample := center_sample + Vector3i(0, y, 0)
		var density := terrain._voxel_density(sample)
		if density > 0.005:
			void_density[sample] = density
	assert(not void_density.is_empty())
	await _frames(24)
	var fallen := false
	for sample: Vector3i in void_density:
		if terrain._voxel_density(sample) < float(void_density[sample]) - 0.01:
			fallen = true
	assert(fallen, "Wet material did not enter the space below the roof")
	await _frames(42)

	for i in 3:
		var next_point := Vector3(4.8, terrain.height_at(4.8, 12.25), 12.25)
		assert(terrain.excavate(next_point, Vector3.FORWARD))
	var cut_heights := {}
	for key: Vector2i in terrain.edits:
		cut_heights[key] = terrain.height_at(key.x * terrain.SAMPLE, key.y * terrain.SAMPLE)
	assert(terrain.settling.size() > 0)
	var max_patch_usec := 0
	var max_meshing_usec := 0
	for i in 36:
		await physics_frame
		max_patch_usec = maxi(max_patch_usec, terrain.last_patch_usec)
		max_meshing_usec = maxi(max_meshing_usec, terrain.last_meshing_usec)
	var fill := 0.0
	for key: Vector2i in cut_heights:
		fill = maxf(fill, terrain.height_at(key.x * terrain.SAMPLE, key.y * terrain.SAMPLE) - cut_heights[key])
	assert(fill > 0.002)
	await _wait_for_mesh(terrain)
	terrain.flow_threshold = 1.0

	var edited_height := terrain.height_at(4.8, 12.2)
	assert(terrain.chunks.has(Vector2i(1, 2)))
	game.player.position = Vector3(-20, 0, -20)
	await _frames(38)
	assert(not terrain.chunks.has(Vector2i(1, 2)))
	game.player.position = Vector3(6.0, 0.4, 13.2)
	await _frames(40)
	assert(terrain.chunks.has(Vector2i(1, 2)))
	assert(is_equal_approx(edited_height, terrain.height_at(4.8, 12.2)))
	assert(absf(physics.intersect_ray(query).position.y - edited_height) < 0.033)

	# Use real ray targeting and animation events against a deterministic catch fixture.
	var point := Vector3(6.2, terrain.height_at(6.2, 11.6), 11.6)
	var key := terrain.chunk_at(point)
	var spot: Dictionary = game.catches.spots[key]
	spot.kind = 0
	game.camera.look_at(point)
	await _frames(3)
	assert(not game.aimed_ground.is_empty())
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	game._unhandled_input(click)
	assert(game.equipment.busy and not spot.started)
	await _frames(52)
	assert(spot.started and not spot.exposed)
	for i in 5:
		if spot.exposed:
			break
		game.camera.look_at(spot.point)
		await _frames(2)
		game._unhandled_input(click)
		await _frames(52)
	assert(spot.exposed)
	game.camera.look_at(spot.point + Vector3.UP * 0.06)
	await _frames(3)
	var pickup := InputEventKey.new()
	pickup.keycode = KEY_E
	pickup.pressed = true
	game._unhandled_input(pickup)
	assert(game.bag.is_empty() and game.equipment.busy)
	await _frames(85)
	assert(game.bag == [0] and spot.taken)
	game._unhandled_input(pickup)
	assert(game.bag == [0])
	game._shop_action(Game.ShopAction.SELL)
	assert(game.money == 30 and game.bag.is_empty())
	game.money = 500
	game._shop_action(Game.ShopAction.UPGRADE_HOE)
	game._shop_action(Game.ShopAction.UPGRADE_BAG)
	assert(game.money == 230 and game.level == 1 and game.capacity == 15)
	var same_seed: float = terrain.profile.height_at(6.2, 11.6)
	assert(is_equal_approx(same_seed, Terrain.Profile.new(terrain.world_seed).height_at(6.2, 11.6)))
	game._shop_action(Game.ShopAction.NEXT_DAY)
	assert(game.day == 2 and terrain.edits.is_empty())
	assert(not is_equal_approx(same_seed, terrain.profile.height_at(6.2, 11.6)))
	game.remaining = 0.0
	game._process(0.01)
	assert(game.paused and game.menu.visible)
	print("PASS: narrow cut, seam collision, undercut roof, dry stability, vertical wet mud fall, isolated seepage pool, streaming reload, aimed catch, shop, seeded day, high tide")
	print("Peak voxel build: %.2f ms, peak main-thread install: %.2f ms" % [max_meshing_usec / 1000.0, max_patch_usec / 1000.0])
	game.queue_free()
	await process_frame
	quit()

func _wait_for_mesh(terrain: Terrain) -> void:
	for i in 90:
		if terrain.dirty.is_empty() and terrain.mesh_jobs.is_empty():
			return
		await physics_frame
	assert(false, "Voxel mesh queue did not drain")


func _frames(count: int) -> void:
	for i in count:
		await physics_frame
