class_name SegBar
extends Control
## Vertical segmented gauge (hull, power, thrust, weapons, heat).

var value := 0.0
@export var label := ""
@export var col := Hud.ORANGE
@export var warn := false
@export var cells := 12

func _draw() -> void:
	var h := size.y - 12.0
	var ch := h / float(cells)
	var lit_col := col
	if warn:
		lit_col = Hud.RED if value < 0.25 else (Hud.AMBER if value < 0.5 else col)
	draw_rect(Rect2(-1, -1, size.x + 2, h + 2), Color(0, 0, 0))
	draw_rect(Rect2(0, 0, size.x, h), Color(0.05, 0.025, 0.02))
	for i in cells:
		var lit := float(i) / float(cells) < value - 0.001
		var y := h - float(i + 1) * ch
		draw_rect(Rect2(2, y + 1.0, size.x - 4, ch - 1.5), lit_col if lit else Color(0.14, 0.07, 0.05))
	Hud.outlined(self, label, Vector2(0, size.y - 1), 6, Hud.AMBER, size.x, HORIZONTAL_ALIGNMENT_CENTER)
