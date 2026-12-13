class_name SandboxForm
extends VBoxContainer
## Sandbox / tutorial setup: pick a ship and a map, then start the arena.

var tutorial := false

@onready var ship_option: ShipOption = %ShipOption
@onready var map_picker: MapPicker = %MapPicker


func configure(is_tutorial: bool) -> void:
	tutorial = is_tutorial
	map_picker.setup(MapDefs.DEFAULT_ID)
	%StartButton.pressed.connect(_start)


func _start() -> void:
	var entry := ship_option.choose()
	Game.session = {"mode": "sandbox", "ship": entry["bp"], "return_scene": Game.MAIN_MENU, "tutorial": tutorial, "map": map_picker.selected_id()}
	Game.goto_scene(Game.ARENA)
