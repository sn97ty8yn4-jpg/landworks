# Pushing the boom down must not pick the machine up like a toy.
#
# An excavator CAN lift itself on the boom - every operator does it to plant
# the machine or shift it sideways - so the test is not "it never moves". It
# is how easily, and whether the machine comes back down. Reported as
# measurements first, because "lifts too easily" is not a number.
#
# THIS IS CURRENTLY A FAILING DIAGNOSTIC, NOT A SUITE GATE, and is left out
# of RUN_INTEGRATION_TESTS.ps1 on purpose. What it reports today:
#
#   BOOM_PLANT_PUSH peak_rise_m=1.016 held_rise_m=1.015 peak_pitch_deg=46.0
#   BOOM_PLANT_BACK rise_m=-0.003
#
# so the machine does come back down, but it goes up a metre first. The
# thresholds below are what the behaviour SHOULD be, not what it is. Do not
# move them to make this green. The note above
# sandbox_world._guard_bucket_shell records what was measured about the
# cause, including that the hinge motor torque caps do not bound the arm, so
# the fix is a new arm-to-soil contact model rather than a constant.
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")

var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _settle(ticks: int) -> void:
	for _n in range(ticks):
		await physics_frame

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	MEMORY.forget()
	var world = WORLD.instantiate()
	root.add_child(world)
	world._select_machine(1)
	await _settle(420)
	var digger = world.digger
	var base: RigidBody3D = digger.undercarriage
	var rest_y: float = base.global_position.y
	var rest_pitch: float = base.global_transform.basis.get_euler().x
	print("BOOM_PLANT rest_y=%.3f mass_kg=%.0f" % [rest_y, base.mass])

	# Reach out, put the bucket on the ground, then drive the boom down hard
	# and hold it - the move the complaint is about.
	digger.target_angles["stick"] = -0.6
	digger.target_angles["bucket"] = -0.3
	await _settle(240)
	var peak_rise := 0.0
	var peak_pitch := 0.0
	for _tick in range(600):
		digger._advance_target("boom", -0.02)
		await physics_frame
		peak_rise = maxf(peak_rise, base.global_position.y - rest_y)
		peak_pitch = maxf(peak_pitch, absf(
			base.global_transform.basis.get_euler().x - rest_pitch))
	var held_y: float = base.global_position.y - rest_y
	print("BOOM_PLANT_PUSH peak_rise_m=%.3f held_rise_m=%.3f peak_pitch_deg=%.1f"
		% [peak_rise, held_y, rad_to_deg(peak_pitch)])

	# Let go: it must come back down, not stay perched.
	for _tick in range(480):
		digger._advance_target("boom", 0.02)
		await physics_frame
	await _settle(360)
	var back: float = base.global_position.y - rest_y
	print("BOOM_PLANT_BACK rise_m=%.3f speed_mps=%.3f"
		% [back, base.linear_velocity.length()])

	# A tracked machine planting itself lifts a track a little. Lifting the
	# whole 8-tonne undercarriage clear and holding it there is a machine
	# with no weight in it.
	check(peak_rise < 0.45,
		"Pushing the boom down lifted the undercarriage %.2f m" % peak_rise)
	check(rad_to_deg(peak_pitch) < 18.0,
		"Pushing the boom down pitched the machine %.1f degrees"
			% rad_to_deg(peak_pitch))
	check(back < 0.12,
		"The machine stayed %.2f m up after the boom came back" % back)

	for failure in failures: push_error(failure)
	print("BOOM_PLANT ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
