class_name HudSub
extends Node
## Panel 2 (the mode buttons) and the sub panel that opens above it: one page scene per mode (scenes/ui/sub_*.tscn),
## with a live text block that is refreshed a few times a second.

const NEEDS := {
	"Defense": "a Defense Bay (not in this prototype)", "Comms": "a Communication Room / Dish (roadmap step 3+)",
	"Crew Cmd": "crew simulation (roadmap step 6)", "Boarding": "Breach Pods and Doors (roadmap step 6)",
	"Hangar/Fleet": "a Hangar (roadmap step 7)", "AI/Auto": "AI core options (roadmap step 3+)",
}
const LOCKED_SCENE := preload("res://scenes/ui/sub_locked.tscn")
const PAGES := {
	"Movement": preload("res://scenes/ui/sub_movement.tscn"),
	"Combat": preload("res://scenes/ui/sub_combat.tscn"),
	"Sensors": preload("res://scenes/ui/sub_sensors.tscn"),
	"Power & Systems": preload("res://scenes/ui/sub_power.tscn"),
}

var hud: Hud
var mode := "Movement"
var open := false
var text: RichTextLabel                 # the live text block of the open page
var _was_open := false
@onready var panel: ConsolePanel = %SubPanel
@onready var body: VBoxContainer = %SubBody
@onready var flyout: HudFlyout = %FlyoutLogic


func setup() -> void:
	for mode_button in %ModeGrid.get_children():
		mode_button.pressed.connect(set_mode.bind(String(mode_button.get_meta("mode"))))
	_refresh_label()


func set_mode(m: String) -> void:
	if open and mode == m:
		open = false
		panel.visible = false
		_refresh_label()
		return
	mode = m
	open = true
	panel.visible = true
	panel.title = m.to_upper()
	flyout.close(false)
	for c in body.get_children():
		c.queue_free()
	text = null
	if NEEDS.has(m):
		var locked: Control = LOCKED_SCENE.instantiate()
		body.add_child(locked)
		(locked.get_node("%NeedsLabel") as Label).text = "This mode needs %s." % NEEDS[m]
	elif PAGES.has(m):
		var page: Control = PAGES[m].instantiate()
		body.add_child(page)
		text = page.get_node("%SubText")
		match m:
			"Movement":
				var assist: CheckButton = page.get_node("%AssistCheck")
				assist.button_pressed = hud.arena.player.assist if hud.arena.player else true
				assist.toggled.connect(func(on: bool): hud.arena.set_assist(on))
				flyout.wire_page(page)
			"Combat", "Power & Systems":
				flyout.wire_page(page)
			"Sensors":
				page.get_node("%ZoomIn").pressed.connect(func(): hud.radar_zoom = maxf(250.0, hud.radar_zoom * 0.5))
				page.get_node("%ZoomOut").pressed.connect(func(): hud.radar_zoom = minf(8000.0, hud.radar_zoom * 2.0))
	_refresh_label()


func _refresh_label() -> void:
	(%ModeLabel as Label).text = "Mode: %s%s - click again to %s" % [mode, "" if open else " (closed)", "close" if open else "open"]


## Hides the page (e.g. while the tactical map is up) and brings it back later.
func hide_page() -> void:
	_was_open = open
	open = false
	panel.visible = false
	_refresh_label()


func restore_page() -> void:
	if _was_open:
		open = true
		panel.visible = true
		refresh()
	_was_open = false


## Rewrites the live text of the open page (and of the open flyout tab).
func refresh() -> void:
	var ship := hud.ship
	if not open or text == null or ship == null or not is_instance_valid(ship):
		return
	var t := ""
	match mode:
		"Movement":
			t = _movement_text(ship)
		"Combat":
			flyout.refresh_weapons()
			t = _combat_text(ship)
		"Sensors":
			t = _sensors_text(ship)
		"Power & Systems":
			t = _power_text(ship)
	text.text = t


func _movement_text(ship: Ship) -> String:
	var vl := ship.global_transform.basis.inverse() * ship.linear_velocity
	if flyout.panel.visible and flyout.category == "Speed":
		flyout.set_text("SpeedInfo", "Thrust  fwd %.0f  back %.0f  right %.0f\n        left %.0f  up %.0f  down %.0f kN\nRCS %.0f kN    Mass %.0f t\nTurning %.2f rad/s" % [ship.caps[0], ship.caps[1], ship.caps[2], ship.caps[3], ship.caps[4], ship.caps[5], ship.rcs_cap, ship.mass, ship.angular_velocity.length()])
	return "Order    [color=#ffe680]%s[/color]\nFacing   [color=#ffe680]%s[/color]\nSpeed    [color=#ffe680]%.0f m/s[/color]    fwd %.0f   side %.0f   up %.0f" % [hud.arena.order_text(), hud.arena.facing_text(), ship.linear_velocity.length(), -vl.z, vl.x, vl.y]


func _combat_text(ship: Ship) -> String:
	var t := "Turrets selected   [color=#ffe680]%d[/color]\n" % hud.arena.sel_weapons.size()
	var target := ship.target
	if target != null and is_instance_valid(target) and target.alive:
		return t + "Main lock: [color=#ffe680]%s[/color]  %d m  hull %d%%" % [target.name, int(ship.global_position.distance_to(target.global_position)), int(target.hull_hp / target.hull_hp_max * 100.0)]
	return t + "No main lock (press T)"


func _sensors_text(ship: Ship) -> String:
	var contacts: Array = []
	for s in get_tree().get_nodes_in_group("ships"):
		if s != ship:
			contacts.append(s)
	contacts.sort_custom(func(a, b): return ship.global_position.distance_to(a.global_position) < ship.global_position.distance_to(b.global_position))
	var t := "Contacts (radar range %d m)\n" % int(minf(hud.radar_zoom, ship.radar_range()))
	for o in contacts:
		var l := ship.to_local(o.global_position)
		var col := "#ff4030" if o.team != ship.team else "#40f266"
		t += "[color=%s]%s[/color]  %s  %d m  bearing %d  hull %d%%\n" % [col, o.name, o.stats["class"], int(ship.global_position.distance_to(o.global_position)), int(rad_to_deg(atan2(l.x, -l.z))), int(o.hull_hp / o.hull_hp_max * 100.0)]
	return t


func _power_text(ship: Ship) -> String:
	var hottest := "%s #%d %d%%" % [ship.heat_hottest["label"], ship.heat_hottest["id"], int(ship.heat_peak)] if not ship.heat_hottest.is_empty() else "-"
	if flyout.panel.visible and flyout.category == "Consumers":
		flyout.set_text("ConsumerInfo", _consumers_text(ship))
	elif flyout.panel.visible and flyout.category == "Heat":
		flyout.set_text("HeatInfo", _heat_text(ship))
	return "Power    [color=#ffe680]%.0f / %.0f MW[/color]   satisfied %d%%\nHull heat   [color=#ffe680]%d%%[/color]   hottest %s" % [ship.power_supply, ship.power_demand, int(ship.power_frac * 100.0), int(ship.hull_temp), hottest]


func _consumers_text(ship: Ship) -> String:
	var consumers: Array = ship.mods.filter(func(m): return float(m["demand"]) > 0.0)
	consumers.sort_custom(func(a, b): return float(a["prio"]) < float(b["prio"]))
	var t := ""
	for m in consumers:
		t += "%s #%d   %.1f MW   %d%%\n" % [m["label"], m["id"], m["demand"], int(float(m["frac"]) * 100.0)]
	return t


func _heat_text(ship: Ship) -> String:
	var hot: Array = ship.mods.duplicate()
	hot.sort_custom(func(a, b): return float(a["heat"]) > float(b["heat"]))
	var t := "Heat centre z %+.1f m\n" % ship.heat_centroid.z
	for i in range(mini(6, hot.size())):
		var hm: Dictionary = hot[i]
		t += "%s #%d   %d%%   %.1f MW heat%s\n" % [hm["label"], hm["id"], int(float(hm["heat"])), float(hm["hwaste"]), "   OUTPUT -%d%%" % int((1.0 - float(hm["hfrac"])) * 100.0) if float(hm["hfrac"]) < 0.99 else ""]
	return t
