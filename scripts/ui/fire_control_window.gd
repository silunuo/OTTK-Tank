## FireControlWindow - 炮手 2D 火控舷窗
## 负责: 每秒扫描敌人红点、距离缩放、稳定度噪点、遮挡黑块和 UI 抖动
## 路径: res://scripts/ui/fire_control_window.gd
class_name FireControlWindow
extends Control

# ============================================================
# 配置参数
# ============================================================

## 红点刷新间隔，单位为秒
@export var scan_interval: float = 1.0

## 舷窗左右显示角度，单位为度
@export var scan_fov_deg: float = 120.0

## 最大显示距离
@export var scan_max_distance: float = 45.0

## 稳定时基础噪点像素
@export var scan_noise_base: float = 2.0

## 低稳定度时额外噪点像素
@export var scan_noise_unstable: float = 10.0

# ============================================================
# 运行时
# ============================================================

## 坦克引用，用来读取位置、稳定度和碰撞
var tank: TankController

## 炮塔引用，用来读取真实炮口朝向
var turret: TurretController

## 敌人容器引用，扫描时也会兼容 enemies 分组
var enemy_container: Node3D

var _scan_timer: float = 0.0
var _points: Array[Dictionary] = []
var _jitter_timer: float = 0.0
var _jitter_pixels: float = 0.0
var _obstruction_amount: float = 0.0

# ============================================================
# 生命周期
# ============================================================

func _process(delta: float) -> void:
	if tank == null or turret == null:
		return

	_scan_timer -= delta
	if _scan_timer <= 0.0:
		_scan_timer = scan_interval
		_scan_enemies()

	if _jitter_timer > 0.0:
		_jitter_timer = maxf(_jitter_timer - delta, 0.0)

	_update_obstruction()
	queue_redraw()


# ============================================================
# 对外接口
# ============================================================

## 设置火控依赖
func setup(tank_ref: TankController, turret_ref: TurretController, enemy_root: Node3D) -> void:
	tank = tank_ref
	turret = turret_ref
	enemy_container = enemy_root
	_scan_timer = 0.0


## 车手灌注、漂移和碰撞会调用它增加抖动
func add_screen_jitter(duration: float, pixels: float) -> void:
	_jitter_timer = maxf(_jitter_timer, duration)
	_jitter_pixels = maxf(_jitter_pixels, pixels)


# ============================================================
# 扫描
# ============================================================

func _scan_enemies() -> void:
	_points.clear()
	var half_fov := deg_to_rad(scan_fov_deg * 0.5)
	var turret_yaw := turret.get_actual_world_yaw()
	var noise := _get_noise_pixels()

	for enemy in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(enemy):
			continue
		var to_enemy: Vector3 = enemy.global_position - tank.global_position
		var distance := to_enemy.length()
		if distance > scan_max_distance:
			continue
		var enemy_angle := atan2(to_enemy.x, to_enemy.z)
		var bearing := wrapf(enemy_angle - turret_yaw, -PI, PI)
		if absf(bearing) > half_fov:
			continue

		var signature: Dictionary = enemy.get_fire_control_signature() if enemy.has_method("get_fire_control_signature") else {}
		var x := 0.5 + bearing / half_fov * 0.5
		var point_size := lerpf(18.0, 4.0, clampf(distance / scan_max_distance, 0.0, 1.0))
		point_size *= float(signature.get("size_bias", 1.0))
		_points.append({
			"x": x,
			"y": 0.52 + randf_range(-0.14, 0.14),
			"size": point_size,
			"noise": noise,
			"kind": str(signature.get("kind", "enemy")),
			"attached": bool(signature.get("attached", false)),
			"threat": float(signature.get("threat", 1.0)),
			"ai_state": str(signature.get("ai_state", "")),
			"lamp_state": str(signature.get("lamp_state", "idle"))
		})


func _get_noise_pixels() -> float:
	var stable_ratio := clampf(tank.stability / 100.0, 0.0, 1.0)
	var noise := lerpf(scan_noise_unstable, scan_noise_base, stable_ratio)
	if tank.drift_active:
		noise += 8.0
	if tank.recent_impact_power > 0.0:
		noise += tank.recent_impact_power * 14.0
	if _jitter_timer > 0.0:
		noise += _jitter_pixels
	return noise


func _update_obstruction() -> void:
	var muzzle := turret.get_node_or_null("CannonMuzzle") as Marker3D
	if muzzle == null:
		_obstruction_amount = 0.0
		return

	var from := muzzle.global_position
	var to := from + turret.get_forward() * 6.0
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = [tank.get_rid()]
	query.collide_with_bodies = true
	query.collide_with_areas = false
	var hit := tank.get_world_3d().direct_space_state.intersect_ray(query)
	_obstruction_amount = 0.45 if not hit.is_empty() else 0.0


# ============================================================
# 绘制
# ============================================================

func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	draw_rect(rect, Color(0.02, 0.025, 0.03), true)
	draw_rect(Rect2(Vector2.ZERO, Vector2(size.x, size.y * 0.45)), Color(0.08, 0.11, 0.13), true)
	draw_rect(Rect2(Vector2(0.0, size.y * 0.45), Vector2(size.x, size.y * 0.55)), Color(0.06, 0.09, 0.06), true)

	for x in range(0, int(size.x), 24):
		draw_line(Vector2(x, 0.0), Vector2(x, size.y), Color(0.15, 0.22, 0.18, 0.35), 1.0)
	for y in range(0, int(size.y), 18):
		draw_line(Vector2(0.0, y), Vector2(size.x, y), Color(0.15, 0.22, 0.18, 0.25), 1.0)

	draw_line(Vector2(0.0, size.y * 0.5), Vector2(size.x, size.y * 0.5), Color(0.35, 0.45, 0.32), 2.0)

	for point in _points:
		var px := float(point["x"]) * size.x + randf_range(-float(point["noise"]), float(point["noise"]))
		var py := float(point["y"]) * size.y + randf_range(-float(point["noise"]), float(point["noise"]))
		var point_size := float(point["size"])
		var kind := str(point.get("kind", "enemy"))
		var attached := bool(point["attached"])
		var lamp_state := str(point.get("lamp_state", "idle"))
		var center := Vector2(px, py)
		var color := _get_point_color(kind, attached)
		if kind == "spider":
			_draw_spider_point(center, point_size, float(point["threat"]), color, attached)
		else:
			draw_circle(center, point_size * 0.5, color)
			draw_arc(center, point_size * float(point["threat"]), 0.0, TAU, 24, _get_ai_ring_color(lamp_state), 1.5)

	if _obstruction_amount > 0.0:
		var block_width := size.x * _obstruction_amount
		draw_rect(Rect2(Vector2((size.x - block_width) * 0.5, 0.0), Vector2(block_width, size.y)), Color(0.0, 0.0, 0.0, 0.76), true)

	draw_rect(rect, Color(0.24, 0.32, 0.28), false, 2.0)


## 根据敌人类型和贴车状态选择火控点颜色
func _get_point_color(kind: String, attached: bool) -> Color:
	if kind == "spider":
		return Color(1.0, 0.34, 0.03, 0.95) if attached else Color(1.0, 0.22, 0.04, 0.9)
	return Color(1.0, 0.35, 0.05, 0.92) if attached else Color(1.0, 0.05, 0.02, 0.88)


func _get_ai_ring_color(lamp_state: String) -> Color:
	match lamp_state:
		"search":
			return Color(1.0, 0.74, 0.12, 0.42)
		"flank":
			return Color(1.0, 0.42, 0.05, 0.52)
		"retreat", "regroup":
			return Color(0.22, 0.72, 1.0, 0.45)
		"attack", "attached":
			return Color(1.0, 0.08, 0.02, 0.72)
		"disabled":
			return Color(0.85, 0.92, 1.0, 0.7)
		_:
			return Color(1.0, 0.12, 0.06, 0.45)


## 用六边点和脉冲圈表现蜘蛛威胁
func _draw_spider_point(center: Vector2, point_size: float, threat: float, color: Color, attached: bool) -> void:
	var radius := point_size * (0.68 if attached else 0.56)
	var vertices := PackedVector2Array()
	for index in range(6):
		var angle := TAU * float(index) / 6.0 + PI * 0.16
		vertices.append(center + Vector2(cos(angle), sin(angle)) * radius)

	draw_colored_polygon(vertices, color)
	draw_circle(center, point_size * 0.18, Color(1.0, 0.9, 0.26, 0.95))

	var pulse := 0.78 + 0.22 * sin(float(Time.get_ticks_msec()) / 95.0)
	var ring_color := Color(1.0, 0.18, 0.02, 0.68)
	draw_arc(center, point_size * threat * (1.1 + pulse * 0.18), 0.0, TAU, 32, ring_color, 2.3)
	if attached:
		draw_arc(center, point_size * threat * 1.55, -PI * 0.2, PI * 1.2, 24, Color(1.0, 0.56, 0.06, 0.75), 3.0)
