class_name ConsolePanel
extends Control
## The HUD's iron console frame: chamfered plate, rivets, hazard stripe, recessed screen and optional tabs.
## Scene: scenes/ui/widgets/console_panel.tscn - put content under its "Body" container.

signal tab_changed(index: int)
@export var title := ""
@export var tag := "MK VII"
var tabs: Array = []
var tab_active := 0
@onready var body: VBoxContainer = %Body
var inset := Vector4(13, 25, 13, 17)   # inner screen margins: left, top, right, bottom
var _tab_rects: Array = []

func _ready() -> void:
	resized.connect(_layout)
	_layout()


func set_tabs(names: Array) -> void:
	tabs = names
	inset.y = 25.0 + (18.0 if not names.is_empty() else 0.0)
	_layout()
	queue_redraw()

func _layout() -> void:
	body.position = Vector2(inset.x + 5, inset.y + 4)
	body.size = Vector2(maxf(size.x - inset.x - inset.z - 10, 10.0), maxf(size.y - inset.y - inset.w - 8, 10.0))
	body.clip_contents = true

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		for i in range(_tab_rects.size()):
			if (_tab_rects[i] as Rect2).has_point(event.position):
				tab_active = i
				tab_changed.emit(i)
				queue_redraw()
				accept_event()
				return

func _draw() -> void:
	var W := size.x
	var H := size.y
	var ch := 10.0
	var frame := Hud.chamfer(W, H, ch)
	draw_colored_polygon(frame, Hud.IRON)
	for y in range(6, int(H), 6):
		draw_line(Vector2(5, y), Vector2(W - 5, y), Color(1, 1, 1, 0.018))
	var loop := frame.duplicate()
	loop.append(frame[0])
	draw_polyline(loop, Color(0, 0, 0), 3.0)
	var trim := Hud.chamfer(W, H, ch - 3.0, 4.0)
	var tl := trim.duplicate()
	tl.append(trim[0])
	draw_polyline(tl, Color(0, 0, 0), 3.0)
	draw_polyline(tl, Hud.ORANGE_DIM, 1.5)
	var x := ch + 8.0
	while x < W - ch - 6.0:
		draw_circle(Vector2(x, 4.5), 2.0, Color(0, 0, 0))
		draw_circle(Vector2(x, 4.5), 1.3, Color(0.42, 0.36, 0.32))
		x += 26.0
	# hazard stripe along the bottom edge
	var hy := H - 12.0
	var hx := ch + 6.0
	var flip := false
	while hx < W - ch - 14.0:
		var c := Hud.ORANGE if not flip else Color(0.04, 0.03, 0.03)
		draw_colored_polygon(PackedVector2Array([Vector2(hx, hy + 5), Vector2(hx + 4, hy), Vector2(hx + 11, hy), Vector2(hx + 7, hy + 5)]), c)
		hx += 7.0
		flip = not flip
	# title bar
	Hud.outlined(self, title, Vector2(inset.x + 2, 18), 11, Hud.AMBER)
	for v in range(4):
		draw_rect(Rect2(W - 62 + v * 6, 9, 3, 10), Color(0, 0, 0))
	draw_circle(Vector2(W - 28, 13), 3.2, Color(0, 0, 0))
	draw_circle(Vector2(W - 28, 13), 2.2, Hud.BLUE)
	draw_circle(Vector2(W - 18, 13), 3.2, Color(0, 0, 0))
	draw_circle(Vector2(W - 18, 13), 2.2, Hud.RED)
	# tabs
	_tab_rects.clear()
	if not tabs.is_empty():
		var tw := minf(78.0, (W - inset.x - inset.z) / float(tabs.size()))
		for i in range(tabs.size()):
			var tx := inset.x + float(i) * tw
			var y0 := 24.0
			var y1 := inset.y
			var poly := PackedVector2Array([Vector2(tx, y1), Vector2(tx + 4, y0), Vector2(tx + tw - 4, y0), Vector2(tx + tw, y1)])
			var active := i == tab_active
			draw_colored_polygon(poly, Hud.ORANGE if active else Color(0.11, 0.06, 0.045))
			var pl := poly.duplicate()
			pl.append(poly[0])
			draw_polyline(pl, Color(0, 0, 0), 2.5)
			draw_polyline(pl, Hud.EMBER if active else Hud.ORANGE_DIM, 1.0)
			var font: Font = UiStyle.body_font()
			var tcol := Color(0.05, 0.02, 0.01) if active else Hud.AMBER
			draw_string(font, Vector2(tx, y1 - 5), String(tabs[i]), HORIZONTAL_ALIGNMENT_CENTER, tw, 9, tcol)
			_tab_rects.append(Rect2(tx, y0, tw, y1 - y0))
	# recessed screen
	var s := Rect2(Vector2(inset.x, inset.y), size - Vector2(inset.x + inset.z, inset.y + inset.w))
	draw_rect(s.grow(2.0), Color(0, 0, 0))
	draw_rect(s, Hud.SCREEN)
	var yy := s.position.y
	while yy < s.end.y:
		draw_line(Vector2(s.position.x, yy), Vector2(s.end.x, yy), Color(1.0, 0.4, 0.1, 0.045), 1.0)
		yy += 3.0
	draw_rect(s, Hud.ORANGE_DIM, false, 1.0)
	for corner in [[s.position, 1, 1], [Vector2(s.end.x, s.position.y), -1, 1], [Vector2(s.position.x, s.end.y), 1, -1], [s.end, -1, -1]]:
		var cp: Vector2 = corner[0]
		draw_line(cp, cp + Vector2(9 * corner[1], 0), Hud.AMBER, 1.5)
		draw_line(cp, cp + Vector2(0, 9 * corner[2]), Hud.AMBER, 1.5)
