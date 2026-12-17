class_name HudFlyout
extends Node
## The small tab that slides out to the left of the sub panel, one per category button (Move, Face, Turrets...).
## Each tab is its own scene (scenes/ui/fly_*.tscn); this script wires the buttons of the tab that is open.

const SCENES := {
	"Move": preload("res://scenes/ui/fly_move.tscn"),
	"Face": preload("res://scenes/ui/fly_face.tscn"),
	"Speed": preload("res://scenes/ui/fly_speed.tscn"),
	"View": preload("res://scenes/ui/fly_view.tscn"),
	"Target": preload("res://scenes/ui/fly_target.tscn"),
	"Turrets": preload("res://scenes/ui/fly_turrets.tscn"),
	"Assign": preload("res://scenes/ui/fly_assign.tscn"),
	"Switches": preload("res://scenes/ui/fly_switches.tscn"),
	"Consumers": preload("res://scenes/ui/fly_consumers.tscn"),
	"Heat": preload("res://scenes/ui/fly_heat.tscn"),
}

var hud: Hud
var category := ""
var weapon_list: ItemList            # only exists while the Turrets tab is open
var _buttons: Array = []             # the category buttons of the open mode page
var _tween: Tween
@onready var panel: ConsolePanel = %Flyout


## Category buttons of a mode page: each slides a tab out (press again to close it).
func wire_page(page: Control) -> void:
	_buttons.clear()
	for button in page.get_node("%Categories").get_children():
		_buttons.append(button)
		button.pressed.connect(on_category.bind(String(button.get_meta("category"))))


func on_category(tab: String) -> void:
	if panel.visible and category == tab:
		close()
	else:
		open(tab)


func open(tab: String) -> void:
	for c in panel.body.get_children():
		c.queue_free()
	weapon_list = null
	category = tab
	panel.title = tab.to_upper()
	var page: Control = SCENES[tab].instantiate()
	panel.body.add_child(page)
	_wire_tab(tab, page)
	for button in _buttons:
		(button as Button).set_pressed_no_signal(String(button.get_meta("category")) == tab)
	# slide out from behind the sub panel, to its left
	if _tween != null and _tween.is_valid():
		_tween.kill()
	if not panel.visible:
		panel.visible = true
		panel.modulate.a = 0.0
		panel.position.x = -60.0
	_tween = create_tween().set_parallel(true)
	_tween.tween_property(panel, "position:x", -(panel.size.x + 8.0), 0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(panel, "modulate:a", 1.0, 0.15)


func close(animate := true) -> void:
	category = ""
	weapon_list = null
	for button in _buttons:
		if is_instance_valid(button):
			(button as Button).set_pressed_no_signal(false)
	if _tween != null and _tween.is_valid():
		_tween.kill()
	if animate and panel.visible:
		_tween = create_tween().set_parallel(true)
		_tween.tween_property(panel, "position:x", -60.0, 0.15)
		_tween.tween_property(panel, "modulate:a", 0.0, 0.15)
		_tween.chain().tween_callback(func(): panel.visible = false)
	else:
		panel.visible = false


func _wire_tab(tab: String, page: Control) -> void:
	var arena = hud.arena
	match tab:
		"Move":
			for order_button in page.get_node("%OrderList").get_children():
				order_button.pressed.connect(_order.bind(String(order_button.get_meta("order"))))
		"Face":
			page.get_node("%AutoFacing").pressed.connect(func(): arena.set_facing_auto())
			page.get_node("%LockHeading").pressed.connect(func(): arena.lock_heading_now())
			page.get_node("%LockDirection").pressed.connect(func(): arena.tuner.begin("lockdir"))
			page.get_node("%FacePoint").pressed.connect(func(): arena.tuner.begin("facepoint"))
			page.get_node("%FaceShip").pressed.connect(_order.bind("lookat"))
		"Speed":
			var limit_value: Label = page.get_node("%SpeedValue")
			var limit_slider: HSlider = page.get_node("%SpeedSlider")
			limit_value.text = "%d m/s" % int(hud.speed_limit)
			limit_slider.value = hud.speed_limit
			limit_slider.value_changed.connect(func(v: float):
				hud.speed_limit = v
				limit_value.text = "%d m/s" % int(v))
		"View":
			page.get_node("%StandardView").pressed.connect(func(): arena.set_map_mode(false))
			page.get_node("%TacticalMap").pressed.connect(func(): arena.set_map_mode(true))
			page.get_node("%CenterMap").pressed.connect(func(): arena.rig.map_follow = true)
			page.get_node("%GoToCursor").pressed.connect(func(): arena._go_to_cursor())
		"Target":
			page.get_node("%LockTarget").pressed.connect(func(): arena.lock_target())
			page.get_node("%ClearLock").pressed.connect(func(): arena.clear_lock())
		"Turrets":
			weapon_list = page.get_node("%WeaponList")
			weapon_list.multi_selected.connect(func(_i: int, _on: bool): _selection_changed())
			weapon_list.item_selected.connect(func(_i: int): _selection_changed())
			for quick_button in page.get_node("%QuickGrid").get_children():
				var kind := String(quick_button.get_meta("select"))
				quick_button.pressed.connect(func(): arena.select_weapons(kind))
			refresh_weapons()
		"Switches":
			for switch_button in page.get_node("%SwitchList").get_children():
				var key := String(switch_button.get_meta("switch"))
				switch_button.button_pressed = bool(arena.player.switches[key]) if arena.player else true
				switch_button.toggled.connect(func(on: bool): arena.player.switches[key] = on)
		"Assign":
			page.get_node("%PickShip").pressed.connect(func(): arena.tuner.begin("wpick"))
			page.get_node("%NearestEnemy").pressed.connect(func(): arena.assign_nearest())
			page.get_node("%LockedTarget").pressed.connect(func(): arena.assign_weapons(null, "main"))
			page.get_node("%CursorAim").pressed.connect(func(): arena.assign_weapons(null, "cursor"))


func _order(k: String) -> void:
	match k:
		"hold", "brake", "none":
			hud.arena.set_order(k)
		_:
			hud.arena.tuner.begin(k)


func _selection_changed() -> void:
	var ids: Array = []
	for i in weapon_list.get_selected_items():
		ids.append(weapon_list.get_item_metadata(i))
	hud.arena.sel_weapons = ids
	hud.sub.refresh()


## Keeps the turret list in step with the ship (texts) and with arena.sel_weapons (selection).
func refresh_weapons() -> void:
	var arena = hud.arena
	if weapon_list == null or not is_instance_valid(weapon_list) or arena == null:
		return
	var units: Array = arena.weapon_units()
	if weapon_list.item_count != units.size():
		weapon_list.clear()
		for u in units:
			var i := weapon_list.add_item(arena.weapon_unit_text(u))
			weapon_list.set_item_metadata(i, u["id"])
	else:
		for i in units.size():
			weapon_list.set_item_text(i, arena.weapon_unit_text(units[i]))
			weapon_list.set_item_metadata(i, units[i]["id"])
	for i in weapon_list.item_count:
		var want: bool = arena.sel_weapons.has(weapon_list.get_item_metadata(i))
		if want != weapon_list.is_selected(i):
			if want:
				weapon_list.select(i, false)
			else:
				weapon_list.deselect(i)


## Sets the text of a RichTextLabel inside the open tab (e.g. "SpeedInfo", "HeatInfo").
func set_text(node_name: String, text: String) -> void:
	var label := panel.body.find_child(node_name, true, false) as RichTextLabel
	if label != null:
		label.text = text
