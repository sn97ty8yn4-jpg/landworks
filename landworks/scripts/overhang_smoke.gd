# Ground that can undercut, stand, and come down.
#
# A heightfield has one height per cell, so for the whole life of this
# project a bank could not be undercut: drive the tooth a metre below the top
# of a face and the cut still came off the TOP, because there was nowhere
# else for the material to go. Each cell can now also carry a shelf - a slab
# above a void - which is what an overhang is.
#
# Three things have to be true, and the third is the one that makes it a
# feature rather than a trick: an undercut must appear where the bucket bit,
# the brow must be solid enough to stand on, and a brow that has lost the
# ground holding it up must fall. Through all of it the mass ledger must not
# move, because an overhang is material that has been relocated, not created.
extends SceneTree

const EARTH = preload("res://landworks/scripts/earthworks.gd")

var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

# A flat bank of one material, tall enough to have a brow worth leaving.
func _bank(height: float):
	var soil = EARTH.new()
	soil.material_mechanics = true
	root.add_child(soil)
	soil.set_physics_process(false)
	for id in range(soil.N * soil.N):
		soil.material_ids[id] = 1
		soil.loose_depth[id] = 0.0
		soil.shelf_base[id] = 0.0
		soil.shelf_top[id] = 0.0
		soil.columns[id] = MaterialBatch.bank("clay",
			(height - soil.BEDROCK_HEIGHT) * soil.CELL * soil.CELL)
		soil._sync_column(id)
	soil.initial_mass = soil.mass_totals()
	soil._ground_m3 = soil.measure_ground_volume_m3()
	soil._shelf_m3 = 0.0
	return soil

func _run() -> void:
	var bank_top := 2.6
	var soil = _bank(bank_top)
	var before_volume: float = soil.measure_ground_volume_m3()

	# Bite into the foot of the bank, well below its top.
	var mid: int = int((soil.N - 1) / 2)
	var here: Vector2 = soil._grid_local(mid, mid)
	var tooth := 0.9
	var start := Vector3(here.x, tooth, here.y)
	# Work the tooth DOWN through the foot of the bank, which is what opening
	# an undercut actually is. The brow is left standing on the first bite,
	# and biting again at the same height takes nothing - the floor is
	# already at the tooth - so the void only deepens as the tooth does.
	#
	# The bucket is never emptied here. Clearing bucket_inventory between
	# bites destroys the material in it, and the ledger says so: 67.8 kg
	# vanished the first time this test did that. A room of 50 m3 simply
	# means capacity is never the thing under test.
	var cut := 0.0
	for step in range(26):
		var level: float = tooth - float(step) * 0.02
		var at := Vector3(here.x, level, here.y)
		for _bite in range(10):
			var took: Dictionary = soil.cut_sweep(at,
				at + Vector3(0.30, 0.0, 0.0), 0.9, 50.0)
			cut += float(took["volume_m3"])

	var shelves := 0
	for id in range(soil.N * soil.N):
		if soil.has_shelf(id):
			shelves += 1
	print("OVERHANG_CUT bank_m=%.2f tooth_m=%.2f cut_m3=%.3f shelves=%d shelf_m3=%.3f"
		% [bank_top, tooth, cut, shelves, soil.shelf_volume_m3()])

	check(cut > 0.02, "The bucket took nothing out of the bank")
	check(shelves > 0,
		"Biting %.2f m under a %.2f m bank left no overhang at all"
			% [bank_top - tooth, bank_top])
	check(soil.shelf_volume_m3() > 0.05,
		"The overhang holds only %.4f m3" % soil.shelf_volume_m3())

	# The brow is real ground: there is a void under it, and solid above.
	var undercut := 0
	var deepest := 0.0
	for id in range(soil.N * soil.N):
		if not soil.has_shelf(id):
			continue
		var gap: float = soil.shelf_base[id] - soil.height_values[id]
		deepest = maxf(deepest, gap)
		if gap > 0.05:
			undercut += 1
	check(undercut > 0,
		"Every shelf sits on the floor: deepest gap is %.3f m" % deepest)
	print("OVERHANG_VOID cells_with_a_gap_underneath=", undercut,
		" deepest_gap_m=%.3f" % deepest)

	# Nothing was created or destroyed by moving it.
	var after_volume: float = soil.measure_ground_volume_m3()
	var balance: float = absf(before_volume - after_volume - cut)
	check(balance < 0.001,
		"Undercutting moved %.4f m3 that cannot be accounted for" % balance)
	check(soil.mass_error_kg() < 0.001,
		"Undercutting lost %.4f kg" % soil.mass_error_kg())
	print("OVERHANG_BALANCE before_m3=%.3f after_m3=%.3f cut_m3=%.3f error_m3=%.6f mass_kg=%.6f"
		% [before_volume, after_volume, cut, balance, soil.mass_error_kg()])

	# It must STAND. Supported brows survive the stability pass.
	for _settle in range(120):
		soil._slump(0.12)
	var standing := 0
	for id in range(soil.N * soil.N):
		if soil.has_shelf(id):
			standing += 1
	check(standing > 0,
		"The overhang collapsed immediately: %d of %d shelves left"
			% [standing, shelves])
	print("OVERHANG_STANDS shelves_after_settling=", standing)

	# And it must COME DOWN when the ground holding it up is taken away.
	# Strip the bank back everywhere except the shelves themselves.
	for id in range(soil.N * soil.N):
		if soil.has_shelf(id):
			continue
		var drop: float = maxf(0.0, soil.height_values[id] - soil.BEDROCK_HEIGHT)
		if drop <= 0.0:
			continue
		soil.offsite_inventory.absorb(soil.columns[id].split(
			drop * soil.CELL * soil.CELL))
		soil._sync_column(id)
	for id in range(soil.N * soil.N):
		if soil.has_shelf(id):
			soil._touch(id)
	for _fall in range(200):
		soil._slump(0.12)
	var left := 0
	for id in range(soil.N * soil.N):
		if soil.has_shelf(id):
			left += 1
	check(left == 0,
		"%d shelves are still hanging with nothing holding them up" % left)
	check(soil.mass_error_kg() < 0.001,
		"The collapse lost %.4f kg" % soil.mass_error_kg())
	print("OVERHANG_FALLS shelves_left=", left,
		" mass_kg=%.6f" % soil.mass_error_kg())

	for failure in failures: push_error(failure)
	print("OVERHANG ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
