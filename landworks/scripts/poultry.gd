# The farm's chickens: two flocks free-ranging in the paddock between the
# yard and the south edge, one round the homestead and one by the hay barn,
# each a rooster and his hens (assets/nature: hen_*.glb, rooster.glb, the
# MIT livestock pack, posed by livestock_rig.gd).
#
# A flock keeps together. It forages over a patch: each hen steps about,
# pecks in quick bursts, scratches the litter back with a foot and steps
# back to look, turns her head in snaps; none goes far from the rest. Then
# the rooster leads off to another patch near home and the hens string
# along after him. He stands taller and watches more, and crows now and
# then. A machine coming up scatters them - running, wings going - and once
# it has passed they stand and look, then drift back together. In the rain
# they shelter close in by the house.
#
# Like the cattle, none of them is a physics body. They keep out of the
# buildings and the water, do not go through fences or a shut gate
# (countryside.fence_hit), and step out of the cattle's way.
extends Node3D

const RIG = preload("res://landworks/scripts/livestock_rig.gd")
const MODELS = preload("res://landworks/scripts/model_library.gd")

# Each flock: about where it lives (it settles just outside the building's
# keep-clear there) and how many hens, in herd 0's paddock (animals.HERDS).
const FLOCKS := [
	{"near": Vector2(-30.0, 60.0), "hens": 7},
	{"near": Vector2(26.0, 61.0), "hens": 5},
]
# How far from home a flock ranges, and from the flock's patch a hen.
const RANGE_M := 9.0
const LOOSE_M := 3.5
# A machine this close (plus a little for its speed) scatters them.
const SCARE_M := 8.0
const BODY_M := 0.15
const APART_M := 0.38

var animals: Node3D
# The paddock they range in (herd 0's, set by animals.gd).
var paddock := Rect2()
var birds: Array[Dictionary] = []
var flocks: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()
var _frame := 0

func _ready() -> void:
	rng.seed = 5113
	var bounds := paddock
	var hens := MODELS.variants("hen")
	var roosters := MODELS.variants("rooster")
	if hens.is_empty():
		return
	for plan in FLOCKS:
		var home := _settle(plan["near"], bounds)
		if home == Vector2.INF:
			continue
		var flock := {"home": home, "spot": home, "mode": "forage", "timer": rng.randf_range(10.0, 30.0),
			"bounds": bounds, "members": [], "leader": null}
		flocks.append(flock)
		var count := int(plan["hens"]) + (1 if not roosters.is_empty() else 0)
		for n in count:
			var rooster := n == 0 and not roosters.is_empty()
			var path: String = roosters[0] if rooster else hens[n % hens.size()]
			var at := home
			for tries in 12:
				var p := home + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.5, 3.0)
				if bounds.has_point(p) and animals._walkable(p, "chicken"):
					at = p
					break
			var bird := _make(path, "rooster" if rooster else "hen", at)
			if bird.is_empty():
				continue
			bird["flock"] = flocks.size() - 1
			birds.append(bird)
			flock["members"].append(bird)
			if rooster:
				flock["leader"] = bird
		if flock["leader"] == null and not flock["members"].is_empty():
			flock["leader"] = flock["members"][0]

func count_of(kind: String) -> int:
	var n := 0
	for bird in birds:
		if bird["kind"] == kind:
			n += 1
	return n

# The nearest open ground to `near`: up against the building, not in it.
func _settle(near: Vector2, bounds: Rect2) -> Vector2:
	for r in range(0, 30):
		for k in 24:
			var p := near + Vector2.from_angle(TAU * float(k) / 24.0) * float(r)
			if bounds.grow(-1.0).has_point(p) and animals._walkable(p, "chicken") \
					and animals._walkable(p + Vector2(2.0, 0.0), "chicken") and animals._walkable(p - Vector2(2.0, 0.0), "chicken"):
				return p
	return Vector2.INF

func _make(path: String, kind: String, at: Vector2) -> Dictionary:
	var model := MODELS.instance(path)
	if model == null:
		return {}
	var rig := RIG.make(model, kind, birds.size() + 7)
	if rig.is_empty():
		model.free()
		return {}
	var root := Node3D.new()
	root.name = "%s%d" % [kind.capitalize(), birds.size()]
	add_child(root)
	var size := float(MODELS.settings(kind).get("scale", 1.0)) * rng.randf_range(0.9, 1.06)
	model.transform = Transform3D(Basis.from_scale(Vector3.ONE * size), Vector3.ZERO)
	root.add_child(model)
	var bird := {"kind": kind, "pos": at, "heading": rng.randf() * TAU, "speed": 0.0,
		"state": "look", "timer": rng.randf_range(0.5, 3.0), "goal": at, "node": root, "rig": rig,
		"size": size, "peck": 0.0, "pecks": 0, "scratch": 0.0, "flap": 0.0, "owed": 0.0,
		"offset": Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.6, 1.8),
		"crow_in": rng.randf_range(20.0, 60.0), "ground_at": Vector2.INF, "ground_y": 0.0}
	RIG.pose_chicken(rig, 0.0, "look", 0.0, size, 0.0, 0.0, 0.0)
	return bird

func _process(delta: float) -> void:
	step(minf(delta, 0.1))

func step(delta: float) -> void:
	if birds.is_empty():
		return
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var eye: Vector3 = camera.global_position if camera != null else Vector3.ZERO
	var threats: Array = []
	for body in animals.watch:
		if is_instance_valid(body):
			var b: Node3D = body
			var v := Vector3.ZERO
			if b is RigidBody3D:
				v = (b as RigidBody3D).linear_velocity
			threats.append([Vector2(b.global_position.x, b.global_position.z), Vector2(v.x, v.z).length()])
	# Machines are solid to them too: one that runs into a hen sends her
	# clear in a flurry, and hardly notices.
	for bird in birds:
		if animals.shove(bird, BODY_M, animals.HEN_HEIGHTS, animals.HEN_KG, false):
			if bird["state"] != "run":
				bird["flap"] = 1.0
			bird["state"] = "run"
			bird["timer"] = 1.2
	for flock in flocks:
		_flock_think(flock, delta)
	_frame += 1
	var index := 0
	for bird in birds:
		index += 1
		bird["owed"] = float(bird["owed"]) + delta
		var at := Vector3(bird["pos"].x, eye.y, bird["pos"].y)
		var away := eye.distance_to(at)
		var every := 1
		if camera != null and not camera.is_position_in_frustum(at):
			every = 8
		elif away > 60.0:
			every = 4
		elif away > 25.0:
			every = 2
		if (_frame + index) % every != 0:
			continue
		var owed: float = minf(float(bird["owed"]), 0.4)
		bird["owed"] = 0.0
		_think(bird, owed, threats)
		_move(bird, owed)
		_pose(bird, owed)

# --- the flock ----------------------------------------------------------------

func _flock_think(flock: Dictionary, delta: float) -> void:
	var leader = flock["leader"]
	if leader == null:
		return
	flock["timer"] = float(flock["timer"]) - delta
	var rain: float = animals.rain
	var mode: String = flock["mode"]
	if rain > 0.3 and mode != "shelter":
		_flock_to(flock, "shelter", flock["home"], 20.0)
		return
	match mode:
		"shelter":
			if rain < 0.2 and float(flock["timer"]) <= 0.0:
				_flock_to(flock, "forage", flock["home"], rng.randf_range(15.0, 35.0))
			elif float(flock["timer"]) <= 0.0:
				flock["timer"] = 15.0
		"forage":
			if float(flock["timer"]) <= 0.0:
				_flock_to(flock, "drift", _new_patch(flock), 40.0)
		"drift":
			if Vector2(leader["pos"]).distance_to(flock["spot"]) < 0.8 or float(flock["timer"]) <= 0.0:
				_flock_to(flock, "forage", leader["pos"], rng.randf_range(15.0, 40.0))

func _flock_to(flock: Dictionary, mode: String, spot: Vector2, timer: float) -> void:
	flock["mode"] = mode
	flock["spot"] = spot
	flock["timer"] = timer
	for bird in flock["members"]:
		if bird["state"] == "run":
			continue
		var soon := 0.0 if is_same(bird, flock["leader"]) else rng.randf_range(0.3, 2.5)
		bird["timer"] = minf(float(bird["timer"]), soon)

# Another patch to scratch over, near home, that the flock can walk to.
func _new_patch(flock: Dictionary) -> Vector2:
	var home: Vector2 = flock["home"]
	var from: Vector2 = flock["spot"]
	for tries in 14:
		var p := home + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(1.5, RANGE_M)
		if p.distance_to(from) < 3.0 or not _open(p, flock):
			continue
		if animals.countryside != null and animals.countryside.fence_hit(from, p, 0.0) != Vector2.ZERO:
			continue
		return p
	return home

func _open(p: Vector2, flock: Dictionary) -> bool:
	return Rect2(flock["bounds"]).grow(-0.5).has_point(p) and animals._walkable(p, "chicken")

# Where the flock's middle is.
func centre_of(flock: Dictionary) -> Vector2:
	var sum := Vector2.ZERO
	for bird in flock["members"]:
		sum += Vector2(bird["pos"])
	return sum / maxf(float(flock["members"].size()), 1.0)

# --- each bird ---------------------------------------------------------------

func _think(bird: Dictionary, delta: float, threats: Array) -> void:
	var pos: Vector2 = bird["pos"]
	# A machine coming: run from it.
	var away := Vector2.ZERO
	for threat in threats:
		var gap: Vector2 = pos - Vector2(threat[0])
		var reach: float = SCARE_M + float(threat[1]) * 2.0
		if gap.length() < reach:
			away += gap.normalized() * (reach - gap.length()) / reach
	if away != Vector2.ZERO:
		if bird["state"] != "run":
			bird["flap"] = 1.0
		bird["state"] = "run"
		bird["goal"] = pos + away.normalized() * rng.randf_range(5.0, 8.0) + Vector2(rng.randf_range(-1.5, 1.5), rng.randf_range(-1.5, 1.5))
		bird["timer"] = 1.2
		bird["peck"] = 0.0
		bird["scratch"] = 0.0
	bird["flap"] = maxf(0.0, float(bird["flap"]) - delta * 0.9)
	bird["timer"] = float(bird["timer"]) - delta
	bird["crow_in"] = float(bird["crow_in"]) - delta
	match str(bird["state"]):
		"peck":
			if float(bird["peck"]) > 0.0:
				bird["peck"] = float(bird["peck"]) + delta / 0.32
				if float(bird["peck"]) >= 1.0:
					bird["peck"] = 0.0
					bird["pecks"] = int(bird["pecks"]) - 1
					bird["timer"] = rng.randf_range(0.15, 0.6)
			elif float(bird["timer"]) <= 0.0:
				if int(bird["pecks"]) > 0:
					bird["peck"] = 0.01
				else:
					_choose(bird)
			return
		"scratch":
			bird["scratch"] = float(bird["scratch"]) + delta / 1.1
			if float(bird["scratch"]) >= 1.0:
				# A step back to see what it turned up, and a peck at it.
				bird["scratch"] = 0.0
				var back := Vector2(sin(bird["heading"]), cos(bird["heading"])) * -0.22
				bird["goal"] = pos + back
				bird["state"] = "peck"
				bird["pecks"] = rng.randi_range(1, 3)
				bird["timer"] = 0.35
			return
	if float(bird["timer"]) <= 0.0:
		if bird["state"] == "run":
			bird["state"] = "alert"
			bird["timer"] = rng.randf_range(2.0, 4.0)
			bird["goal"] = pos
		else:
			_choose(bird)
	elif bird["state"] == "follow":
		bird["goal"] = _follow_point(bird)

func _choose(bird: Dictionary) -> void:
	var pos: Vector2 = bird["pos"]
	var flock: Dictionary = flocks[bird["flock"]]
	var spot: Vector2 = flock["spot"]
	var leader := is_same(bird, flock["leader"])
	bird["peck"] = 0.0
	bird["scratch"] = 0.0
	match str(flock["mode"]):
		"shelter":
			bird["state"] = "step" if pos.distance_to(spot) > 1.2 else "look"
			bird["goal"] = spot + Vector2(bird["offset"]) * 0.6
			bird["timer"] = rng.randf_range(3.0, 8.0)
			return
		"drift":
			if leader:
				bird["state"] = "step"
				bird["goal"] = spot
				bird["timer"] = 20.0
			else:
				bird["state"] = "follow"
				bird["goal"] = _follow_point(bird)
				bird["timer"] = rng.randf_range(8.0, 20.0)
			return
	# Foraging. One wandered off comes back to the rest first.
	var middle := centre_of(flock)
	if pos.distance_to(spot) > LOOSE_M or pos.distance_to(middle) > LOOSE_M + 1.0:
		bird["state"] = "step"
		bird["goal"] = spot.lerp(middle, 0.5) + Vector2(bird["offset"])
		bird["timer"] = 10.0
		return
	if leader and float(bird["crow_in"]) <= 0.0:
		bird["state"] = "crow"
		bird["timer"] = 2.3
		bird["crow_in"] = rng.randf_range(40.0, 100.0)
		bird["goal"] = pos
		return
	var roll := rng.randf()
	var watchful := 0.3 if leader else 0.12
	if roll < watchful:
		bird["state"] = "look"
		bird["timer"] = rng.randf_range(1.0, 3.0)
		bird["goal"] = pos
	elif roll < watchful + 0.38:
		bird["state"] = "peck"
		bird["pecks"] = rng.randi_range(2, 6)
		bird["peck"] = 0.01
		bird["timer"] = 0.0
		bird["goal"] = pos
	elif roll < watchful + 0.53:
		bird["state"] = "scratch"
		bird["scratch"] = 0.0
		bird["timer"] = 2.0
		bird["goal"] = pos
	else:
		bird["state"] = "step"
		var toward := (spot - pos) * 0.3
		bird["goal"] = pos + toward + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.3, 1.2)
		bird["timer"] = rng.randf_range(2.0, 4.0)

# A hen on the move keeps behind and to one side of the rooster, or of the
# nearest hen further along.
func _follow_point(bird: Dictionary) -> Vector2:
	var flock: Dictionary = flocks[bird["flock"]]
	var leader: Dictionary = flock["leader"]
	var spot: Vector2 = flock["spot"]
	var pos: Vector2 = bird["pos"]
	var ahead: Dictionary = leader
	var mine := pos.distance_to(spot)
	var best := pos.distance_to(leader["pos"])
	for other in flock["members"]:
		if is_same(other, bird):
			continue
		var theirs := Vector2(other["pos"]).distance_to(spot)
		var d := pos.distance_to(other["pos"])
		if theirs < mine - 0.4 and d < best:
			best = d
			ahead = other
	var back := Vector2(sin(ahead["heading"]), cos(ahead["heading"]))
	return Vector2(ahead["pos"]) - back * 0.7 + Vector2(bird["offset"]) * 0.5

func _move(bird: Dictionary, delta: float) -> void:
	var pos: Vector2 = bird["pos"]
	var state: String = bird["state"]
	var goal: Vector2 = bird["goal"]
	var flock: Dictionary = flocks[bird["flock"]]
	var want := 0.0
	match state:
		"run":
			want = 1.9
		"step":
			want = 0.32
		"follow":
			want = 0.45 if pos.distance_to(goal) < 2.0 else 0.8
		"peck":
			want = 0.25 if pos.distance_to(goal) > 0.05 else 0.0
	var to_goal := goal - pos
	if to_goal.length() < 0.12:
		want = 0.0
	var heading: float = bird["heading"]
	if to_goal.length() > 0.1 and want > 0.0:
		var aim := atan2(to_goal.x, to_goal.y)
		if state == "peck":
			aim = heading
		heading = rotate_toward(heading, aim, delta * (9.0 if state == "run" else 4.0))
	# Speed changes fast: chickens dart.
	var speed: float = move_toward(float(bird["speed"]), want, delta * 6.0)
	var dir := Vector2(sin(heading), cos(heading))
	var next := pos + (dir if state != "peck" else to_goal.normalized()) * speed * delta
	# Room for each other, and well clear of the cattle's feet.
	for other in flock["members"]:
		if is_same(other, bird):
			continue
		var gap: Vector2 = next - Vector2(other["pos"])
		var d := gap.length()
		if d < APART_M and d > 0.001:
			next += gap / d * (APART_M - d) * 0.5
	for cow in animals.herd:
		var gap: Vector2 = next - Vector2(cow["pos"])
		var d := gap.length()
		if d < 1.3 and d > 0.001:
			next += gap / d * (1.3 - d) * 0.6
	var bounds: Rect2 = flock["bounds"]
	next = Vector2(clampf(next.x, bounds.position.x + 0.5, bounds.end.x - 0.5),
		clampf(next.y, bounds.position.y + 0.5, bounds.end.y - 0.5))
	if next.distance_squared_to(pos) > 0.0:
		var fences = animals.countryside
		var along: Vector2 = fences.fence_hit(pos, next, BODY_M) if fences != null else Vector2.ZERO
		if along != Vector2.ZERO:
			var slide := pos + along * (next - pos).dot(along)
			if fences.fence_hit(pos, slide, BODY_M) == Vector2.ZERO:
				next = slide
			else:
				next = pos
				speed = 0.0
		if not animals._walkable(next, "chicken"):
			next = pos
			speed = 0.0
			if state != "run":
				bird["timer"] = 0.0
	bird["pos"] = next
	bird["heading"] = heading
	bird["speed"] = speed

func _pose(bird: Dictionary, delta: float) -> void:
	var pos: Vector2 = bird["pos"]
	if pos.distance_to(bird["ground_at"]) > 0.15:
		bird["ground_at"] = pos
		bird["ground_y"] = animals.ground(pos)
	var node: Node3D = bird["node"]
	var speed: float = bird["speed"]
	# A little hop in each running stride.
	var hop := absf(sin(float(bird["rig"]["step"]) * TAU)) * 0.05 * clampf((speed - 0.8) / 1.0, 0.0, 1.0)
	node.position = Vector3(pos.x, float(bird["ground_y"]) + hop, pos.y)
	node.rotation = Vector3(0.0, bird["heading"], 0.0)
	var state: String = bird["state"]
	var shown := state
	if state == "shelter":
		shown = "look"
	RIG.pose_chicken(bird["rig"], delta, shown, speed, float(bird["size"]),
		float(bird["peck"]), float(bird["scratch"]), float(bird["flap"]))
