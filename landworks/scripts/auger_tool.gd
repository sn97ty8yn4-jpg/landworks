# The excavator auger: a 450 mm earth auger (the Durham Park Auger pack,
# assets/auger) that takes the bucket's place on the arm to bore fence post
# holes in the soil itself.
#
# M swaps it with the bucket. The bucket is curled in and hidden; the auger
# hangs plumb from the bucket pin, as a drive on its hanger bracket does,
# turning with the arm. The bucket service drives it: curl spins it to dig,
# dump reverses it.
#
# Spinning, it bores at a feed set by its speed (a 286 mm flight pitch at up
# to 55 rpm, so about a quarter of a metre a second): the columns under it
# come down to the pilot and what they held rides up the flights. Pushed in
# faster than it bores, or not turning at all, the ground pushes back - the
# machine is held up on the auger, as it would be. Spun clear of the hole
# the flights fling their load, which lands round the hole as a ring of
# spoil. Nothing is made or lost: the hole's volume is the ring's.
extends Node3D

const QUICK_HITCH = preload("res://landworks/scripts/quick_hitch.gd")
const MODELS = preload("res://landworks/scripts/model_library.gd")
const DIR := "res://landworks/assets/auger/"
const LENGTH_M := 2.045
const RADIUS_M := 0.225
const PITCH_M := 0.286
const MAX_RPM := 55.0
# The bore reaches columns this far from the axis (the grid is 0.45 m).
const REACH_M := 0.33
# What the flights hold before the rest spills off at the collar.
const FLIGHT_M3 := 0.10
# The ground's push back on the auger: stiff, and capped below what lifts
# the machine off its tracks.
const PUSH_N_PER_M := 600000.0
const PUSH_CAP_N := 60000.0
const MAX_DEPTH_M := 1.8
# Where spoil leaves the flights, out from the hole's axis: clear of the
# bored cells, so it heaps round the collar instead of landing back in the
# hole. It was RADIUS_M + 0.12, inside the cell the hole was bored from.
const SPOIL_OUT_M := 0.75

var digger: Node
var earth: Node3D
var mounted := false
var rpm := 0.0
var carried_m3 := 0.0
var bored_m3 := 0.0
var spoiled_m3 := 0.0
var hole_depth_m := 0.0
var holes := 0
var push_n := 0.0
# The pose comes from the arm unless a test sets it.
var tip_override := Vector3(NAN, NAN, NAN)
var spin_override := NAN

var _pose: Node3D
var _rotor: Node3D
var _flight: MultiMesh
var _fall: MultiMesh
var _clods: Array[Dictionary] = []
var _hidden: Array[GeometryInstance3D] = []
var _hole: Vector2 = Vector2(INF, INF)
var _collar_y := 0.0
var _rng := RandomNumberGenerator.new()

static func available() -> bool:
	return FileAccess.file_exists(DIR + "auger_drive.glb") and FileAccess.file_exists(DIR + "auger_rotor.glb")

func _ready() -> void:
	_rng.seed = 80450
	_pose = Node3D.new()
	_pose.name = "MountedPose"
	add_child(_pose)
	var housing := MODELS.instance(DIR + "auger_drive.glb")
	if housing != null:
		_pose.add_child(housing)
	_rotor = Node3D.new()
	_rotor.name = "Rotor"
	_pose.add_child(_rotor)
	var flight := MODELS.instance(DIR + "auger_rotor.glb")
	if flight != null:
		_rotor.add_child(flight)
	var clod_mesh: Mesh = null
	if FileAccess.file_exists(DIR + "dirt_clod.glb"):
		var parts: Array = MODELS.parts(DIR + "dirt_clod.glb")["parts"]
		if not parts.is_empty():
			clod_mesh = parts[0][0]
	if clod_mesh == null:
		var sphere := SphereMesh.new()
		sphere.radius = 0.5
		sphere.height = 1.0
		clod_mesh = sphere
	_flight = _batch(_rotor, clod_mesh, 43)
	var fx := Node3D.new()
	fx.top_level = true
	add_child(fx)
	_fall = _batch(fx, clod_mesh, 240)
	visible = false

func _batch(parent: Node3D, mesh: Mesh, count: int) -> MultiMesh:
	var node := MultiMeshInstance3D.new()
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = count
	batch.visible_instance_count = 0
	node.multimesh = batch
	node.material_override = _soil_material()
	parent.add_child(node)
	return batch

func _soil_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("#6a4c31")
	m.roughness = 1.0
	return m

# On or off the arm. The bucket goes in curled and out of sight; nothing
# about its body changes, so taking the auger off gives the bucket back as
# it was.
func mount(on: bool) -> void:
	if on == mounted:
		return
	mounted = on
	visible = on
	digger.set("auger_mode", on)
	if on:
		_hidden.clear()
		for node in digger.bucket.find_children("*", "GeometryInstance3D", true, false):
			var g := node as GeometryInstance3D
			if g.visible and not g.has_meta("quick_hitch"):
				g.visible = false
				_hidden.append(g)
		digger.target_angles["bucket"] = float(digger.BUCKET_BAND.x)
	else:
		for g in _hidden:
			if is_instance_valid(g):
				g.visible = true
		_hidden.clear()
		rpm = 0.0
		_drop_all()

# Where it hangs from: the quick hitch's lower pins when the machine has one,
# else the bucket pin on the end of the arm.
func pin() -> Vector3:
	var hinge: Variant = digger.get("bucket_hinge_local")
	if hinge is Vector3 and (hinge as Vector3).length_squared() > 0.0:
		return digger.bucket.to_global((QUICK_HITCH.EAR_DIPPER + QUICK_HITCH.EAR_LINK) * 0.5)
	return digger.stick.to_global(Vector3(0, 0, -float(digger.stick_length)))

func tip() -> Vector3:
	if not is_nan(tip_override.x):
		return tip_override
	return pin() + Vector3.DOWN * LENGTH_M

func step(delta: float, spin_cmd: float) -> void:
	if not mounted:
		return
	# Hung plumb from the pin, facing the way the arm does.
	var ahead: Vector3 = -digger.stick.global_basis.z
	ahead.y = 0.0
	var yaw := atan2(-ahead.x, -ahead.z) if ahead.length() > 0.01 else 0.0
	var top := tip() + Vector3.UP * LENGTH_M
	global_transform = Transform3D(Basis(Vector3.UP, yaw), top)
	if not is_nan(spin_override):
		spin_cmd = spin_override
	rpm = move_toward(rpm, clampf(spin_cmd, -1.0, 1.0) * MAX_RPM, 115.0 * delta)
	# Anticlockwise seen from above while boring. The flights on this model
	# wind left-handed (the load on them, _show_load, follows the same
	# helix), so this is the way that screws them in and lifts the soil; it
	# was turning the other way, which on these flights would screw out.
	_rotor.rotation.y = fposmod(_rotor.rotation.y + rpm * TAU / 60.0 * delta, TAU)
	_work(delta)
	_show_load()
	_step_clods(delta)

func _work(delta: float) -> void:
	push_n = 0.0
	var at := tip()
	if earth == null or not earth.has_position(at):
		return
	var flat := Vector2(at.x, at.z)
	if flat.distance_to(_hole) > RADIUS_M:
		# A new hole.
		_hole = flat
		_collar_y = earth.surface_height(at)
		hole_depth_m = 0.0
	var columns := _columns(at)
	# The column on the axis is what the pilot stands on.
	var floor_y: float = earth.surface_height(at)
	var into := floor_y - at.y
	if into > 0.0:
		# Turning, it bores; how far this tick is the feed at this speed.
		var feed := absf(rpm) / 60.0 * PITCH_M * delta
		var deepest := _collar_y - MAX_DEPTH_M
		var new_floor := maxf(maxf(at.y, floor_y - feed), deepest)
		if rpm > 5.0 and new_floor < floor_y:
			var cut := 0.0
			var want: float = new_floor - earth.position.y
			for id in columns:
				var h: float = earth.height_values[id]
				if want >= h or earth.has_shelf(id):
					continue
				var amount: float = (h - want) * earth.CELL * earth.CELL
				cut += amount
				# A bored hole stands: nothing slumps into it.
				if earth.bored.size() > id:
					earth.bored[id] = 1
				if earth.material_mechanics:
					# Out of the column's own conserved batch onto the flights.
					var piece = earth.columns[id].split(amount)
					piece.loosen()
					_store().absorb(piece)
					earth._sync_column(id)
				else:
					earth._set_height(id, want)
					_legacy_carried += amount
			if cut > 0.0:
				if hole_depth_m == 0.0:
					holes += 1
				bored_m3 += cut
				earth.terrain_dirty = true
				earth.terrain_revision += 1
				floor_y = earth.surface_height(at)
				hole_depth_m = maxf(hole_depth_m, _collar_y - floor_y)
		# What the flights cannot hold spills off at the collar.
		_refresh_carried()
		if carried_m3 > FLIGHT_M3:
			_spoil(carried_m3 - FLIGHT_M3)
		# Whatever it is pushed in past the floor, the ground pushes back.
		var past := floor_y - at.y
		if past > 0.0:
			push_n = minf(past * PUSH_N_PER_M, PUSH_CAP_N)
			var stick: RigidBody3D = digger.stick
			var v := stick.linear_velocity.y
			var force := push_n - clampf(v, -2.0, 2.0) * 9000.0
			# Only when the tip is where the stick actually holds it. With
			# tip_override (a test seam) the tool is pinned somewhere else,
			# so the machine rising never relieves the push: the full 48 kN
			# stayed on the stick pin and rolled the excavator onto its back
			# (auger_smoke, phase 3, 88 degrees). The ground's answer is
			# still measured in push_n either way.
			if is_nan(tip_override.x):
				stick.apply_force(Vector3.UP * maxf(force, 0.0), pin() - stick.global_position)
	else:
		_refresh_carried()
		if carried_m3 > 0.0 and absf(rpm) > 20.0 and at.y > _collar_y + 0.05:
			# Clear of the hole and spinning: the flights fling their load.
			_spoil(minf(carried_m3, FLIGHT_M3 * delta * absf(rpm) / MAX_RPM * 1.5))

# The flights' load is a store the soil ledger counts: a container that
# catches nothing (it has no size), so the mass on the auger is never lost
# from the books while it rides up out of the hole.
var _store_id := -1
var _legacy_carried := 0.0

func _store():
	if _store_id < 0:
		_store_id = earth.register_container(self, Vector3.ZERO, Vector3.ZERO)
	return earth.containers[_store_id]["inventory"]

func _refresh_carried() -> void:
	carried_m3 = _store().volume() if earth.material_mechanics else _legacy_carried

# The columns the bore takes: those within reach of the axis, or at least
# the nearest one.
func _columns(at: Vector3) -> PackedInt32Array:
	var out := PackedInt32Array()
	var local: Vector3 = earth.to_local(at)
	var n: int = earth.N
	var cell: float = earth.CELL
	var gi: float = (local.x - earth.GRID_MIN.x) / cell
	var gj: float = (local.z - earth.GRID_MIN.y) / cell
	for j in range(floori(gj) - 1, floori(gj) + 3):
		for i in range(floori(gi) - 1, floori(gi) + 3):
			if i < 0 or j < 0 or i >= n or j >= n:
				continue
			var d: float = Vector2(earth.GRID_MIN.x + i * cell - local.x, earth.GRID_MIN.y + j * cell - local.z).length()
			if d <= REACH_M:
				out.append(j * n + i)
	if out.is_empty():
		var near: Vector2i = earth._index_from_world(at)
		out.append(near.y * n + near.x)
	return out

# Spoil is flung off the flights round the hole: loose soil thrown out from
# the collar, landing as the soil solver lands any dump, with clods to show
# it going. What the particle budget cannot take this tick stays on.
func _spoil(volume: float) -> void:
	if volume <= 0.0 or _hole.x == INF:
		return
	var centre := Vector3(_hole.x, _collar_y, _hole.y)
	_spin_phase += 2.3999632
	var out := Vector3(cos(_spin_phase), 0.0, sin(_spin_phase))
	var sent := 0.0
	if earth.material_mechanics:
		var batch = _store()
		sent = earth.release_soil(centre + out * SPOIL_OUT_M + Vector3.UP * 0.25,
			out * 1.6 + Vector3.UP * 0.8, minf(volume, batch.volume()), batch.kind(), batch)
	else:
		sent = earth.release_soil(centre + out * SPOIL_OUT_M + Vector3.UP * 0.25,
			out * 1.6 + Vector3.UP * 0.8, volume)
		_legacy_carried = maxf(0.0, _legacy_carried - sent)
	spoiled_m3 += sent
	_refresh_carried()
	for k in mini(int(sent * 600.0) + 1, 6):
		_throw(centre)

var _spin_phase := 0.0

func _drop_all() -> void:
	_refresh_carried()
	if carried_m3 > 0.0 and _hole.x != INF:
		_spoil(carried_m3)

func _show_load() -> void:
	var fill := clampf(carried_m3 / FLIGHT_M3, 0.0, 1.0)
	var count := roundi(fill * 43.0)
	for i in count:
		var t := 0.12 + 0.76 * fmod(float(i) * 0.61803399, 1.0)
		var angle := TAU * 4.0 * t
		var radius := 0.119 + 0.055 * fmod(float(i) * 0.75487767, 1.0)
		var size := 0.02 + 0.02 * fmod(float(i) * 0.4721, 1.0)
		_flight.set_instance_transform(i, Transform3D(Basis(Vector3.UP, float(i) * 0.71)
			.scaled(Vector3(size * 1.31, size * 0.64, size)),
			Vector3(cos(angle) * radius, -0.646 - 1.144 * t, -sin(angle) * radius)))
	_flight.visible_instance_count = count

func _throw(from: Vector3) -> void:
	if _clods.size() >= 240:
		return
	var a := _rng.randf_range(0.0, TAU)
	var out := Vector3(cos(a), 0.0, sin(a))
	_clods.append({"p": from + out * RADIUS_M + Vector3.UP * 0.2,
		"v": out * _rng.randf_range(1.0, 2.4) + Vector3.UP * _rng.randf_range(0.3, 1.2),
		"age": 0.0, "size": _rng.randf_range(0.03, 0.07), "axis": Vector3(0.7, _rng.randf(), 0.6).normalized()})

func _step_clods(delta: float) -> void:
	for i in range(_clods.size() - 1, -1, -1):
		var c: Dictionary = _clods[i]
		c["age"] = float(c["age"]) + delta
		if float(c["age"]) > 2.5:
			_clods.remove_at(i)
			continue
		var p: Vector3 = c["p"]
		var v: Vector3 = c["v"]
		v.y -= 9.81 * delta
		p += v * delta
		var ground: float = earth.surface_height(p) if earth.has_position(p) else -INF
		if p.y < ground:
			p.y = ground
			v = Vector3.ZERO
		c["p"] = p
		c["v"] = v
	for i in _clods.size():
		var c: Dictionary = _clods[i]
		var size: float = float(c["size"]) * (1.0 - smoothstep(2.0, 2.5, float(c["age"])))
		_fall.set_instance_transform(i, Transform3D(Basis(c["axis"], float(c["age"]) * 6.0)
			.scaled(Vector3.ONE * size), c["p"]))
	_fall.visible_instance_count = _clods.size()

func status() -> String:
	if not mounted:
		return ""
	return "Auger %s %d rpm  |  hole %.2f m  |  on flights %.0f L" % ["ON" if absf(rpm) > 1.0 else "off",
		roundi(rpm), hole_depth_m, carried_m3 * 1000.0]
