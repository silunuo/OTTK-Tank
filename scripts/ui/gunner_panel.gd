## GunnerPanel - 右侧炮手控制台
## 负责: 创建火控舷窗、弹药队列、装填条、状态表、功能按钮、大红键和调试文本
## 路径: res://scripts/ui/gunner_panel.gd
class_name GunnerPanel
extends Control

# ============================================================
# 信号
# ============================================================

## 大红键被鼠标点击后发出，GameDirector 处理自爆流程
signal red_self_destruct_pressed()

## 功能按钮成功触发时发出，音频系统播放按钮反馈
signal function_button_used(function_id: String)

# ============================================================
# 运行时
# ============================================================

var tank: TankController
var turret: TurretController
var ammo_system: AmmoSystem
var fault_system: FaultSystem
var csv_registry: CsvDataRegistry
var objective_label: String = "到达终点"

var fire_control: FireControlWindow
var reload_bar: ReloadBarView
var hp_bar: ProgressBar
var engine_heat_bar: ProgressBar
var cannon_heat_bar: ProgressBar
var stability_bar: ProgressBar
var energy_bar: ProgressBar
var queue_label: Label
var status_label: Label
var fault_label: Label
var debug_label: Label
var event_label: Label
var failure_label: Label
var function_button_grid: GridContainer
var _ui_built: bool = false
var _event_timer: float = 0.0
var _reload_was_jammed: bool = false
var _function_rows: Dictionary = {}
var _function_buttons: Dictionary = {}
var _function_cooldowns: Dictionary = {}
var _function_action_ids := {
	"gunner_function_1": "force_cooldown",
	"gunner_function_2": "overpressure",
	"gunner_function_3": "quick_reload",
	"gunner_function_4": "repair",
	"gunner_function_5": "stabilize",
	"gunner_function_6": "clear_jam"
}

# ============================================================
# 生命周期
# ============================================================

func _ready() -> void:
	_build_ui()


func _process(delta: float) -> void:
	_read_function_hotkeys()
	_update_event_timer(delta)
	_update_function_buttons(delta)
	if tank == null:
		return
	_update_status_text()


# ============================================================
# 初始化
# ============================================================

## 设置 UI 依赖并连接系统信号
func setup(tank_ref: TankController, turret_ref: TurretController, ammo_ref: AmmoSystem, fault_ref: FaultSystem, registry: CsvDataRegistry, enemy_root: Node3D, objective_text: String) -> void:
	if not _ui_built:
		_build_ui()
	tank = tank_ref
	turret = turret_ref
	ammo_system = ammo_ref
	fault_system = fault_ref
	csv_registry = registry
	objective_label = objective_text
	fire_control.setup(tank, turret, enemy_root)
	_rebuild_function_buttons()
	ammo_system.queue_changed.connect(_on_queue_changed)
	ammo_system.reload_changed.connect(_on_reload_changed)
	ammo_system.dry_fire.connect(_on_dry_fire)
	ammo_system.fired.connect(_on_fired)
	ammo_system.infusion_applied.connect(_on_infusion_applied)
	ammo_system.gunner_disrupted.connect(_on_gunner_disrupted)
	fault_system.fault_changed.connect(_on_fault_changed)
	fault_system.repair_changed.connect(_on_repair_changed)
	_on_queue_changed(ammo_system.get_queue_snapshot())
	_on_fault_changed(fault_system.get_summary())


# ============================================================
# UI 搭建
# ============================================================

func _build_ui() -> void:
	if _ui_built:
		return
	_ui_built = true
	anchor_left = 0.7
	anchor_top = 0.0
	anchor_right = 1.0
	anchor_bottom = 1.0
	offset_left = 0.0
	offset_top = 0.0
	offset_right = 0.0
	offset_bottom = 0.0

	var panel := PanelContainer.new()
	panel.name = "ConsoleFrame"
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	add_child(panel)

	var margin := MarginContainer.new()
	margin.name = "ConsoleMargin"
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(margin)

	var root := VBoxContainer.new()
	root.name = "ConsoleLayout"
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 8)
	margin.add_child(root)

	var fire_section := _make_section(root, "FireControlSection", "火控舷窗")

	fire_control = FireControlWindow.new()
	fire_control.name = "FireControlWindow"
	fire_control.custom_minimum_size = Vector2(0.0, 250.0)
	fire_section.add_child(fire_control)

	var ammo_section := _make_section(root, "AmmoSection", "弹药 / 装填")

	queue_label = _make_label("队列: 空 / 空 / 空")
	ammo_section.add_child(queue_label)

	reload_bar = ReloadBarView.new()
	reload_bar.name = "ReloadBar"
	reload_bar.custom_minimum_size = Vector2(0.0, 34.0)
	ammo_section.add_child(reload_bar)

	var status_section := _make_section(root, "StatusSection", "车辆状态")
	var status_grid := GridContainer.new()
	status_grid.name = "StatusGrid"
	status_grid.columns = 2
	status_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_grid.add_theme_constant_override("h_separation", 8)
	status_grid.add_theme_constant_override("v_separation", 4)
	status_section.add_child(status_grid)

	hp_bar = _make_bar("血量", status_grid)
	engine_heat_bar = _make_bar("引擎热量", status_grid)
	cannon_heat_bar = _make_bar("炮管热量", status_grid)
	stability_bar = _make_bar("稳定度", status_grid)
	energy_bar = _make_bar("能量", status_grid)

	status_label = _make_label("")
	status_label.add_theme_font_size_override("font_size", 13)
	status_section.add_child(status_label)

	debug_label = _make_label("")
	debug_label.add_theme_font_size_override("font_size", 12)
	debug_label.add_theme_color_override("font_color", Color(0.66, 0.74, 0.72))
	status_section.add_child(debug_label)

	var function_section := _make_section(root, "FunctionSection", "故障 / 功能")

	fault_label = _make_label("故障: 无")
	function_section.add_child(fault_label)

	function_button_grid = GridContainer.new()
	function_button_grid.name = "FunctionPanel"
	function_button_grid.columns = 3
	function_button_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	function_button_grid.add_theme_constant_override("h_separation", 6)
	function_button_grid.add_theme_constant_override("v_separation", 6)
	function_section.add_child(function_button_grid)

	var spacer := Control.new()
	spacer.name = "ConsoleSpacer"
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(spacer)

	event_label = _make_label("")
	event_label.name = "EventHint"
	event_label.custom_minimum_size = Vector2(0.0, 28.0)
	event_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	event_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	event_label.add_theme_font_size_override("font_size", 18)
	event_label.add_theme_color_override("font_color", Color(0.9, 0.96, 1.0))
	root.add_child(event_label)

	failure_label = _make_label("")
	failure_label.name = "ResultLabel"
	failure_label.custom_minimum_size = Vector2(0.0, 74.0)
	failure_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	failure_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	failure_label.add_theme_font_size_override("font_size", 56)
	failure_label.add_theme_color_override("font_color", Color(1.0, 0.02, 0.0))
	root.add_child(failure_label)

	var red_button := Button.new()
	red_button.name = "RedSelfDestructButton"
	red_button.text = "后备隐藏能源"
	red_button.custom_minimum_size = Vector2(0.0, 56.0)
	red_button.add_theme_color_override("font_color", Color.WHITE)
	red_button.pressed.connect(func() -> void: emit_signal("red_self_destruct_pressed"))
	root.add_child(red_button)


func _make_section(root: VBoxContainer, section_name: String, title: String) -> VBoxContainer:
	var section := VBoxContainer.new()
	section.name = section_name
	section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	section.add_theme_constant_override("separation", 4)
	root.add_child(section)

	var title_label := _make_label(title)
	title_label.add_theme_font_size_override("font_size", 14)
	title_label.add_theme_color_override("font_color", Color(0.72, 0.82, 0.78))
	section.add_child(title_label)
	return section


func _make_label(text_value: String) -> Label:
	var label := Label.new()
	label.text = text_value
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _make_bar(label_text: String, root: Container) -> ProgressBar:
	var label := _make_label(label_text)
	label.custom_minimum_size = Vector2(76.0, 0.0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	root.add_child(label)
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = 100.0
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.custom_minimum_size = Vector2(0.0, 18.0)
	root.add_child(bar)
	return bar


func _add_function_button(root: GridContainer, text_value: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text_value
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size = Vector2(0.0, 32.0)
	button.pressed.connect(callback)
	root.add_child(button)
	return button


func _rebuild_function_buttons() -> void:
	if function_button_grid == null or csv_registry == null:
		return
	for child in function_button_grid.get_children():
		child.queue_free()
	_function_rows.clear()
	_function_buttons.clear()
	for record in csv_registry.get_rows("function_buttons"):
		var row := record as Dictionary
		var id := csv_registry.get_string(row, "id")
		var hotkey := csv_registry.get_string(row, "hotkey")
		var display_name := csv_registry.get_string(row, "display_name")
		_function_rows[id] = row
		_function_cooldowns[id] = 0.0
		var button := _add_function_button(function_button_grid, "%s %s" % [hotkey, display_name], _activate_function_button.bind(id))
		button.add_theme_color_override("font_color", csv_registry.get_color_hex(row, "ui_color", Color.WHITE))
		_function_buttons[id] = button


# ============================================================
# 刷新
# ============================================================

func _update_status_text() -> void:
	hp_bar.max_value = tank.balance_data.tank_hp_max
	hp_bar.value = tank.hp
	engine_heat_bar.value = tank.engine_heat
	cannon_heat_bar.value = tank.cannon_heat
	stability_bar.value = tank.stability
	energy_bar.max_value = tank.balance_data.energy_max
	energy_bar.value = tank.energy

	status_label.text = "目标: %s\n弹种: %s  灌注: %s\n速度: %.1f  漂移: %s" % [
		objective_label,
		ammo_system.selected_ammo_id if ammo_system != null else "",
		ammo_system.pending_infusion if ammo_system != null else "none",
		tank.current_speed,
		"是" if tank.drift_active else "否"
	]

	if turret != null and ammo_system != null and fault_system != null:
		debug_label.text = "炮塔 %.0f -> %.0f\n队列数 %d  敌人数 %d\n故障 %s" % [
			rad_to_deg(turret.target_yaw),
			rad_to_deg(turret.actual_yaw),
			ammo_system.ammo_queue.size(),
			get_tree().get_nodes_in_group("enemies").size(),
			fault_system.get_summary().get("worst_name", "无")
		]


func _update_function_buttons(delta: float) -> void:
	for id in _function_cooldowns.keys():
		var cooldown := maxf(float(_function_cooldowns[id]) - delta, 0.0)
		_function_cooldowns[id] = cooldown
		var button := _function_buttons.get(id, null) as Button
		var row := _function_rows.get(id, {}) as Dictionary
		if button == null or row.is_empty() or csv_registry == null:
			continue
		var hotkey := csv_registry.get_string(row, "hotkey")
		var display_name := csv_registry.get_string(row, "display_name")
		button.disabled = cooldown > 0.0
		button.text = "%s %s %.0f" % [hotkey, display_name, ceilf(cooldown)] if cooldown > 0.0 else "%s %s" % [hotkey, display_name]


func _read_function_hotkeys() -> void:
	if tank == null or csv_registry == null:
		return
	for action_name in _function_action_ids.keys():
		if Input.is_action_just_pressed(action_name):
			_activate_function_button(str(_function_action_ids[action_name]))


func _activate_function_button(function_id: String) -> void:
	if tank == null or ammo_system == null or turret == null or csv_registry == null:
		return
	var row := _function_rows.get(function_id, {}) as Dictionary
	if row.is_empty():
		return
	if float(_function_cooldowns.get(function_id, 0.0)) > 0.0:
		show_event("功能冷却中", Color(1.0, 0.52, 0.08), 0.8)
		return
	var cost := csv_registry.get_float(row, "cost", 0.0)
	if cost > 0.0 and not tank.spend_energy(cost):
		show_event("能量不足", Color(1.0, 0.28, 0.08), 0.9)
		return

	match function_id:
		"force_cooldown":
			ammo_system.force_cooldown()
		"overpressure":
			ammo_system.enable_overpressure()
		"quick_reload":
			ammo_system.enable_quick_reload()
		"repair":
			_on_repair_button_pressed()
		"stabilize":
			turret.apply_turret_stabilize(csv_registry.get_float(row, "duration", 1.5))
		"clear_jam":
			ammo_system.clear_jam()
		_:
			return

	_function_cooldowns[function_id] = csv_registry.get_float(row, "cooldown", 0.0)
	show_event("功能启动: %s" % csv_registry.get_string(row, "display_name"), csv_registry.get_color_hex(row, "ui_color", Color(0.9, 0.96, 1.0)), 1.0)
	emit_signal("function_button_used", function_id)


## 失败和胜利时显示结果文字
func show_result(text_value: String, color: Color) -> void:
	failure_label.text = text_value
	failure_label.add_theme_color_override("font_color", color)


## 显示炮手区短事件，开火、空膛、命中和装填失败都会复用
func show_event(text_value: String, color: Color = Color(0.9, 0.96, 1.0), duration: float = 1.4) -> void:
	if event_label == null:
		return
	event_label.text = text_value
	event_label.add_theme_color_override("font_color", color)
	_event_timer = duration


func clear_result() -> void:
	failure_label.text = ""


func _update_event_timer(delta: float) -> void:
	if event_label == null or _event_timer <= 0.0:
		return
	_event_timer = maxf(_event_timer - delta, 0.0)
	if _event_timer <= 0.0:
		event_label.text = ""


# ============================================================
# 信号响应
# ============================================================

func _on_queue_changed(queue_snapshot: Array) -> void:
	var labels: Array[String] = []
	for index in range(3):
		if index < queue_snapshot.size():
			var slot: Dictionary = queue_snapshot[index]
			var infusion := "" if slot["infusion"] == "none" else "+%s" % slot["infusion"]
			labels.append("%d:%s%s" % [index + 1, slot["ammo"], infusion])
		else:
			labels.append("%d:空" % [index + 1])
	queue_label.text = "队列: %s / %s / %s" % [labels[0], labels[1], labels[2]]


func _on_reload_changed(state: Dictionary) -> void:
	reload_bar.set_state(state)
	var jammed := float(state.get("jam_timer", 0.0)) > 0.0
	if jammed and not _reload_was_jammed:
		show_event("装填失败", Color(1.0, 0.22, 0.08), 1.2)
	_reload_was_jammed = jammed


func _on_dry_fire() -> void:
	show_event("空膛", Color(1.0, 0.52, 0.08), 1.0)


func _on_fired(slot: AmmoSlot) -> void:
	var ammo_name := "弹药"
	if slot != null and slot.ammo_data != null:
		ammo_name = slot.ammo_data.display_name
	show_event("开火: %s" % ammo_name, Color(1.0, 0.86, 0.28), 1.1)


func _on_infusion_applied(kind: String) -> void:
	var kind_name := "电磁" if kind == "electro" else "燃烧"
	var color := Color(0.46, 0.86, 1.0) if kind == "electro" else Color(1.0, 0.38, 0.12)
	show_event("灌注成功: %s" % kind_name, color, 1.2)


func _on_gunner_disrupted(duration: float, amount: float) -> void:
	fire_control.add_screen_jitter(duration, amount * 80.0)


func _on_fault_changed(summary: Dictionary) -> void:
	var worst_name: String = str(summary.get("worst_name", "无"))
	var level := int(summary.get("worst_level", 0))
	var level_text := "无" if level == 0 else ("轻故障" if level == 1 else "中故障")
	fault_label.text = "故障: %s %s" % [worst_name, level_text]


func _on_repair_changed(target: String, progress: float, active: bool) -> void:
	if not active:
		return
	fault_label.text = "检修: %s %.0f%%" % [target, progress * 100.0]


func _on_repair_button_pressed() -> void:
	fault_label.text = "按住 U / 小键4 检修"
