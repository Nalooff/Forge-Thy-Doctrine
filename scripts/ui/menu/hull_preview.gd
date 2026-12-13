class_name HullPreview
extends Control
## A slowly spinning 3D view of a ship blueprint (hull + external modules). Scene: scenes/ui/menu/hull_preview.tscn

const MODULE_BOX_SCENE := preload("res://scenes/ship/module_box.tscn")

@export var spin_speed := 0.5

var longest := 10.0

@onready var holder: Node3D = %Holder
@onready var hull_mesh: MeshInstance3D = %HullMesh
@onready var modules: Node3D = %Modules
@onready var cam: Camera3D = %Camera3D


func setup(bp: Dictionary) -> void:
	(hull_mesh.material_override as StandardMaterial3D).albedo_color = ShipData.col(bp["color"])
	hull_mesh.mesh = ShipData.build_hull_mesh(bp["rings"])
	for module in bp["modules"]:
		if ShipData.MODULES[module["type"]]["kind"] != "external":
			continue
		var box: MeshInstance3D = MODULE_BOX_SCENE.instantiate()
		(box.mesh as BoxMesh).size = ShipData.v3(module["size"])
		var box_mat := StandardMaterial3D.new()
		box_mat.albedo_color = ShipData.MODULES[module["type"]]["color"].darkened(0.3)
		box.material_override = box_mat
		box.position = ShipData.v3(module["pos"])
		modules.add_child(box)
	var bounds := ShipData.hull_bounds(bp["rings"])
	longest = maxf(bounds.size.x, maxf(bounds.size.y, maxf(bounds.size.z, 1.0)))
	holder.position = -bounds.get_center()
	cam.look_at_from_position(Vector3(0, longest * 0.45, longest * 1.9), Vector3.ZERO, Vector3.UP)


func _process(delta: float) -> void:
	holder.rotate_y(delta * spin_speed)
