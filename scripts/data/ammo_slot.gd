## AmmoSlot - 弹药队列中的单发炮弹
## 负责: 保存弹种、灌注、伤害倍率和超压标记
## 路径: res://scripts/data/ammo_slot.gd
class_name AmmoSlot
extends RefCounted

# ============================================================
# 运行时
# ============================================================

## 弹药 ID，对应 AmmoData.id
var ammo_type: String = "ap"

## 灌注类型: none / electro / fire
var infusion: String = "none"

## 伤害倍率，普通炮弹为 1.0
var damage_mult: float = 1.0

## 超压开火会提高伤害、弹速、热量和后坐力
var overpressure: bool = false

## 缓存弹药资源，避免开火时再查表
var ammo_data: AmmoData

## 创建队列弹药
func setup(data: AmmoData, shell_infusion: String = "none") -> AmmoSlot:
	ammo_data = data
	ammo_type = data.id
	infusion = shell_infusion
	return self
