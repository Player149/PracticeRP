extends SceneTree
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	var game=load("res://main.tscn").instantiate()
	game.save_path="user://controller_test.json"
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
	# Editing the scene marker changes the terrain plane.
	var profile=game.get_node("World/TerrainProfile")
	profile.position.y+=0.7
	var chunk=game.field.get_node("Chunk_4_4")
	var h: float=chunk.ground_y(0)
	profile.position.y-=0.7
	assert(absf(h-chunk.ground_y(0)-0.7)<0.001)
	print("PASS: 20cm step, 1m wall rejection, editable profile")
	game.queue_free()
	await process_frame
	quit()
