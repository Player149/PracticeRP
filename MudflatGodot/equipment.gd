extends Node3D

signal impact
signal grasp
signal deposited
signal completed
var busy := false
var mode := ""
var hit_sent := false
var grasp_sent := false
var deposit_sent := false
var walking_time := 0.0
var game: Node
@onready var animation: AnimationPlayer = $AnimationPlayer

func _ready() -> void:
	game = get_parent().get_parent().get_parent()
	animation.animation_finished.connect(_finished)

func play_action(action: String, speed := 1.0) -> void:
	if busy:
		return
	busy = true
	mode = action
	hit_sent = false
	grasp_sent = false
	deposit_sent = false
	animation.play(action,-1,speed)

func _process(delta: float) -> void:
	if not is_instance_valid(game) or not "paused" in game:
		return
	animation.speed_scale = 0.0 if game.paused else 1.0
	if game.paused:
		return
	if busy:
		var t := animation.current_animation_position
		if mode == "hoe" and t >= 0.34 and not hit_sent:
			hit_sent = true
			impact.emit()
		if mode == "pickup" and t >= 0.35 and not grasp_sent:
			grasp_sent = true
			grasp.emit()
		if mode == "pickup" and t >= 0.9 and not deposit_sent:
			deposit_sent = true
			deposited.emit()
	else:
		walking_time += delta * 7.0
		var moving: bool = game.player.velocity.length() > 0.5
		position.y = lerpf(position.y,sin(walking_time)*0.012 if moving else 0.0,delta*8)
		var inspect := Input.is_physical_key_pressed(KEY_R)
		$LeftHand.position = $LeftHand.position.lerp(Vector3(-0.18,-0.16,-0.58) if inspect else Vector3(-0.38,-0.36,-0.65),delta*7)

func _finished(_name: StringName) -> void:
	# Dispatch events even when a long frame skips their threshold.
	if mode == "hoe" and not hit_sent:
		impact.emit()
	if mode == "pickup":
		if not grasp_sent:
			grasp.emit()
		if not deposit_sent:
			deposited.emit()
	busy = false
	completed.emit()

func clear_catch() -> void:
	for child in $RightHand/HeldCatch.get_children():
		child.queue_free()

func refresh_contents(kinds: Array[int]) -> void:
	for child in $LeftHand/Bucket/Contents.get_children():
		child.free()
	for i in range(mini(kinds.size(),20)):
		var catch_mesh := SphereMesh.new()
		catch_mesh.radius = 0.032
		catch_mesh.height = 0.04
		var item := MeshInstance3D.new()
		item.mesh = catch_mesh
		var mat := StandardMaterial3D.new()
		mat.albedo_color = game.COLORS[kinds[i]]
		item.material_override = mat
		$LeftHand/Bucket/Contents.add_child(item)
		var angle := float(i)*2.4
		item.position = Vector3(cos(angle)*0.115,float(i/8)*0.035,sin(angle)*0.115)
