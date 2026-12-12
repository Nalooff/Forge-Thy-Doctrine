extends SceneTree
## Tactical view (M): the scene goes dark and comes back exactly, radar detection rules, colours, filters.
var fails := 0
const TV = preload("res://scripts/arena/tactical_view.gd")


func check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
		await process_frame


func _col(tv, s) -> Variant:
	for c in tv.contacts:
		if c["ship"] == s:
			return c["col"]
	return null


func _initialize() -> void:
	check(TV.ranges(6000.0, 1200.0) == Vector2(1200.0, 600.0), "missiles and cold targets: half the radar range")
	check(TV.ranges(400.0, 1200.0) == Vector2(400.0, 400.0), "no radar room: 400 m for everything")
	check(TV.time_to_impact(Vector3(100, 0, 0), Vector3(-5, 0, 0), 5.0, 300.0) < 0.0, "a missile moving away has no time to impact")
	check(absf(TV.time_to_impact(Vector3(600, 0, 0), Vector3(300, 0, 0), 300.0, 300.0) - 2.0) < 0.01, "600 m at 300 m/s: 2 s")

	var g: Node = get_root().get_node("Game")
	g.session = {"mode": "sandbox", "ship": Premades.lance(), "return_scene": "res://scenes/main_menu.tscn"}
	var ar: Node = load("res://scenes/arena.tscn").instantiate()
	get_root().add_child(ar)
	await _frames(20)
	var tv = ar.tactical
	var me: Ship = ar.player
	var enemy: Ship = ar._dummy
	var hull_before: Material = enemy.hull_mi.material_override
	var mode_before: int = ar.env.background_mode
	var glow_before: bool = ar.env.glow_enabled
	check(not tv.active and not tv.is_processing() and not ar.hud.tac_panel.visible, "off at the start, costs nothing")

	ar.set_map_mode(true)
	await _frames(3)
	check(tv.active and ar.env.background_mode == Environment.BG_COLOR and not ar.sun.visible and not ar.backdrop.visible, "M: black scene, no sun, no far bodies")
	check(ar.hud.tac_panel.visible, "legend and filters shown")
	check(_col(tv, enemy) == TV.ENEMY and enemy.hull_mi.material_override != hull_before, "the dummy is a red silhouette")
	check(me.hull_mi.material_override != me.hull_mat, "own ship is a silhouette too")

	tv.set_filter("enemy", false)
	await _frames(2)
	check(_col(tv, enemy) == null and enemy.hull_mi.layers == 0, "enemy filter hides it")
	tv.set_filter("enemy", true)
	tv.set_filter("rocks", false)
	check(not ar.streamer.visible, "rocks filter")
	tv.set_filter("rocks", true)

	ar.hud.radar_zoom = 8000.0
	me.switches["radar"] = false
	enemy.global_position = me.global_position + Vector3(0, 0, -900.0)
	await _frames(3)
	check(_col(tv, enemy) == null and tv.ghosts.size() == 1, "without radar, a ship 900 m away leaves only a ghost")
	me.switches["radar"] = true

	ar.set_map_mode(false)
	await _frames(2)
	check(not tv.active and not tv.is_processing() and not ar.hud.tac_panel.visible, "M again: off")
	check(ar.env.background_mode == mode_before and ar.env.glow_enabled == glow_before and ar.sun.visible and ar.backdrop.visible and ar.streamer.visible, "scene restored")
	check(enemy.hull_mi.material_override == hull_before and enemy.hull_mi.layers != 0 and me.hull_mi.material_override == me.hull_mat, "ship materials restored")
	ar.queue_free()
	await process_frame
	print("FAILS: %d" % fails)
	quit(1 if fails > 0 else 0)
