## EnemyBase - 敌人通用基类
## 负责: 血量、状态效果、死亡、火控签名和基础占位体
## 路径: res://scripts/actors/enemy_base.gd
class_name EnemyBase
extends CharacterBody3D

# ============================================================
# 信号
# ============================================================

## 敌人死亡时发出，目标系统和 GameDirector 用它刷新目标
signal died(enemy: EnemyBase)

## 敌人受击时发出，反馈系统显示伤害、血条和命中状态
signal damage_taken(enemy: EnemyBase, amount: float, hp_before: float, hp_after: float, infusion: String)

## AI 状态变化时发出，调试和后续表现系统可以读取当前分层状态
signal ai_state_changed(state_name: String)

# ============================================================
# 配置参数
# ============================================================

## 敌人数值资源
@export var data: EnemyData

# ============================================================
# 运行时
# ============================================================

## 当前血量
var hp: float = 1.0

## 坦克引用，敌人 AI 追击和攻击它
var tank: TankController

## 敌方炮弹容器
var projectile_container: Node3D

## 电磁灌注造成的停摆时间
var stun_timer: float = 0.0

## 燃烧灌注造成的持续伤害时间
var burn_timer: float = 0.0

## 燃烧灌注造成的减速时间
var fire_slow_timer: float = 0.0

## 敌人自己的 Godot State Charts 状态图
var ai_chart: StateChart

var _burn_tick_accum: float = 0.0
var _ai_states: Dictionary = {}
var _ai_state_name: String = ""

# ============================================================
# 生命周期
# ============================================================

func _ready() -> void:
	add_to_group("enemies")
	if data != null:
		hp = data.hp
	_build_runtime_nodes()
	_build_ai_state_chart()


func _physics_process(delta: float) -> void:
	_update_status_effects(delta)
	if hp <= 0.0:
		return
	if stun_timer > 0.0:
		if not _is_ai_state_active("Disabled"):
			_send_ai_event(&"disabled")
		velocity = Vector3.ZERO
		move_and_slide()
		return
	if _is_ai_state_active("Disabled"):
		_send_ai_event(&"recovered")
	_enemy_process(delta)


# ============================================================
# 初始化
# ============================================================

func setup(enemy_data: EnemyData, tank_ref: TankController, projectile_root: Node3D) -> void:
	data = enemy_data
	tank = tank_ref
	projectile_container = projectile_root
	hp = data.hp


func _build_runtime_nodes() -> void:
	if not has_node("Visual"):
		ProceduralVisuals.add_box(self, "Visual", Vector3(1.2, 0.7, 1.2), Vector3(0.0, 0.45, 0.0), Color(0.65, 0.14, 0.12))
	if not has_node("CollisionShape3D"):
		ProceduralVisuals.add_box_collision(self, "CollisionShape3D", Vector3(1.2, 0.8, 1.2), Vector3(0.0, 0.45, 0.0))


func _build_ai_state_chart() -> void:
	if ai_chart != null:
		return
	_ai_states.clear()
	ai_chart = StateChart.new()
	ai_chart.name = "EnemyStateChart"
	ai_chart.warn_on_sending_unknown_events = false

	var root := _make_compound_state("Root")
	var alive := _make_compound_state("Alive")
	var assess := _make_atomic_state("Assess")
	var search := _make_atomic_state("Search")
	var engage := _make_compound_state("Engage")
	var move := _make_atomic_state("Move")
	var attack := _make_atomic_state("Attack")
	var recover := _make_atomic_state("Recover")
	var disabled := _make_atomic_state("Disabled")
	var dead := _make_atomic_state("Dead")

	ai_chart.add_child(root)
	root.add_child(alive)
	root.add_child(dead)
	alive.add_child(assess)
	alive.add_child(search)
	alive.add_child(engage)
	alive.add_child(disabled)
	engage.add_child(move)
	engage.add_child(attack)
	engage.add_child(recover)

	root.initial_state = root.get_path_to(alive)
	alive.initial_state = alive.get_path_to(assess)
	engage.initial_state = engage.get_path_to(move)

	_add_ai_transition(alive, &"died", dead)
	_add_ai_transition(assess, &"target_seen", engage)
	_add_ai_transition(assess, &"target_lost", search)
	_add_ai_transition(search, &"target_seen", engage)
	_add_ai_transition(engage, &"target_lost", search)
	_add_ai_transition(alive, &"disabled", disabled)
	_add_ai_transition(disabled, &"recovered", assess)
	_add_ai_transition(move, &"attack_ready", attack)
	_add_ai_transition(attack, &"attack_done", recover)
	_add_ai_transition(recover, &"recover_done", move)

	add_child(ai_chart)


func _make_compound_state(state_name: String) -> CompoundState:
	var state := CompoundState.new()
	state.name = state_name
	_register_ai_state(state)
	return state


func _make_atomic_state(state_name: String) -> AtomicState:
	var state := AtomicState.new()
	state.name = state_name
	_register_ai_state(state)
	return state


func _register_ai_state(state: StateChartState) -> void:
	_ai_states[state.name] = state
	state.state_entered.connect(func() -> void:
		_ai_state_name = state.name
		emit_signal("ai_state_changed", _ai_state_name)
	)


func _add_ai_transition(source: StateChartState, event_name: StringName, target: StateChartState) -> void:
	var transition := Transition.new()
	transition.name = "%sTo%s" % [str(event_name).to_pascal_case(), target.name]
	transition.event = event_name
	source.add_child(transition)
	transition.to = transition.get_path_to(target)


# ============================================================
# AI
# ============================================================

## 子类覆写这个函数实现具体行为
func _enemy_process(_delta: float) -> void:
	pass


func _is_ai_state_active(state_name: String) -> bool:
	var state := _ai_states.get(state_name, null) as StateChartState
	return state != null and state.active


func _send_ai_event(event_name: StringName) -> void:
	if ai_chart == null or not ai_chart.is_node_ready():
		return
	ai_chart.send_event(event_name)


func _face_tank() -> void:
	if tank == null:
		return
	var flat_target := Vector3(tank.global_position.x, global_position.y, tank.global_position.z)
	if global_position.distance_squared_to(flat_target) > 0.01:
		look_at(flat_target, Vector3.UP)


func _move_flat(direction: Vector3, move_speed: float) -> void:
	var flat_direction := Vector3(direction.x, 0.0, direction.z).normalized()
	velocity = flat_direction * move_speed
	velocity.y = 0.0
	move_and_slide()


# ============================================================
# 伤害和状态
# ============================================================

## Projectile 命中敌人时调用
func take_damage(amount: float, infusion: String = "none", _source: Node = null) -> void:
	if hp <= 0.0:
		return
	var hp_before := hp
	var real_damage := minf(amount, hp)
	hp = maxf(hp - real_damage, 0.0)
	if infusion == "electro":
		stun_timer = maxf(stun_timer, 1.4)
	elif infusion == "fire":
		burn_timer = maxf(burn_timer, 4.0)
		fire_slow_timer = maxf(fire_slow_timer, 4.0)
	_flash_hit()
	emit_signal("damage_taken", self, real_damage, hp_before, hp, infusion)
	if hp <= 0.0:
		_die()


func _update_status_effects(delta: float) -> void:
	if stun_timer > 0.0:
		stun_timer = maxf(stun_timer - delta, 0.0)

	if fire_slow_timer > 0.0:
		fire_slow_timer = maxf(fire_slow_timer - delta, 0.0)

	if burn_timer > 0.0:
		burn_timer = maxf(burn_timer - delta, 0.0)
		_burn_tick_accum += delta
		if _burn_tick_accum >= 0.25:
			_burn_tick_accum = 0.0
			hp = maxf(hp - 6.0 * 0.25, 0.0)
			if hp <= 0.0:
				_die()


func _die() -> void:
	_send_ai_event(&"died")
	_spawn_death_debris()
	emit_signal("died", self)
	queue_free()


func _flash_hit() -> void:
	var visual := get_node_or_null("Visual")
	if visual == null:
		return
	var restore_items: Array[Dictionary] = []
	for child in visual.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := child as MeshInstance3D
		var material := mesh_instance.material_override as StandardMaterial3D
		if material == null:
			continue
		var original := material
		var flash_material := material.duplicate() as StandardMaterial3D
		flash_material.albedo_color = Color(1.0, 0.18, 0.08)
		mesh_instance.material_override = flash_material
		restore_items.append({"mesh": mesh_instance, "material": original})
	await get_tree().create_timer(data.hit_flash_time if data != null else 0.12).timeout
	for item in restore_items:
		var mesh := item["mesh"] as MeshInstance3D
		if is_instance_valid(mesh):
			mesh.material_override = item["material"]


func _spawn_death_debris() -> void:
	if get_parent() == null:
		return
	var debris := Node3D.new()
	debris.name = "%sDebris" % name
	debris.global_position = global_position
	get_parent().add_child(debris)
	var color := Color(0.25, 0.08, 0.06)
	for index in range(4):
		var piece := ProceduralVisuals.add_box(debris, "Piece%d" % index, Vector3(0.32, 0.18, 0.42), Vector3(randf_range(-0.45, 0.45), 0.18, randf_range(-0.45, 0.45)), color)
		piece.rotation_degrees = Vector3(randf_range(-18.0, 18.0), randf_range(0.0, 180.0), randf_range(-18.0, 18.0))
	var tween := debris.create_tween()
	tween.tween_interval(data.death_debris_time if data != null else 0.8)
	tween.tween_callback(debris.queue_free)


func _effective_move_speed() -> float:
	var multiplier := 0.65 if fire_slow_timer > 0.0 else 1.0
	return data.move_speed * multiplier


# ============================================================
# 火控接口
# ============================================================

## 火控舷窗读取的红点信息
func get_fire_control_signature() -> Dictionary:
	return {
		"kind": "enemy",
		"size_bias": data.fire_control_size_bias if data != null else 1.0,
		"threat": data.threat if data != null else 1.0,
		"attached": false,
		"hp_ratio": hp / maxf(data.hp, 0.01) if data != null else 1.0,
		"ai_state": _ai_state_name
	}
