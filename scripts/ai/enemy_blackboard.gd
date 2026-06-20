## EnemyBlackboard - 敌人运行时黑板
## 负责: 汇总感知、目标记忆、受击、卡住、小队上下文和当前战术意图
## 数据来源: EnemyAIProfile 和运行时敌人状态
## 路径: res://scripts/ai/enemy_blackboard.gd
class_name EnemyBlackboard
extends RefCounted

# ============================================================
# 目标感知
# ============================================================

## 当前是否能直接看到坦克
var target_visible: bool = false

## 目标记忆剩余时间
var memory_timer: float = 0.0

## 最近一次看到或听到目标的位置
var last_seen_position: Vector3 = Vector3.ZERO

## 当前到目标的距离
var target_distance: float = 0.0

## 当前指向目标的平面方向
var target_direction: Vector3 = Vector3.FORWARD

# ============================================================
# 自身和受击
# ============================================================

## 当前血量比例
var hp_ratio: float = 1.0

## 最近是否被命中
var recently_hit_timer: float = 0.0

## 最近伤害来源位置
var last_damage_position: Vector3 = Vector3.ZERO

## 是否疑似卡住
var stuck: bool = false

## 当前建议战术
var current_tactic: String = "patrol"

## 状态灯 ID，由战术和状态层写入
var lamp_state: String = "idle"

# ============================================================
# 小队上下文
# ============================================================

var squad_id: String = "default"
var squad_role: String = "front"
var squad_center: Vector3 = Vector3.ZERO
var squad_member_count: int = 1

var _stuck_timer: float = 0.0
var _last_stuck_position: Vector3 = Vector3.ZERO


## 每帧刷新感知、记忆和卡住状态
func update(enemy: EnemyBase, tank: TankController, profile: EnemyAIProfile, delta: float) -> void:
	if enemy == null or tank == null or profile == null:
		return
	_update_target_sense(enemy, tank, profile, delta)
	_update_self_state(enemy, profile, delta)
	_update_stuck(enemy, profile, delta)


## 受击时写入短期记忆，敌人会更快转入搜索或反击
func register_damage(enemy: EnemyBase, source: Node) -> void:
	recently_hit_timer = 1.2
	if source is Node3D:
		last_damage_position = (source as Node3D).global_position
		last_seen_position = last_damage_position
	elif enemy != null:
		last_damage_position = enemy.global_position


func _update_target_sense(enemy: EnemyBase, tank: TankController, profile: EnemyAIProfile, delta: float) -> void:
	var to_target := tank.global_position - enemy.global_position
	to_target.y = 0.0
	target_distance = to_target.length()
	target_direction = to_target.normalized() if target_distance > 0.01 else -enemy.global_transform.basis.z.normalized()

	var forward := -enemy.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var dot := clampf(forward.dot(target_direction), -1.0, 1.0)
	var angle_deg := rad_to_deg(acos(dot))
	target_visible = target_distance <= profile.sight_range and angle_deg <= profile.sight_fov_deg * 0.5
	if target_visible:
		last_seen_position = tank.global_position
		memory_timer = profile.memory_duration
	elif target_distance <= profile.hearing_range or recently_hit_timer > 0.0:
		memory_timer = maxf(memory_timer, profile.memory_duration * 0.45)
		last_seen_position = tank.global_position
	else:
		memory_timer = maxf(memory_timer - delta, 0.0)


func _update_self_state(enemy: EnemyBase, profile: EnemyAIProfile, delta: float) -> void:
	hp_ratio = enemy.hp / maxf(enemy.data.hp, 0.01) if enemy.data != null else 1.0
	if recently_hit_timer > 0.0:
		recently_hit_timer = maxf(recently_hit_timer - delta, 0.0)
	if hp_ratio <= profile.low_hp_ratio:
		lamp_state = "retreat"


func _update_stuck(enemy: EnemyBase, profile: EnemyAIProfile, delta: float) -> void:
	_stuck_timer -= delta
	if _stuck_timer > 0.0:
		return
	var moved := enemy.global_position.distance_to(_last_stuck_position)
	stuck = moved < profile.stuck_distance and target_distance > 2.0
	_last_stuck_position = enemy.global_position
	_stuck_timer = profile.stuck_check_interval
