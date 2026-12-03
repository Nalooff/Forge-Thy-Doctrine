class_name MapStreamer
extends Node3D
## Fills the space around the camera with the objects of the map, as rings of detail.
##
## The map is never stored. A chunk is generated from the map definition and its integer coordinates alone, so it is
## identical every time and for every player and costs nothing where nobody looks.
##
## There is no render distance: the world is built from LEVELS rings around the camera. Level 0 is a 5 km grid of
## real, detailed objects; every next level has chunks 3x bigger, 27x fewer objects that are 3x bigger (same
## volume, so the field looks the same from afar), and simpler meshes. Each level fades in and out with dithering
## (an opaque, sorting-free fade done in the shader), so rings cross-fade into one another and the last one fades
## into the fog: the far field is an optical illusion of the near one. Physics shapes exist only around the ship.
## Chunks hold small coordinates relative to the floating origin and are moved back when the origin shifts.

const CELL0 := 5000.0
const LEVELS := 4
const FACTOR := 3.0
const LOAD_R := 3.0               # a level's chunks are loaded within this many of its cells of the camera
const COLLIDE_R := 1.5            # level-0 chunks near the ship that get collision shapes
const MAX_PER_CELL := 500
const SUB := 8                    # a chunk samples its density mask on a SUB^3 grid
const FADE_SHADER := """
shader_type spatial;
uniform float out_a = 1.0e12;
uniform float out_b = 1.0e12;
uniform float in_a = -2.0;
uniform float in_b = -1.0;
uniform float rough = 0.95;
uniform vec3 emit = vec3(0.0);
varying float vdist;
void vertex() {
	vdist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}
void fragment() {
	float a = clamp((out_b - vdist) / max(out_b - out_a, 0.001), 0.0, 1.0) * clamp((vdist - in_a) / max(in_b - in_a, 0.001), 0.0, 1.0);
	float ign = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	if (a <= ign) {
		discard;
	}
	ALBEDO = COLOR.rgb;
	ROUGHNESS = rough;
	EMISSION = emit;
}
"""

var ws: WorldSpace
var def: Dictionary
var chunks := {}                  # Vector4i (level, x, y, z) -> {node, objs, body}
var generated := 0
var _todo: Array = []              # [priority, key] still to load, nearest first (see pump)
var _meshes := {}                 # "kind|level" -> Mesh
var _mats := {}                   # "kind|level" -> ShaderMaterial


static func cell(level: int) -> float:
	return CELL0 * pow(FACTOR, level)


## Objects of a level are this fraction of the real ones, each this much bigger (same volume of rock).
static func keep(level: int) -> float:
	return pow(FACTOR, -3.0 * level)


static func growth(level: int) -> float:
	return pow(FACTOR, level)


static func ring_outer(level: int) -> float:
	return LOAD_R * cell(level)


## Far plane the camera needs so the outermost ring is never clipped.
static func view_far(levels := LEVELS) -> float:
	return ring_outer(levels - 1) * 1.1


func setup(p_ws: WorldSpace, p_def: Dictionary) -> void:
	ws = p_ws
	def = p_def
	add_to_group("no_shift")
	ws.shifted.connect(_on_shifted)
	var shader := Shader.new()
	shader.code = FADE_SHADER
	for level in range(LEVELS):
		var sph := SphereMesh.new()
		sph.radius = 1.0
		sph.height = 2.0
		sph.radial_segments = [10, 6, 5, 4][level]
		sph.rings = [5, 3, 2, 2][level]
		var box := BoxMesh.new()
		box.size = Vector3.ONE
		var outer := ring_outer(level)
		var prev := ring_outer(level - 1) if level > 0 else 0.0
		for kind in ["rock", "ice", "shard", "monolith", "wreck", "lattice"]:
			_meshes["%s|%d" % [kind, level]] = sph if kind == "rock" or kind == "ice" else box
			var m := ShaderMaterial.new()
			m.shader = shader
			m.set_shader_parameter("out_a", outer * 0.65)
			m.set_shader_parameter("out_b", outer)
			m.set_shader_parameter("in_a", prev * 0.55 if level > 0 else -2.0)
			m.set_shader_parameter("in_b", prev * 0.9 if level > 0 else -1.0)
			m.set_shader_parameter("rough", 0.35 if kind == "ice" else 0.95)
			m.set_shader_parameter("emit", Vector3(0.12, 0.2, 0.3) if kind == "shard" else Vector3.ZERO)
			_mats["%s|%d" % [kind, level]] = m


func _on_shifted(delta: Vector3) -> void:
	for ch in chunks.values():
		(ch["node"] as Node3D).position -= delta


static func chunk_seed(d: Dictionary, key: Vector4i) -> int:
	return (int(d["seed"]) ^ (key.x * 2654435761) ^ (key.y * 73856093) ^ (key.z * 19349663) ^ (key.w * 83492791)) & 0x7fffffff


static func _lattice_hash(seed_v: int, i: int, j: int, k: int, axis: int) -> float:
	var h := (seed_v ^ (i * 374761393) ^ (j * 668265263) ^ (k * 2147483647) ^ (axis * 1274126177)) & 0x7fffffff
	h = (h ^ (h >> 13)) * 1274126177 & 0x7fffffff
	return float(h % 10000) / 10000.0


## Everything of one chunk, relative to the chunk's minimum corner: [{kind, pos, scale, basis, color}].
## key = (level, x, y, z) in cells of that level.
static func chunk_objects(d: Dictionary, key: Vector4i) -> Array:
	var level := key.x
	var cs := cell(level)
	var g := growth(level)
	var kp := keep(level)
	var origin := Vec3D.make(key.y * cs, key.z * cs, key.w * cs)
	var rng := RandomNumberGenerator.new()
	rng.seed = chunk_seed(d, key)
	var out: Array = []
	var keep_out := MapDefs.keep_out(d)
	for f in d["fields"]:
		var kind: String = f["kind"]
		var mask: Dictionary = f["mask"]
		if not MapDefs.mask_overlaps(mask, origin, cs):
			continue
		if kind == "lattice":
			var sp: float = float(f["spacing"]) * g
			var i0 := int(ceil(origin.x / sp))
			var j0 := int(ceil(origin.y / sp))
			var k0 := int(ceil(origin.z / sp))
			var i := i0
			while float(i) * sp < origin.x + cs:
				var j := j0
				while float(j) * sp < origin.y + cs:
					var k := k0
					while float(k) * sp < origin.z + cs:
						var node := Vec3D.make(float(i) * sp, float(j) * sp, float(k) * sp)
						if MapDefs.mask_value(mask, node) > 0.0:
							for axis in 3:
								if _lattice_hash(int(d["seed"]) + level * 977, i, j, k, axis) < 0.38 and out.size() < MAX_PER_CELL:
									var th := lerpf(float(f["rmin"]), float(f["rmax"]), _lattice_hash(int(d["seed"]) + 7 + level * 977, i, j, k, axis)) * g
									var sc := Vector3(th, th, th)
									sc[axis] = sp
									var cen := node.minus(origin)
									cen[axis] += sp * 0.5
									out.append({"kind": kind, "pos": cen, "scale": sc, "basis": Basis.IDENTITY, "color": f["color"]})
						k += 1
					j += 1
				i += 1
			continue
		# density mask sampled on a coarse grid: objects go where the mask is, with the right expected count
		var sub := cs / float(SUB)
		var sub_km := sub / 1000.0
		var per_unit := float(f["density"]) * sub_km * sub_km * sub_km * kp
		var cells: Array = []
		var total := 0.0
		if String(mask["type"]) == "uniform":
			total = float(SUB * SUB * SUB)
			for ix in SUB:
				for iy in SUB:
					for iz in SUB:
						cells.append([ix, iy, iz, 1.0])
		else:
			for ix in SUB:
				for iy in SUB:
					for iz in SUB:
						var m := MapDefs.mask_value(mask, origin.plus(Vector3((ix + 0.5) * sub, (iy + 0.5) * sub, (iz + 0.5) * sub)))
						if m > 0.0:
							cells.append([ix, iy, iz, m])
							total += m
		if total <= 0.0:
			continue
		var budget := float(MAX_PER_CELL - out.size())
		var scale_down := minf(1.0, budget / maxf(per_unit * total, 1e-9))
		for cl in cells:
			var e: float = per_unit * float(cl[3]) * scale_down
			var n := int(floor(e)) + (1 if rng.randf() < e - floor(e) else 0)
			for _i in range(n):
				var off := Vector3((float(cl[0]) + rng.randf()) * sub, (float(cl[1]) + rng.randf()) * sub, (float(cl[2]) + rng.randf()) * sub)
				var r := lerpf(float(f["rmin"]), float(f["rmax"]), pow(rng.randf(), 2.2)) * g
				var rot := Basis.from_euler(Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU))
				var sa := rng.randf_range(0.7, 1.4)
				var sb := rng.randf_range(0.6, 1.1)
				var sc2 := rng.randf_range(0.7, 1.4)
				var tint := rng.randf_range(0.8, 1.15)
				var pa := origin.plus(off)
				var blocked := false
				for ko in keep_out:
					if Vector3(pa.x - ko[0], pa.y - ko[1], pa.z - ko[2]).length() < float(ko[3]) + r:
						blocked = true
				if blocked:
					continue
				var scale := Vector3(r * sa, r * sb, r * sc2)
				var basis := rot
				match kind:
					"shard":
						scale = Vector3(r * 0.35, r * 1.6, r * 0.35)
					"monolith":
						scale = Vector3(r * 0.35 * sa, r * 5.0, r * 0.35 * sc2)
						basis = Basis(Vector3.UP, rng.randf() * TAU)
					"wreck":
						scale = Vector3(r * sa * 1.6, r * sb * 0.7, r * sc2 * 3.0)
				var c: Color = f["color"]
				out.append({"kind": kind, "pos": off, "scale": scale, "basis": basis, "color": Color(c.r * tint, c.g * tint, c.b * tint)})
	return out


## Load queued chunks, nearest first, for at most `time_ms`. Called every frame so the rings of detail fill in smoothly.
func pump(time_ms: float) -> void:
	if _todo.is_empty():
		return
	var t_start := Time.get_ticks_usec()
	while not _todo.is_empty():
		var key: Vector4i = _todo[0][1]
		_todo.pop_front()
		if not chunks.has(key):
			_load_chunk(key)
		if float(Time.get_ticks_usec() - t_start) / 1000.0 > time_ms:
			break


func pending() -> int:
	return _todo.size()


func chunk_count() -> int:
	return chunks.size()


func object_count() -> int:
	var n := 0
	for ch in chunks.values():
		n += (ch["objs"] as Array).size()
	return n


func level_counts() -> Array:
	var out := [0, 0, 0, 0]
	for k in chunks.keys():
		out[(k as Vector4i).x] += 1
	return out


func collider_count() -> int:
	var n := 0
	for ch in chunks.values():
		if ch["body"] != null:
			n += 1
	return n


func _load_chunk(key: Vector4i) -> void:
	var cs := cell(key.x)
	var objs := chunk_objects(def, key)
	generated += 1
	var node := Node3D.new()
	node.position = ws.to_local(Vec3D.make(key.y * cs, key.z * cs, key.w * cs))
	add_child(node)
	var by_kind := {}
	for o in objs:
		if not by_kind.has(o["kind"]):
			by_kind[o["kind"]] = []
		(by_kind[o["kind"]] as Array).append(o)
	for kind in by_kind.keys():
		var list: Array = by_kind[kind]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = _meshes["%s|%d" % [kind, key.x]]
		mm.instance_count = list.size()
		var buf := PackedFloat32Array()
		buf.resize(list.size() * 16)
		var bi := 0
		for o in list:
			var bs: Basis = (o["basis"] as Basis).scaled(o["scale"])
			var p: Vector3 = o["pos"]
			var col: Color = o["color"]
			buf[bi] = bs.x.x
			buf[bi + 1] = bs.y.x
			buf[bi + 2] = bs.z.x
			buf[bi + 3] = p.x
			buf[bi + 4] = bs.x.y
			buf[bi + 5] = bs.y.y
			buf[bi + 6] = bs.z.y
			buf[bi + 7] = p.y
			buf[bi + 8] = bs.x.z
			buf[bi + 9] = bs.y.z
			buf[bi + 10] = bs.z.z
			buf[bi + 11] = p.z
			buf[bi + 12] = col.r
			buf[bi + 13] = col.g
			buf[bi + 14] = col.b
			buf[bi + 15] = col.a
			bi += 16
		mm.buffer = buf
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = _mats["%s|%d" % [kind, key.x]]
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.custom_aabb = AABB(Vector3.ZERO, Vector3(cs, cs, cs)).grow(cs * 0.5)
		node.add_child(mmi)
	chunks[key] = {"node": node, "objs": objs, "body": null}


func _make_body(ch: Dictionary) -> void:
	var body := StaticBody3D.new()
	for o in ch["objs"]:
		var cs := CollisionShape3D.new()
		var sc: Vector3 = o["scale"]
		if o["kind"] == "rock" or o["kind"] == "ice":
			var ss := SphereShape3D.new()
			ss.radius = maxf(sc.x, maxf(sc.y, sc.z)) * 0.85
			cs.shape = ss
			cs.position = o["pos"]
		else:
			var bs := BoxShape3D.new()
			bs.size = sc
			cs.shape = bs
			cs.transform = Transform3D(o["basis"], o["pos"])
		body.add_child(cs)
	(ch["node"] as Node3D).add_child(body)
	ch["body"] = body


func _drop_chunk(key: Vector4i) -> void:
	(chunks[key]["node"] as Node3D).queue_free()
	chunks.erase(key)


## Which chunks of `level` can be seen from the camera: {key: distance / ring radius}. `slack` > 1 gives the hysteresis
## used for unloading.
func _wanted_level(level: int, cam_abs: Vec3D, slack: float) -> Dictionary:
	var cs := cell(level)
	var c := Vector3i(floori(cam_abs.x / cs), floori(cam_abs.y / cs), floori(cam_abs.z / cs))
	var out := {}
	var outer := ring_outer(level) * slack
	var inner := ring_outer(level - 1) * 0.55 if level > 0 else -1.0
	var r := int(ceil(LOAD_R * slack)) + 1
	for dx in range(-r, r + 1):
		for dy in range(-r, r + 1):
			for dz in range(-r, r + 1):
				var ctr := Vector3((c.x + dx + 0.5) * cs - cam_abs.x, (c.y + dy + 0.5) * cs - cam_abs.y, (c.z + dz + 0.5) * cs - cam_abs.z)
				var d := ctr.length()
				if d - 0.87 * cs > outer:
					continue
				if level > 0 and d + 0.87 * cs < inner:
					continue
				out[Vector4i(level, c.x + dx, c.y + dy, c.z + dz)] = d / ring_outer(level)
	return out


## Load what the camera can see, drop what it cannot, give physics shapes to the chunks around the ship.
## `max_level`: how many rings of detail (1 .. LEVELS); `budget` chunks are generated per call.
func update(cam_abs: Vec3D, phys_abs: Vec3D, max_level := LEVELS, budget := 2, time_ms := 1.0e9) -> void:
	var want := {}
	var keep_set := {}
	for level in range(clampi(max_level, 1, LEVELS)):
		want.merge(_wanted_level(level, cam_abs, 1.0))
		keep_set.merge(_wanted_level(level, cam_abs, 1.25))
	# level 0 around the ship (physics) even when the camera is far away
	var cs0 := cell(0)
	var pc := Vector3i(floori(phys_abs.x / cs0), floori(phys_abs.y / cs0), floori(phys_abs.z / cs0))
	var pr := int(ceil(COLLIDE_R)) + 1
	var near_ship := {}
	for dx in range(-pr, pr + 1):
		for dy in range(-pr, pr + 1):
			for dz in range(-pr, pr + 1):
				if Vector3(dx, dy, dz).length() <= COLLIDE_R + 0.8:
					var key := Vector4i(0, pc.x + dx, pc.y + dy, pc.z + dz)
					near_ship[key] = true
					want[key] = -1.0
					keep_set[key] = 0.0
	for k in chunks.keys():
		if not keep_set.has(k):
			_drop_chunk(k)
	var todo: Array = []
	for k in want.keys():
		if not chunks.has(k):
			todo.append([float(want[k]), k])
	todo.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var t_start := Time.get_ticks_usec()
	var done := 0
	for i in range(mini(budget, todo.size())):
		_load_chunk(todo[i][1])
		done += 1
		if float(Time.get_ticks_usec() - t_start) / 1000.0 > time_ms:
			break
	_todo = todo.slice(done)
	for k in chunks.keys():
		var ch: Dictionary = chunks[k]
		if near_ship.has(k) and ch["body"] == null and not (ch["objs"] as Array).is_empty():
			var key4: Vector4i = k
			if Vector3(key4.y - pc.x, key4.z - pc.y, key4.w - pc.z).length() <= COLLIDE_R:
				_make_body(ch)
		elif not near_ship.has(k) and ch["body"] != null:
			(ch["body"] as Node).queue_free()
			ch["body"] = null
