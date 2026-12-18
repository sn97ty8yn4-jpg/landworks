# The paddock gum (2026-12-18): a job of its own in the dug yard. Getting it
# out takes three things, in order:
#
#  1. Dig its roots out. Six lateral roots and a root plate hold it, each
#     sampled at four points below grade (the pack's anchor probes); a probe
#     is exposed when the soil surface is below it. The tree's anchorage
#     falls with every probe uncovered, and with every lateral root cut
#     through (a bucket worked against an exposed root wears through it).
#  2. Push it over. Every push a machine puts on the standing tree is read
#     from the contact impulses and turned into the overturning moment it
#     makes about the base. That moment is a leaky sum (TOPPLE_LEAK_S): only
#     a steady, sustained push counts, not a tap. Once it beats the anchorage
#     left, the tree goes over in one piece - the root plate and every root
#     still on it lift out of the ground with it, tearing up the soil over
#     them - and lies where it falls.
#  3. Break it up. On the ground, working a part (bucket blows, the grab's
#     squeeze) wears through the joint nearest the work; a joint worn through
#     comes apart there, the piece beyond it a body of its own with the
#     velocity the tree had at that point. The job is done when the butt,
#     the middle and the top of the trunk and the root plate are four
#     separate pieces.
#
# Everything is one frozen body standing (no cost to the tick loops), the
# pack's 18 meshes and 68 capsules moved between bodies as it comes apart:
# no replacement models, nothing duplicated.
extends Node3D

signal felled
signal part_detached(id: String)

const MODEL := "res://landworks/assets/gum/gum_tree.glb"
const MANIFEST := "res://landworks/assets/gum/tree_manifest.json"

# The pack's anchorage (N·m·s) scaled for the game's machines: with the
# roots buried, nothing on site can push it over; dug out, the excavator can.
const ANCHOR_SCALE := 8.0
# The push sum leaks away over this long: a push has to be kept up.
const TOPPLE_LEAK_S := 1.2
# A joint's strength (the pack's break_impulse_ns) times this is the work it
# takes to wear through, from machine contacts only.
const BREAK_SCALE := 30.0
# A root must be at least this exposed before the bucket can wear on it.
const ROOT_WORKABLE := 0.5
# A probe counts as exposed with the soil this far below it.
const PROBE_CLEAR_M := 0.05
const TRUNKS := ["trunk_butt", "trunk_mid", "trunk_top"]

var title := "PADDOCK GUM"
var job := true
var completed := false
var parts: Dictionary = {}
var kids: Dictionary = {}
var root_ids: Array = []
var root_resistance := 16000.0
var plate_resistance := 3200.0
# The body each part is in now.
var body_of: Dictionary = {}
var bodies: Array[RigidBody3D] = []
var exposure: Dictionary = {}
var severed: Dictionary = {}
var wear: Dictionary = {}
var uprooted := false
var push := 0.0
var push_dir := Vector3.ZERO
# height(x, z) of the soil; the sandbox gives it the earth.
var soil_height: Callable
var earth: Node
var _shapes: Dictionary = {}
var _meshes: Dictionary = {}
var _clock := 0.0
# Going over: the axis it turns about, and how long it has been going.
var _fall_axis := Vector3.ZERO
var _fall_s := -1.0
# The roots on the far side hinge it while the push that beat its hold
# carries on: a tipping moment of this many metres of its own weight, until
# it lies down (FALL_DONE_RAD) or gives up (FALL_MAX_S).
const FALL_LEVER_M := 6.0
const FALL_DONE_RAD := 1.25
const FALL_MAX_S := 10.0
# While it goes over, the roots and plate pass through the soil (they tear
# up through it; Jolt would otherwise wedge the far roots in the pit floor
# and hold it there): it hinges on the trunk's base. Once it is down each
# turns solid again as soon as it is out of the ground; checked this often.
var _passing: Array = []
var _pass_clock := 0.0
const PASS_CHECK_S := 0.25

func build(height: Callable, soil: Node = null) -> void:
	soil_height = height
	earth = soil
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	root_ids = data["root_ids"]
	root_resistance = float(data["root_torque_resistance_nms"])
	plate_resistance = float(data["root_plate_resistance_nms"])
	for p in data["parts"]:
		parts[str(p["id"])] = p
		kids[str(p["id"])] = []
	for id in parts:
		var parent = parts[id]["parent"]
		if parent != null:
			kids[str(parent)].append(id)
	var body := _new_body("Tree")
	body.freeze = true
	var scene: Node3D = load(MODEL).instantiate()
	for id in parts:
		var p: Dictionary = parts[id]
		var centre := _v(p["center_m"])
		var mesh: Node3D = scene.find_child(id, true, false)
		if mesh != null:
			var t := mesh.transform
			mesh.get_parent().remove_child(mesh)
			mesh.owner = null
			body.add_child(mesh)
			mesh.transform = t
			_meshes[id] = mesh
			if mesh is GeometryInstance3D:
				(mesh as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		_shapes[id] = []
		for cap in p["collision_capsules"]:
			var a := centre + _v(cap["a"])
			var b := centre + _v(cap["b"])
			var r := float(cap["radius"])
			var shape := CapsuleShape3D.new()
			shape.radius = r
			shape.height = a.distance_to(b) + 2.0 * r
			var node := CollisionShape3D.new()
			node.shape = shape
			var up := (b - a).normalized() if a.distance_to(b) > 0.001 else Vector3.UP
			var side := up.cross(Vector3.RIGHT if absf(up.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD).normalized()
			node.transform = Transform3D(Basis(side, up, side.cross(up)).orthonormalized(), (a + b) * 0.5)
			node.set_meta("tree_part", id)
			body.add_child(node)
			_shapes[id].append(node)
		body_of[id] = body
		exposure[id] = 0.0
	scene.free()
	_settle_mass(body)
	refresh_exposure()

static func _v(a) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

func _new_body(name_hint: String) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.name = name_hint
	body.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	body.collision_layer = 1
	body.collision_mask = 3
	body.can_sleep = true
	body.contact_monitor = false
	var wood := PhysicsMaterial.new()
	wood.friction = 0.8
	wood.rough = true
	body.physics_material_override = wood
	body.linear_damp = 0.1
	body.angular_damp = 0.6
	body.set_meta("tree_owner", self)
	add_child(body)
	bodies.append(body)
	return body

func parts_in(body: RigidBody3D) -> Array:
	var out: Array = []
	for id in parts:
		if body_of[id] == body:
			out.append(id)
	return out

# Mass and centre of mass from the parts a body holds.
func _settle_mass(body: RigidBody3D) -> void:
	var kg := 0.0
	var moment := Vector3.ZERO
	for id in parts_in(body):
		var m := float(parts[id]["mass_kg"])
		kg += m
		moment += _v(parts[id]["center_m"]) * m
	body.mass = maxf(kg, 1.0)
	body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	body.center_of_mass = moment / maxf(kg, 1.0)
	body.set_meta("tree_part_ids", parts_in(body))
	body.set_meta("mass_kg", kg)

# The base of the trunk in the world: the tree turns over about it.
func base() -> Vector3:
	return global_transform * Vector3(0, 0, 0)

# --- 1. the roots ---

func probes(id: String) -> Array:
	var out: Array = []
	for s in parts[id].get("anchor_samples_local_m", []):
		out.append(global_transform * _v(s))
	return out

func refresh_exposure() -> void:
	if uprooted or not soil_height.is_valid():
		return
	for id in root_ids + ["root_plate"]:
		var samples := probes(id)
		if samples.is_empty():
			continue
		var open := 0
		for p: Vector3 in samples:
			if float(soil_height.call(p.x, p.z)) < p.y - PROBE_CLEAR_M:
				open += 1
		exposure[id] = float(open) / float(samples.size())

# What still holds it, N·m·s at game scale.
func anchorage() -> float:
	var each := root_resistance / float(maxi(root_ids.size(), 1))
	var left := 0.0
	for id in root_ids:
		if not severed.has(id):
			left += each * (1.0 - float(exposure[id]))
	left += plate_resistance * (1.0 - float(exposure.get("root_plate", 0.0)))
	return left * ANCHOR_SCALE

func exposed_share() -> float:
	var total := 0.0
	var n := 0
	for id in root_ids + ["root_plate"]:
		total += 1.0 if severed.has(id) else float(exposure[id])
		n += 1
	return total / float(maxi(n, 1))

# --- contacts ---

# The part a world point is on, among the parts of one body.
func nearest_part(body: RigidBody3D, point: Vector3) -> String:
	var best := ""
	var d_best := INF
	for id in parts_in(body):
		for node: CollisionShape3D in _shapes[id]:
			var cap := node.shape as CapsuleShape3D
			var t := node.global_transform
			var half := maxf(cap.height * 0.5 - cap.radius, 0.0)
			var a := t * Vector3(0, -half, 0)
			var b := t * Vector3(0, half, 0)
			var q := Geometry3D.get_closest_point_to_segment(point, a, b)
			var d := q.distance_to(point) - cap.radius
			if d < d_best:
				d_best = d
				best = id
	return best

# A machine pressing on, or striking, a piece of the tree: `impulse` is what
# it put into the tree this tick (N·s), at `point`.
func contact(body: RigidBody3D, impulse: Vector3, point: Vector3) -> void:
	if not is_instance_valid(body) or impulse.length() < 1.0:
		return
	if not uprooted and body_of.get("trunk_butt") == body:
		var id := nearest_part(body, point)
		if id in root_ids and not severed.has(id) and float(exposure[id]) >= ROOT_WORKABLE:
			_wear(id, impulse.length())
			return
		# The overturning moment about the base, horizontal axes only.
		var arm := point - base()
		var moment := arm.cross(impulse)
		push += Vector2(moment.x, moment.z).length()
		push_dir += Vector3(impulse.x, 0.0, impulse.z)
		return
	if body.freeze and not uprooted:
		# A cut root left in the ground.
		var root_id := nearest_part(body, point)
		if root_id != "" and float(exposure.get(root_id, 0.0)) >= ROOT_WORKABLE:
			body.freeze = false
		return
	# On the ground: the joint nearest the work wears.
	var joint := nearest_joint(body, point)
	if joint != "":
		_wear(joint, impulse.length())

# A machine working the tree: `ns` is the effort it put through the touch
# this tick (force x time, from its hydraulics and tracks - see the
# sandbox's _gum_contacts), pushing along `dir`, at `point`. Contact
# impulses against a frozen body say little about a steady press; this is
# what the machine is actually doing.
func work(body: RigidBody3D, point: Vector3, dir: Vector3, ns: float) -> void:
	if not is_instance_valid(body) or ns <= 0.0:
		return
	var flat := Vector3(dir.x, 0.0, dir.z)
	flat = flat.normalized() if flat.length() > 0.001 else Vector3.ZERO
	contact(body, flat * ns if flat != Vector3.ZERO else Vector3(0, -ns, 0), point)

# A joint is where a part meets its parent; the nearest one in this body
# whose parent is in the same body.
func nearest_joint(body: RigidBody3D, point: Vector3) -> String:
	var best := ""
	var d_best := INF
	var t := body.global_transform
	for id in parts_in(body):
		var parent = parts[id]["parent"]
		if parent == null or body_of[str(parent)] != body:
			continue
		# Every body keeps the tree's own frame (each split copies its
		# parent's transform), so the manifest's joint is in body space.
		var at := t * _v(parts[id]["connection_world_m"])
		var d := at.distance_to(point)
		if d < d_best:
			d_best = d
			best = id
	return best if d_best < 3.0 else ""

func _wear(id: String, ns: float) -> void:
	wear[id] = float(wear.get(id, 0.0)) + ns
	if float(wear[id]) >= float(parts[id]["break_impulse_ns"]) * BREAK_SCALE:
		detach(id)

func wear_share(id: String) -> float:
	return clampf(float(wear.get(id, 0.0)) / (float(parts[id]["break_impulse_ns"]) * BREAK_SCALE), 0.0, 1.0)

# --- coming apart ---

func _subtree(id: String, body: RigidBody3D) -> Array:
	var out: Array = [id]
	var k := 0
	while k < out.size():
		for c in kids[out[k]]:
			if body_of[c] == body:
				out.append(c)
		k += 1
	return out

# The part and everything beyond it in its body become a body of their own.
func detach(id: String) -> RigidBody3D:
	var old: RigidBody3D = body_of[id]
	var parent = parts[id]["parent"]
	if parent == null or body_of[str(parent)] != old:
		return null
	var moving := _subtree(id, old)
	var piece := _new_body("Tree_" + id)
	piece.global_transform = old.global_transform
	for p in moving:
		for node: CollisionShape3D in _shapes[p]:
			var t := node.transform
			old.remove_child(node)
			piece.add_child(node)
			node.transform = t
		if _meshes.has(p):
			var m: Node3D = _meshes[p]
			var t := m.transform
			old.remove_child(m)
			piece.add_child(m)
			m.transform = t
		body_of[p] = piece
	_settle_mass(old)
	_settle_mass(piece)
	wear.erase(id)
	if id in root_ids:
		severed[id] = true
	if old.freeze and not uprooted:
		# A root cut while the tree stands stays where it is in the ground.
		piece.freeze = true
	else:
		piece.freeze = false
		var com_old: Vector3 = old.global_transform * old.center_of_mass
		var com_new: Vector3 = piece.global_transform * piece.center_of_mass
		piece.linear_velocity = old.linear_velocity + old.angular_velocity.cross(com_new - com_old)
		piece.angular_velocity = old.angular_velocity
		# Neighbouring capsules overlap at the cut: kept apart a moment.
		piece.add_collision_exception_with(old)
		get_tree().create_timer(0.4, true, true).timeout.connect(func():
			if is_instance_valid(piece) and is_instance_valid(old):
				piece.remove_collision_exception_with(old))
	part_detached.emit(id)
	_check_done()
	return piece

# --- 2. over it goes ---

func refresh(delta: float) -> void:
	_clock += delta
	if _fall_s >= 0.0:
		_tip(delta)
	if not _passing.is_empty():
		_pass_clock += delta
		if _pass_clock > PASS_CHECK_S:
			_pass_clock = 0.0
			_let_through(false)
	if not uprooted:
		push *= exp(-delta / TOPPLE_LEAK_S)
		push_dir *= exp(-delta / TOPPLE_LEAK_S)
		if _clock > 0.5:
			_clock = 0.0
			refresh_exposure()
			# A cut root uncovered enough can be lifted out.
			for id in severed:
				var b: RigidBody3D = body_of[id]
				if b.freeze and float(exposure[id]) >= 0.75:
					b.freeze = false
		if push > anchorage() and push > 1.0:
			fell(push_dir)

func fell(direction: Vector3) -> void:
	if uprooted:
		return
	uprooted = true
	var body: RigidBody3D = body_of["trunk_butt"]
	var dir := Vector3(direction.x, 0.0, direction.z)
	dir = dir.normalized() if dir.length() > 0.001 else Vector3.RIGHT
	# The root plate tears up the soil still over it, heaved the way it
	# goes: moved, not lost (the earth's own displacement, which conserves
	# volume).
	if earth != null and earth.has_method("displace_surface_sweep"):
		for id in root_ids + ["root_plate"]:
			if body_of[id] != body:
				continue
			for p: Vector3 in probes(id):
				if float(soil_height.call(p.x, p.z)) >= p.y - PROBE_CLEAR_M:
					var low := Vector3(p.x, p.y - 0.15, p.z)
					earth.displace_surface_sweep(low - dir * 0.4, low + dir * 1.2, 0.9, 1.5)
	_let_through(true)
	body.freeze = false
	# Started over the way it was pushed; its own weight does the rest.
	var axis := Vector3.UP.cross(dir).normalized()
	body.angular_velocity = axis * 0.25
	body.sleeping = false
	_fall_axis = axis
	_fall_s = 0.0
	felled.emit()

# A root or plate shape is in the ground while either end of it is.
func _in_ground(node: CollisionShape3D) -> bool:
	var cap := node.shape as CapsuleShape3D
	var gt := node.global_transform
	var half := maxf(cap.height * 0.5 - cap.radius, 0.0)
	for end in [gt.origin + gt.basis.y.normalized() * half, gt.origin - gt.basis.y.normalized() * half]:
		if end.y - cap.radius < float(soil_height.call(end.x, end.z)):
			return true
	return false

# `start`: the roots and plate going over with the tree stop colliding.
# Otherwise, once it is down: those out of the ground collide again.
func _let_through(start: bool) -> void:
	if start:
		for id in root_ids + ["root_plate"]:
			if body_of[id] != body_of["trunk_butt"]:
				continue
			for node in _shapes[id]:
				if is_instance_valid(node) and not node.disabled:
					node.disabled = true
					_passing.append(node)
		return
	if _fall_s >= 0.0:
		return
	for node in _passing.duplicate():
		if not is_instance_valid(node):
			_passing.erase(node)
		elif not _in_ground(node):
			node.disabled = false
			_passing.erase(node)

func _tip(delta: float) -> void:
	var body: RigidBody3D = body_of["trunk_butt"]
	_fall_s += delta
	var tilt := acos(clampf(body.global_basis.y.dot(Vector3.UP), -1.0, 1.0))
	if tilt > FALL_DONE_RAD or _fall_s > FALL_MAX_S or not is_instance_valid(body):
		_fall_s = -1.0
		return
	# No faster than a tree goes over: the push only starts it.
	if body.angular_velocity.dot(_fall_axis) < 0.9:
		body.apply_torque(_fall_axis * body.mass * 9.81 * FALL_LEVER_M)

# --- 3. done ---

func _check_done() -> void:
	if completed or not uprooted:
		return
	var seen := {}
	for id in TRUNKS + ["root_plate"]:
		seen[body_of[id]] = true
	if seen.size() == 4:
		completed = true

func trunk_cuts() -> int:
	var n := 0
	if body_of["trunk_butt"] != body_of["root_plate"]:
		n += 1
	if body_of["trunk_mid"] != body_of["trunk_butt"]:
		n += 1
	if body_of["trunk_top"] != body_of["trunk_mid"]:
		n += 1
	return n

func stage() -> String:
	if completed:
		return "done"
	if uprooted:
		return "break"
	if push > 0.05 * anchorage() or exposed_share() > 0.6:
		return "push"
	return "dig"

func hud_text() -> String:
	match stage():
		"dig":
			return "%s: dig the roots out - %d%% exposed, %d of %d roots cut" % [
				title, roundi(exposed_share() * 100.0), severed.size(), root_ids.size()]
		"push":
			return "%s: push it over - %d%% of the hold beaten (roots %d%% out)" % [
				title, roundi(clampf(push / maxf(anchorage(), 1.0), 0.0, 1.0) * 100.0),
				roundi(exposed_share() * 100.0)]
		"break":
			return "%s: down - break the trunk up, %d of 3 cuts" % [title, trunk_cuts()]
	return "%s: cleared - job done" % title

func short_text() -> String:
	match stage():
		"dig":
			return "Gum: roots %d%% out" % roundi(exposed_share() * 100.0)
		"push":
			return "Gum: push %d%%" % roundi(clampf(push / maxf(anchorage(), 1.0), 0.0, 1.0) * 100.0)
		"break":
			return "Gum: trunk %d/3 cut" % trunk_cuts()
	return "Gum done"

# --- the site save ---

func record() -> Dictionary:
	var groups: Array = []
	for body in bodies:
		if not is_instance_valid(body) or parts_in(body).is_empty():
			continue
		var t := body.global_transform
		groups.append({"parts": parts_in(body), "frozen": body.freeze,
			"xform": [t.basis.x, t.basis.y, t.basis.z, t.origin].map(func(v): return [v.x, v.y, v.z])})
	return {"uprooted": uprooted, "completed": completed, "severed": severed.keys(),
		"wear": wear, "groups": groups}

func restore(r: Dictionary) -> void:
	if r.is_empty():
		return
	uprooted = bool(r.get("uprooted", false))
	wear = r.get("wear", {})
	var groups: Array = r.get("groups", [])
	# Split along the saved groups: each group's part nearest the root.
	for g in groups:
		var ids: Array = g["parts"]
		var top := ""
		for id in ids:
			var parent = parts[id]["parent"]
			if parent == null or not str(parent) in ids:
				top = id
		if top != "" and parts[top]["parent"] != null:
			var old: RigidBody3D = body_of[top]
			if old != null and body_of[str(parts[top]["parent"])] == old:
				detach(top)
	for id in r.get("severed", []):
		severed[str(id)] = true
	for g in groups:
		var ids: Array = g["parts"]
		if ids.is_empty():
			continue
		var body: RigidBody3D = body_of[str(ids[0])]
		var x: Array = g["xform"]
		body.global_transform = Transform3D(Basis(_v(x[0]), _v(x[1]), _v(x[2])), _v(x[3]))
		body.freeze = bool(g.get("frozen", false))
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
	# Roots left in the ground where it lay stay passing through it.
	if uprooted:
		for id in root_ids + ["root_plate"]:
			if body_of[id].freeze:
				continue
			for node in _shapes[id]:
				if is_instance_valid(node) and not node.disabled and _in_ground(node):
					node.disabled = true
					_passing.append(node)
	completed = bool(r.get("completed", false))
	_check_done()
