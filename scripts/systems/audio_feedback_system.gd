## AudioFeedbackSystem - CSV 驱动的占位音效系统
## 负责: 使用 gdfxr 生成音频流，并通过 SoundManager 播放所有玩法和 UI 音效
## 路径: res://scripts/systems/audio_feedback_system.gd
class_name AudioFeedbackSystem
extends Node

# ============================================================
# 依赖
# ============================================================

const SFXRConfig := preload("res://addons/gdfxr/SFXRConfig.gd")
const SFXRGenerator := preload("res://addons/gdfxr/SFXRGenerator.gd")

# ============================================================
# 运行时
# ============================================================

## CSV 注册表提供音效参数
var csv_registry: CsvDataRegistry

## 已生成的 AudioStreamWAV 缓存，避免每次播放重新生成
var _streams: Dictionary = {}

## 每个事件的 pitch 配置
var _pitches: Dictionary = {}

## UI 类音效标记
var _ui_events: Dictionary = {}

# ============================================================
# 初始化
# ============================================================

## 加载 audio_events.csv 并生成所有占位音效
func setup(registry: CsvDataRegistry) -> void:
	csv_registry = registry
	_streams.clear()
	_pitches.clear()
	_ui_events.clear()
	for record in csv_registry.get_rows("audio_events"):
		var row := record as Dictionary
		var id := csv_registry.get_string(row, "id")
		if id == "":
			continue
		_streams[id] = _make_stream(row)
		_pitches[id] = csv_registry.get_float(row, "pitch", 1.0)
		_ui_events[id] = csv_registry.get_string(row, "category") == "ui"


func _make_stream(row: Dictionary) -> AudioStreamWAV:
	var config := SFXRConfig.new()
	config.wave_type = _get_wave_type(csv_registry.get_string(row, "wave_type")) as SFXRConfig.WaveType
	config.sound_vol = csv_registry.get_float(row, "volume", 0.5)
	config.p_base_freq = csv_registry.get_float(row, "base_freq", 0.3)
	config.p_env_attack = csv_registry.get_float(row, "env_attack", 0.0)
	config.p_env_sustain = csv_registry.get_float(row, "env_sustain", 0.12)
	config.p_env_decay = csv_registry.get_float(row, "env_decay", 0.2)
	config.p_env_punch = csv_registry.get_float(row, "env_punch", 0.2)
	return SFXRGenerator.new().generate_audio_stream(config)


func _get_wave_type(wave_type: String) -> int:
	match wave_type:
		"noise":
			return SFXRConfig.WaveType.NOISE
		"saw":
			return SFXRConfig.WaveType.SAWTOOTH
		"sine":
			return SFXRConfig.WaveType.SINE_WAVE
		_:
			return SFXRConfig.WaveType.SQUARE_WAVE

# ============================================================
# 播放
# ============================================================

## 播放指定事件音效，所有声音都通过 SoundManager
func play_event(id: String) -> void:
	if not _streams.has(id):
		push_warning("缺少音效事件: %s" % id)
		return
	var stream := _streams[id] as AudioStream
	var pitch := float(_pitches.get(id, 1.0))
	if bool(_ui_events.get(id, false)):
		SoundManager.play_ui_sound_with_pitch(stream, pitch)
	else:
		SoundManager.play_sound_with_pitch(stream, pitch)
