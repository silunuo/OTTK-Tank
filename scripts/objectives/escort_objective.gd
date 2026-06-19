## EscortObjective - 护送目标预留类
## 负责: 保留护送对象和终点接口，后续关卡可接入
## 路径: res://scripts/objectives/escort_objective.gd
class_name EscortObjective
extends ObjectiveBase

func get_objective_label() -> String:
	return "护送"
