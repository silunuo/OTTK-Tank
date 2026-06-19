## HexSpider - 小型六角自律蜘蛛
## 负责: 追击坦克、贴车、持续扣血、被燃烧减速
## 路径: res://scripts/actors/hex_spider.gd
class_name HexSpider
extends EnemyBase

# ============================================================
# 运行时
# ============================================================

## 进入该距离后视为贴车
var attach_distance: float = 2.2

## 是否已经贴在坦克外壳
var attached: bool = false

var _attach_side: Vector3 = Vector3.RIGHT

# ============================================================
# 节点搭建
# ============================================================

func _build_runtime_nodes() -> void:
	if not has_node("Visual"):
		var visual := Node3D.new()
		visual.name = "Visual"
		add_child(visual)
		ProceduralVisuals.add_cylinder(visual, "Core", 0.55, 0.32, Vector3(0.0, 0.35, 0.0), Color(0.48, 0.05, 0.08), 6)
		for index in range(6):
			var angle := TAU * float(index) / 6.0
			var leg := ProceduralVisuals.add_box(visual, "Leg%d" % index, Vector3(0.55, 0.12, 0.12), Vector3(cos(angle) * 0.72, 0.25, sin(angle) * 0.72), Color(0.10, 0.04, 0.04))
			leg.rotation.y = -angle
	if not has_node("CollisionShape3D"):
		ProceduralVisuals.add_box_collision(self, "CollisionShape3D", Vector3(1.25, 0.65, 1.25), Vector3(0.0, 0.35, 0.0))


# ============================================================
# AI
# ============================================================

func _enemy_process(delta: float) -> void:
	if tank == null:
		return
	var to_tank := tank.global_position - global_position
	var distance := to_tank.length()
	if attached:
		_update_attached(delta)
		return

	if distance <= attach_distance:
		attached = true
		_attach_side = Vector3(to_tank.x, 0.0, to_tank.z).normalized()
		if _attach_side.length_squared() < 0.01:
			_attach_side = Vector3.RIGHT
		_update_attached(delta)
		return

	var wobble := sin(Time.get_ticks_msec() * 0.006 + float(get_instance_id() % 13)) * 0.35
	var chase_direction := to_tank.rotated(Vector3.UP, wobble)
	_face_tank()
	_move_flat(chase_direction, _effective_move_speed())


func _update_attached(delta: float) -> void:
	var offset := -_attach_side.normalized() * 1.85 + Vector3.UP * 0.35
	global_position = tank.global_position + offset
	velocity = Vector3.ZERO
	tank.apply_damage(data.attack_damage * delta, "enemy")


func take_damage(amount: float, infusion: String = "none", source: Node = null) -> void:
	super.take_damage(amount, infusion, source)
	if hp > 0.0 and amount >= 9.0:
		attached = false


func get_fire_control_signature() -> Dictionary:
	var signature := super.get_fire_control_signature()
	signature["attached"] = attached
	signature["threat"] = 1.4 if attached else 1.1
	return signature
