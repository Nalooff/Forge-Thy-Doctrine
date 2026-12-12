class_name MapDefs
extends RefCounted
## The maps: one PLAYGROUND per size (100 km, 1,000 km, 10,000 km, 1,000,000 km). The real maps of the design doc
## (section 4.2.2) are not built yet; a playground has every kind of field next to the spawn so the ship, the
## streaming, the levels of detail and the floating origin can be tried at each scale.
##
## A map is described, not stored: density fields (what fills the space and where) and far bodies (stars, planets, ...).
## MapStreamer turns the fields into objects around the player, chunk by chunk, from absolute coordinates only, so the
## content is the same for everybody and costs nothing where nobody is.
##
## field kinds: rock, ice, shard, monolith, wreck, lattice.  density = objects per km3 at the densest point.
## masks (where a field is): uniform, slab (|y| < half), sphere, shell (+ hemi = -1 lower half), torus, ribbon.

const KM := 1000.0
const SIZE_100 := 100.0 * KM
const SIZE_1000 := 1000.0 * KM
const SIZE_10000 := 10000.0 * KM
const SIZE_1M := 1000000.0 * KM
const DEFAULT_ID := "playground_100"

static var _all: Array = []


static func F(kind: String, density: float, rmin: float, rmax: float, col: Color, mask := {"type": "uniform"}, extra := {}) -> Dictionary:
	var d := {"kind": kind, "density": density, "rmin": rmin, "rmax": rmax, "color": col, "mask": mask}
	d.merge(extra)
	return d


static func B(kind: String, pos: Array, radius: float, col: Color, extra := {}) -> Dictionary:
	var d := {"kind": kind, "pos": pos, "radius": radius, "color": col}
	d.merge(extra)
	return d


static func _m(id: String, nm: String, size: float, desc: String, fields: Array, bodies: Array, sky := {}, spawn := [0.0, 0.0, 0.0]) -> Dictionary:
	var s := {"tint": Color(0.004, 0.005, 0.011), "fog": 0.0, "fog_color": Color(0.1, 0.1, 0.14), "sun_color": Color(1.0, 0.96, 0.9), "sun_energy": 1.6, "ambient": Color(0.25, 0.28, 0.38)}
	s.merge(sky, true)
	# every map has a sun and is bright enough to fly in (a map can be moody, never unreadable)
	var seed_v: int = hash(id) & 0x7fffffff
	var has_sun := false
	for b in bodies:
		if String(b["kind"]) == "star" and float(b.get("power", 1.0)) > 0.0:
			has_sun = true
	if not has_sun:
		var az := deg_to_rad(float(seed_v % 360))
		var el := deg_to_rad(20.0 + float((seed_v / 360) % 30))
		var dist := clampf(size * 0.8, 6.0e7, 6.0e8)
		var dir := Vector3(cos(az) * cos(el), sin(el), sin(az) * cos(el))
		bodies = bodies.duplicate()
		bodies.append(B("star", [dir.x * dist, dir.y * dist, dir.z * dist], dist * 0.012, s["sun_color"], {"power": 1.5}))
	s["sun_energy"] = maxf(float(s["sun_energy"]), 0.9)
	var amb: Color = s["ambient"]
	s["ambient"] = Color(maxf(amb.r, 0.14), maxf(amb.g, 0.15), maxf(amb.b, 0.2))
	return {"id": id, "name": nm, "size": size, "desc": desc, "fields": fields, "bodies": bodies, "sky": s, "spawn": spawn, "seed": hash(id) & 0x7fffffff}


static func all() -> Array:
	if _all.is_empty():
		_all = _build()
	return _all


static func get_def(id: String) -> Dictionary:
	for d in all():
		if String(d["id"]) == id:
			return d
	return all()[0]


static func half_extent(d: Dictionary) -> float:
	return float(d["size"]) * 0.5


## Distance between the two teams' spawn points (and from the centre to each): grows with the map, up to 30 km.
static func spawn_dist(d: Dictionary) -> float:
	return clampf(float(d["size"]) * 0.05, 1300.0, 30000.0)


## Places that must stay free of rocks: [[x, y, z, radius], ...] (the spawn points of both teams).
static func keep_out(d: Dictionary) -> Array:
	var sp: Array = d["spawn"]
	var sd := spawn_dist(d)
	var r := 500.0
	return [[sp[0], sp[1], sp[2], r], [sp[0], sp[1], sp[2] + sd, r], [sp[0], sp[1], sp[2] - sd, r]]


static func size_label(d: Dictionary) -> String:
	var km := int(float(d["size"]) / KM)
	var txt := str(km)
	var out := ""
	for i in range(txt.length()):
		if i > 0 and (txt.length() - i) % 3 == 0:
			out += ","
		out += txt[i]
	return out + " km"


## Can a field have anything inside the cube [origin, origin + size]? Conservative (never says no wrongly), cheap:
## most chunks are empty and are rejected here without sampling the mask.
static func mask_overlaps(mask: Dictionary, origin: Vec3D, size: float) -> bool:
	var h := size * 0.5
	var diag := size * 0.866
	var cx := origin.x + h
	var cy := origin.y + h
	var cz := origin.z + h
	match String(mask["type"]):
		"slab":
			return absf(cy - float(mask.get("y", 0.0))) - h <= float(mask["half"])
		"sphere":
			var c: Array = mask["c"]
			return Vector3(cx - c[0], cy - c[1], cz - c[2]).length() - diag <= float(mask["r"])
		"shell":
			var c2: Array = mask["c"]
			var d := Vector3(cx - c2[0], cy - c2[1], cz - c2[2])
			var hemi := float(mask.get("hemi", 0.0))
			if hemi != 0.0 and d.y * hemi < -diag:
				return false
			return absf(d.length() - float(mask["r"])) - diag <= float(mask["t"])
		"torus":
			var c3: Array = mask["c"]
			var n: Array = mask.get("n", [0.0, 1.0, 0.0])
			var nv := Vector3(n[0], n[1], n[2]).normalized()
			var d3 := Vector3(cx - c3[0], cy - c3[1], cz - c3[2])
			var hh := d3.dot(nv)
			var q := Vector2((d3 - nv * hh).length() - float(mask["R"]), hh).length()
			return q - diag <= float(mask["r"])
		"ribbon":
			return absf(cx) - h <= float(mask["amp"]) + float(mask["width"]) and absf(cy - float(mask.get("y", 0.0))) - h <= float(mask["width"])
	return true


## Density of a field (0..1) at an absolute position.
static func mask_value(mask: Dictionary, p: Vec3D) -> float:
	match String(mask["type"]):
		"uniform":
			return 1.0
		"slab":
			return 1.0 if absf(p.y - float(mask.get("y", 0.0))) < float(mask["half"]) else 0.0
		"sphere":
			var c: Array = mask["c"]
			return 1.0 if Vector3(p.x - c[0], p.y - c[1], p.z - c[2]).length() < float(mask["r"]) else 0.0
		"shell":
			var c2: Array = mask["c"]
			var d := Vector3(p.x - c2[0], p.y - c2[1], p.z - c2[2])
			if float(mask.get("hemi", 0.0)) != 0.0 and d.y * float(mask["hemi"]) < 0.0:
				return 0.0
			return clampf(1.0 - absf(d.length() - float(mask["r"])) / float(mask["t"]), 0.0, 1.0)
		"torus":
			var c3: Array = mask["c"]
			var n: Array = mask.get("n", [0.0, 1.0, 0.0])
			var nv := Vector3(n[0], n[1], n[2]).normalized()
			var d3 := Vector3(p.x - c3[0], p.y - c3[1], p.z - c3[2])
			var h := d3.dot(nv)
			var rad := (d3 - nv * h).length()
			var q := Vector2(rad - float(mask["R"]), h).length()
			return clampf(1.0 - q / float(mask["r"]), 0.0, 1.0)
		"ribbon":
			var wx := float(mask["amp"]) * sin(p.z / float(mask["wave"]))
			return clampf(1.0 - Vector2(p.x - wx, p.y).length() / float(mask["width"]), 0.0, 1.0)
	return 0.0


## The fields of a playground, all around the spawn point `sp`: a ring of six spheres on the horizontal plane
## (rocks / ice + shards / crystal shards / monoliths / wrecks + dark rocks / scaffold lattice), a rock belt above
## and a hollow shell of rocks below. That is one TIER: 14 km from the spawn, zones of 6 km (the layout of the 100 km map).
## Bigger maps repeat it at 3x, 9x, 27x the size (dist and zone radius), with the same density and the same objects, so
## each ring of detail of MapStreamer (which is 3x coarser than the one before) has a field to show and a big map
## looks as full as the small one: thousands of rocks in sight, fading into the distance.
static func _playground_fields(sp: Array, tiers: int) -> Array:
	var rockc := Color(0.32, 0.29, 0.27)
	var dark := Color(0.12, 0.11, 0.12)
	var iceb := Color(0.75, 0.9, 1.0)
	var crystal := Color(0.45, 0.75, 1.0)
	var metal := Color(0.62, 0.64, 0.68)
	var sx: float = sp[0]
	var sy: float = sp[1]
	var sz: float = sp[2]
	var out: Array = []
	for t in tiers:
		var grow := pow(3.0, t)
		var dist := 14000.0 * grow
		var zr := 6000.0 if t == 0 else 4000.0 * grow   # tier 0 is the 100 km layout; the others keep clear of the spawn points
		var turn := 0.25 * float(t)
		var zones: Array = []
		for k in 6:
			var a := turn + float(k) * TAU / 6.0
			zones.append({"type": "sphere", "c": [sx + cos(a) * dist, sy, sz + sin(a) * dist], "r": zr})
		out.append_array([
			F("rock", 3.0, 12.0, 80.0, rockc, zones[0]),
			F("ice", 2.0, 20.0, 120.0, iceb, zones[1]),
			F("shard", 0.8, 10.0, 60.0, Color(0.8, 0.95, 1.0), zones[1]),
			F("shard", 2.5, 10.0, 70.0, crystal, zones[2]),
			F("monolith", 1.2, 20.0, 90.0, Color(0.2, 0.2, 0.22), zones[3]),
			F("wreck", 1.0, 20.0, 140.0, metal, zones[4]),
			F("rock", 0.3, 10.0, 50.0, dark, zones[4]),
			F("lattice", 1.0, 15.0, 30.0, Color(0.4, 0.42, 0.46), zones[5], {"spacing": 600.0}),
			# a dense rock belt above the spawn
			F("rock", 4.0, 12.0, 70.0, Color(0.45, 0.4, 0.36), {"type": "torus", "c": [sx, sy + dist * 0.9, sz], "R": dist * 0.55, "r": zr * 0.3, "n": [0.0, 1.0, 0.0]}),
			# a hollow shell of rocks below it
			F("rock", 3.0, 15.0, 90.0, Color(0.3, 0.75, 0.5), {"type": "shell", "c": [sx, sy - dist * 0.95, sz], "r": zr * 0.9, "t": zr * 0.18}),
		])
	return out


static func _playground(id: String, nm: String, size: float, desc: String, sp: Array, tiers: int, bodies: Array, sky := {}) -> Dictionary:
	return _m(id, nm, size, desc, _playground_fields(sp, tiers), bodies, sky, sp)


static func _build() -> Array:
	var out: Array = []
	var what := "Eight fields around the spawn: rocks, ice and shards, crystal shards, a monolith forest, a wreck yard, a scaffold lattice, a rock belt above and a hollow shell below."
	out.append(_playground("playground_100", "Playground - 100 km", SIZE_100, "Smallest scale, spawn in the middle. " + what,
		[0.0, 0.0, 0.0], 1,
		[B("star", [4.0e7, 2.0e7, -8.0e7], 2.0e6, Color(1.0, 0.95, 0.85), {"power": 2.0}), B("planet", [-3.0e7, -1.5e7, -9.0e7], 1.2e7, Color(0.35, 0.3, 0.28))]))
	out.append(_playground("playground_1000", "Playground - 1,000 km", SIZE_1000, "A thousand kilometres of room, spawn in the middle; the same fields again, 3x bigger, further out. " + what,
		[0.0, 0.0, 0.0], 2,
		[B("star", [1.5e8, 5.0e7, -3.0e8], 1.2e7, Color(1.0, 0.92, 0.8), {"power": 2.0}), B("planet", [-2.5e8, -6.0e7, -3.5e8], 4.0e7, Color(0.3, 0.32, 0.4))]))
	out.append(_playground("playground_10000", "Playground - 10,000 km", SIZE_10000, "The spawn is 2,500 km from the centre of the map, so every position is a big number; the fields repeat at 3x, 9x. " + what,
		[2.0e6, 0.0, -1.5e6], 3,
		[B("star", [1.5e9, 2.0e8, -3.0e9], 5.0e7, Color(1.0, 0.85, 0.65), {"power": 2.0}), B("planet", [-2.0e9, 0.0, -2.5e9], 2.0e8, Color(0.4, 0.3, 0.28)), B("nebula", [0.0, 0.0, -4.0e9], 3.0e9, Color(0.5, 0.3, 0.8))],
		{"fog": 0.000003, "fog_color": Color(0.2, 0.12, 0.3)}))
	out.append(_playground("playground_1m", "Playground - 1,000,000 km", SIZE_1M, "Largest scale: the spawn is about 360,000 km from the centre, next to a whole solar system; the fields repeat at 3x, 9x, 27x. " + what,
		[3.0e8, 5.0e7, -2.0e8], 4,
		[B("star", [0.0, 0.0, 0.0], 6.0e7, Color(1.0, 0.92, 0.65), {"power": 3.0}), B("planet", [1.0e8, 0.0, 0.0], 1.5e6, Color(0.6, 0.55, 0.5)), B("planet", [1.6e8, 0.0, 1.2e8], 3.5e6, Color(0.9, 0.7, 0.4)), B("planet", [-2.2e8, 0.0, 1.0e8], 4.0e6, Color(0.3, 0.5, 0.85)), B("gas", [4.0e8, 0.0, 3.0e8], 3.5e7, Color(0.85, 0.7, 0.55), {"ring": true}), B("gas", [-4.8e8, 0.0, -2.0e8], 3.0e7, Color(0.8, 0.8, 0.6), {"ring": true})],
		{"sun_energy": 2.4}))
	return out
