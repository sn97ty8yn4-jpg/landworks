# The rotating demolition grab (Durham_Rotating_Grab_V2, assets/grab): a
# five-tine 3+2 sorting grab for the excavator, 430 kg, 30 kN of clamp.
#
# M cycles the arm's tools: bucket, auger, grab. With the grab on:
#  - it is pinned into the quick hitch (quick_hitch.gd) on the bucket
#    knuckle, so the bucket lever tilts it as it would a bucket;
#  - the jaws are on the auxiliary circuit: hold Shift with the bucket keys
#    (4/6), or the pad's auger button with the bucket stick - curl closes,
#    dump opens, and they hold where they are left;
#  - the boom-offset buttons (D-pad left/right, [ and ]) turn the rotator,
#    round and round;
#  - the bucket body becomes the grab's carrier: its shell and soil handling
#    are off, and it carries the adapter.
# It goes on folded up, the bucket joint at full curl. Until every part of
# it is clear of the ground it collides with nothing: fitted on a low arm it
# would otherwise be made inside the ground, under the soil's collider, and
# trapped there with the arm pinned to it.
#
# All of it is physics:
#  - the head hangs on a motor hinge under the hanger (the rotator);
#  - each jaw is its own body on a motor hinge, its tines the pack's
#    collision segments;
#  - the jaw motors are capped at the clamp torque. Closing on something,
#    they stall against it and squeeze at that force for as long as the
#    lever has asked them to close past it - a pilot-checked circuit holds
#    its pressure - so a load is held by friction alone. Gripped off centre
#    it swings and can slip; nothing is pinned to the grab and nothing is
#    snapped into it.
# What the grab holds pulls on the arm through the same joints a bucket
# load does, so a long reach with a heavy timber can lift the tracks.
#
# The pack's grab is drawn for a bigger machine than the KX080: everything of
# it - art, collision, pivots, the clamp's lever arm - is built at SIZE.
#
# Only the pack's model and its metadata are used. Its controller, scene and
# Python were not run (and are not in the project).
extends Node3D

const MODELS = preload("res://landworks/scripts/model_library.gd")
const DIR := "res://landworks/assets/grab/"
const MODEL := DIR + "DP_rotating_demolition_grab.glb"
const META := DIR + "grab_metadata.json"
# The pack's grab, 30% too big for this machine, built at 1/1.3 of its size.
const SIZE := 1.0 / 1.3

# 53 degrees each jaw, closed to fully open (the pack's Open_Close_Cycle).
const OPEN_RAD := 0.925025
# The 430 kg split over the parts: the adapter and fixed rotator top ride on
# the hanger, the slew housing and carrier on the head, the rest in the jaws.
const HANGER_KG := 150.0
const HEAD_KG := 120.0
const JAW_KG := 80.0
# 30 kN of clamp at the middle of the throat, 0.6 m out from the pins at
# the pack's size.
const CLAMP_N := 30000.0
const JAW_TORQUE_NM := CLAMP_N * 0.6 * SIZE
# A full stroke in about 1.7 s, open to closed, unloaded.
const JAW_RATE_RADS := 0.55
# How far the lever runs the jaws' target past where a blocked jaw stands.
# That gap is what keeps the clamp pressure on once the lever is let go.
const LEAD_RAD := 0.25
# How hard the jaws damp a load rocking them both one way (see _physics).
const SWING_DAMP := 1.5
# The rotator: about 9 rpm, 4 kN.m.
const ROTATE_RADS := 0.95
const ROTATE_TORQUE_NM := 4000.0
# The Jolt hinge motor turns the child the opposite way to the angle these
# scripts measure about the same axis (as on the arm's own pins).
const MOTOR_SIGN := -1.0

const JAW_NAMES := ["Jaw_3Tine", "Jaw_2Tine"]
# Which way each jaw opens about the hinge axis: the three-tine jaw by +Z,
# the two-tine one by -Z.
const JAW_SIDE := [1.0, -1.0]
# Head parts that give it its collision box.
const HEAD_SOLID := ["Slew_lower_housing", "Motor_housing", "Valve_block",
	"Carrier_top_plate", "Carrier_core", "Pivot_cheek_-1_0", "Pivot_cheek_-1_1",
	"Pivot_cheek_1_0", "Pivot_cheek_1_1"]

var digger: Node
var earth: Node3D
# The quick hitch the grab pins into; without one it pins at the bucket pin.
var hitch: Node3D
var mounted := false
# True from fitting until the grab is first clear of the ground.
var fitting := false
var head: RigidBody3D
var jaws: Array[RigidBody3D] = []
# Where the lever has asked each jaw to be, as an opening angle (0 closed).
var jaw_target: Array[float] = [OPEN_RAD, OPEN_RAD]
# The squeeze, 0..1 of the clamp force: how hard the jaws are pressing on
# something they have stopped against.
var squeeze := 0.0
# True for the one tick a jaw first meets something while closing.
var bit := false
var rotate_rate := 0.0
var jaw_rate := 0.0
# Tests can command the grab without a lever.
var command_override := Vector2(NAN, NAN)

var _meta: Dictionary = {}
var _frame := Transform3D.IDENTITY        # grab root, in the hanger's frame
var _up_local := Vector3.UP               # its up, in the hanger's frame
var _rotator_at := Vector3(0, -0.37, 0)
var _pivots: Array[Vector3] = []
var _rot_joint: HingeJoint3D
var _jaw_joints: Array[HingeJoint3D] = []
var _rotate_hold := 0.0
var _rotating := false
var _hidden: Array[GeometryInstance3D] = []
var _disabled: Array[CollisionShape3D] = []
var _hanger_shapes: Array[CollisionShape3D] = []
var _hanger_art: Node3D
var _cylinders: Array[Dictionary] = []
var _was_touching := [false, false]
var _pressing := [0.0, 0.0]
var _last_opening := [INF, INF]
var _lever_held := false
var _jaw_material: PhysicsMaterial

static func available() -> bool:
	return FileAccess.file_exists(MODEL) and FileAccess.file_exists(META)

func _ready() -> void:
	var text := FileAccess.get_file_as_string(META)
	var parsed: Variant = JSON.parse_string(text)
	_meta = parsed if parsed is Dictionary else {}
	_rotator_at = _vec(_meta.get("rotator_origin", [0, -0.37, 0]))
	var pivots: Dictionary = _meta.get("jaw_pivots", {})
	for jaw_name in JAW_NAMES:
		_pivots.append(_vec(pivots.get(jaw_name, [0, -0.3, 0])))
	_jaw_material = PhysicsMaterial.new()
	_jaw_material.friction = 0.9
	_jaw_material.rough = true
	_jaw_material.bounce = 0.0

static func _vec(v: Variant) -> Vector3:
	var a: Array = v
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

# The grab's own frame on the knuckle: its pin datum in the quick hitch's
# hooks, its +Z (the adapter pins' axis) along the bucket pin, its +Y up the
# hitch. With no hitch, at the bucket pin and pointing along the line to
# where the bucket's teeth were.
func _hanger_frame() -> Transform3D:
	if hitch != null and hitch.has_method("mount_frame"):
		var f: Transform3D = hitch.mount_frame()
		_up_local = f.basis.y.normalized()
		return f
	var tip: Vector3 = digger.bucket_tip
	var up := -Vector3(0.0, tip.y, tip.z).normalized()
	_up_local = up
	var z := Vector3.RIGHT
	var x := up.cross(z)
	return Transform3D(Basis(x, up, z), Vector3.ZERO)

# --- on and off the arm ---

func mount(on: bool) -> void:
	if on == mounted:
		return
	mounted = on
	var bucket: RigidBody3D = digger.bucket
	if on:
		_frame = _hanger_frame()
		_hidden.clear()
		for node in bucket.find_children("*", "GeometryInstance3D", true, false):
			var g := node as GeometryInstance3D
			if g.visible and not g.has_meta("quick_hitch"):
				g.visible = false
				_hidden.append(g)
		_disabled.clear()
		for child in bucket.get_children():
			if child is CollisionShape3D and not (child as CollisionShape3D).disabled:
				(child as CollisionShape3D).disabled = true
				_disabled.append(child)
		bucket.mass = HANGER_KG
		bucket.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_AUTO
		_build()
		digger.set("grab_mode", true)
		jaw_target = [OPEN_RAD, OPEN_RAD]
		_rotate_hold = 0.0
		digger.target_angles["bucket"] = float(digger.joint_limits("bucket").x)
		fitting = true
		for body in bodies():
			body.collision_layer = 0
			body.collision_mask = 0
	else:
		digger.set("grab_mode", false)
		_tear_down()
		for g in _hidden:
			if is_instance_valid(g):
				g.visible = true
		_hidden.clear()
		for shape in _disabled:
			if is_instance_valid(shape):
				shape.disabled = false
		_disabled.clear()
		squeeze = 0.0

func bodies() -> Array[RigidBody3D]:
	var out: Array[RigidBody3D] = []
	if head != null:
		out.append(head)
	out.append_array(jaws)
	return out

func _build() -> void:
	var bucket: RigidBody3D = digger.bucket
	var model := MODELS.instance(MODEL)
	var root: Node3D = model.find_child("GrabRoot", true, false) if model != null else null
	var rotator: Node3D = root.find_child("Rotator", false, false) if root != null else null
	var grab_world: Transform3D = bucket.global_transform * _frame
	# The hanger: the adapter and fixed rotator top, with the pack's two
	# carrier boxes as its collision.
	_hanger_art = Node3D.new()
	_hanger_art.name = "GrabHangerArt"
	bucket.add_child(_hanger_art)
	_hanger_art.transform = _frame * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * SIZE), Vector3.ZERO)
	if root != null:
		for child in root.get_children():
			if child != rotator:
				child.reparent(_hanger_art, false)
	_hanger_shapes.clear()
	for box in _meta.get("carrier_collision_boxes", []):
		var shape := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = _vec(box["size"]) * SIZE
		shape.shape = b
		shape.transform = _frame * Transform3D(Basis.IDENTITY, _vec(box["center"]) * SIZE)
		bucket.add_child(shape)
		_hanger_shapes.append(shape)
	# The head, on the rotator.
	head = _body("GrabHead", HEAD_KG)
	head.global_transform = grab_world * Transform3D(Basis.IDENTITY, _rotator_at * SIZE)
	var head_art := Node3D.new()
	head_art.name = "Art"
	head_art.scale = Vector3.ONE * SIZE
	head.add_child(head_art)
	var jaw_nodes: Array[Node3D] = []
	var solid := AABB()
	var first := true
	if rotator != null:
		for jaw_name in JAW_NAMES:
			jaw_nodes.append(rotator.find_child(jaw_name, false, false) as Node3D)
		for child in rotator.get_children():
			if jaw_nodes.has(child):
				continue
			child.reparent(head_art, false)
			if HEAD_SOLID.has(str(child.name)) and child is MeshInstance3D:
				var box: AABB = (child as MeshInstance3D).transform * (child as MeshInstance3D).get_aabb()
				solid = box if first else solid.merge(box)
				first = false
	if first:
		solid = AABB(Vector3(-0.35, -0.45, -0.25), Vector3(0.7, 0.45, 0.5))
	var head_shape := CollisionShape3D.new()
	var head_box := BoxShape3D.new()
	head_box.size = solid.size * SIZE
	head_shape.shape = head_box
	head_shape.position = solid.get_center() * SIZE
	head.add_child(head_shape)
	# The jaws, built half open: Jolt's hinge limit is symmetric about the
	# pose a joint is made in, so building there gives stops at closed and
	# fully open.
	jaws.clear()
	_jaw_joints.clear()
	var segments: Array = _meta.get("jaw_collision_segments", [])
	for i in JAW_NAMES.size():
		var jaw := _body(JAW_NAMES[i], JAW_KG)
		jaw.physics_material_override = _jaw_material
		var half := Basis(Vector3.BACK, JAW_SIDE[i] * OPEN_RAD * 0.5)
		jaw.global_transform = head.global_transform * Transform3D(half, _pivots[i] * SIZE)
		if i < jaw_nodes.size() and jaw_nodes[i] != null:
			var art := Node3D.new()
			art.name = "Art"
			art.scale = Vector3.ONE * SIZE
			jaw.add_child(art)
			for child in jaw_nodes[i].get_children():
				child.reparent(art, false)
		for seg in segments:
			if str(seg["jaw"]) != JAW_NAMES[i]:
				continue
			var a := _vec(seg["a"]) * SIZE
			var b := _vec(seg["b"]) * SIZE
			var along := (b - a).normalized()
			var shape := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(float(seg["width"]) * SIZE, a.distance_to(b) + float(seg["width"]) * SIZE * 0.5,
				float(seg["depth"]) * SIZE)
			shape.shape = box
			var basis := Basis(along.cross(Vector3.BACK), along, Vector3.BACK)
			shape.transform = Transform3D(basis.orthonormalized(), (a + b) * 0.5)
			jaw.add_child(shape)
		jaws.append(jaw)
	# Cylinders: barrel on the head, rod on the jaw's lug, both re-aimed each
	# frame from the jaw's angle.
	_cylinders.clear()
	var cylinders: Dictionary = _meta.get("cylinders", {})
	for i in JAW_NAMES.size():
		var spec: Dictionary = cylinders.get(JAW_NAMES[i], {})
		var barrel := head_art.find_child(str(spec.get("barrel", "")), false, false) as Node3D
		var rod := head_art.find_child(str(spec.get("rod", "")), false, false) as Node3D
		if barrel == null or rod == null:
			continue
		_cylinders.append({"jaw": i, "barrel": barrel, "rod": rod,
			"base": _vec(spec["base"]), "lug": _vec(spec["lug"]),
			"basis": barrel.transform.basis, "rod_basis": rod.transform.basis})
	if model != null:
		model.queue_free()
	# Joints: the rotator under the hanger, each jaw on the head.
	_rot_joint = _hinge("GrabRotator", bucket, head, head.global_position,
		grab_world.basis.y.normalized(), 0.0)
	for i in jaws.size():
		_jaw_joints.append(_hinge("Grab" + JAW_NAMES[i], head, jaws[i],
			head.to_global(_pivots[i] * SIZE), head.global_basis.z.normalized(),
			OPEN_RAD * 0.5 + 0.03))
	# The jaws pass through each other (their tines intermesh), and nothing
	# of the grab collides with the arm that carries it.
	var machine: Array = []
	for part in ["undercarriage", "upper", "king_post", "boom", "stick", "bucket"]:
		var body = digger.get(part)
		if body is PhysicsBody3D:
			machine.append(body)
	for body in bodies():
		for other in machine:
			body.add_collision_exception_with(other)
	jaws[0].add_collision_exception_with(jaws[1])
	_pose_cylinders()

func _body(label: String, kg: float) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.name = label
	body.mass = kg
	body.can_sleep = false
	body.continuous_cd = true
	body.linear_damp = 0.06
	body.angular_damp = 0.15
	body.collision_layer = 2
	body.collision_mask = 1
	body.contact_monitor = true
	body.max_contacts_reported = 8
	add_child(body)
	return body

func _hinge(label: String, a: PhysicsBody3D, b: PhysicsBody3D, at: Vector3,
		axis: Vector3, limit: float) -> HingeJoint3D:
	var joint := HingeJoint3D.new()
	joint.name = label
	add_child(joint)
	joint.global_transform = Transform3D(Basis(Quaternion(Vector3.BACK, axis)), at)
	joint.node_a = joint.get_path_to(a)
	joint.node_b = joint.get_path_to(b)
	joint.exclude_nodes_from_collision = true
	joint.set_flag(HingeJoint3D.FLAG_USE_LIMIT, limit > 0.0)
	if limit > 0.0:
		joint.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, -limit)
		joint.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, limit)
	joint.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR, true)
	joint.set_param(HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY, 0.0)
	return joint

func _tear_down() -> void:
	for joint in _jaw_joints:
		if is_instance_valid(joint):
			joint.queue_free()
	_jaw_joints.clear()
	if is_instance_valid(_rot_joint):
		_rot_joint.queue_free()
	_rot_joint = null
	for body in bodies():
		if is_instance_valid(body):
			body.queue_free()
	head = null
	jaws.clear()
	for shape in _hanger_shapes:
		if is_instance_valid(shape):
			shape.queue_free()
	_hanger_shapes.clear()
	if is_instance_valid(_hanger_art):
		_hanger_art.queue_free()
	_hanger_art = null
	_cylinders.clear()

# --- measuring ---

# How far a jaw is open, 0 closed to OPEN_RAD.
func opening(i: int) -> float:
	if head == null or i >= jaws.size():
		return 0.0
	var rel: Basis = head.global_basis.orthonormalized().inverse() * jaws[i].global_basis.orthonormalized()
	return JAW_SIDE[i] * atan2(rel.x.y, rel.x.x)

# The open fraction, 0..1, of the two jaws together.
func open_fraction() -> float:
	return clampf((opening(0) + opening(1)) * 0.5 / OPEN_RAD, 0.0, 1.0)

# The head's turn on the rotator, -PI..PI.
func rotation_rad() -> float:
	if head == null:
		return 0.0
	var hanger: Basis = (digger.bucket.global_basis * _frame.basis).orthonormalized()
	var rel: Basis = hanger.inverse() * head.global_basis.orthonormalized()
	return atan2(rel.z.x, rel.z.z)

# How far the lowest of the head and the tine tips is above the ground.
func _lowest_clearance() -> float:
	if head == null:
		return INF
	var points: Array[Vector3] = [head.global_position, head.to_global(Vector3(0, -0.45, 0) * SIZE)]
	for i in jaws.size():
		points.append(jaws[i].to_global(Vector3(-0.34 * JAW_SIDE[i], -0.835, 0) * SIZE))
		points.append(jaws[i].to_global(Vector3(0.315 * JAW_SIDE[i], -0.38, 0) * SIZE))
	var lowest := INF
	for p in points:
		var ground: float = earth.surface_height(p) if earth != null and earth.has_position(p) else -INF
		lowest = minf(lowest, p.y - ground)
	return lowest

# The grab's up, in the world: straight up when it points down.
func up() -> Vector3:
	return (digger.bucket.global_basis * _up_local).normalized()

# Where a timber is gripped: low in the jaws, where the tines' lower arms
# sweep together. Higher up, closed tines ring a clear throat about 0.9 m
# across, so a single post there sits loose inside them - as in a real
# sorting grab, a thin piece is pinched near the tips.
func throat() -> Vector3:
	if head == null:
		return global_position
	return head.to_global(Vector3(0, -0.98, 0) * SIZE)

# Where the two jaws' tine tips cross as they close: a thin piece here is
# pinched between them.
func tips() -> Vector3:
	if head == null:
		return global_position
	return head.to_global(Vector3(0, -1.12, 0) * SIZE)

# --- every tick ---

# close: +1 closes (curl on the jaw control), -1 opens. turn: the rotator.
func step(delta: float, close: float, turn: float) -> void:
	bit = false
	if not mounted or head == null:
		return
	if not is_nan(command_override.x):
		close = command_override.x
		turn = command_override.y
	if fitting and _lowest_clearance() > 0.05:
		fitting = false
		for body in bodies():
			body.collision_layer = 2
			body.collision_mask = 1
	var ticks := float(Engine.physics_ticks_per_second)
	# Jaws.
	# The clamp is the whole circuit's: once the jaws are pressing on
	# something, letting go of the lever leaves both holding their pressure.
	var clamping := squeeze > 0.3
	squeeze = 0.0
	jaw_rate = 0.0
	var held := absf(close) > 0.01
	# How fast each jaw opens (negative: closes), from its angle tick to
	# tick; and how fast the gap between them opens. A load clamped between
	# the jaws can swing them both one way together - one opens as the other
	# closes, the gap the same - and that swing is not the clamp letting go.
	var rates: Array = []
	var gap_w: float = 0.0
	for i in jaws.size():
		var now_i := opening(i)
		var rate: float = 0.0 if _last_opening[i] == INF else (now_i - float(_last_opening[i])) / maxf(delta, 0.0001)
		_last_opening[i] = now_i
		rates.append(rate)
		gap_w += rate
	for i in jaws.size():
		var now := opening(i)
		# Let go, free jaws stop where they are - the valve closes. Pressing
		# on something, they keep their lead: that is the clamp.
		if _lever_held and not held and not clamping:
			jaw_target[i] = clampf(now, 0.0, OPEN_RAD)
		if held:
			var t: float = jaw_target[i] - close * JAW_RATE_RADS * delta
			t = clampf(t, 0.0, OPEN_RAD)
			# Kept within reach of where the jaw is: a blocked jaw's target
			# runs LEAD_RAD past it and no further, and that lead stays when
			# the lever is let go - the clamp holds its pressure.
			if close > 0.0:
				t = maxf(t, now - LEAD_RAD)
			else:
				t = minf(t, now + LEAD_RAD)
			jaw_target[i] = t
		var error: float = jaw_target[i] - now
		var rel_w: float = (jaws[i].angular_velocity - head.angular_velocity).dot(head.global_basis.z.normalized())
		var open_w: float = JAW_SIDE[i] * rel_w
		var want := clampf(5.0 * error - 0.4 * open_w, -JAW_RATE_RADS, JAW_RATE_RADS)
		# Damp that swing: both jaws stalled on a load press at full torque,
		# which leaves the pair free to rock together, undamped, a heavy
		# load chattering between them. The jaw being carried along with the
		# swing eases off by its share of it, so the other pushes it back.
		# Only while they hold something: jaws moving free are left alone.
		if clamping:
			var swing: float = float(rates[i]) - gap_w * 0.5
			want = clampf(want - SWING_DAMP * swing, -2.0 * JAW_RATE_RADS, 2.0 * JAW_RATE_RADS)
		var joint := _jaw_joints[i]
		joint.set_param(HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY, MOTOR_SIGN * JAW_SIDE[i] * want)
		joint.set_param(HingeJoint3D.PARAM_MOTOR_MAX_IMPULSE, JAW_TORQUE_NM / ticks)
		jaw_rate = maxf(jaw_rate, absf(open_w))
		# Pressing: asked to close past where it has stopped - the gap not
		# closing (or opening), whichever way the pair is rocking.
		var pressing := clampf((now - jaw_target[i] - 0.03) / 0.12, 0.0, 1.0) \
			* (1.0 - clampf(absf(gap_w) * 0.5 / 0.2, 0.0, 1.0))
		squeeze = maxf(squeeze, pressing)
		_pressing[i] = pressing
		var touching := not _others(jaws[i]).is_empty()
		if touching and not _was_touching[i] and (close > 0.1 or error < -0.05):
			bit = true
		_was_touching[i] = touching
	_lever_held = held
	# Rotator: turned while the buttons are held, braked where it is let go.
	var yaw := rotation_rad()
	var hold_w: float
	if absf(turn) > 0.01:
		hold_w = clampf(turn, -1.0, 1.0) * ROTATE_RADS
		_rotating = true
	else:
		if _rotating:
			_rotate_hold = yaw
			_rotating = false
		hold_w = clampf(3.0 * wrapf(_rotate_hold - yaw, -PI, PI), -ROTATE_RADS, ROTATE_RADS)
	_rot_joint.set_param(HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY, MOTOR_SIGN * hold_w)
	_rot_joint.set_param(HingeJoint3D.PARAM_MOTOR_MAX_IMPULSE, ROTATE_TORQUE_NM / ticks)
	var hanger_y: Vector3 = (digger.bucket.global_basis * _frame.basis).y.normalized()
	rotate_rate = absf((head.angular_velocity - digger.bucket.angular_velocity).dot(hanger_y))
	_pose_cylinders()

# The bucket joint angle that points the grab straight down from where the
# stick is now, as far as the joint's band goes.
func plumb_angle() -> float:
	var stick: Basis = digger.stick.global_basis.orthonormalized()
	var w: Vector3 = stick.inverse() * Vector3.UP
	var want := wrapf(atan2(w.z, w.y) - atan2(_up_local.z, _up_local.y), -PI, PI)
	var band: Vector2 = digger.joint_limits("bucket")
	return clampf(want, band.x, band.y)

func _others(body: RigidBody3D) -> Array:
	var out: Array = []
	for other in body.get_colliding_bodies():
		if other == head or (other is RigidBody3D and jaws.has(other)):
			continue
		out.append(other)
	return out

# Every body a jaw is touching.
func touching() -> Array:
	var out: Array = []
	for jaw in jaws:
		for other in _others(jaw):
			if not out.has(other):
				out.append(other)
	return out

# Bodies held between the jaws: touched by both.
func gripped() -> Array:
	if jaws.size() < 2:
		return []
	var a := _others(jaws[0])
	var out: Array = []
	for other in _others(jaws[1]):
		if a.has(other):
			out.append(other)
	return out

func _pose_cylinders() -> void:
	for c in _cylinders:
		var i: int = c["jaw"]
		var pivot: Vector3 = _pivots[i]
		var base: Vector3 = c["base"]
		var lug_local: Vector3 = c["lug"]
		var rest_lug: Vector3 = pivot + lug_local
		var lug: Vector3 = pivot + Basis(Vector3.BACK, JAW_SIDE[i] * opening(i)) * lug_local
		var d0 := (rest_lug - base).normalized()
		var d1 := (lug - base).normalized()
		var turn := atan2(d0.cross(d1).z, d0.dot(d1))
		var spin := Basis(Vector3.BACK, turn)
		(c["barrel"] as Node3D).transform = Transform3D(spin * (c["basis"] as Basis), base)
		(c["rod"] as Node3D).transform = Transform3D(spin * (c["rod_basis"] as Basis), lug)
