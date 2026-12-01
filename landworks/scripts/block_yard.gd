# Placing and interlocking the site blocks.
#
# WHAT THE INTERLOCK IS. It is not stud geometry in the collision shape. Studs
# are 115 mm features on bodies up to 820 kg stepping at 120 Hz, and a wall of
# them gives the solver a few hundred tiny contacts to resolve, which is how a
# stack starts buzzing and walking across the yard. Instead, a block that comes
# to rest in roughly the right place is snapped onto the lattice of the block
# under it and joined to it with a real Jolt constraint. The constraint is what
# makes a stack behave as one body; the snap is what makes it placeable with a
# boom instead of a mouse.
#
# WHY SNAP AT ALL. An eight-tonne excavator on a lifting strap is not a precise
# instrument: the load swings, the boom has backlash, and a block released over
# a wall lands tens of millimetres out and a few degrees off square every time.
# Stacked loose, that error compounds course by course until the wall is a
# heap. The forgiveness here is deliberate and generous - most of half a stud
# of lateral miss and 22 degrees of yaw - because the alternative is not a
# harder challenge, it is a feature nobody can use.
#
# WHAT STILL GOES WRONG, ON PURPOSE. The first course is never joined to
# anything: it sits on the ground held by friction alone, so a wall can always
# be pushed off its own base. Joints fail on three signals - the assembly
# leaning past BREAK_TILT, a joint forced past its own play, and a sharp blow -
# so a wall that goes over comes apart on the way down instead of landing as a
# single casting. Lifting a block out of a wall breaks its joints too, which is
# how you take one down again.
#
# The three break rules are measured, not guessed at, because Godot exposes no
# constraint force to read: the flex rule compares the joint's current relative
# pose against the pose it was made at, which is a proxy for how hard it is
# being worked, and the shock rule reads the block's own change in velocity in
# a single tick.
extends Node3D

const KIT = preload("res://landworks/scripts/block_kit.gd")

# --- How forgiving placement is ---
# Lateral miss forgiven. The lattice pitch is 400 mm, so the furthest a block
# can ever be from a lattice point is 200 mm; 190 mm means a block resting with
# any part of itself over the right cell gets taken.
const SNAP_REACH := 0.19
# Vertical gap or overlap allowed when looking for something to sit on.
const SNAP_RISE := 0.26
const SNAP_YAW := deg_to_rad(22.0)
# It has to have settled. A block still swinging on the strap, or tumbling
# across the yard, is not being placed.
const SNAP_SPEED := 0.55
const SNAP_SPIN := 1.10
# The block being placed may be this far off upright and still be stood up
# square. Beyond it the snap would be a visible flip rather than a correction.
const SNAP_TILT := deg_to_rad(14.0)
# What it lands on must be sitting level. Snapping square onto a block that is
# itself leaning would put the two faces out of contact, and the joint would
# then be holding the pair in a pose neither of them is actually in.
const SUPPORT_LEVEL := deg_to_rad(7.0)
# At least one whole stud of bearing in both directions, or it is overhanging
# rather than stacked. One stud is KIT.PITCH, less a hair for float error.
const MIN_BEARING := 0.398

# --- How much play a joined pair has ---
# A stud has clearance in its socket. Zero play would make a wall one rigid
# casting; this lets a tall stack settle and flex a little, which is also the
# signal the flex rule reads.
const PLAY_SHIFT := 0.010
const PLAY_TWIST := deg_to_rad(2.5)

# --- What breaks it ---
# Lean, measured off world up. A wall going over passes this and disassembles
# on the way down.
const BREAK_TILT := deg_to_rad(13.0)
# Forced past its play by this much and the stud has sheared.
const BREAK_SHIFT := 0.055
const BREAK_TWIST := deg_to_rad(7.0)
# Change in velocity within one tick. At 120 Hz, free fall is 0.08 m/s a tick,
# so this is a blow and not gravity.
const BREAK_SHOCK := 3.20
# Ticks of quiet after a block is snapped before any break rule is tested. The
# snap teleports the block and zeroes its velocity, and the solver then takes a
# few steps to settle the new joint; testing during that would break every
# joint on the tick it was made.
const SETTLE_TICKS := 32

const MAX_BLOCKS := 28

# Placement is looked for every Nth tick per block rather than every tick.
#
# The search is every free block against every other block, and at 120 Hz with
# a full bay that is a four-figure count of lattice tests a second for a
# question whose answer cannot change quickly: a block has to have been at
# rest to be placed at all. Spreading it costs nothing a player can perceive -
# worst case a twentieth of a second before a block clicks into place - and
# takes the per-tick cost down by this factor. Breaking is NOT throttled; a
# joint has to let go on the tick it is overloaded.
const PLACE_EVERY := 6

var blocks: Array[RigidBody3D] = []
# Each entry: {"a": lower body, "b": upper body, "joint": joint,
#              "rest": b's pose in a's frame when the joint was made}
var locks: Array = []
var placed := 0
# Joints lost to a break rule, as against joints deliberately cut to let a
# block be lifted out or to reset the yard. Conflating the two would make the
# strap look like a failure every time it picked something up.
var broken := 0
var cut := 0
var snapped_to_ground := 0
var series_index := 0

var _velocity: Dictionary = {}
var _settle: Dictionary = {}
var _held: RigidBody3D = null
var _tick := 0

# ---------------------------------------------------------------- geometry ---

static func _size_of(body: RigidBody3D) -> Vector3:
	return body.get_meta("block_size", Vector3.ONE)

static func _yaw_of(body: Node3D) -> float:
	return body.global_transform.basis.get_euler(EULER_ORDER_YXZ).y

static func _tilt_of(body: Node3D) -> float:
	return body.global_transform.basis.y.angle_to(Vector3.UP)

# Half-extents of the axis-aligned box that contains this pose. Used only for
# the clearance test, where an approximation that is never too small is what is
# wanted.
static func _half_extent(xform: Transform3D, size: Vector3) -> Vector3:
	var b := xform.basis
	var h := size * 0.5
	return Vector3(
		absf(b.x.x) * h.x + absf(b.y.x) * h.y + absf(b.z.x) * h.z,
		absf(b.x.y) * h.x + absf(b.y.y) * h.y + absf(b.z.y) * h.z,
		absf(b.x.z) * h.x + absf(b.y.z) * h.y + absf(b.z.z) * h.z)

# --------------------------------------------------------------- the stock ---

func add_block(kind: String, at: Vector3, yaw := 0.0) -> RigidBody3D:
	if blocks.size() >= MAX_BLOCKS:
		return null
	var body: RigidBody3D = KIT.build(kind)
	add_child(body)
	body.global_transform = Transform3D(Basis(Vector3.UP, yaw), at)
	blocks.append(body)
	_velocity[body.get_instance_id()] = Vector3.ZERO
	return body

# Walks the catalogue, so one key puts out a varied set rather than a pile of
# the same block. Returns the new body, or null when the bay is full.
func spawn_next(at: Vector3) -> RigidBody3D:
	var kind: String = KIT.SERIES[series_index % KIT.SERIES.size()]
	series_index += 1
	var size: Vector3 = KIT.size_of(kind)
	return add_block(kind, at + Vector3(0.0, size.y * 0.5, 0.0))

func is_block(body: Node) -> bool:
	return body is RigidBody3D and body.has_meta("block_kind")

# ------------------------------------------------------------------- locks ---

func lock_count() -> int:
	return locks.size()

func locks_on(body: RigidBody3D) -> int:
	var found := 0
	for entry in locks:
		if entry["a"] == body or entry["b"] == body:
			found += 1
	return found

func _weld(lower: RigidBody3D, upper: RigidBody3D) -> void:
	var joint := Generic6DOFJoint3D.new()
	joint.name = "Interlock_%d_%d" % [lower.get_instance_id(), upper.get_instance_id()]
	add_child(joint)
	# On the shared face, oriented with the upper block.
	joint.global_transform = Transform3D(upper.global_transform.basis,
		(lower.global_position + upper.global_position) * 0.5)
	joint.node_a = joint.get_path_to(lower)
	joint.node_b = joint.get_path_to(upper)
	# The two blocks genuinely rest on one another and must keep doing so: the
	# joint carries the shear, the contact carries the weight.
	joint.exclude_nodes_from_collision = false
	# All six degrees held to a stud's clearance in its socket. Written out per
	# axis because Godot exposes three separate setter methods rather than an
	# indexable axis.
	joint.set_flag_x(Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_LIMIT, true)
	joint.set_flag_y(Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_LIMIT, true)
	joint.set_flag_z(Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_LIMIT, true)
	joint.set_flag_x(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
	joint.set_flag_y(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
	joint.set_flag_z(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
	joint.set_param_x(Generic6DOFJoint3D.PARAM_LINEAR_LOWER_LIMIT, -PLAY_SHIFT)
	joint.set_param_x(Generic6DOFJoint3D.PARAM_LINEAR_UPPER_LIMIT, PLAY_SHIFT)
	joint.set_param_y(Generic6DOFJoint3D.PARAM_LINEAR_LOWER_LIMIT, -PLAY_SHIFT)
	joint.set_param_y(Generic6DOFJoint3D.PARAM_LINEAR_UPPER_LIMIT, PLAY_SHIFT)
	joint.set_param_z(Generic6DOFJoint3D.PARAM_LINEAR_LOWER_LIMIT, -PLAY_SHIFT)
	joint.set_param_z(Generic6DOFJoint3D.PARAM_LINEAR_UPPER_LIMIT, PLAY_SHIFT)
	joint.set_param_x(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, -PLAY_TWIST)
	joint.set_param_x(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, PLAY_TWIST)
	joint.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, -PLAY_TWIST)
	joint.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, PLAY_TWIST)
	joint.set_param_z(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, -PLAY_TWIST)
	joint.set_param_z(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, PLAY_TWIST)
	locks.append({
		"a": lower,
		"b": upper,
		"joint": joint,
		"rest": lower.global_transform.affine_inverse() * upper.global_transform,
	})

# Frees every joint touching `body`. Returns how many went. `failure` says
# whether this was the interlock giving way or a deliberate cut.
func release(body: RigidBody3D, failure := true) -> int:
	var kept: Array = []
	var gone := 0
	for entry in locks:
		if entry["a"] == body or entry["b"] == body:
			var joint: Node = entry["joint"]
			if is_instance_valid(joint):
				joint.queue_free()
			gone += 1
		else:
			kept.append(entry)
	locks = kept
	if failure:
		broken += gone
	else:
		cut += gone
	return gone

# Used by the yard reset. Always a deliberate cut: the bodies are about to be
# placed back by hand, and teleporting a pair that is still constrained to
# each other is how you get a wall that explodes on reset.
func release_all() -> int:
	var gone := locks.size()
	for entry in locks:
		var joint: Node = entry["joint"]
		if is_instance_valid(joint):
			joint.queue_free()
	locks.clear()
	cut += gone
	return gone

# ----------------------------------------------------------------- placing ---

# Every block whose top face is at `bottom_y` and which overlaps `xform` in
# plan by at least one stud. More than one is the normal case: a block laid in
# a running bond bridges two below it, and that cross-linking is most of why a
# wall behaves as one body rather than as independent columns.
func _supports_under(block: RigidBody3D, xform: Transform3D,
		size: Vector3) -> Array[RigidBody3D]:
	var found: Array[RigidBody3D] = []
	var bottom: float = xform.origin.y - size.y * 0.5
	for other in blocks:
		if other == block or not is_instance_valid(other):
			continue
		var other_size := _size_of(other)
		var top: float = other.global_position.y + other_size.y * 0.5
		if absf(top - bottom) > 0.035:
			continue
		if _tilt_of(other) > SUPPORT_LEVEL:
			continue
		if _bearing(xform, size, other.global_transform, other_size) < MIN_BEARING:
			continue
		found.append(other)
	return found

# The smaller of the two plan overlaps between two boxes, in metres.
func _bearing(a_xform: Transform3D, a_size: Vector3,
		b_xform: Transform3D, b_size: Vector3) -> float:
	var ah := _half_extent(a_xform, a_size)
	var bh := _half_extent(b_xform, b_size)
	var gap := a_xform.origin - b_xform.origin
	var over_x: float = ah.x + bh.x - absf(gap.x)
	var over_z: float = ah.z + bh.z - absf(gap.z)
	return minf(over_x, over_z)

# Would this pose push through a block that is already there?
func _obstructed(block: RigidBody3D, xform: Transform3D, size: Vector3,
		allowed: Array) -> bool:
	var h := _half_extent(xform, size)
	for other in blocks:
		if other == block or not is_instance_valid(other) or other in allowed:
			continue
		var oh := _half_extent(other.global_transform, _size_of(other))
		var gap := xform.origin - other.global_position
		# A 25 mm slack so two blocks resting face to face do not read as
		# overlapping each other.
		if absf(gap.x) < h.x + oh.x - 0.025 \
				and absf(gap.y) < h.y + oh.y - 0.025 \
				and absf(gap.z) < h.z + oh.z - 0.025:
			return true
	return false

# The lattice pose `block` would take if it were placed on `support`, or an
# empty dictionary when it is not close enough to count as placed there.
func _lattice_pose(block: RigidBody3D, support: RigidBody3D) -> Dictionary:
	var size := _size_of(block)
	var support_size := _size_of(support)
	var support_top: float = support.global_position.y + support_size.y * 0.5
	var bottom: float = block.global_position.y - size.y * 0.5
	if absf(support_top - bottom) > SNAP_RISE:
		return {}
	if _tilt_of(support) > SUPPORT_LEVEL:
		return {}

	var support_yaw := _yaw_of(support)
	var turn := wrapf(_yaw_of(block) - support_yaw, -PI, PI)
	var quarter: float = roundf(turn / (PI * 0.5)) * (PI * 0.5)
	if absf(wrapf(turn - quarter, -PI, PI)) > SNAP_YAW:
		return {}

	# A quarter turn swaps which way the block is long.
	var footprint := Vector2(size.x, size.z)
	if int(roundf(absf(quarter) / (PI * 0.5))) % 2 == 1:
		footprint = Vector2(size.z, size.x)

	var frame := Basis(Vector3.UP, support_yaw)
	var local: Vector3 = frame.inverse() * (block.global_position - support.global_position)
	var cell_x: float = roundf(local.x / KIT.PITCH) * KIT.PITCH
	var cell_z: float = roundf(local.z / KIT.PITCH) * KIT.PITCH
	if absf(local.x - cell_x) > SNAP_REACH or absf(local.z - cell_z) > SNAP_REACH:
		return {}

	# Bearing, in the support's own frame where both boxes are axis aligned.
	var bearing_x: float = (support_size.x + footprint.x) * 0.5 - absf(cell_x)
	var bearing_z: float = (support_size.z + footprint.y) * 0.5 - absf(cell_z)
	if minf(bearing_x, bearing_z) < MIN_BEARING:
		return {}

	var origin: Vector3 = support.global_position + frame * Vector3(
		cell_x, support_size.y * 0.5 + size.y * 0.5, cell_z)
	return {
		"xform": Transform3D(Basis(Vector3.UP, support_yaw + quarter), origin),
		"bearing": minf(bearing_x, bearing_z),
	}

func _at_rest(block: RigidBody3D) -> bool:
	return block.linear_velocity.length() <= SNAP_SPEED \
		and block.angular_velocity.length() <= SNAP_SPIN

# Lines a block up with the world lattice when it is sitting on the ground with
# nothing under it. Height is left exactly where the block settled: the yard
# gets dug, graded and driven over, so the ground is not at a known level and
# forcing one would bury the block or float it. Yaw and plan position are
# enough to make a first course come out straight, and the first course is what
# everything above it inherits.
func _ground_square(block: RigidBody3D) -> bool:
	var size := _size_of(block)
	var yaw := _yaw_of(block)
	var quarter: float = roundf(yaw / (PI * 0.5)) * (PI * 0.5)
	if absf(wrapf(yaw - quarter, -PI, PI)) > SNAP_YAW:
		return false
	var cell_x: float = roundf(block.global_position.x / KIT.PITCH) * KIT.PITCH
	var cell_z: float = roundf(block.global_position.z / KIT.PITCH) * KIT.PITCH
	if absf(block.global_position.x - cell_x) > SNAP_REACH \
			or absf(block.global_position.z - cell_z) > SNAP_REACH:
		return false
	var xform := Transform3D(Basis(Vector3.UP, quarter),
		Vector3(cell_x, block.global_position.y, cell_z))
	# A block already square has nothing to correct, and without this the
	# check ran again every tick for the whole time it sat there: it kept
	# "succeeding" against its own position, so the count climbed by 120 a
	# second and told you nothing about how many blocks had been lined up.
	var correction: float = (xform.origin - block.global_position).length()
	if correction < 0.004 and absf(wrapf(yaw - quarter, -PI, PI)) < deg_to_rad(0.6):
		return false
	if _obstructed(block, xform, size, []):
		return false
	_settle_into(block, xform)
	snapped_to_ground += 1
	return true

func _settle_into(block: RigidBody3D, xform: Transform3D) -> void:
	block.linear_velocity = Vector3.ZERO
	block.angular_velocity = Vector3.ZERO
	block.global_transform = xform
	_velocity[block.get_instance_id()] = Vector3.ZERO
	_settle[block.get_instance_id()] = SETTLE_TICKS

# Tries to place `block`. Returns true if it was snapped this tick.
func _try_place(block: RigidBody3D) -> bool:
	if block == _held or locks_on(block) > 0:
		return false
	if not _at_rest(block) or _tilt_of(block) > SNAP_TILT:
		return false
	if _settle.get(block.get_instance_id(), 0) > 0:
		return false

	var best: Dictionary = {}
	var best_support: RigidBody3D = null
	for other in blocks:
		if other == block or other == _held or not is_instance_valid(other):
			continue
		if not _at_rest(other):
			continue
		var pose := _lattice_pose(block, other)
		if pose.is_empty():
			continue
		if float(pose["bearing"]) > float(best.get("bearing", 0.0)):
			best = pose
			best_support = other

	if best_support == null:
		return _ground_square(block)

	var size := _size_of(block)
	var xform: Transform3D = best["xform"]
	var supports := _supports_under(block, xform, size)
	if not best_support in supports:
		supports.append(best_support)
	if _obstructed(block, xform, size, supports):
		return false

	_settle_into(block, xform)
	for support in supports:
		_weld(support, block)
	placed += 1
	return true

# ------------------------------------------------------------------- ticks ---

# `held` is whatever the machine currently has on the strap. A block being
# lifted has its joints cut: a wall is one body once it is built, so without
# this the strap would be asked to pick the whole wall up by one corner, which
# it cannot do, and the block would simply refuse to come away.
func step(_delta: float, held: RigidBody3D = null) -> void:
	_held = held if is_instance_valid(held) and is_block(held) else null
	if _held != null and locks_on(_held) > 0:
		release(_held, false)

	_tick += 1
	_prune()
	_check_breaks()
	# Staggered by the block's own id, so the work spreads across ticks
	# instead of every block being searched on the same one.
	for block in blocks:
		if is_instance_valid(block) \
				and (_tick + int(block.get_instance_id())) % PLACE_EVERY == 0:
			_try_place(block)
	for block in blocks:
		if is_instance_valid(block):
			var id := block.get_instance_id()
			_velocity[id] = block.linear_velocity
			if _settle.get(id, 0) > 0:
				_settle[id] = int(_settle[id]) - 1

func _prune() -> void:
	var kept: Array = []
	for entry in locks:
		if is_instance_valid(entry["a"]) and is_instance_valid(entry["b"]) \
				and is_instance_valid(entry["joint"]):
			kept.append(entry)
	locks = kept
	var live: Array[RigidBody3D] = []
	for block in blocks:
		if is_instance_valid(block):
			live.append(block)
	blocks = live

func _check_breaks() -> void:
	var doomed: Array[RigidBody3D] = []
	for block in blocks:
		var id := block.get_instance_id()
		if _settle.get(id, 0) > 0 or locks_on(block) == 0:
			continue
		if _tilt_of(block) > BREAK_TILT:
			doomed.append(block)
			continue
		var change: float = (block.linear_velocity
			- Vector3(_velocity.get(id, block.linear_velocity))).length()
		if change > BREAK_SHOCK:
			doomed.append(block)
	for block in doomed:
		release(block)

	# Joints forced past their own play. Checked after the per-block rules so a
	# pair already condemned above is not counted twice.
	var sheared: Array = []
	for entry in locks:
		var lower: RigidBody3D = entry["a"]
		var upper: RigidBody3D = entry["b"]
		if _settle.get(upper.get_instance_id(), 0) > 0:
			continue
		var now: Transform3D = lower.global_transform.affine_inverse() * upper.global_transform
		var rest: Transform3D = entry["rest"]
		var shift: float = (now.origin - rest.origin).length()
		var twist: float = now.basis.get_rotation_quaternion().angle_to(
			rest.basis.get_rotation_quaternion())
		if shift > BREAK_SHIFT or twist > BREAK_TWIST:
			sheared.append(entry)
	for entry in sheared:
		if is_instance_valid(entry["joint"]):
			entry["joint"].queue_free()
		locks.erase(entry)
		broken += 1

# ------------------------------------------------------------------ report ---

func next_kind() -> String:
	return KIT.SERIES[series_index % KIT.SERIES.size()]

func report() -> String:
	return ("BLOCK_YARD blocks=%d interlocks=%d placed=%d broken=%d cut=%d"
		+ " ground_squared=%d") % [blocks.size(), locks.size(), placed,
		broken, cut, snapped_to_ground]

func status() -> String:
	return "blocks %d  locked %d  next %s" % [
		blocks.size(), locks.size(),
		next_kind().replace("Block_", "")]
