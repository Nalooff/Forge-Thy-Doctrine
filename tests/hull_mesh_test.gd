extends SceneTree
## The hull skin must be one closed surface whose faces all look outward (so a solid hull is solid, with both end caps).
##   godot --headless --path . --script res://tests/hull_mesh_test.gd
var fails := 0


func check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1


func _key(v: Vector3) -> Vector3i:
	return Vector3i(roundi(v.x * 1000.0), roundi(v.y * 1000.0), roundi(v.z * 1000.0))


## Every directed edge must be matched by exactly one edge running the other way (closed, consistently wound surface).
func _edge_problems(tris: Array) -> int:
	var count := {}
	for t in tris:
		for k in 3:
			var e := [_key(t[k]), _key(t[(k + 1) % 3])]
			count[e] = int(count.get(e, 0)) + 1
	var bad := 0
	for e in count:
		if int(count[e]) != 1 or int(count.get([e[1], e[0]], 0)) != 1:
			bad += 1
	return bad


## Triangles whose geometric (outward) normal points toward the hull centre; the hulls here are convex enough that none may.
func _inward(tris: Array, centre: Vector3) -> int:
	var bad := 0
	for t in tris:
		var n: Vector3 = -((t[1] as Vector3) - (t[0] as Vector3)).cross((t[2] as Vector3) - (t[0] as Vector3))
		var mid: Vector3 = ((t[0] as Vector3) + (t[1] as Vector3) + (t[2] as Vector3)) / 3.0
		if n.dot(mid - centre) <= 0.0:
			bad += 1
	return bad


func _check_rings(label: String, rings: Array) -> void:
	var tris := ShipData.hull_triangles(rings)
	var c := ShipData.hull_bounds(rings).get_center()
	var edges := _edge_problems(tris)
	var inward := _inward(tris, c)
	check(edges == 0, "%s: closed surface, every edge shared once each way (%d bad edges)" % [label, edges])
	check(inward == 0, "%s: all %d faces look outward (%d look inward)" % [label, tris.size(), inward])
	var nose := 0
	var tail := 0
	var z0: float = rings[0]["z"]
	var z1: float = rings[rings.size() - 1]["z"]
	for t in tris:
		var n: Vector3 = -((t[1] as Vector3) - (t[0] as Vector3)).cross((t[2] as Vector3) - (t[0] as Vector3))
		if absf((t[0] as Vector3).z - z0) < 1e-4 and absf((t[1] as Vector3).z - z0) < 1e-4 and absf((t[2] as Vector3).z - z0) < 1e-4 and n.z < 0.0:
			nose += 1
		if absf((t[0] as Vector3).z - z1) < 1e-4 and absf((t[1] as Vector3).z - z1) < 1e-4 and absf((t[2] as Vector3).z - z1) < 1e-4 and n.z > 0.0:
			tail += 1
	check(nose == ShipData.RING_PTS, "%s: the front cap (z %.1f) closes the nose, faces -Z (%d of %d)" % [label, z0, nose, ShipData.RING_PTS])
	check(tail == ShipData.RING_PTS, "%s: the rear cap (z %.1f) closes the tail, faces +Z (%d of %d)" % [label, z1, tail, ShipData.RING_PTS])


func _initialize() -> void:
	for bp in Premades.all():
		_check_rings("premade " + String(bp["name"]), bp["rings"])
	# a hand-made ship: ring orientation reversed, hull far off the origin, a blunt nose, rings of different size
	var rings: Array = []
	for spec in [[-12.0, 2.0, 1.0], [-6.0, 4.0, 3.0], [4.0, 5.0, 3.5], [11.0, 3.0, 2.0]]:
		rings.append(ShipData.make_ring(float(spec[0]) + 30.0, float(spec[1]), float(spec[2])))
	for r in rings:
		for p in ShipData.RING_PTS:
			(r["pts"][p] as Array)[0] = float(r["pts"][p][0]) + 7.0
			(r["pts"][p] as Array)[1] = float(r["pts"][p][1]) - 4.0
	_check_rings("custom off-centre hull", rings)
	var flipped: Array = []
	for r in rings:
		var pts: Array = []
		for p in ShipData.RING_PTS:
			pts.append((r["pts"] as Array)[(ShipData.RING_PTS - p) % ShipData.RING_PTS])
		flipped.append({"z": r["z"], "pts": pts})
	_check_rings("custom hull, rings wound the other way", flipped)
	# build_hull_mesh must hold the same triangles
	var mesh := ShipData.build_hull_mesh(Premades.dart()["rings"])
	check(mesh.get_surface_count() == 1 and (mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() == ShipData.hull_triangles(Premades.dart()["rings"]).size() * 3, "build_hull_mesh uses every triangle")
	print("hull_mesh_test: %d failure(s)" % fails)
	quit(1 if fails > 0 else 0)
