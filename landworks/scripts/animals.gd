# Cattle and kangaroos in the paddocks.
#
# Cattle keep to their paddock and to each other. A herd grazes a patch
# together, head down, drifting, none far from the rest; then the lead cow
# walks off to fresh grass and the others string out behind her, each
# following the one ahead; they go down to the creek to drink together and
# stand along the shallows, bunch up and turn their tails to the rain, and
# amble off - or trot, if it comes on quickly - from a machine that comes
# too close. They cannot walk through a fence or a shut gate
# (countryside.fence_hit): they turn along it instead.
# Eastern greys sit up and watch, graze on all fours, and when a machine
# gets near they bound away, clearing the fences as they go, and stop a
# safe way off to look back.
#
# None of them is a physics body. They walk on the ground (the soil itself
# inside the world, the painted country outside it), stay out of deep
# water and away from the buildings, and are kept clear of the machines
# rather than hit by them - so nothing about the machines' physics changes.
extends Node3D

const COUNTRY = preload("res://landworks/scripts/countryside.gd")
const MODELS = preload("res://landworks/scripts/model_library.gd")
const RIG = preload("res://landworks/scripts/livestock_rig.gd")
const POULTRY = preload("res://landworks/scripts/poultry.gd")

# Paddocks in world space, x0, z0, x1, z1, each inside one fenced paddock
# (countryside.gd): the yard fence is at |x| = 48 and z = 52.5, the world's
# edge fence at x = +/-69.4 and z = 69.6, the lanes run out at x = 0
# (south) and z = 15 (west).
#   0  the strip between the yard and the south edge, the farm track through
#      it from the yard's gate to the south gateway; the creek's foot.
#   1  between the yard's east fence and the east edge: the creek.
#   2  out past the south-west corner, round to x = -105 and z = 96.5.
#   3  out west, north of the west lane, between x = -153 and -105.
const HERDS := [
	{"kind": "cattle", "count": 9, "paddock": [-68.6, 53.3, 68.6, 68.8], "coat": "angus"},
	{"kind": "cattle", "count": 8, "paddock": [48.8, -68.4, 68.6, 51.7], "coat": "hereford"},
	{"kind": "cattle", "count": 7, "paddock": [-104.2, 53.3, -70.4, 95.7], "coat": "murray"},
	{"kind": "cattle", "count": 6, "paddock": [-152.2, -71.2, -105.8, 10.8], "coat": "angus"},
]
const COATS := {
	"hereford": [Color("#7b3a20"), Color("#f1ead8")],
	"angus": [Color("#1f1c1b"), Color("#2a2624")],
	"murray": [Color("#9b958c"), Color("#b5ada1")],
}
const ROO_COAT := [Color("#8b8073"), Color("#cfc3b0")]
const CATTLE_FLEE_M := 9.0
const ROO_FLEE_M := 20.0
# The deepest water each will walk into.
const CATTLE_WADE_M := 0.32
const ROO_WADE_M := 0.12
# How close a beast's middle comes to a fence.
const CATTLE_BODY_M := 0.6
# A herd grazes within about this of its middle; one further out walks back.
const HERD_LOOSE_M := 12.0
# How far behind the one ahead a follower walks.
const FOLLOW_GAP_M := 2.6

var earth: Node3D
var water: Node3D
var countryside: Node3D
var watch: Array = []
var weather: Node3D
var herd: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()
var rain := 0.0
var _mats := {}
var _herd_centre: Dictionary = {}
# One entry a herd: what it is doing together (see _herd_think).
var herds: Array[Dictionary] = []
# The farm's chickens (poultry.gd), round the homestead and the hay barn.
var poultry: Node3D
var _frame := 0

# Bumping into the stock. A machine is solid to them: a beast it drives into
# is pushed clear and bolts, and the machine takes the momentum of what it
# moved - a cow is felt, a hen is not. A cow it pins against a fence holds
# it back hard. Tested against the collision shapes of every body of each
# watched machine (the excavator's tracks, house, boom, bucket and blade),
# as boxes in the body's own frame.
const CATTLE_KG := 550.0
const HEN_KG := 2.2
# Sampled at these heights above the ground: a cow's legs and belly and its
# back; a hen's middle.
const CATTLE_HEIGHTS := [0.45, 1.05]
const HEN_HEIGHTS := [0.22]
var _bodies: Array = []
var _bodies_at := -1.0
var _footprints := {}
# How many times a machine has bumped into the stock (for the tests).
var bumps := 0
# A machine has run into a beast: the body that hit it, its speed into the
# beast at the touch (m/s) and the beast's weight. The sandbox scores it as
# damage to the vehicle.
signal beast_hit(body: RigidBody3D, speed: float, kg: float)

func _ready() -> void:
	rng.seed = 4407
	var id := 0
	for group in HERDS:
		var bounds := Rect2(group["paddock"][0], group["paddock"][1],
			group["paddock"][2] - group["paddock"][0], group["paddock"][3] - group["paddock"][1])
		var centre := bounds.position + bounds.size * Vector2(rng.randf_range(0.3, 0.7), rng.randf_range(0.3, 0.7))
		for tries in 12:
			if _walkable(centre, group["kind"]):
				break
			centre = bounds.position + bounds.size * Vector2(rng.randf_range(0.2, 0.8), rng.randf_range(0.2, 0.8))
		var mob := {"id": id, "bounds": bounds, "mode": "graze", "spot": centre,
			"timer": rng.randf_range(20.0, 60.0), "thirst": rng.randf_range(40.0, 240.0),
			"members": [], "leader": null}
		herds.append(mob)
		for n in int(group["count"]):
			var at := _clamp_in(centre + Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6)), bounds)
			for tries in 12:
				if _walkable(at, group["kind"]):
					break
				at = _clamp_in(centre + Vector2(rng.randf_range(-12, 12), rng.randf_range(-12, 12)), bounds)
			var animal := {"kind": group["kind"], "herd": id, "bounds": bounds,
				"pos": at, "heading": rng.randf() * TAU, "speed": 0.0, "state": "graze",
				"timer": rng.randf_range(1.0, 12.0), "phase": rng.randf() * TAU,
				"goal": at, "scare": 0.0, "thirst": rng.randf_range(30.0, 240.0),
				"offset": rng.randf_range(-0.9, 0.9)}
			if group["kind"] == "cattle":
				if not _model_animal(animal, _cattle_slot(str(group["coat"]))):
					_make_cow(animal, COATS[group["coat"]])
			else:
				if not _model_animal(animal, "kangaroo"):
					_make_roo(animal)
			herd.append(animal)
			mob["members"].append(animal)
		mob["leader"] = mob["members"][0] if not mob["members"].is_empty() else null
		id += 1
	poultry = POULTRY.new()
	poultry.name = "Poultry"
	poultry.animals = self
	poultry.paddock = herds[0]["bounds"] if not herds.is_empty() else Rect2()
	add_child(poultry)
	print("LANDWORKS_ANIMALS cattle=", count_of("cattle"), " kangaroos=", count_of("roo"),
		" chickens=", poultry.birds.size(), " rigged_cattle=", _rigged_count())

func _rigged_count() -> int:
	var n := 0
	for animal in herd:
		if animal.has("rig"):
			n += 1
	return n

func count_of(kind: String) -> int:
	var n := 0
	for animal in herd:
		if animal["kind"] == kind:
			n += 1
	return n

# Every rigid body of every watched machine that collides with anything:
# each watched body, the bodies under it, and the other bodies of the
# machine it is part of (its parent's, unless that parent is the world).
# Refreshed every couple of seconds, as machines come and go.
func machine_bodies() -> Array:
	var now := Time.get_ticks_msec() * 0.001
	if now - _bodies_at < 2.0:
		return _bodies
	_bodies_at = now
	_bodies.clear()
	var world := get_parent()
	for body in watch:
		if not is_instance_valid(body):
			continue
		var found: Array = [body]
		found.append_array((body as Node).find_children("*", "RigidBody3D", true, false))
		var machine: Node = (body as Node).get_parent()
		if machine != null and machine != world:
			found.append_array(machine.find_children("*", "RigidBody3D", true, false))
		for b in found:
			if b is RigidBody3D and not b in _bodies and (b as RigidBody3D).collision_layer != 0:
				_bodies.append(b)
	return _bodies

# A body's own collision shapes as one box in its own frame (only the shapes
# that belong to it, not to bodies under it), and how far its corners reach.
func _footprint(body: RigidBody3D) -> Array:
	var key := body.get_instance_id()
	if _footprints.has(key):
		return _footprints[key]
	var box := AABB()
	var any := false
	var inverse := body.global_transform.affine_inverse()
	for node in body.find_children("*", "CollisionShape3D", true, false):
		var shape_node := node as CollisionShape3D
		if shape_node.shape == null or shape_node.disabled:
			continue
		var owner_body: Node = shape_node.get_parent()
		while owner_body != null and not owner_body is CollisionObject3D:
			owner_body = owner_body.get_parent()
		if owner_body != body:
			continue
		var own := _shape_box(shape_node.shape)
		if own.size == Vector3.ZERO:
			continue
		var part: AABB = (inverse * shape_node.global_transform) * own
		box = part if not any else box.merge(part)
		any = true
	var out: Array = [box, box.get_longest_axis_size() * 0.9 + 2.0] if any else []
	_footprints[key] = out
	return out

# A shape's bounds in its own frame, read from its sizes rather than by
# building a debug mesh for every machine shape.
static func _shape_box(shape: Shape3D) -> AABB:
	if shape is BoxShape3D:
		var size: Vector3 = (shape as BoxShape3D).size
		return AABB(-size * 0.5, size)
	if shape is CylinderShape3D:
		var cyl := shape as CylinderShape3D
		return AABB(Vector3(-cyl.radius, -cyl.height * 0.5, -cyl.radius), Vector3(cyl.radius * 2.0, cyl.height, cyl.radius * 2.0))
	if shape is CapsuleShape3D:
		var cap := shape as CapsuleShape3D
		return AABB(Vector3(-cap.radius, -cap.height * 0.5, -cap.radius), Vector3(cap.radius * 2.0, cap.height, cap.radius * 2.0))
	if shape is SphereShape3D:
		var r := (shape as SphereShape3D).radius
		return AABB(Vector3(-r, -r, -r), Vector3(r, r, r) * 2.0)
	var points := PackedVector3Array()
	if shape is ConvexPolygonShape3D:
		points = (shape as ConvexPolygonShape3D).points
	elif shape is ConcavePolygonShape3D:
		points = (shape as ConcavePolygonShape3D).get_faces()
	if points.is_empty():
		return AABB()
	var out := AABB(points[0], Vector3.ZERO)
	for p in points:
		out = out.expand(p)
	return out

# Pushes a beast out of any machine it overlaps, and gives the machine the
# momentum it took to move it. True if it was touched.
func shove(subject: Dictionary, radius: float, heights: Array, kg: float, fenced: bool) -> bool:
	var pos: Vector2 = subject["pos"]
	var touched := false
	for b in machine_bodies():
		# A body freed since the list was made (a load let go, a machine
		# rebuilt) is passed over until the list is next refreshed.
		if not is_instance_valid(b):
			continue
		var body := b as RigidBody3D
		if body.freeze:
			continue
		var print_of := _footprint(body)
		if print_of.is_empty():
			continue
		var centre := Vector2(body.global_position.x, body.global_position.z)
		if centre.distance_to(pos) > float(print_of[1]) + radius:
			continue
		var box: AABB = print_of[0]
		var inverse := body.global_transform.affine_inverse()
		var g := ground(pos)
		for h in heights:
			var at := Vector3(pos.x, g + float(h), pos.y)
			var local := inverse * at
			if local.y < box.position.y or local.y > box.end.y:
				continue
			var lo := box.position - Vector3(radius, 0.0, radius)
			var hi := box.end + Vector3(radius, 0.0, radius)
			if local.x <= lo.x or local.x >= hi.x or local.z <= lo.z or local.z >= hi.z:
				continue
			# Out the nearest side, across the ground.
			var exits := [[local.x - lo.x, Vector3(-1, 0, 0)], [hi.x - local.x, Vector3(1, 0, 0)],
				[local.z - lo.z, Vector3(0, 0, -1)], [hi.z - local.z, Vector3(0, 0, 1)]]
			exits.sort_custom(func(p, q): return float(p[0]) < float(q[0]))
			var out3: Vector3 = body.global_transform.basis.orthonormalized() * Vector3(exits[0][1])
			var out := Vector2(out3.x, out3.z)
			if out.length() < 0.2:
				out = (pos - centre).normalized() if pos != centre else Vector2(1, 0)
			out = out.normalized()
			var clear := pos + out * (float(exits[0][0]) + 0.03)
			var pinned: bool = fenced and countryside != null and countryside.fence_hit(pos, clear, CATTLE_BODY_M) != Vector2.ZERO
			if not pinned:
				pos = clear
				subject["pos"] = pos
			# The machine's speed into the beast at the touch.
			var arm := at - body.global_position
			var v := body.linear_velocity + body.angular_velocity.cross(arm)
			var dir := Vector3(out.x, 0.0, out.y)
			var into := v.dot(dir)
			if into > 0.0:
				# The first touch costs the machine the momentum it gives the
				# beast; pushed on after that it only drags its hooves
				# (a grip of about 0.6 of its weight). Held by a fence it
				# stands its ground, and the machine is all but stopped.
				var now := Time.get_ticks_msec() * 0.001
				var fresh := now - float(subject.get("shoved_at", -9.0)) > 0.6
				subject["shoved_at"] = now
				var impulse := kg * into if fresh else kg * 9.81 * 0.6 * get_process_delta_time()
				if fresh:
					beast_hit.emit(body, into, kg)
				if pinned:
					impulse = minf(body.mass, kg * 6.0) * into
				body.apply_impulse(-dir * impulse, arm)
			touched = true
			break
	if touched:
		bumps += 1
	return touched

func ground(at: Vector2) -> float:
	return countryside.ground(at.x, at.y) if countryside != null else 0.0

func _water_depth(at: Vector2) -> float:
	if water == null:
		return 0.0
	return water.depth_at(Vector3(at.x, 0, at.y))

func _walkable(at: Vector2, kind: String) -> bool:
	if countryside != null:
		for spot in countryside.keep_clear:
			# The lanes are fenced; the buildings are not walked into.
			if spot.size() == 2 and at.distance_to(spot[0]) < float(spot[1]) + 1.0:
				return false
		# Out past the world there is no water to measure: the river and the
		# creek's drawn bed are kept out of instead.
		if not COUNTRY.in_grid(at.x, at.y) and (COUNTRY.river_distance(at.x, at.y) < COUNTRY.RIVER_HALF_M + 3.0
				or COUNTRY.creek_clearance(at.x, at.y) < 0.5):
			return false
	var limit := CATTLE_WADE_M if kind == "cattle" else ROO_WADE_M
	return _water_depth(at) <= limit

func _process(delta: float) -> void:
	step(minf(delta, 0.1))

func step(delta: float) -> void:
	if weather != null:
		rain = weather.rain
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var eye: Vector3 = camera.global_position if camera != null else Vector3.ZERO
	# Where each herd is, for keeping together.
	_herd_centre.clear()
	var counts := {}
	for animal in herd:
		var key: int = animal["herd"]
		_herd_centre[key] = _herd_centre.get(key, Vector2.ZERO) + Vector2(animal["pos"])
		counts[key] = int(counts.get(key, 0)) + 1
	for key in _herd_centre:
		_herd_centre[key] /= float(counts[key])
	for mob in herds:
		_herd_think(mob, delta)
	# Where the cattle stand, so a gate does not swing shut on one.
	if countryside != null:
		var standing: Array = []
		for animal in herd:
			if animal["kind"] == "cattle":
				standing.append(animal["pos"])
		countryside.crowd = standing
	var threats: Array = []
	for body in watch:
		if is_instance_valid(body):
			var b: Node3D = body
			var v := Vector3.ZERO
			if b is RigidBody3D:
				v = (b as RigidBody3D).linear_velocity
			threats.append([Vector2(b.global_position.x, b.global_position.z), Vector2(v.x, v.z).length()])
	# Machines are solid to them, checked every frame for every beast.
	for animal in herd:
		if shove(animal, CATTLE_BODY_M, CATTLE_HEIGHTS, CATTLE_KG, animal["kind"] == "cattle"):
			animal["scare"] = 1.0
			animal["speed"] = 0.0
	# Each animal thinks and moves every third frame, with the time it
	# missed; one far from the camera, every tenth. Only near ones are
	# posed every frame.
	_frame += 1
	var index := 0
	for animal in herd:
		index += 1
		animal["owed"] = float(animal.get("owed", 0.0)) + delta
		var far := eye.distance_to(Vector3(animal["pos"].x, eye.y, animal["pos"].y)) > 120.0
		var every := 10 if far else 3
		if (_frame + index) % every != 0:
			continue
		var owed: float = minf(float(animal["owed"]), 0.5)
		animal["owed"] = 0.0
		_think(animal, owed, threats)
		_move(animal, owed)
		_pose(animal, owed, far)
	_advance_clips(delta, camera, eye)

# The skeletons are posed by hand, at a rate set by distance.
#
# Thirty AnimationPlayers each posing a full skeleton every frame cost about
# 9 ms a frame, most of it on cattle the width of a paddock away. Near ones
# still move every frame; further out a pose every few frames, with the time
# missed added on, is indistinguishable; off screen it hardly matters.
func _advance_clips(delta: float, camera: Camera3D, eye: Vector3) -> void:
	var index := 0
	for animal in herd:
		index += 1
		var p: AnimationPlayer = animal.get("player")
		if p == null and not animal.has("rig"):
			continue
		if p != null and p.callback_mode_process != AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL:
			p.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		animal["anim_owed"] = float(animal.get("anim_owed", 0.0)) + delta
		var at := Vector3(animal["pos"].x, eye.y, animal["pos"].y)
		var away := eye.distance_to(at)
		var every := 1
		if camera != null and not camera.is_position_in_frustum(at):
			every = 10
		elif away > 90.0:
			every = 5
		elif away > 35.0:
			every = 2
		if (_frame + index) % every != 0:
			continue
		var owed: float = minf(float(animal["anim_owed"]), 0.5)
		animal["anim_owed"] = 0.0
		if p != null:
			p.advance(owed)
			continue
		# The livestock pack's cow: its bones turned by livestock_rig.gd. It
		# looks at what it is watching.
		var look := 0.0
		if animal.has("threat_at"):
			var to: Vector2 = Vector2(animal["threat_at"]) - Vector2(animal["pos"])
			look = wrapf(atan2(to.x, to.y) - float(animal["heading"]), -PI, PI)
		RIG.pose_cow(animal["rig"], owed, animal["state"], animal["speed"], float(animal.get("scale", 1.0)), look,
			float(animal.get("turn", 0.0)))

func _think(animal: Dictionary, delta: float, threats: Array) -> void:
	var pos: Vector2 = animal["pos"]
	var cattle: bool = animal["kind"] == "cattle"
	var reach := CATTLE_FLEE_M if cattle else ROO_FLEE_M
	var away := Vector2.ZERO
	var nearest := INF
	for threat in threats:
		var gap: Vector2 = pos - Vector2(threat[0])
		var d := gap.length()
		var scare_at: float = reach + float(threat[1]) * (4.0 if cattle else 6.0)
		if d < scare_at:
			away += gap.normalized() * (scare_at - d) / scare_at
			if d < nearest:
				animal["threat_at"] = threat[0]
			nearest = minf(nearest, d)
			# Far too close: stepped out of the way at once, never run into
			# - though not through a fence.
			if d < 2.6:
				var aside := pos + gap.normalized() * (2.6 - d)
				if not cattle or countryside == null or countryside.fence_hit(pos, aside, CATTLE_BODY_M) == Vector2.ZERO:
					animal["pos"] = aside
	if away != Vector2.ZERO:
		animal["scare"] = 1.0
		animal["state"] = "flee"
		animal["goal"] = pos + away.normalized() * (14.0 if cattle else 30.0)
		animal["timer"] = 2.0
	else:
		animal["scare"] = maxf(0.0, float(animal["scare"]) - delta * 0.3)
	animal["timer"] = float(animal["timer"]) - delta
	animal["thirst"] = float(animal["thirst"]) - delta
	var state: String = animal["state"]
	if state == "flee" and float(animal["timer"]) <= 0.0:
		# Stop and look back.
		animal["state"] = "watch"
		animal["timer"] = rng.randf_range(4.0, 9.0)
	elif state != "flee" and float(animal["timer"]) <= 0.0:
		_choose(animal)
	elif state == "drink" and pos.distance_to(animal["goal"]) < 0.8:
		animal["state"] = "drinking"
		# The herd says when they have all had enough (_herd_think).
		animal["timer"] = 999.0 if cattle else rng.randf_range(15.0, 35.0)
		animal["thirst"] = rng.randf_range(120.0, 300.0)
	elif state == "follow":
		var mob: Dictionary = herds[animal["herd"]]
		if mob["mode"] != "move" or pos.distance_to(mob["spot"]) < 4.0:
			_choose(animal)
		else:
			animal["goal"] = _follow_point(animal, mob)

# --- the herd -------------------------------------------------------------

# What a herd does together. It grazes a patch for a minute or two, then
# the lead cow sets off for fresh grass a little way off and the rest
# follow; when it is thirsty it goes down to the water together; in the
# rain it bunches up. Each beast then chooses what to do by what its herd
# is doing (_choose_cattle), the lead one first and the rest in turn.
func _herd_think(mob: Dictionary, delta: float) -> void:
	if mob["leader"] == null:
		return
	var leader: Dictionary = mob["leader"]
	var bounds: Rect2 = mob["bounds"]
	var centre: Vector2 = _herd_centre.get(mob["id"], Vector2(leader["pos"]))
	mob["timer"] = float(mob["timer"]) - delta
	mob["thirst"] = float(mob["thirst"]) - delta
	var timer: float = mob["timer"]
	var mode: String = mob["mode"]
	if rain > 0.3 and (mode == "graze" or mode == "move"):
		_herd_to(mob, "huddle", centre, rng.randf_range(20.0, 40.0))
		return
	match mode:
		"graze":
			if float(mob["thirst"]) <= 0.0:
				var edge := _waters_edge(centre, bounds)
				if edge != Vector2.INF:
					# Each to its own place along the bank, near the rest.
					for animal in mob["members"]:
						var near := edge + Vector2(0.0, rng.randf_range(-7.0, 7.0))
						var spot := _waters_edge(near, bounds)
						animal["drink_at"] = spot if spot != Vector2.INF else edge
					_herd_to(mob, "drink", edge, 120.0)
					return
				mob["thirst"] = rng.randf_range(200.0, 300.0)
			if timer <= 0.0:
				_herd_to(mob, "move", _fresh_grass(mob, centre), 90.0)
		"move":
			if Vector2(leader["pos"]).distance_to(mob["spot"]) < 2.5 or timer <= 0.0:
				_herd_to(mob, "graze", leader["pos"], rng.randf_range(45.0, 110.0))
		"drink":
			var there := 0
			for animal in mob["members"]:
				if animal["state"] == "drinking":
					there += 1
			if there * 2 >= mob["members"].size() or timer <= 0.0:
				mob["mode"] = "drinking"
				mob["timer"] = rng.randf_range(25.0, 45.0)
		"drinking":
			if timer <= 0.0:
				mob["thirst"] = rng.randf_range(240.0, 480.0)
				_herd_to(mob, "graze", centre, rng.randf_range(20.0, 50.0))
		"huddle":
			if timer <= 0.0:
				if rain > 0.3:
					mob["timer"] = rng.randf_range(15.0, 30.0)
				else:
					_herd_to(mob, "graze", centre, rng.randf_range(20.0, 50.0))

# The herd takes up something new: the lead cow at once, the rest over the
# next few seconds, as cattle do.
func _herd_to(mob: Dictionary, mode: String, spot: Vector2, timer: float) -> void:
	mob["mode"] = mode
	mob["spot"] = spot
	mob["timer"] = timer
	for animal in mob["members"]:
		if animal["state"] == "flee":
			continue
		var soon := 0.0 if is_same(animal, mob["leader"]) else rng.randf_range(0.4, 3.5)
		animal["timer"] = minf(float(animal["timer"]), soon)

# Somewhere to graze next, 12-30 m off, that the herd can walk straight to.
func _fresh_grass(mob: Dictionary, centre: Vector2) -> Vector2:
	var bounds: Rect2 = mob["bounds"]
	for tries in 12:
		var at := _clamp_in(centre + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(12.0, 30.0), bounds)
		if at.distance_to(centre) < 8.0 or not _walkable(at, "cattle"):
			continue
		if countryside != null and countryside.fence_hit(centre, at, 0.0) != Vector2.ZERO:
			continue
		return at
	return _clamp_in(bounds.get_center(), bounds)

# Where a follower makes for: a couple of metres behind the nearest of the
# herd that is further along the way, a little to one side.
func _follow_point(animal: Dictionary, mob: Dictionary) -> Vector2:
	var pos: Vector2 = animal["pos"]
	var spot: Vector2 = mob["spot"]
	var mine := pos.distance_to(spot)
	var ahead: Dictionary = {}
	var best := INF
	for other in mob["members"]:
		if is_same(other, animal):
			continue
		var theirs := Vector2(other["pos"]).distance_to(spot)
		if theirs < mine - 1.0:
			var d := pos.distance_to(other["pos"])
			if d < best:
				best = d
				ahead = other
	if ahead.is_empty():
		return spot
	var back := Vector2(sin(ahead["heading"]), cos(ahead["heading"]))
	var side := Vector2(back.y, -back.x) * float(animal.get("offset", 0.0))
	return Vector2(ahead["pos"]) - back * FOLLOW_GAP_M + side

func _choose_cattle(animal: Dictionary) -> void:
	var pos: Vector2 = animal["pos"]
	var mob: Dictionary = herds[animal["herd"]]
	var bounds: Rect2 = mob["bounds"]
	var centre: Vector2 = _herd_centre.get(mob["id"], pos)
	match str(mob["mode"]):
		"huddle":
			animal["state"] = "huddle"
			animal["goal"] = centre + Vector2(rng.randf_range(-2.5, 2.5), rng.randf_range(-2.5, 2.5))
			animal["timer"] = rng.randf_range(8.0, 20.0)
		"drink", "drinking":
			var at: Vector2 = animal.get("drink_at", mob["spot"])
			if pos.distance_to(at) < 0.8:
				animal["state"] = "drinking"
				animal["goal"] = pos
				animal["timer"] = 999.0
			else:
				animal["state"] = "drink"
				animal["goal"] = at
				animal["timer"] = 60.0
		"move":
			if is_same(animal, mob["leader"]):
				animal["state"] = "walk"
				animal["goal"] = mob["spot"]
				animal["timer"] = 30.0
			else:
				animal["state"] = "follow"
				animal["goal"] = _follow_point(animal, mob)
				animal["timer"] = rng.randf_range(20.0, 40.0)
		_:
			# Grazing: none strays far from the rest.
			if pos.distance_to(centre) > HERD_LOOSE_M:
				animal["state"] = "walk"
				animal["goal"] = _clamp_in(centre + Vector2(rng.randf_range(-3, 3), rng.randf_range(-3, 3)), bounds)
				animal["timer"] = 15.0
				return
			var roll := rng.randf()
			if roll < 0.62:
				animal["state"] = "graze"
				animal["timer"] = rng.randf_range(6.0, 22.0)
				animal["goal"] = pos
			elif roll < 0.9:
				animal["state"] = "walk"
				animal["goal"] = _clamp_in(pos + (centre - pos) * 0.25 + Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6)), bounds)
				animal["timer"] = rng.randf_range(6.0, 12.0)
			else:
				animal["state"] = "watch"
				animal["timer"] = rng.randf_range(3.0, 10.0)
				animal["goal"] = pos

func _choose(animal: Dictionary) -> void:
	var pos: Vector2 = animal["pos"]
	var cattle: bool = animal["kind"] == "cattle"
	if cattle and int(animal["herd"]) < herds.size():
		_choose_cattle(animal)
		return
	var bounds: Rect2 = animal["bounds"]
	var centre: Vector2 = _herd_centre.get(animal["herd"], pos)
	if cattle and float(animal["thirst"]) <= 0.0:
		var edge := _waters_edge(pos, bounds)
		if edge != Vector2.INF:
			animal["state"] = "drink"
			animal["goal"] = edge
			animal["timer"] = 60.0
			return
		animal["thirst"] = 200.0
	var roll := rng.randf()
	# In the rain cattle bunch up and stand; roos sit tight.
	if rain > 0.3 and roll < 0.7:
		animal["state"] = "huddle" if cattle else "watch"
		animal["goal"] = centre + Vector2(rng.randf_range(-2.5, 2.5), rng.randf_range(-2.5, 2.5))
		animal["timer"] = rng.randf_range(8.0, 20.0)
		return
	if roll < (0.55 if cattle else 0.45):
		animal["state"] = "graze"
		animal["timer"] = rng.randf_range(6.0, 22.0)
		animal["goal"] = pos
	elif roll < (0.9 if cattle else 0.7):
		animal["state"] = "walk"
		var pull := (centre - pos) * (0.5 if cattle else 0.2)
		animal["goal"] = _clamp_in(pos + pull + Vector2(rng.randf_range(-10, 10), rng.randf_range(-10, 10)), bounds)
		animal["timer"] = rng.randf_range(8.0, 16.0)
	else:
		animal["state"] = "watch"
		animal["timer"] = rng.randf_range(3.0, 10.0)
		animal["goal"] = pos

# The near edge of the creek, where it is shallow enough to stand in.
func _waters_edge(pos: Vector2, bounds: Rect2) -> Vector2:
	if water == null:
		return Vector2.INF
	var best := Vector2.INF
	for k in 9:
		var z := clampf(pos.y + float(k - 4) * 6.0, bounds.position.y + 1.0, bounds.end.y - 1.0)
		var centre := Vector2(earth.creek_centre_x(z - earth.global_position.z) + earth.global_position.x, z)
		if not bounds.has_point(centre):
			continue
		var side := signf(pos.x - centre.x)
		if side == 0.0:
			side = 1.0
		for step_m in range(1, 12):
			var at := centre + Vector2(side * float(step_m) * 0.9, 0.0)
			var d := _water_depth(at)
			if d > 0.04 and d < 0.22:
				if pos.distance_to(at) < pos.distance_to(best):
					best = at
				break
	return best

# How fast it is coming round, eased, for the rig to step its feet through
# the turn.
func _note_turn(animal: Dictionary, was: float, now: float, delta: float) -> void:
	if delta <= 0.0:
		return
	var rate := wrapf(now - was, -PI, PI) / delta
	animal["turn"] = lerpf(float(animal.get("turn", 0.0)), rate, minf(1.0, delta * 8.0))

func _clamp_in(at: Vector2, bounds: Rect2) -> Vector2:
	return Vector2(clampf(at.x, bounds.position.x + 1.5, bounds.end.x - 1.5),
		clampf(at.y, bounds.position.y + 1.5, bounds.end.y - 1.5))

func _move(animal: Dictionary, delta: float) -> void:
	var pos: Vector2 = animal["pos"]
	var cattle: bool = animal["kind"] == "cattle"
	var state: String = animal["state"]
	var goal: Vector2 = animal["goal"]
	var bounds: Rect2 = animal["bounds"]
	var want := 0.0
	match state:
		"flee":
			want = (2.4 if cattle else 7.5) * (0.6 + 0.4 * float(animal["scare"]))
		"walk", "drink", "huddle":
			want = 0.9 if cattle else 2.6
		"follow":
			# Stepping out to catch up when strung out too far.
			want = 0.9 if pos.distance_to(goal) < 5.0 else 1.25
		"graze":
			want = 0.12 if cattle else 0.0
	var to_goal := goal - pos
	if to_goal.length() < 0.6 and state != "graze":
		want = 0.0
	var heading: float = animal["heading"]
	var was := heading
	if to_goal.length() > 0.3 and want > 0.0:
		var aim := atan2(to_goal.x, to_goal.y)
		# A beast stood still comes round slowly, stepping its feet round
		# (the rig walks them through the turn); under way it turns faster.
		var rate := lerpf(0.5, 1.1, clampf(float(animal["speed"]) / 0.6, 0.0, 1.0))
		heading = rotate_toward(heading, aim, delta * (2.5 if state == "flee" else rate))
		# A long way round, it pivots most of the way where it stands before
		# it walks on, as cattle do, rather than walking a wide circle.
		if cattle and state != "flee" and absf(wrapf(aim - heading, -PI, PI)) > 1.0:
			want = minf(want, 0.12)
	# Tails to the weather in the rain: the wind comes from the south-west.
	if state == "huddle" and to_goal.length() < 1.0:
		heading = rotate_toward(heading, atan2(0.6, 0.8), delta * 0.4)
	var speed: float = move_toward(float(animal["speed"]), want, delta * (3.0 if cattle else 9.0))
	var dir := Vector2(sin(heading), cos(heading))
	var next := pos + dir * speed * delta
	# Turning slowly, cattle come round about their hindquarters, half a
	# metre behind the middle, not spinning about the middle: the forequarters
	# swing round and the hind feet shuffle.
	if cattle:
		var behind := 0.5 * (1.0 - clampf(speed / 0.5, 0.0, 1.0))
		next += (dir - Vector2(sin(was), cos(was))) * behind
	# Keep apart from one another.
	for other in herd:
		if is_same(other, animal) or other["herd"] != animal["herd"]:
			continue
		var gap: Vector2 = next - Vector2(other["pos"])
		var d := gap.length()
		if d < 1.5 and d > 0.001:
			next += gap / d * (1.5 - d) * 0.5
	# Cattle stay in their paddock; roos go over the fences but not into the
	# yard.
	if cattle:
		next = _clamp_in(next, bounds)
	elif absf(next.x) < 49.0 and next.y < 53.0:
		next = pos
		animal["goal"] = _clamp_in(pos + (pos - Vector2(0, 0)).normalized() * 12.0, bounds)
	# Not through a fence or a shut gate: along it, if that way is clear.
	if cattle and countryside != null and next.distance_squared_to(pos) > 0.0:
		var along: Vector2 = countryside.fence_hit(pos, next, CATTLE_BODY_M)
		if along != Vector2.ZERO:
			var slide := pos + along * (next - pos).dot(along)
			if slide.distance_squared_to(pos) > 0.000001 and countryside.fence_hit(pos, slide, CATTLE_BODY_M) == Vector2.ZERO:
				next = slide
				heading = rotate_toward(heading, atan2(slide.x - pos.x, slide.y - pos.y), delta * 1.5)
			else:
				next = pos
				speed = 0.0
			animal["stuck"] = float(animal.get("stuck", 0.0)) + delta
			# Held up too long: think again (a lead cow gives up the herd's
			# walk and they graze where they are).
			if float(animal["stuck"]) > 4.0 and state != "flee":
				animal["stuck"] = 0.0
				var mob: Dictionary = herds[animal["herd"]]
				if is_same(animal, mob["leader"]) and mob["mode"] == "move":
					mob["timer"] = 0.0
				_choose(animal)
		else:
			animal["stuck"] = 0.0
	var limit := CATTLE_WADE_M if cattle else ROO_WADE_M
	if state == "drinking":
		limit = 0.35
	_note_turn(animal, was, heading, delta)
	if next.distance_squared_to(pos) < 0.0001:
		animal["pos"] = next
		animal["heading"] = heading
		animal["speed"] = speed
		return
	if not _walkable(next, animal["kind"]) and _water_depth(next) > limit:
		next = pos
		speed = 0.0
		if state != "drinking" and state != "drink":
			_choose(animal)
	elif not _walkable(next, animal["kind"]):
		# Off somewhere it cannot walk: a goal off to the side, which it
		# turns to and walks to like any other, not a quarter turn at once.
		next = pos
		speed = 0.0
		var aside := Vector2(sin(heading + PI * 0.5), cos(heading + PI * 0.5))
		animal["goal"] = _clamp_in(pos + aside * 4.0, bounds) if cattle else pos + aside * 4.0
	animal["pos"] = next
	animal["heading"] = heading
	animal["speed"] = speed

func _pose(animal: Dictionary, delta: float, far: bool) -> void:
	var node: Node3D = animal["node"]
	var pos: Vector2 = animal["pos"]
	# The ground under it, re-read only when it has moved a little way.
	var moved_m := pos.distance_to(animal.get("ground_at", Vector2.INF))
	if moved_m > 0.25:
		animal["ground_at"] = pos
		animal["ground_y"] = ground(pos)
		var look := Vector2(sin(animal["heading"]), cos(animal["heading"]))
		animal["slope"] = atan2(ground(pos + look * 0.8) - ground(pos - look * 0.8), 1.6) if not far else 0.0
	var y: float = animal["ground_y"]
	var speed: float = animal["speed"]
	var state: String = animal["state"]
	var cattle: bool = animal["kind"] == "cattle"
	# Lean with the slope, a little.
	var pitch: float = animal["slope"]
	var phase: float = animal["phase"] + speed * delta * (3.2 if cattle else 1.6)
	animal["phase"] = phase
	if cattle:
		var wade := minf(_water_depth(pos), 0.4)
		node.position = Vector3(pos.x, y - wade * 0.25, pos.y)
		node.rotation = Vector3(-pitch, animal["heading"], 0.0)
		if animal.has("slot"):
			# Far off, the clip is left running rather than switched. A
			# rigged cow is posed in _advance_clips.
			if not far and not animal.has("rig"):
				if animal["player"] != null:
					_pose_model(animal, state, speed, 2.2)
				else:
					_pose_still_model(animal, state, speed, phase)
			return
		if far:
			return
		var swing := sin(phase) * clampf(speed / 0.9, 0.0, 1.0) * 0.45
		var legs: Array = animal["legs"]
		legs[0].rotation.x = swing
		legs[3].rotation.x = swing
		legs[1].rotation.x = -swing
		legs[2].rotation.x = -swing
		var down := state in ["graze", "drinking"]
		var head: Node3D = animal["head"]
		head.rotation.x = lerp_angle(head.rotation.x, 0.75 if down else -0.05, delta * 2.0)
		var tail: Node3D = animal["tail"]
		tail.rotation.z = sin(Time.get_ticks_msec() * 0.003 + float(animal["herd"])) * 0.35
	else:
		if animal.has("slot"):
			node.position = Vector3(pos.x, y, pos.y)
			node.rotation = Vector3(-pitch, animal["heading"], 0.0)
			if not far:
				if animal["player"] != null:
					_pose_model(animal, state, speed, 3.0)
				else:
					_pose_still_model(animal, state, speed, phase)
			return
		# A bound: up and forward, the tail as a counterweight.
		var hop := absf(sin(phase)) * clampf(speed / 3.0, 0.0, 1.6) * 0.45
		node.position = Vector3(pos.x, y + hop, pos.y)
		var lean := 0.0
		if speed > 0.4:
			lean = 0.85
		elif state == "graze":
			lean = 0.95
		elif state == "watch":
			lean = -0.05
		else:
			lean = 0.35
		var body: Node3D = animal["body"]
		body.rotation.x = lerp_angle(body.rotation.x, lean, delta * 4.0)
		node.rotation = Vector3(-pitch, animal["heading"], 0.0)
		if far:
			return
		var legs: Node3D = animal["legs"]
		legs.rotation.x = -absf(cos(phase)) * clampf(speed / 3.0, 0.0, 1.0) * 0.7

# --- supplied models (see model_library.gd) ----------------------------------

# Which model a herd is drawn with. A breed with its own model gets it; with
# only an Angus supplied, every herd is Angus rather than half the paddocks
# being drawn in a different style from the rest.
func _cattle_slot(coat: String) -> String:
	# The livestock pack's rigged cow, posed by script, draws every herd
	# when it is there - ahead of the Angus, whose name the Angus herds'
	# coat shares - unless a breed has a model of its own.
	if coat != "angus" and MODELS.has(coat):
		return coat
	if MODELS.has("cow"):
		return "cow"
	if MODELS.has(coat):
		return coat
	if MODELS.has("angus"):
		return "angus"
	return ""

func _model_animal(animal: Dictionary, slot: String) -> bool:
	if slot == "":
		return false
	var models := MODELS.variants(slot)
	if models.is_empty():
		return false
	if str(MODELS.settings(slot).get("rig", "")) == "procedural":
		return _rig_animal(animal, slot, models[rng.randi() % models.size()])
	# A pack may give fixed poses rather than a rig: one file with "graz" in
	# its name is the head-down pose, the other the standing one. The animal
	# shows whichever fits what it is doing.
	var grazing_path := ""
	var standing_path := ""
	# A rigged, animated model (the Running Angus pack's heifer) is used on
	# its own when there is one: it walks, runs, grazes and looks up itself,
	# and the fixed poses are only the fallback.
	var rigged := ""
	for path in models:
		if path.get_file().to_lower().contains("animat"):
			rigged = path
	if rigged != "":
		models.clear()
		models.append(rigged)
	for path in models:
		if path.get_file().to_lower().contains("graz"):
			grazing_path = path
		elif standing_path == "":
			standing_path = path
	var path: String = standing_path if standing_path != "" else models[rng.randi() % models.size()]
	var model := MODELS.instance(path)
	if model == null:
		return false
	var root := Node3D.new()
	root.name = "%s%d" % [slot.capitalize(), herd.size()]
	add_child(root)
	var settings := MODELS.settings(slot)
	var fit: Transform3D
	if settings.has("length_m"):
		fit = MODELS.fitted(path, slot, float(settings["length_m"]) * rng.randf_range(0.92, 1.05), "length")
	else:
		fit = MODELS.fitted(path, slot, float(settings.get("height_m", 1.4)) * rng.randf_range(0.85, 1.05), "height")
	# The body bobs and rolls under this when it walks; the model sits in it.
	var body := Node3D.new()
	body.name = "Body"
	root.add_child(body)
	model.transform = fit
	body.add_child(model)
	animal["node"] = root
	animal["body"] = body
	animal["slot"] = slot
	animal["standing"] = model
	animal["grazing"] = null
	if grazing_path != "" and grazing_path != path:
		var head_down := MODELS.instance(grazing_path)
		if head_down != null:
			# Fitted as the standing pose is, so the two are the same beast.
			head_down.transform = fit
			head_down.visible = false
			body.add_child(head_down)
			animal["grazing"] = head_down
	var player := model.find_children("*", "AnimationPlayer", true, false)
	animal["player"] = player[0] if not player.is_empty() else null
	animal["clip"] = ""
	animal["scale"] = fit.basis.get_scale().x
	if animal["player"] != null:
		# Herds do not step in time.
		var p: AnimationPlayer = animal["player"]
		# The pack's clips are made to loop; a glTF import does not say so.
		for clip_name in p.get_animation_list():
			p.get_animation(clip_name).loop_mode = Animation.LOOP_LINEAR
		var idle := MODELS.clip_for(p, slot, "idle")
		if idle != "":
			p.play(idle)
			p.seek(rng.randf_range(0.0, p.current_animation_length), true)
			animal["clip"] = idle
	return true

# A model with a skeleton and no clips (the MIT livestock pack's cow): built
# to its own size in metres, a little bigger or smaller each, and posed by
# livestock_rig.gd as it goes.
func _rig_animal(animal: Dictionary, slot: String, path: String) -> bool:
	var model := MODELS.instance(path)
	if model == null:
		return false
	var rig := RIG.make(model, "cow", herd.size() + 101)
	if rig.is_empty():
		model.free()
		return false
	var root := Node3D.new()
	root.name = "%s%d" % [slot.capitalize(), herd.size()]
	add_child(root)
	var body := Node3D.new()
	body.name = "Body"
	root.add_child(body)
	var size := float(MODELS.settings(slot).get("scale", 1.0)) * rng.randf_range(0.92, 1.05)
	model.transform = Transform3D(Basis.from_scale(Vector3.ONE * size), Vector3.ZERO)
	body.add_child(model)
	animal["node"] = root
	animal["body"] = body
	animal["slot"] = slot
	animal["standing"] = model
	animal["grazing"] = null
	animal["player"] = null
	animal["clip"] = ""
	animal["scale"] = size
	animal["rig"] = rig
	RIG.pose_cow(rig, 0.0, "graze", 0.0, size)
	return true

# A posed model with no rig: head down to graze or drink, up otherwise, and
# a walking gait put on the whole body - a rise and fall at each step and a
# slight roll from side to side - since the legs cannot move.
func _pose_still_model(animal: Dictionary, state: String, speed: float, phase: float) -> void:
	var head_down: bool = state in ["graze", "drinking"] and speed < 0.2
	if animal["grazing"] != null:
		(animal["standing"] as Node3D).visible = not head_down
		(animal["grazing"] as Node3D).visible = head_down
	var body: Node3D = animal["body"]
	var gait := clampf(speed / 1.2, 0.0, 1.0)
	body.position.y = absf(sin(phase)) * 0.035 * gait
	body.rotation.z = sin(phase) * 0.03 * gait
	body.rotation.x = sin(phase * 2.0) * 0.012 * gait

# Plays the supplied model's clip for what the animal is doing, at the pace
# it is going. A slot's settings may give the ground speed each clip was made
# for at the model's own size ("walk_mps", "run_mps"); the clip is played
# faster or slower to match, so the hooves keep up with the ground.
func _pose_model(animal: Dictionary, state: String, speed: float, run_mps: float) -> void:
	var p: AnimationPlayer = animal["player"]
	if p == null:
		return
	var slot := str(animal["slot"])
	var settings := MODELS.settings(slot)
	var size := float(animal.get("scale", 1.0))
	var walk_pace := float(settings.get("walk_mps", run_mps * 0.45)) * size
	var run_pace := float(settings.get("run_mps", run_mps)) * size
	var want := "idle"
	if speed > (walk_pace + run_pace) * 0.5:
		want = "run"
	elif speed > 0.15:
		want = "walk"
	elif state in ["graze", "drinking"]:
		want = "graze"
	elif state == "watch":
		want = "alert"
	var clip := MODELS.clip_for(p, slot, want)
	if clip == "":
		clip = MODELS.clip_for(p, slot, "idle")
	if clip != "" and clip != animal["clip"]:
		p.play(clip, 0.35)
		animal["clip"] = clip
	if want == "walk":
		p.speed_scale = clampf(speed / walk_pace, 0.4, 1.8)
	elif want == "run":
		p.speed_scale = clampf(speed / run_pace, 0.6, 1.4)
	else:
		p.speed_scale = 1.0

# --- bodies -----------------------------------------------------------------

func _mat(colour: Color) -> Material:
	var key := colour.to_html()
	if not _mats.has(key):
		if countryside != null and countryside.has_method("_mat"):
			_mats[key] = countryside._mat(colour, false, 0.0)
		else:
			var m := StandardMaterial3D.new()
			m.albedo_color = colour
			_mats[key] = m
	return _mats[key]

func _part(parent: Node3D, mesh: Mesh, colour: Color, at: Vector3, size: Vector3, turn := Vector3.ZERO) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.mesh = mesh
	piece.material_override = _mat(colour)
	piece.position = at
	piece.rotation = turn
	piece.scale = size
	parent.add_child(piece)
	return piece

var _sphere: SphereMesh
var _box: BoxMesh
var _capsule: CapsuleMesh

func _shapes() -> void:
	if _sphere != null:
		return
	_sphere = SphereMesh.new()
	_sphere.radius = 0.5
	_sphere.height = 1.0
	_sphere.radial_segments = 10
	_sphere.rings = 6
	_box = BoxMesh.new()
	_capsule = CapsuleMesh.new()
	_capsule.radius = 0.5
	_capsule.height = 2.0
	_capsule.radial_segments = 8
	_capsule.rings = 2

# A beef cow, about 1.3 m at the shoulder; faces +z.
func _make_cow(animal: Dictionary, coat: Array) -> void:
	_shapes()
	var hide: Color = coat[0]
	var face: Color = coat[1]
	var tone := rng.randf_range(-0.06, 0.06)
	hide = hide.lightened(tone) if tone > 0.0 else hide.darkened(-tone)
	var root := Node3D.new()
	root.name = "Cow%d" % herd.size()
	add_child(root)
	var size := rng.randf_range(0.9, 1.05)
	root.scale = Vector3.ONE * size
	_part(root, _capsule, hide, Vector3(0, 1.05, 0), Vector3(0.62, 0.36, 0.62), Vector3(PI * 0.5, 0, 0))
	_part(root, _sphere, hide, Vector3(0, 1.0, -0.55), Vector3(0.66, 0.66, 0.7))
	var neck := Node3D.new()
	neck.position = Vector3(0, 1.2, 0.75)
	root.add_child(neck)
	_part(neck, _sphere, hide, Vector3(0, -0.05, 0.18), Vector3(0.42, 0.5, 0.5))
	_part(neck, _box, face, Vector3(0, -0.22, 0.52), Vector3(0.28, 0.32, 0.46), Vector3(0.5, 0, 0))
	_part(neck, _box, Color("#2b2522"), Vector3(0, -0.36, 0.74), Vector3(0.24, 0.16, 0.12), Vector3(0.5, 0, 0))
	for side in [-1.0, 1.0]:
		_part(neck, _box, hide, Vector3(side * 0.22, 0.0, 0.42), Vector3(0.18, 0.05, 0.1), Vector3(0, 0, side * 0.3))
	if coat == COATS["hereford"]:
		# White underline and brisket.
		_part(root, _box, face, Vector3(0, 0.78, 0.5), Vector3(0.36, 0.2, 0.3))
	var legs: Array = []
	for at in [Vector3(-0.2, 0.82, 0.5), Vector3(0.2, 0.82, 0.5), Vector3(-0.2, 0.82, -0.62), Vector3(0.2, 0.82, -0.62)]:
		var hip := Node3D.new()
		hip.position = at
		root.add_child(hip)
		_part(hip, _box, hide.darkened(0.15), Vector3(0, -0.4, 0), Vector3(0.13, 0.82, 0.15))
		_part(hip, _box, Color("#2a2420"), Vector3(0, -0.8, 0.01), Vector3(0.14, 0.08, 0.17))
		legs.append(hip)
	var tail := Node3D.new()
	tail.position = Vector3(0, 1.25, -0.88)
	root.add_child(tail)
	_part(tail, _box, hide, Vector3(0, -0.35, -0.02), Vector3(0.05, 0.7, 0.05))
	_part(tail, _sphere, hide.darkened(0.3), Vector3(0, -0.72, -0.02), Vector3(0.1, 0.16, 0.1))
	animal["node"] = root
	animal["head"] = neck
	animal["legs"] = legs
	animal["tail"] = tail

# An eastern grey, about 1.4 m sitting up; faces +z. The body pivots at
# the hips, so leaning it forward takes it from sitting up to bounding.
func _make_roo(animal: Dictionary) -> void:
	_shapes()
	var fur: Color = ROO_COAT[0].lightened(rng.randf_range(0.0, 0.08))
	var belly: Color = ROO_COAT[1]
	var root := Node3D.new()
	root.name = "Kangaroo%d" % herd.size()
	add_child(root)
	root.scale = Vector3.ONE * rng.randf_range(0.8, 1.05)
	var hips := Node3D.new()
	hips.position = Vector3(0, 0.42, 0)
	root.add_child(hips)
	var body := Node3D.new()
	hips.add_child(body)
	_part(body, _sphere, fur, Vector3(0, 0.12, 0), Vector3(0.46, 0.56, 0.5))
	_part(body, _capsule, fur, Vector3(0, 0.5, 0.04), Vector3(0.3, 0.26, 0.3))
	_part(body, _sphere, belly, Vector3(0, 0.4, 0.12), Vector3(0.24, 0.42, 0.2))
	var head := Node3D.new()
	head.position = Vector3(0, 0.98, 0.08)
	body.add_child(head)
	_part(head, _sphere, fur, Vector3(0, 0, 0.06), Vector3(0.2, 0.2, 0.24))
	_part(head, _box, fur.darkened(0.1), Vector3(0, -0.04, 0.2), Vector3(0.11, 0.1, 0.18))
	for side in [-1.0, 1.0]:
		_part(head, _box, fur, Vector3(side * 0.07, 0.16, -0.01), Vector3(0.05, 0.16, 0.04), Vector3(0, 0, side * 0.2))
		_part(body, _box, fur.darkened(0.1), Vector3(side * 0.12, 0.56, 0.2), Vector3(0.05, 0.22, 0.05), Vector3(0.5, 0, 0))
	# The tail lies along the ground behind it.
	_part(hips, _capsule, fur, Vector3(0, -0.22, -0.55), Vector3(0.1, 0.32, 0.1), Vector3(1.25, 0, 0))
	var legs := Node3D.new()
	legs.position = Vector3(0, 0.0, 0.0)
	hips.add_child(legs)
	for side in [-1.0, 1.0]:
		_part(legs, _box, fur, Vector3(side * 0.16, -0.12, 0.05), Vector3(0.14, 0.34, 0.3), Vector3(-0.5, 0, 0))
		_part(legs, _box, fur.darkened(0.2), Vector3(side * 0.16, -0.38, 0.16), Vector3(0.1, 0.07, 0.38))
	animal["node"] = root
	animal["body"] = body
	animal["legs"] = legs
