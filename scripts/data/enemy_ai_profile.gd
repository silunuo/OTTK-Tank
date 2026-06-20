## EnemyAIProfile - 敌人自律 AI 数值资源
## 负责: 保存感知、记忆、决策间隔、随机权重和战术距离
## 数据来源: res://data/csv/enemy_ai.csv
## 路径: res://scripts/data/enemy_ai_profile.gd
class_name EnemyAIProfile
extends Resource

# ============================================================
# 感知和记忆
# ============================================================

## 敌人类型 ID，对应 enemy.csv 的 id
@export var enemy_id: String = "patrol_drone"

## 决策最短间隔，单位为秒
@export var decision_min_interval: float = 0.3

## 决策最长间隔，单位为秒
@export var decision_max_interval: float = 0.48

## 目标丢失后保留记忆的时间
@export var memory_duration: float = 4.0

## 视野距离
@export var sight_range: float = 40.0

## 视野角度，单位为度
@export var sight_fov_deg: float = 120.0

## 听觉距离，用于受击和近距离警觉
@export var hearing_range: float = 18.0

## 低血量判断阈值
@export var low_hp_ratio: float = 0.35

## 卡住检测间隔
@export var stuck_check_interval: float = 0.75

## 低于该移动距离视为卡住
@export var stuck_distance: float = 0.55

# ============================================================
# 随机决策权重
# ============================================================

@export var patrol_weight: float = 0.6
@export var search_weight: float = 1.0
@export var approach_weight: float = 1.0
@export var flank_weight: float = 1.0
@export var suppress_weight: float = 1.0
@export var retreat_weight: float = 0.6
@export var regroup_weight: float = 0.7
@export var attack_weight: float = 1.0
@export var pounce_weight: float = 0.0
@export var detach_weight: float = 0.0
@export var unstuck_weight: float = 1.0

# ============================================================
# 战术距离
# ============================================================

## 绕侧目标横向偏移距离
@export var flank_offset: float = 8.0

## 撤退目标距离
@export var retreat_distance: float = 20.0

## 编队归队目标距离
@export var regroup_distance: float = 12.0

## 攻击前预警时间
@export var attack_warning_time: float = 0.35
