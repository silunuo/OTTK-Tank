## EnemyDecisionBrain - 敌人随机权重决策脑
## 负责: 按 EnemyAIProfile 权重、目标记忆、小队角色和自身状态选择战术意图
## 输出: patrol/search/approach/flank/suppress/retreat/regroup/attack/pounce/detach/unstuck
## 路径: res://scripts/ai/enemy_decision_brain.gd
class_name EnemyDecisionBrain
extends RefCounted

# ============================================================
# 运行时
# ============================================================

## 当前决策冷却，归零后重新抽取战术
var decision_timer: float = 0.0

## 随机数生成器，按敌人实例和 CSV 形成稳定但不死板的随机序列
var rng := RandomNumberGenerator.new()


## 初始化随机种子
func setup(seed_value: int) -> void:
	rng.seed = seed_value
	decision_timer = 0.0


## 到达决策间隔后输出新战术，否则返回当前战术
func update(profile: EnemyAIProfile, squad: SquadAIProfile, blackboard: EnemyBlackboard, delta: float) -> String:
	if profile == null or blackboard == null:
		return "patrol"
	decision_timer -= delta
	if decision_timer > 0.0:
		return blackboard.current_tactic
	decision_timer = rng.randf_range(profile.decision_min_interval, profile.decision_max_interval)
	blackboard.current_tactic = _choose_tactic(profile, squad, blackboard)
	blackboard.lamp_state = _lamp_for_tactic(blackboard.current_tactic)
	return blackboard.current_tactic


func _choose_tactic(profile: EnemyAIProfile, squad: SquadAIProfile, blackboard: EnemyBlackboard) -> String:
	if blackboard.stuck:
		return _choose_weighted({"unstuck": profile.unstuck_weight, "retreat": profile.retreat_weight * 0.35})

	if blackboard.hp_ratio <= profile.low_hp_ratio:
		return _choose_weighted({
			"retreat": profile.retreat_weight * 1.8,
			"regroup": profile.regroup_weight * _squad_weight(squad),
			"flank": profile.flank_weight * 0.35
		})

	if blackboard.target_visible:
		if profile.pounce_weight > 0.0 and blackboard.target_distance < 8.0:
			return _choose_weighted({
				"pounce": profile.pounce_weight,
				"flank": profile.flank_weight,
				"attack": profile.attack_weight
			})
		return _choose_weighted({
			"approach": profile.approach_weight if blackboard.target_distance > 16.0 else profile.approach_weight * 0.35,
			"flank": profile.flank_weight * _role_flank_factor(blackboard),
			"suppress": profile.suppress_weight,
			"attack": profile.attack_weight,
			"regroup": profile.regroup_weight * _squad_weight(squad) * 0.35
		})

	if blackboard.memory_timer > 0.0:
		return _choose_weighted({
			"search": profile.search_weight,
			"flank": profile.flank_weight * 0.45,
			"regroup": profile.regroup_weight * _squad_weight(squad) * 0.4
		})

	return _choose_weighted({
		"patrol": profile.patrol_weight,
		"search": profile.search_weight * 0.35,
		"regroup": profile.regroup_weight * _squad_weight(squad) * 0.25
	})


func _choose_weighted(weights: Dictionary) -> String:
	var total := 0.0
	for key in weights.keys():
		total += maxf(float(weights[key]), 0.0)
	if total <= 0.0:
		return "patrol"
	var roll := rng.randf() * total
	for key in weights.keys():
		roll -= maxf(float(weights[key]), 0.0)
		if roll <= 0.0:
			return str(key)
	return str(weights.keys().front())


func _squad_weight(squad: SquadAIProfile) -> float:
	return squad.cohesion_weight if squad != null else 0.5


func _role_flank_factor(blackboard: EnemyBlackboard) -> float:
	if blackboard.squad_role == "flank":
		return 1.45
	if blackboard.squad_role == "harass":
		return 1.15
	return 0.8


func _lamp_for_tactic(tactic: String) -> String:
	match tactic:
		"search":
			return "search"
		"approach":
			return "track"
		"flank":
			return "flank"
		"suppress", "attack", "pounce":
			return "attack"
		"retreat":
			return "retreat"
		"regroup":
			return "regroup"
		"unstuck":
			return "disabled"
		"detach":
			return "attached"
		_:
			return "patrol"
