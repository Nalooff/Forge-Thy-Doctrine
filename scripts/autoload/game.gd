extends Node
## Autoload "Game": what survives a scene change (the blueprint being edited, the session handed to the arena)
## and the one door every scene switch goes through (the SceneFader autoload scene).

const MAIN_MENU := "res://scenes/main_menu.tscn"
const SHIP_EDITOR := "res://scenes/ship_editor.tscn"
const ARENA := "res://scenes/arena.tscn"

var editing_bp: Dictionary = {}   # blueprint being edited (survives the trip to the test range)
var session: Dictionary = {}      # data handed to the arena scene


func goto_scene(path: String) -> void:
	SceneFader.change_scene(path)
