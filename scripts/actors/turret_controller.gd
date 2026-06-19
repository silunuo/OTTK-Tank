## TurretController - 处理炮塔目标角、实际转向和炮弹生成
## 负责: 炮手方向输入、炮塔稳定度影响、CannonMuzzle 定位和 Projectile 生成
## 场景结构（运行时生成）:
##   TurretPivot (Node3D) <- 挂此脚本
##   ├── TurretVisual (Node3D)
##   └── CannonMuzzle (Marker3D)
## 路径: res://scripts/actors/turret_controller.gd
class_name TurretController
extends Node3D

# ============================================================
# 信号
# ============================================================

## 成功生成炮弹后发出，UI 和调试面板可播放反馈
signal projectile_spawned(projectile: Projectile)

## 炮弹命中后转发，GameDirector 用它统一处理 UI 提示
signal projectile_impacted(ammo_type: String, infusion: String, hit_position: Vector3, blast_radius: float, hit_target: Object)

# ============================================================
# 配置参数
# ============================================================

## 炮塔基础转速，单位为度/秒
@export var turret_base_turn_rate_deg: float = 85.0

## 极低稳定度下的最小转速倍率
@export var turret_min_turn_rate_factor: float = 0.35

## 炮手输入修改目标角的速度，单位为度/秒
@export var target_turn_rate_deg: float = 110.0

# ============================================================
# 运行时
# ============================================================

## 炮塔目标局部角，炮手输入直接修改它
var target_yaw: float = 0.0

## 炮塔实际局部角，按转速追随目标角
var actual_yaw: float = 0.0

## 炮手俯仰补偿记录，MVP 中只用于调试显示
var pitch_offset: float = 0.0

## 坦克引用，用来读取稳定度和施加后坐力
var tank: TankController

## 炮弹容器，所有 Projectile 都生成在这里
var projectile_container: Node3D

## 故障系统提供的炮塔转速倍率
var fault_turn_multiplier: float = 1.0

var _stabilize_timer: float = 0.0

# ============================================================
# 生命周期
# ============================================================

func _ready() -> void:
	_build_runtime_nodes()


func _process(delta: float) -> void:
	if tank != null and tank.input_locked:
		return

	_read_gunner_direction_input(delta)
	_update_actual_yaw(delta)
	if _stabilize_timer > 0.0:
		_stabilize_timer -= delta


# ============================================================
# 节点搭建
# ============================================================

func _build_runtime_nodes() -> void:
	if not has_node("TurretVisual"):
		var turret_visual := Node3D.new()
		turret_visual.name = "TurretVisual"
		add_child(turret_visual)
		ProceduralVisuals.add_cylinder(turret_visual, "TurretBase", 0.82, 0.42, Vector3(0.0, 0.08, 0.0), Color(0.18, 0.31, 0.22), 18)
		ProceduralVisuals.add_box(turret_visual, "CannonBarrel", Vector3(0.32, 0.26, 2.55), Vector3(0.0, 0.1, -1.45), Color(0.12, 0.17, 0.14))
		ProceduralVisuals.add_box(turret_visual, "CannonSleeve", Vector3(0.62, 0.36, 0.55), Vector3(0.0, 0.1, -0.55), Color(0.10, 0.13, 0.11))

	if not has_node("CannonMuzzle"):
		ProceduralVisuals.add_marker(self, "CannonMuzzle", Vector3(0.0, 0.1, -2.78))


# ============================================================
# 输入和转向
# ============================================================

func _read_gunner_direction_input(delta: float) -> void:
	var direction_input := Input.get_action_strength("gunner_window_right") - Input.get_action_strength("gunner_window_left")
	target_yaw -= direction_input * deg_to_rad(target_turn_rate_deg) * delta

	var pitch_input := Input.get_action_strength("gunner_pitch_up") - Input.get_action_strength("gunner_pitch_down")
	pitch_offset = clampf(pitch_offset + pitch_input * delta, -1.0, 1.0)


func _update_actual_yaw(delta: float) -> void:
	var stable_ratio := 1.0
	if tank != null:
		stable_ratio = clampf(tank.stability / 100.0, 0.0, 1.0)
	var stable_factor := lerpf(turret_min_turn_rate_factor, 1.0, stable_ratio)
	if _stabilize_timer > 0.0:
		stable_factor = minf(1.0, stable_factor + 0.25)
	var effective_turn_rate := deg_to_rad(turret_base_turn_rate_deg) * stable_factor * fault_turn_multiplier
	actual_yaw = _move_toward_angle(actual_yaw, target_yaw, effective_turn_rate * delta)
	rotation.y = actual_yaw


func _move_toward_angle(from_angle: float, to_angle: float, delta_angle: float) -> float:
	var difference := wrapf(to_angle - from_angle, -PI, PI)
	if absf(difference) <= delta_angle:
		return to_angle
	return from_angle + sign(difference) * delta_angle


# ============================================================
# 开火
# ============================================================

## 按 AmmoSlot 生成一个普通炮弹或一组霰弹
func spawn_projectile(slot: AmmoSlot) -> void:
	if projectile_container == null or tank == null or slot == null or slot.ammo_data == null:
		return

	var ammo := slot.ammo_data
	var muzzle := get_node_or_null("CannonMuzzle") as Marker3D
	if muzzle == null:
		return

	var forward := get_forward()
	var pellet_count: int = max(1, ammo.pellet_count)
	var spread := deg_to_rad(ammo.spread_angle)
	for index in range(pellet_count):
		var pellet_forward := forward
		if pellet_count > 1:
			var t := 0.0 if pellet_count == 1 else float(index) / float(pellet_count - 1)
			var angle := lerpf(-spread * 0.5, spread * 0.5, t)
			pellet_forward = forward.rotated(Vector3.UP, angle).normalized()
		_spawn_single_projectile(slot, muzzle.global_position, pellet_forward)

	var recoil := ammo.recoil * (1.8 if slot.overpressure else 1.0)
	tank.apply_recoil(recoil, forward)


func _spawn_single_projectile(slot: AmmoSlot, start_position: Vector3, forward: Vector3) -> void:
	var ammo := slot.ammo_data
	var speed := ammo.projectile_speed * (1.2 if slot.overpressure else 1.0)
	var damage := ammo.damage * slot.damage_mult
	if slot.infusion == "electro":
		damage *= 0.85
	elif slot.infusion == "fire":
		damage *= 0.75

	var projectile := Projectile.new()
	projectile.name = "Projectile_%s" % ammo.id
	projectile_container.add_child(projectile)
	projectile.impacted.connect(_on_projectile_impacted)
	projectile.setup(start_position, forward, speed, damage, ammo.blast_radius, slot.infusion, tank, ammo.id)
	emit_signal("projectile_spawned", projectile)


func _on_projectile_impacted(shell_ammo_type: String, shell_infusion: String, hit_position: Vector3, radius: float, hit_target: Object) -> void:
	emit_signal("projectile_impacted", shell_ammo_type, shell_infusion, hit_position, radius, hit_target)


# ============================================================
# 对外接口
# ============================================================

## 炮塔朝向，供火控舷窗和后坐力读取
func get_forward() -> Vector3:
	return -global_transform.basis.z.normalized()


## 炮塔世界角，供火控舷窗计算红点方位
func get_actual_world_yaw() -> float:
	return atan2(get_forward().x, get_forward().z)


## 功能按钮使用，短时间降低抖动但会让转向相对保守
func apply_turret_stabilize(duration: float) -> void:
	_stabilize_timer = duration


## 重开时恢复炮塔初始状态
func reset_runtime_state() -> void:
	target_yaw = 0.0
	actual_yaw = 0.0
	pitch_offset = 0.0
	rotation.y = 0.0
	fault_turn_multiplier = 1.0
	_stabilize_timer = 0.0


## 调试面板读取的紧凑状态
func get_debug_state() -> Dictionary:
	return {
		"target_yaw": rad_to_deg(target_yaw),
		"actual_yaw": rad_to_deg(actual_yaw),
		"pitch": pitch_offset
	}
