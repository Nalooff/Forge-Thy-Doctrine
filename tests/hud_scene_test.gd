extends SceneTree
## The HUD and arena are scenes: category nodes exist, every mode page opens, panels wire up, shots land in Projectiles.
var fails := 0


func check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1


func _frames(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame


func _initialize() -> void:
	var game: Node = get_root().get_node("Game")
	game.session = {"mode": "sandbox", "ship": Premades.lance(), "return_scene": "res://scenes/main_menu.tscn"}
	var arena: Node = load("res://scenes/arena.tscn").instantiate()
	get_root().add_child(arena)
	await _frames(15)
	for node_name in ["WorldSpace", "Ships", "Projectiles", "Effects", "CamRig", "TacticalView", "Hud"]:
		check(arena.get_node_or_null("%" + node_name) != null, "arena scene has a %s node" % node_name)
	check(arena.get_node("%Ships").get_child_count() == 2, "both ships are spawned under the Ships node")
	check(arena.get_node("%Ships").get_child(0).get_node("Modules").get_child_count() > 5, "a ship's module boxes live under its Modules node")
	var hud = arena.hud
	check(hud.get_node("%TestRangePanel") != null and hud.panels.has(hud.get_node("%TestRangePanel")), "sandbox keeps the test range panel")
	check(hud.modules.list.get_child_count() == hud.modules.rows.size() + hud.modules.groups.size() and hud.modules.rows.size() > 3, "module list: a scene row per module (%d) plus the grouped lines (%d)" % [hud.modules.rows.size(), hud.modules.groups.size()])
	var mode_names: Array = hud.get_node("%ModeGrid").get_children().map(func(b): return String(b.get_meta("mode")))   # the buttons of hud.tscn
	for mode_name in mode_names:
		hud.sub.set_mode(mode_name)
		await _frames(2)
		hud.sub.refresh()
		check(hud.sub.open and hud.sub.panel.visible, "mode page opens: %s" % mode_name)
		if hud.sub.open:
			hud.sub.set_mode(mode_name)   # click again closes it
	# the Modules panel: grouped lines + a summary, expands moderately, shrinks back
	check(hud.modules.groups.size() < hud.modules.rows.size(), "compact module list groups by type (%d lines for %d modules)" % [hud.modules.groups.size(), hud.modules.rows.size()])
	check((hud.modules.groups[0]["row"] as Control).visible and not (hud.modules.rows[0]["row"] as Control).visible, "...and only the groups show until it is expanded")
	await _frames(15)
	check(hud.modules.summary.text.contains("modules"), "the summary line reads: %s" % hud.modules.summary.text)
	var small_w: float = hud.modules.panel.size.x
	var small_h: float = hud.modules.panel.size.y
	hud.modules.toggle_expand()
	await _frames(3)
	check(hud.modules.expanded and hud.modules.panel.size.x < small_w * 1.7 and hud.modules.panel.size.y < small_h * 2.2, "Modules panel expands moderately (%d x %d from %d x %d)" % [hud.modules.panel.size.x, hud.modules.panel.size.y, small_w, small_h])
	check((hud.modules.rows[0]["row"] as Control).visible and not (hud.modules.groups[0]["row"] as Control).visible, "...and then lists every module")
	hud.modules.toggle_expand()
	await _frames(3)
	check(not hud.modules.expanded and absf(hud.modules.panel.size.x - small_w) < 1.0, "...and shrinks back to its first size")
	# the sub panel is docked at the right (not over the middle), has category buttons, and a small tab slides out of it
	hud.sub.set_mode("Movement")
	await _frames(3)
	var view_w: float = hud.root.size.x
	check(hud.sub.panel.draggable and hud.sub.panel.get_global_rect().position.x > view_w * 0.6, "the sub panel opens docked on the right edge")
	check(hud.sub.body.find_child("Categories", true, false) != null and not hud.flyout.panel.visible, "Movement shows category buttons, no tab yet")
	hud.flyout.on_category("Move")
	await _frames(25)
	check(hud.flyout.panel.visible and hud.flyout.panel.get_global_rect().end.x <= hud.sub.panel.get_global_rect().position.x + 1.0, "pressing Move slides a tab out to the left of the sub panel")
	check(hud.flyout.panel.body.find_child("OrderList", true, false) != null, "...with the movement orders in it")
	hud.flyout.on_category("Face")
	await _frames(25)
	check(hud.flyout.panel.visible and hud.flyout.panel.body.find_child("AutoFacing", true, false) != null, "pressing Face swaps the tab's content")
	hud.flyout.on_category("Face")
	await _frames(25)
	check(not hud.flyout.panel.visible, "pressing the same category again closes the tab")
	hud.sub.set_mode("Movement")   # closes the page
	hud.sub.set_mode("Combat")
	await _frames(3)
	hud.flyout.on_category("Turrets")
	await _frames(25)
	check(hud.flyout.weapon_list != null and hud.flyout.weapon_list.item_count > 0, "Combat > Turrets lists the turrets (%d)" % hud.flyout.weapon_list.item_count)
	hud.sub.panel._move_to(Vector2(400, 120))
	await _frames(2)
	check(hud.sub.panel.get_global_rect().position.distance_to(Vector2(400, 120)) < 2.0, "dragging moves the sub panel (and its tab with it)")
	hud.sub.panel._move_to(Vector2(0, 0))
	await _frames(2)
	check(hud.sub.panel.get_global_rect().position.x >= hud.sub.panel.drag_margin_left - 1.0, "...but keeps room on its left for the tab")
	hud.sub.panel._move_to(Vector2(99999, 99999))
	await _frames(2)
	check(hud.sub.panel.get_global_rect().end.x <= view_w + 1.0 and hud.sub.panel.get_global_rect().end.y <= hud.root.size.y + 1.0, "...and it stays inside the screen")
	await _frames(3)
	# Power & Systems: three category tabs; the switches tab drives the ship's switches
	hud.sub.set_mode("Power & Systems")
	await _frames(3)
	hud.flyout.on_category("Switches")
	await _frames(25)
	var thrusters_switch := hud.flyout.panel.body.find_child("Switch_Thrusters", true, false) as CheckButton
	check(thrusters_switch != null and thrusters_switch.button_pressed, "Power > Switches lists the four switches (thrusters on)")
	thrusters_switch.button_pressed = false
	check(arena.player.switches["thrusters"] == false, "...and flipping one changes the ship's switch")
	thrusters_switch.button_pressed = true
	hud.flyout.on_category("Consumers")
	await _frames(30)
	var use_label := hud.flyout.panel.body.find_child("ConsumerInfo", true, false) as RichTextLabel
	check(use_label != null and use_label.text.contains("MW"), "Power > Power use lists the consumers")
	hud.flyout.on_category("Heat")
	await _frames(30)
	check((hud.flyout.panel.body.find_child("HeatInfo", true, false) as RichTextLabel).text.contains("heat"), "Power > Heat lists the hottest modules")
	hud.sub.set_mode("Power & Systems")
	var before: int = arena.get_node("%Projectiles").get_child_count()
	arena._spawn_ship(Premades.anvil(), 1, Vector3(0, 0, -300), Vector3(0, 0, 1))
	var shot := Projectile.spawn(arena, arena.player, {"kind": "kinetic", "damage": 1.0, "pen": 1.0, "radius": 0.0, "speed": 300.0, "range": 600.0}, Vector3(0, 0, -20), Vector3(0, 0, -1), Vector3.ZERO, null)
	check(shot.get_parent() == arena.get_node("%Projectiles"), "a round is spawned under the Projectiles node")
	check(arena.get_node("%Projectiles").get_child_count() > before, "...which now holds it (%d)" % arena.get_node("%Projectiles").get_child_count())
	Fx.burst(arena, Vector3(0, 0, -30), 2.0, Color.WHITE, 0.2)
	check(arena.get_node("%Effects").get_child_count() > 0, "effects are spawned under the Effects node")
	arena.ws.shift(Vector3(5000, 0, 0))
	check(absf(shot.global_position.x + 5000.0) < 1.0, "a floating-origin shift moves the round inside its container")
	print("FAILS: ", fails)
	quit(1 if fails > 0 else 0)
