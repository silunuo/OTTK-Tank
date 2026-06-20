## PatrolDrone - 巡逻无人车
## 负责: 与坦克保持中距离、移动射击、被电磁停摆
## 路径: res://scripts/actors/patrol_drone.gd
class_name PatrolDrone
extends EnemyBase

# ============================================================
# 运行时
# ============================================================

var _shoot_timer: float = 0.0
var _recover_timer: float = 0.0
var _attack_committed: bool = false
var _strafe_sign: float = 1.0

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
		_patrol_area(delta, to_tank)
		return
	if _is_ai_state_active("Search"):
		_search_target(delta)
		return
	if _is_ai_state_active("Approach"):
		_move_in_engagement(delta, to_tank, distance)
		return
	if _is_ai_state_active("Flank"):
		_flank_target(delta, to_tank)
		return
	if _is_ai_state_active("Suppress"):
		_suppress_target(delta, to_tank, distance)
		return
	if _is_ai_state_active("Attack"):
		_attack_target()
		return
	if _is_ai_state_active("Retreat"):
		_retreat_target(to_tank)
		return
	if _is_ai_state_active("Regroup"):
		_regroup_with_squad()
		return
	if _is_ai_state_active("Unstuck"):
		_unstuck_move(to_tank)
		return
	if _is_ai_state_active("Recover"):
		_recover_after_attack(delta, to_tank, distance)
		return


func _patrol_area(delta: float, to_tank: Vector3) -> void:
	_shoot_timer = maxf(_shoot_timer - delta, 0.0)
	var sweep := sin(Time.get_ticks_msec() * 0.0012 + float(get_instance_id() % 23)) * 0.8
	var direction := -global_transform.basis.z.rotated(Vector3.UP, sweep)
	if blackboard.memory_timer > 0.0:
		direction = direction.lerp(to_tank, 0.25)
	_move_flat(direction, _effective_move_speed() * data.search_speed_multiplier)


func _search_target(delta: float) -> void:
	_attack_committed = false
	_shoot_timer = maxf(_shoot_timer - delta, 0.0)
	var to_memory := blackboard.last_seen_position - global_position
	var direction := to_memory
	if to_memory.length() < 3.0:
		var sweep := sin(Time.get_ticks_msec() * 0.002 + float(get_instance_id() % 17)) * 0.9
		direction = -global_transform.basis.z.rotated(Vector3.UP, sweep)
	_move_flat(direction, _effective_move_speed() * data.search_speed_multiplier)


func _move_in_engagement(delta: float, to_tank: Vector3, distance: float) -> void:
	_attack_committed = false
	_face_tank()
	_shoot_timer = maxf(_shoot_timer - delta, 0.0)
	var move_direction := Vector3.ZERO
	if distance > data.ideal_distance + 3.0:
		move_direction = to_tank
	elif distance < data.ideal_distance - 3.0:
		move_direction = -to_tank
	else:
		move_direction = to_tank.cross(Vector3.UP) * _strafe_sign
		if Time.get_ticks_msec() % 2200 < 30:
			_strafe_sign *= -1.0

	_move_flat(move_direction, _effective_move_speed())


func _flank_target(delta: float, to_tank: Vector3) -> void:
	_face_tank()
	_shoot_timer = maxf(_shoot_timer - delta, 0.0)
	var side := to_tank.cross(Vector3.UP).normalized() * _strafe_sign
	var flank_target := tank.global_position + side * ai_profile.flank_offset
	_move_flat(flank_target - global_position, _effective_move_speed())
	if _shoot_timer <= 0.0 and blackboard.target_visible:
		_shoot()
		_shoot_timer = data.attack_interval * 1.25


func _suppress_target(delta: float, to_tank: Vector3, _distance: float) -> void:
	_face_tank()
	_shoot_timer = maxf(_shoot_timer - delta, 0.0)
	var side := to_tank.cross(Vector3.UP) * _strafe_sign
	_move_flat(side - to_tank * 0.08, _effective_move_speed() * 0.65)
	if _shoot_timer <= 0.0 and blackboard.target_visible:
		_shoot()
		_shoot_timer = data.attack_interval * 0.85


func _attack_target() -> void:
	velocity = Vector3.ZERO
	move_and_slide()
	_face_tank()
	if _attack_committed:
		return
	_attack_committed = true
	_shoot()
	_shoot_timer = data.attack_interval
	_recover_timer = data.recover_duration
	_send_ai_event(&"tactic_recover")


func _retreat_target(to_tank: Vector3) -> void:
	_face_tank()
	var side := to_tank.cross(Vector3.UP) * _strafe_sign * 0.4
	_move_flat(-to_tank + side, _effective_move_speed())


func _regroup_with_squad() -> void:
	var to_center := blackboard.squad_center - global_position
	if to_center.length() < 2.0:
		velocity = Vector3.ZERO
		move_and_slide()
		return
	_move_flat(to_center, _effective_move_speed() * 0.8)


func _unstuck_move(to_tank: Vector3) -> void:
	var side := to_tank.cross(Vector3.UP).normalized() * -_strafe_sign
	_move_flat(-to_tank + side * 4.0, _effective_move_speed())


func _recover_after_attack(delta: float, to_tank: Vector3, distance: float) -> void:
	_face_tank()
	_shoot_timer = maxf(_shoot_timer - delta, 0.0)
	_recover_timer = maxf(_recover_timer - delta, 0.0)
	var side := to_tank.cross(Vector3.UP) * _strafe_sign
	_move_flat(side - to_tank * 0.15, _effective_move_speed() * 0.75)
	if _recover_timer <= 0.0:
		_send_ai_event(&"tactic_approach")


func _shoot() -> void:
	if projectile_container == null or tank == null:
		return
	var start := global_position + Vector3.UP * 0.75 + (-global_transform.basis.z.normalized()) * 1.1
	var forward := (tank.global_position + Vector3.UP * 0.55 - start).normalized()
	var projectile := Projectile.new()
	projectile.name = "EnemyProjectile"
	projectile.life_time = 5.0
	projectile_container.add_child(projectile)
	projectile.setup(start, forward, data.projectile_speed, data.attack_damage, 0.0, "none", self)


func get_fire_control_signature() -> Dictionary:
	var signature := super.get_fire_control_signature()
	signature["kind"] = "drone"
	signature["threat"] = 0.95
	return signature
