# The rear grader blade couples by reversing onto it, lifts, cuts and drops.
#
# The tractor is driven only through its own pedal (benchmark throttle) and
# the blade only through its lift lever, so the coupling, the hold and the
# cut are all the physics' doing:
#
#   1. with the trailer dropped, reversing slowly onto the parked blade
#      couples it, without a jolt worth the name
#   2. the lift raises it clear of the ground and holds its weight
#   3. lowered and driven forward over the yard, it cuts, and the cut is
#      felt: the tractor is slower than with the blade carried
#   4. H drops it, and the tractor drives away leaving it standing
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")
const BLADE = preload("res://landworks/scripts/rear_blade.gd")

var world: Node3D
var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func frames(count: int) -> void:
	for _n in range(count):
		await physics_frame

func plate_clearance(blade) -> float:
	var at: Vector3 = blade.to_global(Vector3(0, BLADE.PLATE_BOTTOM, BLADE.PLATE_Z))
	return at.y - world.earth.surface_height_mesh(at)

func _run() -> void:
	MEMORY.forget()
	world = WORLD.instantiate()
	root.add_child(world)
	await frames(60)
	var tractor: RigidBody3D = world.tractor
	var blade: RigidBody3D = world.rear_blade
	world.hitch_coupler.release()
	# Let the pin go before moving the tractor, or it drags the trailer.
	await frames(10)
	# Park the tractor square in front of the blade, its links 1.3 m short.
	var park: Vector3 = blade.hitch_world() - Vector3(0, 0, world.THREE_POINT_LOCAL.z + 1.3)
	tractor.global_transform = Transform3D(Basis(), Vector3(park.x, tractor.global_position.y, park.z))
	tractor.linear_velocity = Vector3.ZERO
	tractor.angular_velocity = Vector3.ZERO
	await frames(120)
	var parked_at: Vector3 = blade.global_position
	check(not blade.coupled, "The blade coupled before the tractor reached it")

	# --- 1. reverse onto it ---
	tractor.benchmark_enabled = true
	tractor.benchmark_throttle = -0.10
	var waited := 0
	while not blade.coupled and waited < 900:
		await physics_frame
		waited += 1
	tractor.benchmark_throttle = 0.0
	check(blade.coupled, "Reversing onto the blade did not couple it (gap %.2f m)" % blade.last_gap)
	var peak_spin := 0.0
	for _n in range(180):
		await physics_frame
		peak_spin = maxf(peak_spin, blade.angular_velocity.length())
	check(peak_spin < 2.5, "Coupling threw the blade about: %.2f rad/s" % peak_spin)
	print("REAR_BLADE coupled_after_frames=", waited, " peak_spin=%.2f" % peak_spin)

	# --- 2. lift it ---
	blade.set_meta("scripted_lift", true)
	blade.lift_command = 1.0
	await frames(360)
	blade.lift_command = 0.0
	await frames(120)
	var raised := plate_clearance(blade)
	var leg_at: Vector3 = blade.to_global(Vector3(0, BLADE.PLATE_BOTTOM, 0.12))
	var lift_sum := 0.0
	for _n in range(60):
		await physics_frame
		lift_sum += blade.last_lift_force_n
	var mean_lift := lift_sum / 60.0
	check(leg_at.y - world.earth.surface_height_mesh(leg_at) > 0.10, "The lifted blade's parking leg is still on the ground")
	check(raised > 0.20, "Lifted blade plate is only %.3f m off the ground" % raised)
	check(absf(mean_lift - BLADE.MASS_KG * 9.81) < 150.0,
		"Lift carries %.0f N for a %.0f N blade" % [mean_lift, BLADE.MASS_KG * 9.81])
	# Carried, a forward run for reference.
	var start_z := tractor.global_position.z
	tractor.benchmark_throttle = 0.35
	await frames(480)
	var carried_m := absf(tractor.global_position.z - start_z)
	tractor.benchmark_throttle = 0.0
	await frames(120)

	# --- 3. lower and cut ---
	blade.lift_command = -1.0
	await frames(240)
	var before: float = blade.cut_m3
	start_z = tractor.global_position.z
	var peak_cut := 0.0
	tractor.benchmark_throttle = 0.35
	for _n in range(480):
		await physics_frame
		peak_cut = maxf(peak_cut, blade.last_cut_force_n)
	var cutting_m := absf(tractor.global_position.z - start_z)
	tractor.benchmark_throttle = 0.0
	blade.lift_command = 1.0
	await frames(240)
	blade.lift_command = 0.0
	var moved: float = blade.cut_m3 - before
	check(moved > 0.01, "Lowered blade dragged over the yard cut %.4f m3" % moved)
	check(peak_cut > 100.0, "The cut put no force back on the blade: %.0f N" % peak_cut)
	check(cutting_m < carried_m, "Cutting (%.2f m) was no slower than carrying (%.2f m)"
		% [cutting_m, carried_m])
	print("REAR_BLADE raised_m=%.3f lift_N=%.0f carried_m=%.2f cutting_m=%.2f cut_m3=%.3f peak_cut_N=%.0f"
		% [raised, mean_lift, carried_m, cutting_m, moved, peak_cut])

	# --- 4. drop it and drive away ---
	blade.lift_command = -1.0
	await frames(200)
	blade.release()
	tractor.benchmark_throttle = 0.4
	await frames(360)
	tractor.benchmark_throttle = 0.0
	await frames(120)
	var gap: float = tractor.to_global(world.THREE_POINT_LOCAL).distance_to(blade.hitch_world())
	check(not blade.coupled and gap > 1.0, "The dropped blade followed the tractor (gap %.2f m)" % gap)
	check(blade.linear_velocity.length() < 0.05, "The dropped blade is still moving")
	check(world.hitch_coupler.is_coupled() == false, "The trailer re-coupled itself")
	print("REAR_BLADE dropped_gap_m=%.2f parked_moved_m=%.2f" % [gap,
		Vector2(blade.global_position.x, blade.global_position.z).distance_to(
			Vector2(parked_at.x, parked_at.z))])
	for failure in failures: push_error(failure)
	print("REAR_BLADE ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
