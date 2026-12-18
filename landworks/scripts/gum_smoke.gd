# The paddock gum job (gum_tree.gd): dig the roots out, push it over, break
# the trunk up.
#
#  1. It stands as one frozen body in the yard, out of the tick's loose-load
#     loops, its roots buried.
#  2. Buried, a full excavator press (the effort the sandbox reads from the
#     hydraulics at relief) high on the trunk for ten seconds does not move it.
#  3. Its roots dug out, the same press puts it over: in one piece, lying
#     down within a few seconds, at least half its roots turned up out of the
#     ground.
#  4. Pressing at the trunk's joints breaks it up: butt, middle and top and
#     the root plate, four pieces, the job done; every piece is a loose load.
#  5. The site save keeps it: a new world restored from the record has the
#     same pieces, lying where they lay.
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")

var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value:
		failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func _ticks(n: int) -> void:
	for _i in n:
		await physics_frame

# Lower the soil in a ring round the trunk, leaving a collar at it.
func _dig(earth, centre: Vector3, radius: float, depth: float) -> void:
	for j in earth.N:
		for i in earth.N:
			var p: Vector3 = earth.to_global(Vector3(earth.GRID_MIN.x + i * earth.CELL, 0, earth.GRID_MIN.y + j * earth.CELL))
			var r := Vector2(p.x - centre.x, p.z - centre.z).length()
			if r > radius or r < 0.6:
				continue
			var id: int = earth._idx(i, j)
			var floor_at: float = earth.meadow_level[id] - depth
			if floor_at < earth.height_values[id]:
				earth._set_height(id, floor_at)
	earth._rebuild_terrain(1000)

# A full press for `seconds`, 3 m up the trunk, pushing east.
func _press(world, g, seconds: float) -> void:
	var at: Vector3 = g.global_position + Vector3(-0.3, 3.0, 0.0)
	for _i in int(seconds * 120.0):
		if g.uprooted:
			return
		g.work(g.body_of["trunk_butt"], at, Vector3.RIGHT, world.GUM_PRESS_N / 120.0)
		await physics_frame

func _run() -> void:
	MEMORY.forget()
	var world = WORLD.instantiate()
	root.add_child(world)
	await _ticks(60)
	var g = world.gum
	check(g != null, "There is no gum in the yard")
	if g == null:
		_finish()
		return
	var c: Vector3 = g.global_position
	check(world.earth.has_position(c), "The gum is not in the dug yard: %s" % c)
	# 1.
	check(g.bodies.size() == 1 and g.bodies[0].freeze, "The gum does not stand as one frozen body")
	check(not g.bodies[0] in world.props, "The standing gum is in the loose-load list")
	check(g.exposed_share() < 0.05, "The roots start %.0f%% exposed" % (g.exposed_share() * 100.0))
	# 2.
	await _press(world, g, 10.0)
	check(not g.uprooted, "A press pushed the gum over with its roots buried (hold %.0f)" % g.anchorage())
	var buried := "buried: push %.0f against a hold of %.0f" % [g.push, g.anchorage()]
	# 3.
	_dig(world.earth, c, 3.4, 1.2)
	await _ticks(70)
	check(g.exposed_share() > 0.75, "Dug out, the roots are only %.0f%% exposed" % (g.exposed_share() * 100.0))
	var hold: float = g.anchorage()
	await _press(world, g, 10.0)
	check(g.uprooted, "Dug out (hold %.0f), a ten-second press did not put it over (push %.0f)" % [hold, g.push])
	await _ticks(720)
	var b: RigidBody3D = g.body_of["trunk_butt"]
	var up: float = b.global_basis.y.dot(Vector3.UP)
	# The roots' buried probe points, where they are now.
	var out := 0
	var all := 0
	for id in g.root_ids + ["root_plate"]:
		for sample in g.parts[id].get("anchor_samples_local_m", []):
			var at: Vector3 = g.body_of[id].global_transform * g._v(sample)
			all += 1
			if at.y > float(g.soil_height.call(at.x, at.z)):
				out += 1
	var turned := float(out) / maxf(all, 1)
	check(g.body_of["root_plate"] == b and g.body_of["trunk_top"] == b,
		"It did not go over in one piece: %d bodies" % g.bodies.size())
	check(up < 0.5, "Six seconds after going over it is still %.0f deg from upright" % rad_to_deg(acos(up)))
	check(turned >= 0.5, "Only %.0f%% of the roots are turned up out of the ground" % (turned * 100.0))
	check(b in world.props, "The fallen tree is not a loose load")
	var down := "over: %.0f deg from upright, %.0f%% of the roots out of the ground" % [rad_to_deg(acos(up)), turned * 100.0]
	# 4.
	var took := {}
	for id in g.TRUNKS:
		var body: RigidBody3D = g.body_of[id]
		var n := 0
		while g.body_of[id] == body and n < 120 * 20:
			var at: Vector3 = body.global_transform * g._v(g.parts[id]["connection_world_m"])
			g.work(body, at, Vector3.DOWN, world.GUM_PRESS_N / 120.0)
			n += 1
			await physics_frame
		took[id] = n / 120.0
		check(g.body_of[id] != body, "Pressing on %s for 20 s did not part it" % id)
	await _ticks(240)
	check(g.completed, "The trunk is cut three ways and the job is not done: %s" % g.hud_text())
	for body in g.bodies:
		if is_instance_valid(body) and not g.parts_in(body).is_empty() and not body.freeze:
			check(body in world.props, "%s is not a loose load" % body.name)
	var cut := "cut in %.1f / %.1f / %.1f s" % [took.get("trunk_butt", 0.0), took.get("trunk_mid", 0.0), took.get("trunk_top", 0.0)]
	# 5.
	var record: Dictionary = world._shed_record()
	check(record.has("gum"), "The site save has nothing for the gum")
	var pieces: int = record["gum"]["groups"].size() if record.has("gum") else 0
	var butt_at: Vector3 = g.body_of["trunk_butt"].global_position
	world.queue_free()
	await _ticks(5)
	var again = WORLD.instantiate()
	root.add_child(again)
	await _ticks(10)
	if record.has("gum") and again.gum != null:
		again.gum.restore(record["gum"])
		again._gum_loose()
		check(again.gum.completed and again.gum.uprooted, "Restored, the gum is not down and done")
		check(again.gum.record()["groups"].size() == pieces,
			"Restored with %d pieces, not %d" % [again.gum.record()["groups"].size(), pieces])
		check(again.gum.body_of["trunk_butt"].global_position.distance_to(butt_at) < 0.5,
			"The butt log came back %.2f m from where it lay" % again.gum.body_of["trunk_butt"].global_position.distance_to(butt_at))
	again.queue_free()
	await _ticks(5)
	print("GUM ", buried, " | dug out ", hold, " | ", down, " | ", cut, " | ", pieces, " pieces saved")
	_finish()

func _finish() -> void:
	MEMORY.forget()
	if failures.is_empty():
		print("GUM PASS")
		quit(0)
	else:
		for f in failures:
			push_error("GUM_FAIL " + f)
		print("GUM FAIL ", failures)
		quit(1)
