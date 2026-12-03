# Can the machine stop, having been near the blocks?
#
# Reported as a sliding frenzy that would not stop once the blocks had been
# touched. Three causes were found by reading, and all three are fixed: the
# left stick drove the tracks through a raw axis read while the same stick was
# bound to the arm and the swing; a released trigger reporting -1 was read as
# a stick and held a track on; and the sandbox was handing every loose prop
# the ground's friction, which dropped a concrete block from the 0.74 it is
# cast with to 0.43 and gave a machine standing on one far less to push
# against than the track model thought it had.
#
# None of that is proof. This drives the machine, releases the controls, and
# measures how far it carries on - on open ground, and then having climbed a
# block. A machine that cannot stop shows up as a coast that does not end.
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const KIT = preload("res://landworks/scripts/block_kit.gd")

# What counts as stopped, and how long it is given to get there.
const STOPPED_MPS := 0.05
const COAST_TICKS := 360

var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

# Drives both tracks for `drive_ticks`, releases everything, and reports how
# far and how long the machine takes to come to rest.
func _coast(world, digger, drive_ticks: int) -> Dictionary:
	for _go in range(drive_ticks):
		digger.scripted_test = true
		digger.access_test = true
		await physics_frame
	# Controls released. Nothing is commanded from here on.
	digger.scripted_test = false
	digger.access_test = false
	var released: Vector3 = digger.undercarriage.global_position
	var settled := -1
	var top_speed := 0.0
	for tick in range(COAST_TICKS):
		await physics_frame
		var speed: float = Vector2(digger.undercarriage.linear_velocity.x,
			digger.undercarriage.linear_velocity.z).length()
		top_speed = maxf(top_speed, speed)
		if speed < STOPPED_MPS and settled < 0:
			settled = tick
	var drifted: Vector3 = digger.undercarriage.global_position - released
	return {
		"coast_m": Vector2(drifted.x, drifted.z).length(),
		"stopped_after_s": -1.0 if settled < 0 else float(settled) / 120.0,
		"peak_mps": top_speed,
	}

func _run() -> void:
	var world = WORLD.instantiate()
	root.add_child(world)
	world._select_machine(1)
	for _boot in range(300):
		await physics_frame
	var digger = world.digger
	var yard = world.block_yard

	# 1. Open ground. This is the control: whatever the machine does here is
	# what it does normally, and the block case has to match it.
	var clear: Dictionary = await _coast(world, digger, 240)
	print("BLOCK_TRACTION open_ground coast_m=%.3f stopped_after_s=%.2f peak_mps=%.2f"
		% [clear["coast_m"], clear["stopped_after_s"], clear["peak_mps"]])
	check(float(clear["stopped_after_s"]) >= 0.0,
		"The machine never stopped on open ground, so there is nothing to"
			+ " compare a block against")

	# 2. Put a block under the tracks and drive over it, then release.
	var ahead: Vector3 = digger.undercarriage.global_position \
		- digger.undercarriage.global_transform.basis.z * 3.2
	var size: Vector3 = KIT.size_of("Block_Low")
	var ramp: RigidBody3D = yard.add_block("Block_Low",
		Vector3(ahead.x, ahead.y - 0.2 + size.y * 0.5, ahead.z))
	check(ramp != null, "The yard would not make a block to drive over")
	world.props.append(ramp)
	for _settle in range(150):
		await physics_frame
		yard.step(1.0 / 120.0)

	var touched: Dictionary = await _coast(world, digger, 300)
	var moved: float = Vector2(ramp.global_position.x - ahead.x,
		ramp.global_position.z - ahead.z).length() if is_instance_valid(ramp) else 0.0
	print("BLOCK_TRACTION over_block coast_m=%.3f stopped_after_s=%.2f peak_mps=%.2f block_moved_m=%.3f"
		% [touched["coast_m"], touched["stopped_after_s"], touched["peak_mps"],
		moved])

	check(float(touched["stopped_after_s"]) >= 0.0,
		"The machine would not stop after driving over a block: it was still"
			+ " moving %.2f s after the controls were released"
			% (float(COAST_TICKS) / 120.0))
	# It is allowed to coast further having climbed something - that is real -
	# but not without limit, and not wildly more than it does on clean ground.
	check(float(touched["coast_m"]) < maxf(1.0, float(clear["coast_m"]) * 4.0),
		"Coasted %.3f m after a block against %.3f m on open ground"
			% [touched["coast_m"], clear["coast_m"]])

	# 3. The block it drove over keeps its own friction. The sandbox hands
	# loose props the friction of the ground they stand on, which for a
	# concrete block is the wrong number and is what made one skate.
	if is_instance_valid(ramp):
		var material: PhysicsMaterial = ramp.physics_material_override
		check(material != null and material.friction > 0.70,
			"A block is carrying friction %.2f, not the concrete it is cast"
				% (0.0 if material == null else material.friction)
				+ " with")
		print("BLOCK_TRACTION block_friction=",
			0.0 if material == null else material.friction)

	for failure in failures: push_error(failure)
	print("BLOCK_TRACTION ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
