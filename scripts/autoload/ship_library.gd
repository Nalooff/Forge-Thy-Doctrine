extends Node
## Autoload "ShipLibrary": the premade ships plus the player's ship files (JSON), and which ship was used last.

const USER_SHIPS := "user://ships"
const DRAFTS := "user://drafts"
const LAST_FILE := "user://last_ship.json"

var last_ship := {}   # {"name", "source", "path"} of the last ship loaded / saved / flown


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(USER_SHIPS)
	DirAccess.make_dir_recursive_absolute(DRAFTS)
	var file := FileAccess.open(LAST_FILE, FileAccess.READ)
	if file:
		var data = JSON.parse_string(file.get_as_text())
		if typeof(data) == TYPE_DICTIONARY:
			last_ship = data


func all_ships() -> Array:
	var out: Array = []
	for premade in Premades.all():
		out.append({"name": premade["name"], "source": "premade", "path": "", "bp": premade})
	var dir := DirAccess.open(USER_SHIPS)
	if dir:
		for file_name in dir.get_files():
			if file_name.ends_with(".json"):
				var user_bp := load_ship_file(USER_SHIPS + "/" + file_name)
				if not user_bp.is_empty():
					out.append({"name": user_bp["name"], "source": "user", "path": USER_SHIPS + "/" + file_name, "bp": user_bp})
	return out


func load_ship_file(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var data = JSON.parse_string(file.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		return {}
	return ShipData.normalize(data)


func save_ship(bp: Dictionary, dir := USER_SHIPS) -> String:
	var file_name: String = String(bp.get("name", "ship")).to_lower().strip_edges()
	var clean := ""
	for ch in file_name:
		clean += ch if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") else "_"
	if clean == "":
		clean = "ship"
	DirAccess.make_dir_recursive_absolute(dir)
	var path := "%s/%s.json" % [dir, clean]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return ""
	file.store_string(JSON.stringify(bp, "\t"))
	return path


func set_last_ship(ship_name: String, source: String, path: String) -> void:
	last_ship = {"name": ship_name, "source": source, "path": path}
	var file := FileAccess.open(LAST_FILE, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(last_ship))


## Blueprint of the last loaded ship (falls back to the first premade).
func last_ship_bp() -> Dictionary:
	for entry in all_ships():
		if entry["name"] == last_ship.get("name", "") and entry["source"] == last_ship.get("source", ""):
			return entry["bp"]
	return Premades.dart()
