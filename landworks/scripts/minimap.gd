# The minimap (2026-12-18): a round map in the top-right corner, turned so
# the way the camera looks is up, with a compass ring round it.
#
# The map itself is the world seen from straight above: an orthographic
# camera in a SubViewport photographs the drivable country once, a few
# frames after the world is built, and again every RECAPTURE_S (so dug
# ground, a pulled-down shed or a stack of blocks shows up in time). Between
# captures it costs nothing: the HUD only draws a circle cut from that one
# picture. Drawn live over it: every machine, each shed that will service
# (green), each salvage job still standing (orange), the bridge.
#
# The sandbox calls setup(world) once and refresh() every frame.
extends Control

const RADIUS := 108.0
# How many metres the map shows across its diameter.
const SHOWN_M := 150.0
# The photographed square: the drivable country, and its centre.
const SPAN_M := 400.0
const CENTRE := Vector2(0.0, 0.0)
const PIXELS := 1024
const RECAPTURE_S := 60.0
const RING := Color("#fff3dc")
const NORTH := Color("#e04a3a")
const BACK := Color(0.045, 0.085, 0.084, 0.78)
const SHED := Color("#5fd16a")
const JOB := Color("#f0a030")
const OTHER := Color("#dfe7ea")
const ACTIVE := Color("#ffd23a")

var world: Node
var shot: SubViewport
var lens: Camera3D
var heading := 0.0
var _since := 0.0
var _captures := 0
var _wait := 6

func setup(w: Node) -> void:
	world = w
	custom_minimum_size = Vector2(RADIUS * 2.0 + 44.0, RADIUS * 2.0 + 56.0)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	shot = SubViewport.new()
	shot.name = "MinimapShot"
	shot.size = Vector2i(PIXELS, PIXELS)
	shot.render_target_update_mode = SubViewport.UPDATE_DISABLED
	shot.msaa_3d = Viewport.MSAA_DISABLED
	shot.positional_shadow_atlas_size = 0
	add_child(shot)
	lens = Camera3D.new()
	lens.projection = Camera3D.PROJECTION_ORTHOGONAL
	lens.size = SPAN_M
	lens.near = 1.0
	lens.far = 700.0
	# Straight down, north (-Z) at the top of the picture.
	lens.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(CENTRE.x, 300.0, CENTRE.y))
	# A plain, even light: no fog, no sky haze over the ground from 300 m up.
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#6f8a4a")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#c9d2cf")
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	lens.environment = env
	shot.add_child(lens)
	lens.current = true

func recapture() -> void:
	if shot == null:
		return
	shot.render_target_update_mode = SubViewport.UPDATE_ONCE
	_since = 0.0
	_captures += 1

func refresh(delta: float) -> void:
	if world == null:
		return
	if _wait > 0:
		_wait -= 1
		if _wait == 0:
			recapture()
	_since += delta
	if _since > RECAPTURE_S:
		recapture()
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var f := -cam.global_basis.z
		if Vector2(f.x, f.z).length() > 0.01:
			heading = atan2(f.x, -f.z)
	queue_redraw()

# The middle of the map: the machine in hand.
func _here() -> Vector3:
	var body: Node3D = world.machine_body() if world.has_method("machine_body") else null
	return body.global_position if body != null else Vector3.ZERO

# A world offset (x, z) from the middle, as a point on the dial.
func _to_dial(offset: Vector2) -> Vector2:
	var px := offset * (RADIUS * 2.0 / SHOWN_M)
	return centre() + px.rotated(-heading)

func centre() -> Vector2:
	return Vector2(RADIUS + 22.0, RADIUS + 22.0)

func _draw() -> void:
	if world == null:
		return
	var c := centre()
	var here := _here()
	draw_circle(c, RADIUS + 16.0, BACK)
	# The photograph, cut round and turned.
	var rim := PackedVector2Array()
	var uvs := PackedVector2Array()
	var per_px := SHOWN_M / (RADIUS * 2.0)
	for k in 64:
		var a := TAU * float(k) / 64.0
		var p := Vector2(cos(a), sin(a)) * RADIUS
		rim.append(c + p)
		var w := Vector2(here.x, here.z) + p.rotated(heading) * per_px
		uvs.append((w - CENTRE) / SPAN_M + Vector2(0.5, 0.5))
	if shot != null and _captures > 0:
		draw_colored_polygon(rim, Color.WHITE, uvs, shot.get_texture())
	else:
		draw_colored_polygon(rim, Color("#5d7a3e"))
	# Places, pinned to the rim when they are off the map.
	for mark in _marks(here):
		var p: Vector2 = mark[0]
		var off := p - c
		var pinned := off.length() > RADIUS - 6.0
		if pinned:
			p = c + off.normalized() * (RADIUS - 6.0)
		var col: Color = mark[1]
		match str(mark[2]):
			"shed":
				draw_rect(Rect2(p - Vector2(5, 5), Vector2(10, 10)), col)
				draw_rect(Rect2(p - Vector2(5, 5), Vector2(10, 10)), Color(0, 0, 0, 0.8), false, 1.5)
			"job":
				var d := PackedVector2Array([p + Vector2(0, -7), p + Vector2(7, 0), p + Vector2(0, 7), p + Vector2(-7, 0)])
				draw_colored_polygon(d, col)
				draw_polyline(d + PackedVector2Array([d[0]]), Color(0, 0, 0, 0.8), 1.5)
			"bridge":
				draw_line(p - Vector2(6, 0).rotated(-heading), p + Vector2(6, 0).rotated(-heading), col, 4.0)
			_:
				_arrow(p, float(mark[3]), 7.0, col)
	# The machine in hand, in the middle, pointing the way it faces.
	var body: Node3D = world.machine_body() if world.has_method("machine_body") else null
	if body != null:
		var fwd: Vector3 = -body.global_basis.z
		_arrow(c, atan2(fwd.x, -fwd.z) - heading, 10.0, ACTIVE)
	# The compass ring.
	draw_arc(c, RADIUS + 1.0, 0.0, TAU, 72, RING, 2.0)
	for k in 36:
		var bearing := TAU * float(k) / 36.0
		var dir := Vector2(sin(bearing - heading), -cos(bearing - heading))
		var long := k % 9 == 0
		draw_line(c + dir * (RADIUS + 2.0), c + dir * (RADIUS + (9.0 if long else 5.0)), RING, 2.0 if long else 1.0)
	var font := get_theme_default_font()
	for k in 4:
		var bearing := PI * 0.5 * float(k)
		var dir := Vector2(sin(bearing - heading), -cos(bearing - heading))
		var at := c + dir * (RADIUS + 16.0)
		var letter: String = ["N", "E", "S", "W"][k]
		var col := NORTH if k == 0 else RING
		if k == 0:
			draw_circle(at, 10.0, Color(0, 0, 0, 0.55))
		draw_string_outline(font, at + Vector2(-6, 6), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, 4, Color(0, 0, 0, 0.9))
		draw_string(font, at + Vector2(-6, 6), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, col)
	# The heading, and a scale, under the dial.
	var deg := int(round(rad_to_deg(fposmod(heading, TAU)))) % 360
	var points := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	var text := "%s %03d°" % [points[int(round(fposmod(heading, TAU) / (TAU / 8.0))) % 8], deg]
	draw_string_outline(font, Vector2(0, c.y + RADIUS + 40.0), text, HORIZONTAL_ALIGNMENT_CENTER, size.x, 15, 4, Color(0, 0, 0, 0.9))
	draw_string(font, Vector2(0, c.y + RADIUS + 40.0), text, HORIZONTAL_ALIGNMENT_CENTER, size.x, 15, RING)
	var bar := 25.0 * RADIUS * 2.0 / SHOWN_M
	var y := c.y + RADIUS - 14.0
	draw_line(Vector2(c.x - bar * 0.5, y), Vector2(c.x + bar * 0.5, y), Color(0, 0, 0, 0.8), 4.0)
	draw_line(Vector2(c.x - bar * 0.5, y), Vector2(c.x + bar * 0.5, y), RING, 2.0)
	draw_string_outline(font, Vector2(c.x - 30, y - 5), "25 m", HORIZONTAL_ALIGNMENT_CENTER, 60, 11, 3, Color(0, 0, 0, 0.9))
	draw_string(font, Vector2(c.x - 30, y - 5), "25 m", HORIZONTAL_ALIGNMENT_CENTER, 60, 11, RING)

func _arrow(at: Vector2, angle: float, s: float, col: Color) -> void:
	var tip := Vector2(0, -s).rotated(angle)
	var left := Vector2(-s * 0.7, s * 0.8).rotated(angle)
	var right := Vector2(s * 0.7, s * 0.8).rotated(angle)
	var back := Vector2(0, s * 0.35).rotated(angle)
	var pts := PackedVector2Array([at + tip, at + right, at + back, at + left])
	draw_colored_polygon(pts, col)
	draw_polyline(pts + PackedVector2Array([at + tip]), Color(0, 0, 0, 0.85), 1.5)

# [dial point, colour, kind, angle]
func _marks(here: Vector3) -> Array:
	var out: Array = []
	var h := Vector2(here.x, here.z)
	if "countryside" in world and world.countryside != null:
		for bay in world.countryside.service_bays:
			var t: Transform3D = bay[0]
			var works: bool = world._bay_works(bay) if world.has_method("_bay_works") else true
			if works:
				out.append([_to_dial(Vector2(t.origin.x, t.origin.z) - h), SHED, "shed", 0.0])
	if "structures" in world:
		for o in world.structures:
			if not is_instance_valid(o):
				continue
			var at: Vector2 = Vector2(o.global_position.x, o.global_position.z) - h
			if o.job and not o.completed:
				out.append([_to_dial(at), JOB, "job", 0.0])
			elif str(o.name).ends_with("bridge"):
				out.append([_to_dial(at), Color("#c8a46a"), "bridge", 0.0])
	if "gum" in world and world.gum != null and not world.gum.completed:
		var g: Vector3 = world.gum.global_position
		out.append([_to_dial(Vector2(g.x, g.z) - h), JOB, "job", 0.0])
	var active: Node3D = world.machine_body() if world.has_method("machine_body") else null
	for body in world.machine_bodies() if world.has_method("machine_bodies") else []:
		if body == null or body == active or not is_instance_valid(body):
			continue
		var fwd: Vector3 = -body.global_basis.z
		var at: Vector2 = Vector2(body.global_position.x, body.global_position.z) - h
		if at.length() * RADIUS * 2.0 / SHOWN_M < RADIUS:
			out.append([_to_dial(at), OTHER, "machine", atan2(fwd.x, -fwd.z) - heading])
	return out
