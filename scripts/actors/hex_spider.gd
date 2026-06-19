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
var _leg_roots: Array[Node3D] = []
var _leg_base_angles: Array[float] = []
var _walk_phase: float = 0.0

# ============================================================
# 节点搭建
# ============================================================

func _build_runtime_nodes() -> void:
	if not has_node("Visual"):
		var visual := Node3D.new()
		visual.name = "Visual"
		add_child(visual)
		ProceduralVisuals.add_cylinder(visual, "Core", 0.58, 0.34, Vector3(0.0, 0.38, 0.0), Color(0.36, 0.03, 0.08), 6)
		ProceduralVisuals.add_cylinder(visual, "EyeCluster", 0.18, 0.12, Vector3(0.0, 0.62, -0.38), Color(1.0, 0.25, 0.05), 6)
		for index in range(6):
			var angle := TAU * float(index) / 6.0
			var leg_root := Node3D.new()
			leg_root.name = "LegRoot%d" % index
			leg_root.position = Vector3(cos(angle) * 0.42, 0.31, sin(angle) * 0.42)
			leg_root.rotation.y = -angle
			visual.add_child(leg_root)
			ProceduralVisuals.add_box(leg_root, "UpperLeg", Vector3(0.62, 0.10, 0.10), Vector3(0.34, 0.0, 0.0), Color(0.12, 0.025, 0.035))
			ProceduralVisuals.add_box(leg_root, "LowerLeg", Vector3(0.52, 0.08, 0.08), Vector3(0.86, -0.08, 0.0), Color(0.18, 0.035, 0.045))
			_leg_roots.append(leg_root)
			_leg_base_angles.append(-angle)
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
		_animate_legs(delta, true, true)
		return

	if distance <= attach_distance:
		attached = true
		_attach_side = Vector3(to_tank.x, 0.0, to_tank.z).normalized()
		if _attach_side.length_squared() < 0.01:
			_attach_side = Vector3.RIGHT
		_update_attached(delta)
		_animate_legs(delta, true, true)
		return

	var wobble := sin(Time.get_ticks_msec() * 0.006 + float(get_instance_id() % 13)) * 0.35
	var chase_direction := to_tank.rotated(Vector3.UP, wobble)
	_face_tank()
	_move_flat(chase_direction, _effective_move_speed())
	_animate_legs(delta, true, false)


func _update_attached(delta: float) -> void:
	var offset := -_attach_side.normalized() * 1.85 + Vector3.UP * 0.35
	global_position = tank.global_position + offset
	velocity = Vector3.ZERO
	tank.apply_damage(data.attack_damage * delta, "enemy")


func take_damage(amount: float, infusion: String = "none", source: Node = null) -> void:
	super.take_damage(amount, infusion, source)
	if hp > 0.0 and amount >= 9.0:
		attached = false


func _animate_legs(delta: float, moving: bool, attached_mode: bool) -> void:
	if _leg_roots.is_empty():
		return
	var speed_ratio := _effective_move_speed() / maxf(data.move_speed, 0.01)
	var phase_speed := 8.5 if attached_mode else 5.2
	if not moving:
		phase_speed = 1.0
	_walk_phase += delta * phase_speed * speed_ratio
	for index in range(_leg_roots.size()):
		var root := _leg_roots[index]
		var base_angle := _leg_base_angles[index]
		var side_phase := PI if index % 2 == 0 else 0.0
		var swing := sin(_walk_phase + side_phase) * (0.38 if attached_mode else 0.24)
		var lift := sin(_walk_phase * 2.0 + side_phase) * (0.12 if attached_mode else 0.07)
		root.rotation.y = base_angle + swing
		root.rotation.x = lift


func get_fire_control_signature() -> Dictionary:
	var signature := super.get_fire_control_signature()
	signature["kind"] = "spider"
	signature["attached"] = attached
	signature["threat"] = 1.4 if attached else 1.1
	return signature
