## AmmoSystem - 管理弹药队列、装填、灌注和开火请求
## 负责: 三发队列、弹种选择、节奏条结算、卡膛、灌注、功能按钮和炮塔开火
## 路径: res://scripts/systems/ammo_system.gd
class_name AmmoSystem
extends Node

# ============================================================
# 信号
# ============================================================

## 弹药队列变化时发出，UI 用它刷新 1/2/3 号槽
signal queue_changed(queue_snapshot: Array)

## 装填状态变化时发出，UI 用它绘制节奏条
signal reload_changed(state: Dictionary)

## 空膛开火时发出，UI 和音效用它做反馈
signal dry_fire()

## 成功开火时发出，UI 和调试面板用它做反馈
signal fired(slot: AmmoSlot)

## 装填成功时发出，音频和 UI 用它做反馈
signal reload_succeeded(slot: AmmoSlot)

## 装填失败时发出，音频和 UI 用它做反馈
signal reload_failed()

## 灌注或装填造成炮手干扰时发出
signal gunner_disrupted(duration: float, amount: float)

## 车手灌注成功时发出，UI 用它显示下一发强化提示
signal infusion_applied(kind: String)

# ============================================================
# 常量
# ============================================================

const AMMO_QUEUE_MAX := 3
const ELECTRO_COST := 35.0
const FIRE_COST := 45.0

# ============================================================
# 运行时
# ============================================================

## 当前三发弹药队列，开火永远消耗第 1 发
var ammo_queue: Array[AmmoSlot] = []

## 当前弹药 ID
var selected_ammo_id: String = "ap"

## 队列为空时保存的待附加灌注
var pending_infusion: String = "none"

## 待附加灌注剩余时间
var pending_infusion_timer: float = 0.0

## 下一发开火是否超压
var overpressure_next: bool = false

## 下一次装填是否使用快速装填
var quick_reload_next: bool = false

## 炮手干扰剩余时间
var gunner_disruption_timer: float = 0.0

## 检修期间阻止装填和开火
var input_blocked_by_repair: bool = false

## 装填节奏条规则对象
var reload := ReloadMinigame.new()

## 弹药表 { ammo_id: AmmoData }
var ammo_data: Dictionary = {}

## CSV 注册表提供弹药配置
var csv_registry: CsvDataRegistry

## 坦克引用，用于热量、能量和锁输入
var tank: TankController

## 炮塔引用，用于生成炮弹
var turret: TurretController

# ============================================================
# 生命周期
# ============================================================

func _process(delta: float) -> void:
	if tank == null or turret == null:
		return

	_update_timers(delta)
	reload.update(delta)
	if not tank.input_locked:
		_read_inputs()

	emit_signal("reload_changed", reload.get_state(tank, gunner_disruption_timer > 0.0))


# ============================================================
# 初始化
# ============================================================

func setup(tank_ref: TankController, turret_ref: TurretController, registry: CsvDataRegistry) -> void:
	tank = tank_ref
	turret = turret_ref
	csv_registry = registry
	ammo_data = csv_registry.make_ammo_map()


# ============================================================
# 输入
# ============================================================

func _read_inputs() -> void:
	if input_blocked_by_repair:
		return

	if Input.is_action_just_pressed("gunner_ammo_ap"):
		select_ammo("ap")
	if Input.is_action_just_pressed("gunner_ammo_he"):
		select_ammo("he")
	if Input.is_action_just_pressed("gunner_ammo_shotgun"):
		select_ammo("shotgun")
	if Input.is_action_just_pressed("gunner_reload_confirm"):
		confirm_reload()
	if Input.is_action_just_pressed("gunner_fire"):
		request_fire()
	if Input.is_action_just_pressed("driver_infusion_electro"):
		apply_driver_infusion("electro")
	if Input.is_action_just_pressed("driver_infusion_fire"):
		apply_driver_infusion("fire")

	if Input.is_action_just_pressed("gunner_function_1"):
		force_cooldown()
	if Input.is_action_just_pressed("gunner_function_2"):
		enable_overpressure()
	if Input.is_action_just_pressed("gunner_function_3"):
		enable_quick_reload()
	if Input.is_action_just_pressed("gunner_function_5"):
		turret.apply_turret_stabilize(1.5)
	if Input.is_action_just_pressed("gunner_function_6"):
		clear_jam()


# ============================================================
# 装填和队列
# ============================================================

## 选择弹种并开始装填
func select_ammo(ammo_id: String) -> void:
	if not ammo_data.has(ammo_id):
		return
	selected_ammo_id = ammo_id
	if ammo_queue.size() >= AMMO_QUEUE_MAX or reload.jam_timer > 0.0:
		return
	reload.start(ammo_data[ammo_id], quick_reload_next)
	quick_reload_next = false


## 确认节奏条，成功后把弹药推入队列末尾
func confirm_reload() -> void:
	var result := reload.confirm(tank, gunner_disruption_timer > 0.0)
	if result == "none":
		return
	if result == "fail":
		emit_signal("reload_failed")
		_emit_disruption(0.25, 0.04)
		return

	var ammo := ammo_data[selected_ammo_id] as AmmoData
	var infusion := _consume_pending_infusion()
	var slot := AmmoSlot.new().setup(ammo, infusion)
	ammo_queue.append(slot)
	if result == "edge":
		tank.cannon_heat = clampf(tank.cannon_heat + 6.0, 0.0, 100.0)
	emit_signal("reload_succeeded", slot)
	_emit_queue()


## 开火永远消耗队列第 1 发
func request_fire() -> void:
	if ammo_queue.is_empty():
		emit_signal("dry_fire")
		return

	var slot: AmmoSlot = ammo_queue.pop_front()
	if overpressure_next:
		slot.overpressure = true
		slot.damage_mult *= 1.35
		overpressure_next = false

	turret.spawn_projectile(slot)
	var extra_heat := 20.0 if slot.overpressure else 0.0
	tank.cannon_heat = clampf(tank.cannon_heat + slot.ammo_data.heat + extra_heat, 0.0, 100.0)
	emit_signal("fired", slot)
	_emit_queue()


func _emit_queue() -> void:
	emit_signal("queue_changed", get_queue_snapshot())


## UI 读取队列快照，不直接拿可变对象
func get_queue_snapshot() -> Array:
	var snapshot: Array = []
	for slot in ammo_queue:
		snapshot.append({
			"ammo": slot.ammo_type,
			"name": slot.ammo_data.display_name,
			"infusion": slot.infusion,
			"overpressure": slot.overpressure
		})
	return snapshot


# ============================================================
# 灌注和功能按钮
# ============================================================

## 车手灌注，队列有弹时附到第 1 发，队列为空时等待下一次装填
func apply_driver_infusion(kind: String) -> bool:
	var cost := ELECTRO_COST if kind == "electro" else FIRE_COST
	if not tank.spend_energy(cost):
		return false

	if ammo_queue.is_empty():
		pending_infusion = kind
		pending_infusion_timer = 5.0
	else:
		ammo_queue[0].infusion = kind
		_emit_queue()

	emit_signal("infusion_applied", kind)
	_emit_disruption(0.4, 0.08)
	return true


func _consume_pending_infusion() -> String:
	var infusion := pending_infusion
	pending_infusion = "none"
	pending_infusion_timer = 0.0
	return infusion


## 强制冷却，代价是 2 秒动力下降
func force_cooldown() -> void:
	tank.engine_heat = maxf(tank.engine_heat - 35.0, 0.0)
	tank.cannon_heat = maxf(tank.cannon_heat - 35.0, 0.0)
	tank.apply_power_slow(0.7, 2.0)


## 下一发炮弹超压
func enable_overpressure() -> void:
	overpressure_next = true


## 下一次装填降低指针速度，但缩小成功区
func enable_quick_reload() -> void:
	quick_reload_next = true


## 排膛，解除卡膛并清掉当前装填
func clear_jam() -> void:
	reload.clear_jam_and_drop()


func _emit_disruption(duration: float, amount: float) -> void:
	gunner_disruption_timer = maxf(gunner_disruption_timer, duration)
	reload.add_temporary_jitter(duration, amount)
	emit_signal("gunner_disrupted", duration, amount)


func _update_timers(delta: float) -> void:
	if pending_infusion_timer > 0.0:
		pending_infusion_timer -= delta
		if pending_infusion_timer <= 0.0:
			pending_infusion = "none"

	if gunner_disruption_timer > 0.0:
		gunner_disruption_timer = maxf(gunner_disruption_timer - delta, 0.0)


# ============================================================
# 重置和调试
# ============================================================

## 重开时清空弹药、灌注、功能标记和卡膛
func reset_runtime_state() -> void:
	ammo_queue.clear()
	selected_ammo_id = "ap"
	pending_infusion = "none"
	pending_infusion_timer = 0.0
	overpressure_next = false
	quick_reload_next = false
	gunner_disruption_timer = 0.0
	reload.clear_jam_and_drop()
	_emit_queue()


## 调试面板读取的紧凑状态
func get_debug_state() -> Dictionary:
	return {
		"queue": get_queue_snapshot(),
		"selected": selected_ammo_id,
		"pending_infusion": pending_infusion,
		"overpressure": overpressure_next,
		"quick_reload": quick_reload_next,
		"reload": reload.get_state(tank, gunner_disruption_timer > 0.0)
	}
