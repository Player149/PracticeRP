extends SceneTree
func _initialize() -> void:
	call_deferred("run")
	create_timer(16.0).timeout.connect(func(): quit(1))
func run() -> void:
	var game=load("res://main.tscn").instantiate()
	game.save_path=""
	root.add_child(game)
	game.set_process(false)
	game.player.position=Vector3(-4,0.5,22)
	for i in 60:
		await physics_frame
	var body:=StaticBody3D.new()
	game.add_child(body)
	body.position=Vector3(-3.3,0.4,22)
	var shape:=CollisionShape3D.new()
	var box:=BoxShape3D.new()
	box.size=Vector3(0.5,0.2,1)
	shape.shape=box
	body.add_child(shape)
	await physics_frame
	await physics_frame
	assert(game.player.is_on_floor())
	assert(game.player._try_step(Vector3(0.6,0,0)))
	assert(game.player.position.y>0.45)
	game.player.position=Vector3(-4,0.5,22)
	box.size.y=1.0
	body.position.y=0.8
	for i in 60:
		await physics_frame
	assert(not game.player._try_step(Vector3(0.6,0,0)))
	# Use the same physical InputEventKey device as the default keyboard.
	for entry in [["move_left", KEY_A], ["move_right", KEY_D], ["move_forward", KEY_W], ["move_back", KEY_S], ["jump", KEY_SPACE]]:
		var key := InputEventKey.new()
		key.device = 0
		key.physical_keycode = entry[1]
		key.pressed = true
		assert(InputMap.event_is_action(key, entry[0]))
	assert(game.player.is_on_floor())
	var jump := InputEventKey.new()
	jump.physical_keycode = KEY_SPACE
	jump.pressed = true
	game.player._unhandled_input(jump)
	assert(game.player.velocity.y == game.player.jump_velocity)
	print("PASS: 20cm step, 1m wall rejection, physical movement and jump mappings")
	game.queue_free()
	await process_frame
	quit()
