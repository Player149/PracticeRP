extends SceneTree

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.set_physics_process(false)
	game.bag.clear()
	game.money = 0
	game.level = 0
	assert(game.spots.size() == 61)
	game.target = 0
	for hit in range(3):
		game.cooldown = 0
		game._dig()
	assert(game.spots[0].hits == 3)
	game._collect()
	assert(game.bag.size() == 1)
	game._collect()
	# Targeting normally excludes taken spots; collection must also guard repeat calls.
	assert(game.bag.size() == 1)
	game._shop_action("채집물 전부 판매")
	assert(game.money > 0 and game.bag.is_empty())
	game.money = 1000
	game._shop_action("삽 강화")
	assert(game.level == 1 and game.money == 880)
	game._shop_action("가방 +5칸")
	assert(game.capacity >= 15)
	game.bag.append(0)
	var before: int = game.day
	game._shop_action("다음 날 (가방 유지)")
	assert(game.day == before + 1 and game.bag.size() == 1)
	assert(game.remaining == game.DAY_SECONDS)
	print("PASS: 61 zones, digging, pickup, duplicate guard, sale, upgrades, next day")
	game.queue_free()
	await process_frame
	quit()
