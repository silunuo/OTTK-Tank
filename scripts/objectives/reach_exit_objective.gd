## ReachExitObjective - 到达终点目标
## 负责: 监听出口 Area3D，坦克进入后触发胜利
## 路径: res://scripts/objectives/reach_exit_objective.gd
class_name ReachExitObjective
extends ObjectiveBase

# ============================================================
# 运行时
# ============================================================

## 出口触发区
var exit_area: Area3D

# ============================================================
# 初始化
# ============================================================

func setup(tank_ref: TankController, context: Dictionary = {}) -> void:
	super.setup(tank_ref, context)
	exit_area = context.get("exit_area", null)
	if exit_area != null and not exit_area.body_entered.is_connected(_on_exit_body_entered):
		exit_area.body_entered.connect(_on_exit_body_entered)


func get_objective_label() -> String:
	return "到达终点"


# ============================================================
# 信号响应
# ============================================================

func _on_exit_body_entered(body: Node3D) -> void:
	if finished or body != tank:
		return
	finished = true
	emit_signal("completed", "抵达出口")
