class_name Hud
extends CanvasLayer
## Command console (GDD 4.2) as a riveted black-iron / ember-orange "war machine" bridge board.
## Everything you see is built in scenes/ui/hud.tscn (panels, buttons, gauges). The scripts only fill it:
##   this script   - wires the arena in, feedback (ticker, log, flash), mouse blocking, the per-frame refresh
##   hud/hud_modules.gd  Modules panel          hud/hud_status.gd  ship model, gauges, telemetry (Panel 1)
##   hud/hud_sub.gd      mode buttons + sub panel   hud/hud_flyout.gd  the tab that slides out of the sub panel
##   hud/hud_log.gd      objectives / log / scoreboard
## Layout numbers are in a 1600x900 reference viewport.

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
var radar_zoom := 1200.0
var speed_limit := 150.0
var panels: Array = []          # every panel that blocks mouse clicks meant for the 3D view
var _ticker_time := 0.0
var _refresh_time := 0.0

@onready var root: Control = %Root
@onready var overlay: HudOverlay = %Overlay
@onready var modules: HudModules = %ModulesLogic
@onready var status: HudStatus = %StatusLogic
@onready var sub: HudSub = %SubLogic
@onready var flyout: HudFlyout = %FlyoutLogic
@onready var journal: HudLog = %LogLogic
@onready var tac_panel: ConsolePanel = %TacticalPanel      # legend + filters of the tactical view
@onready var tac_range: Label = %TacticalRange


# ================================================================== drawing helpers (used by the code-drawn world markers)
static func chamfer(w: float, h: float, c: float, o := 0.0) -> PackedVector2Array:
	return PackedVector2Array([Vector2(c + o, o), Vector2(w - c - o, o), Vector2(w - o, c + o), Vector2(w - o, h - c - o), Vector2(w - c - o, h - o), Vector2(c + o, h - o), Vector2(o, h - c - o), Vector2(o, c + o)])


static func outlined(ci: CanvasItem, text: String, pos: Vector2, size: int, col: Color, width := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var font: Font = UiStyle.display_font() if size >= 14 else UiStyle.body_font()
	ci.draw_string_outline(font, pos, text, align, width, size, 3, Color(0, 0, 0, 0.95))
	ci.draw_string(font, pos, text, align, width, size, col)


## Panels expand by swapping their anchors (the expanded values are "expanded_anchors" metadata in hud.tscn).
static func anchors_of(panel: Control) -> Vector4:
	return Vector4(panel.anchor_left, panel.anchor_top, panel.anchor_right, panel.anchor_bottom)


static func set_anchors(panel: Control, a: Vector4) -> void:
	panel.anchor_left = a.x
	panel.anchor_top = a.y
	panel.anchor_right = a.z
	panel.anchor_bottom = a.w
	panel.offset_left = 0.0
	panel.offset_top = 0.0
	panel.offset_right = 0.0
	panel.offset_bottom = 0.0


# ================================================================== setup
## Wires the scene's nodes to the arena.
func setup(a) -> void:
	arena = a
	overlay.hud = self
	(%Radar as Radar3D).hud = self
	for part in [flyout, sub]:
		part.hud = self
	sub.setup()
	status.setup(self)
	for c in root.get_children():
		if c is ConsolePanel or c is RoundPanel:
			panels.append(c)
	panels.append(flyout.panel)
	if arena.mode == "sandbox":
		_setup_test_range()
	else:
		panels.erase(%TestRangePanel)
		%TestRangePanel.queue_free()
	for check in %Filters.get_children():
		var key := String(check.get_meta("filter"))
		check.button_pressed = bool(arena.tactical.filters[key])
		check.toggled.connect(func(on: bool): arena.tactical.set_filter(key, on))
	%RespawnButton.pressed.connect(func(): arena.respawn_now())
	%ResumeButton.pressed.connect(func(): arena.set_paused(false))
	var leave_button: Button = %LeaveButton
	leave_button.text = "Back to ship editor" if Game.session.get("return_scene", "") == Game.SHIP_EDITOR else "Back to main menu"
	leave_button.pressed.connect(func(): arena.leave())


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


func bind_ship(s: Ship) -> void:
	ship = s
	modules.bind(s)
	status.preview.bind(s)


# ================================================================== panels the arena shows and hides
func show_pause(on: bool) -> void:
	%PausePanel.visible = on


func show_respawn(on: bool, ships: Array = []) -> void:
	%RespawnPanel.visible = on
	var pick: OptionButton = %RespawnPicker
	if on and pick.item_count == 0:
		for s in ships:
			pick.add_item(s["name"])


func respawn_choice() -> int:
	return (%RespawnPicker as OptionButton).selected


func set_respawn_text(t: String) -> void:
	(%RespawnLabel as Label).text = t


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


# ================================================================== feedback
func log_msg(t: String) -> void:
	journal.add(t)


func say(t: String, color := Color.WHITE) -> void:
	var ticker: Label = %Ticker
	ticker.text = t
	ticker.add_theme_color_override("font_color", color)
	ticker.modulate.a = 1.0
	_ticker_time = 5.0


func flash() -> void:
	var flash_rect: ColorRect = %Flash
	flash_rect.color = Color(1, 0, 0, 0.3)
	create_tween().tween_property(flash_rect, "color:a", 0.0, 0.5)


# ================================================================== per frame
func _process(delta: float) -> void:
	overlay.queue_redraw()
	if _ticker_time > 0.0:
		_ticker_time -= delta
		if _ticker_time < 1.0:
			(%Ticker as Label).modulate.a = _ticker_time
	_refresh_time += delta
	if _refresh_time < 0.2 or ship == null or not is_instance_valid(ship):
		return
	_refresh_time = 0.0
	modules.refresh()
	status.refresh(self)
	journal.refresh(self)
	sub.refresh()
