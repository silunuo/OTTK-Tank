## PatrolDrone - 巡逻无人车
## 负责: 与坦克保持中距离、移动射击、被电磁停摆
## 路径: res://scripts/actors/patrol_drone.gd
class_name PatrolDrone
extends EnemyBase

# ============================================================
# 运行时
# ============================================================

## 无人车希望和坦克保持的距离
var ideal_distance: float = 18.0

## 慢速敌弹速度
var projectile_speed: float = 16.0

var _shoot_timer: float = 0.0

# ============================================================
# 节点搭建
# ============================================================

func _build_runtime_nodes() -> void:
	if not has_node("Visual"):
		var visual := Node3D.new()
		visual.name = "Visual"
		visual.scale = Vector3.ONE * (data.body_scale if data != null else 1.0)
		add_child(visual)
		ProceduralVisuals.add_box(visual, "Body", Vector3(1.85, 0.45, 2.25), Vector3(0.0, 0.38, 0.0), Color(0.30, 0.34, 0.38))
		ProceduralVisuals.add_box(visual, "FrontPlate", Vector3(1.25, 0.28, 0.42), Vector3(0.0, 0.48, -1.26), Color(0.46, 0.12, 0.10))
		ProceduralVisuals.add_box(visual, "Sensor", Vector3(0.72, 0.18, 0.18), Vector3(0.0, 0.74, -1.25), Color(1.0, 0.08, 0.04))
		ProceduralVisuals.add_box(visual, "LeftTrack", Vector3(0.28, 0.38, 2.55), Vector3(-1.08, 0.26, 0.0), Color(0.04, 0.045, 0.04))
		ProceduralVisuals.add_box(visual, "RightTrack", Vector3(0.28, 0.38, 2.55), Vector3(1.08, 0.26, 0.0), Color(0.04, 0.045, 0.04))
		ProceduralVisuals.add_cylinder(visual, "Antenna", 0.04, 0.95, Vector3(0.58, 0.95, 0.55), Color(0.10, 0.12, 0.14), 8)
	if not has_node("CollisionShape3D"):
		ProceduralVisuals.add_box_collision(self, "CollisionShape3D", Vector3(2.05, 0.75, 2.55), Vector3(0.0, 0.38, 0.0))


# ============================================================
# AI
# ============================================================

func _enemy_process(delta: float) -> void:
	if tank == null:
		return
	_face_tank()
	var to_tank := tank.global_position - global_position
	var distance := to_tank.length()
	var move_direction := Vector3.ZERO
	if distance > ideal_distance + 3.0:
		move_direction = to_tank
	elif distance < ideal_distance - 3.0:
		move_direction = -to_tank
	else:
		move_direction = to_tank.cross(Vector3.UP) * 0.35

	_move_flat(move_direction, _effective_move_speed())
	_shoot_timer -= delta
	if _shoot_timer <= 0.0 and distance <= data.detection_range:
		_shoot()
		_shoot_timer = data.attack_interval


func _shoot() -> void:
	if projectile_container == null or tank == null:
		return
	var start := global_position + Vector3.UP * 0.75 + (-global_transform.basis.z.normalized()) * 1.1
	var forward := (tank.global_position + Vector3.UP * 0.55 - start).normalized()
	var projectile := Projectile.new()
	projectile.name = "EnemyProjectile"
	projectile.life_time = 5.0
	projectile_container.add_child(projectile)
	projectile.setup(start, forward, projectile_speed, data.attack_damage, 0.0, "none", self)


func get_fire_control_signature() -> Dictionary:
	var signature := super.get_fire_control_signature()
	signature["kind"] = "drone"
	signature["threat"] = 0.95
	return signature
