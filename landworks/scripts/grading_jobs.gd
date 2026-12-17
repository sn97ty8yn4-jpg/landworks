# Grading jobs: a design surface to dig and fill the ground to, and a score.
#
# The sandbox already knows exactly where every cubic metre of soil is; what
# it never had was a reason to move it. A job is a design surface over part
# of the yard - a level pad, a swale, a bund - and the work is the ground
# you leave, measured against that surface in squares of SQUARE_CELLS by
# SQUARE_CELLS grid cells (1.35 m), each judged on its AVERAGE height, so a
# bucket's tooth marks and a few lumps do not fail a square that is right
# on the whole:
#
#   on grade   the square's mean within +/-TOLERANCE_M of design
#   cut left   soil still standing above design, in m3
#   fill left  room still below design, in m3
#
# A job is complete when COMPLETE_FRACTION of its area is on grade. The
# stars come from how much of it is within half the tolerance, which is the
# difference between grading it and merely getting it done.
#
# It is laid out the way a site is: timber grade stakes stand just outside
# the footprint and say what is left to do where they stand - "C 0.37" is
# 370 mm still to cut, "F 0.20" is 200 mm still to fill - and an overlay
# draped on the ground shows the same thing everywhere at once. Nothing here
# moves soil. It only reads the heights the earthworks already keeps.
extends Node3D

const TOLERANCE_M := 0.05
const FINE_TOLERANCE_M := 0.025
const COMPLETE_FRACTION := 0.90
# Cells to a side of a judged square (the grid is 0.45 m). Asked for: easier
# to pass, more averaging over larger squares (2026-12-17). One cell each
# had every tooth mark count against the job.
const SQUARE_CELLS := 3
# Re-scored this often. Soil moves a slice at a time; the score does not
# need to keep up with every tick, and the overlay is rebuilt only when the
# ground has actually changed.
const EVALUATE_EVERY_S := 0.4
const STAKE_OFFSET_M := 0.7

# World coordinates. All three sit on the flat of the dirt yard in front of
# where the excavator starts, clear of the banks and stockpiles.
const JOBS := [
	{"name": "Footing pad", "kind": "level",
		"brief": "Cut a level pad for a shed footing.",
		"centre": Vector2(-1.5, -11.0), "size": Vector2(4.5, 4.5),
		"level": -0.40},
	{"name": "Drainage swale", "kind": "swale",
		"brief": "Shape a swale to carry water off the yard.",
		"from": Vector2(-10.0, -16.5), "to": Vector2(1.0, -16.5),
		"base_width": 0.9, "depth": 0.55, "batter": 1.5},
	{"name": "Spoil bund", "kind": "level",
		"brief": "Build a level bund with spoil from the other jobs.",
		"centre": Vector2(3.5, -12.0), "size": Vector2(3.6, 5.4),
		"level": 0.32},
]

var earth: Node3D
var job_index := 0
var cells: PackedInt32Array = PackedInt32Array()
var targets: PackedFloat32Array = PackedFloat32Array()
# The judged squares, each a list of indices into `cells`, and which square
# each cell is in.
var squares: Array[PackedInt32Array] = []
var square_of: PackedInt32Array = PackedInt32Array()
var _square_error: PackedFloat32Array = PackedFloat32Array()
var on_grade_fraction := 0.0
var fine_fraction := 0.0
var cut_left_m3 := 0.0
var fill_left_m3 := 0.0
var elapsed_s := 0.0
var completed := false
var completed_s := 0.0
var stars := 0
var show_overlay := true
# False while another kind of job is the one in hand (see stand_down).
var active := true

var _clock := 0.0
var _seen_checksum := NAN
var _overlay: MeshInstance3D
var _stakes: Array[Dictionary] = []

func setup(ground: Node3D) -> void:
	earth = ground
	_overlay = MeshInstance3D.new()
	_overlay.name = "GradeOverlay"
	_overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.vertex_color_use_as_albedo = true
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	paint.no_depth_test = false
	_overlay.material_override = paint
	add_child(_overlay)
	start_job(0)

func job() -> Dictionary:
	return JOBS[job_index]

func start_job(index: int) -> void:
	job_index = posmod(index, JOBS.size())
	active = true
	visible = true
	set_process(true)
	elapsed_s = 0.0
	completed = false
	completed_s = 0.0
	stars = 0
	_layout()
	evaluate()

func next_job() -> void:
	start_job(job_index + 1)

# Another kind of job (mowing) has been picked: the stakes and the overlay
# come down and the clock stops until a grading job is picked again.
func stand_down() -> void:
	active = false
	visible = false
	set_process(false)

# The design height at a world point, or NAN where the job does not reach.
static func design_height(spec: Dictionary, at: Vector2) -> float:
	if spec["kind"] == "level":
		var centre: Vector2 = spec["centre"]
		var half: Vector2 = spec["size"] * 0.5
		if absf(at.x - centre.x) > half.x or absf(at.y - centre.y) > half.y:
			return NAN
		return float(spec["level"])
	if spec["kind"] == "swale":
		var a: Vector2 = spec["from"]
		var b: Vector2 = spec["to"]
		var line := b - a
		var t := (at - a).dot(line) / line.length_squared()
		if t < 0.0 or t > 1.0:
			return NAN
		var off := absf((at - (a + line * t)).length())
		var base_half: float = float(spec["base_width"]) * 0.5
		var depth: float = float(spec["depth"])
		var top_half: float = base_half + depth * float(spec["batter"])
		if off > top_half:
			return NAN
		# Trapezoid: flat invert, then batters back up to the yard level.
		var below := depth if off <= base_half \
			else depth * (1.0 - (off - base_half) / (top_half - base_half))
		return BASE_LEVEL - below
	return NAN

# The untouched yard level the swale is cut down from.
const BASE_LEVEL := -0.03

func _layout() -> void:
	cells = PackedInt32Array()
	targets = PackedFloat32Array()
	var spec := job()
	if earth == null:
		return
	# Only the grid cells under the job's bounding box are visited.
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	for corner in _footprint_corners():
		low = low.min(corner)
		high = high.max(corner)
	var first: Vector2i = earth._index_from_world(Vector3(low.x, 0.0, low.y))
	var last: Vector2i = earth._index_from_world(Vector3(high.x, 0.0, high.y))
	for j in range(maxi(0, first.y - 1), mini(earth.N, last.y + 2)):
		for i in range(maxi(0, first.x - 1), mini(earth.N, last.x + 2)):
			var local: Vector2 = earth._grid_local(i, j)
			var world: Vector3 = earth.to_global(Vector3(local.x, 0.0, local.y))
			var design := design_height(spec, Vector2(world.x, world.z))
			if is_nan(design):
				continue
			cells.append(earth._idx(i, j))
			targets.append(design - earth.position.y)
	squares.clear()
	square_of = PackedInt32Array()
	square_of.resize(cells.size())
	var index := {}
	for n in range(cells.size()):
		var id: int = cells[n]
		var key := Vector2i((id % earth.N) / SQUARE_CELLS, (id / earth.N) / SQUARE_CELLS)
		if not index.has(key):
			index[key] = squares.size()
			squares.append(PackedInt32Array())
		var k: int = index[key]
		squares[k].append(n)
		square_of[n] = k
	_square_error = PackedFloat32Array()
	_square_error.resize(squares.size())
	_place_stakes()
	_seen_checksum = NAN

func _footprint_corners() -> Array[Vector2]:
	var spec := job()
	if spec["kind"] == "level":
		var c: Vector2 = spec["centre"]
		var h: Vector2 = spec["size"] * 0.5
		return [c + Vector2(-h.x, -h.y), c + Vector2(h.x, -h.y),
			c + Vector2(h.x, h.y), c + Vector2(-h.x, h.y)]
	var a: Vector2 = spec["from"]
	var b: Vector2 = spec["to"]
	var side := (b - a).normalized().orthogonal()
	var reach: float = float(spec["base_width"]) * 0.5 \
		+ float(spec["depth"]) * float(spec["batter"])
	var points: Array[Vector2] = []
	for t in [0.0, 0.5, 1.0]:
		var along: Vector2 = a.lerp(b, t)
		points.append(along + side * reach)
		points.append(along - side * reach)
	return points

func _place_stakes() -> void:
	for stake in _stakes:
		var node: Node3D = stake["node"]
		if is_instance_valid(node):
			node.queue_free()
	_stakes.clear()
	var spec := job()
	var middle := Vector2.ZERO
	var corners := _footprint_corners()
	for corner in corners:
		middle += corner
	middle /= float(corners.size())
	for corner in corners:
		var outward := (corner - middle).normalized()
		var at: Vector2 = corner + outward * STAKE_OFFSET_M
		var stake := Node3D.new()
		stake.name = "GradeStake"
		add_child(stake)
		var ground: float = earth.surface_height_mesh(Vector3(at.x, 0.0, at.y)) \
			if earth.has_position(Vector3(at.x, 0.0, at.y)) else 0.0
		stake.global_position = Vector3(at.x, ground, at.y)
		var post := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.05, 0.9, 0.05)
		post.mesh = box
		post.position.y = 0.45
		var timber := StandardMaterial3D.new()
		timber.albedo_color = Color("#c9a774")
		post.material_override = timber
		stake.add_child(post)
		# The surveyor's ribbon: day-glo pink, as on every real site.
		var ribbon := MeshInstance3D.new()
		var tape := BoxMesh.new()
		tape.size = Vector3(0.07, 0.08, 0.07)
		ribbon.mesh = tape
		ribbon.position.y = 0.84
		var pink := StandardMaterial3D.new()
		pink.albedo_color = Color("#ff4f9a")
		ribbon.material_override = pink
		stake.add_child(ribbon)
		var label := Label3D.new()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position.y = 1.15
		label.font_size = 64
		label.pixel_size = 0.0035
		label.outline_size = 14
		label.modulate = Color("#fff6e4")
		label.no_depth_test = true
		stake.add_child(label)
		_stakes.append({"node": stake, "label": label,
			"at": corner, "name": spec["name"]})

func _process(delta: float) -> void:
	if earth == null:
		return
	if not completed:
		elapsed_s += delta
	_clock += delta
	if _clock >= EVALUATE_EVERY_S:
		_clock = 0.0
		evaluate()

# Scores the job against the ground as it stands. Also used directly by the
# smoke test, which is why it does not wait for the clock.
func evaluate() -> void:
	if earth == null or cells.is_empty():
		return
	var area: float = earth.CELL * earth.CELL
	var on := 0
	var fine := 0
	var cut := 0.0
	var fill := 0.0
	# Each square on its mean, counted by its cells so a part square at the
	# edge weighs what it covers.
	for k in range(squares.size()):
		var members: PackedInt32Array = squares[k]
		var total := 0.0
		for n in members:
			total += earth.height_values[cells[n]] - targets[n]
		var error := total / float(members.size())
		_square_error[k] = error
		var count := members.size()
		if absf(error) <= TOLERANCE_M:
			on += count
		if absf(error) <= FINE_TOLERANCE_M:
			fine += count
		if error > TOLERANCE_M:
			cut += (error - TOLERANCE_M) * area * count
		elif error < -TOLERANCE_M:
			fill += (-error - TOLERANCE_M) * area * count
	on_grade_fraction = float(on) / float(cells.size())
	fine_fraction = float(fine) / float(cells.size())
	cut_left_m3 = cut
	fill_left_m3 = fill
	if not completed and on_grade_fraction >= COMPLETE_FRACTION:
		completed = true
		completed_s = elapsed_s
		stars = 3 if fine_fraction >= 0.80 else (2 if fine_fraction >= 0.50 else 1)
	# Rebuilt when the job's own ground has moved, by any route - a cut, a
	# spill, a slump or a track rut - rather than on the earthworks' revision
	# counter, which only some of those advance.
	var checksum := 0.0
	for n in range(cells.size()):
		checksum += earth.height_values[cells[n]] * float(n % 7 + 1)
	if checksum != _seen_checksum:
		_seen_checksum = checksum
		_rebuild_overlay()
		_update_stakes()

func _rebuild_overlay() -> void:
	_overlay.visible = show_overlay
	if not show_overlay:
		return
	var half: float = earth.CELL * 0.5
	var verts := PackedVector3Array()
	var colours := PackedColorArray()
	var origin: Vector3 = earth.global_position
	for n in range(cells.size()):
		var id: int = cells[n]
		var i: int = id % earth.N
		var j: int = id / earth.N
		var local: Vector2 = earth._grid_local(i, j)
		var height: float = earth.height_values[id]
		# Coloured by its square's mean, which is what is judged.
		var error: float = _square_error[square_of[n]] if square_of.size() == cells.size() else height - targets[n]
		var tint: Color
		if absf(error) <= TOLERANCE_M:
			tint = Color(0.35, 0.95, 0.45, 0.30)
		elif error > 0.0:
			tint = Color(1.0, 0.42, 0.22, clampf(0.18 + error * 0.6, 0.18, 0.45))
		else:
			tint = Color(0.30, 0.55, 1.0, clampf(0.18 - error * 0.6, 0.18, 0.45))
		var y := origin.y + height + 0.03
		var c := origin + Vector3(local.x, 0.0, local.y)
		var a := Vector3(c.x - half, y, c.z - half)
		var b := Vector3(c.x + half, y, c.z - half)
		var d := Vector3(c.x + half, y, c.z + half)
		var e := Vector3(c.x - half, y, c.z + half)
		for v in [a, b, d, a, d, e]:
			verts.append(v)
			colours.append(tint)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = colours
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_overlay.mesh = mesh

# Each stake reads the cells within a couple of metres of its corner of the
# footprint, the way a stake tells the operator about the ground beside it.
func _update_stakes() -> void:
	for stake in _stakes:
		var corner: Vector2 = stake["at"]
		var total := 0.0
		var count := 0
		for n in range(cells.size()):
			var id: int = cells[n]
			var local: Vector2 = earth._grid_local(id % earth.N, id / earth.N)
			var world: Vector3 = earth.to_global(Vector3(local.x, 0.0, local.y))
			if Vector2(world.x, world.z).distance_to(corner) > 1.6:
				continue
			total += earth.height_values[id] - targets[n]
			count += 1
		var label: Label3D = stake["label"]
		if count == 0:
			label.text = ""
			continue
		label.text = stake_text(total / float(count))

static func stake_text(error_m: float) -> String:
	if absf(error_m) <= TOLERANCE_M:
		return "ON GRADE"
	return ("C %.2f" if error_m > 0.0 else "F %.2f") % absf(error_m)

func toggle_overlay() -> void:
	show_overlay = not show_overlay
	_seen_checksum = NAN
	evaluate()

func hud_text() -> String:
	var spec := job()
	var clock := "%02d:%02d" % [int(elapsed_s) / 60, int(elapsed_s) % 60]
	var lines := "JOB %d/%d  %s  -  %s\n" % [job_index + 1, JOBS.size(),
		spec["name"], spec["brief"]]
	if completed:
		var took := "%02d:%02d" % [int(completed_s) / 60, int(completed_s) % 60]
		lines += "COMPLETE in %s   %s   %d%% within +/-25 mm   F3 next job" % [
			took, "*".repeat(stars) + "-".repeat(3 - stars), int(fine_fraction * 100.0)]
	else:
		lines += "On grade %d%% (need %d%%)   Cut left %.2f m3   Fill left %.2f m3   %s" % [
			int(on_grade_fraction * 100.0), int(COMPLETE_FRACTION * 100.0),
			cut_left_m3, fill_left_m3, clock]
	lines += "\nF3 next job   F4 overlay"
	return lines
