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
