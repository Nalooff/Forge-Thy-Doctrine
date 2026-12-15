class_name Radar3D
extends Control
## Scene: scenes/ui/widgets/radar_3d.tscn (SubViewport with camera, grid, stalks and the own-ship marker).

## True 3D tactical radar: a sphere/disc grid drawn in ship space (nose = up the screen),
## contacts are 3D markers with an altitude stalk down to the plane. Drag to rotate, wheel to zoom range.
var hud: Hud
@onready var cam: Camera3D = %Camera3D
@onready var world: Node3D = %World
@onready var grid_mi: MeshInstance3D = %Grid
@onready var stalks_mi: MeshInstance3D = %Stalks
@onready var blips: Node3D = %Blips
@onready var blip_shadows: Node3D = %BlipShadows
var yaw := 0.0
var pitch := -0.8
var dist := 2.55
var pool: Array = []
var shadows: Array = []
var stalks: ImmediateMesh

const BLIP_SCENE := preload("res://scenes/ui/widgets/radar_blip.tscn")
const BLIP_SHADOW_SCENE := preload("res://scenes/ui/widgets/radar_blip_shadow.tscn")
var dragging := false

func _ready() -> void:
	stalks = stalks_mi.mesh as ImmediateMesh
	# the static grid (rings, axes, nose line) is procedural geometry drawn into the scene's Grid mesh
	var grid := grid_mi.mesh as ImmediateMesh
	grid.surface_begin(Mesh.PRIMITIVE_LINES)
	for k in [0.33, 0.66, 1.0]:
		_circle(grid, k, 0, Color(0.85, 0.38, 0.1, 0.8 if k == 1.0 else 0.45))
	_circle(grid, 1.0, 1, Color(0.8, 0.35, 0.1, 0.5))
	_circle(grid, 1.0, 2, Color(0.8, 0.35, 0.1, 0.5))
	for axis in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1)]:
		_line(grid, Vector3.ZERO, axis, Color(0.7, 0.3, 0.1, 0.4))
	_line(grid, Vector3.ZERO, Vector3(0, 0, -1.12), Color(1.0, 0.8, 0.35, 0.95))
	_line(grid, Vector3(0, -1, 0), Vector3(0, 1, 0), Color(0.7, 0.3, 0.1, 0.25))
	grid.surface_end()


func _line(m: ImmediateMesh, a: Vector3, b: Vector3, c: Color) -> void:
	m.surface_set_color(c)
	m.surface_add_vertex(a)
	m.surface_set_color(c)
	m.surface_add_vertex(b)

func _circle(m: ImmediateMesh, r: float, plane: int, c: Color) -> void:
	var n := 56
	for i in n:
		var a0 := float(i) * TAU / n
		var a1 := float(i + 1) * TAU / n
		var p0 := Vector3(cos(a0), 0, sin(a0)) * r
		var p1 := Vector3(cos(a1), 0, sin(a1)) * r
		if plane == 1:
			p0 = Vector3(cos(a0), sin(a0), 0) * r
			p1 = Vector3(cos(a1), sin(a1), 0) * r
		elif plane == 2:
			p0 = Vector3(0, sin(a0), cos(a0)) * r
			p1 = Vector3(0, sin(a1), cos(a1)) * r
		_line(m, p0, p1, c)

func _process(_delta: float) -> void:
	var off := Vector3(0, 0, dist).rotated(Vector3.RIGHT, pitch).rotated(Vector3.UP, yaw)
	cam.look_at_from_position(off, Vector3.ZERO, Vector3.UP)
	stalks.clear_surfaces()
	var used := 0
	if hud != null and hud.ship != null and is_instance_valid(hud.ship):
		var me: Ship = hud.ship
		var rng := minf(hud.radar_zoom, me.radar_range())
		var begun := false
		for group in ["ships", "wrecks"]:
			for n in get_tree().get_nodes_in_group(group):
				var o := n as Ship
				if o == me:
					continue
				var l := me.to_local(o.global_position)
				if l.length() > rng:
					continue
				var p := l / rng
				var col := Color(0.5, 0.45, 0.42)
				if group == "ships":
					col = Color(1.0, 0.22, 0.12) if o.team != me.team else Color(0.25, 0.95, 0.4)
				var tgt := o == me.target
				if used >= pool.size():
					var mi: MeshInstance3D = BLIP_SCENE.instantiate()
					blips.add_child(mi)
					pool.append(mi)
				if used >= shadows.size():
					var sh: MeshInstance3D = BLIP_SHADOW_SCENE.instantiate()
					blip_shadows.add_child(sh)
					shadows.append(sh)
				var shn := shadows[used] as MeshInstance3D
				shn.visible = true
				shn.position = Vector3(p.x, 0, p.z)
				(shn.material_override as StandardMaterial3D).albedo_color = col.darkened(0.45)
				var node := pool[used] as MeshInstance3D
				node.visible = true
				node.position = p
				node.scale = Vector3.ONE * (1.7 if tgt else 1.0)
				(node.material_override as StandardMaterial3D).albedo_color = Color(1, 0.95, 0.6) if tgt else col
				if not begun:
					stalks.surface_begin(Mesh.PRIMITIVE_LINES)
					begun = true
				stalks.surface_set_color(col)
				stalks.surface_add_vertex(Vector3(p.x, 0, p.z))
				stalks.surface_set_color(col)
				stalks.surface_add_vertex(p)
				used += 1
		if begun:
			stalks.surface_end()
	for i in range(used, pool.size()):
		(pool[i] as MeshInstance3D).visible = false
		(shadows[i] as MeshInstance3D).visible = false
	queue_redraw()

func _draw() -> void:
	if hud == null or hud.ship == null:
		return
	var rng := minf(hud.radar_zoom, hud.ship.radar_range())
	var txt := "%d m%s" % [int(rng), "" if hud.ship.radar_range() > 1000.0 else "  DEGRADED"]
	Hud.outlined(self, txt, Vector2(0, size.y - 8), 12, Hud.AMBER, size.x, HORIZONTAL_ALIGNMENT_CENTER)
	Hud.outlined(self, "drag: rotate  wheel: range", Vector2(0, 15), 11, Hud.ORANGE_DIM, size.x, HORIZONTAL_ALIGNMENT_CENTER)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
			if event.pressed and event.double_click:
				yaw = 0.0
				pitch = -0.8
			accept_event()
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			hud.radar_zoom = maxf(250.0, hud.radar_zoom / 1.4)
			accept_event()
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			hud.radar_zoom = minf(8000.0, hud.radar_zoom * 1.4)
			accept_event()
	elif event is InputEventMouseMotion and dragging:
		yaw -= event.relative.x * 0.01
		pitch = clampf(pitch - event.relative.y * 0.01, -1.5, 1.2)
		accept_event()
