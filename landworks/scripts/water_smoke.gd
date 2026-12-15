# Water, weather and animals.
#
#   1. the creek runs: a steady flow down its bed, what comes in goes out,
#      every litre accounted for, and none of it in the working yard
#   2. a storm fills a hole dug in the yard, level across, and nothing
#      else in the yard holds standing water
#   3. a hole dug below the ground water fills from below
#   4. a hull in the water raises it round itself and makes none
#   5. a trench opened from the creek lets it into a hole
#   6. the weather comes and goes, and wets and dries the ground
#   7. the tractor fords the creek: lifted, slowed, throwing spray, and out
#      the other side
#   8. cattle and kangaroos are out in the paddocks, never in the yard, and
#      move off from a machine
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")
const EARTH = preload("res://landworks/scripts/earthworks.gd")

var world: Node3D
var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value:
		failures.append(reason)
		push_error(reason)

func _initialize() -> void:
	call_deferred("_run")

func frames(count: int) -> void:
	for _n in range(count):
		await physics_frame

# Dig a round hole in the soil at a world point, flat floored, sides sloped.
func _hole(earth: Node3D, centre: Vector2, radius: float, deep: float) -> void:
	_shape(earth, func(p: Vector2) -> float:
		var d := p.distance_to(centre)
		return deep * (1.0 - smoothstep(radius * 0.6, radius, d)))

func _trench(earth: Node3D, a: Vector2, b: Vector2, half: float, deep: float) -> void:
	_shape(earth, func(p: Vector2) -> float:
		var t := clampf((p - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
		var d := p.distance_to(a + (b - a) * t)
		return deep * (1.0 - smoothstep(half, half + 0.8, d)))

func _shape(earth: Node3D, depth_at: Callable) -> void:
	for j in earth.N:
		for i in earth.N:
			var p: Vector3 = earth.to_global(Vector3(earth.GRID_MIN.x + i * earth.CELL, 0, earth.GRID_MIN.y + j * earth.CELL))
			var cut: float = depth_at.call(Vector2(p.x, p.z))
			if cut <= 0.001:
				continue
			var id: int = earth._idx(i, j)
			var floor_at: float = earth.meadow_level[id] - cut
			if floor_at < earth.height_values[id]:
				earth._set_height(id, floor_at)
	earth._rebuild_terrain(1000)

# The water's surface over a disc: lowest and highest, and the depth in the
# middle.
func _pool(water: Node3D, centre: Vector2, radius: float) -> Dictionary:
	var low := INF
	var high := -INF
	for k in 24:
		var a := TAU * k / 24.0
		for r in [0.0, radius * 0.3, radius * 0.6]:
			var p: Vector2 = centre + Vector2(cos(a), sin(a)) * r
			var top: float = water.surface_at(Vector3(p.x, 0, p.y))
			if top == -INF:
				continue
			low = minf(low, top)
			high = maxf(high, top)
	return {"low": low, "high": high, "depth": water.depth_at(Vector3(centre.x, 0, centre.y))}

func _yard_standing(water: Node3D, skip: Array) -> int:
	var wet := 0
	for c in water.active:
		if water.depth[c] < 0.02:
			continue
		var p: Vector2 = water._local(c)
		var at: Vector3 = water.earth.to_global(Vector3(p.x, 0, p.y))
		if absf(at.x) >= EARTH.YARD_HALF_X or at.z >= EARTH.YARD_SOUTH_Z - 20.0:
			continue
		# The yard's own hollows and banks may hold water; flat ground at
		# its own grade must not.
		var fine: Vector2i = water.earth._index_from_world(at)
		var grade: float = water.earth.meadow_level[water.earth._idx(fine.x, fine.y)]
		if water.ground[c] < grade - 0.03:
			continue
		var excused := false
		for spot in skip:
			if Vector2(at.x, at.z).distance_to(spot[0]) < float(spot[1]):
				excused = true
		if not excused:
			wet += 1
	return wet

func _run() -> void:
	MEMORY.forget()
	world = WORLD.instantiate()
	root.add_child(world)
	await frames(20)
	var earth: Node3D = world.earth
	var water: Node3D = world.water
	var weather: Node3D = world.weather
	check(water != null and weather != null and world.animals != null, "No water, weather or animals in the world")

	# --- 1. the creek ---
	water.prime(200.0)
	var in0: float = water.total_in_creek
	var out0: float = water.total_out_edge
	water.prime(60.0)
	var inflow: float = (water.total_in_creek - in0) / 60.0
	var outflow: float = (water.total_out_edge - out0) / 60.0
	check(absf(outflow - inflow) < inflow * 0.12,
		"The creek is not running steady: %.3f m3/s in, %.3f m3/s out" % [inflow, outflow])
	var shallowest := INF
	var deepest := 0.0
	var slowest := INF
	for z in [-55.0, -30.0, 0.0, 25.0, 45.0, 62.0]:
		var at := Vector3(EARTH.creek_centre_x(z + 20.0), 0, z)
		var d: float = water.depth_at(at)
		var v: Vector2 = water.velocity_at(at)
		shallowest = minf(shallowest, d)
		deepest = maxf(deepest, d)
		slowest = minf(slowest, v.y)
	check(shallowest > 0.12 and deepest < 0.7, "The creek's depth is off: %.2f to %.2f m" % [shallowest, deepest])
	check(slowest > 0.2 and slowest < 2.0, "The creek is not running downstream: slowest %.2f m/s" % slowest)
	check(_yard_standing(water, []) == 0, "There is water standing in the yard with no rain")
	check(absf(water.budget_error_m3()) < 0.05, "The water's books do not balance: %.3f m3" % water.budget_error_m3())
	print("WATER creek in=%.3f out=%.3f m3/s depth %.2f-%.2f m slowest=%.2f m/s step_ms=%.2f cells=%d" % [
		inflow, outflow, shallowest, deepest, slowest, water.last_step_ms, water.active.size()])

	# --- 1b. things in the creek's way ---
	# A wall of blocks set down across the creek: the water stops against it,
	# heaps on the face it strikes, banks up behind it and spills over. A
	# single block in the stream is gone round. Nothing made or lost.
	var wall_z := 10.0
	var wall_x: float = EARTH.creek_centre_x(wall_z + 20.0)
	var upstream := Vector3(wall_x, 0, wall_z - 3.0)
	var level_before: float = water.surface_at(upstream)
	var wall := StaticBody3D.new()
	var wall_shape := CollisionShape3D.new()
	var wall_box := BoxShape3D.new()
	# Right across the corridor, bank top to bank top.
	wall_box.size = Vector3(EARTH.creek_half_width(wall_z + 20.0) * 2.0 + 10.0, 2.4, 1.0)
	wall_shape.shape = wall_box
	wall.add_child(wall_shape)
	world.add_child(wall)
	wall.global_position = Vector3(wall_x, earth.surface_height(Vector3(wall_x, 0, wall_z)) + 0.3, wall_z)
	water.add_obstacle(wall)
	water._stand_obstacles()
	var face := false
	for n in 30:
		water.step(water.DT)
		var c: int = water._cell_at_world(Vector3(wall_x, 0, wall_z - 1.0))
		if c >= 0 and water._bow(c) > 0.0:
			face = true
	# The creek's 0.6 m3/s takes a while to fill the reach behind it.
	var rises: Array = []
	for n in 4:
		water.prime(30.0)
		rises.append(snappedf(water.surface_at(upstream) - level_before, 0.01))
	var level_dammed: float = water.surface_at(upstream)
	var below: float = water.depth_at(Vector3(wall_x, 0, wall_z + 4.0))
	print("WATER dam rise over 30 s steps: ", rises)
	check(level_dammed - level_before > 0.2 and below < 0.03,
		"Water does not bank up behind a wall across the creek: %+.2f m, %.2f m past it" % [level_dammed - level_before, below])
	check(face, "The creek does not heap on the face of the wall it strikes")
	check(absf(water.budget_error_m3()) < 0.08, "Damming the creek made or lost water: %.3f m3" % water.budget_error_m3())
	print("WATER dammed rise_m=%.2f face=%s below_m=%.2f" % [level_dammed - level_before, face, below])
	water.remove_obstacle(wall)
	wall.queue_free()
	water.prime(150.0)
	var level_after: float = water.surface_at(upstream)
	check(absf(level_after - level_before) < 0.08,
		"The creek did not drain back once the wall was lifted: %+.2f m" % (level_after - level_before))

	# --- 2. a storm fills a hole ---
	var pond := Vector2(-24.0, -8.0)
	_hole(earth, pond, 6.0, 1.4)
	water._read_changed_ground()
	weather.set_state(weather.STORM)
	for n in 90:
		weather.step(1.0)
	check(weather.rain > 0.9, "A storm brings no rain: %.2f" % weather.rain)
	check(weather.wet > 0.5, "The ground does not wet in the rain: %.2f" % weather.wet)
	var routed_at := Time.get_ticks_usec()
	water._route_runoff()
	print("WATER runoff routing ms=%.1f sinks=%d" % [(Time.get_ticks_usec() - routed_at) / 1000.0, water._sinks.size()])
	water.prime(150.0)
	var filled := _pool(water, pond, 4.0)
	check(float(filled["depth"]) > 0.25, "The storm did not fill the hole: %.2f m" % filled["depth"])
	check(float(filled["high"]) - float(filled["low"]) < 0.03,
		"The pond is not level: %.3f m across" % (float(filled["high"]) - float(filled["low"])))
	check(_yard_standing(water, [[pond, 7.0]]) == 0, "The flat yard holds standing water in the rain")
	print("WATER storm pond depth=%.2f level_spread=%.3f rain_in=%.1f m3" % [
		filled["depth"], float(filled["high"]) - float(filled["low"]), water.total_in_rain])
	weather.set_state(weather.FINE)
	for n in 400:
		weather.step(1.0)
	check(weather.rain < 0.01 and weather.wet < 0.2, "It does not clear: rain %.2f wet %.2f" % [weather.rain, weather.wet])

	# --- 3. ground water ---
	var well := Vector2(-30.0, -40.0)
	_hole(earth, well, 3.5, 2.9)
	water._read_changed_ground()
	var seep0: float = water.total_in_seep
	water.prime(60.0)
	var well_depth: float = water.depth_at(Vector3(well.x, 0, well.y))
	check(water.total_in_seep - seep0 > 0.2 and well_depth > 0.05,
		"A hole dug below the ground water stays dry: %.2f m3 in, %.2f m deep" % [water.total_in_seep - seep0, well_depth])
	print("WATER seep in=%.2f m3 well_depth=%.2f" % [water.total_in_seep - seep0, well_depth])

	# --- 4. displacement ---
	var before := _pool(water, pond, 3.0)
	var volume_before: float = water.volume_m3()
	var lifted := 0
	var pushed := 0.0
	for c in water.active:
		var p: Vector2 = water._local(c)
		var at: Vector3 = earth.to_global(Vector3(p.x, 0, p.y))
		if Vector2(at.x, at.z).distance_to(pond) < 1.4 and water.depth[c] > 0.3:
			water.held[c] = 0.25
			water.sf[c] = water.ground[c] + water.held[c] + water.depth[c]
			water._wake.append(c)
			pushed += 0.25 * water.AREA
			lifted += 1
	water.prime(20.0)
	var after := _pool(water, pond, 3.0)
	var risen: float = float(after["low"]) - float(before["low"])
	check(lifted > 0 and risen > 0.005, "Something standing in the pond does not raise it: %+.3f m" % risen)
	check(absf(water.budget_error_m3()) < 0.08, "Displacing water made or lost some: %.3f m3" % water.budget_error_m3())
	for c in water.active:
		water.held[c] = 0.0
		water.sf[c] = water.ground[c] + water.depth[c]
	print("WATER displaced m3=%.2f risen_m=%.3f volume_change=%.3f" % [pushed, risen, water.volume_m3() - volume_before])

	# --- 5. a trench from the creek ---
	var dam := Vector2(38.0, 20.0)
	_hole(earth, dam, 5.0, 1.3)
	water._read_changed_ground()
	water.prime(30.0)
	var dry_dam: float = water.depth_at(Vector3(dam.x, 0, dam.y))
	var creek_x: float = EARTH.creek_centre_x(dam.y + 20.0)
	_trench(earth, dam, Vector2(creek_x - 1.0, dam.y), 0.6, 1.1)
	water._read_changed_ground()
	water.prime(150.0)
	var wet_dam: float = water.depth_at(Vector3(dam.x, 0, dam.y))
	check(dry_dam < 0.02 and wet_dam > 0.25, "The trench did not let the creek into the hole: %.2f then %.2f m" % [dry_dam, wet_dam])
	print("WATER diversion dam_depth before=%.2f after=%.2f" % [dry_dam, wet_dam])
	check(absf(water.budget_error_m3()) < 0.1, "The water's books do not balance after the earthworks: %.3f m3" % water.budget_error_m3())

	# --- 7. the tractor fords the creek ---
	var tractor: RigidBody3D = world.tractor
	# Off the trailer first: it stays parked in the yard.
	if world.hitch_coupler != null and world.hitch_coupler.is_coupled():
		world.hitch_coupler.release()
	await frames(10)
	water.peak_step_ms = 0.0
	var ford_z := 3.0
	var ford_from := Vector3(51.0, 0, ford_z)
	tractor.global_transform = Transform3D(Basis(Vector3.UP, -PI * 0.5),
		Vector3(ford_from.x, earth.surface_height(ford_from) + 0.8, ford_z))
	tractor.linear_velocity = Vector3.ZERO
	tractor.angular_velocity = Vector3.ZERO
	await frames(120)
	tractor.benchmark_enabled = true
	tractor.benchmark_throttle = 0.8
	var entry: Dictionary = {}
	for e in water.bodies:
		if e["body"] == tractor:
			entry = e
	var deepest_ford := 0.0
	var most_lift := 0.0
	var most_drag := 0.0
	var sprayed := false
	var held_seen := false
	var worst_jump := 0.0
	var crossed := false
	for n in 120 * 30:
		await physics_frame
		deepest_ford = maxf(deepest_ford, float(entry["wet"]))
		most_lift = maxf(most_lift, float(entry["lift"]))
		most_drag = maxf(most_drag, Vector3(entry["drag"]).length())
		sprayed = sprayed or (entry["spray"] as GPUParticles3D).emitting
		worst_jump = maxf(worst_jump, absf(tractor.linear_velocity.y))
		if not held_seen:
			for c in water._held_cells:
				if water.held[c] > 0.0:
					held_seen = true
		if tractor.global_position.x > 67.0:
			crossed = true
			break
	tractor.benchmark_throttle = 0.0
	print("WATER during ford step_ms last=%.2f peak=%.2f cells=%d" % [water.last_step_ms, water.peak_step_ms, water.active.size()])
	check(deepest_ford > 0.1, "The tractor never got its feet wet: %.2f m" % deepest_ford)
	check(most_lift > 100.0 and most_drag > 20.0, "The creek neither lifts nor slows the tractor: %.0f N up, %.0f N drag" % [most_lift, most_drag])
	check(sprayed, "The tractor throws no spray wading the creek")
	check(held_seen, "The tractor does not push the water aside")
	check(worst_jump < 2.5, "The water threw the tractor about: %.2f m/s up or down" % worst_jump)
	check(crossed, "The tractor did not get across the creek: stopped at x=%.2f" % tractor.global_position.x)
	print("WATER ford wet_m=%.2f lift_n=%.0f drag_n=%.0f spray=%s pushed=%s jump=%.2f crossed=%s x=%.1f" % [
		deepest_ford, most_lift, most_drag, sprayed, held_seen, worst_jump, crossed, tractor.global_position.x])

	# --- 8. animals ---
	var animals: Node3D = world.animals
	# The kangaroos were taken out of the paddocks; the cattle remain.
	check(animals.count_of("cattle") >= 24 and animals.count_of("roo") == 0,
		"Animals: %d cattle (want 24+), %d kangaroos (want none)" % [animals.count_of("cattle"), animals.count_of("roo")])
	for n in 600:
		animals.step(1.0 / 20.0)
	var in_yard := 0
	for a in animals.herd:
		var p: Vector2 = a["pos"]
		if absf(p.x) < 47.0 and p.y < 52.0 and p.y > -71.0:
			in_yard += 1
	check(in_yard == 0, "%d animals have got into the yard" % in_yard)
	# A cow, and a machine coming up to her.
	var cow: Dictionary = {}
	for a in animals.herd:
		if a["kind"] == "cattle" and a["herd"] == 0:
			cow = a
			break
	tractor.global_transform = Transform3D(Basis(Vector3.UP, PI), Vector3(10.0, earth.surface_height(Vector3(10, 0, 50)) + 0.8, 50.0))
	tractor.linear_velocity = Vector3.ZERO
	cow["pos"] = Vector2(10.0, 55.5)
	cow["state"] = "graze"
	cow["timer"] = 30.0
	await frames(10)
	for n in 120:
		animals.step(1.0 / 20.0)
	var moved_off: float = Vector2(cow["pos"]).distance_to(Vector2(10.0, 50.0))
	check(moved_off > 8.0, "A cow stood her ground beside the tractor: %.1f m off" % moved_off)
	print("ANIMALS cattle=%d roos=%d in_yard=%d cow_moved_to_m=%.1f" % [
		animals.count_of("cattle"), animals.count_of("roo"), in_yard, moved_off])

	if failures.is_empty():
		print("WATER PASS")
		quit(0)
	else:
		print("WATER FAIL ", failures)
		quit(1)
