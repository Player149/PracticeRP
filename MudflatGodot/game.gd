extends Node3D

const CatchField = preload("res://catch_field.gd")
const ProgressStore = preload("res://progress_store.gd")
const DAY_SECONDS := 180.0
const SHOP_POSITION := Vector3(0, 0.3, 24)
const SHORE_SPAWN := Vector3(0, 0.5, 21)
enum ShopAction { SELL, UPGRADE_HOE, UPGRADE_BAG, NEXT_DAY, CLOSE }

@export var save_path := "user://mudflat_save.json"
@export var workbench := false
@export_range(0.65, 2.0, 0.05) var hoe_brush_scale := 1.0
@export_range(0.5, 3.0, 0.05) var hoe_speed := 1.0

@onready var player = $Player
@onready var camera: Camera3D = $Player/Camera3D
@onready var equipment = $Player/Camera3D/Equipment
@onready var terrain = $World/Terrain
@onready var water = $World/Water
@onready var catches = $World/Catches
@onready var hud: Label = $HUD/Layout/Stats
@onready var hint: Label = $HUD/Layout/Hint
@onready var notice: Label = $HUD/Layout/Notice
@onready var progress: ProgressBar = $HUD/Layout/TideProgress
@onready var menu: PanelContainer = $HUD/Layout/Shop
@onready var shop_text: Label = $HUD/Layout/Shop/Content/Summary

var day := 1
var money := 0
var level := 0
var capacity := 10
var bag: Array[int] = []
var discovered: Array[int] = []
var remaining := DAY_SECONDS
var paused := false
var notice_time := 0.0
var aimed_ground := {}
var aimed_catch := {}
var pending_dig := {}
var pending_pickup := {}

func _ready() -> void:
	_load_save()
	catches.terrain = terrain
	terrain.chunk_loaded.connect(catches.load_chunk)
	terrain.chunk_unloaded.connect(catches.unload_chunk)
	equipment.impact.connect(_apply_dig)
	equipment.grasp.connect(_grasp_catch)
	equipment.deposited.connect(_deposit_catch)
	var buttons := ["Sell", "ShovelUpgrade", "BagUpgrade", "NextDay", "Close"]
	for i in buttons.size():
		menu.get_node("Content/" + buttons[i]).pressed.connect(_shop_action.bind(i))
	_new_field()
	equipment.refresh_contents(bag)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_message("진흙 가까이에서 좌클릭으로 파고, 드러난 생물을 E로 주우세요.")

func _new_field() -> void:
	var seed_value: int = terrain.world_seed + (day - 1) * 9047
	var spawn := Vector3(0, 0.5, 12) if workbench else SHORE_SPAWN
	catches.reset(day, seed_value)
	terrain.reset(seed_value, spawn)
	water.reset(seed_value, terrain.relief_amplitude, terrain.channel_depth)
	if workbench:
		spawn.y = terrain.height_at(spawn.x, spawn.z) + 0.2
		camera.rotation.x = -0.85
	player.position = spawn
	player.velocity = Vector3.ZERO
	remaining = DAY_SECONDS
	water.position.y = -3.0 if workbench else -1.2
	aimed_ground.clear()
	aimed_catch.clear()
	pending_dig.clear()
	pending_pickup.clear()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE:
				if menu.visible:
					if remaining > 0:
						_close_shop()
				else:
					paused = not paused
					Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if paused else Input.MOUSE_MODE_CAPTURED
			KEY_F:
				if not paused:
					if player.position.distance_to(SHOP_POSITION) < 5.0:
						_open_shop()
					else:
						_message("육지의 파란 매입소로 돌아가세요.")
			KEY_E:
				if not paused:
					_collect()
	if not paused and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_dig()

func _physics_process(delta: float) -> void:
	if paused:
		return
	terrain.update_focus(player.position)
	terrain.advance(delta)
	terrain.advance_puddles(water, delta)
	catches.refresh_near(player.position)
	aimed_catch = catches.aimed_at(camera)
	var query := PhysicsRayQueryParameters3D.create(camera.global_position, camera.global_position - camera.global_basis.z * 3.2)
	query.exclude = [player.get_rid()]
	aimed_ground = get_world_3d().direct_space_state.intersect_ray(query)
	if not aimed_ground.is_empty() and (not aimed_ground.collider.has_meta("mud_chunk") or aimed_ground.position.z >= terrain.DIG_LIMIT_Z):
		aimed_ground = {}

func _process(delta: float) -> void:
	if paused:
		return
	if not workbench:
		remaining = maxf(0, remaining - delta)
		var phase := 1.0 - remaining / DAY_SECONDS
		water.position.y = -1.2 - 1.6 * sin(phase * PI) if phase < 0.5 else lerpf(-2.8, 0.15, (phase - 0.5) * 2.0)
	hud.text = "오늘의 갯벌  |  DAY %d\n%d원   ·   채집통 %d/%d   ·   도감 %d/4   ·   호미 Lv.%d" % [day, money, bag.size(), capacity, discovered.size(), level + 1]
	progress.value = remaining / DAY_SECONDS * 100.0
	hint.text = "WASD 이동 · Space 점프 · Ctrl 자세 낮추기 · R 통 확인 · F 매입소 · Esc 일시정지\n밀물까지 %d초" % int(remaining)
	if workbench:
		var soil := "조준할 지면 없음"
		if not aimed_ground.is_empty():
			soil = "흐르는 진흙" if terrain.flows_at(aimed_ground.position) else "단단한 진흙"
		hint.text = "%s · 대기/작업 %d개 · 메시 %.2fms · 화면/충돌 반영 %.2fms" % [
			soil, terrain.dirty.size() + terrain.mesh_jobs.size(), terrain.last_meshing_usec / 1000.0,
			terrain.last_patch_usec / 1000.0,
		]
	elif not aimed_catch.is_empty():
		hint.text = "%s · E 줍기" % CatchField.SPECIES[aimed_catch.kind]
	elif not aimed_ground.is_empty():
		hint.text = "좌클릭 호미질 · %s · 수위 %.2fm" % ["흐르는 진흙" if terrain.flows_at(aimed_ground.position) else "단단한 진흙", water.position.y]
	notice_time -= delta
	notice.visible = notice_time > 0.0
	if remaining <= 0.0 and not equipment.busy:
		_message("밀물이 들어왔어요. 매입소에서 다음 날을 시작하세요.")
		player.position = SHORE_SPAWN
		player.velocity = Vector3.ZERO
		terrain.update_focus(player.position)
		_open_shop()

func _dig() -> void:
	if equipment.busy or aimed_ground.is_empty():
		return
	if aimed_ground.position.y < water.position.y - 0.15 and water.connected_at(aimed_ground.position):
		_message("물속은 호미질할 수 없어요.")
		return
	pending_dig = {
		"point": aimed_ground.position,
		"normal": terrain.brush_normal(aimed_ground.position, aimed_ground.normal),
		"pull": camera.global_position - aimed_ground.position,
		"chunk": aimed_ground.collider.get_meta("mud_chunk"),
	}
	equipment.play_action("hoe", hoe_speed * (1.0 + level * 0.25))

func _apply_dig() -> void:
	if pending_dig.is_empty():
		return
	var point: Vector3 = pending_dig.point
	if terrain.excavate(point, pending_dig.pull, pending_dig.normal, hoe_brush_scale):
		catches.record_dig(pending_dig.chunk, point)
	pending_dig.clear()

func _collect() -> void:
	if equipment.busy or aimed_catch.is_empty():
		return
	if bag.size() >= capacity:
		_message("채집통이 가득 찼어요. 매입소에서 비워주세요.")
		return
	var destination: Vector3 = aimed_catch.point + Vector3.UP * 0.06
	var query := PhysicsRayQueryParameters3D.create(camera.global_position, destination)
	query.exclude = [player.get_rid()]
	if not get_world_3d().direct_space_state.intersect_ray(query).is_empty():
		_message("주변 진흙을 조금 더 걷어내세요.")
		return
	pending_pickup = aimed_catch
	equipment.play_action("pickup")

func _grasp_catch() -> void:
	if pending_pickup.is_empty():
		return
	equipment.clear_catch()
	var held: Node3D = catches.model_for(pending_pickup.kind)
	equipment.get_node("RightHand/HeldCatch").add_child(held)
	held.scale = Vector3.ONE * 0.5
	if is_instance_valid(pending_pickup.node):
		pending_pickup.node.hide()

func _deposit_catch() -> void:
	if pending_pickup.is_empty():
		return
	var kind: int = pending_pickup.kind
	bag.append(kind)
	if not discovered.has(kind):
		discovered.append(kind)
	pending_pickup.taken = true
	if is_instance_valid(pending_pickup.node):
		pending_pickup.node.queue_free()
	pending_pickup.node = null
	pending_pickup = {}
	equipment.clear_catch()
	equipment.refresh_contents(bag)
	_message("%s를 통에 담았어요 · 판매가 %d원" % [CatchField.SPECIES[kind], CatchField.VALUES[kind]])
	_save()

func _open_shop() -> void:
	if equipment.busy:
		return
	paused = true
	menu.show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_update_shop()

func _update_shop() -> void:
	shop_text.text = "갯마을 매입소\n보유 %d원 · 채집통 %d/%d\n호미 강화 %d원 / 채집통 확장 %d원\n다음 날에도 미판매 생물은 유지됩니다." % [money, bag.size(), capacity, 120 + level * 100, 150 + (capacity - 10) * 20]

func _shop_action(action: int) -> void:
	match action:
		ShopAction.SELL:
			for kind in bag:
				money += CatchField.VALUES[kind]
			bag.clear()
		ShopAction.UPGRADE_HOE:
			var price := 120 + level * 100
			if money >= price:
				money -= price
				level += 1
		ShopAction.UPGRADE_BAG:
			var price := 150 + (capacity - 10) * 20
			if money >= price:
				money -= price
				capacity += 5
		ShopAction.NEXT_DAY:
			day += 1
			_new_field()
			_close_shop()
		ShopAction.CLOSE:
			if remaining > 0:
				_close_shop()
	equipment.refresh_contents(bag)
	_update_shop()
	_save()

func _close_shop() -> void:
	menu.hide()
	paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _message(message: String) -> void:
	notice.text = message
	notice_time = 6.0
	notice.show()

func _save() -> void:
	ProgressStore.save_data(save_path, {
		"day": day, "money": money, "level": level,
		"capacity": capacity, "bag": bag, "discovered": discovered,
	})

func _load_save() -> void:
	var data := ProgressStore.load_data(save_path)
	day = ProgressStore.number(data, "day", 1)
	money = ProgressStore.number(data, "money", 0)
	level = ProgressStore.number(data, "level", 0)
	capacity = ProgressStore.number(data, "capacity", 10)
	bag = ProgressStore.species_list(data, "bag", capacity, false)
	discovered = ProgressStore.species_list(data, "discovered", CatchField.SPECIES.size(), true)
