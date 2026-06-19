## ImpactEffect - 炮弹命中贴图特效
## 负责: 使用 Texture/booom.png 生成 Sprite3D，按弹种控制世界尺寸和播放速度
## 路径: res://scripts/actors/impact_effect.gd
class_name ImpactEffect
extends Node3D

# ============================================================
# 配置参数
# ============================================================

const BOOM_TEXTURE_PATH := "res://Texture/booom.png"

# ============================================================
# 运行时
# ============================================================

var _sprite: Sprite3D

# ============================================================
# 生命周期
# ============================================================

func _ready() -> void:
	_build_sprite()


# ============================================================
# 初始化
# ============================================================

## 在命中位置播放一次小到大再收回的爆炸贴图
func setup(effect_position: Vector3, ammo_type: String, blast_radius: float, infusion: String) -> void:
	global_position = effect_position + Vector3.UP * 0.08
	_build_sprite()

	var target_scale := _get_target_scale(ammo_type, blast_radius)
	var start_scale := maxf(target_scale * 0.12, 0.08)
	var end_scale := maxf(target_scale * 0.05, 0.04)
	var grow_time := 0.08 if ammo_type == "shotgun" else 0.12
	var shrink_time := 0.08 if ammo_type == "shotgun" else 0.16

	scale = Vector3.ONE * start_scale
	if infusion == "electro":
		_sprite.modulate = Color(0.45, 0.85, 1.0, 0.92)
	elif infusion == "fire":
		_sprite.modulate = Color(1.0, 0.34, 0.12, 0.95)
	else:
		_sprite.modulate = Color(1.0, 0.82, 0.55, 0.94)

	var tween := create_tween()
	tween.tween_property(self, "scale", Vector3.ONE * target_scale, grow_time).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "scale", Vector3.ONE * end_scale, shrink_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(queue_free)


func _build_sprite() -> void:
	if _sprite != null:
		return
	_sprite = Sprite3D.new()
	_sprite.name = "BoomSprite"
	_sprite.texture = load(BOOM_TEXTURE_PATH)
	_sprite.pixel_size = 0.001
	_sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_sprite.no_depth_test = true
	_sprite.shaded = false
	add_child(_sprite)


func _get_target_scale(ammo_type: String, blast_radius: float) -> float:
	if ammo_type == "shotgun":
		return 0.7
	if blast_radius > 0.0:
		return clampf(1.35 + blast_radius * 0.28, 1.8, 3.2)
	return 1.05
