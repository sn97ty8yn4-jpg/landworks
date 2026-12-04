# The site comes back, and only a deliberate act throws it away.
#
# Dig a hole, stack a block, save, throw the whole world away and build a
# fresh one. The hole and the block have to be there. Then wipe it on purpose
# and the ground has to come back as it ships.
#
# The world is genuinely rebuilt between the two halves rather than reloaded
# in place, because that is what closing and reopening the game does, and an
# in-place check would pass on data that never reached the file at all.
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")

# How deep a hole has to survive to count as remembered.
const DUG_M := 0.40

var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func _settle(ticks: int) -> void:
	for _n in range(ticks):
		await physics_frame

func _run() -> void:
	# Start from nothing remembered, so the first half is a known site.
	MEMORY.forget()

	var world = WORLD.instantiate()
	root.add_child(world)
	await _settle(240)
	var earth = world.earth

	# Cut a hole somewhere flat and remember where the ground was.
	var at := Vector3(-2.8, 0.34, -21.4)
	var before: float = earth.surface_height(at)
	var dug := 0.0
	for _cut in range(140):
		var took: Dictionary = earth.cut_sweep(at, at + Vector3(0.4, 0, 0),
			0.76, 0.5)
		dug += float(took["volume_m3"])
	await _settle(120)
	var after_dig: float = earth.surface_height(at)
	var depth: float = before - after_dig
	check(depth > DUG_M, "Only dug %.3f m, so there is no hole to remember"
		% depth)

	# Put a block somewhere it can be found again.
	var marker: RigidBody3D = world.block_yard.add_block("Block_Half",
		Vector3(6.0, 1.2, 14.0))
	check(marker != null, "Could not place a block to remember")
	var blocks_before: int = world.block_yard.blocks.size()
	# Let it come to rest FIRST, then note where it is. Reading the position
	# at the moment it is made and saving after it has fallen compares two
	# different places and reads as the block having gone missing.
	await _settle(180)
	var marker_at: Vector3 = marker.global_position

	check(MEMORY.save_site(earth, world.block_yard), "The site would not save")
	check(MEMORY.exists(), "Saving left no file behind")

	# Close the game, as far as this process can: throw the world away and
	# build a new one from the scene.
	world.free()
	await _settle(10)
	var reopened = WORLD.instantiate()
	root.add_child(reopened)
	await _settle(300)
	var fresh_earth = reopened.earth

	var remembered: float = fresh_earth.surface_height(at)
	check(absf(remembered - after_dig) < 0.05,
		"The hole did not come back: left it at %.3f m, found %.3f m"
			% [after_dig, remembered])
	check(reopened.block_yard.blocks.size() == blocks_before,
		"Came back with %d blocks, left with %d"
			% [reopened.block_yard.blocks.size(), blocks_before])
	var found := false
	for block in reopened.block_yard.blocks:
		if is_instance_valid(block) \
				and block.global_position.distance_to(marker_at) < 0.6:
			found = true
	check(found, "The block that was left at %s is not there" % str(marker_at))
	check(fresh_earth.mass_error_kg() < 0.001,
		"The restored site does not balance: %.4f kg"
			% fresh_earth.mass_error_kg())
	print("SITE_MEMORY dug_m=%.3f remembered_m=%.3f blocks=%d balance_kg=%.6f"
		% [depth, remembered, reopened.block_yard.blocks.size(),
		fresh_earth.mass_error_kg()])

	# Now throw it away on purpose.
	reopened._forget_site()
	await _settle(180)
	var wiped: float = fresh_earth.surface_height(at)
	check(absf(wiped - before) < 0.05,
		"Wiping did not restore the original ground: %.3f m against %.3f m"
			% [wiped, before])
	check(not MEMORY.exists(), "Wiping left the save file behind")
	print("SITE_MEMORY_WIPE ground_m=%.3f original_m=%.3f file_gone=%s"
		% [wiped, before, str(not MEMORY.exists())])

	# And a tap is not a wipe. The hold has to be held.
	check(reopened.SITE_FORGET_HOLD_S >= 1.0,
		"The site can be wiped with less than a second of holding")

	for failure in failures: push_error(failure)
	print("SITE_MEMORY ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
