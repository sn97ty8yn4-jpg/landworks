# Global reset. Disturbs every machine, load and coupling, resets, and checks
# that the sandbox really is back at its start condition without the restore
# creating or destroying soil, and without the jump home being read as a cut.
extends SceneTree
const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")
var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	# Start from an unremembered site. The world restores whatever was left
	# here last time, and a save written by another gate - or by a run of this
	# suite that was cut short - is not the start condition this test is about.
	# Inheriting one put a block under the ground and read as a 10 m fall.
	MEMORY.forget()
	var world = WORLD.instantiate()
	root.add_child(world)
	await process_frame
	var digger = world.digger
	var earth = world.earth
	check(world.start_state.size() >= 9,
		"Reset snapshot covers only %d bodies" % world.start_state.size())
	# Let the scene settle first: the snapshot folds in the crate's drop and
	# the tray taking up on its hinge, so read it after that has happened.
	for _n in range(240):
		await physics_frame
	check(world.start_settled, "Start snapshot never folded in the settling")
	var snapshot: Dictionary = {}
	for body in world.start_state:
		snapshot[body] = Transform3D(world.start_state[body])

	# Disturb everything a player could disturb.
	world.hitch_coupler.release()
	digger.target_angles["boom"] = 0.9
	digger.target_angles["stick"] = -1.8
	digger.target_angles["bucket"] = 1.2
	digger.target_angles["blade"] = 0.25
	digger.target_angles["offset"] = 0.6
	digger.slew_target_rad = 1.1
	world.trailer.tip_target = 0.6
	for item in world.props:
		if is_instance_valid(item):
			item.global_position += Vector3(2.5, 0.0, 2.5)
			item.linear_velocity = Vector3.ZERO
	for _n in range(420):
		await physics_frame
	# Put soil in the bucket and in the tray so the restore has to deal with
	# carried material rather than an empty machine.
	var pad: Vector3 = earth.global_position
	var from := Vector3(pad.x - 0.6, earth.surface_height(pad) - 0.10, pad.z)
	var to := Vector3(pad.x + 0.3, earth.surface_height(pad) - 0.10, pad.z)
	earth.commit_cut(earth.propose_cut(from, to, 0.65, 0.24), 90000.0, 90000.0)
	var carried: float = earth.bucket_inventory.volume()
	check(carried > 0.0005, "Could not load the bucket before resetting")
	var moved := false
	for body in snapshot:
		if is_instance_valid(body) and body.global_position.distance_to(
				Vector3(snapshot[body].origin)) > 0.05:
			moved = true
	check(moved, "Nothing actually moved, so the reset proves nothing")
	check(not world.hitch_coupler.is_coupled(), "Hitch did not stay released")

	var dug_before: float = world.maximum_excavated_m3
	var extracted_before: float = earth.extracted_total_m3
	var mass_before: float = earth.mass_error_kg()
	var status: String = world.reset_machines()
	print("RESET status=", status, " count=", world.reset_count)

	# The restore itself must be exact, measured before any physics runs.
	var worst := 0.0
	for body in snapshot:
		if not is_instance_valid(body):
			continue
		worst = maxf(worst, body.global_position.distance_to(Vector3(snapshot[body].origin)))
	print("RESET_PLACEMENT worst_offset_m=", worst, " bodies=", snapshot.size())
	check(worst < 0.001, "A machine or load was not placed back at its start position")
	await physics_frame
	check(world.hitch_coupler.is_coupled(), "Reset did not re-couple the trailer")
	check(not digger.strap.is_coupled(), "Reset left the lifting strap attached")
	check(absf(float(world.trailer.tip_target)) < 0.001, "Reset left the tray commanded up")
	check(earth.bucket_inventory.volume() < 0.0005, "Reset left soil in the bucket")
	# The restore must not invent or destroy material, and the ground it dug
	# must still be dug: a reset is not an undo.
	print("RESET_SOIL mass_error_kg=", earth.mass_error_kg(),
		" released_m3=", carried, " dug_m3=", world.maximum_excavated_m3)
	check(earth.mass_error_kg() < maxf(mass_before, 0.0) + 1.0,
		"Reset did not conserve soil mass")
	check(earth.extracted_total_m3 >= extracted_before - 0.000001,
		"Reset rolled back the excavation record instead of leaving the ground as dug")
	# The jump home must never be read as a cut. That is a question about the
	# teleport, so it is measured over the few ticks either side of it: a
	# bucket swept metres home through a bank commits a large volume at once.
	# Over a longer window it also catches the bucket settling into the hole it
	# just dug and cutting a little more, which is the machine working, not the
	# restore misfiring — and with the arm now resting more folded, it does.
	for _n in range(10):
		await physics_frame
	var dug_jump: float = world.maximum_excavated_m3 - dug_before
	print("RESET_JUMP dug_m3=", dug_jump)
	check(dug_jump < 0.002,
		"The reset teleport was committed as an excavation of %.4f m3" % dug_jump)
	for _n in range(230):
		await physics_frame
	var dug_after: float = world.maximum_excavated_m3
	print("RESET_AFTER dug_m3=", dug_after, " delta_m3=", dug_after - dug_before,
		" mass_error_kg=", earth.mass_error_kg())
	# Settling afterwards is allowed, but a runaway is not.
	check(dug_after - dug_before < 0.120,
		"The machine kept cutting after the reset: %.4f m3" % (dug_after - dug_before))
	check(earth.mass_error_kg() < 1.0, "Soil mass drifted after the reset")
	# Settled, the machines must still be home rather than drifting off.
	# Machines must still be exactly where they were put. Loose loads may
	# settle, because some of them spawn clear of the ground and drop at
	# startup: reproducing that drop is the start condition, not a drift.
	var machines: Array = [world.tractor, world.trailer, world.trailer.tray,
		digger.undercarriage, digger.upper, digger.king_post, digger.boom,
		digger.stick, digger.bucket, digger.dozer_blade]
	# Wait for the machines to actually stop before asking whether they are
	# home. Restoring them sets a 9 tonne machine down on its tracks, and it
	# rocks for a few seconds afterwards; the bucket hangs 4.5 m out, so a
	# fraction of a degree of chassis roll swings it a long way. Measuring at a
	# fixed instant sampled that swing rather than any drift, and read anywhere
	# between 10 and 160 mm depending only on which part of it was caught.
	# Rest has to be sustained. A single tick under the threshold is also what
	# the far end of a swing looks like, where the machine is momentarily still
	# and furthest from home: waiting for that alone reported the worst moment
	# of the rock as though it were the settled position.
	var waited := 0
	var quiet := 0
	while waited < 1200 and quiet < 90:
		var fastest := 0.0
		for body in machines:
			if is_instance_valid(body):
				fastest = maxf(fastest, (body as RigidBody3D).linear_velocity.length())
		quiet = quiet + 1 if fastest < 0.02 else 0
		await physics_frame
		waited += 1
	print("RESET_REST settled_after_s=", String.num(float(waited) / float(
		Engine.physics_ticks_per_second), 2))
	# Averaged over a second rather than sampled once. A machine this size on
	# compliant track contacts never goes perfectly still — it idles with a
	# wobble well under 20 mm/s — and a single sample reports wherever in that
	# wobble the tick happened to fall. Drifting away means a persistent
	# offset, which is what the mean measures.
	var totals := {}
	var samples := 120
	for _n in range(samples):
		for body in snapshot:
			if not is_instance_valid(body):
				continue
			totals[body] = float(totals.get(body, 0.0)) + body.global_position.distance_to(
				Vector3(snapshot[body].origin))
		await physics_frame
	var worst_machine := 0.0
	var worst_load := 0.0
	var drifter := ""
	var loose_drifter := ""
	var loose_body: Node3D = null
	var loose_from := Vector3.ZERO
	for body in totals:
		var offset: float = float(totals[body]) / float(samples)
		if body in machines:
			if offset > worst_machine:
				worst_machine = offset
				drifter = str(body.name)
		else:
			if offset > worst_load:
				worst_load = offset
				loose_drifter = "%s at %s" % [body.name,
					str(body.global_position.snappedf(0.01))]
				loose_body = body
				loose_from = Vector3(snapshot[body].origin)
	print("RESET_SETTLED machine_offset_m=", worst_machine, " body=", drifter,
		" load_settle_m=", worst_load, " loose=", loose_drifter)
	check(worst_machine < 0.12, "A machine drifted away after the reset: " + drifter)
	# The field is the only ground there is - the landscape art carries no
	# colliders - so a body that is under it either started off the edge of
	# the field or fell through it. Say which.
	if is_instance_valid(loose_body):
		var on_field: bool = world.earth.has_position(loose_from)
		var ground: float = world.earth.surface_height(loose_from)
		var speed: float = 0.0
		if loose_body is RigidBody3D:
			speed = (loose_body as RigidBody3D).linear_velocity.length()
		print("RESET_DRIFTER body=", loose_body.name,
			" from=", loose_from.snappedf(0.01),
			" now=", loose_body.global_position.snappedf(0.01),
			" on_field=", on_field, " ground_y=", ground, " speed_mps=", speed)
	check(worst_load < 1.0,
		"A loose load did not stay near its start position: " + loose_drifter)
	for failure in failures: push_error(failure)
	print("RESET ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
