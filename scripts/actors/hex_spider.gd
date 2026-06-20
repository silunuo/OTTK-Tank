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
var _upper_joints: Array[Node3D] = []
var _lower_joints: Array[Node3D] = []
var _foot_joints: Array[Node3D] = []
var _leg_base_angles: Array[float] = []
var _walk_phase: float = 0.0
var _recover_timer: float = 0.0

# ============================================================
# 节点搭建
# ============================================================

func _build_runtime_nodes() -> void:
	if not has_node("Visual"):
		_leg_roots.clear()
		_upper_joints.clear()
		_lower_joints.clear()
		_foot_joints.clear()
		_leg_base_angles.clear()
		var visual := Node3D.new()
		visual.name = "Visual"
		visual.scale = Vector3.ONE * (data.body_scale if data != null else 1.0)
		add_child(visual)
		ProceduralVisuals.add_cylinder(visual, "Core", 0.58, 0.34, Vector3(0.0, 0.38, 0.0), Color(0.36, 0.03, 0.08), 6)
		ProceduralVisuals.add_cylinder(visual, "EyeCluster", 0.18, 0.12, Vector3(0.0, 0.62, -0.38), Color(1.0, 0.25, 0.05), 6)
		for index in range(6):
			var angle := TAU * float(index) / 6.0
			var leg_root := Node3D.new()
			leg_root.name = "HipRoot%d" % index
			leg_root.position = Vector3(cos(angle) * 0.42, 0.31, sin(angle) * 0.42)
			leg_root.rotation.y = -angle
			visual.add_child(leg_root)

			var upper_joint := Node3D.new()
			upper_joint.name = "UpperJoint"
			leg_root.add_child(upper_joint)
			ProceduralVisuals.add_box(upper_joint, "UpperLeg", Vector3(0.56, 0.11, 0.11), Vector3(0.28, 0.0, 0.0), Color(0.12, 0.025, 0.035))

			var lower_joint := Node3D.new()
			lower_joint.name = "LowerJoint"
			lower_joint.position = Vector3(0.55, -0.03, 0.0)
			upper_joint.add_child(lower_joint)
			ProceduralVisuals.add_box(lower_joint, "LowerLeg", Vector3(0.48, 0.09, 0.09), Vector3(0.24, -0.03, 0.0), Color(0.18, 0.035, 0.045))

			var foot_joint := Node3D.new()
			foot_joint.name = "Foot"
			foot_joint.position = Vector3(0.50, -0.12, 0.0)
			lower_joint.add_child(foot_joint)
			ProceduralVisuals.add_box(foot_joint, "FootPad", Vector3(0.22, 0.08, 0.18), Vector3(0.08, -0.02, 0.0), Color(0.08, 0.015, 0.02))

			_leg_roots.append(leg_root)
			_upper_joints.append(upper_joint)
			_lower_joints.append(lower_joint)
			_foot_joints.append(foot_joint)
			_leg_base_angles.append(-angle)
	if not has_node("CollisionShape3D"):
		ProceduralVisuals.add_box_collision(self, "CollisionShape3D", Vector3(1.25, 0.65, 1.25), Vector3(0.0, 0.35, 0.0))
	_build_state_lamp()


# ============================================================
# AI
# ============================================================

func _enemy_process(delta: float) -> void:
	if tank == null or data == null:
		return
	var to_tank := tank.global_position - global_position
	var distance := to_tank.length()
	if _is_ai_state_active("Patrol"):
		_lurk_or_patrol(delta, to_tank)
		return
	if _is_ai_state_active("Search"):
		_search_target(delta)
		return
	if _is_ai_state_active("Approach"):
		_chase_target(delta, to_tank, distance)
		return
	if _is_ai_state_active("Flank"):
		_flank_target(delta, to_tank)
		return
	if _is_ai_state_active("Pounce"):
		_pounce_target(delta, to_tank, distance)
		return
	if _is_ai_state_active("Attack"):
		_attack_attached(delta, to_tank)
		return
	if _is_ai_state_active("Retreat"):
		_retreat_target(delta, to_tank)
		return
	if _is_ai_state_active("Regroup"):
		_regroup_with_squad(delta)
		return
	if _is_ai_state_active("Unstuck"):
		_unstuck_move(delta, to_tank)
		return
	if _is_ai_state_active("Recover"):
		_recover_after_detach(delta, to_tank, distance)
		return


func _lurk_or_patrol(delta: float, to_tank: Vector3) -> void:
	attached = false
	var sweep := sin(Time.get_ticks_msec() * 0.0018 + float(get_instance_id() % 29)) * 0.55
	var direction := -global_transform.basis.z.rotated(Vector3.UP, sweep)
	if blackboard.memory_timer > 0.0:
		direction = direction.lerp(to_tank, 0.35)
	_move_flat(direction, _effective_move_speed() * data.search_speed_multiplier)
	_animate_legs(delta, true, false)


func _search_target(delta: float) -> void:
	attached = false
	var to_memory := blackboard.last_seen_position - global_position
	var search_direction := to_memory
	if to_memory.length() < 2.4:
		var sweep := sin(Time.get_ticks_msec() * 0.002 + float(get_instance_id() % 19)) * 0.85
		search_direction = -global_transform.basis.z.rotated(Vector3.UP, sweep)
	_move_flat(search_direction, _effective_move_speed() * data.search_speed_multiplier)
	_animate_legs(delta, true, false)


func _chase_target(delta: float, to_tank: Vector3, distance: float) -> void:
	attached = false
	if distance <= _get_attach_distance():
		_send_ai_event(&"tactic_attack")
		return
	var wobble := sin(Time.get_ticks_msec() * 0.006 + float(get_instance_id() % 13)) * 0.35
	var chase_direction := to_tank.rotated(Vector3.UP, wobble)
	_face_tank()
	_move_flat(chase_direction, _effective_move_speed())
	_animate_legs(delta, true, false)


func _flank_target(delta: float, to_tank: Vector3) -> void:
	attached = false
	var side := to_tank.cross(Vector3.UP).normalized()
	var flank_target := tank.global_position + side * ai_profile.flank_offset
	_face_tank()
	_move_flat(flank_target - global_position, _effective_move_speed() * 1.05)
	_animate_legs(delta, true, false)


func _pounce_target(delta: float, to_tank: Vector3, distance: float) -> void:
	attached = false
	_face_tank()
	if distance <= _get_attach_distance() * 1.25:
		_send_ai_event(&"tactic_attack")
		return
	_move_flat(to_tank, _effective_move_speed() * 1.35)
	_animate_legs(delta, true, false)


func _attack_attached(delta: float, to_tank: Vector3) -> void:
	if not attached:
		attached = true
		blackboard.lamp_state = "attached"
		_attach_side = Vector3(to_tank.x, 0.0, to_tank.z).normalized()
		if _attach_side.length_squared() < 0.01:
			_attach_side = Vector3.RIGHT
	_update_attached(delta)
	_animate_legs(delta, true, true)


func _retreat_target(delta: float, to_tank: Vector3) -> void:
	attached = false
	var side := to_tank.cross(Vector3.UP) * 0.35
	_move_flat(-to_tank + side, _effective_move_speed() * 0.85)
	_animate_legs(delta, true, false)


func _regroup_with_squad(delta: float) -> void:
	attached = false
	var to_center := blackboard.squad_center - global_position
	_move_flat(to_center, _effective_move_speed() * 0.75)
	_animate_legs(delta, true, false)


func _unstuck_move(delta: float, to_tank: Vector3) -> void:
	attached = false
	var side := to_tank.cross(Vector3.UP).normalized()
	_move_flat(-to_tank + side * 4.0, _effective_move_speed())
	_animate_legs(delta, true, false)


func _recover_after_detach(delta: float, to_tank: Vector3, distance: float) -> void:
	attached = false
	_recover_timer = maxf(_recover_timer - delta, 0.0)
	var away := -to_tank
	var side := to_tank.cross(Vector3.UP) * 0.35
	_face_tank()
	_move_flat(away + side, _effective_move_speed() * 0.55)
	_animate_legs(delta, true, false)
	if _recover_timer <= 0.0:
		_send_ai_event(&"tactic_approach")


func _update_attached(delta: float) -> void:
	var offset := -_attach_side.normalized() * 1.85 + Vector3.UP * 0.35
	global_position = tank.global_position + offset
	velocity = Vector3.ZERO
	tank.apply_damage(data.attack_damage * delta, "enemy")


func take_damage(amount: float, infusion: String = "none", source: Node = null) -> void:
	super.take_damage(amount, infusion, source)
	if hp > 0.0 and (amount >= 9.0 or infusion == "electro"):
		attached = false
		_recover_timer = data.recover_duration if data != null else 0.55
		_send_ai_event(&"tactic_recover")


func _get_attach_distance() -> float:
	if data != null and data.attach_distance > 0.0:
		return data.attach_distance
	return attach_distance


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
		var upper := _upper_joints[index]
		var lower := _lower_joints[index]
		var foot := _foot_joints[index]
		var base_angle := _leg_base_angles[index]
		var side_phase := PI if index % 2 == 0 else 0.0
		var swing := sin(_walk_phase + side_phase) * (0.38 if attached_mode else 0.24)
		var lift_wave := sin(_walk_phase * 2.0 + side_phase)
		var lift := lift_wave * (0.22 if attached_mode else 0.14)
		var step_height := maxf(lift_wave, 0.0) * (0.16 if attached_mode else 0.09)
		root.rotation.y = base_angle + swing
		root.rotation.x = lift * 0.35
		upper.rotation.z = -0.24 + lift
		lower.rotation.z = 0.58 - lift * 1.45
		foot.position.y = -0.12 + step_height


func get_fire_control_signature() -> Dictionary:
	var signature := super.get_fire_control_signature()
	signature["kind"] = "spider"
	signature["attached"] = attached
	signature["threat"] = 1.4 if attached else 1.1
	return signature
