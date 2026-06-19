## EnemyData - 敌人数值资源
## 负责: 记录血量、移动、攻击和火控显示参数
## 路径: res://scripts/data/enemy_data.gd
class_name EnemyData
extends Resource

# ============================================================
# 配置参数
# ============================================================

## 敌人内部 ID
@export var id: String = "patrol_drone"

## UI 显示名
@export var display_name: String = "敌人"

## 初始血量
@export var hp: float = 60.0

## 移动速度，单位为米/秒
@export var move_speed: float = 7.0

## 单次或每秒攻击伤害
@export var attack_damage: float = 8.0

## 攻击间隔，单位为秒
@export var attack_interval: float = 2.2

## 发现坦克的距离
@export var detection_range: float = 45.0

## 火控舷窗红点大小修正
@export var fire_control_size_bias: float = 1.0

## 火控舷窗威胁圈倍率
@export var threat: float = 1.0

## 程序化模型缩放倍率
@export var body_scale: float = 1.0

## 受击闪色持续时间
@export var hit_flash_time: float = 0.14

## 死亡残骸保留时间
@export var death_debris_time: float = 0.8
