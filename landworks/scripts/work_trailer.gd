# Single-axle farm tipping trailer, remapped onto the rigged model. The body
# origin sits on the ground under the axle centre, as the model's root does.
# Geometry below is measured from the model: 1.33 m wheel track on 730 mm
# tyres, ring hitch 2.00 m ahead of the axle at 500 mm, and a tray hinged on
# a rear pin 840 mm behind the axle at 725 mm. The tyre model stays a simple
# force proxy; the tipping tray is a genuine hinged body with a torque limit.
extends RigidBody3D

const M = preload("res://landworks/scripts/mesh_factory.gd")

# Measured from farm_tipping_trailer.glb.
const WHEEL_RADIUS := 0.365
const HALF_TRACK := 0.665
const HITCH_POINT := Vector3(0.0, 0.50, -2.00)
const TRAY_PIN := Vector3(0.0, 0.725, 0.84)
const TRAY_SIZE := Vector3(1.358, 0.44, 2.186)
const CHASSIS_SIZE := Vector3(1.32, 0.30, 2.05)
# Jockey foot under the drawbar, measured from the model.
const JOCKEY_FOOT := Vector3(-0.30, 0.0, -1.86)
const TIP_LIMIT_RAD := 0.785
const TIP_TORQUE_LIMIT_NM := 26000.0
# The tailgate: hung along the BOTTOM of the rear sill, standing up to retain
# the load and dropping out and down to let it leave, which is what a farm
# tipper carrying anything bulky has.
#
# It was hung from the TOP of the sill, and that cannot work here. A top hinge
# sweeps the panel back and up THROUGH the opening as it opens, and the blocks
# are 0.80 m tall in a tray with 0.34 m sideboards - half a metre of load
# standing proud of the sill. Measured: with the bin at its stop and the gate
# driven to 100 degrees, a block slid down the tray and stopped against the
# gate, pinned by its own upper corner. No opening angle clears it.
const TAILGATE_MASS_KG := 46.0
const TAILGATE_SWING_RAD := 1.75
# Which way round the pin is "outward and down". Settled by measurement.
const TAILGATE_OPEN_SIGN := -1.0
# Past this much tip, the latch arms have the gate and it is swung clear.
const TAILGATE_RELEASE_RAD := 0.26
# How hard the arms work. Enough to swing 46 kg of steel out of the way
# briskly; not enough to lift a block resting on the gate, so a load leaning
# against it still holds it and still shoves it wider.
const TAILGATE_ARM_NM := 900.0

# What is in the tray right now, in cubic metres and kilogrammes, and what it
# is. Set by the sandbox from the soil model's own ledger plus anything resting
# in the tray, so the readout and the physics cannot disagree.
var load_m3 := 0.0
var load_kg := 0.0
var load_kind := ""
var load_blocks := 0

# A line for the HUD: what this trailer is carrying, not what it could carry.
# It used to read "400 kg trailer" whatever was in it, which is the rated
# payload - a number that never changes and so says nothing.
func load_text(capacity_m3: float) -> String:
	var parts: Array[String] = []
	if load_m3 > 0.005:
		parts.append("%.2f m3 %s (%.0f kg)" % [load_m3,
			load_kind if load_kind != "" else "spoil", load_kg])
	if load_blocks > 0:
		parts.append("%d block%s" % [load_blocks, "" if load_blocks == 1 else "s"])
	if parts.is_empty():
		return "Trailer empty  •  %.0f kg rated" % payload_capacity_kg
	var full: float = clampf(load_m3 / maxf(capacity_m3, 0.01), 0.0, 9.0)
	return "Carrying %s  •  %d%% full" % [", ".join(parts), int(round(full * 100.0))]

@export var payload_kg := 400.0
@export var payload_capacity_kg := 400.0
@export var empty_mass_kg := 380.0
@export var tyre_mu := 0.80
@export var wheel_radius := WHEEL_RADIUS
@export var wheel_travel := 0.23

var wheel_visuals: Array[Node3D] = []
# Where each wheel hangs when the suspension is at full droop. The tyre is
# drawn AT THE GROUND, not at this point.
#
# It used to be drawn rigidly at the axle height off the model, and the body
# rides however high the spring holds it: 62 kN/m under about half a tonne a
# side is 80 mm of compression out of 230 mm of travel, so the body sat 150 mm
# higher than the drawn tyre could reach and the trailer floated along behind
# the tractor with daylight under its wheels. The tractor has always hung its
# wheel visuals at the measured contact for exactly this reason; the trailer
# never did.
var wheel_mounts: Array[Vector3] = []
# The geometry the running gear works from. The defaults are this trailer's
# own; the rollover tipper (rollover_trailer.gd) sets its own.
var half_track := HALF_TRACK
var axle_z := 0.0
var hitch_point := HITCH_POINT
var tip_limit_rad := TIP_LIMIT_RAD
var tip_rate := 0.32
var spring_n_per_m := 62000.0
var damper_ns_per_m := 7400.0
var last_contact_count := 0
var tray: RigidBody3D
var tray_joint: HingeJoint3D
var tip_target := 0.0
var tailgate: RigidBody3D
var tailgate_joint: HingeJoint3D
# Set by the sandbox each tick. An uncoupled single-axle trailer rests on its
# jockey stand; without it the drawbar simply noses into the ground.
var hitched := true
var jockey_contact := false
var jockey_shape: CollisionShape3D

func _ready() -> void:
	name = "SingleAxleTippingTrailer"
	# Until a tray is built the body carries the payload itself, so a trailer
	# used without one (the tow field trials) still loads its axle.
	mass = empty_mass_kg + payload_kg
	can_sleep = false
	continuous_cd = true
	linear_damp = 0.05
	angular_damp = 0.12
	var chassis_shape := BoxShape3D.new()
	chassis_shape.size = CHASSIS_SIZE
	var c := CollisionShape3D.new()
	c.shape = chassis_shape
	c.position = Vector3(0, 0.52, 0)
	add_child(c)
	M.block(self, CHASSIS_SIZE, c.position, Color("#2d3233"))
	# Drawbar out to the ring hitch, and the axle beam.
	M.block(self, Vector3(0.14, 0.14, 1.60), Vector3(0, 0.50, -1.25), Color("#2d3233"))
	M.block(self, Vector3(1.42, 0.16, 0.22), Vector3(0, 0.365, 0), Color("#2d3233"))
	# Jockey stand: a foot under the drawbar, deployed whenever unhitched.
	var jockey_box := BoxShape3D.new()
	jockey_box.size = Vector3(0.18, 0.10, 0.18)
	jockey_shape = CollisionShape3D.new()
	jockey_shape.name = "JockeyStandFoot"
	jockey_shape.shape = jockey_box
	jockey_shape.position = JOCKEY_FOOT + Vector3(0, 0.05, 0)
	jockey_shape.disabled = true
	add_child(jockey_shape)
	M.block(self, Vector3(0.10, 0.52, 0.10),
		JOCKEY_FOOT + Vector3(0, 0.30, 0), Color("#2d3233"))
	for side in [-HALF_TRACK, HALF_TRACK]:
		var wheel_root := Node3D.new()
		wheel_root.position = Vector3(side, WHEEL_RADIUS, 0)
		wheel_mounts.append(wheel_root.position)
		wheel_root.name = "TrailerWheelVisual"
		add_child(wheel_root)
		M.tyre(wheel_root, wheel_radius, 0.22, Vector3.ZERO, true)
		wheel_visuals.append(wheel_root)

# Called by the sandbox once the trailer is in the tree, so the tray can be a
# sibling body rather than a rigid body nested inside another one.
func build_tray(container: Node) -> void:
	# The payload moves into the tray, which is the body that actually tips.
	mass = empty_mass_kg
	tray = RigidBody3D.new()
	tray.name = "TippingTray"
	tray.mass = 240.0 + payload_kg
	tray.can_sleep = false
	tray.continuous_cd = true
	tray.linear_damp = 0.05
	tray.angular_damp = 0.20
	container.add_child(tray)
	tray.global_transform = Transform3D(global_transform.basis, to_global(TRAY_PIN))
	# An open-topped body, not a solid block: a solid tray cannot be loaded,
	# which is why blocks would not go in and spoil had nowhere to sit. Floor,
	# two sides and the headboard; the fourth wall is the TAILGATE and is a
	# body of its own, built below.
	var mid := -TRAY_SIZE.z * 0.5
	var wall := 0.05
	var side_h := 0.34
	for part in [
			{"size": Vector3(TRAY_SIZE.x, 0.06, TRAY_SIZE.z), "at": Vector3(0, 0.03, mid)},
			{"size": Vector3(wall, side_h, TRAY_SIZE.z),
				"at": Vector3(TRAY_SIZE.x * 0.5 - wall * 0.5, 0.20, mid)},
			{"size": Vector3(wall, side_h, TRAY_SIZE.z),
				"at": Vector3(-TRAY_SIZE.x * 0.5 + wall * 0.5, 0.20, mid)},
			{"size": Vector3(TRAY_SIZE.x, side_h, wall),
				"at": Vector3(0, 0.20, mid - TRAY_SIZE.z * 0.5 + wall * 0.5)}]:
		var panel := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(part["size"])
		panel.shape = box
		panel.position = Vector3(part["at"])
		tray.add_child(panel)
		M.block(tray, box.size, panel.position, Color("#1f7f82"))
	# Painted steel, not the default.
	#
	# With no material on it the tray took the engine's default friction of
	# 1.0, which against the blocks' concrete 0.74 combines to about 0.86 -
	# an angle of repose of 41 degrees against a bin that tips to 45. So a
	# block sat in a fully raised tray with the tailgate swung right out of
	# the way and did not move, measured. A steel trailer floor is nothing
	# like that grippy.
	var steel := PhysicsMaterial.new()
	steel.friction = 0.30
	steel.bounce = 0.0
	tray.physics_material_override = steel
	_build_tailgate(container, mid, wall, side_h)
	if is_instance_valid(tailgate):
		tailgate.physics_material_override = steel
	tray_joint = HingeJoint3D.new()
	tray_joint.name = "TrayTipPin"
	container.add_child(tray_joint)
	tray_joint.global_transform = Transform3D(
		Basis(Quaternion(Vector3.BACK, global_transform.basis.x.normalized())),
		to_global(TRAY_PIN))
	tray_joint.node_a = tray_joint.get_path_to(self)
	tray_joint.node_b = tray_joint.get_path_to(tray)
	tray_joint.exclude_nodes_from_collision = true
	tray_joint.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
	# The hinge's own positive direction drops the front, so the travel that
	# raises it is the negative side of the pin.
	tray_joint.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, -TIP_LIMIT_RAD)
	tray_joint.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, 0.0)
	tray_joint.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR, true)
	tray_joint.set_param(HingeJoint3D.PARAM_MOTOR_MAX_IMPULSE,
		TIP_TORQUE_LIMIT_NM / float(Engine.physics_ticks_per_second))

# The tailgate, hinged along the top of the rear sill.
#
# The discharge code has always described spoil leaving "over the tailgate".
# There was no tailgate: the rear of the tray was a fixed wall like the other
# three, so tipping the bin pressed the load against a wall and the only thing
# that moved it was the discharge routine lifting it out by hand.
func _build_tailgate(container: Node, mid: float, wall: float,
		side_h: float) -> void:
	# The sill the load leaves over is the end nearest the tip pin: the tray
	# swings about that pin, so that end stays put while the front rises.
	var sill_z: float = mid + TRAY_SIZE.z * 0.5 - wall * 0.5
	# The pin is at the floor, not at the top of the boards.
	# Low enough that the standing panel OVERLAPS the floor slab rather than
	# meeting it edge to edge. Pinned level with the floor top it left a seam
	# at the sill, and loose spoil found it: the tray caught 43 per cent of
	# what was tipped in where it used to catch all of it.
	var hinge_y: float = 0.02
	tailgate = RigidBody3D.new()
	tailgate.name = "TrayTailgate"
	tailgate.mass = TAILGATE_MASS_KG
	tailgate.can_sleep = false
	tailgate.continuous_cd = true
	tailgate.linear_damp = 0.05
	tailgate.angular_damp = 0.55
	tailgate.collision_layer = 1
	tailgate.collision_mask = 3
	container.add_child(tailgate)
	# Standing up from the pin, so the panel is ABOVE the hinge.
	tailgate.global_transform = Transform3D(tray.global_transform.basis,
		tray.to_global(Vector3(0.0, hinge_y + side_h * 0.5, sill_z)))
	var panel := CollisionShape3D.new()
	var box := BoxShape3D.new()
	# Narrower than the tray by both side walls, so it swings in the opening
	# instead of binding on them. The joint excludes the tray it hangs from,
	# but the sides are part of that same body and a full-width gate still
	# has nowhere to go.
	box.size = Vector3(TRAY_SIZE.x - wall * 2.0 - 0.02, side_h, wall)
	panel.shape = box
	tailgate.add_child(panel)
	# Trailer steel, not the teal the tray panels are built in.
	#
	# Those panels are primitives that the modelled trailer covers, so their
	# colour is never seen; the tailgate has no modelled part to hide behind
	# and is the one thing on the trailer drawn from its own primitive. In a
	# render it came out as a bright turquoise slab hanging off the back of an
	# otherwise weathered trailer, which is exactly where the eye goes.
	M.block(tailgate, box.size, Vector3.ZERO, Color("#46514f"))

	tailgate_joint = HingeJoint3D.new()
	tailgate_joint.name = "TailgatePin"
	container.add_child(tailgate_joint)
	# A HingeJoint3D turns about its own local Z, so the pin is laid along the
	# tray's x the same way the tip pin is.
	tailgate_joint.global_transform = Transform3D(
		Basis(Quaternion(Vector3.BACK, tray.global_transform.basis.x.normalized())),
		tray.to_global(Vector3(0.0, hinge_y, sill_z)))
	tailgate_joint.node_a = tailgate_joint.get_path_to(tray)
	tailgate_joint.node_b = tailgate_joint.get_path_to(tailgate)
	tailgate_joint.exclude_nodes_from_collision = true
	tailgate_joint.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
	# Shut is zero. It may swing OUT, away from the load, and not inward -
	# otherwise the load would push it into the tray and ride over it.
	# Which sign swings it outward is settled by the gate rather than by
	# reasoning about the pin, because getting it backwards gives a tailgate
	# that opens into the load and looks almost right.
	tailgate_joint.set_param(HingeJoint3D.PARAM_LIMIT_LOWER,
		minf(0.0, TAILGATE_SWING_RAD * TAILGATE_OPEN_SIGN))
	tailgate_joint.set_param(HingeJoint3D.PARAM_LIMIT_UPPER,
		maxf(0.0, TAILGATE_SWING_RAD * TAILGATE_OPEN_SIGN))
	# Latch arms. Without them the gate is a flap on a pin and gravity is the
	# only thing opening it, so it hangs vertical - about forty degrees off a
	# tray tipped to its stop. Soil pours through that; a block slides down
	# and stops against it.
	tailgate_joint.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR, true)
	tailgate_joint.set_param(HingeJoint3D.PARAM_MOTOR_MAX_IMPULSE,
		TAILGATE_ARM_NM / float(Engine.physics_ticks_per_second))

# How far the tailgate has swung off shut, in radians. Zero is closed.
func tailgate_open_rad() -> float:
	if not is_instance_valid(tailgate) or not is_instance_valid(tray):
		return 0.0
	var hung: Vector3 = -tailgate.global_transform.basis.y
	var shut: Vector3 = -tray.global_transform.basis.y
	var axis: Vector3 = tray.global_transform.basis.x.normalized()
	return absf(atan2(shut.cross(hung).dot(axis), shut.dot(hung)))

func tip_angle_rad() -> float:
	if not is_instance_valid(tray):
		return 0.0
	# Positive is FRONT UP, the way a tipper actually works. The operand order
	# matters: reversed, this reads positive while the front dips, which is
	# exactly the fault that shipped.
	var reference: Vector3 = -tray.global_transform.basis.z
	var current: Vector3 = -global_transform.basis.z
	var axis: Vector3 = global_transform.basis.x.normalized()
	return atan2(current.cross(reference).dot(axis), current.dot(reference))

func command_tip(direction: float, delta: float) -> void:
	tip_target = clampf(tip_target + direction * delta * tip_rate, 0.0, tip_limit_rad)

# Where and how fast the load leaves when tipped. Spoil leaves over the
# tailgate, at the rear sill, once the bin is a third of the way up.
func discharge_point() -> Vector3:
	return tray.to_global(Vector3(0, 0.12, 0.12))

func discharge_direction() -> Vector3:
	return (tray.global_basis.z - Vector3.UP * 0.35).normalized()

func discharge_rate() -> float:
	var tip := tip_angle_rad()
	if tip < 0.30:
		return 0.0
	return 0.16 * clampf((tip - 0.30) / 0.45, 0.0, 1.0)

func _physics_process(delta: float) -> void:
	if is_instance_valid(tray_joint):
		# Negated to match the pin's own direction: a positive tip_target has
		# to drive the hinge negative to lift the front.
		tray_joint.set_param(HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY,
			-clampf(1.8 * (tip_target - tip_angle_rad()), -0.4, 0.4))
	if is_instance_valid(tailgate_joint):
		# Shut while the bin is near level, swung clear once it is up. The
		# target is a velocity, so a load leaning on the gate can still hold
		# it part way and shove it wider - arms on a gate, not a lock.
		var wanted: float = TAILGATE_SWING_RAD 			if tip_angle_rad() > TAILGATE_RELEASE_RAD else 0.0
		tailgate_joint.set_param(HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY,
			clampf(2.6 * (wanted - tailgate_open_rad()), -2.2, 2.2)
				* TAILGATE_OPEN_SIGN)
	_support_on_jockey()
	last_contact_count = 0
	var forward := -global_transform.basis.z
	var sideways := global_transform.basis.x
	for i in range(2):
		var side := -half_track if i == 0 else half_track
		var local_contact := Vector3(side, wheel_radius, axle_z)
		var world_origin := to_global(local_contact)
		var query := PhysicsRayQueryParameters3D.create(world_origin,
			world_origin + Vector3.DOWN * (wheel_radius + wheel_travel + 0.15))
		query.exclude = [get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			# Off the ground: the wheel hangs down on its spring.
			if i < wheel_mounts.size():
				wheel_visuals[i].position = wheel_mounts[i] \
					- Vector3(0.0, wheel_travel, 0.0)
			continue
		last_contact_count += 1
		var compression := clampf(wheel_travel - (world_origin.distance_to(hit["position"]) - wheel_radius),
			0.0, wheel_travel)
		var point_offset: Vector3 = hit["position"] - global_position
		var point_velocity := linear_velocity + angular_velocity.cross(point_offset)
		var vertical_speed := point_velocity.dot(Vector3.UP)
		# Carrying the tray and its load on the same axle needs more spring.
		var spring_force := maxf(0.0, spring_n_per_m * compression - damper_ns_per_m * vertical_speed)
		var friction_cap := spring_force * tyre_mu
		var sideways_speed := point_velocity.dot(sideways)
		var longitudinal_speed := point_velocity.dot(forward)
		var lateral_force := clampf(-sideways_speed * mass * 2.0, -friction_cap, friction_cap)
		# Unpowered free-rolling wheels: resistance, not an invented drive motor.
		var longitudinal_drag := clampf(-longitudinal_speed * 68.0,
			-friction_cap, friction_cap)
		var wheel_force: Vector3 = Vector3.UP * spring_force \
			+ sideways * lateral_force + forward * longitudinal_drag
		apply_force(wheel_force, point_offset)
		# Newton's third law: a ray-cast wheel resting on another body must
		# push that body back, or it makes force out of nothing. On static
		# ground this changes nothing; parked on a machine it stops the
		# trailer levitating off it.
		var support = hit["collider"]
		if support is RigidBody3D:
			support.apply_force(-wheel_force, hit["position"] - support.global_position)
		wheel_visuals[i].rotate_x(longitudinal_speed * delta / wheel_radius)
		# Hang the tyre where the ground actually is. The body rides on the
		# spring; the wheel does not.
		if i < wheel_mounts.size():
			wheel_visuals[i].position = wheel_mounts[i] \
				- Vector3(0.0, wheel_travel - compression, 0.0)

func _support_on_jockey() -> void:
	# Parked on its stand, the trailer rests on the jockey foot at the
	# drawbar. This is a contact force against whatever is under the foot,
	# not a frozen transform: shunting the trailer still moves it.
	jockey_contact = false
	if jockey_shape == null:
		return
	# The stand is a real collision shape, enabled only when the drawbar is
	# not on a ball. Letting the solver handle the contact avoids inventing a
	# spring, and shunting the parked trailer still moves it.
	#
	# Retracting it is handled BEFORE any early exit on `hitched`. An earlier
	# version returned straight away while hitched and so never wound the
	# stand back up: a trailer that had been dropped once then towed with its
	# foot on the ground, and because the foot sits 300 mm to the left of the
	# drawbar it dragged the outfit off line. Six seconds of full throttle
	# covered 9.67 m instead of 13.89 m and ended 5.7 degrees off course with
	# the wheel dead ahead. `coupling_smoke` now tows after a drop and holds
	# both of those numbers.
	jockey_shape.disabled = hitched
	jockey_contact = not hitched
