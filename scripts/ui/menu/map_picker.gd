class_name MapPicker
extends VBoxContainer
## Map drop-down with a description line. The playgrounds: one per size, 100 km up to 1,000,000 km.

var ids: Array = []

@onready var map_option: OptionButton = %MapOption
@onready var description: Label = %MapDescription


func setup(default_id: String) -> void:
	for map_def in MapDefs.all():
		map_option.add_item("%s   (%s)" % [map_def["name"], MapDefs.size_label(map_def)])
		ids.append(String(map_def["id"]))
	map_option.select(maxi(ids.find(default_id), 0))
	map_option.item_selected.connect(_show_description)
	_show_description(map_option.selected)


func selected_id() -> String:
	return String(ids[map_option.selected])


func _show_description(index: int) -> void:
	var map_def: Dictionary = MapDefs.get_def(String(ids[index]))
	description.text = "%s\nCube of %s per side. Everything outside the players is generated around them, so size costs nothing." % [map_def["desc"], MapDefs.size_label(map_def)]
