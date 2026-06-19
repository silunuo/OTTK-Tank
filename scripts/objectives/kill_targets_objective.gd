## KillTargetsObjective - 击破目标预留类
## 负责: 保留击破目标接口，后续关卡可接入指定敌人列表
## 路径: res://scripts/objectives/kill_targets_objective.gd
class_name KillTargetsObjective
extends ObjectiveBase

func get_objective_label() -> String:
	return "击破目标"
