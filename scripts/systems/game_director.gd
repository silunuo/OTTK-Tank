## GameDirector - 主场景总控
## 负责: 连接 Godot State Charts、CSV 数据、运行时场景树、关卡加载、胜败、重开和自爆
## 场景结构:
##   GameRoot (Node) <- 挂此脚本
##   └── GameStateChart (StateChart)
## 路径: res://scripts/systems/game_director.gd
class_name GameDirector
extends Node

# ============================================================
# 依赖
# ============================================================

const AudioFeedbackSystemScript := preload("res://scripts/systems/audio_feedback_system.gd")
const CombatFeedbackSystemScript := preload("res://scripts/systems/combat_feedback_system.gd")

# ============================================================
# 运行时节点
# ============================================================

var state_chart: StateChart
var csv_registry: CsvDataRegistry
var world_root: Node3D
var arena: Node3D
var projectile_container: Node3D
var enemy_container: Node3D
var feedback_container: Node3D
var ui_root: CanvasLayer
var camera: Camera3D
var camera_target: Node3D
var phantom_camera: PhantomCamera3D
var phantom_camera_host: PhantomCameraHost
var phantom_noise_emitter: PhantomCameraNoiseEmitter3D
var phantom_noise: PhantomCameraNoise3D
var tank: TankController
var turret: TurretController
var ammo_system: AmmoSystem
var fault_system: FaultSystem
var audio_feedback: Node
var combat_feedback: Node3D
var gunner_panel: GunnerPanel
var objective: ObjectiveBase
var exit_area: Area3D
var current_level_root: Node3D
var enemy_state_lamps: Dictionary = {}

# ============================================================
# 运行时状态
# ============================================================

var current_level_index: int = 0

var _runtime_tree_created: bool = false
var _systems_connected: bool = false
var _failure_reason: String = ""
var _victory_reason: String = ""
var _level_ids: Array[String] = []
var _camera_limit_x: float = 18.0
var _camera_limit_z: float = 18.0
var _squad_refresh_timer: float = 0.0

# ============================================================
# 生命周期
# ============================================================

func _ready() -> void:
	_connect_state_chart()


func _process(delta: float) -> void:
	_update_camera()
	_update_enemy_squads(delta)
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
		enemy_state_lamps = csv_registry.make_enemy_state_lamp_map()
		_refresh_level_ids()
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
	if audio_feedback != null:
		audio_feedback.play_event("self_destruct")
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
	if audio_feedback != null:
		audio_feedback.play_event("failure")


func _on_victory_state_entered() -> void:
	if tank != null:
		tank.input_locked = true
	if gunner_panel != null:
		gunner_panel.show_result("胜利: %s" % _victory_reason, Color(0.25, 1.0, 0.35))
	if audio_feedback != null:
		audio_feedback.play_event("victory")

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
	_bind_key("driver_ram", KEY_F)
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
	_bind_key("gunner_function_1", KEY_KP_1)
	_bind_key("gunner_function_2", KEY_KP_2)
	_bind_key("gunner_function_3", KEY_KP_3)
	_bind_key("gunner_function_4", KEY_KP_4)
	_bind_key("gunner_function_5", KEY_KP_5)
	_bind_key("gunner_function_6", KEY_KP_6)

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

	feedback_container = Node3D.new()
	feedback_container.name = "FeedbackContainer"
	world_root.add_child(feedback_container)

	_create_camera_and_light()
	_create_audio_feedback()
	_create_combat_feedback()
	_create_tank_and_systems()
	_create_ui()


func _create_camera_and_light() -> void:
	camera = Camera3D.new()
	camera.name = "MainCamera"
	camera.current = true
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 43.0
	world_root.add_child(camera)

	phantom_camera_host = PhantomCameraHost.new()
	phantom_camera_host.name = "PhantomCameraHost"
	phantom_camera_host.process_priority = 300
	phantom_camera_host.process_physics_priority = 300
	camera.add_child(phantom_camera_host)

	camera_target = Node3D.new()
	camera_target.name = "CameraTarget"
	world_root.add_child(camera_target)

	phantom_camera = PhantomCamera3D.new()
	phantom_camera.name = "TankPhantomCamera3D"
	phantom_camera.top_level = true
	phantom_camera.priority = 10
	phantom_camera.follow_mode = PhantomCamera3D.FollowMode.SIMPLE
	phantom_camera.follow_target = camera_target
	phantom_camera.follow_offset = Vector3(-3.5, 38.0, 24.0)
	phantom_camera.follow_damping = true
	phantom_camera.follow_damping_value = Vector3(0.12, 0.16, 0.12)
	phantom_camera.noise_emitter_layer = 1
	world_root.add_child(phantom_camera)
	phantom_camera.global_position = camera_target.global_position + Vector3(-3.5, 38.0, 24.0)
	phantom_camera.look_at(camera_target.global_position + Vector3(1.5, 0.0, -1.0), Vector3.UP)

	phantom_noise = PhantomCameraNoise3D.new()
	phantom_noise.amplitude = 18.0
	phantom_noise.frequency = 14.0
	phantom_noise.rotational_multiplier_x = 0.35
	phantom_noise.rotational_multiplier_y = 0.25
	phantom_noise.rotational_multiplier_z = 0.08
	phantom_noise.positional_noise = false

	phantom_noise_emitter = PhantomCameraNoiseEmitter3D.new()
	phantom_noise_emitter.name = "PhantomCameraNoiseEmitter3D"
	phantom_noise_emitter.noise = phantom_noise
	phantom_noise_emitter.duration = 0.12
	phantom_noise_emitter.growth_time = 0.02
	phantom_noise_emitter.decay_time = 0.08
	phantom_noise_emitter.noise_emitter_layer = 1
	world_root.add_child(phantom_noise_emitter)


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


func _create_audio_feedback() -> void:
	audio_feedback = AudioFeedbackSystemScript.new()
	audio_feedback.name = "AudioFeedbackSystem"
	add_child(audio_feedback)
	audio_feedback.setup(csv_registry)


func _create_combat_feedback() -> void:
	combat_feedback = CombatFeedbackSystemScript.new()
	combat_feedback.name = "CombatFeedbackSystem"
	feedback_container.add_child(combat_feedback)
	combat_feedback.call("setup", csv_registry)


func _create_ui() -> void:
	ui_root = CanvasLayer.new()
	ui_root.name = "UIRoot"
	add_child(ui_root)

	gunner_panel = GunnerPanel.new()
	gunner_panel.name = "GunnerPanel"
	ui_root.add_child(gunner_panel)
	gunner_panel.setup(tank, turret, ammo_system, fault_system, csv_registry, enemy_container, "到达终点")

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
	tank.ram_started.connect(_on_tank_ram_started)
	tank.ram_hit.connect(_on_tank_ram_hit)
	tank.ram_failed.connect(_on_tank_ram_failed)
	turret.projectile_impacted.connect(_on_projectile_impacted)
	ammo_system.dry_fire.connect(func() -> void: audio_feedback.play_event("dry_fire"))
	ammo_system.fired.connect(func(_slot: AmmoSlot) -> void: audio_feedback.play_event("fire"))
	ammo_system.reload_succeeded.connect(func(_slot: AmmoSlot) -> void: audio_feedback.play_event("reload_success"))
	ammo_system.reload_failed.connect(func() -> void: audio_feedback.play_event("reload_fail"))
	ammo_system.infusion_applied.connect(func(_kind: String) -> void: audio_feedback.play_event("button"))
	gunner_panel.red_self_destruct_pressed.connect(_start_self_destruct)
	gunner_panel.function_button_used.connect(func(_function_id: String) -> void: audio_feedback.play_event("button"))

# ============================================================
# 关卡
# ============================================================

func _load_level(level_index: int) -> bool:
	if _level_ids.is_empty():
		_failure_reason = "level_settings.csv 没有关卡"
		return false
	current_level_index = clampi(level_index, 0, _level_ids.size() - 1)
	_failure_reason = ""
	_victory_reason = ""
	_clear_node(arena)
	_clear_node(projectile_container)
	_clear_node(enemy_container)
	if combat_feedback != null:
		_clear_node(combat_feedback)
	current_level_root = null
	if objective != null:
		objective.queue_free()
		objective = null

	var level_id := _level_ids[current_level_index]
	var level_record := csv_registry.get_row("level_settings", level_id)
	var scene_path := csv_registry.get_string(level_record, "scene_path")
	var level_scene := load(scene_path) as PackedScene
	if level_scene == null:
		_failure_reason = "关卡场景无法加载: %s" % scene_path
		return false
	current_level_root = level_scene.instantiate() as Node3D
	if current_level_root == null or not current_level_root.has_method("get_player_spawn") or not current_level_root.has_method("get_exit_area"):
		_failure_reason = "关卡根节点缺少 LevelRoot: %s" % scene_path
		return false
	arena.add_child(current_level_root)
	_apply_level_settings(level_record)
	_reset_player_state(current_level_root.call("get_player_spawn") as Marker3D)
	_spawn_level_enemies_from_scene()
	_create_objective()
	gunner_panel.objective_label = "%s - 到达终点" % level_id
	gunner_panel.clear_result()
	return true


func _refresh_level_ids() -> void:
	_level_ids.clear()
	for record in csv_registry.get_rows("level_settings"):
		var level_id := csv_registry.get_string(record as Dictionary, "level_id")
		if level_id != "":
			_level_ids.append(level_id)


func _apply_level_settings(level_record: Dictionary) -> void:
	if camera != null:
		camera.size = csv_registry.get_float(level_record, "camera_size", camera.size)
	_camera_limit_x = csv_registry.get_float(level_record, "camera_limit_x", _camera_limit_x)
	_camera_limit_z = csv_registry.get_float(level_record, "camera_limit_z", _camera_limit_z)
	var environment_node: WorldEnvironment = current_level_root.call("get_world_environment") as WorldEnvironment
	if environment_node != null:
		var environment: Environment = environment_node.environment
		if environment == null:
			environment = Environment.new()
			environment_node.environment = environment
		var sky_color := Color(
			csv_registry.get_float(level_record, "sky_color_r", 0.3),
			csv_registry.get_float(level_record, "sky_color_g", 0.4),
			csv_registry.get_float(level_record, "sky_color_b", 0.5)
		)
		environment.sky = null
		environment.background_mode = Environment.BG_COLOR
		environment.background_color = sky_color.darkened(0.72)
		environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		environment.ambient_light_energy = csv_registry.get_float(level_record, "ambient_energy", 0.5)
		environment.fog_enabled = csv_registry.get_bool(level_record, "fog_enabled", false)
		environment.fog_density = csv_registry.get_float(level_record, "fog_density", 0.0)
	var sun: DirectionalLight3D = current_level_root.call("get_sun_light") as DirectionalLight3D
	if sun != null:
		sun.light_energy = csv_registry.get_float(level_record, "sun_energy", sun.light_energy)


func _reset_player_state(spawn_marker: Marker3D) -> void:
	var spawn := Transform3D(Basis.IDENTITY, Vector3(-27.0, 0.0, 27.0))
	if spawn_marker != null:
		spawn = spawn_marker.global_transform
	tank.reset_runtime_state(spawn)
	turret.reset_runtime_state()
	ammo_system.reset_runtime_state()
	fault_system.reset_runtime_state()


func _spawn_level_enemies_from_scene() -> void:
	var spawn_index := 0
	for spawn_data in current_level_root.call("get_enemy_spawns"):
		var enemy_id := str(spawn_data.get("enemy_id", ""))
		var squad_id := str(spawn_data.get("squad_id", "default"))
		var squad_role := str(spawn_data.get("squad_role", "auto"))
		var position: Vector3 = spawn_data.get("position", Vector3.ZERO)
		var rotation_y := float(spawn_data.get("rotation_y", 0.0))
		_spawn_enemy(enemy_id, squad_id, squad_role, spawn_index, position, rotation_y)
		spawn_index += 1
	_update_enemy_squads(0.0, true)


func _spawn_enemy(enemy_id: String, squad_id: String, squad_role: String, spawn_index: int, position: Vector3, rotation_y: float) -> void:
	var enemy: EnemyBase
	match enemy_id:
		"hex_spider":
			enemy = HexSpider.new()
			enemy.name = "HexSpider"
		_:
			enemy = PatrolDrone.new()
			enemy.name = "PatrolDrone"
	var squad_profile := csv_registry.make_squad_ai_profile(squad_id)
	enemy.setup(csv_registry.make_enemy_data(enemy_id), csv_registry.make_enemy_ai_profile(enemy_id), squad_profile, tank, projectile_container, enemy_state_lamps)
	enemy.set_squad_identity(squad_profile.squad_id, _resolve_squad_role(squad_role, squad_profile, spawn_index))
	enemy_container.add_child(enemy)
	enemy.global_position = position
	enemy.rotation.y = rotation_y
	enemy.died.connect(_on_enemy_died)
	enemy.damage_taken.connect(_on_enemy_damage_taken)
	enemy.ai_state_changed.connect(func(state_name: String) -> void: _on_enemy_ai_state_changed(enemy, state_name))


func _resolve_squad_role(role_name: String, squad_profile: SquadAIProfile, spawn_index: int) -> String:
	if role_name in ["front", "flank", "harass"]:
		return role_name
	var weights := {
		"front": squad_profile.role_front_weight,
		"flank": squad_profile.role_flank_weight,
		"harass": squad_profile.role_harass_weight
	}
	var total := 0.0
	for key in weights.keys():
		total += maxf(float(weights[key]), 0.0)
	if total <= 0.0:
		return ["front", "flank", "harass"][spawn_index % 3]
	var seed_value := absf(float(hash("%s:%d:%d" % [squad_profile.squad_id, spawn_index, Time.get_ticks_msec()])))
	var roll := fmod(seed_value, 10000.0) / 10000.0 * total
	for key in weights.keys():
		roll -= maxf(float(weights[key]), 0.0)
		if roll <= 0.0:
			return str(key)
	return "front"


func _update_enemy_squads(delta: float, force_update: bool = false) -> void:
	if enemy_container == null:
		return
	_squad_refresh_timer -= delta
	if _squad_refresh_timer > 0.0 and not force_update:
		return
	_squad_refresh_timer = 0.45

	var groups := {}
	for child in enemy_container.get_children():
		var enemy := child as EnemyBase
		if enemy == null or enemy.blackboard == null or enemy.hp <= 0.0:
			continue
		var squad_id := enemy.blackboard.squad_id
		if not groups.has(squad_id):
			groups[squad_id] = []
		(groups[squad_id] as Array).append(enemy)

	for squad_id in groups.keys():
		var members := groups[squad_id] as Array
		if members.is_empty():
			continue
		var center := Vector3.ZERO
		var memory_position := Vector3.ZERO
		var memory_found := false
		var memory_timer := 0.0
		for member in members:
			var enemy := member as EnemyBase
			center += enemy.global_position
			if enemy.blackboard.target_visible or enemy.blackboard.memory_timer > memory_timer:
				memory_position = enemy.blackboard.last_seen_position
				memory_timer = enemy.blackboard.memory_timer
				memory_found = memory_timer > 0.0
		center /= float(members.size())
		for member in members:
			var enemy := member as EnemyBase
			enemy.blackboard.squad_center = center
			enemy.blackboard.squad_member_count = members.size()
			if memory_found and enemy.squad_profile != null:
				var share_radius := enemy.squad_profile.member_memory_share_radius
				if enemy.global_position.distance_to(memory_position) <= share_radius:
					enemy.blackboard.memory_timer = maxf(enemy.blackboard.memory_timer, memory_timer * 0.75)
					enemy.blackboard.last_seen_position = memory_position


func _create_objective() -> void:
	exit_area = current_level_root.call("get_exit_area") as Area3D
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
	if absf(tank.global_position.x) > 48.0 or absf(tank.global_position.z) > 48.0:
		_fail("离开关卡边界")


func _read_global_debug_inputs() -> void:
	if Input.is_action_just_pressed("debug_restart"):
		_send_state_event(&"restart")
	if Input.is_action_just_pressed("debug_next_level"):
		current_level_index = (current_level_index + 1) % max(_level_ids.size(), 1)
		_send_state_event(&"next_level")

# ============================================================
# 摄像机
# ============================================================

func _update_camera() -> void:
	if camera == null or tank == null:
		return
	var target := tank.global_position
	target.x = clampf(target.x, -_camera_limit_x, _camera_limit_x)
	target.z = clampf(target.z, -_camera_limit_z, _camera_limit_z)
	if camera_target != null:
		camera_target.global_position = target
	if phantom_camera != null:
		return
	camera.global_position = target + Vector3(-3.5, 38.0, 24.0)
	camera.look_at(target + Vector3(1.5, 0.0, -1.0), Vector3.UP)


func _emit_camera_shake(amplitude: float, duration: float = 0.12) -> void:
	if phantom_noise == null or phantom_noise_emitter == null:
		return
	phantom_noise.amplitude = amplitude
	phantom_noise_emitter.duration = duration
	phantom_noise_emitter.decay_time = maxf(duration * 0.65, 0.04)
	phantom_noise_emitter.emit()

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
	_emit_camera_shake(clampf(power * 32.0, 6.0, 42.0), 0.10)


func _on_tank_ram_started() -> void:
	_emit_camera_shake(16.0, 0.10)
	if audio_feedback != null:
		audio_feedback.play_event("ram")
	if gunner_panel != null:
		gunner_panel.show_event("冲撞启动", Color(1.0, 0.62, 0.12), 0.85)


func _on_tank_ram_hit(enemy: EnemyBase, damage: float) -> void:
	_emit_camera_shake(36.0, 0.16)
	if audio_feedback != null:
		audio_feedback.play_event("hit")
	if gunner_panel != null:
		gunner_panel.show_event("冲撞命中: %s -%d" % [_get_hit_target_label(enemy), roundi(damage)], Color(1.0, 0.36, 0.08), 1.0)


func _on_tank_ram_failed(reason: String) -> void:
	if audio_feedback != null:
		audio_feedback.play_event("dry_fire")
	if gunner_panel != null:
		gunner_panel.show_event(reason, Color(1.0, 0.52, 0.08), 0.8)


func _on_projectile_impacted(ammo_type: String, _infusion: String, _hit_position: Vector3, _blast_radius: float, hit_target: Object) -> void:
	if gunner_panel == null:
		return
	_emit_camera_shake(18.0 if ammo_type != "he" else 30.0, 0.12 if ammo_type != "he" else 0.18)
	var target_label := _get_hit_target_label(hit_target)
	var ammo_label := _get_ammo_label(ammo_type)
	var color := Color(1.0, 0.72, 0.16)
	if ammo_type == "he":
		color = Color(1.0, 0.38, 0.1)
	elif ammo_type == "shotgun":
		color = Color(1.0, 0.86, 0.28)
	gunner_panel.show_event("命中: %s %s" % [target_label, ammo_label], color, 1.15)
	if audio_feedback != null:
		audio_feedback.play_event("explosion" if ammo_type == "he" else "hit")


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


func _on_enemy_died(enemy: EnemyBase) -> void:
	tank.energy = clampf(tank.energy + 8.0, 0.0, tank.balance_data.energy_max)
	if audio_feedback != null:
		audio_feedback.play_event("enemy_destroyed")
	if gunner_panel != null:
		gunner_panel.show_event("目标击毁: %s" % _get_hit_target_label(enemy), Color(1.0, 0.45, 0.08), 1.0)


func _on_enemy_damage_taken(enemy: EnemyBase, amount: float, hp_before: float, hp_after: float, infusion: String) -> void:
	if combat_feedback != null:
		combat_feedback.call("show_enemy_damage", enemy, amount, hp_before, hp_after, infusion)
	if gunner_panel != null:
		gunner_panel.show_event("%s -%d HP %.0f" % [_get_hit_target_label(enemy), roundi(amount), hp_after], Color(1.0, 0.34, 0.08), 1.0)


func _on_enemy_ai_state_changed(enemy: EnemyBase, state_name: String) -> void:
	if enemy == null or not _is_state_active("Running"):
		return
	var state_id := state_name.to_lower()
	match state_id:
		"tracking", "approach":
			_play_enemy_state_feedback("enemy_alert", "敌人锁定: %s" % _get_hit_target_label(enemy), Color(1.0, 0.18, 0.08))
		"flank":
			_play_enemy_state_feedback("enemy_alert", "敌人绕侧: %s" % _get_hit_target_label(enemy), Color(1.0, 0.42, 0.08))
		"suppress", "attack", "pounce":
			_play_enemy_state_feedback("enemy_attack_warning", "攻击预警: %s" % _get_hit_target_label(enemy), Color(1.0, 0.08, 0.02))
		"retreat":
			_play_enemy_state_feedback("enemy_retreat", "敌人撤退: %s" % _get_hit_target_label(enemy), Color(0.25, 0.68, 1.0))
		"lost":
			_play_enemy_state_feedback("enemy_lost", "目标丢失", Color(0.68, 0.72, 0.78), false)


func _play_enemy_state_feedback(audio_id: String, text: String, color: Color, show_ui: bool = true) -> void:
	if audio_feedback != null:
		audio_feedback.play_event(audio_id)
	if show_ui and gunner_panel != null:
		gunner_panel.show_event(text, color, 0.9)


func _on_objective_completed(reason: String) -> void:
	_victory(reason)


func _on_objective_failed(reason: String) -> void:
	_fail(reason)
