extends Node
## Autoload "Settings": player options, saved to user://settings.json whenever one changes.

const FILE := "user://settings.json"

var assist := true:
	set(value):
		assist = value
		save()
var shake := true:
	set(value):
		shake = value
		save()
var mouse_sens := 0.0022:
	set(value):
		mouse_sens = value
		save()

var _loading := false


func _ready() -> void:
	load_settings()


func load_settings() -> void:
	var file := FileAccess.open(FILE, FileAccess.READ)
	if file == null:
		return
	var data = JSON.parse_string(file.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		return
	_loading = true
	assist = bool(data.get("assist", assist))
	shake = bool(data.get("shake", shake))
	mouse_sens = float(data.get("mouse_sens", mouse_sens))
	_loading = false


func save() -> void:
	if _loading or not is_inside_tree():
		return
	var file := FileAccess.open(FILE, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify({"assist": assist, "shake": shake, "mouse_sens": mouse_sens}, "\t"))
