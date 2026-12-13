class_name HudOverlay
extends Control
## Full-screen layer drawn over the 3D view: markers of ships, lock brackets, first-person reticle, order labels.

var hud: Hud

func _draw() -> void:
	if hud == null or hud.arena == null or hud.ship == null:
		return
	var cam: Camera3D = hud.arena.rig.cam
	var font: Font = UiStyle.body_font()
	if hud.arena.rig.first_person:
		var c := size * 0.5
		var col := Color(1.0, 0.75, 0.3, 0.9)
		draw_arc(c, 14.0, 0, TAU, 32, col, 1.5)
		draw_line(c + Vector2(-26, 0), c + Vector2(-8, 0), col, 1.5)
		draw_line(c + Vector2(26, 0), c + Vector2(8, 0), col, 1.5)
		draw_line(c + Vector2(0, -26), c + Vector2(0, -8), col, 1.5)
	var tac = hud.arena.tactical
	if tac.active:
		tac.draw_overlay(self, cam)   # detected contacts only
	for s in ([] if tac.active else get_tree().get_nodes_in_group("ships")):
		var o := s as Ship
		if o == hud.ship:
			continue
		var wp := o.global_position
		if cam.is_position_behind(wp):
			continue
		var p := cam.unproject_position(wp)
		var enemy := o.team != hud.ship.team
		var col2 := Color(1, 0.3, 0.2) if enemy else Color(0.25, 0.95, 0.4)
		var locked := hud.ship.target == o
		var r := 11.0 if locked else 6.0
		draw_polyline(PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0), p + Vector2(0, -r)]), col2, 2.0 if locked else 1.0)
		var d := hud.ship.global_position.distance_to(wp)
		Hud.outlined(self, "%s %s  %dm" % ["LOCK" if locked else "", o.name, int(d)], p + Vector2(r + 4, 4), 12, col2)
	_draw_waypoint(cam)
	_draw_assignments(cam)
	if hud.arena.rig.map_mode:
		_draw_map(cam)
	var tn: OrderTuner = hud.arena.tuner
	if tn.active:
		Hud.outlined(self, tn.banner, Vector2(20, 96), 13, Color(1.0, 0.8, 0.3), size.x - 40.0, HORIZONTAL_ALIGNMENT_CENTER)
		Hud.outlined(self, tn.status_line(), Vector2(20, 118), 12, Color(1.0, 0.95, 0.75), size.x - 40.0, HORIZONTAL_ALIGNMENT_CENTER)

static func fmt_dist(m: float) -> String:
	return "%d m" % int(m) if m < 1000.0 else "%.1f km" % (m / 1000.0)

func _draw_assignments(cam: Camera3D) -> void:
	var counts := {}
	for u in hud.arena.weapon_units():
		if String(u["tmode"]) == "ship":
			var t = u["tgt"]
			if t != null and is_instance_valid(t) and t.alive:
				counts[t] = int(counts.get(t, 0)) + 1
	for t in counts:
		if cam.is_position_behind(t.global_position) or (hud.arena.tactical.active and not hud.arena.tactical.shows(t)):
			continue
		var p := cam.unproject_position(t.global_position)
		Hud.outlined(self, "<< %d turret%s" % [counts[t], "" if counts[t] == 1 else "s"], p + Vector2(16, 20), 12, Color(1.0, 0.45, 0.3))

func _draw_waypoint(cam: Camera3D) -> void:
	var ar = hud.arena
	if not ar.has_wp:
		return
	var w: Vector3 = ar.waypoint
	var col := Color(1.0, 0.78, 0.25)
	var dist: float = ar.wp_dist()
	var spd := hud.ship.linear_velocity.length()
	var rate := maxf(spd, 1.0) if ar.order == "goto" else 0.0
	var eta := "ETA %ds" % int(dist / rate) if rate > 5.0 else ""
	var txt := "WAYPOINT  %s  alt %+d m  %s" % [fmt_dist(dist), int(w.y - hud.ship.global_position.y), eta]
	var on_screen := not cam.is_position_behind(w)
	var p := cam.unproject_position(w) if on_screen else Vector2.ZERO
	if on_screen and Rect2(Vector2(30, 30), size - Vector2(60, 60)).has_point(p):
		Hud.outlined(self, txt, p + Vector2(18, -10), 13, col)
	else:
		# off screen: arrow on the edge pointing to it
		var local := cam.global_transform.affine_inverse() * w
		var dir := Vector2(local.x, -local.y)
		if local.z > 0.0:
			dir = -dir
		if dir.length() < 0.001:
			dir = Vector2(0, -1)
		dir = dir.normalized()
		var c := size * 0.5
		var k := minf((size.x * 0.5 - 50.0) / maxf(absf(dir.x), 0.001), (size.y * 0.5 - 50.0) / maxf(absf(dir.y), 0.001))
		var ep := c + dir * k
		var perp := Vector2(-dir.y, dir.x)
		draw_colored_polygon(PackedVector2Array([ep + dir * 14.0, ep - dir * 8.0 + perp * 10.0, ep - dir * 8.0 - perp * 10.0]), col)
		Hud.outlined(self, "WAYPOINT  %s" % fmt_dist(dist), ep - dir * 22.0 + Vector2(-60 if dir.x > 0.0 else 12, 4), 12, col)

func _draw_map(cam: Camera3D) -> void:
	var viz: WaypointViz = hud.arena.viz
	var sp: Vector3 = hud.ship.global_position
	for i in range(1, viz.ring_count + 1, 1):
		var wp := Vector3(sp.x + viz.ring_step * i, viz.plane_y, sp.z)
		if not cam.is_position_behind(wp):
			var p := cam.unproject_position(wp)
			if Rect2(Vector2.ZERO, size).has_point(p):
				Hud.outlined(self, fmt_dist(viz.ring_step * i), p + Vector2(3, -3), 11, Color(0.85, 0.35, 0.2, 0.9))
	var psp := cam.unproject_position(sp)
	var pf := cam.unproject_position(sp - hud.ship.global_transform.basis.z * viz.ring_step * 0.25)
	var hd := (pf - psp).normalized() if pf.distance_to(psp) > 1.0 else Vector2(0, -1)
	var pp := Vector2(-hd.y, hd.x)
	draw_colored_polygon(PackedVector2Array([psp + hd * 13.0, psp - hd * 9.0 + pp * 8.0, psp - hd * 4.0, psp - hd * 9.0 - pp * 8.0]), Color(0.25, 0.95, 0.4))
	Hud.outlined(self, "YOU", psp + Vector2(14, 14), 11, Color(0.25, 0.95, 0.4))
	if not hud.arena.tuner.active:
		Hud.outlined(self, "TACTICAL MAP   LMB set point (drag to slide it)   drag the diamond up/down: altitude   RMB orbit   MMB pan   wheel zoom   M exit", Vector2(20, 96), 13, Color(1.0, 0.8, 0.3), size.x - 40.0, HORIZONTAL_ALIGNMENT_CENTER)
