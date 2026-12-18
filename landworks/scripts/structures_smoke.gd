# The farm's destructible structures (2026-12-18): every working shed is the
# derelict timber shed and services vehicles while half its roof stands;
# the Rural Reuse pack's lean-to, windbreak, stockyard, loading ramp and
# bridge stand in the world, frozen until something brings them down.
#
#  1. Four timber sheds, each owning its service bay, besides the old shed.
#  2. All five reuse structures, and nothing coming down at rest.
#  3. A damaged car is serviced in the yard's timber shed.
#  4. With the roof pulled down, that shed services nothing.
#  5. The car drives over the bridge without bringing a deck plank down.
#  6. A stockyard post knocked out takes what rests on it.
#  7. A structure's fallen pieces go into the site save and come back.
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

func _owner(world, name: String):
	for o in world.structures:
		if str(o.name) == name:
			return o
	return null

func _run() -> void:
	MEMORY.forget()
	var world = WORLD.instantiate()
	root.add_child(world)
	await _ticks(240)

	# 1. The sheds.
	var sheds := 0
	for bay in world.countryside.service_bays:
		if bay.size() > 3:
			sheds += 1
			check(is_instance_valid(bay[3]) and bay[3] != world.demolition,
				"The %s bay is owned by the old shed or nothing" % bay[2])
	check(sheds == 4, "%d service bays belong to a timber shed, not 4" % sheds)
	var yard = _owner(world, "TimberShed_FarmShed")
	check(yard != null, "There is no timber shed in the yard")
	if yard == null:
		_finish()
		return
	check(not yard.job and not yard.with_bay, "The yard shed is set up as a salvage job")
	check(yard.roof_share() == 1.0, "The yard shed starts with %.0f%% of its roof" % (yard.roof_share() * 100.0))

	# 2. The pack, standing still.
	var reuse := ["Reuse_lean_to", "Reuse_windbreak", "Reuse_stockyard", "Reuse_loading_ramp", "Reuse_timber_bridge"]
	for name in reuse:
		var o = _owner(world, name)
		check(o != null and o.bodies.size() > 20, "%s is missing or has too few pieces" % name)
	var fallen := 0
	for o in world.structures:
		if o != world.demolition:
			fallen += o.down.size()
	check(fallen == 0, "%d pieces came down with nothing touching them" % fallen)
	var standing_in_props := 0
	for o in world.structures:
		for id in o.bodies:
			if not o.down.has(id) and o.bodies[id] is RigidBody3D and o.bodies[id] in world.props:
				standing_in_props += 1
	check(standing_in_props == 0,
		"%d standing pieces are in the loose-load list the tick walks" % standing_in_props)

	# 3. Serviced in the timber shed.
	var car: RigidBody3D = world.car
	var cd = world.damages[2]
	world._select_machine(2)
	var bay_frame: Transform3D = world.countryside.service_bays[0][0]
	for bay in world.countryside.service_bays:
		if bay.size() > 3 and bay[3] == yard:
			bay_frame = bay[0]
	car.global_transform = Transform3D(bay_frame.basis, bay_frame * Vector3(0, 0.9, 0))
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	await _ticks(120)
	cd.take(30.0)
	var worn: float = cd.damage
	await _ticks(120)
	check(cd.damage < worn - 5.0, "A second in the yard's timber shed: damage %.1f -> %.1f%%" % [worn, cd.damage])
	var serviced := "serviced %.1f -> %.1f%%" % [worn, cd.damage]

	# 4. The roof down: no service. The car is moved out first, so nothing
	# falls on it.
	car.global_transform = Transform3D(bay_frame.basis, bay_frame * Vector3(0, 0.9, -12.0))
	car.linear_velocity = Vector3.ZERO
	await _ticks(30)
	for id in yard.parts:
		if str(yard.parts[id]["kind"]) in yard.ROOF_KINDS:
			yard.release(id)
	await _ticks(240)
	check(yard.roof_share() < world.SERVICE_ROOF_SHARE,
		"The roof is %.0f%% up after pulling it all down" % (yard.roof_share() * 100.0))
	check(world._bay_at(bay_frame.origin + Vector3.UP * 0.5) == "",
		"The yard shed still services with its roof down")
	var nearest: Array = world.nearest_shed(bay_frame.origin)
	check(nearest.is_empty() or nearest[0].distance_to(bay_frame.origin) > 1.0,
		"The yard shed with its roof down is still the nearest place to be serviced")
	var wrecked := "roof %.0f%%, service off" % (yard.roof_share() * 100.0)

	# 5. Over the bridge.
	var bridge = _owner(world, "Reuse_timber_bridge")
	var crossed := "no bridge"
	if bridge != null:
		cd.repair(100.0)
		var c: Vector3 = bridge.global_position
		# From the foot of the west approach: the paddock fence is 2 m past it.
		var start := Vector3(c.x - 8.3, world._ground_at(c.x - 8.3, c.z) + 0.9, c.z)
		car.global_transform = Transform3D(Basis.looking_at(Vector3.RIGHT), start)
		car.linear_velocity = Vector3.ZERO
		car.angular_velocity = Vector3.ZERO
		await _ticks(60)
		# Set down from 0.9 m, the car may land hard: only the crossing counts.
		var set_down: float = cd.damage
		var knocks_before: int = cd.knocks
		car.benchmark_enabled = true
		car.benchmark_throttle = 0.35
		var lowest := INF
		var made := false
		var knocked_at := ""
		for _i in 120 * 12:
			await physics_frame
			if cd.knocks > knocks_before and knocked_at == "":
				knocked_at = " at x %+.2f from the middle, y %.2f, %.1f km/h" % [car.global_position.x - c.x, car.global_position.y, car.speed_kmh]
			if absf(car.global_position.x - c.x) < 3.5:
				lowest = minf(lowest, car.global_position.y)
			# Clear of the deck (its end at 3.9 m, the car's tail 2.5 m behind
			# its middle) and stopped short of the paddock's east fence, 10 m
			# out, which it ran into at 8.4 m when it was let go further.
			if car.global_position.x > c.x + 6.5:
				made = true
				break
		car.benchmark_throttle = 0.0
		car.benchmark_brake = 1.0
		await _ticks(60)
		car.benchmark_brake = 0.0
		car.benchmark_enabled = false
		check(made, "The car did not get across the bridge: it is at x %.1f, the far side %.1f"
			% [car.global_position.x, c.x + 6.5])
		check(bridge.down.is_empty(), "Driving over the bridge brought %d pieces down" % bridge.down.size())
		check(lowest > c.y + 0.5, "The car dropped to %.2f m over the bridge, whose deck is at %.2f"
			% [lowest, c.y + 0.70])
		check(cd.damage - set_down < 0.01, "The car took %.1f%% (%d knocks) crossing the bridge%s"
			% [cd.damage - set_down, cd.knocks - knocks_before, knocked_at])
		crossed = "set down %.1f%%; " % set_down + "car crossed at %.2f m over a %.2f m deck, %d pieces down" % [lowest, c.y + 0.70, bridge.down.size()]

	# 6. A stockyard post.
	var yard_job = _owner(world, "Reuse_stockyard")
	var post_down := "no stockyard"
	if yard_job != null:
		var post := ""
		for id in yard_job.parts:
			if str(yard_job.parts[id]["kind"]) == "hardwood_post":
				post = id
				break
		yard_job.hit(yard_job.bodies[post], 1.0e9)
		await _ticks(10)
		check(yard_job.down.has(post) and yard_job.down.size() > 1,
			"Knocking out stockyard post %s brought %d pieces down" % [post, yard_job.down.size()])
		check(yard_job.bodies[post] in world.props, "A fallen post never joined the loose loads")
		post_down = "post %s took %d pieces down" % [post, yard_job.down.size()]
		# 7. Kept by the site save.
		await _ticks(360)
		var record: Dictionary = world._shed_record()
		check(record.has("structures") and record["structures"].has("Reuse_stockyard"),
			"The site save has nothing for the stockyard")
		var down_before: int = yard_job.down.size()
		world.queue_free()
		await _ticks(5)
		var again = WORLD.instantiate()
		root.add_child(again)
		await _ticks(30)
		var restored = _owner(again, "Reuse_stockyard")
		if restored != null and record.has("structures"):
			restored.restore(record["structures"]["Reuse_stockyard"])
			check(restored.down.size() == down_before,
				"The stockyard came back with %d pieces down, not %d" % [restored.down.size(), down_before])
		again.queue_free()
		await _ticks(5)

	print("STRUCTURES ", serviced, " | ", wrecked, " | ", crossed, " | ", post_down)
	_finish()

func _finish() -> void:
	MEMORY.forget()
	if failures.is_empty():
		print("STRUCTURES PASS")
		quit(0)
	else:
		for f in failures:
			push_error("STRUCTURES_FAIL " + f)
		print("STRUCTURES FAIL ", failures)
		quit(1)
