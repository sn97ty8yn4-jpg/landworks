# What is the heaviest block this machine can actually pick up?
#
# The block catalogue needs a density, and the brief for it was that the
# largest block should be JUST liftable with good technique - close in, blade
# down, boom hard up. That is a measurement, not a number to pick: it depends
# on the hydraulics, the linkage geometry, the counterweight and where the
# load hangs, all of which are modelled.
#
# The field battery's lift cases cannot answer it. They are a scripted
# handling cycle that holds a load and measures drift, and sweeping the
# payload through them moves the reported lift by 16 mm between 800 kg and
# 1,400 kg - they are not asking the machine for everything it has.
#
# So this asks directly. A block is set down at a good working radius, the
# strap takes it, the boom is commanded hard up with the arm drawn in, and
# the question is simply whether the block leaves the ground and stays up.
#
# Run it with --mass-kg= to test one mass, or let it walk the default sweep.
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const KIT = preload("res://landworks/scripts/block_kit.gd")

# A clean lift is the load clear of the ground and still clear at the end of
# the attempt. 0.25 m is unambiguous - it is past any settling or bounce, and
# it is enough to swing with.
const CLEAR_M := 0.25

func _initialize() -> void:
	call_deferred("_run")

func _attempt(world, mass_kg: float) -> Dictionary:
	var digger = world.digger
	var yard = world.block_yard
	# Good technique: blade down on the ground, and the load close in rather
	# than out at reach, which is where this machine has the least to give.
	digger.target_angles["blade"] = -0.42
	digger.target_angles["boom"] = -0.30
	digger.target_angles["arm"] = -1.65
	digger.target_angles["bucket"] = -1.10
	for _settle in range(180):
		await physics_frame

	var block: RigidBody3D = yard.spawn_next(Vector3.ZERO)
	if block == null:
		return {"lifted": false, "rise": 0.0, "reason": "bay full"}
	world.props.append(block)
	block.mass = mass_kg
	# The block starts SUSPENDED at the tooth, not sitting on the ground.
	#
	# The first version of this put it on the ground and hooked it there, and
	# nothing moved at any mass, 600 kg included - which the field battery
	# proves the machine handles. coupler.gd records why: the strap is a rigid
	# pin, and a pin to a body resting on the ground locks the boom through
	# the ground rather than loading it. That measured the ground, not the
	# machine. Hanging the load first asks the only question that matters -
	# can it hold this up, and can it raise it.
	var hook: Vector3 = digger.hook_point()
	block.global_transform = Transform3D(Basis(), hook)
	block.linear_velocity = Vector3.ZERO
	block.angular_velocity = Vector3.ZERO
	digger.strap.armed = true
	digger.update_strap(world.props)
	var hooked: bool = digger.strap.is_coupled()
	# Let it take up the load before measuring, so the reading is the machine
	# holding a weight rather than the first moment of catching it.
	for _take_up in range(120):
		digger.target_angles["boom"] = -0.30
		digger.target_angles["blade"] = -0.42
		await physics_frame
		yard.step(1.0 / 120.0)
	var floor_y: float = block.global_position.y

	# Everything it has: boom to the top of its band, arm drawn in to keep the
	# load close.
	var highest := floor_y
	for _pull in range(840):
		digger.target_angles["boom"] = 1.05
		digger.target_angles["arm"] = -1.75
		digger.target_angles["blade"] = -0.42
		await physics_frame
		yard.step(1.0 / 120.0)
		highest = maxf(highest, block.global_position.y)
	var held: float = block.global_position.y - floor_y

	var result := {
		"lifted": hooked and held >= CLEAR_M,
		"rise": held,
		"peak": highest - floor_y,
		"hooked": hooked,
		"tilt": rad_to_deg(digger.undercarriage.global_transform.basis.y
			.angle_to(Vector3.UP)),
	}
	digger.strap.release()
	world.props.erase(block)
	yard.release(block, false)
	yard.blocks.erase(block)
	block.queue_free()
	for _clear in range(30):
		await physics_frame
	return result

func _run() -> void:
	var world = WORLD.instantiate()
	root.add_child(world)
	for _boot in range(240):
		await physics_frame

	var masses: Array = [800.0, 1200.0, 1600.0, 2000.0, 2600.0]
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--mass-kg="):
			masses = [float(argument.trim_prefix("--mass-kg="))]

	var heaviest := 0.0
	for mass in masses:
		var outcome: Dictionary = await _attempt(world, float(mass))
		if bool(outcome["lifted"]):
			heaviest = maxf(heaviest, float(mass))
		print("BLOCK_LIFT mass_kg=%.0f hooked=%s rise_m=%.3f peak_m=%.3f"
			% [mass, str(outcome.get("hooked", false)),
			float(outcome.get("rise", 0.0)), float(outcome.get("peak", 0.0))],
			" lifted=", outcome["lifted"],
			" tilt_deg=%.2f" % float(outcome.get("tilt", 0.0)))
	var volume: Vector3 = KIT.size_of("Block_Full")
	var cubic: float = volume.x * volume.y * volume.z
	print("BLOCK_LIFT_LIMIT heaviest_lifted_kg=%.0f block_m3=%.3f"
		% [heaviest, cubic],
		" implied_density=%.0f" % (heaviest / maxf(cubic, 1e-6)),
		" current_density=", KIT.DENSITY,
		" current_full_kg=%.0f" % KIT.mass_of("Block_Full"))
	quit(0)
