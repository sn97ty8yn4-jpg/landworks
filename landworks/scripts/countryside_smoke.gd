# The countryside past the yard: rolling paddocks, fences, trees, buildings.
#
#   1. the working yard is exactly the ground it was - no rise anywhere a
#      test cuts, pushes or measures, and grass still reads as grass there
#   2. the paddocks do roll, and stay gentle enough to work
#   3. the painted country past the edge meets the world without a seam
#   4. it is all there: fences, trees, buildings, and solid where reachable
#   5. a fence stops the tractor, and the tractor climbs into a paddock
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")
const EARTH = preload("res://landworks/scripts/earthworks.gd")
const COUNTRY = preload("res://landworks/scripts/countryside.gd")

var world: Node3D
var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func frames(count: int) -> void:
	for _n in range(count):
		await physics_frame

func _run() -> void:
	MEMORY.forget()
	var started := Time.get_ticks_msec()
	world = WORLD.instantiate()
	root.add_child(world)
	var built_ms := Time.get_ticks_msec() - started
	await frames(30)
	var earth = world.earth
	var country = world.countryside

	# --- 1. the yard is untouched ---
	var yard_rise := 0.0
	var x := -EARTH.YARD_HALF_X
	while x <= EARTH.YARD_HALF_X:
		var z := EARTH.GRID_MIN.y
		while z <= EARTH.YARD_SOUTH_Z:
			yard_rise = maxf(yard_rise, EARTH.landform_rise(x, z))
			z += 0.9
		x += 0.9
	check(yard_rise == 0.0, "The rolling ground reaches into the working yard (%.3f m)" % yard_rise)
	var meadow_off := 0
	for j in range(earth.N):
		for i in range(earth.N):
			var p: Vector2 = EARTH.GRID_MIN + Vector2(i, j) * EARTH.CELL
			if absf(p.x) < EARTH.YARD_HALF_X and p.y < EARTH.YARD_SOUTH_Z and absf(earth.meadow_level[i + j * earth.N] - EARTH.BASE_HEIGHT) > 1e-6:
				meadow_off += 1
	check(meadow_off == 0, "%d yard cells have moved off the yard level" % meadow_off)

	# --- 2. the paddocks roll, gently ---
	var highest := 0.0
	var steepest := 0.0
	x = EARTH.GRID_MIN.x
	while x < 70.0:
		var z := EARTH.GRID_MIN.y
		while z < 90.0:
			var h := EARTH.landform_rise(x, z)
			highest = maxf(highest, h)
			var gx := (EARTH.landform_rise(x + 0.45, z) - h) / 0.45
			var gz := (EARTH.landform_rise(x, z + 0.45) - h) / 0.45
			steepest = maxf(steepest, rad_to_deg(atan(Vector2(gx, gz).length())))
			z += 0.45
		x += 0.45
	check(highest > 1.0, "The paddocks barely roll: highest %.2f m" % highest)
	check(steepest < 13.0, "A paddock slope is too steep to work: %.1f deg" % steepest)
	print("COUNTRYSIDE hills highest_m=%.2f steepest_deg=%.1f" % [highest, steepest])

	# --- 3. no seam at the edge of the world ---
	var low: Vector2 = COUNTRY.grid_min()
	var high: Vector2 = COUNTRY.grid_max()
	var worst_seam := 0.0
	for k in range(200):
		var t := float(k) / 199.0
		for edge in [Vector2(low.x, lerpf(low.y, high.y, t)),
				Vector2(high.x, lerpf(low.y, high.y, t)),
				Vector2(lerpf(low.x, high.x, t), low.y),
				Vector2(lerpf(low.x, high.x, t), high.y)]:
			var inner: float = earth.surface_height(Vector3(edge.x, 0, edge.y))
			worst_seam = maxf(worst_seam, absf(COUNTRY.outer_height(edge.x, edge.y) - inner))
	check(worst_seam < 0.08, "The painted country steps away from the world's edge by %.2f m" % worst_seam)

	# --- 4. it is all there ---
	var stats: Dictionary = country.stats
	print("COUNTRYSIDE built_ms=", built_ms, " stats=", stats)
	check(int(stats["buildings"]) >= 10, "Too few buildings: %d" % stats["buildings"])
	# Supplied models (assets/nature) stand in for drawn fence parts, so
	# the fences are measured by length; the far timbered ranges went back
	# to the painted panorama, so the trees are those of the near country.
	# Halved by request (2026-12-15) for speed on integrated graphics, with
	# each tree's canopy kept dense: 750 became about 375.
	check(int(stats["trees"]) >= 300, "Too few trees: %d" % stats["trees"])
	check(float(stats["fence_m"]) >= 3000.0, "Too little fence: %d m" % int(stats["fence_m"]))
	# The drawn granite outcrops were removed with the other drawn props.
	check(int(stats["rocks"]) == 0, "Drawn boulders are back: %d" % stats["rocks"])
	# The iron sheds became the destructible timber shed (2026-12-18), which
	# the sandbox raises on each site the country keeps for one.
	var sheds: int = int(stats.get("model_sheds", 0)) + country.timber_sheds.size()
	check(sheds >= 7, "The supplied sheds are not standing in for the drawn ones: %d" % sheds)
	check(float(stats["solid_fence_m"]) > 150.0, "Too little solid fence inside the world: %.0f m" % stats["solid_fence_m"])
	check(int(stats["solid_trees"]) >= 3, "No solid trees in the paddocks")
	check(world.get_node_or_null("Countryside/FarmShed") != null, "The farm shed is missing")
	check(world.get_node_or_null("Countryside/River") != null, "The river is missing")
	check(not _has_collision(country, country), "Something out past the drivable country has collision")
	# The drivable country is real ground: down on the drawn surface by the
	# river, on the river's bed, and on a far paddock; nothing past the
	# boundary wall.
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	for spot: Vector2 in [Vector2(COUNTRY.river_x(30.0) - 20.0, 30.0), Vector2(COUNTRY.river_x(-40.0), -40.0),
			Vector2(-150.0, -130.0), Vector2(170.0, 170.0)]:
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(spot.x, 60.0, spot.y), Vector3(spot.x, -60.0, spot.y)))
		var drawn: float = COUNTRY.outer_height(spot.x, spot.y)
		check(not hit.is_empty() and absf(float(hit["position"].y) - drawn) < 0.15,
			"No solid ground at %s (drawn at %.2f, hit %s)" % [spot, drawn, hit.get("position", "nothing")])
	var past := COUNTRY.DRIVE_HALF_M + COUNTRY.DRIVE_WALL_M + 3.0
	var beyond := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(past, 60.0, 0.0), Vector3(past, -60.0, 0.0)))
	check(beyond.is_empty(), "There is ground past the drivable country's boundary")

	# --- 5. a fence stops the tractor; the tractor climbs a paddock ---
	# Fences give way to a vehicle driven into them faster than
	# FENCE_GIVES_MPS (damage_smoke drives through one); pushed into at a
	# crawl, one holds. This is the crawl: the run-up is short and the
	# throttle low, and the speed it meets the rails at is checked, so the
	# fence is shown holding a tractor that has not broken it.
	var tractor: RigidBody3D = world.tractor
	world.hitch_coupler.release()
	await frames(10)
	# Facing south (+z) down the lane, short of the fence at z = 52.5 but off
	# the gate, so it drives square into the rails.
	var lane_x := 14.0
	var start_z := 49.5
	var start_h: float = earth.surface_height(Vector3(lane_x, 0, start_z))
	tractor.global_transform = Transform3D(Basis(Vector3.UP, PI), Vector3(lane_x, start_h + 0.8, start_z))
	tractor.linear_velocity = Vector3.ZERO
	tractor.angular_velocity = Vector3.ZERO
	await frames(90)
	tractor.benchmark_enabled = true
	tractor.benchmark_throttle = 0.3
	var fastest := 0.0
	for _i in 720:
		await physics_frame
		fastest = maxf(fastest, tractor.linear_velocity.length())
	check(fastest < world.FENCE_GIVES_MPS,
		"The crawl into the fence ran at %.2f m/s, fast enough to break it" % fastest)
	var stopped_at: float = tractor.global_position.z
	check(stopped_at < 52.5 - 0.9, "The tractor went through the fence: reached z=%.2f" % stopped_at)
	check(stopped_at > 49.0, "The tractor never reached the fence: z=%.2f" % stopped_at)
	# Now through the gate and up the slope beyond it.
	tractor.benchmark_throttle = 0.0
	await frames(60)
	# Past the stacked blocks at (0, 44), lined up on the gate.
	tractor.global_transform = Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, earth.surface_height(Vector3(0, 0, 50.5)) + 0.8, 50.5))
	tractor.linear_velocity = Vector3.ZERO
	tractor.angular_velocity = Vector3.ZERO
	await frames(90)
	var foot_h: float = tractor.global_position.y
	tractor.benchmark_throttle = 0.6
	var climbed := 0.0
	# Up the slope, stopping well short of the world's south edge.
	for _n in range(1200):
		await physics_frame
		climbed = maxf(climbed, tractor.global_position.y - foot_h)
		if tractor.global_position.z > 65.0:
			break
	tractor.benchmark_throttle = 0.0
	var reached: float = tractor.global_position.z
	print("COUNTRYSIDE wall_stop_z=%.2f lane_reached_z=%.2f climbed_m=%.2f" % [stopped_at, reached, climbed])
	check(reached > 60.0, "The tractor did not get far into the paddock: z=%.2f" % reached)
	check(climbed > 0.6, "The tractor never climbed: %.2f m" % climbed)

	if failures.is_empty():
		print("COUNTRYSIDE PASS")
		quit(0)
	else:
		for f in failures:
			push_error(f)
		print("COUNTRYSIDE FAIL ", failures)
		quit(1)

# True if a collider stands where nothing can reach it: past the drivable
# country (its boundary wall stands DRIVE_WALL_M outside the fence).
# Out to there the country is real ground (it was once only the lanes).
func _has_collision(node: Node, country: Node) -> bool:
	if node is CollisionShape3D:
		var at: Vector3 = (node as CollisionShape3D).global_position
		if not COUNTRY.in_drive(at.x, at.z, -(COUNTRY.DRIVE_WALL_M + 1.0)):
			print("COUNTRYSIDE stray collider at ", at, " ", node.get_parent().name)
			return true
	for child in node.get_children():
		if _has_collision(child, country):
			return true
	return false
