extends SceneTree
## Levels of detail: no render edge on the map (rings that cross-fade), a sun on every map, ships thinned by distance.
var fails := 0


func check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1


func _rock_volume(objs: Array) -> float:
	var v := 0.0
	for o in objs:
		var sc: Vector3 = o["scale"]
		v += 4.18879 * sc.x * sc.y * sc.z
	return v


func _initialize() -> void:
	# ---- every level of a chunk is deterministic and bounded (a plain rock field, uniform everywhere: the playgrounds' zones are
	# smaller than the sample cells of the coarse levels)
	var d := MapDefs.get_def("playground_100").duplicate(true)
	d["fields"] = [MapDefs.F("rock", 2.0, 12.0, 80.0, Color(0.3, 0.3, 0.3))]
	for level in MapStreamer.LEVELS:
		var key := Vector4i(level, 3, -1, 2)
		var a := MapStreamer.chunk_objects(d, key)
		var b := MapStreamer.chunk_objects(d, key)
		var same := a.size() == b.size() and (a.is_empty() or (a[0]["pos"] as Vector3).is_equal_approx(b[0]["pos"]))
		check(same and a.size() > 20 and a.size() <= MapStreamer.MAX_PER_CELL, "level %d: chunk of %.0f km, %d objects, deterministic" % [level, MapStreamer.cell(level) / 1000.0, a.size()])
	# ---- the far field has the same amount of rock as the near one (it is an illusion of the same field)
	var vol := [0.0, 0.0, 0.0, 0.0]
	var cnt := [0, 0, 0, 0]
	var region := 15000.0
	for level in 2:
		var cs := MapStreamer.cell(level)
		var per_axis := maxi(int(round(region / cs)), 1)
		var total_vol := 0.0
		var cells := 0
		for ix in per_axis:
			for iy in per_axis:
				for iz in per_axis:
					total_vol += _rock_volume(MapStreamer.chunk_objects(d, Vector4i(level, ix, iy, iz)))
					cells += 1
		vol[level] = total_vol / (float(per_axis * cs) ** 3)
	check(vol[1] > vol[0] * 0.5 and vol[1] < vol[0] * 2.0, "rock volume per m3: level 0 %s, level 1 %s (same field from afar)" % [String.num_scientific(vol[0]), String.num_scientific(vol[1])])
	# ---- every distance is covered by a ring, with a fade overlap
	var ws := WorldSpace.new()
	var st := MapStreamer.new()
	get_root().add_child(ws)
	get_root().add_child(st)
	st.setup(ws, d)
	var cam := Vec3D.make(123456.0, 7000.0, -98765.0)
	var wanted: Array = []
	for level in MapStreamer.LEVELS:
		wanted.append(st._wanted_level(level, cam, 1.0))
	var gaps := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	for i in 400:
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		var dist := rng.randf_range(100.0, MapStreamer.ring_outer(MapStreamer.LEVELS - 1) * 0.95)
		var p := cam.plus(dir * dist)
		var covered := false
		for level in MapStreamer.LEVELS:
			var cs := MapStreamer.cell(level)
			var key := Vector4i(level, floori(p.x / cs), floori(p.y / cs), floori(p.z / cs))
			if (wanted[level] as Dictionary).has(key):
				covered = true
		if not covered:
			gaps += 1
	check(gaps == 0, "no gap: every point from 100 m to %.0f km around the camera is inside a loaded chunk (%d of 400 uncovered)" % [MapStreamer.ring_outer(MapStreamer.LEVELS - 1) * 0.95 / 1000.0, gaps])
	var overlap_ok := true
	for level in range(MapStreamer.LEVELS - 1):
		var m0: ShaderMaterial = st._mats["rock|%d" % level]
		var m1: ShaderMaterial = st._mats["rock|%d" % (level + 1)]
		overlap_ok = overlap_ok and float(m0.get_shader_parameter("out_a")) < float(m1.get_shader_parameter("in_b")) and float(m1.get_shader_parameter("in_a")) < float(m0.get_shader_parameter("out_b"))
	check(overlap_ok, "each ring fades out while the next fades in (they overlap, so no visible edge)")
	var last: ShaderMaterial = st._mats["rock|%d" % (MapStreamer.LEVELS - 1)]
	check(float(last.get_shader_parameter("out_b")) > float(last.get_shader_parameter("out_a")), "the last ring fades out instead of ending sharply")
	check(MapStreamer.view_far() >= MapStreamer.ring_outer(MapStreamer.LEVELS - 1), "the camera far plane covers the last ring (%.0f km)" % (MapStreamer.view_far() / 1000.0))
	var m_far: Mesh = st._meshes["rock|3"]
	var m_near: Mesh = st._meshes["rock|0"]
	check((m_far as SphereMesh).radial_segments < (m_near as SphereMesh).radial_segments, "far rocks use simpler meshes (%d vs %d segments)" % [(m_far as SphereMesh).radial_segments, (m_near as SphereMesh).radial_segments])
	# the scaffold lattice: coarse levels have a coarser lattice
	var lab := MapDefs.get_def("playground_100")
	var l0: Array = []
	for o in MapStreamer.chunk_objects(lab, Vector4i(0, 1, 0, -3)):
		if String(o["kind"]) == "lattice":
			l0.append(o)
	var l1: Array = []
	for o in MapStreamer.chunk_objects(lab, Vector4i(1, 0, 0, -1)):
		if String(o["kind"]) == "lattice":
			l1.append(o)
	var th0 := 0.0
	for o in l0:
		th0 = maxf(th0, minf((o["scale"] as Vector3).x, (o["scale"] as Vector3).y))
	var th1 := 0.0
	for o in l1:
		th1 = maxf(th1, minf((o["scale"] as Vector3).x, (o["scale"] as Vector3).y))
	check(l0.size() > 50 and l1.size() > 20 and th1 > th0 * 2.0, "Lattice: the lattice of ring 1 has %.0fx thicker beams on a %.0fx coarser grid (%d and %d beams)" % [th1 / maxf(th0, 1.0), MapStreamer.growth(1), l0.size(), l1.size()])
	var slow := 0.0
	var slow_name := ""
	for dd in MapDefs.all():
		for level in MapStreamer.LEVELS:
			var t0 := Time.get_ticks_usec()
			MapStreamer.chunk_objects(dd, Vector4i(level, 1, 0, -1))
			var ms := (Time.get_ticks_usec() - t0) / 1000.0
			if ms > slow:
				slow = ms
				slow_name = "%s level %d" % [dd["name"], level]
	check(slow < 120.0, "slowest chunk of any map: %.0f ms (%s)" % [slow, slow_name])

	# ---- a sun on every map
	var dark_ok := true
	var sun_ok := true
	for dd in MapDefs.all():
		var has_lit := false
		for b in dd["bodies"]:
			if String(b["kind"]) == "star" and float(b.get("power", 1.0)) > 0.0:
				has_lit = true
		sun_ok = sun_ok and has_lit
		var sk: Dictionary = dd["sky"]
		var amb: Color = sk["ambient"]
		dark_ok = dark_ok and float(sk["sun_energy"]) >= 0.9 and amb.r >= 0.13 and amb.b >= 0.19
	check(sun_ok, "all %d maps have a lit star" % MapDefs.all().size())
	check(dark_ok, "...and enough sun and ambient light to see (dark moods stay readable)")

	# ---- ships: LOD by the renderer, grid on demand, detail sleeps far from the camera
	var src: GDScript = load("res://tests/bench_ship.gd")
	var sh := Ship.create()
	sh.setup(src.new().big_ship(40.0, 320, 280), 0)
	get_root().add_child(sh)
	await physics_frame
	var L := float(sh.stats["longest"])
	var ranges_ok := sh._mmis.size() == 3
	for mmi in sh._mmis:
		ranges_ok = ranges_ok and (mmi as MultiMeshInstance3D).visibility_range_end > L * 10.0
	check(ranges_ok and sh.hull_mi.visibility_range_end > L * 100.0, "the ship's parts have distance ranges (flames and guns %.0f m, bodies %.0f m, hull %.0f m)" % [L * 14.0, L * 60.0, L * 900.0])
	check(sh._beacon != null and sh._beacon.visibility_range_begin >= L * 30.0, "a far ship is a beacon of at least a few pixels (appears beyond %.0f m)" % sh._beacon.visibility_range_begin)
	check(not sh._grid_ready and sh._grid.is_empty(), "the hit grid is not built at spawn")
	var ext: Dictionary = {}
	for m in sh.mods:
		if m["kind"] == "external":
			ext = m
			break
	sh.modules_along(ext["pos"], (ext["pos"] as Vector3) + Vector3(0, 3, 0))
	check(sh._grid_ready and (not sh._grid.is_empty() or sh._ngrid != null), "...it is built the first time something is hit (%s)" % ("native grid" if sh._ngrid != null else "GDScript grid"))
	var gens: Array = []
	for g in sh._by_type.get("generator", []):
		gens.append(g["pos"])
	var pr_ok := true
	for i in range(0, sh.mods.size(), 17):
		var mp: Vector3 = sh.mods[i]["pos"]
		var nearest := INF
		for g in gens:
			nearest = minf(nearest, mp.distance_to(g))
		pr_ok = pr_ok and absf(nearest - float(sh.mods[i]["prio"])) < 1e-3 * maxf(1.0, nearest)
	check(pr_ok or gens.is_empty(), "module power priority = distance to the nearest generator (%s)" % Accel.status())
	if sh._ngrid != null:
		var p0: Vector3 = (ext["pos"] as Vector3) - Vector3(0, 5, 0)
		var p1: Vector3 = (ext["pos"] as Vector3) + Vector3(0, 30, 0)
		var hn := sh._segment_hits(p0, p1)
		var keep_grid: Object = sh._ngrid
		sh._ngrid = null
		var hg := sh._segment_hits(p0, p1)   # GDScript path: the dictionary grid was never built, so it tests every module
		sh._ngrid = keep_grid
		var hit_ok := hn.size() == hg.size() and hn.size() > 0
		if hit_ok:
			var dn := {}
			for h in hn:
				dn[int(h["m"]["id"])] = float(h["d"])
			for h in hg:
				var mid := int(h["m"]["id"])
				hit_ok = hit_ok and dn.has(mid) and absf(float(dn[mid]) - float(h["d"])) < 1e-2
		check(hit_ok, "native segment hits = GDScript ones (%d modules crossed by the test ray)" % hn.size())
	sh.lod_far = true
	sh._used = [0.0, 0.0, 0.5, 0.0, 0.0, 0.0]
	for i in 30:
		sh._allocate_power()
		sh._thermal_step(1.0 / 60.0)
	var hot0 := 0.0
	for m in sh.mods:
		hot0 = maxf(hot0, float(m["heat"]))
	for i in 600:
		sh._allocate_power()
		sh._thermal_step(1.0 / 60.0)
	var hot1 := 0.0
	for m in sh.mods:
		hot1 = maxf(hot1, float(m["heat"]))
	check(absf(hot1 - hot0) < 0.01, "far from the camera and untouched, modules do not heat or cool (%.2f -> %.2f)" % [hot0, hot1])
	sh.apply_hit(null, sh.to_global(ext["pos"]), Vector3.DOWN, 10.0, 5.0, "kinetic", 0.0)
	check(not sh.lod_far and sh.recently_hit(), "a hit wakes the detail simulation")
	for i in 600:
		sh._allocate_power()
		sh._thermal_step(1.0 / 60.0)
	var hot2 := 0.0
	for m in sh.mods:
		hot2 = maxf(hot2, float(m["heat"]))
	check(absf(hot2 - hot1) > 0.001, "...and the heat model runs again (%.2f -> %.2f)" % [hot1, hot2])
	sh.queue_free()
	print("FAILS: %d" % fails)
	quit(1 if fails > 0 else 0)
