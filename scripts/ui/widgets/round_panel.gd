class_name RoundPanel
extends Control
## Round HUD panel (radar, log). Scene: scenes/ui/widgets/round_panel.tscn - content goes under "Body"
## (the square that fits inside the circle) or "Full" (the whole screen disc).

@export var title := ""
@onready var body: Control = %Body      # inscribed square (text fits inside the circle)
@onready var full: Control = %Full      # the whole inner screen disc
var screen_r := 0.0

func _ready() -> void:
	resized.connect(_layout)


func _layout() -> void:
	screen_r = minf(size.x, size.y) * 0.5 - 18.0
	var sq := screen_r * 1.36
	body.position = size * 0.5 - Vector2(sq, sq) * 0.5 + Vector2(0, 2)
	body.size = Vector2(sq, sq)
	full.position = size * 0.5 - Vector2(screen_r, screen_r)
	full.size = Vector2(screen_r, screen_r) * 2.0

func _draw() -> void:
	_layout()
	var c := size * 0.5
	var R := minf(size.x, size.y) * 0.5 - 2.0
	draw_circle(c, R + 1.5, Color(0, 0, 0))
	draw_circle(c, R, Hud.IRON)
	draw_arc(c, R - 3.0, 0, TAU, 96, Color(0, 0, 0), 3.0)
	draw_arc(c, R - 3.0, 0, TAU, 96, Hud.ORANGE_DIM, 1.5)
	for i in 72:
		var a := float(i) * TAU / 72.0
		var d := Vector2(cos(a), sin(a))
		var l := 8.0 if i % 6 == 0 else 4.0
		draw_line(c + d * (R - 15.0 - l), c + d * (R - 15.0), Hud.ORANGE if i % 6 == 0 else Hud.ORANGE_DIM, 1.2)
	for i in 8:
		var a2 := float(i) * TAU / 8.0 + PI / 8.0
		var bp := c + Vector2(cos(a2), sin(a2)) * (R - 7.0)
		draw_circle(bp, 3.2, Color(0, 0, 0))
		draw_circle(bp, 2.0, Color(0.42, 0.36, 0.32))
	draw_circle(c, screen_r + 1.5, Color(0, 0, 0))
	draw_circle(c, screen_r, Hud.SCREEN)
	draw_arc(c, screen_r, 0, TAU, 96, Hud.ORANGE_DIM, 1.2)
	draw_arc(c, screen_r - 4.0, -0.9, 0.9, 24, Color(0.9, 0.2, 0.1, 0.55), 1.2)
	draw_arc(c, screen_r - 4.0, PI - 0.9, PI + 0.9, 24, Color(0.9, 0.2, 0.1, 0.55), 1.2)
	draw_circle(c + Vector2(-14, R - 9), 2.5, Hud.BLUE)
	draw_circle(c + Vector2(14, R - 9), 2.5, Hud.RED)
	Hud.outlined(self, title, Vector2(c.x - 80, size.y - 19), 11, Hud.AMBER, 160.0, HORIZONTAL_ALIGNMENT_CENTER)
