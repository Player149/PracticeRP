extends Node3D

const DAY_SECONDS := 180.0
@export var save_path := "user://mudflat_save.json"
const SPECIES := ["바지락", "칠게", "낙지", "황금 조개"]
const VALUES := [30, 50, 95, 400]
const COLORS := [Color("dcc8a6"), Color("c76d49"), Color("945d7f"), Color("ffd365")]
var day := 1
var money := 0
var level := 0
var capacity := 10
var bag: Array[int] = []
var discovered: Array[int] = []
var remaining := DAY_SECONDS
var elapsed := 0.0
var cooldown := 0.0
var player: CharacterBody3D
var camera: Camera3D
var equipment: Node3D
var action_target := -1
var dig_point := Vector3.ZERO
var dig_normal := Vector3.UP
var aimed_ground := {}
var action_point := Vector3.ZERO
var action_normal := Vector3.UP
var water: MeshInstance3D
var field: Node3D
var spots: Array[Dictionary] = []
var target := -1
var hud: Label
var hint: Label
var notice: Label
var progress: ProgressBar
var menu: PanelContainer
var shop_text: Label
var notice_time := 0.0
var paused := false
var rng := RandomNumberGenerator.new()

func _ready() -> void:
	_load_save()
	$World/Ground.hide()
	$World/Ground/Body.collision_layer = 0
	player = $Player
	camera = $Player/Camera3D
	equipment = $Player/Camera3D/Equipment
	equipment.impact.connect(_apply_dig)
	equipment.grasp.connect(_grasp_catch)
	equipment.deposited.connect(_deposit_catch)
	water = $World/Water
	field = $World/Field
	hud = $HUD/Layout/Stats
	hint = $HUD/Layout/Hint
	notice = $HUD/Layout/Notice
	progress = $HUD/Layout/TideProgress
	menu = $HUD/Layout/Shop
	shop_text = $HUD/Layout/Shop/Content/Summary
	var actions := ["채집물 전부 판매", "호미 강화", "채집통 +5칸", "다음 날 (채집통 유지)", "돌아가기"]
	var buttons := ["Sell", "ShovelUpgrade", "BagUpgrade", "NextDay", "Close"]
	for i in range(buttons.size()):
		menu.get_node("Content/" + buttons[i]).pressed.connect(_shop_action.bind(actions[i]))
	_new_field()
	equipment.refresh_contents(bag)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_message("작은 구멍을 내려다보고 좌클릭으로 파세요. E로 생물을 줍습니다.")

func _material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.8
	return mat

func _mesh(parent: Node3D, geometry: Mesh, pos: Vector3, color: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = geometry
	node.material_override = _material(color)
	parent.add_child(node)
	node.position = pos
	return node

func _box(parent: Node3D, pos: Vector3, size: Vector3, color: Color, solid := false) -> MeshInstance3D:
	var geometry := BoxMesh.new()
	geometry.size = size
	var node := _mesh(parent, geometry, pos, color)
	if solid:
		node.create_trimesh_collision()
	return node

func _sphere(parent: Node3D, pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var geometry := SphereMesh.new()
	geometry.radius = 0.5
	geometry.height = 1.0
	geometry.radial_segments = 12
	geometry.rings = 6
	var node := _mesh(parent, geometry, pos, color)
	node.scale = size
	return node

func _new_field() -> void:
	spots.clear()
	rng.seed = day * 9047
	for q in range(-4,5):
		for r in range(-4,5):
			var terrain := rng.randi_range(0,2)
			var chunk := field.get_node("Chunk_%d_%d" % [q+4,r+4])
			chunk.reset_ground()
			chunk.set_meta("spot_index",spots.size())
			var decorations := chunk.get_node("Decorations")
			for child in decorations.get_children():
				child.free()
			chunk.get_node("Surface").material_override = _material([Color("84705a"),Color("696459"),Color("647267")][terrain])
			for j in range(3):
				var p := Vector3(rng.randf_range(-1.4,1.4),0,rng.randf_range(-1.4,1.4))
				p.y = chunk.ground_y(chunk.global_position.z+p.z,chunk.global_position.x+p.x)-chunk.global_position.y
				if terrain == 1:
					_sphere(decorations,p+Vector3(0,0.1,0),Vector3(0.4,0.25,0.35),Color("505957"))
				elif terrain == 2:
					_box(decorations,p+Vector3(0,0.14,0),Vector3(0.045,0.28,0.08),Color("415f4b"))
			var spot := chunk.get_node("DigSpot")
			spot.position = Vector3(rng.randf_range(-1,1),0.06,rng.randf_range(-1,1))
			spot.position.y = chunk.ground_y(chunk.global_position.z+spot.position.z,chunk.global_position.x+spot.position.x)-chunk.global_position.y+0.04
			spot.show()
			for child in spot.get_children():
				if child.name != "Hole":
					child.free()
			var hole := spot.get_node("Hole")
			hole.scale = Vector3(0.14,0.035,0.14)
			spots.append({"node":spot,"hole":hole,"kind":-2,"hits":0,"creature":null,"taken":false,"terrain":terrain,"chunk":chunk})
	remaining = DAY_SECONDS
	player.position = Vector3(0,0.5,21)
	player.velocity = Vector3.ZERO
	target = -1
	cooldown = 0.0

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			paused = not paused
			menu.hide()
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if paused else Input.MOUSE_MODE_CAPTURED
		if not paused and event.keycode == KEY_F:
			if player.position.distance_to(Vector3(0,0,24)) < 5.0:
				_open_shop()
			else:
				_message("육지의 파란 매입소로 돌아가세요.")
		if not paused and event.keycode == KEY_E:
			_collect()
	if paused:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_dig()

func _process(delta: float) -> void:
	if paused:
		return
	elapsed += delta
	cooldown = maxf(0,cooldown-delta)
	remaining = maxf(0,remaining-delta)
	# First half exposes the slope, second half floods it again.
	var phase := 1.0-remaining/DAY_SECONDS
	water.position.y = -1.2-1.6*sin(phase*PI) if phase < 0.5 else lerpf(-2.8,0.15,(phase-0.5)*2.0)
	_find_target()
	hud.text = "오늘의 갯벌  |  DAY %d\n%d원   ·   채집통 %d/%d   ·   도감 %d/4   ·   호미 Lv.%d" % [day,money,bag.size(),capacity,discovered.size(),level+1]
	progress.value = remaining/DAY_SECONDS*100.0
	hint.text = "WASD 이동 · Space 점프 · Ctrl 웅크리기 · R 통 확인 · F 매입소 · Esc 일시정지\n밀물까지 %d초" % int(remaining)
	if not aimed_ground.is_empty():
		hint.text = "좌클릭 호미질 · 수위 %.2fm · Ctrl 자세 낮추기" % water.position.y
	if target >= 0 and is_instance_valid(spots[target].creature) and spots[target].kind >= 0:
		var s: Dictionary = spots[target]
		hint.text = "%s · E 줍기 (흙에 가려져 있으면 더 파세요)" % SPECIES[s.kind]
	notice_time -= delta
	notice.visible = notice_time > 0
	if remaining <= 0 and not equipment.busy:
		_message("밀물이 들어왔어요. 채집물은 보관됩니다. 매입소에서 다음 날을 시작하세요.")
		player.position = Vector3(0,0.5,21)
		_open_shop()

func _find_target() -> void:
	target = -1
	var query := PhysicsRayQueryParameters3D.create(camera.global_position,camera.global_position-camera.global_basis.z*3.2)
	query.exclude = [player.get_rid()]
	aimed_ground = get_world_3d().direct_space_state.intersect_ray(query)
	if not aimed_ground.is_empty() and not aimed_ground.collider.has_meta("chunk"):
		aimed_ground = {}
	var best := 0.91
	for i in range(spots.size()):
		var s: Dictionary = spots[i]
		if s.taken:
			continue
		var offset: Vector3 = s.node.global_position + Vector3(0,0.1,0) - camera.global_position
		if offset.length() > 3.8:
			continue
		var alignment := (-camera.global_basis.z).dot(offset.normalized())
		if alignment > best:
			best = alignment
			target = i

func _dig() -> void:
	if equipment.busy or aimed_ground.is_empty():
		return
	if terrain_busy():
		return
	if player.position.y < water.position.y-0.15:
		_message("물속은 호미질할 수 없어요.")
		return
	action_target = aimed_ground.collider.get_meta("chunk").get_meta("spot_index")
	action_point = aimed_ground.position
	action_normal = aimed_ground.normal
	equipment.play_action("hoe",1+level*0.25)

func _apply_dig() -> void:
	if action_target < 0 or action_target >= spots.size():
		return
	var center := action_point-action_normal*0.18
	var changed: Array[Node] = []
	for chunk in field.get_children():
		if not chunk.has_method("excavate"):
			continue
		if absf(center.x-chunk.global_position.x) < 2.8 and absf(center.z-chunk.global_position.z) < 2.8:
			if chunk.excavate(center,0.48):
				changed.append(chunk)
	for chunk in changed:
		chunk.rebuild()
	if changed.is_empty():
		return
	var s: Dictionary = spots[action_target]
	if s.kind == -2:
		# One result per region per day, including an empty result.
		var roll := rng.randf()
		s.kind = -1 if roll < 0.35 else [1,0,2][s.terrain]
		if day >= 3 and roll > 0.97:
			s.kind = 3
		s.node.global_position = action_point-Vector3(0,0.3,0)
		s.hole.hide()
	s.hits += 1
	for i in range(7):
		var dirt := _sphere(field,s.node.global_position,Vector3.ONE*0.075,Color("63503c"))
		var tween := create_tween()
		tween.tween_property(dirt,"position",dirt.position+Vector3(rng.randf_range(-0.6,0.6),0.6,rng.randf_range(-0.6,0.6)),0.15)
		tween.tween_property(dirt,"position:y",0.04,0.2)
		tween.tween_callback(dirt.queue_free)
	if s.hits >= 1 and s.kind >= 0 and not s.taken and not is_instance_valid(s.creature):
		var creature := Node3D.new()
		s.node.add_child(creature)
		_sphere(creature,Vector3(0,0.12,0),Vector3(0.32,0.2,0.27),COLORS[s.kind])
		if s.kind == 1 or s.kind == 2:
			for j in range(8):
				var angle := float(j)/8*TAU
				_sphere(creature,Vector3(cos(angle)*0.22,0.06,sin(angle)*0.22),Vector3(0.2,0.06,0.08),COLORS[s.kind])
		s.creature = creature
		_message("%s 발견! E로 주워주세요." % SPECIES[s.kind])

func _collect() -> void:
	if terrain_busy():
		return
	if equipment.busy or target < 0 or spots[target].kind < 0 or spots[target].taken or not is_instance_valid(spots[target].creature):
		return
	if bag.size() >= capacity:
		_message("채집통이 가득 찼어요. 매입소에서 비워주세요.")
		return
	var destination: Vector3 = spots[target].node.global_position+Vector3(0,0.12,0)
	var query := PhysicsRayQueryParameters3D.create(camera.global_position,destination)
	query.exclude = [player.get_rid()]
	if not get_world_3d().direct_space_state.intersect_ray(query).is_empty():
		_message("아직 흙에 가려져 있어요. 주변을 더 걷어내세요.")
		return
	action_target = target
	equipment.play_action("pickup")

func _grasp_catch() -> void:
	if action_target < 0 or action_target >= spots.size():
		return
	var s: Dictionary = spots[action_target]
	if s.taken:
		return
	equipment.clear_catch()
	if is_instance_valid(s.creature):
		var held: Node3D = s.creature.duplicate()
		equipment.get_node("RightHand/HeldCatch").add_child(held)
		held.position = Vector3.ZERO
		held.scale = Vector3.ONE*0.5
		s.creature.hide()

func _deposit_catch() -> void:
	if action_target < 0 or action_target >= spots.size():
		return
	var s: Dictionary = spots[action_target]
	if s.taken:
		return
	bag.append(s.kind)
	if not discovered.has(s.kind):
		discovered.append(s.kind)
	s.taken = true
	s.node.hide()
	equipment.clear_catch()
	equipment.refresh_contents(bag)
	_message("%s를 통에 담았어요 · 판매가 %d원" % [SPECIES[s.kind],VALUES[s.kind]])
	_save()

func _open_shop() -> void:
	if equipment.busy:
		return
	paused = true
	menu.show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_update_shop()

func terrain_busy() -> bool:
	for chunk in field.get_children():
		if chunk.has_method("excavate") and chunk.rebuilding:
			return true
	return false

func _update_shop() -> void:
	shop_text.text = "갯마을 매입소\n보유 %d원 · 채집통 %d/%d\n호미 강화 %d원 / 채집통 확장 %d원\n다음 날에도 미판매 생물은 유지됩니다." % [money,bag.size(),capacity,120+level*100,150+(capacity-10)*20]

func _shop_action(action: String) -> void:
	match action:
		"채집물 전부 판매":
			for kind in bag:
				money += VALUES[kind]
			bag.clear()
		"호미 강화":
			if money >= 120+level*100:
				money -= 120+level*100
				level += 1
		"채집통 +5칸":
			if money >= 150+(capacity-10)*20:
				money -= 150+(capacity-10)*20
				capacity += 5
		"다음 날 (채집통 유지)":
			day += 1
			_new_field()
			_close_shop()
		"돌아가기":
			if remaining > 0:
				_close_shop()
	equipment.refresh_contents(bag)
	_update_shop()
	_save()

func _close_shop() -> void:
	menu.hide()
	paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _message(text: String) -> void:
	notice.text = text
	notice_time = 6.0

func _save() -> void:
	var file := FileAccess.open(save_path,FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify({"day":day,"money":money,"level":level,"capacity":capacity,"bag":bag,"discovered":discovered}))

func _load_save() -> void:
	if not FileAccess.file_exists(save_path):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if not data is Dictionary:
		return
	day = maxi(1,int(data.get("day",1)))
	money = maxi(0,int(data.get("money",0)))
	level = maxi(0,int(data.get("level",0)))
	capacity = maxi(10,int(data.get("capacity",10)))
	for kind in data.get("bag",[]):
		if int(kind) in range(4) and bag.size() < capacity:
			bag.append(int(kind))
	for kind in data.get("discovered",[]):
		if int(kind) in range(4) and not discovered.has(int(kind)):
			discovered.append(int(kind))
