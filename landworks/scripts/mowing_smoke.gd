# The mowing job end to end, in the real sandbox: pick the job from the job
# list, drive the tractor over the deck until it picks it up, start the PTO
# and drive into the long grass. Checks that grass is cut where the deck
# went (and only to its height), that clippings come off the chute and land
# beside it, that the linkage lifts the deck clear, that both cutting
# heights are offered, and that the deck can be dropped again.
#
# The tractor is driven on its benchmark inputs, the same physics path as
# a player's; nothing is placed but the start the job itself sets up.
extends SceneTree

const SANDBOX = preload("res://landworks/scenes/sandbox_world.tscn")
const GRADING = preload("res://landworks/scripts/grading_jobs.gd")

func _initialize() -> void:
	var sandbox := SANDBOX.instantiate()
	root.add_child.call_deferred(sandbox)
	call_deferred("_run", sandbox)

func _fail(code: int, why: String) -> void:
	push_error("MOWING_FAIL " + why)
	print("MOWING_FAIL ", why)
	quit(code)

func _run(sandbox: Node3D) -> void:
	for n in 5:
		await process_frame
	var grass: Node3D = sandbox.long_grass
	var deck: Node3D = sandbox.mower
	var tractor: RigidBody3D = sandbox.tractor
	if grass == null or deck == null:
		_fail(1, "no long grass or no deck")
		return
	var controls: int = sandbox.tractor_controls.parts.size()
	if controls < 4:
		_fail(2, "tractor controls bound %d of 4" % controls)
		return
	# Pick the mowing job from the job list, as the menu does.
	sandbox._pick_job(GRADING.JOBS.size())
	if not sandbox.mowing.active or sandbox.grading.active:
		_fail(3, "mowing job not the one in hand")
		return
	if grass.mown_fraction() > 0.01:
		_fail(4, "grass not long at the start: %.3f" % grass.mown_fraction())
		return
	for n in 30:
		await physics_frame
	# Drive forward over the deck.
	tractor.benchmark_enabled = true
	tractor.benchmark_throttle = 0.30
	var waited := 0.0
	while not deck.mounted and waited < 12.0:
		await physics_frame
		waited += 1.0 / 120.0
	if not deck.mounted:
		var space := tractor.get_world_3d().direct_space_state
		for off in [Vector3.ZERO, Vector3(0.45, 0, -0.7), Vector3(-0.41, 0, 0.7)]:
			var from := tractor.to_global(off)
			var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 2.0)
			q.exclude = [tractor.get_rid()]
			var hit := space.intersect_ray(q)
			print("MOWING_DEBUG under ", off, ": ", hit.get("collider"), " at ", hit.get("position"))
		print("MOWING_DEBUG speed_kmh=", tractor.speed_kmh, " throttle=", tractor.throttle_request,
			" freeze=", tractor.freeze, " sleeping=", tractor.sleeping, " controlled=", tractor.controlled)
		_fail(5, "deck not picked up driving over it (tractor at %s, deck at %s)" % [
			tractor.global_position, deck.model.global_position])
		return
	print("MOWING picked_up_after_s=%.2f" % waited)
	deck.toggle_pto()
	var peak_clippings := 0
	var peak_feed := 0.0
	var start_x := tractor.global_position.x
	waited = 0.0
	tractor.benchmark_throttle = 0.35
	while tractor.global_position.x < 4.0 and waited < 40.0:
		await physics_frame
		waited += 1.0 / 120.0
		peak_clippings = maxi(peak_clippings, deck.fx._grass.size())
		peak_feed = maxf(peak_feed, deck.last_feed)
	tractor.benchmark_throttle = 0.0
	tractor.benchmark_brake = 1.0
	for n in 120:
		await physics_frame
	var mown: int = grass.mown_cells
	var windrow := 0
	for k in grass.cols * grass.rows:
		if grass.windrow[k] > 0.0:
			windrow += 1
	print("MOWING drove_m=%.1f in %.1f s mown_cells=%d windrow_cells=%d scalped=%d feed=%.2f clippings_peak=%d" % [
		tractor.global_position.x - start_x, waited, mown, windrow, grass.scalped_cells, peak_feed, peak_clippings])
	if tractor.global_position.x < 0.0:
		_fail(6, "tractor did not get along the paddock (x %.1f)" % tractor.global_position.x)
		return
	# A 1.5 m deck over ~15 m of the paddock is three cells wide by ~30.
	if mown < 35:
		_fail(7, "too little cut: %d cells" % mown)
		return
	if windrow < 10:
		_fail(8, "no windrow off the chute: %d cells" % windrow)
		return
	if peak_clippings < 5:
		_fail(9, "no clippings came off the chute")
		return
	# Cut to height, not to the ground: what was cut stands at about 50 mm.
	var cut_heights := []
	for k in grass.cols * grass.rows:
		if grass.state[k] == grass.MOWN_A or grass.state[k] == grass.MOWN_B:
			cut_heights.append(grass.height[k])
	cut_heights.sort()
	var median: float = cut_heights[cut_heights.size() / 2]
	if median < 0.03 or median > 0.08:
		_fail(10, "cut to %.3f m, not to the 50 mm setting" % median)
		return
	# Both heights are there.
	deck.set_cut(1)
	if absf(deck.cut_height() - 0.10) > 0.001:
		_fail(11, "no high cut")
		return
	deck.set_cut(0)
	# The linkage lifts it clear.
	sandbox.rear_blade.set_meta("scripted_lift", true)
	sandbox.rear_blade.lift_command = 1.0
	for n in 120:
		await physics_frame
	sandbox.rear_blade.lift_command = 0.0
	if deck.lowered:
		_fail(12, "deck still down with the lift up (lift %.2f)" % sandbox.rear_blade.lift)
		return
	var raised: float = deck.raise_m
	# And drops it on the ground.
	deck.pto_on = false
	var said: String = deck.drop()
	if deck.mounted:
		_fail(13, "deck did not drop: " + said)
		return
	print("MOWING_PASS mown=%d windrow=%d median_cut_m=%.3f raised_m=%.2f hud=%s" % [
		mown, windrow, median, raised, sandbox.mowing.hud_text().replace("\n", " | ")])
	quit(0)
