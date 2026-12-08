# A body that ends up under the field comes back.
#
# The soil collider is a single HeightMapShape3D and Godot 4.6 has no partial
# update for one, so every change to the ground replaces the whole shape.
# Bodies resting on it fall through when that happens: reset_smoke, which
# cuts and releases soil, loses six to eight loose bodies every run - on an
# unmodified tree as well as a changed one - while a boot that leaves the
# ground alone loses none, which is why the count below is recorded and not
# asserted. They come to rest on bedrock at -10 m and stay there, and
# because a heightfield has no underside nothing will ever push them back up.
# A block put down in the yard just quietly stops existing.
#
# This had been hiding behind reset_smoke, which only watches the last second
# of its run and so noticed roughly one time in three - which reads as a
# flaky test rather than as blocks falling out of the world.
#
# So: put a body under the field deliberately and check it is returned to the
# surface, and check the things that are legitimately below the surface are
# left where they are.
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")

var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func _settle(ticks: int) -> void:
	for _n in range(ticks):
		await physics_frame

func _run() -> void:
	MEMORY.forget()
	var world = WORLD.instantiate()
	root.add_child(world)
	await _settle(420)

	# The boot itself loses bodies through the floor. Recording the count
	# rather than asserting a number: it is a property of the engine's
	# heightfield handling, not something this project controls, and the
	# point of the check below is that they are all recovered.
	print("SUNKEN_BOOT recovered_during_boot=", world.sunken_recovered)

	var block: RigidBody3D = world.block_yard.add_block("Block_Half",
		world.block_yard.global_position + Vector3(2.0, 1.0, 2.0))
	check(block != null, "Could not make a block for the test")
	world.props.append(block)
	await _settle(240)

	# Now put it under the ground, exactly as a collider swap does.
	var at: Vector3 = block.global_position
	var ground: float = world.earth.surface_height(at)
	var under := at
	under.y = ground - 5.0
	var sunk: Transform3D = block.global_transform
	sunk.origin = under
	block.global_transform = sunk
	block.linear_velocity = Vector3.ZERO
	var before: int = world.sunken_recovered
	print("SUNKEN_PUT_UNDER at_y=%.2f ground_y=%.2f" % [under.y, ground])

	# The sweep runs every SUNKEN_SWEEP_TICKS, so give it a clear margin.
	await _settle(120)
	var now: float = block.global_position.y
	var here: float = world.earth.surface_height(block.global_position)
	print("SUNKEN_RECOVERED y=%.2f ground_y=%.2f lifts=%d" % [
		now, here, world.sunken_recovered - before])
	check(world.sunken_recovered > before,
		"Nothing was recovered after a block was put 5 m under the field")
	check(now > here - world.SUNKEN_M,
		"The block is still %.2f m under the field" % (here - now))

	# And it settles there rather than being held up or thrown.
	await _settle(240)
	var rest: float = block.global_position.y
	print("SUNKEN_SETTLED y=%.2f speed_mps=%.3f" % [
		rest, block.linear_velocity.length()])
	check(rest > world.earth.surface_height(block.global_position) - 1.0,
		"The recovered block sank straight back through the field")
	check(block.linear_velocity.length() < 0.6,
		"The recovered block is still moving at %.2f m/s"
			% block.linear_velocity.length())

	# A machine's own parts must never be touched: a bucket below the surface
	# is what digging IS, and lifting one would fight the dig.
	var digger = world.digger
	var bucket_y: float = digger.bucket.global_position.y
	digger.target_angles["boom"] = -0.9
	await _settle(240)
	print("SUNKEN_LEAVES_MACHINES bucket_moved_m=%.2f" % absf(
		digger.bucket.global_position.y - bucket_y))
	check(digger.bucket.global_position.y < bucket_y + 4.0,
		"The excavator's bucket was lifted by the recovery sweep")

	for failure in failures: push_error(failure)
	print("SUNKEN_RECOVERY ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
