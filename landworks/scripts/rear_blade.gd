# A rear grader blade on the tractor's three-point linkage.
#
# Parked, it is a free rigid body standing on its cutting edge and a parking
# leg. Reverse the tractor's lower links up to its headstock, slowly and
# roughly square, and it couples itself; H drops it again. Coupled, the
# linkage holds it at the height the lift is set to.
#
# The linkage is a spring and damper between where the three-point hitch
# says the blade should be and where it is, applied equally and oppositely
# to the blade and the tractor - so every force on the blade reaches the
# tractor, and the tractor's own pitch and roll carry the blade with them.
# It is a linkage, not a weld, and it has the limits of one:
#
#   LIFT_N        the most the lift arms can raise, about a B7100's rated
#                 capacity at the ball ends
#   DOWN_N        how hard the linkage can press down. A three-point lift is
#                 single acting: it lowers by weight, and only the top link's
#                 geometry adds a little. So the blade bites by its own weight
#                 and cannot be forced deeper than that will let it go.
#   PULL_N        what the lower links will take fore and aft and sideways
#
# The cutting edge sits BITE_M below the plate's collision box. On firm
# ground the box rides on the high spots and the edge shaves them, a few
# centimetres a pass, which is what a rear blade does: it levels. What it
# shaves is pushed ahead of the moldboard by the same earthworks call as the
# excavator's dozer blade, and the cut's resistance is applied back on the
# blade, so a heavy cut slows the tractor rather than being free.
extends RigidBody3D

const M = preload("res://landworks/scripts/mesh_factory.gd")

const MASS_KG := 165.0
const WIDTH_M := 1.52
# Local frame: origin between the lower-link pins, -Z toward the tractor.
const HITCH_LOCAL := Vector3.ZERO
const PLATE_Z := 0.98
const PLATE_BOTTOM := -0.36
const BITE_M := 0.035
const EDGE_LOCAL := Vector3(0.0, PLATE_BOTTOM - BITE_M, PLATE_Z - 0.06)

const LIFT_N := 4400.0
const DOWN_N := 650.0
const PULL_N := 15000.0
const TORQUE_NM := 6000.0
const SPRING_N_PER_M := 180000.0
const DAMPER_N_S_PER_M := 7000.0
const ANGULAR_SPRING := 40000.0
const ANGULAR_DAMPER := 2600.0
# Seconds over which a new coupling takes up its full stiffness, the way an
# operator eases the links onto the pins rather than slamming them.
const ENGAGE_S := 0.7

# Lift travel, metres above the hitch's working datum on the tractor.
const LIFT_MIN := -0.30
# About half a metre of travel at the ball ends, as on a compact tractor.
const LIFT_MAX := 0.50
const LIFT_RATE_MPS := 0.22

const CAPTURE_RADIUS_M := 0.38
const CAPTURE_SPEED_MPS := 1.0
const CAPTURE_YAW_RAD := 0.35

var tractor: RigidBody3D
var tractor_point := Vector3.ZERO
var coupled := false
var armed := true
var engage := 0.0
var lift := 0.0
var lift_command := 0.0
var last_gap := INF
var last_lift_force_n := 0.0
var last_cut_force_n := 0.0
var cut_m3 := 0.0
var attach_count := 0
var release_count := 0
var _previous_edge := Vector3.ZERO
var _previous_edge_valid := false

func _ready() -> void:
	mass = MASS_KG
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, -0.12, 0.62)
	linear_damp = 0.2
	angular_damp = 1.2
	can_sleep = true
	continuous_cd = true
	collision_layer = 1
	collision_mask = 3
	var friction := PhysicsMaterial.new()
	friction.friction = 0.75
	physics_material_override = friction
	_build()

func _shape(size: Vector3, at: Vector3, rot := Vector3.ZERO) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = at
	shape.rotation = rot
	add_child(shape)

func _build() -> void:
	# Moldboard plate: its bottom is the riding surface, the edge is BITE_M
	# lower and only cuts.
	_shape(Vector3(WIDTH_M, 0.40, 0.07), Vector3(0, PLATE_BOTTOM + 0.20, PLATE_Z))
	# Main beam from the headstock back to the blade's turntable.
	_shape(Vector3(0.12, 0.12, 0.80), Vector3(0, -0.05, 0.50))
	# Parking leg under the headstock, as long as the plate is deep, so the
	# blade stands level on it and its plate when dropped.
	_shape(Vector3(0.08, 0.34, 0.08), Vector3(0, PLATE_BOTTOM + 0.17, 0.12))
	_build_visual()

func _build_visual() -> void:
	var art := Node3D.new()
	art.name = "RearBladeArt"
	add_child(art)
	var paint := Color("#c8571a")
	var steel := Color("#3b3f41")
	var worn := Color("#8a8178")
	# Curved moldboard: three facets leaning back, concave toward the tractor.
	for n in range(3):
		var y: float = PLATE_BOTTOM + 0.07 + float(n) * 0.13
		var lean: float = 0.10 + float(n) * 0.22
		var plate := M.block(art, Vector3(WIDTH_M, 0.14, 0.035),
			Vector3(0, y, PLATE_Z + 0.02 + float(n) * float(n) * 0.018), paint)
		plate.rotation.x = -lean
	# Bolted cutting edge, worn bright.
	M.block(art, Vector3(WIDTH_M + 0.02, 0.07, 0.03),
		Vector3(0, EDGE_LOCAL.y + 0.035, PLATE_Z - 0.03), worn)
	# End plates.
	for side in [-1.0, 1.0]:
		M.block(art, Vector3(0.025, 0.40, 0.16),
			Vector3(side * (WIDTH_M * 0.5 + 0.012), PLATE_BOTTOM + 0.20, PLATE_Z + 0.04), paint)
	# Back bracing ribs.
	for x in [-0.5, 0.0, 0.5]:
		M.block(art, Vector3(0.03, 0.30, 0.10),
			Vector3(x, PLATE_BOTTOM + 0.18, PLATE_Z + 0.09), paint)
	# Turntable and main beam.
	M.cylinder(art, 0.16, 0.04, Vector3(0, 0.02, PLATE_Z - 0.10), steel)
	M.block(art, Vector3(0.12, 0.12, 0.84), Vector3(0, -0.05, 0.50), paint)
	# A-frame headstock: two lower pins up to the top-link clevis.
	var top := Vector3(0, 0.52, 0.10)
	for side in [-1.0, 1.0]:
		var foot := Vector3(side * 0.34, 0.0, 0.0)
		_strut(art, foot, top, 0.07, paint)
		# Lower-link pins.
		M.cylinder(art, 0.028, 0.16, foot + Vector3(side * 0.06, 0, 0), steel, true)
	M.block(art, Vector3(0.70, 0.08, 0.08), Vector3(0, 0.0, 0.03), paint)
	M.block(art, Vector3(0.10, 0.12, 0.08), top, paint)
	# Diagonal brace from the top of the A-frame to the beam.
	_strut(art, top, Vector3(0, -0.02, 0.78), 0.06, paint)
	# Parking leg.
	M.block(art, Vector3(0.06, 0.34, 0.06), Vector3(0, PLATE_BOTTOM + 0.17, 0.12), steel)
	M.block(art, Vector3(0.16, 0.02, 0.16), Vector3(0, PLATE_BOTTOM + 0.01, 0.12), steel)

# A square bar from a to b.
func _strut(parent: Node3D, a: Vector3, b: Vector3, thick: float, colour: Color) -> void:
	var bar := M.block(parent, Vector3(thick, thick, a.distance_to(b)), (a + b) * 0.5, colour)
	bar.basis = Basis.looking_at(b - a, Vector3.UP if absf((b - a).normalized().y) < 0.95 else Vector3.FORWARD)

func edge_world() -> Vector3:
	return to_global(EDGE_LOCAL)

func hitch_world() -> Vector3:
	return to_global(HITCH_LOCAL)

# Where the three-point hitch wants the blade's hitch point, given the
# tractor's linkage point at lift zero.
func _target(tractor_hitch_local: Vector3) -> Transform3D:
	var frame: Transform3D = tractor.global_transform
	return Transform3D(frame.basis.orthonormalized(),
		frame * (tractor_hitch_local + Vector3(0.0, lift, 0.0)))

# Every physics tick, from the sandbox. `blocked` is true while the drawbar
# has a trailer on it: the lower links cannot reach past one.
func step(machine: RigidBody3D, tractor_hitch_local: Vector3, blocked: bool, delta: float) -> void:
	tractor = machine
	tractor_point = machine.to_global(tractor_hitch_local)
	if not coupled:
		_try_capture(tractor_hitch_local, blocked)
		_previous_edge_valid = false
		return
	lift = clampf(lift + lift_command * LIFT_RATE_MPS * delta, LIFT_MIN, LIFT_MAX)
	engage = minf(1.0, engage + delta / ENGAGE_S)
	_hold(_target(tractor_hitch_local))

func _try_capture(tractor_hitch_local: Vector3, blocked: bool) -> void:
	var gap := tractor_point.distance_to(hitch_world())
	last_gap = gap
	if not armed:
		if gap > CAPTURE_RADIUS_M * 1.8:
			armed = true
		return
	if blocked or gap > CAPTURE_RADIUS_M:
		return
	var relative: float = (tractor.linear_velocity - linear_velocity).length()
	if relative > CAPTURE_SPEED_MPS:
		return
	var ours: Vector3 = global_basis.z
	var theirs: Vector3 = tractor.global_basis.z
	var yaw := absf(Vector2(ours.x, ours.z).angle_to(Vector2(theirs.x, theirs.z)))
	if yaw > CAPTURE_YAW_RAD:
		return
	# Take the lift where the blade already is, so coupling does not jerk
	# it up or slam it down.
	var up: Vector3 = tractor.global_basis.y.normalized()
	lift = clampf((hitch_world() - tractor_point).dot(up), LIFT_MIN, LIFT_MAX)
	coupled = true
	engage = 0.0
	sleeping = false
	add_collision_exception_with(tractor)
	attach_count += 1

func release() -> void:
	if not coupled:
		return
	coupled = false
	armed = false
	lift_command = 0.0
	if is_instance_valid(tractor):
		remove_collision_exception_with(tractor)
	release_count += 1

func _hold(target: Transform3D) -> void:
	var here := hitch_world()
	var basis: Basis = tractor.global_basis.orthonormalized()
	var error: Vector3 = target.origin - here
	var their_velocity: Vector3 = tractor.linear_velocity \
		+ tractor.angular_velocity.cross(target.origin - tractor.global_position)
	var our_velocity: Vector3 = linear_velocity \
		+ angular_velocity.cross(here - global_position)
	var force: Vector3 = (error * SPRING_N_PER_M
		+ (their_velocity - our_velocity) * DAMPER_N_S_PER_M) * engage
	# The linkage's limits, in the tractor's own frame.
	var local: Vector3 = basis.inverse() * force
	local.y = clampf(local.y, -DOWN_N, LIFT_N)
	var flat := Vector2(local.x, local.z)
	if flat.length() > PULL_N:
		flat = flat.normalized() * PULL_N
	local.x = flat.x
	local.z = flat.y
	force = basis * local
	last_lift_force_n = local.y
	apply_force(force, here - global_position)
	tractor.apply_force(-force, target.origin - tractor.global_position)
	# And square: the top link and check chains keep the blade in line with
	# the tractor.
	var turn: Quaternion = (target.basis * global_basis.orthonormalized().inverse()).get_rotation_quaternion()
	var angle := turn.get_angle()
	var axis := turn.get_axis() if angle > 0.00001 else Vector3.UP
	if angle > PI:
		angle -= TAU
	var torque: Vector3 = (axis * angle * ANGULAR_SPRING
		+ (tractor.angular_velocity - angular_velocity) * ANGULAR_DAMPER) * engage
	torque = torque.limit_length(TORQUE_NM)
	apply_torque(torque)
	tractor.apply_torque(-torque)

# The blade's cut, called after step() with the earthworks and the tractor's
# available drive force. Returns the volume moved this tick.
func cut(earth: Node, available_force: float, settling: bool) -> float:
	last_cut_force_n = 0.0
	var edge := edge_world()
	if not coupled or settling or not earth.has_position(edge):
		_previous_edge = edge
		_previous_edge_valid = coupled
		return 0.0
	if not _previous_edge_valid:
		_previous_edge = edge
		_previous_edge_valid = true
		return 0.0
	var start := _previous_edge
	_previous_edge = edge
	var movement := edge - start
	movement.y = 0.0
	if movement.length() < 0.0005 or available_force <= 1.0:
		return 0.0
	var direction := movement.normalized()
	var result: Dictionary = earth.blade_push(start, edge, WIDTH_M, available_force,
		available_force * movement.length(), edge + direction * 0.45 + Vector3.UP * 0.05,
		direction)
	var moved := float(result.get("volume_m3", 0.0))
	if moved <= 0.0:
		return 0.0
	cut_m3 += moved
	last_cut_force_n = minf(float(result.get("force_n", 0.0)), available_force)
	# The soil pushes back on the blade, and through the linkage on the
	# tractor.
	apply_force(-direction * last_cut_force_n, edge - global_position)
	return moved

func status() -> String:
	if not coupled:
		return "Blade parked" if last_gap > CAPTURE_RADIUS_M * 3.0 else (
			"Blade: square up and reverse slowly (%.2f m)" % last_gap)
	var state := "raised" if lift > -0.02 else "lowered"
	return "Blade %s %+.2f m  Q/E lift" % [state, lift]
