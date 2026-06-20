## CsvDataRegistry - CSV 数值注册表
## 负责: 通过 csv-data-importer 导入资源读取玩法数值，校验字段并生成运行时数据对象
## 路径: res://scripts/systems/csv_data_registry.gd
class_name CsvDataRegistry
extends Node

# ============================================================
# 信号
# ============================================================

## 全部 CSV 加载成功时发出
signal csv_loaded()

## CSV 加载或校验失败时发出，GameDirector 会进入失败状态
signal csv_failed(message: String)

# ============================================================
# 配置
# ============================================================

const TABLE_ORDER := [
	"tank_balance",
	"ammo",
	"enemy",
	"enemy_ai",
	"squad_ai",
	"enemy_state_lamps",
	"fault",
	"function_buttons",
	"audio_events",
	"feedback",
	"level_settings"
]

const TABLE_SPECS := {
	"tank_balance": {
		"path": "res://data/csv/tank_balance.csv",
		"key": "id",
		"required": ["id", "max_speed", "acceleration", "reverse_speed", "brake_force", "turn_rate_deg", "drift_turn_rate_bonus", "drift_speed_threshold", "drift_turn_threshold", "drift_stability_loss", "stability_recover", "tank_hp_max", "energy_max", "energy_auto_regen", "engine_heat_gain", "engine_heat_cool", "cannon_heat_cool", "collision_damage_threshold", "collision_damage_multiplier", "collision_damage_cap", "collision_damage_cooldown", "ram_energy_cost", "ram_speed_multiplier", "ram_duration", "ram_cooldown", "ram_damage", "ram_self_damage_multiplier", "ram_stability_cost", "ram_hit_speed_multiplier", "ram_end_speed_multiplier", "ram_recovery_duration"]
	},
	"ammo": {
		"path": "res://data/csv/ammo.csv",
		"key": "id",
		"required": ["id", "display_name", "damage", "projectile_speed", "blast_radius", "pellet_count", "spread_angle", "recoil", "heat", "reload_difficulty", "impact_effect_scale", "impact_effect_time"]
	},
	"enemy": {
		"path": "res://data/csv/enemy.csv",
		"key": "id",
		"required": ["id", "display_name", "hp", "move_speed", "attack_damage", "attack_interval", "detection_range", "fire_control_size_bias", "threat", "body_scale", "hit_flash_time", "death_debris_time", "ideal_distance", "projectile_speed", "attach_distance", "search_speed_multiplier", "recover_duration"]
	},
	"enemy_ai": {
		"path": "res://data/csv/enemy_ai.csv",
		"key": "enemy_id",
		"required": ["enemy_id", "decision_min_interval", "decision_max_interval", "memory_duration", "sight_range", "sight_fov_deg", "hearing_range", "low_hp_ratio", "stuck_check_interval", "stuck_distance", "patrol_weight", "search_weight", "approach_weight", "flank_weight", "suppress_weight", "retreat_weight", "regroup_weight", "attack_weight", "pounce_weight", "detach_weight", "unstuck_weight", "flank_offset", "retreat_distance", "regroup_distance", "attack_warning_time"]
	},
	"squad_ai": {
		"path": "res://data/csv/squad_ai.csv",
		"key": "squad_id",
		"required": ["squad_id", "display_name", "formation_radius", "cohesion_weight", "focus_fire_weight", "role_front_weight", "role_flank_weight", "role_harass_weight", "regroup_hp_ratio", "member_memory_share_radius"]
	},
	"enemy_state_lamps": {
		"path": "res://data/csv/enemy_state_lamps.csv",
		"key": "state_id",
		"required": ["state_id", "display_name", "color_r", "color_g", "color_b", "emission", "blink_speed"]
	},
	"fault": {
		"path": "res://data/csv/fault.csv",
		"key": "",
		"required": ["component", "level", "display_name", "speed_multiplier", "acceleration_multiplier", "energy_multiplier", "turret_multiplier", "repair_duration", "damage_chance_bonus"]
	},
	"function_buttons": {
		"path": "res://data/csv/function_buttons.csv",
		"key": "id",
		"required": ["id", "display_name", "hotkey", "cooldown", "duration", "cost", "value", "ui_color"]
	},
	"audio_events": {
		"path": "res://data/csv/audio_events.csv",
		"key": "id",
		"required": ["id", "category", "wave_type", "volume", "pitch", "base_freq", "env_attack", "env_sustain", "env_decay", "env_punch"]
	},
	"feedback": {
		"path": "res://data/csv/feedback.csv",
		"key": "id",
		"required": ["id", "duration", "color_r", "color_g", "color_b", "scale", "screen_jitter", "ui_text"]
	},
	"level_settings": {
		"path": "res://data/csv/level_settings.csv",
		"key": "level_id",
		"required": ["level_id", "scene_path", "sky_color_r", "sky_color_g", "sky_color_b", "ambient_energy", "sun_energy", "fog_enabled", "fog_density", "camera_size", "camera_limit_x", "camera_limit_z"]
	}
}

# ============================================================
# 运行时
# ============================================================

## 原始记录表，按 table_name 保存
var tables: Dictionary = {}

## 索引表，按 table_name -> id 保存
var indexes: Dictionary = {}

## 最近一次加载失败信息
var last_error: String = ""

# ============================================================
# 加载
# ============================================================

## 加载并校验所有 CSV 导入资源
func load_all() -> bool:
	tables.clear()
	indexes.clear()
	last_error = ""

	for table_name in TABLE_ORDER:
		var spec: Dictionary = TABLE_SPECS[table_name]
		var records := _load_records(table_name, str(spec["path"]))
		if records.is_empty():
			return _fail("%s 没有有效记录" % table_name)
		if not _validate_records(table_name, records, spec["required"]):
			return false
		tables[table_name] = records
		indexes[table_name] = _index_records(table_name, records, str(spec["key"]))

	emit_signal("csv_loaded")
	return true


func _load_records(table_name: String, path: String) -> Array:
	var resource := load(path)
	if resource == null:
		_fail("%s 无法加载: %s" % [table_name, path])
		return []
	var records_value: Variant = resource.get("records")
	if typeof(records_value) != TYPE_ARRAY:
		_fail("%s 不是 csv-data-importer 资源" % table_name)
		return []
	return records_value as Array


func _validate_records(table_name: String, records: Array, required_fields: Array) -> bool:
	for row_index in range(records.size()):
		var record: Variant = records[row_index]
		if typeof(record) != TYPE_DICTIONARY:
			return _fail("%s 第 %d 行不是字典记录" % [table_name, row_index + 1])
		for field in required_fields:
			if not (record as Dictionary).has(field):
				return _fail("%s 第 %d 行缺字段: %s" % [table_name, row_index + 1, field])
			var value: Variant = (record as Dictionary)[field]
			if value == null or str(value).strip_edges() == "":
				return _fail("%s 第 %d 行字段为空: %s" % [table_name, row_index + 1, field])
	return true


func _index_records(table_name: String, records: Array, key_field: String) -> Dictionary:
	var result := {}
	for record in records:
		var row := record as Dictionary
		var key := _make_record_key(table_name, row, key_field)
		if key == "":
			continue
		if result.has(key):
			_fail("%s 出现重复键: %s" % [table_name, key])
			return {}
		result[key] = row
	return result


func _make_record_key(table_name: String, record: Dictionary, key_field: String) -> String:
	if key_field != "":
		return str(record.get(key_field, "")).strip_edges()
	if table_name == "fault":
		return "%s:%d" % [str(record.get("component", "")).strip_edges(), get_int(record, "level")]
	return ""


func _fail(message: String) -> bool:
	last_error = message
	push_error(message)
	emit_signal("csv_failed", message)
	return false

# ============================================================
# 查询
# ============================================================

## 按表名和键读取一行
func get_row(table_name: String, id: String) -> Dictionary:
	if not indexes.has(table_name):
		return {}
	return (indexes[table_name] as Dictionary).get(id, {})


func get_rows(table_name: String) -> Array:
	return tables.get(table_name, [])


func get_float(record: Dictionary, key: String, default_value: float = 0.0) -> float:
	if not record.has(key):
		return default_value
	var value: Variant = record[key]
	if typeof(value) == TYPE_FLOAT or typeof(value) == TYPE_INT:
		return float(value)
	var text := str(value).strip_edges()
	return float(text) if text.is_valid_float() else default_value


func get_int(record: Dictionary, key: String, default_value: int = 0) -> int:
	if not record.has(key):
		return default_value
	var value: Variant = record[key]
	if typeof(value) == TYPE_INT:
		return int(value)
	if typeof(value) == TYPE_FLOAT:
		return int(value)
	var text := str(value).strip_edges()
	return int(text) if text.is_valid_int() else default_value


func get_bool(record: Dictionary, key: String, default_value: bool = false) -> bool:
	if not record.has(key):
		return default_value
	var text := str(record[key]).strip_edges().to_lower()
	return text in ["true", "1", "yes", "y", "是"]


func get_string(record: Dictionary, key: String, default_value: String = "") -> String:
	if not record.has(key):
		return default_value
	return str(record[key]).strip_edges()


func get_color_hex(record: Dictionary, key: String, default_value: Color = Color.WHITE) -> Color:
	var text := get_string(record, key)
	if text.length() == 6:
		return Color.html("#%s" % text)
	return default_value

# ============================================================
# 数据对象
# ============================================================

## 从 CSV 生成坦克平衡数据
func make_tank_balance(id: String = "default") -> TankBalanceData:
	var record := get_row("tank_balance", id)
	var data := TankBalanceData.new()
	data.max_speed = get_float(record, "max_speed", data.max_speed)
	data.acceleration = get_float(record, "acceleration", data.acceleration)
	data.reverse_speed = get_float(record, "reverse_speed", data.reverse_speed)
	data.brake_force = get_float(record, "brake_force", data.brake_force)
	data.turn_rate_deg = get_float(record, "turn_rate_deg", data.turn_rate_deg)
	data.drift_turn_rate_bonus = get_float(record, "drift_turn_rate_bonus", data.drift_turn_rate_bonus)
	data.drift_speed_threshold = get_float(record, "drift_speed_threshold", data.drift_speed_threshold)
	data.drift_turn_threshold = get_float(record, "drift_turn_threshold", data.drift_turn_threshold)
	data.drift_stability_loss = get_float(record, "drift_stability_loss", data.drift_stability_loss)
	data.stability_recover = get_float(record, "stability_recover", data.stability_recover)
	data.tank_hp_max = get_float(record, "tank_hp_max", data.tank_hp_max)
	data.energy_max = get_float(record, "energy_max", data.energy_max)
	data.energy_auto_regen = get_float(record, "energy_auto_regen", data.energy_auto_regen)
	data.engine_heat_gain = get_float(record, "engine_heat_gain", data.engine_heat_gain)
	data.engine_heat_cool = get_float(record, "engine_heat_cool", data.engine_heat_cool)
	data.cannon_heat_cool = get_float(record, "cannon_heat_cool", data.cannon_heat_cool)
	data.collision_damage_threshold = get_float(record, "collision_damage_threshold", data.collision_damage_threshold)
	data.collision_damage_multiplier = get_float(record, "collision_damage_multiplier", data.collision_damage_multiplier)
	data.collision_damage_cap = get_float(record, "collision_damage_cap", data.collision_damage_cap)
	data.collision_damage_cooldown = get_float(record, "collision_damage_cooldown", data.collision_damage_cooldown)
	data.ram_energy_cost = get_float(record, "ram_energy_cost", data.ram_energy_cost)
	data.ram_speed_multiplier = get_float(record, "ram_speed_multiplier", data.ram_speed_multiplier)
	data.ram_duration = get_float(record, "ram_duration", data.ram_duration)
	data.ram_cooldown = get_float(record, "ram_cooldown", data.ram_cooldown)
	data.ram_damage = get_float(record, "ram_damage", data.ram_damage)
	data.ram_self_damage_multiplier = get_float(record, "ram_self_damage_multiplier", data.ram_self_damage_multiplier)
	data.ram_stability_cost = get_float(record, "ram_stability_cost", data.ram_stability_cost)
	data.ram_hit_speed_multiplier = get_float(record, "ram_hit_speed_multiplier", data.ram_hit_speed_multiplier)
	data.ram_end_speed_multiplier = get_float(record, "ram_end_speed_multiplier", data.ram_end_speed_multiplier)
	data.ram_recovery_duration = get_float(record, "ram_recovery_duration", data.ram_recovery_duration)
	return data


## 从 CSV 生成弹药数据表
func make_ammo_map() -> Dictionary:
	var result := {}
	for record in get_rows("ammo"):
		var row := record as Dictionary
		var data := AmmoData.new()
		data.id = get_string(row, "id", data.id)
		data.display_name = get_string(row, "display_name", data.display_name)
		data.damage = get_float(row, "damage", data.damage)
		data.projectile_speed = get_float(row, "projectile_speed", data.projectile_speed)
		data.blast_radius = get_float(row, "blast_radius", data.blast_radius)
		data.pellet_count = get_int(row, "pellet_count", data.pellet_count)
		data.spread_angle = get_float(row, "spread_angle", data.spread_angle)
		data.recoil = get_float(row, "recoil", data.recoil)
		data.heat = get_float(row, "heat", data.heat)
		data.reload_difficulty = get_float(row, "reload_difficulty", data.reload_difficulty)
		data.impact_effect_scale = get_float(row, "impact_effect_scale", data.impact_effect_scale)
		data.impact_effect_time = get_float(row, "impact_effect_time", data.impact_effect_time)
		result[data.id] = data
	return result


## 从 CSV 生成敌人数值对象
func make_enemy_data(id: String) -> EnemyData:
	var record := get_row("enemy", id)
	var data := EnemyData.new()
	data.id = get_string(record, "id", id)
	data.display_name = get_string(record, "display_name", data.display_name)
	data.hp = get_float(record, "hp", data.hp)
	data.move_speed = get_float(record, "move_speed", data.move_speed)
	data.attack_damage = get_float(record, "attack_damage", data.attack_damage)
	data.attack_interval = get_float(record, "attack_interval", data.attack_interval)
	data.detection_range = get_float(record, "detection_range", data.detection_range)
	data.fire_control_size_bias = get_float(record, "fire_control_size_bias", data.fire_control_size_bias)
	data.threat = get_float(record, "threat", data.threat)
	data.body_scale = get_float(record, "body_scale", data.body_scale)
	data.hit_flash_time = get_float(record, "hit_flash_time", data.hit_flash_time)
	data.death_debris_time = get_float(record, "death_debris_time", data.death_debris_time)
	data.ideal_distance = get_float(record, "ideal_distance", data.ideal_distance)
	data.projectile_speed = get_float(record, "projectile_speed", data.projectile_speed)
	data.attach_distance = get_float(record, "attach_distance", data.attach_distance)
	data.search_speed_multiplier = get_float(record, "search_speed_multiplier", data.search_speed_multiplier)
	data.recover_duration = get_float(record, "recover_duration", data.recover_duration)
	return data


## 从 CSV 生成敌人自律 AI 配置
func make_enemy_ai_profile(enemy_id: String) -> EnemyAIProfile:
	var record := get_row("enemy_ai", enemy_id)
	var data := EnemyAIProfile.new()
	data.enemy_id = get_string(record, "enemy_id", enemy_id)
	data.decision_min_interval = get_float(record, "decision_min_interval", data.decision_min_interval)
	data.decision_max_interval = get_float(record, "decision_max_interval", data.decision_max_interval)
	data.memory_duration = get_float(record, "memory_duration", data.memory_duration)
	data.sight_range = get_float(record, "sight_range", data.sight_range)
	data.sight_fov_deg = get_float(record, "sight_fov_deg", data.sight_fov_deg)
	data.hearing_range = get_float(record, "hearing_range", data.hearing_range)
	data.low_hp_ratio = get_float(record, "low_hp_ratio", data.low_hp_ratio)
	data.stuck_check_interval = get_float(record, "stuck_check_interval", data.stuck_check_interval)
	data.stuck_distance = get_float(record, "stuck_distance", data.stuck_distance)
	data.patrol_weight = get_float(record, "patrol_weight", data.patrol_weight)
	data.search_weight = get_float(record, "search_weight", data.search_weight)
	data.approach_weight = get_float(record, "approach_weight", data.approach_weight)
	data.flank_weight = get_float(record, "flank_weight", data.flank_weight)
	data.suppress_weight = get_float(record, "suppress_weight", data.suppress_weight)
	data.retreat_weight = get_float(record, "retreat_weight", data.retreat_weight)
	data.regroup_weight = get_float(record, "regroup_weight", data.regroup_weight)
	data.attack_weight = get_float(record, "attack_weight", data.attack_weight)
	data.pounce_weight = get_float(record, "pounce_weight", data.pounce_weight)
	data.detach_weight = get_float(record, "detach_weight", data.detach_weight)
	data.unstuck_weight = get_float(record, "unstuck_weight", data.unstuck_weight)
	data.flank_offset = get_float(record, "flank_offset", data.flank_offset)
	data.retreat_distance = get_float(record, "retreat_distance", data.retreat_distance)
	data.regroup_distance = get_float(record, "regroup_distance", data.regroup_distance)
	data.attack_warning_time = get_float(record, "attack_warning_time", data.attack_warning_time)
	return data


## 从 CSV 生成小队配置
func make_squad_ai_profile(squad_id: String = "default") -> SquadAIProfile:
	var record := get_row("squad_ai", squad_id)
	if record.is_empty():
		record = get_row("squad_ai", "default")
	var data := SquadAIProfile.new()
	data.squad_id = get_string(record, "squad_id", squad_id)
	data.display_name = get_string(record, "display_name", data.display_name)
	data.formation_radius = get_float(record, "formation_radius", data.formation_radius)
	data.cohesion_weight = get_float(record, "cohesion_weight", data.cohesion_weight)
	data.focus_fire_weight = get_float(record, "focus_fire_weight", data.focus_fire_weight)
	data.role_front_weight = get_float(record, "role_front_weight", data.role_front_weight)
	data.role_flank_weight = get_float(record, "role_flank_weight", data.role_flank_weight)
	data.role_harass_weight = get_float(record, "role_harass_weight", data.role_harass_weight)
	data.regroup_hp_ratio = get_float(record, "regroup_hp_ratio", data.regroup_hp_ratio)
	data.member_memory_share_radius = get_float(record, "member_memory_share_radius", data.member_memory_share_radius)
	return data


## 从 CSV 生成状态灯配置
func make_enemy_state_lamp(state_id: String) -> EnemyStateLampData:
	var record := get_row("enemy_state_lamps", state_id)
	if record.is_empty():
		record = get_row("enemy_state_lamps", "idle")
	var data := EnemyStateLampData.new()
	data.state_id = get_string(record, "state_id", state_id)
	data.display_name = get_string(record, "display_name", data.display_name)
	data.color = Color(
		get_float(record, "color_r", data.color.r),
		get_float(record, "color_g", data.color.g),
		get_float(record, "color_b", data.color.b)
	)
	data.emission = get_float(record, "emission", data.emission)
	data.blink_speed = get_float(record, "blink_speed", data.blink_speed)
	return data


## 从 CSV 生成状态灯查找表，敌人用它刷新模型上的状态提示灯
func make_enemy_state_lamp_map() -> Dictionary:
	var result := {}
	for record in get_rows("enemy_state_lamps"):
		var row := record as Dictionary
		var state_id := get_string(row, "state_id", "idle")
		result[state_id] = make_enemy_state_lamp(state_id)
	return result


func get_fault_row(component: String, level: int) -> Dictionary:
	return get_row("fault", "%s:%d" % [component, level])
