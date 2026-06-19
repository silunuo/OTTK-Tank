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
		add_child(visual)
		ProceduralVisuals.add_box(visual, "Body", Vector3(1.55, 0.55, 1.9), Vector3(0.0, 0.45, 0.0), Color(0.56, 0.12, 0.10))
		ProceduralVisuals.add_box(visual, "Sensor", Vector3(0.65, 0.18, 0.2), Vector3(0.0, 0.82, -1.0), Color(1.0, 0.1, 0.05))
		ProceduralVisuals.add_box(visual, "LeftWheel", Vector3(0.22, 0.42, 1.75), Vector3(-0.95, 0.28, 0.0), Color(0.05, 0.05, 0.05))
		ProceduralVisuals.add_box(visual, "RightWheel", Vector3(0.22, 0.42, 1.75), Vector3(0.95, 0.28, 0.0), Color(0.05, 0.05, 0.05))
	if not has_node("CollisionShape3D"):
		ProceduralVisuals.add_box_collision(self, "CollisionShape3D", Vector3(1.65, 0.8, 2.0), Vector3(0.0, 0.45, 0.0))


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
