# Blocks have to come back OUT of the trailer.
#
# Soil leaving the tray has never depended on the tailgate: the discharge
# routine releases it as loose parcels at the sill and the gate only has to be
# out of the pouring line. A block is different. It is a rigid half-tonne
# body, and the only way it leaves is by sliding down a tipped floor and
# through the opening - so the gate either gets out of the way or it is a wall.
#
# It was a wall. A top-hinged flap with nothing but gravity on it hangs
# vertical, which reads as about forty degrees off a tray tipped to its stop,
# and a block slides down and stops against it. The gate is on latch arms now,
# driven open once the bin is raised, and this measures that a block actually
# leaves.
#
# It also records a fact about the catalogue that is easy to meet by accident
# and impossible to understand from inside the game: the tray's interior is
# 1.258 m across and the 4-stud blocks are 1.60 m wide, so those only ride in
# the trailer turned lengthwise. One of them laid across the tray is not a
# load, it is a lid.
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const KIT = preload("res://landworks/scripts/block_kit.gd")

var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func _settle(ticks: int) -> void:
	for _n in range(ticks):
		await physics_frame

# Runs the bin up to its stop, or back down to level.
func _tip(trailer, up: bool, ticks: int) -> void:
	for _n in range(ticks):
		trailer.command_tip(1.0 if up else -1.0, 1.0 / 120.0)
		await physics_frame

func _run() -> void:
	var world = WORLD.instantiate()
	root.add_child(world)
	await _settle(300)
	var trailer = world.trailer
	check(is_instance_valid(trailer.tray), "The trailer has no tray")
	check(is_instance_valid(trailer.tailgate), "The trailer has no tailgate")

	# The tray's interior, against the block series. Recorded, not asserted
	# away: a 1.60 m block across a 1.26 m tray is a real constraint on how
	# the trailer is loaded, and the player can turn the block.
	var interior: float = trailer.TRAY_SIZE.x - 0.10
	for kind in KIT.SERIES:
		var size: Vector3 = KIT.size_of(kind)
		print("TRAILER_FIT %-11s %.2f x %.2f x %.2f  across=%s lengthwise=%s" % [
			kind, size.x, size.y, size.z,
			"yes" if size.x < interior else "no",
			"yes" if size.z < interior else "no"])
	check(KIT.size_of("Block_Half").x < interior,
		"Not even the 2-stud block fits in the tray")

	# Put a block in the tray and let it settle onto the floor.
	var inside: Vector3 = trailer.tray.to_global(Vector3(0.0, 0.62, -1.093))
	var block: RigidBody3D = world.block_yard.add_block("Block_Half", inside)
	check(block != null, "Could not make a block to load")
	world.props.append(block)
	await _settle(300)
	var loaded: int = world._blocks_in_tray()
	print("TRAILER_BLOCK_IN count=%d at=%s" % [loaded,
		str(trailer.tray.to_local(block.global_position).snappedf(0.01))])
	check(loaded == 1, "The block did not come to rest in the tray")

	# Shut, the gate holds it. A gate that swings open under a load sitting
	# against it is not a gate, and the block would simply fall out while
	# being carried.
	var shut: float = trailer.tailgate_open_rad()
	print("TRAILER_BLOCK_SHUT gate_deg=%.2f tip_deg=%.2f" % [
		rad_to_deg(shut), rad_to_deg(trailer.tip_angle_rad())])
	check(shut < deg_to_rad(10.0),
		"The gate hangs %.1f degrees open with a block aboard and the bin level"
			% rad_to_deg(shut))

	# Now tip it.
	await _tip(trailer, true, 420)
	await _settle(360)
	var open: float = trailer.tailgate_open_rad()
	var tipped: float = trailer.tip_angle_rad()
	var left: int = world._blocks_in_tray()
	var fell: float = inside.y - block.global_position.y
	print("TRAILER_BLOCK_OUT tip_deg=%.1f gate_deg=%.1f in_tray=%d dropped_m=%.2f tray_local=%s behind_m=%.2f"
		% [rad_to_deg(tipped), rad_to_deg(open), left, fell,
		str(trailer.tray.to_local(block.global_position).snappedf(0.01)),
		trailer.to_local(block.global_position).z])
	var touching: Array[String] = []
	for other in block.get_colliding_bodies():
		touching.append(String(other.name))
	print("TRAILER_BLOCK_TOUCH ", ", ".join(touching),
		" vel=", block.linear_velocity.snappedf(0.01),
		" gate_local=", trailer.tray.to_local(
			trailer.tailgate.global_position).snappedf(0.01))
	check(tipped > deg_to_rad(35.0),
		"The bin only reached %.1f degrees, so the test never tipped it"
			% rad_to_deg(tipped))
	# Wide enough for the block to pass, which a gravity-hung flap never was.
	check(open > deg_to_rad(60.0),
		"The tailgate only opened %.1f degrees with the bin up"
			% rad_to_deg(open))
	check(left == 0, "The block is still in the tray with the bin tipped up")
	check(fell > 0.4,
		"The block only dropped %.2f m, so it has not left the trailer" % fell)

	# And it shuts again, so the next load stays in.
	await _tip(trailer, false, 420)
	await _settle(300)
	var reshut: float = trailer.tailgate_open_rad()
	print("TRAILER_BLOCK_RESHUT gate_deg=%.2f" % rad_to_deg(reshut))
	check(reshut < deg_to_rad(12.0),
		"The gate stayed %.1f degrees open after the bin came down"
			% rad_to_deg(reshut))

	for failure in failures: push_error(failure)
	print("TRAILER_BLOCK_UNLOAD ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
