class_name HudStatus
extends Node
## Panel 1 (bottom right): the 3D ship model with its tabs, the five gauges, telemetry and the target line.
## Also raises the "overheating" warnings. Built in scenes/ui/hud.tscn.

var _heat_warned := {}
var _anchors := Vector4.ZERO
@onready var panel: ConsolePanel = %ShipPanel
@onready var preview: ShipPreview = %ShipPreview
@onready var heat_bar: SegBar = %HeatBar


func setup(hud: Hud) -> void:
	panel.set_tabs(ShipPreview.TABS)
	panel.tab_changed.connect(func(i: int): preview.set_view(i))
	preview.expand_requested.connect(_expand)
	%GiveUpButton.pressed.connect(func(): hud.arena.give_up())


## Panel 1 can grow into an inspector (its "expanded_anchors" metadata in hud.tscn): more room for the
## hover card, the exploded spread and the deck slices.
func _expand(on: bool) -> void:
	if on:
		_anchors = Hud.anchors_of(panel)
		Hud.set_anchors(panel, panel.get_meta("expanded_anchors"))
	else:
		Hud.set_anchors(panel, _anchors)
	(%Gauges as Control).visible = not on    # the inspector is all 3D ship; the gauges are for the small panel
	panel.move_to_front()


func refresh(hud: Hud) -> void:
	var ship := hud.ship
	var f := ship.forward()
	var stuck := ship.alive and not ship.can_move()
	var telemetry: Label = %TelemetryLabel
	if not ship.alive:
		telemetry.text = "SHIP DESTROYED"
	elif stuck:
		telemetry.text = "NO THRUST - keep firing or give up"
	else:
		telemetry.text = "SPD %3.0f  HDG %03.0f  PIT %+03.0f  %s %s" % [ship.linear_velocity.length(), fposmod(rad_to_deg(atan2(f.x, -f.z)), 360.0), rad_to_deg(asin(clampf(f.y, -1, 1))), "AST" if ship.assist else "MAN", "FP" if hud.arena.rig.first_person else "CMD"]
	telemetry.add_theme_color_override("font_color", Hud.RED if (stuck or not ship.alive) else Hud.AMBER)
	(%GiveUpButton as Button).visible = stuck
	var thrust := _load("thruster", ship)
	var weapons := _load("barrel", ship)
	(%HullBar as SegBar).value = ship.hull_hp / ship.hull_hp_max
	(%PowerBar as SegBar).value = ship.power_frac
	(%ThrottleBar as SegBar).value = thrust
	(%WeaponBar as SegBar).value = weapons
	heat_bar.value = clampf(ship.heat_peak / ShipData.HEAT_CRIT, 0.0, 1.0)
	heat_bar.col = ShipData.heat_color(ship.heat_peak)
	var target := ship.target
	if target != null and is_instance_valid(target) and target.alive:
		(%TargetLabel as Label).text = "TGT %s  %dm  hull %d%%" % [target.name, int(ship.global_position.distance_to(target.global_position)), int(target.hull_hp / target.hull_hp_max * 100.0)]
	else:
		(%TargetLabel as Label).text = "TGT none"
	_warn_overheating(hud)


## How much of the peak power of a module type is in use (0..1).
func _load(type: String, ship: Ship) -> float:
	var demand := 0.0
	var peak := 0.0
	for m in ship.mods:
		if m["type"] == type:
			peak += float(m["ms"]["peak"])
			demand += float(m["demand"])
	return demand / peak if peak > 0.0 else 0.0


## One warning per module that starts to overheat (and again once it has cooled down).
func _warn_overheating(hud: Hud) -> void:
	for m in hud.ship.mods:
		var id := int(m["id"])
		var t := float(m["heat"])
		if bool(m["alive"]) and t >= ShipData.HEAT_WARN and not _heat_warned.has(id):
			_heat_warned[id] = true
			hud.say("OVERHEATING: %s #%d  %d%%" % [m["label"], id, int(t)], Color(1.0, 0.45, 0.2))
			hud.log_msg("[color=#ff8040]Overheating:[/color] %s #%d at %d%% - lower its load or switch it off" % [m["label"], id, int(t)])
		elif t < ShipData.HEAT_WARN - 12.0:
			_heat_warned.erase(id)
