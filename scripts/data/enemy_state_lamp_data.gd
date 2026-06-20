## EnemyStateLampData - 敌人状态灯显示资源
## 负责: 保存状态灯颜色、自发光强度和闪烁速度
## 数据来源: res://data/csv/enemy_state_lamps.csv
## 路径: res://scripts/data/enemy_state_lamp_data.gd
class_name EnemyStateLampData
extends Resource

# ============================================================
# 状态灯配置
# ============================================================

## 状态 ID，对应 AI 状态或战术意图
@export var state_id: String = "idle"

## 调试显示名
@export var display_name: String = "待机"

## 状态灯颜色
@export var color: Color = Color(0.25, 0.55, 0.45)

## 材质 emission 强度
@export var emission: float = 0.7

## 闪烁速度，0 表示常亮
@export var blink_speed: float = 0.0
