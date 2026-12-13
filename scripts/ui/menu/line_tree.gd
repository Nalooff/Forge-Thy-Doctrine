class_name LineTree
extends Control
## The connector lines that grow from a pressed main button to the entries it opens.

const RED := Color(0.62, 0.06, 0.1)

var segs: Array = []     # [Vector2 from, Vector2 to, float delay, float duration]
var t := 0.0             # seconds since the tree started growing


func _progress(segment: Array) -> float:
	return clampf((t - float(segment[2])) / maxf(float(segment[3]), 0.001), 0.0, 1.0)


func _draw() -> void:
	for segment in segs:
		var progress := _progress(segment)
		if progress > 0.0:
			draw_line(segment[0], (segment[0] as Vector2).lerp(segment[1], progress), Color(0, 0, 0, 0.9), 9.0)
	for segment in segs:
		var progress2 := _progress(segment)
		if progress2 > 0.0:
			draw_line(segment[0], (segment[0] as Vector2).lerp(segment[1], progress2), RED, 5.0)
