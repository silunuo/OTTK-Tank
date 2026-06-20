## TankController - 处理坦克驾驶、生存和运行状态
## 负责: 输入、移动、漂移、碰撞、热量、稳定度、血量、能量和占位车体
## 场景结构（运行时生成）:
##   Tank (CharacterBody3D) <- 挂此脚本
##   ├── BodyVisual (Node3D)
##   ├── TurretPivot (Node3D)
##   ├── CollisionShape3D
##   └── HitboxArea (Area3D)
## 路径: res://scripts/actors/tank_controller.gd
class_name TankController
extends CharacterBody3D

# ============================================================
# 信号
# ============================================================

## 血量变化时发出，UI 和失败判定会监听
signal hp_changed(current_hp: float, max_hp: float)

## 运行状态变化时发出，UI 和调试面板用它刷新
signal stats_changed()

## 血量归零时发出，GameDirector 负责切失败状态
signal destroyed(reason: String)

## 发生明显碰撞时发出，炮手 UI 用它制造抖动
signal impact_event(power: float)

## 坦克受到伤害时发出，故障系统用它计算故障概率
signal damage_taken(amount: float, source_tag: String)

## 车手启动冲撞时发出，UI 和音频系统用它给反馈
signal ram_started()

## 冲撞命中敌人时发出，GameDirector 用它显示命中提示
signal ram_hit(enemy: EnemyBase, damage: float)

## 冲撞没有成功启动时发出，UI 用它提示原因
signal ram_failed(reason: String)

# ============================================================
# 配置参数
# ============================================================

## 坦克平衡数据，由 CsvDataRegistry 从 CSV 生成
var balance_data: TankBalanceData

# ============================================================
# 运行时
# ============================================================

## 当前沿车体前向的速度，单位为米/秒
var current_speed: float = 0.0

## 当前转向输入，左为 -1，右为 1
var turn_input: float = 0.0

## 高速急转并按住漂移键时为 true
var drift_active: bool = false

## 冲撞期间为 true，车体会强制前冲并对敌人结算伤害
var ram_active: bool = false

## 炮塔和装填共用的稳定度，范围 0 到 100
var stability: float = 100.0

## 引擎热量，范围 0 到 100
var engine_heat: float = 0.0

## 炮管热量，范围 0 到 100
var cannon_heat: float = 0.0

## 最近一次碰撞强度，短时间影响装填和火控
var recent_impact_power: float = 0.0

## 当前血量
var hp: float = 220.0

## 车手灌注共用能量
var energy: float = 100.0

## 输入锁定用于自爆、失败和暂停
var input_locked: bool = false

## 功能按钮造成的临时动力倍率
var movement_power_multiplier: float = 1.0

## 故障系统提供的最高速度倍率
var fault_speed_multiplier: float = 1.0

## 故障系统提供的加速度倍率
var fault_acceleration_multiplier: float = 1.0

## 故障系统提供的能量恢复倍率
var fault_energy_regen_multiplier: float = 1.0

var _recoil_velocity: Vector3 = Vector3.ZERO
var _recent_impact_timer: float = 0.0
var _recent_recoil_timer: float = 0.0
var _slow_timer: float = 0.0
var _ram_timer: float = 0.0
var _ram_cooldown_timer: float = 0.0
var _ram_recovery_timer: float = 0.0
var _collision_damage_timer: float = 0.0
var _ram_has_hit: bool = false
var _ram_hit_targets: Dictionary = {}

# ============================================================
# 生命周期
# ============================================================

func _ready() -> void:
	if balance_data == null:
		push_error("TankController 缺少 CSV 生成的 TankBalanceData")
		balance_data = TankBalanceData.new()
	hp = balance_data.tank_hp_max
	energy = balance_data.energy_max
	_build_runtime_nodes()
	emit_signal("hp_changed", hp, balance_data.tank_hp_max)


func _physics_process(delta: float) -> void:
	if input_locked:
		_apply_locked_motion(delta)
		return

	_read_driver_input()
	_update_speed(delta)
	_update_turn(delta)
	_update_heat_energy_and_stability(delta)
	_apply_motion(delta)
	_update_timers(delta)
	emit_signal("stats_changed")


# ============================================================
# 节点搭建
# ============================================================

func _build_runtime_nodes() -> void:
	if not has_node("BodyVisual"):
		var body_visual := Node3D.new()
		body_visual.name = "BodyVisual"
		add_child(body_visual)

		ProceduralVisuals.add_box(body_visual, "Hull", Vector3(2.6, 0.8, 3.6), Vector3(0.0, 0.6, 0.0), Color(0.22, 0.36, 0.25))
		ProceduralVisuals.add_box(body_visual, "LeftTrack", Vector3(0.45, 0.55, 3.9), Vector3(-1.55, 0.42, 0.0), Color(0.08, 0.09, 0.08))
		ProceduralVisuals.add_box(body_visual, "RightTrack", Vector3(0.45, 0.55, 3.9), Vector3(1.55, 0.42, 0.0), Color(0.08, 0.09, 0.08))
		ProceduralVisuals.add_box(body_visual, "FrontMark", Vector3(1.2, 0.1, 0.16), Vector3(0.0, 1.05, -1.85), Color(0.8, 0.88, 0.72))

	if not has_node("TurretPivot"):
		var turret_pivot := Node3D.new()
		turret_pivot.name = "TurretPivot"
		turret_pivot.position = Vector3(0.0, 1.12, -0.18)
		add_child(turret_pivot)

	if not has_node("CollisionShape3D"):
		ProceduralVisuals.add_box_collision(self, "CollisionShape3D", Vector3(3.2, 1.1, 4.05), Vector3(0.0, 0.58, 0.0))

	if not has_node("HitboxArea"):
		var hitbox := Area3D.new()
		hitbox.name = "HitboxArea"
		add_child(hitbox)
		ProceduralVisuals.add_box_collision(hitbox, "CollisionShape3D", Vector3(3.35, 1.2, 4.2), Vector3(0.0, 0.62, 0.0))


# ============================================================
# 输入和移动
# ============================================================

func _read_driver_input() -> void:
	var forward_input := Input.get_action_strength("driver_move_forward") - Input.get_action_strength("driver_move_backward")
	turn_input = Input.get_action_strength("driver_turn_right") - Input.get_action_strength("driver_turn_left")
	if Input.is_action_just_pressed("driver_ram"):
		_try_start_ram()
	if ram_active:
		forward_input = maxf(forward_input, 1.0)

	var speed_norm := absf(current_speed) / balance_data.max_speed
	var turn_abs := absf(turn_input)
	drift_active = speed_norm >= balance_data.drift_speed_threshold \
		and turn_abs >= balance_data.drift_turn_threshold \
		and Input.is_action_pressed("driver_drift_modifier")

	if Input.is_action_pressed("driver_brake"):
		current_speed = move_toward(current_speed, 0.0, balance_data.brake_force * get_physics_process_delta_time())
	else:
		_apply_throttle(forward_input, get_physics_process_delta_time())


func _apply_throttle(forward_input: float, delta: float) -> void:
	var ram_multiplier := balance_data.ram_speed_multiplier if ram_active else 1.0
	var power_multiplier := movement_power_multiplier * fault_speed_multiplier * ram_multiplier
	var acceleration_multiplier := movement_power_multiplier * fault_acceleration_multiplier * (1.25 if ram_active else 1.0)
	if _ram_recovery_timer > 0.0:
		acceleration_multiplier *= 0.35
	var max_forward := balance_data.max_speed * power_multiplier
	var max_reverse := balance_data.reverse_speed * power_multiplier
	if forward_input > 0.0:
		current_speed = move_toward(current_speed, max_forward * forward_input, balance_data.acceleration * acceleration_multiplier * delta)
	elif forward_input < 0.0:
		current_speed = move_toward(current_speed, max_reverse * forward_input, balance_data.acceleration * acceleration_multiplier * delta)
	else:
		current_speed = move_toward(current_speed, 0.0, balance_data.brake_force * 0.35 * delta)


func _update_speed(delta: float) -> void:
	_recoil_velocity = _recoil_velocity.move_toward(Vector3.ZERO, 12.0 * delta)


func _update_turn(delta: float) -> void:
	var rate := deg_to_rad(balance_data.turn_rate_deg)
	if drift_active:
		rate *= 1.0 + balance_data.drift_turn_rate_bonus

	var speed_factor := clampf(absf(current_speed) / maxf(balance_data.max_speed, 0.01), 0.15, 1.0)
	rotation.y -= turn_input * rate * speed_factor * delta


func _apply_motion(_delta: float) -> void:
	var forward := -global_transform.basis.z.normalized()
	velocity = forward * current_speed + _recoil_velocity
	velocity.y = 0.0
	move_and_slide()
	_handle_slide_collisions()


func _apply_locked_motion(delta: float) -> void:
	current_speed = move_toward(current_speed, 0.0, balance_data.brake_force * delta)
	_recoil_velocity = _recoil_velocity.move_toward(Vector3.ZERO, 14.0 * delta)
	_apply_motion(delta)
	_update_timers(delta)


func _handle_slide_collisions() -> void:
	for index in range(get_slide_collision_count()):
		var collision := get_slide_collision(index)
		if collision == null:
			continue
		var raw_speed := maxf(absf(current_speed), velocity.length())
		var power := clampf(raw_speed / maxf(balance_data.max_speed, 0.01), 0.0, 1.2)
		if power < 0.18:
			continue
		recent_impact_power = maxf(recent_impact_power, power)
		_recent_impact_timer = 0.35
		if ram_active:
			var enemy := _resolve_enemy_from_collider(collision.get_collider())
			if enemy != null:
				_apply_ram_hit(enemy, power)
				emit_signal("impact_event", power)
				continue
		_apply_collision_damage(power)
		emit_signal("impact_event", power)


func _try_start_ram() -> void:
	if ram_active:
		return
	if _ram_cooldown_timer > 0.0:
		emit_signal("ram_failed", "冲撞冷却中")
		return
	if not spend_energy(balance_data.ram_energy_cost):
		emit_signal("ram_failed", "能量不足")
		return
	ram_active = true
	_ram_timer = balance_data.ram_duration
	_ram_cooldown_timer = balance_data.ram_cooldown
	_ram_recovery_timer = 0.0
	_ram_has_hit = false
	_ram_hit_targets.clear()
	current_speed = maxf(current_speed, balance_data.max_speed * 0.58)
	stability = clampf(stability - balance_data.ram_stability_cost, 0.0, 100.0)
	emit_signal("ram_started")
	emit_signal("stats_changed")


func _apply_collision_damage(power: float) -> void:
	if _collision_damage_timer > 0.0:
		return
	if power < balance_data.collision_damage_threshold:
		return
	var ratio := clampf((power - balance_data.collision_damage_threshold) / maxf(1.0 - balance_data.collision_damage_threshold, 0.01), 0.0, 1.0)
	var damage := minf(ratio * balance_data.collision_damage_multiplier, balance_data.collision_damage_cap)
	if damage <= 0.0:
		return
	_collision_damage_timer = balance_data.collision_damage_cooldown
	apply_damage(damage, "高速碰撞")


func _apply_ram_hit(enemy: EnemyBase, power: float) -> void:
	if enemy == null or enemy.hp <= 0.0:
		return
	var key := enemy.get_instance_id()
	if _ram_hit_targets.has(key):
		return
	_ram_hit_targets[key] = true
	var damage := balance_data.ram_damage * clampf(power, 0.65, 1.25)
	enemy.take_damage(damage, "ram", self)
	var self_damage := damage * balance_data.ram_self_damage_multiplier
	if self_damage > 0.0:
		apply_damage(self_damage, "冲撞反作用")
	_ram_has_hit = true
	current_speed *= balance_data.ram_hit_speed_multiplier
	_finish_ram(false)
	emit_signal("ram_hit", enemy, damage)


func _resolve_enemy_from_collider(collider: Object) -> EnemyBase:
	var node := collider as Node
	while node != null:
		if node is EnemyBase:
			return node as EnemyBase
		node = node.get_parent()
	return null


# ============================================================
# 热量、稳定度和能量
# ============================================================

func _update_heat_energy_and_stability(delta: float) -> void:
	var speed_norm := clampf(absf(current_speed) / maxf(balance_data.max_speed, 0.01), 0.0, 1.0)
	engine_heat += speed_norm * balance_data.engine_heat_gain * delta
	if drift_active:
		engine_heat += 8.0 * delta
		stability -= balance_data.drift_stability_loss * delta

	engine_heat = clampf(engine_heat - balance_data.engine_heat_cool * delta, 0.0, 100.0)
	cannon_heat = clampf(cannon_heat - balance_data.cannon_heat_cool * delta, 0.0, 100.0)
	energy = clampf(energy + balance_data.energy_auto_regen * fault_energy_regen_multiplier * delta, 0.0, balance_data.energy_max)

	var target_stability := 100.0
	target_stability -= speed_norm * 18.0
	target_stability -= absf(turn_input) * 10.0
	if drift_active:
		target_stability -= 28.0
	target_stability -= clampf(engine_heat - 70.0, 0.0, 30.0) * 0.7
	target_stability -= recent_impact_power * 25.0
	stability = move_toward(stability, clampf(target_stability, 0.0, 100.0), balance_data.stability_recover * delta)


func _update_timers(delta: float) -> void:
	if _recent_impact_timer > 0.0:
		_recent_impact_timer -= delta
		if _recent_impact_timer <= 0.0:
			recent_impact_power = 0.0

	if _recent_recoil_timer > 0.0:
		_recent_recoil_timer -= delta

	if _slow_timer > 0.0:
		_slow_timer -= delta
		if _slow_timer <= 0.0:
			movement_power_multiplier = 1.0

	if _collision_damage_timer > 0.0:
		_collision_damage_timer = maxf(_collision_damage_timer - delta, 0.0)

	if _ram_cooldown_timer > 0.0:
		_ram_cooldown_timer = maxf(_ram_cooldown_timer - delta, 0.0)

	if _ram_recovery_timer > 0.0:
		_ram_recovery_timer = maxf(_ram_recovery_timer - delta, 0.0)

	if _ram_timer > 0.0:
		_ram_timer = maxf(_ram_timer - delta, 0.0)
		if _ram_timer <= 0.0:
			_finish_ram(true)


func _finish_ram(apply_miss_slowdown: bool) -> void:
	if apply_miss_slowdown and not _ram_has_hit:
		current_speed *= balance_data.ram_end_speed_multiplier
	ram_active = false
	_ram_timer = 0.0
	_ram_recovery_timer = balance_data.ram_recovery_duration
	_ram_hit_targets.clear()


# ============================================================
# 对外接口
# ============================================================

## 炮击后坐力入口，turret_forward 必须是炮口朝向
func apply_recoil(recoil_strength: float, turret_forward: Vector3) -> void:
	_recoil_velocity += -turret_forward.normalized() * recoil_strength * 4.5
	stability = clampf(stability - recoil_strength * 12.0, 0.0, 100.0)
	_recent_recoil_timer = 0.25


## 接受伤害并触发失败判定
func apply_damage(amount: float, reason: String = "受击") -> void:
	if amount <= 0.0 or hp <= 0.0:
		return
	var real_damage := minf(amount, hp)
	hp = maxf(hp - amount, 0.0)
	emit_signal("damage_taken", real_damage, reason)
	emit_signal("hp_changed", hp, balance_data.tank_hp_max)
	if hp <= 0.0:
		emit_signal("destroyed", reason)


## Projectile 命中坦克时调用
func take_damage(amount: float, _infusion: String = "none", _source: Node = null) -> void:
	apply_damage(amount, "enemy")


## 消耗共用能量，成功时返回 true
func spend_energy(amount: float) -> bool:
	if energy < amount:
		return false
	energy -= amount
	emit_signal("stats_changed")
	return true


## 功能按钮使用，降低一段时间动力
func apply_power_slow(multiplier: float, duration: float) -> void:
	movement_power_multiplier = multiplier
	_slow_timer = duration


## 故障系统每帧写入的驾驶倍率
func apply_fault_modifiers(speed_multiplier: float, acceleration_multiplier: float, energy_regen_multiplier: float) -> void:
	fault_speed_multiplier = speed_multiplier
	fault_acceleration_multiplier = acceleration_multiplier
	fault_energy_regen_multiplier = energy_regen_multiplier


## 重开关卡时清空全部临时状态
func reset_runtime_state(spawn_transform: Transform3D) -> void:
	global_transform = spawn_transform
	current_speed = 0.0
	turn_input = 0.0
	drift_active = false
	ram_active = false
	stability = 100.0
	engine_heat = 0.0
	cannon_heat = 0.0
	recent_impact_power = 0.0
	hp = balance_data.tank_hp_max
	energy = balance_data.energy_max
	input_locked = false
	movement_power_multiplier = 1.0
	fault_speed_multiplier = 1.0
	fault_acceleration_multiplier = 1.0
	fault_energy_regen_multiplier = 1.0
	_recoil_velocity = Vector3.ZERO
	_recent_impact_timer = 0.0
	_recent_recoil_timer = 0.0
	_slow_timer = 0.0
	_ram_timer = 0.0
	_ram_cooldown_timer = 0.0
	_ram_recovery_timer = 0.0
	_collision_damage_timer = 0.0
	_ram_has_hit = false
	_ram_hit_targets.clear()
	emit_signal("hp_changed", hp, balance_data.tank_hp_max)
	emit_signal("stats_changed")


## 调试面板读取的紧凑状态
func get_debug_state() -> Dictionary:
	return {
		"speed": current_speed,
		"drift": drift_active,
		"stability": stability,
		"engine_heat": engine_heat,
		"cannon_heat": cannon_heat,
		"hp": hp,
		"energy": energy,
		"impact": recent_impact_power,
		"ram": ram_active,
		"ram_cooldown": _ram_cooldown_timer,
		"ram_recovery": _ram_recovery_timer
	}
