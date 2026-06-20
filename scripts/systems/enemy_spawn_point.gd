## EnemySpawnPoint - 关卡敌人出生点
## 负责: 在独立关卡场景里标记敌人类型、位置和朝向
## 路径: res://scripts/systems/enemy_spawn_point.gd
class_name EnemySpawnPoint
extends Marker3D

# ============================================================
# 配置参数
# ============================================================

## 敌人 ID，对应 data/csv/enemy.csv 的 id
@export var enemy_id: String = "patrol_drone"

## 小队 ID，对应 data/csv/squad_ai.csv 的 squad_id
@export var squad_id: String = "default"

## 小队角色，支持 front、flank、harass，也可以填 auto 让 GameDirector 按 CSV 权重分配
@export var squad_role: String = "auto"
