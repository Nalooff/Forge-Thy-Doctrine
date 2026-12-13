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
	check(hud.get_node("%TestRangePanel") != null and hud.panels.has(hud.test_range_panel), "sandbox keeps the test range panel")
	check(hud.mod_list.get_child_count() == hud.rows.size() and hud.rows.size() > 3, "module list: one scene row per module (%d)" % hud.rows.size())
	for mode_name in hud.MODES:
		hud.set_mode(mode_name)
		await _frames(2)
		hud._refresh_sub()
		check(hud.sub_open and hud.sub_panel.visible, "mode page opens: %s" % mode_name)
		if hud.sub_open:
			hud.set_mode(mode_name)   # click again closes it
	hud.set_mode("Combat")
	await _frames(3)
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
