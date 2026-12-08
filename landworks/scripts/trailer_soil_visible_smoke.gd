# Dirt tipped into the trailer has to be VISIBLE in it.
#
# The tray has always COUNTED what lands in it. The number went up, the
# status line said so, and the tray stayed empty to look at - which is the
# complaint, twice. A load you cannot see is not a load.
#
# So this fills the tray through the real path - cut, release, caught by the
# registered container - and then looks at the visual: does it exist, is it
# switched on, is it actually above the tray floor and inside the tray rather
# than buried in the floor slab or hanging out of the side.
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")

var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _settle(ticks: int) -> void:
	for _n in range(ticks):
		await physics_frame

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	MEMORY.forget()
	var world = WORLD.instantiate()
	root.add_child(world)
	await _settle(420)
	var trailer = world.trailer
	var earth = world.earth
	check(world.trailer_bin >= 0, "The tray is not registered as a container")

	# A real load: cut the bank, then tip the bucket into the tray.
	var pad: Vector3 = earth.global_position
	# One pass at the pad lifts about a litre, so this takes as many as it
	# needs. A visible load is the point, not a realistic dig cycle - the
	# dig itself is measured by playable_dig_regression.
	var passes := 0
	while earth.bucket_inventory.volume() < 0.90 and passes < 400:
		var line: float = pad.z + 1.0 + fmod(float(passes) * 0.37, 6.0) - 3.0
		var here := Vector3(pad.x, 0.0, line)
		var deep: float = earth.surface_height(here) - 0.12
		earth.commit_cut(earth.propose_cut(
			Vector3(pad.x - 0.9, deep, line),
			Vector3(pad.x + 0.9, deep, line), 1.05,
			1.15 - earth.bucket_inventory.volume()), 90000.0, 90000.0)
		passes += 1
		if passes % 20 == 0:
			await physics_frame
	var carried: float = earth.bucket_inventory.volume()
	print("TRAILER_SOIL_CUT passes=", passes, " carried_m3=", carried)
	check(carried > 0.60, "Could not load the bucket: only %.3f m3 in %d passes"
		% [carried, passes])
	# Straight down into the middle of the tray, from just above the
	# boards, and poured rather than teleported: one call can only put
	# 800 parcels in the air, which is 0.60 m3, so the game pours it over
	# many ticks and so does this.
	var poured := 0.0
	for _tick in range(900):
		if earth.bucket_inventory.volume() <= 0.0001:
			break
		poured += earth.release_soil(
			trailer.tray.to_global(Vector3(0.0, 0.70, -1.093)),
			Vector3.DOWN, minf(earth.bucket_inventory.volume(), 0.01))
		await physics_frame
	await _settle(420)
	print("TRAILER_SOIL_POUR poured_m3=", poured,
		" left_in_bucket_m3=", earth.bucket_inventory.volume())

	var caught: float = earth.container_volume_m3(world.trailer_bin)
	print("TRAILER_SOIL caught_m3=%.3f of %.3f tipped" % [caught, carried])
	check(caught > poured * 0.80,
		"The tray only caught %.3f m3 of the %.3f m3 poured in" % [caught, poured])

	# Now the part nobody was checking: the visual.
	var load_visual: MeshInstance3D = world.rig_visuals.tray_load
	check(is_instance_valid(load_visual), "There is no tray load visual at all")
	if not is_instance_valid(load_visual):
		_finish()
		return
	print("TRAILER_SOIL_VISUAL visible=", load_visual.visible,
		" in_tree=", load_visual.is_visible_in_tree(),
		" has_mesh=", load_visual.mesh != null,
		" fill_step=", world.rig_visuals.tray_fill_step)
	check(load_visual.is_visible_in_tree(),
		"The tray has %.2f m3 in it and the load visual is switched off" % caught)
	check(load_visual.mesh != null,
		"The tray load visual has no mesh")
	if load_visual.mesh == null:
		_finish()
		return

	# Where is it? In the tray's own frame, so a tipped bin does not confuse
	# the measurement.
	var box: AABB = load_visual.mesh.get_aabb()
	var at: Vector3 = load_visual.position
	var low: float = at.y + box.position.y
	var high: float = at.y + box.position.y + box.size.y
	# The tray floor's top and the inside of the boards, from the trailer's
	# own numbers rather than copied in here.
	var floor_top: float = 0.04
	var inside_x: float = trailer.TRAY_SIZE.x * 0.5 - 0.05
	var widest: float = maxf(absf(at.x + box.position.x),
		absf(at.x + box.position.x + box.size.x))
	print("TRAILER_SOIL_PLACE low_y=%.3f high_y=%.3f floor_top=%.3f half_width=%.3f inside=%.3f"
		% [low, high, floor_top, widest, inside_x])
	# What matters is whether it can be SEEN, which means standing up
	# inside boards 0.34 m tall rather than merely existing. A trayful
	# of dirt that lies 50 mm deep in the bottom of a box you look down
	# into from a tractor seat is invisible, and that is the complaint.
	var board_h: float = 0.34
	var proud: float = high - floor_top
	var share: float = caught / 1.083
	print("TRAILER_SOIL_SEEN full=%.0f%% proud_m=%.3f board_m=%.2f"
		% [share * 100.0, proud, board_h])
	check(proud > board_h * 0.55 * share,
		"The tray is %.0f%% full and the dirt only stands %.3f m above the floor, inside %.2f m boards" % [share * 100.0, proud, board_h])
	check(low > floor_top - 0.06,
		"The load visual starts %.3f m below the tray floor, so its bottom is inside the slab" % (floor_top - low))
	check(widest <= inside_x + 0.02,
		"The load visual is %.2f m wide of centre against a %.2f m board"
			% [widest, inside_x])

	_finish()

func _finish() -> void:
	for failure in failures: push_error(failure)
	print("TRAILER_SOIL_VISIBLE ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
