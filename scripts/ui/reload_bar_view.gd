## ReloadBarView - 装填节奏条绘制
## 负责: 显示指针、成功区、边缘区、卡膛状态和临时抖动
## 路径: res://scripts/ui/reload_bar_view.gd
class_name ReloadBarView
extends Control

# ============================================================
# 运行时
# ============================================================

## AmmoSystem 传入的装填状态快照
var state: Dictionary = {}

# ============================================================
# 对外接口
# ============================================================

## 更新显示状态并请求重绘
func set_state(next_state: Dictionary) -> void:
	state = next_state
	queue_redraw()


# ============================================================
# 绘制
# ============================================================

func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	draw_rect(rect, Color(0.05, 0.055, 0.06), true)
	draw_rect(rect, Color(0.24, 0.26, 0.28), false, 2.0)

	if state.is_empty():
		return

	var jam_timer := float(state.get("jam_timer", 0.0))
	if jam_timer > 0.0:
		draw_rect(rect.grow(-4.0), Color(0.7, 0.05, 0.04, 0.65), true)
		return

	if not bool(state.get("active", false)):
		return

	var center := float(state.get("success_center", 0.5))
	var width := float(state.get("success_width", 0.0))
	var edge := float(state.get("edge_width", 0.0))
	_draw_zone(center, width + edge * 2.0, Color(0.75, 0.56, 0.08, 0.85))
	_draw_zone(center, width, Color(0.1, 0.72, 0.28, 0.9))

	var pointer := float(state.get("pointer", 0.0))
	var jitter := float(state.get("jitter", 0.0))
	var jitter_px := randf_range(-jitter, jitter) * size.x
	var x := clampf(pointer * size.x + jitter_px, 2.0, size.x - 2.0)
	draw_line(Vector2(x, 3.0), Vector2(x, size.y - 3.0), Color(0.94, 0.96, 0.9), 3.0)


func _draw_zone(center: float, width: float, color: Color) -> void:
	if width <= 0.0:
		return
	var start := center - width * 0.5
	var end := center + width * 0.5
	if start < 0.0:
		_draw_zone_segment(start + 1.0, 1.0, color)
		_draw_zone_segment(0.0, end, color)
	elif end > 1.0:
		_draw_zone_segment(start, 1.0, color)
		_draw_zone_segment(0.0, end - 1.0, color)
	else:
		_draw_zone_segment(start, end, color)


func _draw_zone_segment(start: float, end: float, color: Color) -> void:
	var x := start * size.x
	var width := maxf((end - start) * size.x, 2.0)
	draw_rect(Rect2(Vector2(x, 5.0), Vector2(width, size.y - 10.0)), color, true)
