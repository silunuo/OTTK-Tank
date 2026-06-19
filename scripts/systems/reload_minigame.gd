## ReloadMinigame - 装填节奏条规则
## 负责: 指针循环、成功区计算、边缘成功、失败卡膛和临时抖动
## 路径: res://scripts/systems/reload_minigame.gd
class_name ReloadMinigame
extends RefCounted

# ============================================================
# 配置参数
# ============================================================

## 指针循环速度，单位为圈/秒
var reload_pointer_speed: float = 1.45

## 基础成功区宽度，按 0 到 1 的条长计算
var reload_base_success_width: float = 0.30

## 成功区外侧的边缘成功宽度
var reload_edge_width: float = 0.08

## 失败后卡膛时长
var reload_fail_jam_time: float = 1.2

# ============================================================
# 运行时
# ============================================================

## 指针位置，范围 0 到 1
var pointer: float = 0.0

## 成功区中心，范围 0 到 1
var success_center: float = 0.5

## 当前正在装填的弹药
var current_ammo: AmmoData

## 是否正在装填
var active: bool = false

## 卡膛剩余时间
var jam_timer: float = 0.0

## 快速装填对下一次装填的影响标记
var quick_reload_active: bool = false

var _temporary_jitter_timer: float = 0.0
var _temporary_jitter_amount: float = 0.0

# ============================================================
# 生命周期
# ============================================================

## 每帧更新指针、卡膛和临时抖动
func update(delta: float) -> void:
	if jam_timer > 0.0:
		jam_timer = maxf(jam_timer - delta, 0.0)

	if _temporary_jitter_timer > 0.0:
		_temporary_jitter_timer = maxf(_temporary_jitter_timer - delta, 0.0)

	if active:
		var speed_factor := 0.72 if quick_reload_active else 1.0
		pointer = fposmod(pointer + reload_pointer_speed * speed_factor * delta, 1.0)


# ============================================================
# 装填流程
# ============================================================

## 开始装填指定弹药，队列满和卡膛由 AmmoSystem 先判定
func start(ammo: AmmoData, quick_reload: bool = false) -> void:
	current_ammo = ammo
	active = true
	quick_reload_active = quick_reload
	pointer = 0.0
	success_center = randf_range(0.28, 0.72)


## 根据当前指针判定装填结果: success / edge / fail / none
func confirm(tank: TankController, gunner_disrupted: bool) -> String:
	if jam_timer > 0.0 or not active or current_ammo == null:
		return "none"

	var width := get_success_width(tank, gunner_disrupted)
	var distance := absf(pointer - success_center)
	distance = minf(distance, 1.0 - distance)

	active = false
	var success_half := width * 0.5
	var edge_half := success_half + reload_edge_width
	if distance <= success_half:
		return "success"
	if distance <= edge_half:
		return "edge"

	jam_timer = reload_fail_jam_time
	current_ammo = null
	quick_reload_active = false
	return "fail"


## 排膛会解除卡膛，并丢掉正在装填的弹药
func clear_jam_and_drop() -> void:
	jam_timer = 0.0
	active = false
	current_ammo = null
	quick_reload_active = false


## 车手灌注和碰撞会短暂增加 UI 抖动
func add_temporary_jitter(duration: float, amount: float) -> void:
	_temporary_jitter_timer = maxf(_temporary_jitter_timer, duration)
	_temporary_jitter_amount = maxf(_temporary_jitter_amount, amount)


# ============================================================
# 计算和调试
# ============================================================

## 计算当前成功区宽度，车速、热量、漂移、碰撞和灌注都会缩小它
func get_success_width(tank: TankController, gunner_disrupted: bool) -> float:
	if current_ammo == null:
		return 0.0

	var base_width := reload_base_success_width / maxf(current_ammo.reload_difficulty, 0.01)
	var speed_penalty := clampf(absf(tank.current_speed) / tank.balance_data.max_speed, 0.0, 1.0) * 0.08
	var heat_penalty := clampf((tank.cannon_heat + tank.engine_heat) / 200.0, 0.0, 1.0) * 0.10
	var drift_penalty := 0.10 if tank.drift_active else 0.0
	var impact_penalty := tank.recent_impact_power * 0.08
	var infusion_penalty := 0.08 if gunner_disrupted else 0.0
	var quick_penalty := 0.10 if quick_reload_active else 0.0
	return clampf(base_width - speed_penalty - heat_penalty - drift_penalty - impact_penalty - infusion_penalty - quick_penalty, 0.08, 0.35)


## UI 读取的紧凑状态
func get_state(tank: TankController, gunner_disrupted: bool) -> Dictionary:
	return {
		"active": active,
		"pointer": pointer,
		"success_center": success_center,
		"success_width": get_success_width(tank, gunner_disrupted) if active else 0.0,
		"edge_width": reload_edge_width,
		"jam_timer": jam_timer,
		"ammo": current_ammo.id if current_ammo != null else "",
		"jitter": _temporary_jitter_amount if _temporary_jitter_timer > 0.0 else 0.0
	}
