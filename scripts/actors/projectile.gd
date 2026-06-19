## Projectile - 炮弹飞行和命中结算
## 负责: 按炮口方向飞行、射线检测碰撞、直接伤害、范围爆炸和灌注效果
## 场景结构（运行时生成）:
##   Projectile (Area3D) <- 挂此脚本
##   ├── Visual (MeshInstance3D)
##   └── CollisionShape3D
## 路径: res://scripts/actors/projectile.gd
class_name Projectile
extends Area3D

# ============================================================
# 信号
# ============================================================

## 炮弹命中后发出，GameDirector 用它更新右侧事件提示
signal impacted(ammo_type: String, infusion: String, hit_position: Vector3, blast_radius: float, hit_target: Object)

# ============================================================
# 依赖
# ============================================================

const ImpactEffectScript := preload("res://scripts/actors/impact_effect.gd")

# ============================================================
# 配置参数
# ============================================================

## 炮弹最大存活时间，避免落空炮弹永久存在
@export var life_time: float = 4.0

# ============================================================
# 运行时
# ============================================================

## 当前飞行方向，必须是归一化向量
var direction: Vector3 = Vector3.FORWARD

## 当前弹速，单位为米/秒
var speed: float = 20.0

## 直接命中伤害
var damage: float = 10.0

## 爆炸半径，0 表示没有范围伤害
var blast_radius: float = 0.0

## 灌注类型: none / electro / fire
var infusion: String = "none"

## 弹药 ID，用于命中特效尺寸
var ammo_type: String = "ap"

## 开火方，射线检测会排除它
var shooter: Node3D

var _age: float = 0.0
var _active: bool = false

# ============================================================
# 生命周期
# ============================================================

func _ready() -> void:
	_build_runtime_nodes()


func _physics_process(delta: float) -> void:
	if not _active:
		return

	var from := global_position
	var to := from + direction * speed * delta
	var hit := _raycast_step(from, to)
	if not hit.is_empty():
		global_position = hit.position
		_impact(hit.collider)
		return

	global_position = to
	_age += delta
	if _age >= life_time:
		queue_free()


# ============================================================
# 初始化
# ============================================================

## 从炮塔传入弹药数据并启动飞行
func setup(start_position: Vector3, forward: Vector3, projectile_speed: float, damage_value: float, radius: float, shell_infusion: String, shot_owner: Node3D, shell_ammo_type: String = "ap") -> Projectile:
	global_position = start_position
	direction = forward.normalized()
	speed = projectile_speed
	damage = damage_value
	blast_radius = radius
	infusion = shell_infusion
	ammo_type = shell_ammo_type
	shooter = shot_owner
	_active = true
	look_at(global_position + direction, Vector3.UP)
	return self


func _build_runtime_nodes() -> void:
	if not has_node("Visual"):
		var mesh := SphereMesh.new()
		mesh.radius = 0.16
		mesh.height = 0.32
		var visual := MeshInstance3D.new()
		visual.name = "Visual"
		visual.mesh = mesh
		visual.material_override = ProceduralVisuals.make_material(Color(1.0, 0.78, 0.32), 0.1, 0.35)
		add_child(visual)

	if not has_node("CollisionShape3D"):
		var shape := SphereShape3D.new()
		shape.radius = 0.18
		var collision := CollisionShape3D.new()
		collision.name = "CollisionShape3D"
		collision.shape = shape
		add_child(collision)


# ============================================================
# 碰撞和伤害
# ============================================================

func _raycast_step(from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collide_with_bodies = true
	query.collide_with_areas = true
	if shooter != null and shooter is CollisionObject3D:
		query.exclude = [shooter.get_rid(), get_rid()]
	else:
		query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)


func _impact(collider: Object) -> void:
	var damage_target := _resolve_damage_target(collider)
	var reported_target: Object = damage_target if damage_target != null else collider
	if damage_target != null:
		damage_target.take_damage(damage, infusion, self)

	if blast_radius > 0.0:
		_apply_blast_damage()

	_spawn_impact_flash()
	emit_signal("impacted", ammo_type, infusion, global_position, blast_radius, reported_target)
	queue_free()


func _resolve_damage_target(collider: Object) -> Object:
	if collider == null:
		return null
	if collider.has_method("take_damage"):
		return collider
	if collider is Node:
		var parent: Node = collider.get_parent()
		if parent != null and parent.has_method("take_damage"):
			return parent
	return null


func _apply_blast_damage() -> void:
	for node in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(node) or not node.has_method("take_damage"):
			continue
		var distance := global_position.distance_to(node.global_position)
		if distance > blast_radius:
			continue
		var falloff := 1.0 - clampf(distance / blast_radius, 0.0, 1.0) * 0.45
		node.take_damage(damage * falloff, infusion, self)


func _spawn_impact_flash() -> void:
	if get_parent() != null:
		var effect: Node3D = ImpactEffectScript.new()
		effect.name = "ImpactEffect"
		get_parent().add_child(effect)
		effect.setup(global_position, ammo_type, blast_radius, infusion)
