class_name HudModules
extends Node
## The Modules panel: one line per module type (compact) or per module (expanded), filtered by the category tabs.
## The panel itself is built in scenes/ui/hud.tscn; this script only fills and refreshes it.

const ROW_SCENE := preload("res://scenes/ui/widgets/module_row.tscn")
const TABS := ["All", "Cmd", "Power", "Drive", "Arms", "Sens"]
## Tab index of each module type (0 = only shown under "All").
const CATEGORY := {"commander_post": 1, "generator": 2, "engine_room": 2, "thruster": 3, "turret_bay": 4, "turret_control": 4, "barrel": 4, "radar_room": 5}
const ORDER := ["commander_post", "generator", "engine_room", "thruster", "turret_control", "turret_bay", "barrel", "radar_room"]

var rows: Array = []      # one per module: {m, bar, pw, nm, row}
var groups: Array = []    # one per module type (the compact view): {type, members, row, bar, pw, nm}
var expanded := false
var filter := 0
var _anchors := Vector4.ZERO
@onready var panel: ConsolePanel = %ModulesPanel
@onready var list: VBoxContainer = %ModuleList
@onready var summary: Label = %ModulesSummary


func _ready() -> void:
	panel.set_tabs(TABS)
	panel.tab_changed.connect(func(i: int):
		filter = i
		apply_filter())
	%ModulesExpand.pressed.connect(toggle_expand)


## Builds the rows for a ship.
func bind(ship: Ship) -> void:
	for c in list.get_children():
		c.queue_free()
	rows.clear()
	groups.clear()
	var sorted := ship.mods.duplicate()
	sorted.sort_custom(func(a, b): return ORDER.find(a["type"]) < ORDER.find(b["type"]))
	var by_type := {}
	for m in sorted:
		if not by_type.has(m["type"]):
			by_type[m["type"]] = []
			var group_row: ModuleRow = ROW_SCENE.instantiate()
			list.add_child(group_row)
			groups.append({"type": m["type"], "members": by_type[m["type"]], "row": group_row, "bar": group_row.bar, "pw": group_row.power_label, "nm": group_row.name_label})
		(by_type[m["type"]] as Array).append(m)
	for entry in groups:
		var members: Array = entry["members"]
		var label_text: String = members[0]["label"]
		(entry["nm"] as Label).text = label_text if members.size() == 1 else "%s x%d" % [label_text, members.size()]
	for m in sorted:
		var row: ModuleRow = ROW_SCENE.instantiate()
		list.add_child(row)
		row.name_label.text = "%s #%d" % [m["label"], m["id"]]
		row.set_expanded(expanded)
		rows.append({"m": m, "bar": row.bar, "pw": row.power_label, "nm": row.name_label, "row": row})
	apply_filter()


func apply_filter() -> void:
	for r in rows:
		var cat: int = CATEGORY.get(r["m"]["type"], 0)
		(r["row"] as Control).visible = expanded and (filter == 0 or cat == filter)
	for entry in groups:
		var group_cat: int = CATEGORY.get(entry["type"], 0)
		(entry["row"] as Control).visible = not expanded and (filter == 0 or group_cat == filter)


## The panel grows into a tall list with wide columns (and shrinks back). The expanded size is the
## panel's "expanded_anchors" metadata in hud.tscn.
func toggle_expand() -> void:
	expanded = not expanded
	if expanded:
		_anchors = Hud.anchors_of(panel)
		Hud.set_anchors(panel, panel.get_meta("expanded_anchors"))
	else:
		Hud.set_anchors(panel, _anchors)
	(%ModulesExpand as Button).text = "Shrink" if expanded else "Expand"
	for entry in rows:
		(entry["row"] as ModuleRow).set_expanded(expanded)
	apply_filter()
	panel.move_to_front()


## Health bars, power use and heat colour of every line, and the one-line summary.
func refresh() -> void:
	for r in rows:
		var m: Dictionary = r["m"]
		_set_bar(r["bar"], float(m["hp"]) / float(m["max"]) * 100.0)
		var nm: Label = r["nm"]
		var pw: Label = r["pw"]
		if not m["alive"]:
			nm.add_theme_color_override("font_color", Hud.RED)
			pw.text = "DEAD"
			continue
		nm.remove_theme_color_override("font_color")
		var extra := " x%d" % int(m["ammo"]) if m["type"] == "barrel" and int(m["ammo"]) >= 0 else ""
		pw.text = ("%d%%" % int(float(m["frac"]) * 100.0) if float(m["demand"]) > 0.0 else "-") + extra
		if float(m["heat"]) >= 60.0:
			nm.add_theme_color_override("font_color", ShipData.heat_color(float(m["heat"])))
	_refresh_groups()


func _set_bar(bar: ProgressBar, percent: float) -> void:
	bar.value = percent
	bar.modulate = Color(1, 0.35, 0.3) if percent < 35.0 else Color.WHITE


## Grouped lines: average health, how many are alive, power or ammo.
func _refresh_groups() -> void:
	var damaged := 0
	var dead := 0
	var total := 0
	for entry in groups:
		var members: Array = entry["members"]
		var hp := 0.0
		var hp_max := 0.0
		var alive := 0
		var frac_sum := 0.0
		var demand := 0.0
		var ammo := -1
		var heat := 0.0
		for m in members:
			hp += float(m["hp"])
			hp_max += float(m["max"])
			heat = maxf(heat, float(m["heat"]))
			total += 1
			if m["alive"]:
				alive += 1
				frac_sum += float(m["frac"])
				demand += float(m["demand"])
				if m["type"] == "barrel" and int(m["ammo"]) >= 0:
					ammo = maxi(ammo, 0) + int(m["ammo"])
				if float(m["hp"]) < float(m["max"]) * 0.999:
					damaged += 1
			else:
				dead += 1
		_set_bar(entry["bar"], hp / maxf(hp_max, 0.001) * 100.0)
		var nm: Label = entry["nm"]
		var pw: Label = entry["pw"]
		if alive < members.size():
			pw.text = "%d/%d" % [alive, members.size()] if alive > 0 else "DEAD"
			nm.add_theme_color_override("font_color", Hud.RED)
		else:
			nm.remove_theme_color_override("font_color")
			if heat >= 60.0:
				nm.add_theme_color_override("font_color", ShipData.heat_color(heat))
			pw.text = ("%d%%" % int(frac_sum / float(maxi(alive, 1)) * 100.0) if demand > 0.0 else "-") + (" x%d" % ammo if ammo >= 0 else "")
	summary.text = "%d modules   %d damaged   %d dead" % [total, damaged, dead]
	summary.add_theme_color_override("font_color", Hud.RED if dead > 0 else (Color(1.0, 0.8, 0.3) if damaged > 0 else Hud.AMBER))
