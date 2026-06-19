## ProceduralVisuals - 程序化占位资产工具
## 负责: 创建基础 Mesh、材质、碰撞体和 Marker，保证原型节点位置可替换
## 路径: res://scripts/systems/procedural_visuals.gd
class_name ProceduralVisuals
extends RefCounted

# ============================================================
# 材质
# ============================================================

## 创建简单不透明材质，用于区分战场、坦克、敌人和 UI 调试物
static func make_material(color: Color, metallic: float = 0.0, roughness: float = 0.85) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = roughness
	return material


# ============================================================
# 3D 网格
# ============================================================

## 创建盒体网格，position 是相对 parent 的局部坐标
static func add_box(parent: Node, node_name: String, size: Vector3, position: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.material_override = make_material(color)
	instance.position = position
	parent.add_child(instance)
	return instance

## 创建圆柱网格，默认沿 Y 轴竖立
static func add_cylinder(parent: Node, node_name: String, radius: float, height: float, position: Vector3, color: Color, radial_segments: int = 16) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = radial_segments
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.material_override = make_material(color)
	instance.position = position
	parent.add_child(instance)
	return instance

## 创建只用于定位的 Marker3D
static func add_marker(parent: Node, node_name: String, position: Vector3) -> Marker3D:
	var marker := Marker3D.new()
	marker.name = node_name
	marker.position = position
	parent.add_child(marker)
	return marker


# ============================================================
# 碰撞体
# ============================================================

## 给已有节点追加盒体碰撞
static func add_box_collision(parent: Node, node_name: String, size: Vector3, position: Vector3 = Vector3.ZERO) -> CollisionShape3D:
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.name = node_name
	collision.shape = shape
	collision.position = position
	parent.add_child(collision)
	return collision

## 创建带碰撞的静态盒体，用于墙体、残骸和出口触发区外框
static func add_static_box(parent: Node, node_name: String, size: Vector3, position: Vector3, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.position = position
	parent.add_child(body)
	add_box(body, "Visual", size, Vector3.ZERO, color)
	add_box_collision(body, "CollisionShape3D", size)
	return body

## 创建 Area3D 盒体，用于出口和命中检测
static func add_area_box(parent: Node, node_name: String, size: Vector3, position: Vector3, color: Color) -> Area3D:
	var area := Area3D.new()
	area.name = node_name
	area.position = position
	parent.add_child(area)
	add_box(area, "Visual", size, Vector3.ZERO, color)
	add_box_collision(area, "CollisionShape3D", size)
	return area
