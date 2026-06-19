## AmmoData - 炮弹数值资源
## 负责: 记录伤害、弹速、爆炸、霰弹、后坐力、热量和装填难度
## 路径: res://scripts/data/ammo_data.gd
class_name AmmoData
extends Resource

# ============================================================
# 配置参数
# ============================================================

## 弹药内部 ID，用于队列、输入和调试显示
@export var id: String = "ap"

## UI 显示名
@export var display_name: String = "穿甲弹"

## 单发或单颗弹丸伤害
@export var damage: float = 38.0

## 炮弹飞行速度，单位为米/秒
@export var projectile_speed: float = 34.0

## 爆炸半径，0 表示只处理直接命中
@export var blast_radius: float = 0.0

## 霰弹弹丸数量，1 表示普通炮弹
@export var pellet_count: int = 1

## 霰弹扇形角度，单位为度
@export var spread_angle: float = 0.0

## 开火后坐力强度，会影响坦克速度和稳定度
@export var recoil: float = 0.55

## 开火增加的炮管热量
@export var heat: float = 12.0

## 装填难度倍率，越高成功区越窄
@export var reload_difficulty: float = 1.0

## 命中特效世界尺寸倍率，来自 CSV
@export var impact_effect_scale: float = 1.0

## 命中特效播放时长，单位为秒
@export var impact_effect_time: float = 0.28
