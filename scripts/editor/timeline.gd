class_name Timeline
extends Control
## The step bar at the bottom of the editor (Hull > Modules > Links > Interior > Cosmetics > Test).

signal picked(step_name: String)
var steps: Array = []
var active := ""
var font: Font

func _init() -> void:
	font = UiStyle.display_font(900)

func set_active(s: String) -> void:
	active = s
	queue_redraw()

func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT and steps.size() > 0:
		var i := clampi(int(ev.position.x / (size.x / steps.size())), 0, steps.size() - 1)
		picked.emit(steps[i])
		accept_event()

func _draw() -> void:
	var n := steps.size()
	if n == 0:
		return
	var w := size.x / n
	var h := size.y
	var a := minf(h * 0.4, w * 0.25)
	for i in n:
		var x := i * w
		var pts := PackedVector2Array([Vector2(x, 0), Vector2(x + w - a, 0), Vector2(x + w, h * 0.5), Vector2(x + w - a, h), Vector2(x, h)])
		if i > 0:
			pts.append(Vector2(x + a, h * 0.5))
		var col := Color(0.93, 0.11, 0.14) if steps[i] == active else Color(1.0, 0.5, 0.15)
		draw_colored_polygon(pts, col)
		var outline := pts.duplicate()
		outline.append(pts[0])
		draw_polyline(outline, Color(0, 0, 0), 4.0)
		var tx := x + (a if i > 0 else 14.0) + 6.0
		draw_string(font, Vector2(tx, h * 0.5 + 9.0), steps[i], HORIZONTAL_ALIGNMENT_LEFT, w - a * 2.0, 26, Color(0.04, 0.02, 0.02))
