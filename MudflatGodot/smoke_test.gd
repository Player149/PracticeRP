extends SceneTree

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var game = load("res://main.tscn").instantiate()
	game.save_path = "user://mudflat_smoke_test.json"
	root.add_child(game)
	game.set_process(false)
	game.set_physics_process(false)
	game.bag.clear()
	game.money = 0
	game.level = 0
	assert(game.spots.size() == 81)
	game.target = 0
	for hit in range(3):
		game.cooldown = 0
		game._dig()
		assert(game.spots[0].hits == hit)
		while game.equipment.busy:
			await process_frame
	assert(game.spots[0].hits == 3)
	game._collect()
	assert(game.bag.is_empty())
	game._collect()
	game.paused = true
	for i in range(8):
		await process_frame
	assert(game.bag.is_empty())
	game.paused = false
	while game.equipment.busy:
		await process_frame
	assert(game.bag.size() == 1)
	assert(game.equipment.get_node("LeftHand/Bucket/Contents").get_child_count() == 1)
	game._collect()
	# Targeting normally excludes taken spots; collection must also guard repeat calls.
	assert(game.bag.size() == 1)
	game._shop_action("채집물 전부 판매")
	assert(game.money > 0 and game.bag.is_empty())
	assert(game.equipment.get_node("LeftHand/Bucket/Contents").get_child_count() == 0)
	game.money = 1000
	game._shop_action("호미 강화")
	assert(game.level == 1 and game.money == 880)
	game._shop_action("채집통 +5칸")
	assert(game.capacity >= 15)
	game.bag.append(0)
	var before: int = game.day
	game._shop_action("다음 날 (채집통 유지)")
	assert(game.day == before + 1 and game.bag.size() == 1)
	assert(game.remaining == game.DAY_SECONDS)
	game.paused = false
	game.player.position = Vector3(0,0.4,21)
	for i in range(60):
		await physics_frame
	assert(game.player.is_on_floor())
	var event := InputEventAction.new()
	event.action = "jump"
	event.pressed = true
	game.player._unhandled_input(event)
	assert(game.player.velocity.y == game.player.jump_velocity)
	for i in range(8):
		await physics_frame
	assert(not game.player.is_on_floor())
	game.player._unhandled_input(event)
	assert(game.player.velocity.y < game.player.jump_velocity)
	for i in range(90):
		await physics_frame
	assert(game.player.is_on_floor())
	print("PASS: 81 square zones, digging, sale, upgrades, next day, jump, no air jump, landing")
	game.queue_free()
	await process_frame
	quit()
