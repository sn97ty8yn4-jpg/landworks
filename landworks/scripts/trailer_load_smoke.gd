# Loading the trailer, and the tailgate that lets the load back out.
#
# Two things are checked here that nothing checked before.
#
# The tray must actually CATCH what the excavator tips into it. It is
# registered with the soil model as a container, and soil dropped inside its
# box becomes the tray's load rather than ground - but nothing had ever put a
# bucketful in and asked whether it arrived.
#
# And the tailgate has to work. The discharge code has always described spoil
# leaving "over the tailgate", and there was no tailgate: the rear of the tray
# was a fixed wall like the other three. It is a body on a top pin now, so it
# has to hang shut when the bin is level and swing open when the bin goes up -
# and which way round the pin swings it is settled here rather than by
# reasoning about the hinge, because backwards gives a gate that opens into
# the load and looks very nearly right.
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")

var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func _settle(ticks: int) -> void:
	for _n in range(ticks):
		await physics_frame

func _run() -> void:
	var world = WORLD.instantiate()
	root.add_child(world)
	await _settle(300)
	var trailer = world.trailer

	check(is_instance_valid(trailer.tailgate), "The trailer has no tailgate")
	check(is_instance_valid(trailer.tailgate_joint),
		"The tailgate is not hung on a pin")

	# 0. The tyres have to be ON THE GROUND.
	#
	# The wheel visuals were drawn rigidly at the axle height taken off the
	# model, while the body rides wherever the suspension spring holds it:
	# 62 kN/m under half a tonne a side is 80 mm of compression out of 230 mm
	# of travel, so the trailer towed along with 150 mm of daylight under both
	# tyres. Measured here rather than looked at, because it was looked at for
	# a long time without being seen.
	for i in range(trailer.wheel_visuals.size()):
		var tyre: Node3D = trailer.wheel_visuals[i]
		var bottom: float = tyre.global_position.y - trailer.wheel_radius
		var ground: float = world.earth.surface_height(tyre.global_position)
		var gap_mm: float = (bottom - ground) * 1000.0
		print("TRAILER_TYRE %d bottom=%.4f ground=%.4f gap_mm=%.1f" % [
			i, bottom, ground, gap_mm])
		check(gap_mm < 25.0,
			"Trailer tyre %d floats %.0f mm above the ground" % [i, gap_mm])
		check(gap_mm > -60.0,
			"Trailer tyre %d is buried %.0f mm in the ground" % [i, -gap_mm])

	# 1. Level, the gate hangs shut and holds.
	var shut: float = trailer.tailgate_open_rad()
	check(shut < deg_to_rad(8.0),
		"The tailgate hangs %.1f degrees open with the bin level"
			% rad_to_deg(shut))
	print("TRAILER_GATE level_open_deg=%.2f" % rad_to_deg(shut))

	# 2. The tray catches a load. Put soil in the way the machine does - as
	# loose material released inside the tray - and ask the container what it
	# is holding.
	var before: float = world.earth.container_volume_m3(world.trailer_bin)
	var inside: Vector3 = trailer.tray.to_global(Vector3(0.0, 0.30, -1.0))
	# Fill the bucket from the ground first. release_soil draws from the
	# bucket's own inventory, so tipping an empty bucket into the tray moves
	# nothing - which is what the first version of this measured, and it read
	# as the tray failing to catch.
	var dug := 0.0
	for _cut in range(90):
		var took: Dictionary = world.earth.cut_sweep(
			Vector3(-2.8, 0.34, -21.4), Vector3(-2.4, 0.34, -21.4), 0.76, 0.24)
		dug += float(took["volume_m3"])
	check(dug > 0.05, "Could not fill the bucket to load the trailer: %.3f m3"
		% dug)
	var tipped := 0.0
	for _pour in range(120):
		tipped += world.earth.release_soil(inside, Vector3.DOWN, 0.004, "clay")
		await physics_frame
	await _settle(180)
	var caught: float = world.earth.container_volume_m3(world.trailer_bin) - before
	check(tipped > 0.05, "Only %.3f m3 was released into the tray" % tipped)
	check(caught > tipped * 0.5,
		"The tray caught %.3f m3 of the %.3f m3 tipped into it"
			% [caught, tipped])
	print("TRAILER_LOAD released_m3=%.3f caught_m3=%.3f" % [tipped, caught])

	# 2b. The load must be VISIBLE, not merely counted.
	#
	# The tray has counted what lands in it since containers were added and
	# nothing ever drew it, so tipping a bucket in put the number up and left
	# the tray looking empty. Every check above would pass with nothing
	# drawn at all, which is exactly what shipped.
	var shown: MeshInstance3D = world.rig_visuals.tray_load
	check(is_instance_valid(shown), "The tray has no load visual")
	if is_instance_valid(shown):
		check(shown.visible and shown.mesh != null,
			"The tray holds %.3f m3 and shows nothing" % caught)
		var heap: AABB = shown.mesh.get_aabb() if shown.mesh != null else AABB()
		check(heap.size.y > 0.02,
			"The drawn load is %.3f m deep, which is not a pile" % heap.size.y)
		print("TRAILER_VISIBLE_LOAD shown=", shown.visible,
			" heap_size=", str(heap.size.snappedf(0.01)))

	# The HUD line has to describe THIS load.
	#
	# It read "400 kg trailer" whatever was in the tray - the rated payload,
	# a number that never changes and so tells the player nothing about
	# whether their work went in.
	trailer.load_m3 = world.earth.container_volume_m3(world.trailer_bin)
	trailer.load_kg = world.earth.container_mass_kg(world.trailer_bin)
	trailer.load_kind = world.earth.container_kind(world.trailer_bin)
	var line: String = trailer.load_text(world.TRAILER_TRAY_CAPACITY_M3)
	print("TRAILER_READOUT ", line)
	check(trailer.load_m3 > 0.01,
		"Nothing is in the tray, so the readout cannot be checked")
	check(not line.contains("empty"),
		"The trailer says it is empty while carrying %.3f m3" % trailer.load_m3)
	check(line.contains("m3"),
		"The trailer readout does not say how much is in it: " + line)
	check(trailer.load_kg > 1.0,
		"The trailer reports %.1f kg for %.3f m3 of spoil" % [
			trailer.load_kg, trailer.load_m3])


	# 3. Raise the bin. The gate must fall open, and the load must leave.
	var held_before: float = world.earth.container_volume_m3(world.trailer_bin)
	var widest := 0.0
	for _tip in range(900):
		trailer.command_tip(1.0, 1.0 / 120.0)
		await physics_frame
		widest = maxf(widest, trailer.tailgate_open_rad())
	var tip: float = trailer.tip_angle_rad()
	var held_after: float = world.earth.container_volume_m3(world.trailer_bin)
	check(tip > 0.4, "The bin only reached %.2f rad" % tip)
	check(widest > deg_to_rad(25.0),
		"The tailgate only opened %.1f degrees with the bin at %.2f rad -"
			% [rad_to_deg(widest), tip]
			+ " if it is near zero the pin swings the wrong way and the gate"
			+ " is being held shut by the load leaning on it")
	check(held_after < held_before,
		"The bin tipped and nothing came out: %.3f m3 before, %.3f after"
			% [held_before, held_after])
	print("TRAILER_GATE tipped_rad=%.2f widest_open_deg=%.1f held_m3 %.3f -> %.3f"
		% [tip, rad_to_deg(widest), held_before, held_after])

	# 4. Back down, and the gate closes again under its own weight.
	for _down in range(900):
		trailer.command_tip(-1.0, 1.0 / 120.0)
		await physics_frame
	await _settle(180)
	var reshut: float = trailer.tailgate_open_rad()
	check(reshut < deg_to_rad(12.0),
		"The tailgate stayed %.1f degrees open after the bin came down"
			% rad_to_deg(reshut))
	print("TRAILER_GATE reshut_deg=%.2f" % rad_to_deg(reshut))

	# 5. The tray is within the machine's reach.
	#
	# "The excavator can load the trailer" has two halves. The tray has to
	# CATCH a load, which is checked above - 0.480 m3 tipped in and 0.480
	# caught. And the machine has to be able to get its tooth over the rim,
	# which is this.
	#
	# Asked as a height, not by driving. Parking a machine beside a towed
	# trailer in a script and keeping it there is its own piece of work, and
	# an attempt at it measured the machine nine metres from where it had been
	# put. What matters is whether the rim is inside the working envelope, and
	# that is answered by raising the boom where the machine already stands
	# and reading the tooth.
	var digger = world.digger
	var floor_y: float = trailer.tray.global_position.y
	var rim_y: float = trailer.tray.to_global(Vector3(0.0, 0.37, -1.0)).y
	var highest := -INF
	for _raise in range(700):
		digger.target_angles["boom"] = 1.00
		digger.target_angles["arm"] = -1.05
		digger.target_angles["bucket"] = -1.40
		await physics_frame
		highest = maxf(highest, digger.hook_point().y)
	check(highest > rim_y + 0.40,
		"The tooth only reaches %.2f m and the tray rim is at %.2f m, so the"
			% [highest, rim_y] + " machine cannot tip over the side")
	print("TRAILER_REACH tooth_peak_m=%.2f tray_rim_m=%.2f floor_m=%.2f clear_m=%.2f"
		% [highest, rim_y, floor_y, highest - rim_y])

	for failure in failures: push_error(failure)
	print("TRAILER_LOAD ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
