extends Node3D

const DAY_SECONDS := 180.0
const SAVE_PATH := "user://mudflat_save.json"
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
var shovel: Node3D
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
	_build_world()
	_build_player()
	_build_ui()
	_new_field()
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

func _build_world() -> void:
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("417e9e")
	sky_mat.sky_horizon_color = Color("e3d7b7")
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("bdcfd1")
	env.ambient_light_energy = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env_node.environment = env
	add_child(env_node)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35,-35,0)
	sun.light_color = Color("ffe0af")
	sun.light_energy = 1.6
	sun.shadow_enabled = true
	add_child(sun)
	_box(self, Vector3(0,-0.3,0), Vector3(64,0.6,64), Color("75614e"), true)
	_box(self, Vector3(0,0.15,25), Vector3(18,0.3,10), Color("b09d75"), true)
	_box(self, Vector3(0,1.6,27), Vector3(5,3,3), Color("2b5961"), true)
	_box(self, Vector3(0,3.3,27), Vector3(6,0.3,4), Color("b5684d"))
	var sign := Label3D.new()
	sign.text = "갯마을 매입소\nF · 판매 / 장비 / 다음 날"
	sign.font_size = 64
	sign.pixel_size = 0.006
	sign.position = Vector3(0,2.2,25.4)
	sign.rotation.y = PI
	add_child(sign)
	var plane := PlaneMesh.new()
	plane.size = Vector2(160,160)
	plane.subdivide_width = 80
	plane.subdivide_depth = 80
	water = _mesh(self, plane, Vector3(0,-0.12,0), Color.WHITE)
	var material := ShaderMaterial.new()
	material.shader = preload("res://water.gdshader")
	water.material_override = material
	field = Node3D.new()
	add_child(field)

func _build_player() -> void:
	player = CharacterBody3D.new()
	add_child(player)
	player.position = Vector3(0,1,21)
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.3
	capsule.height = 1.7
	collision.shape = capsule
	collision.position.y = 0.85
	player.add_child(collision)
	camera = Camera3D.new()
	camera.position.y = 1.55
	camera.fov = 75
	player.add_child(camera)
	camera.current = true
	shovel = Node3D.new()
	camera.add_child(shovel)
	shovel.position = Vector3(0.48,-0.45,-0.8)
	shovel.rotation_degrees.z = -20
	_box(shovel, Vector3.ZERO, Vector3(0.055,0.85,0.055), Color("815735"))
	_box(shovel, Vector3(0,-0.48,0), Vector3(0.24,0.3,0.045), Color("9bafb0"))

func _new_field() -> void:
	for child in field.get_children():
		child.free()
	spots.clear()
	rng.seed = day * 9047
	for q in range(-4,5):
		for r in range(-4,5):
			if absi(q+r) > 4:
				continue
			var pos := Vector3(4.6*(q+r*0.5),0.01,4*r)
			var terrain := rng.randi_range(0,2)
			var tile := CylinderMesh.new()
			tile.top_radius = 2.64
			tile.bottom_radius = 2.64
			tile.height = 0.035
			tile.radial_segments = 6
			_mesh(field,tile,pos,[Color("84705a"),Color("696459"),Color("647267")][terrain])
			for j in range(3):
				var p := pos + Vector3(rng.randf_range(-1.4,1.4),0,rng.randf_range(-1.4,1.4))
				if terrain == 1:
					_sphere(field,p+Vector3(0,0.1,0),Vector3(0.4,0.25,0.35),Color("505957"))
				elif terrain == 2:
					_box(field,p+Vector3(0,0.14,0),Vector3(0.045,0.28,0.08),Color("415f4b"))
			var spot := Node3D.new()
			field.add_child(spot)
			spot.position = pos + Vector3(rng.randf_range(-1,1),0.06,rng.randf_range(-1,1))
			var hole := _sphere(spot,Vector3.ZERO,Vector3(0.14,0.035,0.14),Color("282d28"))
			var kind: int = [1,0,2][terrain]
			if day >= 3 and rng.randf() < 0.06:
				kind = 3
			spots.append({"node":spot,"hole":hole,"kind":kind,"hits":0,"creature":null,"taken":false,"terrain":terrain})
	remaining = DAY_SECONDS
	player.position = Vector3(0,0.5,21)
	target = -1
	cooldown = 0.0

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	hud = Label.new()
	hud.position = Vector2(24,20)
	hud.add_theme_font_size_override("font_size",24)
	root.add_child(hud)
	hint = Label.new()
	hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	hint.position += Vector2(-320,-100)
	hint.size = Vector2(640,60)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(hint)
	var cross := Label.new()
	cross.text = "+"
	cross.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	root.add_child(cross)
	notice = Label.new()
	notice.position = Vector2(24,130)
	notice.add_theme_color_override("font_color",Color("ffe2a0"))
	root.add_child(notice)
	progress = ProgressBar.new()
	progress.position = Vector2(24,95)
	progress.size = Vector2(300,10)
	progress.show_percentage = false
	root.add_child(progress)
	menu = PanelContainer.new()
	menu.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	menu.position += Vector2(-240,-230)
	menu.custom_minimum_size = Vector2(480,400)
	root.add_child(menu)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation",16)
	menu.add_child(column)
	shop_text = Label.new()
	column.add_child(shop_text)
	for title in ["채집물 전부 판매","삽 강화","가방 +5칸","다음 날 (가방 유지)","돌아가기"]:
		var button := Button.new()
		button.text = title
		button.custom_minimum_size.y = 44
		column.add_child(button)
		button.pressed.connect(_shop_action.bind(title))
	menu.hide()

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
	if event is InputEventMouseMotion:
		player.rotation.y -= event.relative.x * 0.002
		camera.rotation.x = clampf(camera.rotation.x-event.relative.y*0.002,-1.45,1.3)
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_dig()

func _physics_process(delta: float) -> void:
	if paused:
		return
	var axis := Vector2(float(Input.is_physical_key_pressed(KEY_D))-float(Input.is_physical_key_pressed(KEY_A)),float(Input.is_physical_key_pressed(KEY_S))-float(Input.is_physical_key_pressed(KEY_W)))
	var direction := player.basis * Vector3(axis.x,0,axis.y).normalized()
	var speed := 4.5 if water.position.y < 0.08 else 2.8
	player.velocity.x = direction.x * speed
	player.velocity.z = direction.z * speed
	player.velocity.y -= 20.0 * delta
	player.move_and_slide()
	player.position.x = clampf(player.position.x,-24,24)
	player.position.z = clampf(player.position.z,-24,24)

func _process(delta: float) -> void:
	if paused:
		return
	elapsed += delta
	cooldown = maxf(0,cooldown-delta)
	remaining = maxf(0,remaining-delta)
	water.position.y = lerpf(-0.12,0.24,clampf((45.0-remaining)/45.0,0,1))
	shovel.rotation.x = sin(clampf(cooldown/(0.65/(1+level*0.25)),0,1)*PI)*-0.8
	_find_target()
	hud.text = "오늘의 갯벌  |  DAY %d\n%d원   ·   가방 %d/%d   ·   도감 %d/4   ·   삽 Lv.%d" % [day,money,bag.size(),capacity,discovered.size(),level+1]
	progress.value = remaining/DAY_SECONDS*100.0
	hint.text = "WASD 이동 · 마우스 시점 · F 매입소 · Esc 일시정지\n밀물까지 %d초" % int(remaining)
	if target >= 0:
		var s: Dictionary = spots[target]
		hint.text = "%s · %s" % [["진흙 / 게 흔적","자갈 / 조개 흔적","해초 / 낙지 흔적"][s.terrain],"E 줍기" if s.hits >= 3 else "좌클릭 파기 (%d/3)" % s.hits]
	notice_time -= delta
	notice.visible = notice_time > 0
	if remaining <= 0:
		_message("밀물이 들어왔어요. 채집물은 보관됩니다. 매입소에서 다음 날을 시작하세요.")
		player.position = Vector3(0,0.5,21)
		_open_shop()

func _find_target() -> void:
	target = -1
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
	if target < 0 or cooldown > 0:
		return
	var s: Dictionary = spots[target]
	if s.hits >= 3:
		return
	cooldown = 0.65/(1+level*0.25)
	s.hits += 1
	s.hole.scale = Vector3(0.14+s.hits*0.16,0.035,0.14+s.hits*0.16)
	for i in range(7):
		var dirt := _sphere(field,s.node.position,Vector3.ONE*0.075,Color("63503c"))
		var tween := create_tween()
		tween.tween_property(dirt,"position",dirt.position+Vector3(rng.randf_range(-0.6,0.6),0.6,rng.randf_range(-0.6,0.6)),0.15)
		tween.tween_property(dirt,"position:y",0.04,0.2)
		tween.tween_callback(dirt.queue_free)
	if s.hits == 3:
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
	if target < 0 or spots[target].hits < 3 or spots[target].taken:
		return
	if bag.size() >= capacity:
		_message("가방이 가득 찼어요. 매입소에서 판매하세요.")
		return
	var s: Dictionary = spots[target]
	bag.append(s.kind)
	if not discovered.has(s.kind):
		discovered.append(s.kind)
	s.taken = true
	s.node.hide()
	_message("%s 채집 · 판매가 %d원" % [SPECIES[s.kind],VALUES[s.kind]])
	_save()

func _open_shop() -> void:
	paused = true
	menu.show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_update_shop()

func _update_shop() -> void:
	shop_text.text = "갯마을 매입소\n보유 %d원 · 가방 %d/%d\n삽 강화 %d원 / 가방 확장 %d원\n다음 날에도 미판매 생물은 유지됩니다." % [money,bag.size(),capacity,120+level*100,150+(capacity-10)*20]

func _shop_action(action: String) -> void:
	match action:
		"채집물 전부 판매":
			for kind in bag:
				money += VALUES[kind]
			bag.clear()
		"삽 강화":
			if money >= 120+level*100:
				money -= 120+level*100
				level += 1
		"가방 +5칸":
			if money >= 150+(capacity-10)*20:
				money -= 150+(capacity-10)*20
				capacity += 5
		"다음 날 (가방 유지)":
			day += 1
			_new_field()
			_close_shop()
		"돌아가기":
			if remaining > 0:
				_close_shop()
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
	var file := FileAccess.open(SAVE_PATH,FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify({"day":day,"money":money,"level":level,"capacity":capacity,"bag":bag,"discovered":discovered}))

func _load_save() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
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
