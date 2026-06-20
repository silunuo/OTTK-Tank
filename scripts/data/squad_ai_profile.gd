## SquadAIProfile - 敌人编队数值资源
## 负责: 保存小队队形半径、集火、归队和角色分配权重
## 数据来源: res://data/csv/squad_ai.csv
## 路径: res://scripts/data/squad_ai_profile.gd
class_name SquadAIProfile
extends Resource

# ============================================================
# 编队配置
# ============================================================

## 小队 ID，出生点通过 squad_id 使用
@export var squad_id: String = "default"

## UI 和调试面板显示名
@export var display_name: String = "默认小队"

## 队员围绕小队中心的目标半径
@export var formation_radius: float = 10.0

## 向小队中心靠拢的权重
@export var cohesion_weight: float = 0.55

## 多名敌人集火同一目标的权重
@export var focus_fire_weight: float = 0.7

## 前压角色权重
@export var role_front_weight: float = 1.0

## 侧翼角色权重
@export var role_flank_weight: float = 0.8

## 骚扰角色权重
@export var role_harass_weight: float = 0.7

## 低于该血量比例时更容易归队
@export var regroup_hp_ratio: float = 0.35

## 队员共享目标记忆的距离
@export var member_memory_share_radius: float = 18.0
