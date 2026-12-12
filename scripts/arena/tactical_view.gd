extends Node3D
## Tactical view (M): a black scene, flat colour-coded silhouettes and the radar picture. Owned by the arena
## (preloaded, no class_name). While off it does not process and every change made to the scene is undone.
## All positions are scene positions (floating origin): the ones remembered between frames follow WorldSpace.shifted.

const FRIEND := Color(0.25, 0.95, 0.4)
const ENEMY := Color(1.0, 0.24, 0.17)
const MISC := Color(0.56, 0.56, 0.6)
const UNKNOWN := Color(1.0, 0.7, 0.1)
const SHORT_FRACTION := 0.5      # missiles, cold targets and identification reach this share of the radar range
const HOT_HEAT := 60.0           # % of critical: a module this hot is marked
const MAX_HOT_MARKS := 12
const VEL_SECONDS := 6.0         # a velocity vector reaches where the ship will be in this time
const GHOST_SECONDS := 30.0
const TRAIL_STEP := 0.1
const TRAIL_POINTS := 18
const MISSILE_ACCEL := 140.0     # matches Projectile

var arena
var active := false
var filters := {"friendly": true, "enemy": true, "neutral": true, "missiles": true, "rocks": true, "grid": true}
var contacts: Array = []         # [{ship, col, ident, dist, hot}] detected this frame and not filtered out
var missiles: Array = []         # [{node, col, incoming, tti}]
var ghosts: Array = []           # [{pos, col, age, name}]
var range_long := 0.0
var range_short := 0.0

var _memory := {}                # ship instance id -> {ship, t, pos, col, ident, name, seen}
var _saved := {}                 # geometry instance id -> what it looked like before
var _geo := {}                   # ship instance id -> its GeometryInstance3D nodes
var _trails := {}                # missile instance id -> PackedVector3Array
var _trail_t := 0.0
var _hot := {}                   # ship instance id -> {t, marks}
var _mats := {}
var _env_saved := {}
var _im: ImmediateMesh
var _pts := PackedVector3Array()
var _cols := PackedColorArray()


func _ready() -> void:
	add_to_group("no_shift")
	set_process(false)
	_im = ImmediateMesh.new()
	var mi := MeshInstance3D.new()
	mi.mesh = _im
	mi.top_level = true
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 16384.0
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.no_depth_test = true
	m.disable_fog = true
	mi.material_override = m
	add_child(mi)


func on_world_shifted(delta: Vector3) -> void:
	for e in _memory.values():
		e["pos"] = (e["pos"] as Vector3) - delta
	for id in _trails:
		var t: PackedVector3Array = _trails[id]
		for i in t.size():
			t[i] -= delta
		_trails[id] = t


# ------------------------------------------------------------------ on / off
func set_active(on: bool) -> void:
	if on == active:
		return
	active = on
	set_process(on)
	_scene_dark(on)
	if arena.hud != null and arena.hud.tac_panel != null:
		arena.hud.tac_panel.visible = on
	if on:
		_process(0.0)
		return
	_restore_geometry()
	_im.clear_surfaces()
	contacts.clear()
	missiles.clear()
	ghosts.clear()
	_trails.clear()
	_geo.clear()
	_hot.clear()


func _scene_dark(on: bool) -> void:
	var env: Environment = arena.env
	if on:
		_env_saved = {"mode": env.background_mode, "color": env.background_color, "fog": env.fog_enabled, "glow": env.glow_enabled, "tone": env.tonemap_mode}
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color.BLACK
		env.fog_enabled = false
		env.glow_enabled = false
		env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	elif not _env_saved.is_empty():
		env.background_mode = _env_saved["mode"]
		env.background_color = _env_saved["color"]
		env.fog_enabled = _env_saved["fog"]
		env.glow_enabled = _env_saved["glow"]
		env.tonemap_mode = _env_saved["tone"]
	arena.sun.visible = not on
	if arena.backdrop != null:
		arena.backdrop.visible = not on
	if arena.streamer != null:
		arena.streamer.set_tactical(on)
		arena.streamer.visible = not on or bool(filters["rocks"])


func set_filter(key: String, on: bool) -> void:
	filters[key] = on
	if active and key == "rocks" and arena.streamer != null:
		arena.streamer.visible = on


# ------------------------------------------------------------------ rules
## x = normal radar range, y = range for missiles, cold targets and identification.
static func ranges(radar_range: float, zoom: float) -> Vector2:
	var r := minf(zoom, radar_range)
	if radar_range <= 400.0:          # no working radar room: only the degraded range applies
		return Vector2(r, r)
	return Vector2(r, r * SHORT_FRACTION)


## Seconds until a missile reaches its target, -1 when it is not closing.
static func time_to_impact(rel: Vector3, closing_vel: Vector3, speed: float, cruise: float) -> float:
	var d := rel.length()
	if d < 0.01:
		return 0.0
	var closing := closing_vel.dot(rel / d)
	if closing <= 1.0:
		return -1.0
	var ta := maxf(cruise - speed, 0.0) / MISSILE_ACCEL
	var da := closing * ta + 0.5 * MISSILE_ACCEL * ta * ta
	if da >= d:
		return (sqrt(closing * closing + 2.0 * MISSILE_ACCEL * d) - closing) / MISSILE_ACCEL
	return ta + (d - da) / (closing + MISSILE_ACCEL * ta)


func shows(ship) -> bool:
	for c in contacts:
		if c["ship"] == ship:
			return true
	return false


func _passes(col: Color) -> bool:
	if col == FRIEND:
		return filters["friendly"]
	if col == ENEMY:
		return filters["enemy"]
	return filters["neutral"]


# ------------------------------------------------------------------ per frame
func _process(delta: float) -> void:
	var me: Ship = arena.player
	if me == null or not is_instance_valid(me) or arena.hud == null:
		return
	var now: float = arena._t
	var rg := ranges(me.radar_range(), arena.hud.radar_zoom)
	range_long = rg.x
	range_short = rg.y
	contacts.clear()
	ghosts.clear()
	_pts.clear()
	_cols.clear()
	var cam: Camera3D = arena.rig.cam
	_paint_ship(me, FRIEND, true)
	_ship_lines(me, FRIEND, cam)
	for group in ["ships", "wrecks"]:
		for n in get_tree().get_nodes_in_group(group):
			var o := n as Ship
			if o != null and o != me:
				_scan(o, me, now, cam)
	_scan_ghosts(now)
	_scan_missiles(delta, me)
	_range_lines(me, cam)
	_im.clear_surfaces()
	if not _pts.is_empty():
		_im.surface_begin(Mesh.PRIMITIVE_LINES)
		for i in _pts.size():
			_im.surface_set_color(_cols[i])
			_im.surface_add_vertex(_pts[i])
		_im.surface_end()
	if arena.hud.tac_range != null:
		arena.hud.tac_range.text = "Radar %s\nMissiles / cold %s" % [fmt(range_long), fmt(range_short)]


func _scan(o: Ship, me: Ship, now: float, cam: Camera3D) -> void:
	var id := o.get_instance_id()
	var d := me.global_position.distance_to(o.global_position)
	var limit := range_short if o.is_cold() else range_long
	var mem: Dictionary = _memory.get(id, {})
	if o.dormant or d > limit:
		if not mem.is_empty():
			mem["seen"] = false
		_paint_ship(o, MISC, false)
		return
	var friend := not o.wreck and o.team == me.team
	var ident: bool = o.wreck or friend or d <= range_short or me.target == o or bool(mem.get("ident", false))
	var col := UNKNOWN
	if ident:
		col = MISC if o.wreck else (FRIEND if friend else ENEMY)
	_memory[id] = {"ship": o, "t": now, "pos": o.global_position, "col": col, "ident": ident, "name": String(o.name) if ident else "UNKNOWN", "seen": true}
	var on := _passes(col)
	_paint_ship(o, col, on)
	if not on:
		return
	contacts.append({"ship": o, "col": col, "ident": ident, "dist": d, "hot": _hot_marks(o, now) if ident and not o.wreck else []})
	_ship_lines(o, col, cam)


func _scan_ghosts(now: float) -> void:
	for id in _memory.keys():
		var e: Dictionary = _memory[id]
		if not is_instance_valid(e["ship"]):
			_memory.erase(id)
			continue
		if bool(e["seen"]):
			if now - float(e["t"]) > GHOST_SECONDS:
				_memory.erase(id)
			continue
		var age := now - float(e["t"])
		if age > GHOST_SECONDS:
			_memory.erase(id)
		elif _passes(e["col"]):
			ghosts.append({"pos": e["pos"], "col": e["col"], "age": age, "name": e["name"]})


func _scan_missiles(delta: float, me: Ship) -> void:
	missiles.clear()
	_trail_t += delta
	var sample := _trail_t >= TRAIL_STEP
	if sample:
		_trail_t = 0.0
	var alive_ids := {}
	for n in get_tree().get_nodes_in_group("projectiles"):
		var p := n as Projectile
		if p == null or p.is_queued_for_deletion():
			continue
		for c in p.get_children():
			if c is GeometryInstance3D:
				_paint(c, (c as GeometryInstance3D).material_override, false)
		if p.kind != "missile":
			continue
		var id := p.get_instance_id()
		alive_ids[id] = true
		var trail: PackedVector3Array = _trails.get(id, PackedVector3Array())
		if sample or trail.is_empty():
			trail.append(p.global_position)
			if trail.size() > TRAIL_POINTS:
				trail.remove_at(0)
			_trails[id] = trail
		if not bool(filters["missiles"]) or me.global_position.distance_to(p.global_position) > range_short:
			continue
		var from_friend := p.shooter != null and is_instance_valid(p.shooter) and p.shooter.team == me.team
		var incoming := p.target != null and is_instance_valid(p.target) and p.target == me
		var tti := -1.0
		if incoming:
			tti = time_to_impact(me.global_position - p.global_position, p.vel - me.linear_velocity, p.vel.length(), p.cruise)
		var col := FRIEND if from_friend else ENEMY
		missiles.append({"node": p, "col": col, "incoming": incoming, "tti": tti})
		for i in range(1, trail.size()):
			_line(trail[i - 1], trail[i], col.darkened(0.75 * (1.0 - float(i) / trail.size())))
		_line(trail[trail.size() - 1], p.global_position, col)
	for id in _trails.keys():
		if not alive_ids.has(id):
			_trails.erase(id)


func _hot_marks(o: Ship, now: float) -> Array:
	var id := o.get_instance_id()
	var h: Dictionary = _hot.get(id, {})
	if not h.is_empty() and now - float(h["t"]) < 0.25:
		return h["marks"]
	var hot: Array = []
	if o.heat_peak >= HOT_HEAT:
		for m in o.mods:
			if bool(m["alive"]) and float(m["heat"]) >= HOT_HEAT:
				hot.append(m)
		hot.sort_custom(func(a, b): return float(a["heat"]) > float(b["heat"]))
		hot = hot.slice(0, MAX_HOT_MARKS)
	_hot[id] = {"t": now, "marks": hot}
	return hot


# ------------------------------------------------------------------ silhouettes
func _flat(col: Color) -> StandardMaterial3D:
	if not _mats.has(col):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = col.darkened(0.2)
		m.disable_fog = true
		_mats[col] = m
	return _mats[col]


func _collect_geometry(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is GeometryInstance3D:
			out.append(c)
		_collect_geometry(c, out)


func _paint_ship(o: Ship, col: Color, shown: bool) -> void:
	var id := o.get_instance_id()
	if not _geo.has(id):
		var list: Array = []
		_collect_geometry(o, list)
		_geo[id] = list
	var mat := _flat(col)
	for g in _geo[id]:
		if is_instance_valid(g):
			_paint(g, mat, shown and g != o._beacon)   # the far beacon is an additive glow: never here


func _paint(g: GeometryInstance3D, mat: Material, shown: bool) -> void:
	var id := g.get_instance_id()
	if not _saved.has(id):
		_saved[id] = [g, g.material_override, g.layers, g.visibility_range_begin, g.visibility_range_end, g.visibility_range_fade_mode, g.cast_shadow]
		# no distance fade (it dithers) and no distance cut: a silhouette stays whole at any zoom
		g.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		g.visibility_range_begin = 0.0
		g.visibility_range_end = 0.0
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.material_override = mat
	g.layers = int(_saved[id][2]) if shown else 0


func _restore_geometry() -> void:
	for s in _saved.values():
		if not is_instance_valid(s[0]):
			continue
		var g: GeometryInstance3D = s[0]
		g.material_override = s[1]
		g.layers = s[2]
		g.visibility_range_begin = s[3]
		g.visibility_range_end = s[4]
		g.visibility_range_fade_mode = s[5]
		g.cast_shadow = s[6]
	_saved.clear()


# ------------------------------------------------------------------ 3D lines
func _line(a: Vector3, b: Vector3, c: Color) -> void:
	_pts.append(a)
	_pts.append(b)
	_cols.append(c)
	_cols.append(c)


## Stalk down to the player's plane, velocity vector and heading tick.
func _ship_lines(o: Ship, col: Color, cam: Camera3D) -> void:
	var p := o.global_position
	var u := cam.global_position.distance_to(p) * 0.02
	var foot := Vector3(p.x, arena.player.global_position.y, p.z)
	if absf(p.y - foot.y) > u * 0.2:
		_line(p, foot, col.darkened(0.45))
		_line(foot - Vector3(u * 0.3, 0, 0), foot + Vector3(u * 0.3, 0, 0), col.darkened(0.45))
		_line(foot - Vector3(0, 0, u * 0.3), foot + Vector3(0, 0, u * 0.3), col.darkened(0.45))
	if o.wreck:
		return
	if o.linear_velocity.length() > 0.5:
		var tip := p + o.linear_velocity * VEL_SECONDS
		_line(p, tip, col)
		var side := o.linear_velocity.cross(Vector3.UP).normalized() * u * 0.3
		_line(tip - side, tip + side, col)
	var f := o.forward()
	_line(p + f * u * 0.8, p + f * u * 2.0, Color(0.95, 0.95, 0.95))


func _range_lines(me: Ship, _cam: Camera3D) -> void:
	if not bool(filters["grid"]):
		return
	var c := me.global_position
	var rings := [[range_long, Color(0.2, 0.42, 0.3)]]
	if range_short < range_long:
		rings.append([range_short, Color(0.36, 0.3, 0.16)])
	for r in rings:
		var prev := c + Vector3(float(r[0]), 0, 0)
		for i in range(1, 97):
			var a := TAU * float(i) / 96.0
			var q := c + Vector3(cos(a), 0, sin(a)) * float(r[0])
			if i % 2 == 0:
				_line(prev, q, r[1])
			prev = q


# ------------------------------------------------------------------ 2D symbols and labels (drawn by the HUD overlay)
static func fmt(m: float) -> String:
	return "%d m" % int(m) if m < 1000.0 else "%.1f km" % (m / 1000.0)


func _text(ci: CanvasItem, text: String, pos: Vector2, col: Color, size := 12) -> void:
	var font := ThemeDB.fallback_font
	if ci is Control:
		font = (ci as Control).get_theme_default_font()
	ci.draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 3, Color.BLACK)
	ci.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


## The shape says the same as the colour, for red / green blindness: circle friend, diamond enemy, square misc, triangle unknown.
func _symbol(ci: CanvasItem, p: Vector2, r: float, col: Color, width := 1.5, kind := col) -> void:
	if kind.is_equal_approx(FRIEND):
		ci.draw_arc(p, r, 0.0, TAU, 24, col, width)
		return
	var pts := PackedVector2Array()
	if kind.is_equal_approx(ENEMY):
		pts = PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0)])
	elif kind.is_equal_approx(UNKNOWN):
		pts = PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, r * 0.8), p + Vector2(-r, r * 0.8)])
	else:
		pts = PackedVector2Array([p + Vector2(-r, -r) * 0.8, p + Vector2(r, -r) * 0.8, p + Vector2(r, r) * 0.8, p + Vector2(-r, r) * 0.8])
	pts.append(pts[0])
	ci.draw_polyline(pts, col, width)


func draw_overlay(ci: CanvasItem, cam: Camera3D) -> void:
	var me: Ship = arena.player
	if me == null or not is_instance_valid(me):
		return
	for g in ghosts:
		var wp: Vector3 = g["pos"]
		if cam.is_position_behind(wp):
			continue
		var p := cam.unproject_position(wp)
		var col: Color = (g["col"] as Color).darkened(0.25 + 0.55 * float(g["age"]) / GHOST_SECONDS)
		_symbol(ci, p, 8.0, col, 1.0, g["col"])
		_text(ci, "%s  last seen %d s" % [g["name"], int(g["age"])], p + Vector2(12, 4), col, 10)
	for c in contacts:
		var o: Ship = c["ship"]
		if not is_instance_valid(o) or cam.is_position_behind(o.global_position):
			continue
		var p := cam.unproject_position(o.global_position)
		var col: Color = c["col"]
		var locked: bool = me.target == o
		var r := 13.0 if locked else 9.0
		_symbol(ci, p, r, col, 2.5 if locked else 1.5)
		var title := "%s  %s" % [o.name, o.stats["class"]] if c["ident"] else "UNKNOWN"
		if o.wreck:
			title += "  WRECK"
		var sub := fmt(c["dist"])
		if c["ident"]:
			sub += "  hull %d%%" % int(o.hull_hp / o.hull_hp_max * 100.0)
		if locked:
			sub += "  LOCKED"
		_text(ci, title, p + Vector2(r + 5, -2), col)
		_text(ci, sub, p + Vector2(r + 5, 12), col, 11)
		_hot_draw(ci, cam, o, c["hot"], p + Vector2(r + 5, 26))
	if not cam.is_position_behind(me.global_position):
		_hot_draw(ci, cam, me, _hot_marks(me, arena._t), cam.unproject_position(me.global_position) + Vector2(14, 28))
	var soonest := INF
	var count := 0
	for m in missiles:
		if m["incoming"]:
			count += 1
			if float(m["tti"]) >= 0.0:
				soonest = minf(soonest, float(m["tti"]))
		if not is_instance_valid(m["node"]):
			continue
		var node: Projectile = m["node"]
		if cam.is_position_behind(node.global_position):
			continue
		var p := cam.unproject_position(node.global_position)
		var ahead := cam.unproject_position(node.global_position + node.vel * 0.2)
		var dir := (ahead - p).normalized() if ahead.distance_to(p) > 0.5 else Vector2.UP
		var side := Vector2(-dir.y, dir.x)
		ci.draw_colored_polygon(PackedVector2Array([p + dir * 8.0, p - dir * 5.0 + side * 4.5, p - dir * 5.0 - side * 4.5]), m["col"])
		ci.draw_circle(p, 2.0, Color(1.0, 0.95, 0.7))
		if m["incoming"]:
			ci.draw_arc(p, 11.0, 0.0, TAU, 20, m["col"], 1.0)
			_text(ci, "%.1f s" % float(m["tti"]) if float(m["tti"]) >= 0.0 else "--", p + Vector2(14, 4), Color(1.0, 0.95, 0.7))
	if count > 0:
		var txt := "INCOMING %d" % count
		if soonest < INF:
			txt += "   impact %.1f s" % soonest
		_text(ci, txt, Vector2((ci as Control).size.x * 0.5 - 90.0, 130.0), ENEMY, 18)


func _hot_draw(ci: CanvasItem, cam: Camera3D, o: Ship, marks: Array, label_at: Vector2) -> void:
	if marks.is_empty():
		return
	for m in marks:
		var w := o.to_global(m["pos"])
		if not cam.is_position_behind(w):
			var p := cam.unproject_position(w)
			ci.draw_rect(Rect2(p - Vector2(3.5, 3.5), Vector2(7, 7)), Color.BLACK)
			ci.draw_rect(Rect2(p - Vector2(2.5, 2.5), Vector2(5, 5)), ShipData.heat_color(float(m["heat"])))
	_text(ci, "HOT %d%%" % int(o.heat_peak), label_at, ShipData.heat_color(o.heat_peak), 11)
