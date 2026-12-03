extends SceneTree
## Screenshot of a map: xvfb-run godot --rendering-driver opengl3 --script res://tests/map_shot.gd -- map_id cam_dist out.png
func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var g: Node = get_root().get_node("Game")
	g.session = {"mode": "sandbox", "ship": Premades.lance(), "map": a[0], "return_scene": "res://scenes/main_menu.tscn"}
	var ar: Node = load("res://scenes/arena.tscn").instantiate()
	get_root().add_child(ar)
	for i in 20:
		await physics_frame
		await process_frame
	ar.rig.dist = float(a[1])
	ar.rig.pitch = -0.35
	ar.rig.yaw = 0.6
	ar.hud.visible = false
	ar._map_t = 1.0
	for i in 60:
		ar.streamer.update(ar.ws.to_abs(ar.rig.cam.global_position), ar.ws.abs_of(ar.player), ar._detail_levels(), 4)
		await physics_frame
		await process_frame
	print("chunks ", ar.streamer.chunk_count(), " by level ", ar.streamer.level_counts(), " objects ", ar.streamer.object_count(), " far ", ar.rig.cam.far)
	get_root().get_viewport().get_texture().get_image().save_png(a[2])
	quit()
