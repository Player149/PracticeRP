extends CharacterBody3D

@export var walk_speed := 4.5
@export var water_speed := 2.8
@export var jump_velocity := 6.0
@export var gravity := 20.0
@export var mouse_sensitivity := 0.002
@export var crouch_eye_height := 0.9
@onready var camera: Camera3D = $Camera3D

func _unhandled_input(event: InputEvent) -> void:
	if get_parent().paused:
		return
	if get_parent().equipment.busy:
		return
	if event is InputEventMouseMotion:
		rotation.y -= event.relative.x * mouse_sensitivity
		camera.rotation.x = clampf(camera.rotation.x-event.relative.y*mouse_sensitivity,-1.45,1.3)
	if event.is_action_pressed("jump") and is_on_floor():
		velocity.y = jump_velocity

func _physics_process(delta: float) -> void:
	if get_parent().paused:
		return
	var axis := Input.get_vector("move_left","move_right","move_forward","move_back")
	if get_parent().equipment.busy:
		axis = Vector2.ZERO
	var crouching := Input.is_physical_key_pressed(KEY_CTRL)
	camera.position.y = lerpf(camera.position.y,crouch_eye_height if crouching else 1.55,1.0-exp(-12*delta))
	var direction := basis * Vector3(axis.x,0,axis.y)
	var depth: float = get_parent().water.position.y-position.y
	var speed := walk_speed if depth < 0.1 else water_speed
	if depth > 0.9:
		# Retreat toward higher ground remains possible; no invisible water wall.
		direction.z = maxf(direction.z,0.6)
		direction.x *= 0.3
	if crouching:
		speed *= 0.45
	velocity.x = direction.x * speed
	velocity.z = direction.z * speed
	if not is_on_floor():
		velocity.y -= gravity * delta
	move_and_slide()
	position.x = clampf(position.x,-19.8,19.8)
	position.z = clampf(position.z,-19.8,24)
	if position.y < -5.6:
		position = Vector3(0,0.5,21)
		velocity = Vector3.ZERO
