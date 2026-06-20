## LevelRoot - 独立关卡场景根节点
## 负责: 向 GameDirector 暴露玩家出生点、出口、敌人出生点、环境和主光
## 路径: res://scripts/systems/level_root.gd
class_name LevelRoot
extends Node3D

# ============================================================
# 对外接口
# ============================================================

## 玩家出生点固定使用 PlayerSpawn 节点
func get_player_spawn() -> Marker3D:
	return get_node_or_null("PlayerSpawn") as Marker3D


## 出口触发区固定使用 ExitArea 节点
func get_exit_area() -> Area3D:
	return get_node_or_null("ExitArea") as Area3D


## 敌人出生点固定放在 EnemySpawns 下
func get_enemy_spawns() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var root := get_node_or_null("EnemySpawns")
	if root == null:
		return result
	for child in root.get_children():
		if child is Marker3D and child.get("enemy_id") != null:
			var spawn := child as Marker3D
			result.append({
				"enemy_id": str(spawn.get("enemy_id")),
				"squad_id": str(spawn.get("squad_id")) if spawn.get("squad_id") != null else "default",
				"squad_role": str(spawn.get("squad_role")) if spawn.get("squad_role") != null else "auto",
				"position": spawn.global_position,
				"rotation_y": spawn.global_rotation.y
			})
	return result


func get_world_environment() -> WorldEnvironment:
	return get_node_or_null("WorldEnvironment") as WorldEnvironment


func get_sun_light() -> DirectionalLight3D:
	return get_node_or_null("SunLight") as DirectionalLight3D
