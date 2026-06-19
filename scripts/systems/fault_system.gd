## FaultSystem - 部件故障和检修读条
## 负责: 故障生成、故障倍率、当前最严重故障、检修进度和炮手操作锁定
## 路径: res://scripts/systems/fault_system.gd
class_name FaultSystem
extends Node

# ============================================================
# 信号
# ============================================================

## 故障变化时发出，UI 和调试面板刷新提示
signal fault_changed(summary: Dictionary)

## 检修进度变化时发出，UI 显示读条
signal repair_changed(target: String, progress: float, active: bool)

# ============================================================
# 常量
# ============================================================

const FAULT_NONE := 0
const FAULT_LIGHT := 1
const FAULT_MEDIUM := 2

const COMPONENT_NAMES := {
	"track": "履带",
	"turret": "炮塔",
	"engine": "引擎",
	"fire_control": "火控"
}

# ============================================================
# 运行时
# ============================================================

## 当前故障表，值为 0 无故障、1 轻故障、2 中故障
var faults := {
	"track": FAULT_NONE,
	"turret": FAULT_NONE,
	"engine": FAULT_NONE,
	"fire_control": FAULT_NONE
}

## 当前检修目标组件
var repair_target: String = ""

## 当前检修进度，范围 0 到 1
var repair_progress: float = 0.0

## 是否正在检修
var repair_active: bool = false

## 坦克引用，用于读血量、车速和写故障倍率
var tank: TankController

## 炮塔引用，用于写转速倍率
var turret: TurretController

## 弹药系统引用，用于检修期间锁住装填和开火
var ammo_system: AmmoSystem

## CSV 注册表提供故障倍率和检修时长
var csv_registry: CsvDataRegistry

# ============================================================
# 生命周期
# ============================================================

func _process(delta: float) -> void:
	if tank == null or turret == null:
		return
	_apply_fault_modifiers()
	_update_repair(delta)


# ============================================================
# 初始化
# ============================================================

func setup(tank_ref: TankController, turret_ref: TurretController, ammo_ref: AmmoSystem, registry: CsvDataRegistry) -> void:
	tank = tank_ref
	turret = turret_ref
	ammo_system = ammo_ref
	csv_registry = registry
	_apply_fault_modifiers()
	emit_signal("fault_changed", get_summary())


# ============================================================
# 故障生成
# ============================================================

## 伤害事件入口，根据伤害和血量计算故障概率
func register_damage_event(damage_taken: float, source_tag: String) -> void:
	if tank == null:
		return

	var chance := damage_taken / 100.0
	var hp_ratio := tank.hp / maxf(tank.balance_data.tank_hp_max, 0.01)
	if hp_ratio < 0.5:
		chance += 0.08
	if hp_ratio < 0.25:
		chance += 0.12
	if source_tag == "collision":
		chance += tank.recent_impact_power * 0.18
	if tank.cannon_heat > 85.0 and source_tag == "fire":
		chance += 0.15

	if randf() <= chance:
		_raise_fault(_pick_component(source_tag))


## 碰撞事件入口，高速碰撞更偏向履带和引擎
func register_collision(power: float) -> void:
	if randf() <= power * 0.18:
		_raise_fault(_pick_component("collision"))


func _pick_component(source_tag: String) -> String:
	var pool: Array[String] = []
	match source_tag:
		"collision":
			pool = ["track", "track", "engine"]
		"fire":
			pool = ["turret", "fire_control", "engine"]
		"enemy":
			pool = ["track", "fire_control", "engine", "turret"]
		_:
			pool = ["track", "turret", "engine", "fire_control"]
	return pool[randi() % pool.size()]


func _raise_fault(component: String) -> void:
	if not faults.has(component):
		return
	faults[component] = min(faults[component] + 1, FAULT_MEDIUM)
	_apply_fault_modifiers()
	emit_signal("fault_changed", get_summary())


# ============================================================
# 检修
# ============================================================

func _update_repair(delta: float) -> void:
	var wants_repair := Input.is_action_pressed("gunner_repair_hold") or Input.is_action_pressed("gunner_function_4")
	if tank.input_locked or not wants_repair:
		_stop_repair()
		return

	var target := _select_worst_fault()
	if target == "":
		_stop_repair()
		return

	if repair_target != target:
		repair_target = target
		repair_progress = 0.0

	repair_active = true
	if ammo_system != null:
		ammo_system.input_blocked_by_repair = true

	var row := csv_registry.get_fault_row(target, faults[target]) if csv_registry != null else {}
	var duration := csv_registry.get_float(row, "repair_duration", 3.0 if faults[target] == FAULT_MEDIUM else 2.0) if csv_registry != null else (3.0 if faults[target] == FAULT_MEDIUM else 2.0)
	var speed_factor := 1.0
	if absf(tank.current_speed) > tank.balance_data.max_speed * 0.5 or tank.drift_active or tank.recent_impact_power > 0.0:
		speed_factor = 0.65
	repair_progress += delta * speed_factor / duration
	emit_signal("repair_changed", repair_target, clampf(repair_progress, 0.0, 1.0), true)

	if repair_progress >= 1.0:
		faults[repair_target] = FAULT_NONE
		repair_target = ""
		repair_progress = 0.0
		repair_active = false
		_apply_fault_modifiers()
		if ammo_system != null:
			ammo_system.input_blocked_by_repair = false
		emit_signal("fault_changed", get_summary())
		emit_signal("repair_changed", "", 0.0, false)


func _stop_repair() -> void:
	if not repair_active and repair_progress <= 0.0:
		if ammo_system != null:
			ammo_system.input_blocked_by_repair = false
		return
	repair_active = false
	repair_target = ""
	repair_progress = 0.0
	if ammo_system != null:
		ammo_system.input_blocked_by_repair = false
	emit_signal("repair_changed", "", 0.0, false)


func _select_worst_fault() -> String:
	var best := ""
	var best_level := FAULT_NONE
	for component in faults.keys():
		if faults[component] > best_level:
			best = component
			best_level = faults[component]
	return best


# ============================================================
# 故障效果
# ============================================================

func _apply_fault_modifiers() -> void:
	var speed_multiplier := 1.0
	var acceleration_multiplier := 1.0
	var energy_multiplier := 1.0
	var turret_multiplier := 1.0

	for component in faults.keys():
		var level: int = faults[component]
		if level == FAULT_NONE:
			continue
		var row := csv_registry.get_fault_row(component, level) if csv_registry != null else {}
		speed_multiplier = minf(speed_multiplier, csv_registry.get_float(row, "speed_multiplier", speed_multiplier) if csv_registry != null else speed_multiplier)
		acceleration_multiplier = minf(acceleration_multiplier, csv_registry.get_float(row, "acceleration_multiplier", acceleration_multiplier) if csv_registry != null else acceleration_multiplier)
		energy_multiplier = minf(energy_multiplier, csv_registry.get_float(row, "energy_multiplier", energy_multiplier) if csv_registry != null else energy_multiplier)
		turret_multiplier = minf(turret_multiplier, csv_registry.get_float(row, "turret_multiplier", turret_multiplier) if csv_registry != null else turret_multiplier)

	tank.apply_fault_modifiers(speed_multiplier, acceleration_multiplier, energy_multiplier)
	turret.fault_turn_multiplier = turret_multiplier


# ============================================================
# 重置和调试
# ============================================================

## 重开时清掉所有故障和检修状态
func reset_runtime_state() -> void:
	for component in faults.keys():
		faults[component] = FAULT_NONE
	repair_target = ""
	repair_progress = 0.0
	repair_active = false
	if ammo_system != null:
		ammo_system.input_blocked_by_repair = false
	_apply_fault_modifiers()
	emit_signal("fault_changed", get_summary())
	emit_signal("repair_changed", "", 0.0, false)


## UI 和调试面板读取的故障摘要
func get_summary() -> Dictionary:
	var target := _select_worst_fault()
	return {
		"faults": faults.duplicate(),
		"worst": target,
		"worst_name": COMPONENT_NAMES.get(target, "无"),
		"worst_level": faults.get(target, FAULT_NONE),
		"repair_target": repair_target,
		"repair_progress": repair_progress,
		"repair_active": repair_active
	}
