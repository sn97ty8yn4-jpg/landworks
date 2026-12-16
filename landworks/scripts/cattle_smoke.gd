# Cattle, fences and gates.
#
#   1. every herd's paddock is sealed: flooded out from the herd on a 0.5 m
#      grid, nothing gets past the paddock's fences, gates and buildings
#   2. a fence holds a cow walking straight at it - post-and-rail, a shut
#      gate, and wire out in the ring - with her paddock's bounds taken away
#   3. a gate swings open as a machine comes up, lets a cow through while it
#      stands open, will not shut on a cow standing in its swing, and shuts
#      once the machine has gone
#   4. left to themselves for seven minutes the herds keep together, follow
#      one another to fresh grass, go down to drink as a herd, and not one
#      beast crosses a fence
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")

# The fenced paddock each herd is in, x0, z0, x1, z1 (see animals.HERDS).
const ENCLOSURES := [
	Rect2(-69.4, 52.5, 138.8, 17.1),
	Rect2(48.0, -69.2, 21.4, 121.7),
	Rect2(-105.0, 52.5, 57.0, 44.0),
	Rect2(-153.0, -72.0, 48.0, 83.6),
]

var world: Node3D
var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func frames(count: int) -> void:
	for _n in range(count):
		await physics_frame

func seconds(t: float) -> void:
	await frames(int(ceil(t * Engine.physics_ticks_per_second)))

func _run() -> void:
	MEMORY.forget()
	world = WORLD.instantiate()
	root.add_child(world)
	await frames(30)
	var country = world.countryside
	var animals = world.animals
	var tractor: RigidBody3D = world.tractor
	var earth = world.earth
	check(animals.herds.size() == 4, "Want four herds, have %d" % animals.herds.size())
	print("CATTLE gateways=%d gates=%d swinging=%d barriers=%d" % [country.stats["gateways"],
		country.stats["gates"], country.stats["swinging_gates"], country.barriers.size()])
	check(int(country.stats["swinging_gates"]) >= 14, "Too few gates swing: %d" % country.stats["swinging_gates"])

	# --- 1. every paddock is sealed ---
	for id in animals.herds.size():
		var mob: Dictionary = animals.herds[id]
		var pen: Rect2 = ENCLOSURES[id]
		var escaped := _flood(country, animals, mob["members"][0]["pos"], pen.grow(1.5))
		check(escaped == Vector2.INF, "Herd %d's paddock is open: out at %s" % [id, escaped])
		for animal in mob["members"]:
			check(pen.has_point(animal["pos"]), "Herd %d has a beast outside its paddock at %s" % [id, animal["pos"]])

	# --- 2. a fence holds a cow ---
	var keep_machines: Array = country.machines
	country.machines = []
	await seconds(8.0)
	check(country.gate_open_near(Vector2(0, 52.5)) == 0.0, "The yard's south gate is not shut with no machine about")
	var cow: Dictionary = animals.herds[0]["members"][1]
	var home: Rect2 = cow["bounds"]
	cow["bounds"] = Rect2(-500, -500, 1000, 1000)
	# Into the yard's south fence, beside the gate (clear of the farm).
	var rail := _drive(animals, cow, Vector2(-12.0, 56.0), Vector2(-12.0, 40.0), 240)
	check(rail.y > 52.5 and rail.y < 54.0, "A cow walked through the yard's south fence, or never got to it: z=%.2f" % rail.y)
	# Into the shut gate.
	var at_gate := _drive(animals, cow, Vector2(0.5, 56.0), Vector2(0.5, 40.0), 240)
	check(at_gate.y > 52.5 and at_gate.y < 54.0, "A cow walked through the shut yard gate, or never got to it: z=%.2f" % at_gate.y)
	# Into wire, out in the ring.
	var far_cow: Dictionary = animals.herds[2]["members"][0]
	var far_home: Rect2 = far_cow["bounds"]
	far_cow["bounds"] = Rect2(-500, -500, 1000, 1000)
	var wire_x := -90.0
	var wire := _drive(animals, far_cow, Vector2(wire_x, 93.0), Vector2(wire_x, 110.0), 400)
	check(wire.y < 96.5 and wire.y > 95.0, "A cow walked through the wire at z=96.5, or never got to it: z=%.2f" % wire.y)
	far_cow["bounds"] = far_home
	print("CATTLE held rail_z=%.2f gate_z=%.2f wire_z=%.2f" % [rail.y, at_gate.y, wire.y])

	# --- 3. a gate swings ---
	country.machines = keep_machines
	var gate := Vector2(0.0, 52.5)
	world.hitch_coupler.release()
	await frames(10)
	tractor.global_transform = Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, earth.surface_height(Vector3(0, 0, 44)) + 0.8, 44.0))
	tractor.linear_velocity = Vector3.ZERO
	tractor.angular_velocity = Vector3.ZERO
	await seconds(2.0)
	var opened: float = country.gate_open_near(gate)
	check(opened >= 1.0, "The yard gate did not open for the tractor: %.2f" % opened)
	# Open, it lets a cow through (one not minding the tractor).
	var watched: Array = animals.watch
	animals.watch = []
	var through := _drive(animals, cow, Vector2(0.5, 56.0), Vector2(0.5, 47.0), 300)
	animals.watch = watched
	check(through.y < 50.0, "A cow could not get through the open gate: z=%.2f" % through.y)
	# A cow standing in its swing keeps it open after the tractor has gone.
	cow["pos"] = Vector2(2.0, 55.0)
	cow["state"] = "graze"
	cow["goal"] = cow["pos"]
	cow["timer"] = 600.0
	cow["bounds"] = Rect2(1.0, 54.0, 2.0, 2.0)
	tractor.global_transform = Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, earth.surface_height(Vector3(0, 0, 20)) + 0.8, 20.0))
	tractor.linear_velocity = Vector3.ZERO
	await seconds(7.0)
	var waited: float = country.gate_open_near(gate)
	check(waited > 0.9, "The gate shut on a cow standing in its swing: %.2f" % waited)
	# She and the rest of her herd move off; it shuts.
	cow["bounds"] = home
	var place := 0
	for a in animals.herds[0]["members"]:
		a["pos"] = Vector2(-16.0 + float(place % 3) * 2.0, 60.0 + float(place / 3) * 2.0)
		a["goal"] = a["pos"]
		a["state"] = "graze"
		a["timer"] = 30.0
		place += 1
	animals.herds[0]["mode"] = "graze"
	animals.herds[0]["timer"] = 60.0
	await seconds(7.0)
	var shut: float = country.gate_open_near(gate)
	check(shut == 0.0, "The gate did not shut behind the tractor: %.2f" % shut)
	print("CATTLE gate opened=%.2f held_for_cow=%.2f shut=%.2f through_z=%.2f" % [opened, waited, shut, through.y])
	# The tractor and the rest out of the cattle's way for the long run.
	country.machines = []
	animals.watch = []
	await frames(10)

	# --- 4. the herds, left to themselves ---
	# Herd 1 has the creek: it goes to drink at once.
	animals.herds[1]["thirst"] = 0.0
	var start_centre: Array = []
	var travelled: Array = []
	for mob in animals.herds:
		start_centre.append(animals._herd_centre.get(mob["id"], Vector2.ZERO))
		travelled.append(0.0)
	var crossed := 0
	var strayed := 0
	var followed := 0
	var drank := 0
	var worst_spread := 0.0
	var spread_sum := 0.0
	var spread_n := 0
	var last_centre: Array = start_centre.duplicate()
	for n in 4200:
		var before: Array = []
		for a in animals.herd:
			before.append(a["pos"])
		animals.step(0.1)
		for k in animals.herd.size():
			var a: Dictionary = animals.herd[k]
			if country.fence_hit(before[k], a["pos"], 0.0) != Vector2.ZERO:
				crossed += 1
			if not Rect2(ENCLOSURES[a["herd"]]).has_point(a["pos"]):
				strayed += 1
			if a["state"] == "follow":
				followed += 1
		var there := 0
		for a in animals.herds[1]["members"]:
			if a["state"] == "drinking":
				there += 1
		drank = maxi(drank, there)
		if n % 20 == 0:
			for id in animals.herds.size():
				var mob: Dictionary = animals.herds[id]
				var centre: Vector2 = animals._herd_centre[id]
				travelled[id] = float(travelled[id]) + centre.distance_to(last_centre[id])
				last_centre[id] = centre
				var spread := 0.0
				for a in mob["members"]:
					spread += Vector2(a["pos"]).distance_to(centre)
				spread /= float(mob["members"].size())
				if n > 600:
					worst_spread = maxf(worst_spread, spread)
					spread_sum += spread
					spread_n += 1
	var mean_spread := spread_sum / maxf(float(spread_n), 1.0)
	print("CATTLE herds crossed=%d strayed=%d follow_steps=%d drank=%d/%d mean_spread_m=%.1f worst_spread_m=%.1f travelled_m=%s modes=%s" % [
		crossed, strayed, followed, drank, animals.herds[1]["members"].size(), mean_spread, worst_spread,
		str(travelled.map(func(t): return snappedf(t, 0.1))), str(animals.herds.map(func(m): return m["mode"]))])
	check(crossed == 0, "Cattle crossed a fence %d times" % crossed)
	check(strayed == 0, "Cattle were outside their paddocks %d times" % strayed)
	check(followed > 200, "The herds never followed one another (%d steps)" % followed)
	check(drank * 2 >= animals.herds[1]["members"].size(), "The creek herd did not drink together: %d at once" % drank)
	check(mean_spread < 9.0, "The herds do not keep together: %.1f m from the middle on average" % mean_spread)
	check(worst_spread < 18.0, "A herd spread out %.1f m from its middle" % worst_spread)
	var moved_herds := 0
	for t in travelled:
		if float(t) > 15.0:
			moved_herds += 1
	check(moved_herds >= 3, "The herds stood still: %s m" % str(travelled))

	if failures.is_empty():
		print("CATTLE PASS")
		quit(0)
	else:
		for f in failures:
			push_error(f)
		print("CATTLE FAIL ", failures)
		quit(1)

# Sets a cow walking from `from` toward `to` and steps the animals; where she
# got to.
func _drive(animals: Node, cow: Dictionary, from: Vector2, to: Vector2, steps: int) -> Vector2:
	cow["pos"] = from
	cow["state"] = "walk"
	cow["goal"] = to
	cow["timer"] = 600.0
	cow["heading"] = atan2(to.x - from.x, to.y - from.y)
	cow["speed"] = 0.9
	var mob: Dictionary = animals.herds[cow["herd"]]
	for n in steps:
		mob["timer"] = 600.0
		mob["mode"] = "graze"
		cow["state"] = "walk"
		cow["goal"] = to
		animals.step(1.0 / 20.0)
	return cow["pos"]

# Floods out from `start` on a 0.5 m grid, a step at a time, never across a
# fence or a gate or onto ground a beast cannot stand on. The first cell
# reached outside `pen`, or Vector2.INF if it never gets out.
func _flood(country: Node, animals: Node, start: Vector2, pen: Rect2) -> Vector2:
	var step := 0.5
	var origin := start
	var seen := {Vector2i.ZERO: true}
	var queue: Array[Vector2i] = [Vector2i.ZERO]
	var head := 0
	while head < queue.size():
		var cell := queue[head]
		head += 1
		var at := origin + Vector2(cell) * step
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var next: Vector2i = cell + d
			if seen.has(next):
				continue
			var to := origin + Vector2(next) * step
			if country.fence_hit(at, to, 0.0) != Vector2.ZERO:
				continue
			if not animals._walkable(to, "cattle"):
				continue
			seen[next] = true
			if not pen.has_point(to):
				return to
			queue.append(next)
	return Vector2.INF
