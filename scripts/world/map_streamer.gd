class_name MapStreamer
extends Node3D
## Fills the space around the camera with the objects of the map, as rings of detail.
##
## The map is never stored. A chunk is generated from the map definition and its integer coordinates alone, so it is
## identical every time and for every player and costs nothing where nobody looks.
##
## There is no render distance: the world is built from LEVELS rings around the camera. Level 0 is a 5 km grid of
## real, detailed objects; every next level has chunks 3x bigger, 27x fewer objects that are 3x bigger (same
## volume, so the field looks the same from afar), and simpler meshes. Each level shrinks its objects to nothing at the outer edge of
## its ring and grows them in at the inner edge, in the vertex shader (no transparency, no dithering, nothing half-there), so
## rings blend into one another and the last one ends where its objects are sub-pixel anyway. Physics shapes exist only around the ship.
## Chunks hold small coordinates relative to the floating origin and are moved back when the origin shifts.
##
## Speed (the Colossus recipe): a chunk is generated as PACKED ARRAYS that already are a MultiMesh buffer (no
## Dictionary per object), by the native library when it is loaded (`ForgeMapGen`, see native/README.md) or by the
## GDScript reference below (same algorithm, same random numbers), and generation runs on worker threads
## (WorkerThreadPool): the main thread only builds a MultiMesh from a finished buffer.

const CELL0 := 5000.0
const LEVELS := 4
const FACTOR := 3.0
const LOAD_R := 3.0               # a level's chunks are loaded within this many of its cells of the camera
const COLLIDE_R := 1.5            # level-0 chunks near the ship that get collision shapes
const MAX_PER_CELL := 500
const SUB := 8                    # a chunk samples its density mask on a SUB^3 grid
const KINDS := ["rock", "ice", "shard", "monolith", "wreck", "lattice"]
const MAX_INFLIGHT := 6           # chunks being generated on worker threads at once (finished ones wait for the main thread)
const MAX_BODIES_PER_UPDATE := 2  # collision bodies built per update call (each is a few hundred shapes)
const FADE_SHADER := """
shader_type spatial;
uniform float out_a = 1.0e12;
uniform float out_b = 1.0e12;
uniform float in_a = -2.0;
uniform float in_b = -1.0;
uniform float rough = 0.95;
uniform vec3 emit = vec3(0.0);
uniform bool tactical = false;                                  // tactical view: dim flat unlit gray
uniform vec3 tac_gray : source_color = vec3(0.17, 0.17, 0.19);
void vertex() {
	// Level of detail without hiding anything: an object shrinks to nothing at the edge of its ring and grows in at the edge
	// of the next one (the distance of the object, not of the vertex), so it is never transparent or dithered.
	float d = length(MODELVIEW_MATRIX[3].xyz);
	float s = clamp((out_b - d) / max(out_b - out_a, 0.001), 0.0, 1.0) * clamp((d - in_a) / max(in_b - in_a, 0.001), 0.0, 1.0);
	VERTEX *= s * s * (3.0 - 2.0 * s);
}
void fragment() {
	if (tactical) {
		ALBEDO = vec3(0.0);
		ROUGHNESS = 1.0;
		SPECULAR = 0.0;
		EMISSION = tac_gray;
	} else {
		ALBEDO = COLOR.rgb;
		ROUGHNESS = rough;
		EMISSION = emit;
	}
}
"""

var ws: WorldSpace
var def: Dictionary
var chunks := {}                  # Vector4i (level, x, y, z) -> {node, n, col, body}
var generated := 0
var _todo: Array = []              # [priority, key] still to load, nearest first (see pump)
var _meshes := {}                 # "kind|level" -> Mesh
var _mats := {}                   # "kind|level" -> ShaderMaterial
var _gen: Object = null           # native ForgeMapGen (null = GDScript path)
var _mutex := Mutex.new()
var _done := {}                   # key -> chunk data finished by a worker thread, waiting for the main thread
var _inflight := {}               # key -> WorkerThreadPool task id (running, or finished but not collected yet)
var _keep := {}                   # keys that are still wanted (set by update)


## Deterministic random numbers (xorshift32 + an integer hash on the output). Integer maths only, so the GDScript and
## the C++ generators (forge_native.cpp, struct Rng) produce exactly the same stream.
class ChunkRng extends RefCounted:
	var s := 1

	func _init(seed_v: int) -> void:
		s = (seed_v ^ 0x9E3779B9) & 0xFFFFFFFF
		if s == 0:
			s = 0x1234567
		for i in 4:
			u32()

	func u32() -> int:
		var x := s
		x ^= (x << 13) & 0xFFFFFFFF
		x ^= x >> 17
		x ^= (x << 5) & 0xFFFFFFFF
		s = x
		var h := x
		h = (((h >> 16) ^ h) * 0x45d9f3b) & 0xFFFFFFFF
		h = (((h >> 16) ^ h) * 0x45d9f3b) & 0xFFFFFFFF
		return (h >> 16) ^ h

	func f() -> float:
		return float(u32() >> 8) / 16777216.0

	func fr(a: float, b: float) -> float:
		return a + (b - a) * f()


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
	_gen = Accel.map_gen()
	if _gen != null:
		_gen.set_map(int(def["seed"]), def["fields"], MapDefs.keep_out(def))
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
		for kind in KINDS:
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


## The materials are shared by every chunk, loaded now or later.
func set_tactical(on: bool) -> void:
	for m in _mats.values():
		(m as ShaderMaterial).set_shader_parameter("tactical", on)


func _exit_tree() -> void:
	# worker threads must not outlive the streamer they call back into
	for key in _inflight.keys():
		WorkerThreadPool.wait_for_task_completion(int(_inflight[key]))
	_inflight.clear()


## "native C++" or "GDScript", plus the queue sizes (for the HUD / benchmarks).
func info() -> Dictionary:
	return {"backend": "native C++" if _gen != null else "GDScript", "chunks": chunks.size(), "queued": _todo.size(), "inflight": _inflight.size(), "generated": generated}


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
## key = (level, x, y, z) in cells of that level. This is the GDScript reference of ForgeMapGen.gen_chunk.
static func chunk_objects(d: Dictionary, key: Vector4i) -> Array:
	var level := key.x
	var cs := cell(level)
	var g := growth(level)
	var kp := keep(level)
	var origin := Vec3D.make(key.y * cs, key.z * cs, key.w * cs)
	var rng := ChunkRng.new(chunk_seed(d, key))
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
			var n := int(floor(e)) + (1 if rng.f() < e - floor(e) else 0)
			for _i in range(n):
				var off := Vector3((float(cl[0]) + rng.f()) * sub, (float(cl[1]) + rng.f()) * sub, (float(cl[2]) + rng.f()) * sub)
				var r := lerpf(float(f["rmin"]), float(f["rmax"]), pow(rng.f(), 2.2)) * g
				var rot := Basis.from_euler(Vector3(rng.f() * TAU, rng.f() * TAU, rng.f() * TAU))
				var sa := rng.fr(0.7, 1.4)
				var sb := rng.fr(0.6, 1.1)
				var sc2 := rng.fr(0.7, 1.4)
				var tint := rng.fr(0.8, 1.15)
				var pa := origin.plus(off)
				var blocked := false
				for ko in keep_out:
					if Vector3(pa.x - ko[0], pa.y - ko[1], pa.z - ko[2]).length() < float(ko[3]) + r:
						blocked = true
				if blocked:
					continue
				var blob_scale := Vector3(r * sa, r * sb, r * sc2)
				var blob_basis := rot
				match kind:
					"shard":
						blob_scale = Vector3(r * 0.35, r * 1.6, r * 0.35)
					"monolith":
						blob_scale = Vector3(r * 0.35 * sa, r * 5.0, r * 0.35 * sc2)
						blob_basis = Basis(Vector3.UP, rng.f() * TAU)
					"wreck":
						blob_scale = Vector3(r * sa * 1.6, r * sb * 0.7, r * sc2 * 3.0)
				var c: Color = f["color"]
				out.append({"kind": kind, "pos": off, "scale": blob_scale, "basis": blob_basis, "color": Color(c.r * tint, c.g * tint, c.b * tint)})
	return out


## One chunk as packed arrays, the same layout the native library returns: [rock, ice, shard, monolith, wreck, lattice,
## colliders]. The first six are MultiMesh buffers (16 floats per instance: 3 rows of 4 = basis * scale | position,
## then RGBA); the last holds, for level 0 only, 16 floats per object: kind index, position, scale, basis rows.
static func chunk_buffers(d: Dictionary, key: Vector4i) -> Array:
	var objs := chunk_objects(d, key)
	var counts := [0, 0, 0, 0, 0, 0]
	for o in objs:
		counts[KINDS.find(o["kind"])] += 1
	var bufs: Array = []
	for ki in KINDS.size():
		var b := PackedFloat32Array()
		b.resize(int(counts[ki]) * 16)
		bufs.append(b)
	var col := PackedFloat32Array()
	if key.x == 0:
		col.resize(objs.size() * 16)
	var at := [0, 0, 0, 0, 0, 0]
	var ci := 0
	for o in objs:
		var ki := KINDS.find(o["kind"])
		var bs: Basis = (o["basis"] as Basis).scaled(o["scale"])
		var p: Vector3 = o["pos"]
		var c: Color = o["color"]
		var b: PackedFloat32Array = bufs[ki]
		var bi: int = at[ki]
		b[bi] = bs.x.x
		b[bi + 1] = bs.y.x
		b[bi + 2] = bs.z.x
		b[bi + 3] = p.x
		b[bi + 4] = bs.x.y
		b[bi + 5] = bs.y.y
		b[bi + 6] = bs.z.y
		b[bi + 7] = p.y
		b[bi + 8] = bs.x.z
		b[bi + 9] = bs.y.z
		b[bi + 10] = bs.z.z
		b[bi + 11] = p.z
		b[bi + 12] = c.r
		b[bi + 13] = c.g
		b[bi + 14] = c.b
		b[bi + 15] = c.a
		at[ki] = bi + 16
		if key.x == 0:
			var sc: Vector3 = o["scale"]
			var ob: Basis = o["basis"]
			col[ci] = float(ki)
			col[ci + 1] = p.x
			col[ci + 2] = p.y
			col[ci + 3] = p.z
			col[ci + 4] = sc.x
			col[ci + 5] = sc.y
			col[ci + 6] = sc.z
			col[ci + 7] = ob.x.x
			col[ci + 8] = ob.y.x
			col[ci + 9] = ob.z.x
			col[ci + 10] = ob.x.y
			col[ci + 11] = ob.y.y
			col[ci + 12] = ob.z.y
			col[ci + 13] = ob.x.z
			col[ci + 14] = ob.y.z
			col[ci + 15] = ob.z.z
			ci += 16
	bufs.append(col)
	return bufs


## Chunk data for one key, from the native library or the GDScript reference. Safe to run on a worker thread.
func _make_chunk_data(key: Vector4i) -> Array:
	if _gen != null:
		return _gen.gen_chunk(key.x, key.y, key.z, key.w)
	return chunk_buffers(def, key)


func _job(key: Vector4i) -> void:
	var res := _make_chunk_data(key)
	_mutex.lock()
	_done[key] = res
	_mutex.unlock()


## Start generating queued chunks on worker threads, then build the visuals of the ones that are finished, for at most
## `time_ms` of main-thread time. Called every frame so the rings of detail fill in smoothly and nothing hitches.
func pump(time_ms: float) -> void:
	while _inflight.size() < MAX_INFLIGHT and not _todo.is_empty():
		var key: Vector4i = _todo[0][1]
		_todo.pop_front()
		if chunks.has(key) or _inflight.has(key) or not _keep.has(key):
			continue
		_inflight[key] = WorkerThreadPool.add_task(_job.bind(key), false, "map chunk")
	if _inflight.is_empty():
		return
	var t_start := Time.get_ticks_usec()
	_mutex.lock()
	var ready_keys: Array = _done.keys()
	_mutex.unlock()
	for key in ready_keys:
		_mutex.lock()
		var res: Array = _done[key]
		_done.erase(key)
		_mutex.unlock()
		WorkerThreadPool.wait_for_task_completion(int(_inflight[key]))   # already finished: just releases the task
		_inflight.erase(key)
		if not chunks.has(key) and _keep.has(key):
			_load_chunk_data(key, res)
		if float(Time.get_ticks_usec() - t_start) / 1000.0 > time_ms:
			break


func pending() -> int:
	return _todo.size() + _inflight.size()


func chunk_count() -> int:
	return chunks.size()


func object_count() -> int:
	var n := 0
	for ch in chunks.values():
		n += int(ch["n"])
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
	_load_chunk_data(key, _make_chunk_data(key))


func _load_chunk_data(key: Vector4i, res: Array) -> void:
	var cs := cell(key.x)
	generated += 1
	var node := Node3D.new()
	node.position = ws.to_local(Vec3D.make(key.y * cs, key.z * cs, key.w * cs))
	add_child(node)
	var total := 0
	for ki in KINDS.size():
		var buf: PackedFloat32Array = res[ki]
		var cnt := buf.size() / 16
		if cnt == 0:
			continue
		total += cnt
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = _meshes["%s|%d" % [KINDS[ki], key.x]]
		mm.instance_count = cnt
		mm.buffer = buf
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = _mats["%s|%d" % [KINDS[ki], key.x]]
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.custom_aabb = AABB(Vector3.ZERO, Vector3(cs, cs, cs)).grow(cs * 0.5)
		node.add_child(mmi)
	chunks[key] = {"node": node, "n": total, "col": res[KINDS.size()], "body": null}


func _make_body(ch: Dictionary) -> void:
	var body := StaticBody3D.new()
	var col: PackedFloat32Array = ch["col"]
	for i in range(0, col.size(), 16):
		var cs := CollisionShape3D.new()
		var sc := Vector3(col[i + 4], col[i + 5], col[i + 6])
		var pos := Vector3(col[i + 1], col[i + 2], col[i + 3])
		if int(col[i]) <= 1:   # rock, ice
			var ss := SphereShape3D.new()
			ss.radius = maxf(sc.x, maxf(sc.y, sc.z)) * 0.85
			cs.shape = ss
			cs.position = pos
		else:
			var bs := BoxShape3D.new()
			bs.size = sc
			cs.shape = bs
			cs.transform = Transform3D(Basis(Vector3(col[i + 7], col[i + 10], col[i + 13]), Vector3(col[i + 8], col[i + 11], col[i + 14]), Vector3(col[i + 9], col[i + 12], col[i + 15])), pos)
		body.add_child(cs)
	(ch["node"] as Node3D).add_child(body)
	ch["body"] = body


func _drop_chunk(key: Vector4i) -> void:
	(chunks[key]["node"] as Node3D).queue_free()
	chunks.erase(key)


## Which chunks of `level` can be seen from the camera: {key: distance / ring radius}. `slack` > 1 gives the hysteresis
## used for unloading.
func _wanted_level(level: int, cam_abs: Vec3D, slack: float) -> Dictionary:
	var out := {}
	if _gen != null:
		var arr: PackedFloat64Array = _gen.wanted_level(level, cam_abs.x, cam_abs.y, cam_abs.z, slack)
		for i in range(0, arr.size(), 4):
			out[Vector4i(level, int(arr[i]), int(arr[i + 1]), int(arr[i + 2]))] = arr[i + 3]
		return out
	var cs := cell(level)
	var c := Vector3i(floori(cam_abs.x / cs), floori(cam_abs.y / cs), floori(cam_abs.z / cs))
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
## `max_level`: how many rings of detail (1 .. LEVELS); `budget` chunks are generated at once (on this thread) per
## call, the rest is queued for `pump` (worker threads).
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
	_keep = keep_set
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
	# collision bodies: nearest first, a couple per call (building one is a few hundred shapes)
	var wanted_bodies: Array = []
	for k in chunks.keys():
		var ch: Dictionary = chunks[k]
		if near_ship.has(k):
			if ch["body"] == null and int(ch["n"]) > 0:
				var key4: Vector4i = k
				var dist := Vector3(key4.y - pc.x, key4.z - pc.y, key4.w - pc.z).length()
				if dist <= COLLIDE_R:
					wanted_bodies.append([dist, k])
		elif ch["body"] != null:
			(ch["body"] as Node).queue_free()
			ch["body"] = null
	wanted_bodies.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	for i in range(mini(MAX_BODIES_PER_UPDATE, wanted_bodies.size())):
		_make_body(chunks[wanted_bodies[i][1]])
