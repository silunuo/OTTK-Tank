## DefendTimerObjective - 防守倒计时预留类
## 负责: 保留倒计时和防守对象接口，后续关卡可接入
## 路径: res://scripts/objectives/defend_timer_objective.gd
class_name DefendTimerObjective
extends ObjectiveBase

func get_objective_label() -> String:
	return "防守倒计时"
