# Forgiving automatic coupling, used by the tow hitch and the lifting strap.
#
# Capture is deliberately generous about WHERE the two points are and strict
# about WHAT the machine is doing: the points must fall inside the capture
# radius and be nearly at rest relative to each other. That lets you reverse
# a tractor onto a drawbar without lining it up to the millimetre, while still
# refusing to snatch something you are driving past.
#
# A released pair is disarmed until it has moved clear of the radius again, so
# a machine can always drive away from what it just dropped. The coupling is a
# real Jolt pin constraint: a heavy load may still refuse to lift or follow.
extends Node3D

signal coupled(partner: RigidBody3D)
signal released(partner: RigidBody3D)

var capture_radius := 0.55
var capture_speed := 1.8
# Where the pin lands between the two points: 0 puts it on the machine's own
# anchor (a strap hangs the load from the hook), 0.5 splits the difference so
# neither body is yanked the whole way (a drawbar meeting a ball).
var engage_mix := 0.0
# A pair must separate past radius * this before it can capture again.
var clear_factor := 1.7
var draw_strap := false
var strap_colour := Color("#2b2f33")

var joint: PinJoint3D
var partner: RigidBody3D
var carrier: RigidBody3D
var armed := true
# Damping applied to a load for as long as it is hooked on, and what it had
# before, so it can be put back exactly.
#
# A load on a chain is a pendulum, and a block's own damping is set for a
# block that is being stacked or knocked over - near enough nothing. So every
# boom movement fed the swing and there was no way to take it out again except
# waiting. These stand in for the air, the chain's internal friction and the
# tag line a crew would have on it.
const CARRY_LINEAR_DAMP := 1.35
const CARRY_ANGULAR_DAMP := 2.60
var carried_damping := Vector2.ZERO
var carried_damping_set := false
# A coupling that starts armed takes hold of whatever is already inside its
# radius on the very first tick. That is right for the tow hitch, whose
# trailer spawns parked on the ball. It is wrong for the lifting strap: it
# pinned the bucket to a block merely standing beside it before the player
# touched a control, and because the block was resting on the ground the pin
# held the boom so hard it could not move at all under full command.
var start_disarmed := false
var attach_count := 0
var release_count := 0
var last_gap := INF
var strap: MeshInstance3D
var anchor_point := Vector3.ZERO
var partner_point := Vector3.ZERO
# How long the chain is, and how far past that it has ever been pulled.
#
# A chain of nine 1 kg links carrying a 973 kg block is a mass ratio of about
# 970 to 1, which is the case a solver of pin joints is worst at: the links
# are far too light to resist the load and the chain pays out like elastic.
# Nothing about the link count fixes that. So the links stay as the thing you
# SEE, and the length is held by a distance constraint solved directly
# between the machine and the load - mass-weighted, so the ratio stops
# mattering.
var chain_length := 0.0
var peak_stretch_m := 0.0
var chain_links: Array[RigidBody3D] = []
var chain_joints: Array[PinJoint3D] = []
const CHAIN_LINKS := 9
const CHAIN_MIN_LENGTH_M := 0.54
const CHAIN_SLACK_M := 0.10
const CHAIN_LINK_MASS_KG := 1.0

func _ready() -> void:
	if start_disarmed:
		armed = false

func is_coupled() -> bool:
	return is_instance_valid(joint) and is_instance_valid(partner)

# `targets` is an array of {"body": RigidBody3D, "point": Vector3 (world)}.
# Call every physics tick with the carrier's own anchor point in world space.
func update_capture(anchor: Vector3, machine: RigidBody3D, targets: Array) -> void:
	anchor_point = anchor
	carrier = machine
	if is_coupled():
		_hold_length(machine)
	if is_coupled():
		partner_point = partner.to_global(partner.get_meta("coupler_point", Vector3.ZERO))
		_update_strap()
		return
	var best: Dictionary = {}
	var best_gap := INF
	for candidate in targets:
		var body: RigidBody3D = candidate["body"]
		if not is_instance_valid(body) or body == machine:
			continue
		var gap: float = anchor.distance_to(Vector3(candidate["point"]))
		if gap < best_gap:
			best_gap = gap
			best = candidate
	last_gap = best_gap
	_update_strap()
	if best.is_empty():
		armed = true
		return
	if not armed:
		# Stay disarmed until this pair has genuinely moved apart.
		if best_gap > capture_radius * clear_factor:
			armed = true
		return
	if best_gap > capture_radius:
		return
	var body: RigidBody3D = best["body"]
	var relative: float = (machine.linear_velocity - body.linear_velocity).length()
	if relative > capture_speed:
		return
	_engage(machine, body, Vector3(best["point"]), Vector3(best.get("local", Vector3.ZERO)))

# A rope cannot stretch and cannot push.
#
# Solved as a velocity constraint between the two bodies that actually
# matter, with a positional bias to close whatever overshoot has already
# happened. Because the impulse is divided by the sum of the INVERSE masses,
# the heavy load takes almost none of the correction and the light machine
# end takes almost all of it - which is the behaviour the pin chain could not
# produce at a 970:1 ratio.
#
# One-sided on purpose: it is applied only while the pair is further apart
# than the chain is long, and only ever pulls them together.
func _hold_length(machine: RigidBody3D) -> void:
	if not is_instance_valid(machine) or not is_instance_valid(partner):
		return
	if chain_length <= 0.0:
		return
	var load_point: Vector3 = partner.to_global(
		partner.get_meta("coupler_point", Vector3.ZERO))
	var span: Vector3 = load_point - anchor_point
	var distance := span.length()
	var overshoot := distance - chain_length
	peak_stretch_m = maxf(peak_stretch_m, overshoot)
	if overshoot <= 0.0 or distance < 0.0001:
		return
	var direction := span / distance
	var inverse_total := 1.0 / machine.mass + 1.0 / partner.mass
	if inverse_total <= 0.0:
		return
	var step := 1.0 / float(Engine.physics_ticks_per_second)
	var separating: float = (partner.linear_velocity
		- machine.linear_velocity).dot(direction)
	# Close the overshoot over a few ticks rather than in one, so a load
	# caught at speed is arrested firmly but not snapped.
	var bias := 0.55 * overshoot / step
	var size := -(separating + bias) / inverse_total
	if size >= 0.0:
		return
	var impulse := direction * size
	machine.apply_impulse(-impulse, anchor_point - machine.global_position)
	partner.apply_impulse(impulse, load_point - partner.global_position)

# Slow a load down while it is being carried, and remember what it had.
func _damp_carried(body: RigidBody3D) -> void:
	if body == null or carried_damping_set:
		return
	carried_damping = Vector2(body.linear_damp, body.angular_damp)
	carried_damping_set = true
	body.linear_damp = maxf(body.linear_damp, CARRY_LINEAR_DAMP)
	body.angular_damp = maxf(body.angular_damp, CARRY_ANGULAR_DAMP)

# And give it back, so a block that has been carried behaves on the ground
# exactly like one that never was. Leaving the carrying damping on it was the
# first version of this, and a dropped block then settled like it was in
# treacle and would not topple a wall it was pushed into.
func _undamp_carried() -> void:
	if not carried_damping_set:
		return
	if is_instance_valid(partner):
		partner.linear_damp = carried_damping.x
		partner.angular_damp = carried_damping.y
	carried_damping_set = false

func _engage(machine: RigidBody3D, body: RigidBody3D, at: Vector3, local: Vector3) -> void:
	var machine_anchor: Vector3 = anchor_point.lerp(at, engage_mix)
	partner = body
	partner.set_meta("coupler_point", local)
	partner_point = at
	if draw_strap:
		_build_flexible_chain(machine, body, machine_anchor, at)
	else:
		joint = PinJoint3D.new()
		joint.name = name + "_pin"
		add_child(joint)
		joint.global_position = machine_anchor
		joint.node_a = joint.get_path_to(machine)
		joint.node_b = joint.get_path_to(body)
		joint.exclude_nodes_from_collision = true
	_damp_carried(body)
	attach_count += 1
	armed = false
	coupled.emit(body)

# The lift chain is a short articulated chain of rigid links. Pin joints join
# each link at its end, so it bends and hangs under gravity but cannot push or
# stretch like a spring. Neighbouring links are collision-exempt to prevent
# self-jamming; each link still collides with the ground and loose loads.
func _build_flexible_chain(machine: RigidBody3D, body: RigidBody3D,
		start: Vector3, finish: Vector3) -> void:
	var span := finish - start
	var distance := span.length()
	var total_length := maxf(CHAIN_MIN_LENGTH_M, distance + CHAIN_SLACK_M)
	chain_length = total_length
	peak_stretch_m = 0.0
	var segment_length := total_length / float(CHAIN_LINKS)
	var axis := span.normalized() if distance > 0.001 else Vector3.DOWN
	var sag_direction := Vector3.DOWN - axis * Vector3.DOWN.dot(axis)
	if sag_direction.length_squared() < 0.001:
		sag_direction = Vector3.FORWARD - axis * Vector3.FORWARD.dot(axis)
	sag_direction = sag_direction.normalized()
	var sag := minf(CHAIN_SLACK_M * 0.48, 0.10)
	var points: Array[Vector3] = []
	for i in range(CHAIN_LINKS + 1):
		var t := float(i) / float(CHAIN_LINKS)
		points.append(start.lerp(finish, t) + sag_direction * (4.0 * sag * t * (1.0 - t)))

	var metal := StandardMaterial3D.new()
	metal.resource_name = "Lifting_Chain_Steel"
	metal.albedo_color = strap_colour.lightened(0.22)
	metal.metallic = 0.72
	metal.roughness = 0.42
	for i in range(CHAIN_LINKS):
		var a: Vector3 = points[i]
		var b: Vector3 = points[i + 1]
		var direction := b - a
		var segment := RigidBody3D.new()
		segment.name = "ChainLink_%02d" % i
		segment.mass = CHAIN_LINK_MASS_KG
		segment.can_sleep = false
		segment.continuous_cd = true
		segment.collision_layer = 1
		segment.collision_mask = 1
		segment.linear_damp = 0.12
		segment.angular_damp = 0.35
		var shape := CapsuleShape3D.new()
		shape.radius = 0.016
		shape.height = maxf(0.055, direction.length())
		var collision := CollisionShape3D.new()
		collision.shape = shape
		segment.add_child(collision)
		var ring := TorusMesh.new()
		ring.inner_radius = 0.014
		ring.outer_radius = 0.028
		ring.rings = 10
		ring.ring_segments = 8
		var visual := MeshInstance3D.new()
		visual.name = "Forged_Link"
		visual.mesh = ring
		visual.material_override = metal
		visual.rotation.x = PI * 0.5 if i % 2 == 1 else 0.0
		segment.add_child(visual)
		add_child(segment)
		segment.global_transform = Transform3D(_chain_basis(direction), (a + b) * 0.5)
		segment.add_collision_exception_with(machine)
		segment.add_collision_exception_with(body)
		for other in chain_links:
			segment.add_collision_exception_with(other)
			other.add_collision_exception_with(segment)
		chain_links.append(segment)

	for i in range(CHAIN_LINKS + 1):
		var pin := PinJoint3D.new()
		pin.name = name + "_chain_pin_%02d" % i
		add_child(pin)
		pin.global_position = points[i]
		var a_body: PhysicsBody3D = machine if i == 0 else chain_links[i - 1]
		var b_body: PhysicsBody3D = body if i == CHAIN_LINKS else chain_links[i]
		pin.node_a = pin.get_path_to(a_body)
		pin.node_b = pin.get_path_to(b_body)
		pin.exclude_nodes_from_collision = true
		chain_joints.append(pin)
	if not chain_joints.is_empty():
		joint = chain_joints[0]

static func _chain_basis(direction: Vector3) -> Basis:
	var y := direction.normalized()
	if y.length_squared() < 0.001:
		y = Vector3.DOWN
	var reference := Vector3.UP if absf(y.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	var x := reference.cross(y).normalized()
	if x.length_squared() < 0.001:
		x = Vector3.FORWARD
	var z := x.cross(y).normalized()
	return Basis(x, y, z)

# Releases on command. Returns the partner's name, or "" if nothing was held.
func release() -> String:
	if not is_coupled():
		return ""
	var was := partner
	var had_chain := not chain_joints.is_empty()
	for pin in chain_joints:
		if is_instance_valid(pin):
			pin.queue_free()
	for link in chain_links:
		if is_instance_valid(link):
			link.queue_free()
	chain_joints.clear()
	chain_links.clear()
	chain_length = 0.0
	if not had_chain and is_instance_valid(joint):
		joint.queue_free()
	joint = null
	_undamp_carried()
	partner = null
	release_count += 1
	armed = false
	_update_strap()
	released.emit(was)
	return was.name

# True when a capture would happen right now if the pair were armed: used for
# the on-screen prompt, so the hint matches the rule rather than guessing.
func in_zone() -> bool:
	# Being disarmed counts: a pair that has just been dropped, or one that has
	# never been clear, is inside the radius and still will not couple, and
	# telling the operator to hold still would be a lie.
	return armed and last_gap <= capture_radius

func _update_strap() -> void:
	# The lift now uses articulated chain bodies rather than the old rigid
	# visual ribbon. Keep that ribbon only as a compatibility fallback.
	if not draw_strap or not chain_links.is_empty():
		if strap != null:
			strap.visible = false
		return
	if strap == null:
		strap = MeshInstance3D.new()
		strap.name = "LiftingStrap"
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.07, 1.0, 0.025)
		strap.mesh = mesh
		var material := StandardMaterial3D.new()
		material.albedo_color = strap_colour
		material.roughness = 0.95
		strap.material_override = material
		add_child(strap)
	strap.visible = is_coupled()
	if not strap.visible:
		return
	var span := partner_point - anchor_point
	var length := span.length()
	if length < 0.02:
		strap.visible = false
		return
	var up := span / length
	var side := up.cross(Vector3.FORWARD)
	if side.length_squared() < 0.001:
		side = up.cross(Vector3.RIGHT)
	side = side.normalized()
	strap.global_transform = Transform3D(
		Basis(side, up, side.cross(up).normalized()).scaled(Vector3(1.0, length, 1.0)),
		anchor_point + span * 0.5)
