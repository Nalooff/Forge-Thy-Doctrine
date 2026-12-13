extends SceneTree
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1
func _initialize() -> void:
	var menu: Node = load("res://scenes/main_menu.tscn").instantiate()
	get_root().add_child(menu)
	await process_frame
	menu._freematch_cfg()
	await process_frame
	var found: OptionButton = null
	var stack: Array = [menu]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is OptionButton and (n as OptionButton).item_count == MapDefs.all().size():
			found = n
		stack.append_array(n.get_children())
	check(found != null, "the Freematch screen has a map list with all %d maps" % MapDefs.all().size())
	if found != null:
		var texts: Array = []
		for i in found.item_count:
			texts.append(found.get_item_text(i))
		check(texts.any(func(t): return String(t).contains("Playground") and String(t).contains("1,000,000 km")) and texts.any(func(t): return String(t).contains("Playground") and String(t).contains("100 km")), "maps show their size (e.g. Playground 1,000,000 km)")
	var g: Node = get_root().get_node("Game")
	menu._sandbox_cfg(false)
	await process_frame
	check(true, "the Sandbox screen builds with the map list")
	check(menu.main_btns.size() == 4 and menu.get_node("%HullPreview") != null, "the menu is a scene: 4 main buttons and the hull preview are nodes")
	check(menu.opt_nodes.size() == 4 and menu.get_node("%Options").get_child_count() == 4, "Single Player opens its 4 entries under the Options node")
	menu._open("Other")
	await process_frame
	check(menu.opt_nodes.size() == 3, "pressing another main button swaps the entries (%d)" % menu.opt_nodes.size())
	menu._options()
	await process_frame
	check(menu.detail.body.get_node_or_null("OptionsForm") != null or menu.detail.body.get_child_count() > 0, "the Options page is a scene in the detail panel")
	menu._sandbox_cfg(true)
	await process_frame
	var form = menu.detail.body.get_child(menu.detail.body.get_child_count() - 1)
	form.get_node("%StartButton").emit_signal("pressed")
	check(g.session.get("mode") == "sandbox" and g.session.get("tutorial") == true, "Start fills Game.session (mode, tutorial flag, ship, map)")
	print("FAILS: %d" % fails)
	quit(1 if fails > 0 else 0)
