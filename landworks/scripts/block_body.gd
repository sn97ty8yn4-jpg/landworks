# A site block, and the load it is actually carrying.
#
# The interlock used to fail on three proxies - how far the block had leaned,
# how far its joint had been pushed past the pose it was made at, and how
# sharply its velocity changed. They worked, but none of them was a force,
# so the strength of an interlock could not be stated in newtons and could
# not be compared against anything real.
#
# Jolt reports contact impulses, and an impulse over a step is a force. This
# reads them where they are available - inside _integrate_forces, which is
# the only place a body's contact state can be queried - and keeps the two
# numbers that matter for a stud sitting in a socket:
#
#   shear   the horizontal force trying to slide the block off the one below,
#           which is what the stud is actually there to resist
#   normal  the vertical force through it, which is the weight of everything
#           stacked above plus whatever is leaning on it
#
# They are smoothed over a few steps. A single step's impulse is extremely
# noisy - a resting stack rings at the solver's own frequency - and an
# interlock that let go on one noisy step would fail at random.
extends RigidBody3D

# Weight given to the newest reading. At 120 Hz this settles in about 50 ms,
# fast enough to catch a bucket swipe and slow enough to ignore solver ring.
const SMOOTHING := 0.25

var shear_n := 0.0
var normal_n := 0.0
# The largest shear seen since the yard last looked, so a spike between two
# of its checks cannot be missed. The yard clears it when it reads it.
var peak_shear_n := 0.0

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var step: float = state.step
	if step <= 0.0:
		return
	var sideways := Vector3.ZERO
	var upright := 0.0
	for contact in range(state.get_contact_count()):
		var impulse: Vector3 = state.get_contact_impulse(contact)
		sideways += Vector3(impulse.x, 0.0, impulse.z)
		upright += absf(impulse.y)
	# Impulse over the step is force. Summed as a vector sideways, because two
	# opposing pushes on either side of a block are a squeeze and not a shove,
	# and summed as magnitudes vertically, because a block gripped top and
	# bottom is carrying both.
	var measured_shear: float = sideways.length() / step
	var measured_normal: float = upright / step
	shear_n = lerpf(shear_n, measured_shear, SMOOTHING)
	normal_n = lerpf(normal_n, measured_normal, SMOOTHING)
	peak_shear_n = maxf(peak_shear_n, shear_n)

# Wipes everything measured so far. Used when a block is PLACED: the peak is
# a watermark that is only read once a block has an interlock, so an unplaced
# block accumulates one from the moment it is made, and a block that was
# carried or knocked about would arrive with a stale peak large enough to
# break its own new joint on the first tick it was checked.
func forget_load() -> void:
	shear_n = 0.0
	normal_n = 0.0
	peak_shear_n = 0.0

# Reads the peak and resets it, so each caller sees the worst since its own
# last look rather than the worst ever.
func take_peak_shear() -> float:
	var worst := peak_shear_n
	peak_shear_n = shear_n
	return worst
