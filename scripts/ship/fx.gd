class_name Fx
extends RefCounted
## Tiny visual effects (expanding glow spheres, beams). They are instanced from scenes/fx/*.tscn
## under the arena's "Effects" node (group "effects_root"), or under the caller's parent when there is none.

const BURST_SCENE := "res://scenes/fx/burst.tscn"
const BEAM_SCENE := "res://scenes/fx/beam.tscn"

static var _burst_scene: PackedScene
static var _beam_scene: PackedScene


## The category node a kind of thing is spawned under (group name), or `fallback` when the scene has none.
static func container(group: StringName, fallback: Node) -> Node:
	var found := fallback.get_tree().get_first_node_in_group(group) if fallback.is_inside_tree() else null
	return found if found != null else fallback


static func burst(parent: Node, pos: Vector3, burst_size: float, color: Color, life := 0.5) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	if _burst_scene == null:
		_burst_scene = load(BURST_SCENE)
	var glow := _burst_scene.instantiate() as MeshInstance3D
	var mat := glow.material_override as StandardMaterial3D
	mat.albedo_color = color
	container(&"effects_root", parent).add_child(glow)
	glow.global_position = pos
	glow.scale = Vector3.ONE * burst_size * 0.2
	var tw := glow.create_tween()
	tw.set_parallel(true)
	tw.tween_property(glow, "scale", Vector3.ONE * burst_size, life)
	tw.tween_property(mat, "albedo_color:a", 0.0, life)
	tw.chain().tween_callback(glow.queue_free)


static func beam(parent: Node, from: Vector3, to: Vector3, color: Color, width := 0.15, life := 0.12) -> void:
	if parent == null or not parent.is_inside_tree() or from.distance_to(to) < 0.01:
		return
	if _beam_scene == null:
		_beam_scene = load(BEAM_SCENE)
	var ray := _beam_scene.instantiate() as MeshInstance3D
	(ray.mesh as BoxMesh).size = Vector3(width, width, from.distance_to(to))
	var mat := ray.material_override as StandardMaterial3D
	mat.albedo_color = color
	container(&"effects_root", parent).add_child(ray)
	var dir := (to - from).normalized()
	var up := Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT
	ray.look_at_from_position((from + to) * 0.5, to, up)
	var tw := ray.create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, life)
	tw.tween_callback(ray.queue_free)
