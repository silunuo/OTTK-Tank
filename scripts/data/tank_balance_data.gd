## TankBalanceData - 坦克核心数值资源
## 负责: 记录移动、漂移、稳定度、血量、热量和能量的默认参数
## 路径: res://scripts/data/tank_balance_data.gd
class_name TankBalanceData
extends Resource

# ============================================================
# 移动参数
# ============================================================

## 最大前进速度，单位为米/秒
@export var max_speed: float = 18.0

## 前进加速度
@export var acceleration: float = 22.0

## 最大倒车速度
@export var reverse_speed: float = 9.0

## 刹车力度
@export var brake_force: float = 30.0

## 普通转向速度，单位为度/秒
@export var turn_rate_deg: float = 95.0

## 漂移额外转向倍率
@export var drift_turn_rate_bonus: float = 0.45

## 达到最大速度此比例后才允许漂移
@export var drift_speed_threshold: float = 0.70

## 转向输入达到此比例后才允许漂移
@export var drift_turn_threshold: float = 0.60

## 漂移期间稳定度损失
@export var drift_stability_loss: float = 25.0

## 稳定度恢复速度
@export var stability_recover: float = 30.0

# ============================================================
# 生存和能量
# ============================================================

## 坦克最大血量
@export var tank_hp_max: float = 220.0

## 能量槽上限
@export var energy_max: float = 100.0

## 能量自动恢复速度
@export var energy_auto_regen: float = 3.0

## 按速度累计引擎热量的倍率
@export var engine_heat_gain: float = 4.0

## 引擎自然冷却速度
@export var engine_heat_cool: float = 6.0

## 炮管自然冷却速度
@export var cannon_heat_cool: float = 8.0
