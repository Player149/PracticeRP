extends CharacterBody3D

@export var walk_speed := 4.5
@export var water_speed := 2.8
@export var jump_velocity := 6.0
@export var gravity := 20.0
@export var mouse_sensitivity := 0.002
@export var crouch_eye_height := 0.9
@export_range(0.0,0.5,0.01) var step_height := 0.3
@export_range(0.0,0.5,0.01) var ground_snap := 0.35
@export_range(10.0,60.0,1.0) var walkable_slope_degrees := 46.0
@onready var camera: Camera3D = $Camera3D

func _ready() -> void:
	floor_snap_length=ground_snap
	floor_max_angle=deg_to_rad(walkable_slope_degrees)
	floor_constant_speed=true

func _try_step(motion: Vector3) -> bool:
	if step_height<=0 or not is_on_floor() or velocity.y>0 or motion.length()<0.001:
		return false
	if not test_move(global_transform,motion):
		return false
	var up := Vector3.UP*step_height
	if test_move(global_transform,up):
		return false
	var raised := global_transform
	raised.origin+=up
	if test_move(raised,motion):
		return false
	raised.origin+=motion
	var landing := KinematicCollision3D.new()
	if not test_move(raised,-Vector3.UP*(step_height+ground_snap),landing):
		return false
	if landing.get_normal().dot(Vector3.UP)<cos(floor_max_angle):
		return false
	var destination := raised.origin+landing.get_travel()
	var rise := destination.y-global_position.y
	if rise<=0.01 or rise>step_height+0.01:
		return false
	global_position=destination
	apply_floor_snap()
	return true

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
	var sea = get_parent().water
	var depth: float = sea.position.y - position.y if sea.connected_at(global_position) else 0.0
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
	var stepped := _try_step(Vector3(velocity.x,0,velocity.z)*delta)
	if not stepped:
		move_and_slide()
	position.x = clampf(position.x,-23.7,23.7)
	position.z = clampf(position.z,-23.7,24)
	if position.y < -5.6:
		position = Vector3(0,0.5,21)
		velocity = Vector3.ZERO
