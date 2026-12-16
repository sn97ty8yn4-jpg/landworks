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

const PROBE = preload("res://landworks/scripts/frame_probe.gd")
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
# The rating of one interlock, in newtons of horizontal load.
#
# This is the number the whole feature turns on, and it is a FORCE, measured
# where the block meets the world rather than inferred from how far it has
# moved. block_body.gd sums Jolt's contact impulses over the step, which is
# what a force is, and the yard compares the horizontal part of it against
# this. A stud in a socket resists sideways load and little else, so shear is
# the right thing to rate it by.
#
# Calibrated against the two topple gates by MEASURING what a joint actually
# carries in each, rather than by picking a number that looked about right.
# The measured per-joint load is larger than the push applied at the top of
# the column, because it includes the weight coming through the contact.
#
#   1,700 N push, which the wall must carry:   2,669 N per joint
#   2,600 N push, which must put it over:      5,050 N per joint
#
# So the rating sat between them at 3,800 N, with roughly a third of margin
# either way. The first attempt at 11,000 N was never reached by anything,
# which meant the force rule never fired and the lean backstop was quietly
# doing all the work - the gates passed and the feature did not exist.
#
# Those figures were for 950 kg/m3 blocks. 918e017 made them 550 kg/m3
# hollow-core and left the rating alone, which put it back in exactly that
# state: re-measured on the four-high cube column (141 kg a block), a push
# the column carries loads a joint to at most 213 N, and every push that
# topples it peaks between 2,687 and 3,324 N - none of them near 3,800, so
# every break was the lean backstop again. 2,000 N is a third under the
# lowest topple peak and nine times the most a standing column carries.
const SHEAR_RATING_N := 2000.0
# A joint shares the load with any other joint on the same block - a block in
# a running bond bridges two below it and each carries about half - so the
# rating is per joint and the measured load is divided between them.
#
# Lean is kept as well, and only as a backstop. A wall that goes over slowly
# enough never develops much shear, and would otherwise land as one casting.
const BREAK_TILT := deg_to_rad(13.0)
# Ticks of quiet after a block is snapped before any break rule is tested. The
# snap teleports the block and zeroes its velocity, and the solver then takes a
# few steps to settle the new joint; testing during that would break every
# joint on the tick it was made.
const SETTLE_TICKS := 32

const MAX_BLOCKS := 120

# Placement looks only at blocks in the neighbouring buckets of a coarse grid
# rather than at every block in the bay.
#
# The search is every free block against every other, which at 28 blocks was
# nothing and at 120 is fourteen thousand lattice tests a sweep. A block can
# only stack on one it is touching, so a bucket a little wider than the
# longest block is all the reach the search needs.
const BUCKET_M := 2.0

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
# The largest per-joint load that actually broke something, for reporting.
var last_break_n := 0.0
# The largest per-joint load seen on any interlock, broken or not. This is
# what the rating has to be set against.
var peak_load_n := 0.0
var series_index := 0

var _settle: Dictionary = {}
var _held: RigidBody3D = null
var _tick := 0
var _buckets: Dictionary = {}
# Which bucket each block was filed under, by instance id, so a tick only
# has to re-file the blocks that are awake.
var _filed: Dictionary = {}
var _filed_count := -1
# Blocks that have had a placement check while asleep. Asleep, nothing about
# them or what they sit on can change - a support moving under a block wakes
# it through the contact - so the same search would get the same answer.
var _checked_asleep: Dictionary = {}

func _bucket_of(at: Vector3) -> Vector2i:
	return Vector2i(int(floor(at.x / BUCKET_M)), int(floor(at.z / BUCKET_M)))

# Rebuilt whole when the set of blocks changes, and every INDEX_REFRESH
# ticks regardless, so it cannot go stale for long. Between those, only
# blocks that are awake are re-filed: a sleeping block has not moved. It was
# rebuilt whole every tick, which with a hundred blocks asleep in the stock
# pile was a third of a millisecond each tick spent re-filing nothing.
const INDEX_REFRESH := 60
func _rebuild_index() -> void:
	if blocks.size() != _filed_count or _tick % INDEX_REFRESH == 0:
		_buckets.clear()
		_filed.clear()
		for block in blocks:
			if not is_instance_valid(block):
				continue
			if not block.sleeping:
				_checked_asleep.erase(block.get_instance_id())
			_file(block, _bucket_of(block.global_position))
		_filed_count = blocks.size()
		return
	for block in blocks:
		if block.sleeping or not is_instance_valid(block):
			continue
		var id := block.get_instance_id()
		# Awake means it may have moved, so its last placement check no
		# longer stands.
		_checked_asleep.erase(id)
		var key := _bucket_of(block.global_position)
		var old: Variant = _filed.get(id)
		if old == key:
			continue
		if old != null and _buckets.has(old):
			(_buckets[old] as Array).erase(block)
		_file(block, key)

func _file(block: RigidBody3D, key: Vector2i) -> void:
	if not _buckets.has(key):
		_buckets[key] = []
	_buckets[key].append(block)
	_filed[block.get_instance_id()] = key

# Everything in the nine buckets around a point. A block can only stack on
# one it is touching, so this is all the reach placement needs.
func _near(at: Vector3) -> Array:
	var found: Array = []
	var home := _bucket_of(at)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var key := Vector2i(home.x + dx, home.y + dz)
			if _buckets.has(key):
				found.append_array(_buckets[key])
	return found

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

# Joints in which `body` is the upper block, sitting on another.
func _rests_on(body: RigidBody3D) -> int:
	var found := 0
	for entry in locks:
		if entry["b"] == body:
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
	# Losing its support is news to a sleeping block.
	if gone > 0 and is_instance_valid(body):
		body.sleeping = false
	return gone

# Used by the yard reset. Always a deliberate cut: the bodies are about to be
# placed back by hand, and teleporting a pair that is still constrained to
# each other is how you get a wall that explodes on reset.
# Takes every block away, joints first. Used when a saved site is being put
# back over whatever is currently standing.
func clear_all() -> void:
	release_all()
	for block in blocks.duplicate():
		if is_instance_valid(block):
			block.queue_free()
	blocks.clear()
	_buckets.clear()
	_filed.clear()
	_filed_count = -1
	_checked_asleep.clear()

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
	for other in _near(xform.origin):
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
	for other in _near(xform.origin):
		if other == block or not is_instance_valid(other) or other in allowed:
			continue
		var neighbour: RigidBody3D = other
		var oh := _half_extent(neighbour.global_transform, _size_of(neighbour))
		var gap: Vector3 = xform.origin - neighbour.global_position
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

# Settled means slow AND standing on something. Speed alone also passes a
# block at the top of a bounce, or one just made in mid-air: the stocked wall
# is created at rest a few centimetres up, so it was interlocked before it
# had landed, dropped as one welded piece, and the landing went through the
# joints as 4 to 7 kN of shear - the starting wall came up a joint short on
# every boot.
func _at_rest(block: RigidBody3D) -> bool:
	return block.linear_velocity.length() <= SNAP_SPEED \
		and block.angular_velocity.length() <= SNAP_SPIN \
		and (not block.contact_monitor or block.get_contact_count() > 0)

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
	# Blocks sleep when they settle, and a sleeping body does not necessarily
	# notice its transform being written. Wake it, place it, and let it go
	# back to sleep on its own.
	block.sleeping = false
	block.linear_velocity = Vector3.ZERO
	block.angular_velocity = Vector3.ZERO
	block.global_transform = xform
	# Forget whatever load it saw on the way here.
	#
	# The peak is a watermark that only gets read once the block HAS an
	# interlock - an unplaced block is skipped by the break check - so it
	# accumulates from the moment the block is made. A block that was carried,
	# dropped or knocked about before being set down arrives with a large
	# stale peak, and the first tick its new joint is checked that peak breaks
	# it. Nothing had shown this because the gates place blocks gently.
	if block.has_method("forget_load"):
		block.forget_load()
	_settle[block.get_instance_id()] = SETTLE_TICKS

# Tries to place `block`. Returns true if it was snapped this tick.
func _try_place(block: RigidBody3D) -> bool:
	# Only a block that already SITS on something is placed. Being the lower
	# half of a joint says nothing about what this block rests on: checked
	# against every lock, a block that had something interlock on top of it
	# first could never itself lock to the one beneath, so whether a column
	# of four came out with two joints or three depended on which order the
	# staggered search happened to visit its blocks in.
	if block == _held or _rests_on(block) > 0:
		return false
	if not _at_rest(block) or _tilt_of(block) > SNAP_TILT:
		return false
	if _settle.get(block.get_instance_id(), 0) > 0:
		return false

	var best: Dictionary = {}
	var best_support: RigidBody3D = null
	for other in _near(block.global_position):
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
	PROBE.enter("    yard index")
	_prune()
	_rebuild_index()
	PROBE.leave("    yard index")
	PROBE.enter("    yard breaks")
	_check_breaks()
	PROBE.leave("    yard breaks")
	# Staggered by the block's own id, so the work spreads across ticks
	# instead of every block being searched on the same one.
	PROBE.enter("    yard place")
	for block in blocks:
		if is_instance_valid(block) \
				and (_tick + int(block.get_instance_id())) % PLACE_EVERY == 0:
			var id := block.get_instance_id()
			if block.sleeping and _checked_asleep.has(id):
				continue
			_try_place(block)
			# Only a check that could have succeeded counts: one turned away
			# by the settle count or the strap has to be made again.
			if block.sleeping and block != _held and _settle.get(id, 0) <= 0:
				_checked_asleep[id] = true
			else:
				_checked_asleep.erase(id)
	PROBE.leave("    yard place")
	for block in blocks:
		if is_instance_valid(block):
			var id := block.get_instance_id()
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

# The interlock fails on MEASURED LOAD.
#
# Each block reports the horizontal force it is carrying, summed by
# block_body.gd from Jolt's own contact impulses over the step, which is what
# a force is. That load is shared between the joints on the block - a block
# bridging two below it puts about half through each - and a joint carrying
# more than its rating lets go.
#
# This replaced three proxies: how far the block had leaned, how far its
# joint had been pushed past the pose it was made at, and how sharply its
# velocity changed. They worked, but none of them was a force, so the
# strength of an interlock could not be stated in newtons or compared with
# anything. Lean is kept as a backstop and nothing else: a wall that goes
# over slowly never develops much shear, and without it would land as one
# casting instead of coming apart.
func _check_breaks() -> void:
	var doomed: Array[RigidBody3D] = []
	var overloaded: Array[RigidBody3D] = []
	for block in blocks:
		# A sleeping block has had no contacts since it was last read, so
		# it has no new load and has not leaned. Its peak is still collected
		# the tick it wakes.
		if block.sleeping:
			continue
		var id := block.get_instance_id()
		var holding := locks_on(block)
		if _settle.get(id, 0) > 0 or holding == 0:
			continue
		if _tilt_of(block) > BREAK_TILT:
			doomed.append(block)
			continue
		# Peak since the last look, not the instantaneous value: a bucket
		# catching a wall is over in a few steps, and the yard must not be
		# able to look either side of it.
		var carried: float = block.take_peak_shear() / float(holding)
		peak_load_n = maxf(peak_load_n, carried)
		if carried > SHEAR_RATING_N:
			overloaded.append(block)
			last_break_n = maxf(last_break_n, carried)
	for block in doomed:
		release(block)
	for block in overloaded:
		release(block)

# ------------------------------------------------------------------ report ---

func next_kind() -> String:
	return KIT.SERIES[series_index % KIT.SERIES.size()]

func report() -> String:
	return ("BLOCK_YARD blocks=%d/%d interlocks=%d placed=%d broken=%d cut=%d"
		+ " ground_squared=%d rating_N=%.0f worst_break_N=%.0f") % [
		blocks.size(), MAX_BLOCKS, locks.size(), placed, broken, cut,
		snapped_to_ground, SHEAR_RATING_N, last_break_n]

func status() -> String:
	return "blocks %d  locked %d  next %s" % [
		blocks.size(), locks.size(),
		next_kind().replace("Block_", "")]
