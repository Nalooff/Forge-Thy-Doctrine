class_name RoundPanel
extends Control
## Round HUD panel (radar, log). Scene: scenes/ui/widgets/round_panel.tscn - a round frame texture that keeps its
## shape in any size, and a title. Put the content as a child of the panel in the scene that uses it and give it
## anchors: the screen disc is 0.0577..0.9423 of the panel, the square that fits inside the circle (text) is
## 0.1994..0.8006 (see the Radar and Tabs nodes in hud.tscn).

@export var title := "":
	set(value):
		title = value
		if is_node_ready():
			%Title.text = value


func _ready() -> void:
	%Title.text = title
