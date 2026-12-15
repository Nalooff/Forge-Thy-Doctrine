class_name Hud
extends CanvasLayer
## Command console (GDD 4.2) as a riveted black-iron / ember-orange "war machine" bridge board.
## Layout follows the HUD mock-up: Panel 3 (modules, category tabs) bottom-left, round Panel 4 (radar),
## Panel 2 (modes) bottom-centre, round Panel 5 (objectives / log toggle), Panel 1 (3D ship model with
## Basic / Exploded / Onion tabs + telemetry) bottom-right, and a Sub Panel 2 that rises above Panel 2.
## Layout numbers are in a 1600x900 reference viewport (see scenes/ui/hud.tscn).

const MODE_NEEDS := {
	"Defense": "a Defense Bay (not in this prototype)", "Comms": "a Communication Room / Dish (roadmap step 3+)",
	"Crew Cmd": "crew simulation (roadmap step 6)", "Boarding": "Breach Pods and Doors (roadmap step 6)",
	"Hangar/Fleet": "a Hangar (roadmap step 7)", "AI/Auto": "AI core options (roadmap step 3+)",
}
const MODES := ["Movement", "Combat", "Defense", "Sensors", "Comms", "Crew Cmd", "Boarding", "Hangar/Fleet", "Power & Systems", "AI/Auto"]   # same list as the buttons in hud.tscn
const MOD_TABS := ["All", "Cmd", "Power", "Drive", "Arms", "Sens"]
const MOD_CATEGORY := {"commander_post": 1, "generator": 2, "engine_room": 2, "thruster": 3, "turret_bay": 4, "turret_control": 4, "barrel": 4, "radar_room": 5}

const AMBER := Color(1.0, 0.66, 0.22)
const ORANGE := Color(0.95, 0.42, 0.08)
const ORANGE_DIM := Color(0.6, 0.27, 0.07)
const EMBER := Color(1.0, 0.82, 0.45)
const RED := Color(0.9, 0.12, 0.08)
const BLUE := Color(0.35, 0.65, 1.0)
const IRON := Color(0.075, 0.065, 0.065)
const SCREEN := Color(0.03, 0.014, 0.012)

var arena
var ship: Ship
var mode := "Movement"
var sub_open := false
var radar_zoom := 1200.0
var speed_limit := 150.0
var weapon_list: ItemList              # only exists while the Turrets tab is open
var groups: Array = []                  # module rows grouped by type (the compact Modules view)
var _fly_category := ""
var _fly_tween: Tween
var _cat_buttons: Array = []
var sub_text: RichTextLabel
var mod_filter := 0
var rows: Array = []
var panels: Array = []          # every panel that blocks mouse clicks meant for the 3D view
var _sub_was_open := false
var _p1_anchors := Vector4.ZERO
var _modules_anchors := Vector4.ZERO
var modules_expanded := false
var _heat_warned := {}
var _acc := 0.0
var _slow := 0.0
var _ticker_t := 0.0

# the nodes of scenes/ui/hud.tscn (unique names)
@onready var root: Control = %Root
@onready var overlay: HudOverlay = %Overlay
@onready var radar: Radar3D = %Radar
@onready var radar_panel: RoundPanel = %RadarPanel
@onready var log_panel: RoundPanel = %LogPanel
@onready var sub_panel: ConsolePanel = %SubPanel
@onready var sub_body: VBoxContainer = %SubBody
@onready var flyout: ConsolePanel = %Flyout          # the small tab that slides out of the sub panel
@onready var modules_panel: ConsolePanel = %ModulesPanel
@onready var lbl_mod_summary: Label = %ModulesSummary
@onready var mod_list: VBoxContainer = %ModuleList
@onready var mode_panel: ConsolePanel = %ModePanel
@onready var lbl_mode: Label = %ModeLabel
@onready var btn_giveup: Button = %GiveUpButton
@onready var p1: ConsolePanel = %ShipPanel
@onready var preview: ShipPreview = %ShipPreview
@onready var gauges_box: HBoxContainer = %Gauges
@onready var bar_hull: SegBar = %HullBar
@onready var bar_power: SegBar = %PowerBar
@onready var bar_thr: SegBar = %ThrottleBar
@onready var bar_wpn: SegBar = %WeaponBar
@onready var bar_heat: SegBar = %HeatBar
@onready var lbl_telemetry: Label = %TelemetryLabel
@onready var lbl_target: Label = %TargetLabel
@onready var lbl_score: Label = %ScoreLabel
@onready var log_box: RichTextLabel = %LogBox
@onready var score_box: RichTextLabel = %ScoreBox
@onready var test_range_panel: ConsolePanel = %TestRangePanel
@onready var tac_panel: ConsolePanel = %TacticalPanel      # legend + filters of the tactical view
@onready var tac_range: Label = %TacticalRange
@onready var ticker: Label = %Ticker
@onready var help: Label = %Help
@onready var flash_rect: ColorRect = %Flash
@onready var respawn_panel: ConsolePanel = %RespawnPanel
@onready var respawn_lbl: Label = %RespawnLabel
@onready var respawn_pick: OptionButton = %RespawnPicker
@onready var pause_panel: ConsolePanel = %PausePanel

const MODULE_ROW_SCENE := preload("res://scenes/ui/widgets/module_row.tscn")
const SUB_LOCKED_SCENE := preload("res://scenes/ui/sub_locked.tscn")
const SUB_SCENES := {
	"Movement": preload("res://scenes/ui/sub_movement.tscn"),
	"Combat": preload("res://scenes/ui/sub_combat.tscn"),
	"Sensors": preload("res://scenes/ui/sub_sensors.tscn"),
	"Power & Systems": preload("res://scenes/ui/sub_power.tscn"),
}
## The small tabs that slide out of the sub panel, one per category button.
const FLY_SCENES := {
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


# ================================================================== custom drawn widgets
static func chamfer(w: float, h: float, c: float, o := 0.0) -> PackedVector2Array:
	return PackedVector2Array([Vector2(c + o, o), Vector2(w - c - o, o), Vector2(w - o, c + o), Vector2(w - o, h - c - o), Vector2(w - c - o, h - o), Vector2(c + o, h - o), Vector2(o, h - c - o), Vector2(o, c + o)])


static func outlined(ci: CanvasItem, text: String, pos: Vector2, size: int, col: Color, width := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var font: Font = UiStyle.display_font() if size >= 14 else UiStyle.body_font()
	ci.draw_string_outline(font, pos, text, align, width, size, 3, Color(0, 0, 0, 0.95))
	ci.draw_string(font, pos, text, align, width, size, col)


# ================================================================== theme + helpers
## Wires the scene's nodes to the arena. The layout itself lives in scenes/ui/hud.tscn.
func setup(a) -> void:
	arena = a
	overlay.hud = self
	radar.hud = self
	panels = [sub_panel, flyout, radar_panel, log_panel, modules_panel, mode_panel, p1, test_range_panel, tac_panel, respawn_panel, pause_panel]
	%ObjectivesTab.pressed.connect(_p5_tab.bind(false))
	%LogTab.pressed.connect(_p5_tab.bind(true))
	modules_panel.set_tabs(MOD_TABS)
	%ModulesExpand.pressed.connect(_toggle_modules_expand)
	modules_panel.tab_changed.connect(func(i: int):
		mod_filter = i
		_apply_mod_filter())
	for mode_button in %ModeGrid.get_children():
		mode_button.pressed.connect(set_mode.bind(String(mode_button.get_meta("mode"))))
	btn_giveup.pressed.connect(func(): arena.give_up())
	p1.set_tabs(ShipPreview.TABS)
	p1.tab_changed.connect(func(i: int): preview.set_view(i))
	preview.expand_requested.connect(_expand_p1)
	if arena.mode == "sandbox":
		_setup_test_range()
	else:
		panels.erase(test_range_panel)
		test_range_panel.queue_free()
	_setup_tactical_panel()
	%RespawnButton.pressed.connect(func(): arena.respawn_now())
	_setup_pause()
	_refresh_mode_label()


## The Modules panel grows into a tall list with wide columns (and shrinks back).
func _toggle_modules_expand() -> void:
	modules_expanded = not modules_expanded
	if modules_expanded:
		_modules_anchors = Vector4(modules_panel.anchor_left, modules_panel.anchor_top, modules_panel.anchor_right, modules_panel.anchor_bottom)
		modules_panel.anchor_left = 66.0 / 1600.0
		modules_panel.anchor_top = 480.0 / 900.0
		modules_panel.anchor_right = 530.0 / 1600.0
		modules_panel.anchor_bottom = 1.0
	else:
		modules_panel.anchor_left = _modules_anchors.x
		modules_panel.anchor_top = _modules_anchors.y
		modules_panel.anchor_right = _modules_anchors.z
		modules_panel.anchor_bottom = _modules_anchors.w
	(%ModulesExpand as Button).text = "Shrink" if modules_expanded else "Expand"
	for entry in rows:
		(entry["row"] as ModuleRow).set_expanded(modules_expanded)
	_apply_mod_filter()
	modules_panel.move_to_front()


## Panel 1 can grow into an inspector: more room for the hover card, the exploded spread and the deck slices.
func _expand_p1(on: bool) -> void:
	if on:
		_p1_anchors = Vector4(p1.anchor_left, p1.anchor_top, p1.anchor_right, p1.anchor_bottom)
		p1.anchor_left = 840.0 / 1600.0
		p1.anchor_right = 1592.0 / 1600.0
		p1.anchor_top = 290.0 / 900.0
		p1.anchor_bottom = 1.0
	else:
		p1.anchor_left = _p1_anchors.x
		p1.anchor_top = _p1_anchors.y
		p1.anchor_right = _p1_anchors.z
		p1.anchor_bottom = _p1_anchors.w
	gauges_box.visible = not on          # the inspector is all 3D ship; the gauges are for the small panel
	p1.move_to_front()


func _p5_tab(show_log: bool) -> void:
	log_box.visible = show_log
	lbl_score.visible = not show_log


func _setup_test_range() -> void:
	var ships: Array = ShipLibrary.all_ships()
	var ship_pick: OptionButton = %ShipPicker
	for entry in ships:
		ship_pick.add_item("%s%s" % [entry["name"], "" if entry["source"] == "premade" else " *"])
	var behavior_pick: OptionButton = %BehaviorPicker
	%SpawnButton.pressed.connect(func(): arena.spawn_dummy(ships[ship_pick.selected]["bp"], ["static", "drift", "spin", "sentry", "hunter"][behavior_pick.selected]))
	%RepairButton.pressed.connect(func(): arena.repair_player())
	%ShootHullCheck.toggled.connect(func(on: bool): arena.test_shot_on = on)
	var weapon_pick: OptionButton = %WeaponPicker
	for weapon in ShipData.WEAPONS:
		weapon_pick.add_item(weapon)
	weapon_pick.item_selected.connect(func(i: int): arena.test_shot_weapon = ShipData.WEAPONS[i])


func _setup_tactical_panel() -> void:
	for check in %Filters.get_children():
		var key := String(check.get_meta("filter"))
		check.button_pressed = bool(arena.tactical.filters[key])
		check.toggled.connect(func(on: bool): arena.tactical.set_filter(key, on))


func _setup_pause() -> void:
	%ResumeButton.pressed.connect(func(): arena.set_paused(false))
	var leave_button: Button = %LeaveButton
	leave_button.text = "Back to ship editor" if Game.session.get("return_scene", "") == Game.SHIP_EDITOR else "Back to main menu"
	leave_button.pressed.connect(func(): arena.leave())


func show_pause(on: bool) -> void:
	pause_panel.visible = on


func show_respawn(on: bool, ships: Array = []) -> void:
	respawn_panel.visible = on
	if on and respawn_pick.item_count == 0:
		for s in ships:
			respawn_pick.add_item(s["name"])


func bind_ship(s: Ship) -> void:
	ship = s
	for c in mod_list.get_children():
		c.queue_free()
	rows.clear()
	groups.clear()
	var order := ["commander_post", "generator", "engine_room", "thruster", "turret_control", "turret_bay", "barrel", "radar_room"]
	var sorted := s.mods.duplicate()
	sorted.sort_custom(func(a, b): return order.find(a["type"]) < order.find(b["type"]))
	# compact view: one line per module type (Thruster x4); expanded view: every module
	var by_type := {}
	for m in sorted:
		if not by_type.has(m["type"]):
			by_type[m["type"]] = []
			var group_row: ModuleRow = MODULE_ROW_SCENE.instantiate()
			mod_list.add_child(group_row)
			groups.append({"type": m["type"], "members": by_type[m["type"]], "row": group_row, "bar": group_row.bar, "pw": group_row.power_label, "nm": group_row.name_label})
		(by_type[m["type"]] as Array).append(m)
	for entry in groups:
		var members: Array = entry["members"]
		var label_text: String = members[0]["label"]
		(entry["nm"] as Label).text = label_text if members.size() == 1 else "%s x%d" % [label_text, members.size()]
	for m in sorted:
		var row: ModuleRow = MODULE_ROW_SCENE.instantiate()
		mod_list.add_child(row)
		row.name_label.text = "%s #%d" % [m["label"], m["id"]]
		row.set_expanded(modules_expanded)
		rows.append({"m": m, "bar": row.bar, "pw": row.power_label, "nm": row.name_label, "row": row})
	preview.bind(s)
	_apply_mod_filter()


func _apply_mod_filter() -> void:
	for r in rows:
		var cat: int = MOD_CATEGORY.get(r["m"]["type"], 0)
		(r["row"] as Control).visible = modules_expanded and (mod_filter == 0 or cat == mod_filter)
	for entry in groups:
		var group_cat: int = MOD_CATEGORY.get(entry["type"], 0)
		(entry["row"] as Control).visible = not modules_expanded and (mod_filter == 0 or group_cat == mod_filter)


## Fills the grouped lines (average health, how many are alive, power or ammo) and the one-line summary.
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
		var bar := entry["bar"] as ProgressBar
		bar.value = hp / maxf(hp_max, 0.001) * 100.0
		bar.modulate = Color(1, 0.35, 0.3) if bar.value < 35.0 else Color.WHITE
		var nm: Label = entry["nm"]
		var pw: Label = entry["pw"]
		if alive < members.size():
			pw.text = "%d/%d" % [alive, members.size()] if alive > 0 else "DEAD"
			nm.add_theme_color_override("font_color", RED)
		else:
			nm.remove_theme_color_override("font_color")
			if heat >= 60.0:
				nm.add_theme_color_override("font_color", ShipData.heat_color(heat))
			pw.text = ("%d%%" % int(frac_sum / float(maxi(alive, 1)) * 100.0) if demand > 0.0 else "-") + (" x%d" % ammo if ammo >= 0 else "")
	lbl_mod_summary.text = "%d modules   %d damaged   %d dead" % [total, damaged, dead]
	lbl_mod_summary.add_theme_color_override("font_color", RED if dead > 0 else (Color(1.0, 0.8, 0.3) if damaged > 0 else AMBER))


# ================================================================== modes and sub panel
func set_mode(m: String) -> void:
	if sub_open and mode == m:
		sub_open = false
		sub_panel.visible = false
		_refresh_mode_label()
		return
	mode = m
	sub_open = true
	sub_panel.visible = true
	sub_panel.title = m.to_upper()
	sub_panel.queue_redraw()
	_close_flyout(false)
	for c in sub_body.get_children():
		c.queue_free()
	sub_text = null
	if MODE_NEEDS.has(m):
		var locked: Control = SUB_LOCKED_SCENE.instantiate()
		sub_body.add_child(locked)
		(locked.get_node("%NeedsLabel") as Label).text = "This mode needs %s." % MODE_NEEDS[m]
	elif SUB_SCENES.has(m):
		var page: Control = SUB_SCENES[m].instantiate()
		sub_body.add_child(page)
		sub_text = page.get_node("%SubText")
		match m:
			"Movement":
				_wire_movement(page)
			"Combat":
				_wire_categories(page)
			"Sensors":
				_wire_sensors(page)
			"Power & Systems":
				_wire_categories(page)
	_refresh_mode_label()


func _refresh_mode_label() -> void:
	if lbl_mode:
		lbl_mode.text = "Mode: %s%s - click again to %s" % [mode, "" if sub_open else " (closed)", "close" if sub_open else "open"]


func _wire_movement(page: Control) -> void:
	var assist: CheckButton = page.get_node("%AssistCheck")
	assist.button_pressed = arena.player.assist if arena.player else true
	assist.toggled.connect(func(on: bool): arena.set_assist(on))
	_wire_categories(page)


## Category buttons of a mode page: each slides a small tab out of the sub panel (press again to close it).
func _wire_categories(page: Control) -> void:
	_cat_buttons.clear()
	for category_button in page.get_node("%Categories").get_children():
		_cat_buttons.append(category_button)
		var category := String(category_button.get_meta("category"))
		category_button.pressed.connect(_on_category.bind(category))


func _on_category(category: String) -> void:
	if flyout.visible and _fly_category == category:
		_close_flyout()
		return
	_open_flyout(category)


func _open_flyout(category: String) -> void:
	for c in flyout.body.get_children():
		c.queue_free()
	weapon_list = null
	_fly_category = category
	flyout.title = category.to_upper()
	flyout.queue_redraw()
	var page: Control = FLY_SCENES[category].instantiate()
	flyout.body.add_child(page)
	match category:
		"Move":
			for order_button in page.get_node("%OrderList").get_children():
				order_button.pressed.connect(_movement_button.bind(String(order_button.get_meta("order"))))
		"Face":
			page.get_node("%AutoFacing").pressed.connect(func(): arena.set_facing_auto())
			page.get_node("%LockHeading").pressed.connect(func(): arena.lock_heading_now())
			page.get_node("%LockDirection").pressed.connect(func(): arena.tuner.begin("lockdir"))
			page.get_node("%FacePoint").pressed.connect(func(): arena.tuner.begin("facepoint"))
			page.get_node("%FaceShip").pressed.connect(_movement_button.bind("lookat"))
		"Speed":
			var limit_value: Label = page.get_node("%SpeedValue")
			var limit_slider: HSlider = page.get_node("%SpeedSlider")
			limit_value.text = "%d m/s" % int(speed_limit)
			limit_slider.value = speed_limit
			limit_slider.value_changed.connect(func(v: float):
				speed_limit = v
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
			weapon_list.multi_selected.connect(func(_i: int, _on: bool): _weapon_list_changed())
			weapon_list.item_selected.connect(func(_i: int): _weapon_list_changed())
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
	for category_button in _cat_buttons:
		(category_button as Button).set_pressed_no_signal(String(category_button.get_meta("category")) == category)
	# slide out from behind the sub panel, to its left
	if _fly_tween != null and _fly_tween.is_valid():
		_fly_tween.kill()
	if not flyout.visible:
		flyout.visible = true
		flyout.modulate.a = 0.0
		flyout.position.x = -60.0
	_fly_tween = create_tween().set_parallel(true)
	_fly_tween.tween_property(flyout, "position:x", -308.0, 0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_fly_tween.tween_property(flyout, "modulate:a", 1.0, 0.15)


func _close_flyout(animate := true) -> void:
	_fly_category = ""
	weapon_list = null
	for category_button in _cat_buttons:
		if is_instance_valid(category_button):
			(category_button as Button).set_pressed_no_signal(false)
	if _fly_tween != null and _fly_tween.is_valid():
		_fly_tween.kill()
	if animate and flyout.visible:
		_fly_tween = create_tween().set_parallel(true)
		_fly_tween.tween_property(flyout, "position:x", -60.0, 0.15)
		_fly_tween.tween_property(flyout, "modulate:a", 0.0, 0.15)
		_fly_tween.chain().tween_callback(func(): flyout.visible = false)
	else:
		flyout.visible = false


func _movement_button(k: String) -> void:
	match k:
		"hold", "brake", "none":
			arena.set_order(k)
		_:
			arena.tuner.begin(k)


func hide_sub() -> void:
	_sub_was_open = sub_open
	sub_open = false
	if sub_panel != null:
		sub_panel.visible = false
	_refresh_mode_label()


func restore_sub() -> void:
	if _sub_was_open and sub_panel != null:
		sub_open = true
		sub_panel.visible = true
		sub_panel.queue_redraw()
		_refresh_sub()
	_sub_was_open = false


func _weapon_list_changed() -> void:
	var ids: Array = []
	for i in weapon_list.get_selected_items():
		ids.append(weapon_list.get_item_metadata(i))
	arena.sel_weapons = ids
	_refresh_sub()


## Keeps the turret list in step with the ship (texts) and with arena.sel_weapons (selection).
func refresh_weapons() -> void:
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


func _wire_sensors(page: Control) -> void:
	page.get_node("%ZoomIn").pressed.connect(func(): radar_zoom = maxf(250.0, radar_zoom * 0.5))
	page.get_node("%ZoomOut").pressed.connect(func(): radar_zoom = minf(8000.0, radar_zoom * 2.0))


func _set_fly_text(node_name: String, text: String) -> void:
	var label := flyout.body.find_child(node_name, true, false) as RichTextLabel
	if label != null:
		label.text = text


func _refresh_sub() -> void:
	if not sub_open or sub_text == null or ship == null or not is_instance_valid(ship):
		return
	var t := ""
	match mode:
		"Movement":
			var vl := ship.global_transform.basis.inverse() * ship.linear_velocity
			t += "Order    [color=#ffe680]%s[/color]\n" % arena.order_text()
			t += "Facing   [color=#ffe680]%s[/color]\n" % arena.facing_text()
			t += "Speed    [color=#ffe680]%.0f m/s[/color]    fwd %.0f   side %.0f   up %.0f" % [ship.linear_velocity.length(), -vl.z, vl.x, vl.y]
			if flyout.visible and _fly_category == "Speed":
				var info := flyout.body.find_child("SpeedInfo", true, false) as RichTextLabel
				if info != null:
					info.text = "Thrust  fwd %.0f  back %.0f  right %.0f\n        left %.0f  up %.0f  down %.0f kN\nRCS %.0f kN    Mass %.0f t\nTurning %.2f rad/s" % [ship.caps[0], ship.caps[1], ship.caps[2], ship.caps[3], ship.caps[4], ship.caps[5], ship.rcs_cap, ship.mass, ship.angular_velocity.length()]

		"Combat":
			refresh_weapons()
			t += "Turrets selected   [color=#ffe680]%d[/color]\n" % arena.sel_weapons.size()
			if ship.target != null and is_instance_valid(ship.target) and ship.target.alive:
				t += "Main lock: [color=#ffe680]%s[/color]  %d m  hull %d%%" % [ship.target.name, int(ship.global_position.distance_to(ship.target.global_position)), int(ship.target.hull_hp / ship.target.hull_hp_max * 100.0)]
			else:
				t += "No main lock (press T)"
		"Sensors":
			var contacts: Array = []
			for s in get_tree().get_nodes_in_group("ships"):
				var o := s as Ship
				if o != ship:
					contacts.append(o)
			contacts.sort_custom(func(a, b): return ship.global_position.distance_to(a.global_position) < ship.global_position.distance_to(b.global_position))
			t += "Contacts (radar range %d m)\n" % int(minf(radar_zoom, ship.radar_range()))
			for o in contacts:
				var d := ship.global_position.distance_to(o.global_position)
				var l := ship.to_local(o.global_position)
				var col := "#ff4030" if o.team != ship.team else "#40f266"
				t += "[color=%s]%s[/color]  %s  %d m  bearing %d  hull %d%%\n" % [col, o.name, o.stats["class"], int(d), int(rad_to_deg(atan2(l.x, -l.z))), int(o.hull_hp / o.hull_hp_max * 100.0)]
		"Power & Systems":
			t += "Power    [color=#ffe680]%.0f / %.0f MW[/color]   satisfied %d%%\n" % [ship.power_supply, ship.power_demand, int(ship.power_frac * 100.0)]
			t += "Hull heat   [color=#ffe680]%d%%[/color]   hottest %s" % [int(ship.hull_temp), (("%s #%d %d%%" % [ship.heat_hottest["label"], ship.heat_hottest["id"], int(ship.heat_peak)]) if not ship.heat_hottest.is_empty() else "-")]
			if flyout.visible and _fly_category == "Consumers":
				var consumers: Array = []
				for m in ship.mods:
					if float(m["demand"]) > 0.0:
						consumers.append(m)
				consumers.sort_custom(func(a, b): return float(a["prio"]) < float(b["prio"]))
				var use_text := ""
				for m in consumers:
					use_text += "%s #%d   %.1f MW   %d%%\n" % [m["label"], m["id"], m["demand"], int(float(m["frac"]) * 100.0)]
				_set_fly_text("ConsumerInfo", use_text)
			elif flyout.visible and _fly_category == "Heat":
				var hot: Array = ship.mods.duplicate()
				hot.sort_custom(func(a, b): return float(a["heat"]) > float(b["heat"]))
				var heat_text := "Heat centre z %+.1f m\n" % ship.heat_centroid.z
				for i in range(mini(6, hot.size())):
					var hm: Dictionary = hot[i]
					heat_text += "%s #%d   %d%%   %.1f MW heat%s\n" % [hm["label"], hm["id"], int(float(hm["heat"])), float(hm["hwaste"]), "   OUTPUT -%d%%" % int((1.0 - float(hm["hfrac"])) * 100.0) if float(hm["hfrac"]) < 0.99 else ""]
				_set_fly_text("HeatInfo", heat_text)
	sub_text.text = t


# ================================================================== feedback
func log_msg(t: String) -> void:
	log_box.append_text(t + "\n")


func say(t: String, color := Color.WHITE) -> void:
	ticker.text = t
	ticker.add_theme_color_override("font_color", color)
	ticker.modulate.a = 1.0
	_ticker_t = 5.0


func flash() -> void:
	flash_rect.color = Color(1, 0, 0, 0.3)
	var tw := create_tween()
	tw.tween_property(flash_rect, "color:a", 0.0, 0.5)


func is_mouse_over_ui() -> bool:
	var mp := root.get_viewport().get_mouse_position()
	for p in panels:
		var c := p as Control
		if not c.is_visible_in_tree():
			continue
		if c is RoundPanel:
			if mp.distance_to(c.get_global_rect().get_center()) < c.size.x * 0.5:
				return true
		elif c.get_global_rect().has_point(mp):
			return true
	return false


func _objective_text() -> String:
	var t := ""
	if arena.mode == "freematch":
		match arena.ruleset:
			"elim":
				t = "TEAM ELIMINATION\nOne life each. Be the last\nteam standing.\n\n"
			"dm":
				t = "DEATHMATCH\nEveryone is an enemy.\nFirst to %d kills wins.\n\n" % arena.kill_limit
			_:
				t = "TEAM DEATHMATCH\nUnlimited respawns. First\nteam to %d kills wins.\n\n" % arena.kill_limit
	else:
		t = "TEST RANGE\nNo objectives. Spawn dummies,\nfly, and fire at your own hull.\n\n"
	return t + arena.score_text()


func _process(delta: float) -> void:
	overlay.queue_redraw()
	radar.queue_redraw()
	if _ticker_t > 0.0:
		_ticker_t -= delta
		if _ticker_t < 1.0:
			ticker.modulate.a = _ticker_t
	_acc += delta
	if _acc < 0.2 or ship == null or not is_instance_valid(ship):
		return
	_acc = 0.0
	_slow += 1.0
	for r in rows:
		var m: Dictionary = r["m"]
		var bar := r["bar"] as ProgressBar
		bar.value = float(m["hp"]) / float(m["max"]) * 100.0
		bar.modulate = Color(1, 0.35, 0.3) if bar.value < 35.0 else Color.WHITE
		var nm: Label = r["nm"]
		var pw: Label = r["pw"]
		if not m["alive"]:
			nm.add_theme_color_override("font_color", RED)
			pw.text = "DEAD"
		else:
			nm.remove_theme_color_override("font_color")
			var extra := ""
			if m["type"] == "barrel" and int(m["ammo"]) >= 0:
				extra = " x%d" % int(m["ammo"])
			pw.text = ("%d%%" % int(float(m["frac"]) * 100.0) if float(m["demand"]) > 0.0 else "-") + extra
	_refresh_groups()
	var f := ship.forward()
	var stuck := ship.alive and not ship.can_move()
	if not ship.alive:
		lbl_telemetry.text = "SHIP DESTROYED"
	elif stuck:
		lbl_telemetry.text = "NO THRUST - keep firing or give up"
	else:
		lbl_telemetry.text = "SPD %3.0f  HDG %03.0f  PIT %+03.0f  %s %s" % [ship.linear_velocity.length(), fposmod(rad_to_deg(atan2(f.x, -f.z)), 360.0), rad_to_deg(asin(clampf(f.y, -1, 1))), "AST" if ship.assist else "MAN", "FP" if arena.rig.first_person else "CMD"]
	lbl_telemetry.add_theme_color_override("font_color", RED if (stuck or not ship.alive) else AMBER)
	bar_hull.value = ship.hull_hp / ship.hull_hp_max
	_refresh_heat()
	bar_power.value = ship.power_frac
	var th_d := 0.0
	var th_p := 0.0
	var wp_d := 0.0
	var wp_p := 0.0
	for m in ship.mods:
		if m["type"] == "thruster":
			th_p += float(m["ms"]["peak"])
			th_d += float(m["demand"])
		elif m["type"] == "barrel":
			wp_p += float(m["ms"]["peak"])
			wp_d += float(m["demand"])
	bar_thr.value = th_d / th_p if th_p > 0.0 else 0.0
	bar_wpn.value = wp_d / wp_p if wp_p > 0.0 else 0.0
	for b in [bar_hull, bar_power, bar_thr, bar_wpn]:
		(b as SegBar).queue_redraw()
	if ship.target != null and is_instance_valid(ship.target) and ship.target.alive:
		lbl_target.text = "TGT %s  %dm  hull %d%%" % [ship.target.name, int(ship.global_position.distance_to(ship.target.global_position)), int(ship.target.hull_hp / ship.target.hull_hp_max * 100.0)]
	else:
		lbl_target.text = "TGT none"
	btn_giveup.visible = stuck
	lbl_score.text = _objective_text()
	_refresh_sub()
	if int(_slow) % 2 == 0:
		_refresh_scoreboard()


## Heat gauge (hottest module), row tint in the module list and one warning per module that starts to overheat.
func _refresh_heat() -> void:
	bar_heat.value = clampf(ship.heat_peak / ShipData.HEAT_CRIT, 0.0, 1.0)
	bar_heat.col = ShipData.heat_color(ship.heat_peak)
	bar_heat.queue_redraw()
	for r in rows:
		var m: Dictionary = r["m"]
		var nm: Label = r["nm"]
		if bool(m["alive"]) and float(m["heat"]) >= 60.0:
			nm.add_theme_color_override("font_color", ShipData.heat_color(float(m["heat"])))
	for m in ship.mods:
		var id := int(m["id"])
		var t := float(m["heat"])
		if bool(m["alive"]) and t >= ShipData.HEAT_WARN and not _heat_warned.has(id):
			_heat_warned[id] = true
			say("OVERHEATING: %s #%d  %d%%" % [m["label"], id, int(t)], Color(1.0, 0.45, 0.2))
			log_msg("[color=#ff8040]Overheating:[/color] %s #%d at %d%% - lower its load or switch it off" % [m["label"], id, int(t)])
		elif t < ShipData.HEAT_WARN - 12.0:
			_heat_warned.erase(id)


func _refresh_scoreboard() -> void:
	var t := "[color=#f26b14][b]NAME[/b][/color]\n"
	for s in get_tree().get_nodes_in_group("ships"):
		var o := s as Ship
		var col := "#ffd070" if o == ship else ("#40f266" if o.team == ship.team else "#ff4a30")
		t += "[color=%s]%s[/color]\n" % [col, o.name]
	for s in get_tree().get_nodes_in_group("wrecks"):
		t += "[color=#666060][s]%s[/s][/color]\n" % (s as Ship).name
	score_box.text = t
