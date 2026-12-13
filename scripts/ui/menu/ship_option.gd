class_name ShipOption
extends OptionButton
## Drop-down of every ship in the ShipLibrary (premades and the player's own); starts on the last one used.

var entries: Array = []


func _ready() -> void:
	entries = ShipLibrary.all_ships()
	for entry in entries:
		add_item("%s  (%s)" % [entry["name"], entry["source"]])
	for i in range(entries.size()):
		if entries[i]["name"] == ShipLibrary.last_ship.get("name", ""):
			select(i)


## The chosen library entry ({name, source, path, bp}); also remembered as the last ship.
func choose() -> Dictionary:
	var entry: Dictionary = entries[selected]
	ShipLibrary.set_last_ship(entry["name"], entry["source"], entry["path"])
	return entry
