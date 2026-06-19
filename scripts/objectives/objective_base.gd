## ObjectiveBase - 关卡目标基类
## 负责: 统一胜利、失败、重置和目标描述接口
## 路径: res://scripts/objectives/objective_base.gd
class_name ObjectiveBase
extends Node

# ============================================================
# 信号
# ============================================================

## 目标完成时发出，GameDirector 切换胜利状态
@warning_ignore("unused_signal")
signal completed(reason: String)

## 目标失败时发出，GameDirector 切换失败状态
@warning_ignore("unused_signal")
signal failed(reason: String)

# ============================================================
# 运行时
# ============================================================

## 坦克引用，目标可以读取它的位置或血量
var tank: TankController

## 目标是否已经结束
var finished: bool = false

# ============================================================
# 初始化
# ============================================================

## 设置目标依赖
func setup(tank_ref: TankController, _context: Dictionary = {}) -> void:
	tank = tank_ref


## 重开关卡时恢复目标状态
func reset_runtime_state() -> void:
	finished = false


## UI 显示目标名
func get_objective_label() -> String:
	return "目标"
