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

## 敌人 AI 配置，全部来自 enemy_ai.csv
var ai_profile: EnemyAIProfile

## 小队配置，全部来自 squad_ai.csv
var squad_profile: SquadAIProfile

## 状态灯配置查找表，全部来自 enemy_state_lamps.csv
var state_lamp_lookup: Dictionary = {}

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

## 运行时黑板，集中保存感知、记忆、受击、卡住和战术
var blackboard := EnemyBlackboard.new()

## 随机权重决策脑，定期向状态图发送战术事件
var decision_brain := EnemyDecisionBrain.new()

var _burn_tick_accum: float = 0.0
var _ai_states: Dictionary = {}
var _ai_state_name: String = ""
var _last_tactic_name: String = ""
var _last_sense_name: String = ""
var _last_status_name: String = ""
var _state_lamp: MeshInstance3D
var _state_lamp_material: StandardMaterial3D
var _lamp_timer: float = 0.0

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
	_update_state_lamp(delta)
	if hp <= 0.0:
		return
	_update_ai_layers(delta)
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

func setup(enemy_data: EnemyData, ai_profile_data: EnemyAIProfile, squad_profile_data: SquadAIProfile, tank_ref: TankController, projectile_root: Node3D, lamp_lookup_data: Dictionary = {}) -> void:
	data = enemy_data
	ai_profile = ai_profile_data
	squad_profile = squad_profile_data
	state_lamp_lookup = lamp_lookup_data
	tank = tank_ref
	projectile_container = projectile_root
	hp = data.hp
	decision_brain.setup(hash("%s:%d" % [data.id, get_instance_id()]))


## GameDirector 在生成敌人后写入小队身份，AI 黑板用它做编队和记忆共享
func set_squad_identity(squad_id: String, squad_role: String) -> void:
	blackboard.squad_id = squad_id
	blackboard.squad_role = squad_role


func _build_runtime_nodes() -> void:
	if not has_node("Visual"):
		ProceduralVisuals.add_box(self, "Visual", Vector3(1.2, 0.7, 1.2), Vector3(0.0, 0.45, 0.0), Color(0.65, 0.14, 0.12))
	if not has_node("CollisionShape3D"):
		ProceduralVisuals.add_box_collision(self, "CollisionShape3D", Vector3(1.2, 0.8, 1.2), Vector3(0.0, 0.45, 0.0))
	_build_state_lamp()


func _build_state_lamp() -> void:
	if has_node("StateLamp"):
		_state_lamp = get_node("StateLamp") as MeshInstance3D
		_state_lamp_material = _state_lamp.material_override as StandardMaterial3D
		return
	_state_lamp = ProceduralVisuals.add_cylinder(self, "StateLamp", 0.14, 0.08, Vector3(0.0, 1.05, -0.32), Color(0.25, 0.55, 0.45), 12)
	_state_lamp_material = StandardMaterial3D.new()
	_state_lamp_material.albedo_color = Color(0.25, 0.55, 0.45)
	_state_lamp_material.emission_enabled = true
	_state_lamp_material.emission = Color(0.25, 0.55, 0.45)
	_state_lamp_material.emission_energy_multiplier = 0.7
	_state_lamp.material_override = _state_lamp_material


func _build_ai_state_chart() -> void:
	if ai_chart != null:
		return
	_ai_states.clear()
	ai_chart = StateChart.new()
	ai_chart.name = "EnemyStateChart"
	ai_chart.warn_on_sending_unknown_events = false

	var root := _make_compound_state("Root")
	var alive := _make_compound_state("Alive")
	var active := _make_parallel_state("Active")
	var sense_layer := _make_compound_state("SenseLayer")
	var unaware := _make_atomic_state("Unaware")
	var suspicious := _make_atomic_state("Suspicious")
	var tracking := _make_atomic_state("Tracking")
	var lost := _make_atomic_state("Lost")
	var tactic_layer := _make_compound_state("TacticLayer")
	var patrol := _make_atomic_state("Patrol")
	var search := _make_atomic_state("Search")
	var approach := _make_atomic_state("Approach")
	var flank := _make_atomic_state("Flank")
	var suppress := _make_atomic_state("Suppress")
	var attack := _make_atomic_state("Attack")
	var pounce := _make_atomic_state("Pounce")
	var retreat := _make_atomic_state("Retreat")
	var regroup := _make_atomic_state("Regroup")
	var recover := _make_atomic_state("Recover")
	var unstuck := _make_atomic_state("Unstuck")
	var status_layer := _make_compound_state("StatusLayer")
	var normal := _make_atomic_state("Normal")
	var burning := _make_atomic_state("Burning")
	var electro := _make_atomic_state("Electro")
	var disabled := _make_atomic_state("Disabled")
	var dead := _make_atomic_state("Dead")

	ai_chart.add_child(root)
	root.add_child(alive)
	root.add_child(dead)
	alive.add_child(active)
	alive.add_child(disabled)
	active.add_child(sense_layer)
	active.add_child(tactic_layer)
	active.add_child(status_layer)
	sense_layer.add_child(unaware)
	sense_layer.add_child(suspicious)
	sense_layer.add_child(tracking)
	sense_layer.add_child(lost)
	tactic_layer.add_child(patrol)
	tactic_layer.add_child(search)
	tactic_layer.add_child(approach)
	tactic_layer.add_child(flank)
	tactic_layer.add_child(suppress)
	tactic_layer.add_child(attack)
	tactic_layer.add_child(pounce)
	tactic_layer.add_child(retreat)
	tactic_layer.add_child(regroup)
	tactic_layer.add_child(recover)
	tactic_layer.add_child(unstuck)
	status_layer.add_child(normal)
	status_layer.add_child(burning)
	status_layer.add_child(electro)

	root.initial_state = root.get_path_to(alive)
	alive.initial_state = alive.get_path_to(active)
	sense_layer.initial_state = sense_layer.get_path_to(unaware)
	tactic_layer.initial_state = tactic_layer.get_path_to(patrol)
	status_layer.initial_state = status_layer.get_path_to(normal)

	_add_ai_transition(alive, &"died", dead)
	_add_ai_transition(alive, &"disabled", disabled)
	_add_ai_transition(disabled, &"recovered", active)
	_add_ai_transition(sense_layer, &"sense_unaware", unaware)
	_add_ai_transition(sense_layer, &"sense_suspicious", suspicious)
	_add_ai_transition(sense_layer, &"sense_tracking", tracking)
	_add_ai_transition(sense_layer, &"sense_lost", lost)
	_add_ai_transition(tactic_layer, &"tactic_patrol", patrol)
	_add_ai_transition(tactic_layer, &"tactic_search", search)
	_add_ai_transition(tactic_layer, &"tactic_approach", approach)
	_add_ai_transition(tactic_layer, &"tactic_flank", flank)
	_add_ai_transition(tactic_layer, &"tactic_suppress", suppress)
	_add_ai_transition(tactic_layer, &"tactic_attack", attack)
	_add_ai_transition(tactic_layer, &"tactic_pounce", pounce)
	_add_ai_transition(tactic_layer, &"tactic_retreat", retreat)
	_add_ai_transition(tactic_layer, &"tactic_regroup", regroup)
	_add_ai_transition(tactic_layer, &"tactic_recover", recover)
	_add_ai_transition(tactic_layer, &"tactic_unstuck", unstuck)
	_add_ai_transition(status_layer, &"status_normal", normal)
	_add_ai_transition(status_layer, &"status_burning", burning)
	_add_ai_transition(status_layer, &"status_electro", electro)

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


func _make_parallel_state(state_name: String) -> ParallelState:
	var state := ParallelState.new()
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


func _update_ai_layers(delta: float) -> void:
	if ai_profile == null or blackboard == null or decision_brain == null:
		return
	blackboard.update(self, tank, ai_profile, delta)
	_send_sense_event()
	_send_status_event()
	var tactic := decision_brain.update(ai_profile, squad_profile, blackboard, delta)
	_send_ai_event(StringName("tactic_%s" % tactic))
	if tactic != _last_tactic_name:
		_last_tactic_name = tactic
		_ai_state_name = tactic
		emit_signal("ai_state_changed", tactic)


func _update_state_lamp(delta: float) -> void:
	if _state_lamp == null or _state_lamp_material == null:
		return
	_lamp_timer += delta
	var lamp_id := _get_current_lamp_id()
	var lamp_data := state_lamp_lookup.get(lamp_id, state_lamp_lookup.get("idle", null)) as EnemyStateLampData
	if lamp_data == null:
		return
	var blink := 1.0
	if lamp_data.blink_speed > 0.0:
		blink = 0.42 + 0.58 * absf(sin(_lamp_timer * lamp_data.blink_speed * TAU))
	var color := lamp_data.color * blink
	_state_lamp_material.albedo_color = color
	_state_lamp_material.emission = lamp_data.color
	_state_lamp_material.emission_energy_multiplier = lamp_data.emission * blink
	_state_lamp.scale = Vector3.ONE * lerpf(0.78, 1.18, blink)


func _get_current_lamp_id() -> String:
	if hp <= 0.0:
		return "dead"
	if stun_timer > 0.0:
		return "disabled"
	if blackboard == null or blackboard.lamp_state == "":
		return "idle"
	return blackboard.lamp_state


func _send_sense_event() -> void:
	var next_sense := "lost"
	if blackboard.target_visible:
		next_sense = "tracking"
	elif blackboard.memory_timer > 0.0:
		next_sense = "suspicious"
	else:
		next_sense = "lost"
	if next_sense == _last_sense_name:
		return
	_last_sense_name = next_sense
	_send_ai_event(StringName("sense_%s" % next_sense))


func _send_status_event() -> void:
	var next_status := "normal"
	if stun_timer > 0.0:
		next_status = "electro"
	elif burn_timer > 0.0:
		next_status = "burning"
	if next_status == _last_status_name:
		return
	_last_status_name = next_status
	_send_ai_event(StringName("status_%s" % next_status))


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
func take_damage(amount: float, infusion: String = "none", source: Node = null) -> void:
	if hp <= 0.0:
		return
	var hp_before := hp
	var real_damage := minf(amount, hp)
	hp = maxf(hp - real_damage, 0.0)
	blackboard.register_damage(self, source)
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
		"ai_state": _ai_state_name,
		"lamp_state": _get_current_lamp_id(),
		"squad_id": blackboard.squad_id,
		"squad_role": blackboard.squad_role
	}
