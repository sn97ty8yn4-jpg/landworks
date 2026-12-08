# A shoved machine has to stop, even with a lever held.
#
# All of the excavator's grip comes from a contact-force proxy applied per
# track patch; the undercarriage's own material friction is 0.015, which is
# ice. That proxy brakes an undriven track only when no hydraulic service is
# being worked - deliberately, because a brake that stays on while the arm
# drags removes the clay/hardpack creep contrast that drag_clay_1000 measures.
#
# The trouble is that the exception was written for CREEP, a steady force
# moving the machine slowly, and it was being applied to a machine already
# sliding. Clout the undercarriage with a half-tonne block while holding any
# lever - which is exactly what happens while digging near the block bay - and
# the tracks had nothing on them at all. The machine skated off and there was
# no input that would stop it.
#
# So: a push, delivered while a service is worked, and the machine has to come
# to rest. Measured in metres and seconds rather than looked at, because "it
# slides for ages" is how it was described for three rounds without anybody
# being able to say how far.
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")

# What a block weighing half a tonne arriving at walking pace does to 8 tonnes
# of machine. Not a nudge, and not a crash either.
const SHOVE_NS := 9000.0
const SPIN_NMS := 7000.0
# A tracked machine on grass, shoved and then left alone, stops. These are
# generous - a real one would stop far shorter - and they are still nothing
# like the behaviour being complained about.
const ALLOWED_SLIDE_M := 2.5
const ALLOWED_SPIN_DEG := 120.0
const RESTING_MPS := 0.15
const SETTLE_S := 3.0

var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var world = WORLD.instantiate()
	root.add_child(world)
	world._select_machine(1)
	for _boot in range(360):
		await physics_frame
	var digger = world.digger
	var base: RigidBody3D = digger.undercarriage
	check(base != null, "The excavator has no undercarriage")

	var from: Vector3 = base.global_position
	var facing_from: Basis = base.global_transform.basis
	# Shove it sideways and spin it, the way a block caught by the counterweight
	# does, and keep a service working throughout so the travel brake stays
	# released exactly as it does in play.
	# ALONG the tracks, which is the weak axis and the one that was broken.
	# Sideways was already arrested in one tick by the lateral treatment -
	# measured, and a sideways shove of this size moves the machine 20 mm
	# whether the runaway arrest is in or out. Along the track the undriven
	# direction had only a viscous dashpot on it, which is why the code above
	# records 10 kN sliding the machine 0.538 m sideways-equivalent: push it
	# the way a tractor or a block actually arrives and it skates.
	base.apply_impulse(-base.global_transform.basis.z * SHOVE_NS)
	base.apply_torque_impulse(Vector3.UP * SPIN_NMS)

	var ticks := int(SETTLE_S * float(Engine.physics_ticks_per_second))
	var worst_speed := 0.0
	var worst_yaw_rate := 0.0
	var service_held := 0
	for tick in range(ticks):
		# Hold a lever. Working the boom back and forth keeps the hydraulics
		# busy without driving it into a stop, which is what a player digging
		# is doing when a block catches them.
		digger._advance_target("boom",
			(0.004 if (tick / 60) % 2 == 0 else -0.004))
		await physics_frame
		if digger.working_hydraulics:
			service_held += 1
		worst_speed = maxf(worst_speed, base.linear_velocity.length())
		worst_yaw_rate = maxf(worst_yaw_rate, absf(base.angular_velocity.y))

	var slid: float = Vector2(base.global_position.x - from.x,
		base.global_position.z - from.z).length()
	var turned: float = rad_to_deg(absf(
		facing_from.get_rotation_quaternion().angle_to(
			base.global_transform.basis.get_rotation_quaternion())))
	var resting: float = base.linear_velocity.length()
	var spinning: float = absf(base.angular_velocity.y)
	print("TRACK_RUNAWAY shove_Ns=%.0f slid_m=%.2f turned_deg=%.1f" % [
		SHOVE_NS, slid, turned])
	print("TRACK_RUNAWAY_REST after_s=%.1f speed_mps=%.3f yaw_rads=%.3f peak_mps=%.2f service_ticks=%d"
		% [SETTLE_S, resting, spinning, worst_speed, service_held])

	# The test is only testing anything if the brake really was released.
	check(service_held > ticks / 2,
		"The hydraulics were only busy for %d of %d ticks, so the travel brake was never released"
			% [service_held, ticks])
	check(worst_speed > 0.3,
		"The shove did not move the machine at all: peak %.2f m/s" % worst_speed)
	check(resting < RESTING_MPS,
		"The machine is still sliding at %.3f m/s after %.1f s with no input"
			% [resting, SETTLE_S])
	check(spinning < 0.25,
		"The machine is still spinning at %.3f rad/s after %.1f s"
			% [spinning, SETTLE_S])
	check(slid < ALLOWED_SLIDE_M,
		"A single shove slid the machine %.2f m" % slid)
	check(turned < ALLOWED_SPIN_DEG,
		"A single shove span the machine %.0f degrees" % turned)

	for failure in failures: push_error(failure)
	print("TRACK_RUNAWAY ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
