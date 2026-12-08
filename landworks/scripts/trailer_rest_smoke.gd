# A parked rig stays parked.
#
# Nobody is driving in this test. The tractor and trailer are dropped onto the
# field, left alone, and measured. That ought to be the least interesting
# gate in the suite, and it is here because it was not: the rig was found
# accelerating down the field at 2.56 m/s with no input at all, climbing, and
# still doing 2.26 m/s five metres later. It was caught by accident, through
# the tray failing to catch spoil tipped into it - the catch box is attached
# to the tray, and the tray had driven out from under the falling parcels.
#
# That is the sort of fault that cannot be seen in a screenshot and is obvious
# within two seconds of play, so it is measured here in metres per second
# rather than left to be noticed again.
#
# WHAT THIS GATE DOES NOT YET COVER, and should once it can pass: the rig is
# kicked AGAIN every time the ground changes. HeightMapShape3D has no partial
# update in 4.6.3, so any cut replaces the whole collider and everything
# resting on it is resolved afresh. Nothing is dug in this test, which is why
# it is green; rigged_model_smoke does dig, and there the rig would not come
# to rest inside fifteen seconds - still doing 2.48 m/s - which is why that
# gate now holds the rig still rather than waiting for it. Adding a cut here
# would turn this red today. It is the same root cause as the loose bodies
# sandbox_world._lift_sunken_bodies has to fish back out of the bedrock.
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")

# A rig settling onto its springs rolls a little as the suspension takes up.
# Half a metre is generous for that and nothing like driving away.
const ALLOWED_DRIFT_M := 0.60
const RESTING_MPS := 0.15
const SETTLE_S := 6.0

var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	# Start from bare ground, not from whatever a previous gate saved.
	MEMORY.forget()
	var world = WORLD.instantiate()
	root.add_child(world)
	for _boot in range(240):
		await physics_frame
	var tractor: RigidBody3D = world.tractor
	var tray: RigidBody3D = world.trailer.tray
	check(tractor != null, "There is no tractor")
	check(tray != null, "There is no trailer tray")

	var from: Vector3 = tractor.global_position
	var worst_speed := 0.0
	var worst_tray := 0.0
	var worst_air := 0.0
	var ticks := int(SETTLE_S * float(Engine.physics_ticks_per_second))
	for _tick in range(ticks):
		await physics_frame
		worst_speed = maxf(worst_speed, tractor.linear_velocity.length())
		worst_tray = maxf(worst_tray, tray.linear_velocity.length())
		worst_air = maxf(worst_air, tray.global_position.y)

	var drift: float = Vector2(tractor.global_position.x - from.x,
		tractor.global_position.z - from.z).length()
	var resting: float = tractor.linear_velocity.length()
	var tray_resting: float = tray.linear_velocity.length()
	print("TRAILER_REST drift_m=%.2f tractor_mps=%.3f tray_mps=%.3f" % [
		drift, resting, tray_resting])
	print("TRAILER_REST_PEAK tractor_mps=%.2f tray_mps=%.2f tray_high_y=%.2f after_s=%.1f"
		% [worst_speed, worst_tray, worst_air, SETTLE_S])

	check(drift < ALLOWED_DRIFT_M,
		"The parked rig travelled %.2f m with no input" % drift)
	check(resting < RESTING_MPS,
		"The parked tractor is still moving at %.3f m/s after %.1f s"
			% [resting, SETTLE_S])
	check(tray_resting < RESTING_MPS,
		"The parked trailer is still moving at %.3f m/s after %.1f s"
			% [tray_resting, SETTLE_S])
	check(worst_speed < 1.0,
		"The parked rig reached %.2f m/s on its own" % worst_speed)

	# And now the thing the player actually does: tip the bin right up and put
	# it back down. The rig is not driving, has its brakes on as far as it has
	# any, and a tipping body plus a tailgate on latch arms is all internal
	# forces - so the rig as a whole has no business going anywhere.
	#
	# This is where the 2.56 m/s came from. A gate on a 900 N.m motor and a
	# half-tonne bin swinging through 45 degrees is a real momentum source,
	# and it was walking the whole rig down the field.
	var before_tip: Vector3 = tractor.global_position
	var tip_peak := 0.0
	for _up in range(480):
		world.trailer.command_tip(1.0, 1.0 / 120.0)
		await physics_frame
		tip_peak = maxf(tip_peak, tractor.linear_velocity.length())
	var reached: float = world.trailer.tip_angle_rad()
	for _down in range(480):
		world.trailer.command_tip(-1.0, 1.0 / 120.0)
		await physics_frame
		tip_peak = maxf(tip_peak, tractor.linear_velocity.length())
	for _rest in range(360):
		await physics_frame
		tip_peak = maxf(tip_peak, tractor.linear_velocity.length())
	var walked: float = Vector2(tractor.global_position.x - before_tip.x,
		tractor.global_position.z - before_tip.z).length()
	print("TRAILER_TIP_WALK walked_m=%.2f tip_deg=%.1f peak_mps=%.2f rest_mps=%.3f"
		% [walked, rad_to_deg(reached), tip_peak,
		tractor.linear_velocity.length()])
	check(reached > deg_to_rad(35.0),
		"The bin only reached %.1f degrees, so the cycle never happened"
			% rad_to_deg(reached))
	check(walked < ALLOWED_DRIFT_M,
		"Tipping the bin walked the parked rig %.2f m down the field" % walked)
	check(tip_peak < 1.0,
		"Tipping the bin pushed the parked rig to %.2f m/s" % tip_peak)
	check(tractor.linear_velocity.length() < RESTING_MPS,
		"The rig is still moving at %.3f m/s after the bin came down"
			% tractor.linear_velocity.length())

	for failure in failures: push_error(failure)
	print("TRAILER_REST ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
