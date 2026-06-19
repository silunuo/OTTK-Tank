## GameDirector - 主场景总控
## 负责: 连接 Godot State Charts、CSV 数据、运行时场景树、关卡加载、胜败、重开和自爆
## 场景结构:
##   GameRoot (Node) <- 挂此脚本
##   └── GameStateChart (StateChart)
## 路径: res://scripts/systems/game_director.gd
class_name GameDirector
extends Node

# ============================================================
# 运行时节点
# ============================================================

var state_chart: StateChart
var csv_registry: CsvDataRegistry
var world_root: Node3D
var arena: Node3D
var projectile_container: Node3D
var enemy_container: Node3D
var ui_root: CanvasLayer
var camera: Camera3D
var tank: TankController
var turret: TurretController
var ammo_system: AmmoSystem
var fault_system: FaultSystem
var gunner_panel: GunnerPanel
var objective: ObjectiveBase
var exit_area: Area3D

# ============================================================
# 运行时状态
# ============================================================

var current_level_index: int = 0

var _runtime_tree_created: bool = false
var _systems_connected: bool = false
var _failure_reason: String = ""
var _victory_reason: String = ""
var _levels := [
	{
		"name": "废弃车库外环",
		"drone_positions": [Vector3(-12.0, 0.0, -13.0), Vector3(14.0, 0.0, -18.0)],
		"spider_positions": []
	},
	{
		"name": "荒原碎铁带",
		"drone_positions": [Vector3(-14.0, 0.0, -15.0), Vector3(17.0, 0.0, -19.0)],
		"spider_positions": [Vector3(-8.0, 0.0, 13.0), Vector3(11.0, 0.0, 9.0)]
	}
]

# ============================================================
# 生命周期
# ============================================================

func _ready() -> void:
	_connect_state_chart()


func _process(_delta: float) -> void:
	_update_camera()
	_read_global_debug_inputs()
	if _is_state_active("Running"):
		_check_boundary_failure()

# ============================================================
# 状态图
# ============================================================

func _connect_state_chart() -> void:
	state_chart = get_node_or_null("GameStateChart") as StateChart
	if state_chart == null:
		push_error("缺少 GameStateChart")
		return
	_connect_state("Boot", _on_boot_state_entered)
	_connect_state("LoadingCsv", _on_loading_csv_state_entered)
	_connect_state("LoadingLevel", _on_loading_level_state_entered)
	_connect_state("Running", _on_running_state_entered)
	_connect_state("SelfDestructLock", _on_self_destruct_lock_state_entered)
	_connect_state("Failed", _on_failed_state_entered)
	_connect_state("Victory", _on_victory_state_entered)


func _connect_state(state_name: String, callback: Callable) -> void:
	var state := _get_state(state_name)
	if state != null and not state.state_entered.is_connected(callback):
		state.state_entered.connect(callback)


func _get_state(state_name: String) -> StateChartState:
	if state_chart == null:
		return null
	return state_chart.get_node_or_null("Root/%s" % state_name) as StateChartState


func _send_state_event(event_name: StringName) -> void:
	if state_chart == null:
		return
	state_chart.send_event.call_deferred(event_name)


func _is_state_active(state_name: String) -> bool:
	var state := _get_state(state_name)
	return state != null and state.active


func _on_boot_state_entered() -> void:
	_ensure_input_map()
	if csv_registry == null:
		csv_registry = CsvDataRegistry.new()
		csv_registry.name = "CsvDataRegistry"
		add_child(csv_registry)
	_send_state_event(&"boot_done")


func _on_loading_csv_state_entered() -> void:
	if csv_registry == null:
		_failure_reason = "CSV 注册表缺失"
		_send_state_event(&"csv_load_failed")
		return
	if csv_registry.load_all():
		_send_state_event(&"csv_loaded")
	else:
		_failure_reason = csv_registry.last_error
		_send_state_event(&"csv_load_failed")


func _on_loading_level_state_entered() -> void:
	if not _runtime_tree_created:
		_create_runtime_tree()
		_connect_systems()
	if _load_level(current_level_index):
		_send_state_event(&"level_loaded")
	else:
		_send_state_event(&"level_load_failed")


func _on_running_state_entered() -> void:
	if tank != null:
		tank.input_locked = false
	if gunner_panel != null:
		gunner_panel.clear_result()


func _on_self_destruct_lock_state_entered() -> void:
	if tank == null:
		_failure_reason = "自爆时缺少坦克"
		_send_state_event(&"self_destruct_finished")
		return
	tank.input_locked = true
	if gunner_panel != null:
		gunner_panel.show_result("", Color.RED)
	await get_tree().create_timer(1.0).timeout
	if not _is_state_active("SelfDestructLock"):
		return
	_spawn_big_explosion(tank.global_position)
	_failure_reason = "菜"
	_send_state_event(&"self_destruct_finished")


func _on_failed_state_entered() -> void:
	if tank != null:
		tank.input_locked = true
	if gunner_panel != null:
		if _failure_reason == "菜":
			gunner_panel.show_result("菜", Color(1.0, 0.0, 0.0))
		else:
			gunner_panel.show_result("失败: %s" % _failure_reason, Color(1.0, 0.08, 0.04))


func _on_victory_state_entered() -> void:
	if tank != null:
		tank.input_locked = true
	if gunner_panel != null:
		gunner_panel.show_result("胜利: %s" % _victory_reason, Color(0.25, 1.0, 0.35))

# ============================================================
# 输入映射
# ============================================================

func _ensure_input_map() -> void:
	_bind_key("driver_move_forward", KEY_W)
	_bind_key("driver_move_backward", KEY_S)
	_bind_key("driver_turn_left", KEY_A)
	_bind_key("driver_turn_right", KEY_D)
	_bind_key("driver_drift_modifier", KEY_SHIFT)
	_bind_key("driver_brake", KEY_SPACE)
	_bind_key("driver_infusion_electro", KEY_Q)
	_bind_key("driver_infusion_fire", KEY_E)

	_bind_key("gunner_window_left", KEY_LEFT)
	_bind_key("gunner_window_right", KEY_RIGHT)
	_bind_key("gunner_pitch_up", KEY_UP)
	_bind_key("gunner_pitch_down", KEY_DOWN)
	_bind_key("gunner_ammo_ap", KEY_J)
	_bind_key("gunner_ammo_he", KEY_K)
	_bind_key("gunner_ammo_shotgun", KEY_L)
	_bind_key("gunner_reload_confirm", KEY_I)
	_bind_key("gunner_fire", KEY_O)
	_bind_key("gunner_repair_hold", KEY_U)
	_bind_key("gunner_function_1", KEY_1)
	_bind_key("gunner_function_2", KEY_2)
	_bind_key("gunner_function_3", KEY_3)
	_bind_key("gunner_function_4", KEY_4)
	_bind_key("gunner_function_5", KEY_5)
	_bind_key("gunner_function_6", KEY_6)

	_bind_key("debug_restart", KEY_R)
	_bind_key("debug_next_level", KEY_N)


func _bind_key(action_name: String, keycode: int) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name)
	InputMap.action_erase_events(action_name)
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	InputMap.action_add_event(action_name, event)

# ============================================================
# 场景树生成
# ============================================================

func _create_runtime_tree() -> void:
	_runtime_tree_created = true

	world_root = Node3D.new()
	world_root.name = "WorldRoot"
	add_child(world_root)

	arena = Node3D.new()
	arena.name = "Arena"
	world_root.add_child(arena)

	projectile_container = Node3D.new()
	projectile_container.name = "ProjectileContainer"
	world_root.add_child(projectile_container)

	enemy_container = Node3D.new()
	enemy_container.name = "EnemyContainer"
	world_root.add_child(enemy_container)

	_create_camera_and_light()
	_create_tank_and_systems()
	_create_ui()


func _create_camera_and_light() -> void:
	camera = Camera3D.new()
	camera.name = "MainCamera"
	camera.current = true
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 43.0
	world_root.add_child(camera)

	var light := DirectionalLight3D.new()
	light.name = "SunLight"
	light.rotation_degrees = Vector3(-55.0, -35.0, 0.0)
	light.light_energy = 1.8
	world_root.add_child(light)

	var ambient := WorldEnvironment.new()
	ambient.name = "WorldEnvironment"
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.12, 0.15, 0.17)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.45, 0.48, 0.52)
	ambient.environment = environment
	world_root.add_child(ambient)


func _create_tank_and_systems() -> void:
	tank = TankController.new()
	tank.name = "Tank"
	tank.balance_data = csv_registry.make_tank_balance("default")

	turret = TurretController.new()
	turret.name = "TurretPivot"
	turret.position = Vector3(0.0, 1.12, -0.18)
	turret.tank = tank
	turret.projectile_container = projectile_container
	tank.add_child(turret)
	world_root.add_child(tank)

	ammo_system = AmmoSystem.new()
	ammo_system.name = "AmmoSystem"
	add_child(ammo_system)
	ammo_system.setup(tank, turret, csv_registry)

	fault_system = FaultSystem.new()
	fault_system.name = "FaultSystem"
	add_child(fault_system)
	fault_system.setup(tank, turret, ammo_system, csv_registry)


func _create_ui() -> void:
	ui_root = CanvasLayer.new()
	ui_root.name = "UIRoot"
	add_child(ui_root)

	gunner_panel = GunnerPanel.new()
	gunner_panel.name = "GunnerPanel"
	ui_root.add_child(gunner_panel)
	gunner_panel.setup(tank, turret, ammo_system, fault_system, enemy_container, "到达终点")

# ============================================================
# 系统连接
# ============================================================

func _connect_systems() -> void:
	if _systems_connected:
		return
	_systems_connected = true
	tank.destroyed.connect(_on_tank_destroyed)
	tank.damage_taken.connect(_on_tank_damage_taken)
	tank.impact_event.connect(_on_tank_impact)
	turret.projectile_impacted.connect(_on_projectile_impacted)
	gunner_panel.red_self_destruct_pressed.connect(_start_self_destruct)

# ============================================================
# 关卡
# ============================================================

func _load_level(level_index: int) -> bool:
	current_level_index = clampi(level_index, 0, _levels.size() - 1)
	_failure_reason = ""
	_victory_reason = ""
	_clear_node(arena)
	_clear_node(projectile_container)
	_clear_node(enemy_container)
	if objective != null:
		objective.queue_free()
		objective = null

	_build_arena()
	_reset_player_state()
	_spawn_level_enemies(_levels[current_level_index])
	_create_objective(_levels[current_level_index])
	gunner_panel.objective_label = "%s - 到达终点" % _levels[current_level_index]["name"]
	gunner_panel.clear_result()
	return true


func _build_arena() -> void:
	ProceduralVisuals.add_static_box(arena, "Ground", Vector3(76.0, 0.18, 76.0), Vector3(0.0, -0.09, 0.0), Color(0.18, 0.21, 0.17))
	ProceduralVisuals.add_static_box(arena, "NorthWall", Vector3(76.0, 1.8, 0.8), Vector3(0.0, 0.9, -38.0), Color(0.25, 0.24, 0.22))
	ProceduralVisuals.add_static_box(arena, "SouthWall", Vector3(76.0, 1.8, 0.8), Vector3(0.0, 0.9, 38.0), Color(0.25, 0.24, 0.22))
	ProceduralVisuals.add_static_box(arena, "WestWall", Vector3(0.8, 1.8, 76.0), Vector3(-38.0, 0.9, 0.0), Color(0.25, 0.24, 0.22))
	ProceduralVisuals.add_static_box(arena, "EastWall", Vector3(0.8, 1.8, 76.0), Vector3(38.0, 0.9, 0.0), Color(0.25, 0.24, 0.22))

	ProceduralVisuals.add_static_box(arena, "WreckA", Vector3(7.2, 1.0, 1.6), Vector3(-11.0, 0.5, -5.5), Color(0.26, 0.22, 0.18))
	ProceduralVisuals.add_static_box(arena, "WreckB", Vector3(2.2, 1.2, 6.2), Vector3(9.0, 0.6, 6.5), Color(0.20, 0.23, 0.24))
	ProceduralVisuals.add_static_box(arena, "ConcreteBlock", Vector3(5.0, 1.5, 2.6), Vector3(1.0, 0.75, -17.0), Color(0.33, 0.34, 0.32))
	ProceduralVisuals.add_static_box(arena, "ScrapLine", Vector3(8.5, 1.0, 1.3), Vector3(18.0, 0.5, -4.0), Color(0.24, 0.25, 0.21))

	exit_area = ProceduralVisuals.add_area_box(arena, "ExitArea", Vector3(5.8, 0.25, 5.8), Vector3(27.0, 0.05, -30.0), Color(0.1, 0.55, 0.22, 0.55))


func _reset_player_state() -> void:
	var spawn := Transform3D(Basis.IDENTITY, Vector3(-27.0, 0.0, 27.0))
	tank.reset_runtime_state(spawn)
	turret.reset_runtime_state()
	ammo_system.reset_runtime_state()
	fault_system.reset_runtime_state()


func _spawn_level_enemies(level_data: Dictionary) -> void:
	for position in level_data["drone_positions"]:
		_spawn_patrol_drone(position)
	for position in level_data["spider_positions"]:
		_spawn_hex_spider(position)


func _spawn_patrol_drone(position: Vector3) -> void:
	var enemy := PatrolDrone.new()
	enemy.name = "PatrolDrone"
	enemy.setup(csv_registry.make_enemy_data("patrol_drone"), tank, projectile_container)
	enemy_container.add_child(enemy)
	enemy.global_position = position
	enemy.died.connect(_on_enemy_died)


func _spawn_hex_spider(position: Vector3) -> void:
	var enemy := HexSpider.new()
	enemy.name = "HexSpider"
	enemy.setup(csv_registry.make_enemy_data("hex_spider"), tank, projectile_container)
	enemy_container.add_child(enemy)
	enemy.global_position = position
	enemy.died.connect(_on_enemy_died)


func _create_objective(_level_data: Dictionary) -> void:
	objective = ReachExitObjective.new()
	objective.name = "ReachExitObjective"
	add_child(objective)
	objective.setup(tank, {"exit_area": exit_area})
	objective.completed.connect(_on_objective_completed)
	objective.failed.connect(_on_objective_failed)


func _clear_node(node: Node) -> void:
	for child in node.get_children():
		child.free()

# ============================================================
# 状态和胜败
# ============================================================

func _start_self_destruct() -> void:
	if not _is_state_active("Running"):
		return
	_send_state_event(&"self_destruct_pressed")


func _fail(reason: String) -> void:
	if not _is_state_active("Running") and not _is_state_active("LoadingLevel"):
		return
	_failure_reason = reason
	if _is_state_active("LoadingLevel"):
		_send_state_event(&"level_load_failed")
	else:
		_send_state_event(&"tank_destroyed")


func _victory(reason: String) -> void:
	if not _is_state_active("Running"):
		return
	_victory_reason = reason
	_send_state_event(&"objective_completed")


func _spawn_big_explosion(position: Vector3) -> void:
	var flash := MeshInstance3D.new()
	flash.name = "SelfDestructExplosion"
	var mesh := SphereMesh.new()
	mesh.radius = 1.0
	mesh.height = 2.0
	flash.mesh = mesh
	flash.material_override = ProceduralVisuals.make_material(Color(1.0, 0.04, 0.0), 0.0, 0.25)
	flash.global_position = position + Vector3.UP * 0.8
	projectile_container.add_child(flash)
	var tween := flash.create_tween()
	tween.tween_property(flash, "scale", Vector3.ONE * 9.0, 0.22)
	tween.tween_callback(flash.queue_free)


func _check_boundary_failure() -> void:
	if tank == null:
		return
	if absf(tank.global_position.x) > 40.0 or absf(tank.global_position.z) > 40.0:
		_fail("离开关卡边界")


func _read_global_debug_inputs() -> void:
	if Input.is_action_just_pressed("debug_restart"):
		_send_state_event(&"restart")
	if Input.is_action_just_pressed("debug_next_level"):
		current_level_index = (current_level_index + 1) % _levels.size()
		_send_state_event(&"next_level")

# ============================================================
# 摄像机
# ============================================================

func _update_camera() -> void:
	if camera == null or tank == null:
		return
	var target := tank.global_position
	camera.global_position = target + Vector3(-3.5, 38.0, 24.0)
	camera.look_at(target + Vector3(1.5, 0.0, -1.0), Vector3.UP)

# ============================================================
# 信号响应
# ============================================================

func _on_tank_destroyed(reason: String) -> void:
	_fail(reason)


func _on_tank_damage_taken(amount: float, source_tag: String) -> void:
	fault_system.register_damage_event(amount, source_tag)


func _on_tank_impact(power: float) -> void:
	fault_system.register_collision(power)
	if gunner_panel != null and gunner_panel.fire_control != null:
		gunner_panel.fire_control.add_screen_jitter(0.35, power * 18.0)


func _on_projectile_impacted(ammo_type: String, _infusion: String, _hit_position: Vector3, _blast_radius: float, hit_target: Object) -> void:
	if gunner_panel == null:
		return
	var target_label := _get_hit_target_label(hit_target)
	var ammo_label := _get_ammo_label(ammo_type)
	var color := Color(1.0, 0.72, 0.16)
	if ammo_type == "he":
		color = Color(1.0, 0.38, 0.1)
	elif ammo_type == "shotgun":
		color = Color(1.0, 0.86, 0.28)
	gunner_panel.show_event("命中: %s %s" % [target_label, ammo_label], color, 1.15)


func _get_hit_target_label(hit_target: Object) -> String:
	if hit_target is HexSpider:
		return "蜘蛛"
	if hit_target is PatrolDrone:
		return "无人车"
	if hit_target is EnemyBase:
		return "敌人"
	return "障碍"


func _get_ammo_label(ammo_type: String) -> String:
	match ammo_type:
		"he":
			return "高爆"
		"shotgun":
			return "霰弹"
		_:
			return "AP"


func _on_enemy_died(_enemy: EnemyBase) -> void:
	tank.energy = clampf(tank.energy + 8.0, 0.0, tank.balance_data.energy_max)


func _on_objective_completed(reason: String) -> void:
	_victory(reason)


func _on_objective_failed(reason: String) -> void:
	_fail(reason)
