## CombatFeedbackSystem - 命中和受击可视反馈
## 负责: 生成 3D 伤害数字、临时血条和命中抖动反馈
## 路径: res://scripts/systems/combat_feedback_system.gd
class_name CombatFeedbackSystem
extends Node3D

# ============================================================
# 运行时
# ============================================================

## CSV 注册表提供反馈颜色和时间
var csv_registry: CsvDataRegistry

# ============================================================
# 初始化
# ============================================================

func setup(registry: CsvDataRegistry) -> void:
	csv_registry = registry

# ============================================================
# 反馈
# ============================================================

## 敌人受击时生成伤害数字和血条
func show_enemy_damage(enemy: EnemyBase, amount: float, hp_before: float, hp_after: float, _infusion: String) -> void:
	if enemy == null or not is_instance_valid(enemy):
		return
	var origin := enemy.global_position + Vector3.UP * 1.35
	var max_hp := enemy.data.hp if enemy.data != null else maxf(maxf(hp_before, hp_after), 1.0)
	_spawn_damage_label(origin, amount)
	_spawn_hp_bar(origin + Vector3.UP * 0.34, hp_after / maxf(max_hp, 0.01))


func _spawn_damage_label(world_position: Vector3, amount: float) -> void:
	var label := Label3D.new()
	label.name = "DamageLabel"
	label.text = "-%d" % roundi(amount)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 42
	label.modulate = Color(1.0, 0.28, 0.08)
	add_child(label)
	label.global_position = world_position
	var tween := label.create_tween()
	tween.tween_property(label, "global_position", world_position + Vector3.UP * 0.75, 0.55)
	tween.parallel().tween_property(label, "modulate:a", 0.0, 0.55)
	tween.tween_callback(label.queue_free)


func _spawn_hp_bar(world_position: Vector3, hp_ratio: float) -> void:
	var root := Node3D.new()
	root.name = "EnemyHpBar"
	add_child(root)
	root.global_position = world_position
	ProceduralVisuals.add_box(root, "Back", Vector3(1.1, 0.08, 0.05), Vector3.ZERO, Color(0.03, 0.03, 0.03))
	var fill := ProceduralVisuals.add_box(root, "Fill", Vector3(1.08 * clampf(hp_ratio, 0.0, 1.0), 0.09, 0.06), Vector3(-0.54 + 0.54 * clampf(hp_ratio, 0.0, 1.0), 0.01, 0.0), Color(1.0, 0.18, 0.08))
	fill.name = "Fill"
	var tween := root.create_tween()
	tween.tween_interval(0.8)
	tween.tween_callback(root.queue_free)
