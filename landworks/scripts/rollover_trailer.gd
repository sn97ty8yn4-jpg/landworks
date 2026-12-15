# The rollover tipper (the Working Props pack's WRF11X11-style trailer), as
# a second working trailer beside the farm tipper.
#
# A galvanised wedge-shaped bin on a single-axle open chassis. The bin hangs
# in two side bearings on a transverse axis 1.18 m up, over the axle, and
# rolls rearward through 90 degrees about it: the open top turns to face
# backwards and the load falls out over the angled discharge face. There is
# no tailgate - the bin's own roll is what empties it.
#
# Everything about running on the ground - the two spring-and-tyre wheels,
# the ring hitch, the jockey stand, the hinge motor and its torque cap - is
# the farm trailer's (work_trailer.gd); only the geometry and the bin are
# this trailer's own. The body origin is on the ground under the bin axis,
# as the pack's root is; the axle is 100 mm behind it.
extends "res://landworks/scripts/work_trailer.gd"

const MODELS = preload("res://landworks/scripts/model_library.gd")
const DIR := "res://landworks/assets/working/"
const BIN_AXIS := Vector3(0.0, 1.18, 0.0)
# The bin in its own frame (origin on the axis): floor 0.47 m below it,
# headboard at the front, rim 0.42 m above, and a floor that turns up at
# 0.25 m behind the axis into the 45-degree discharge face ending at the lip.
const FLOOR_Y := -0.47
const RIM_Y := 0.42
const FRONT_Z := -0.61
const KNEE_Z := 0.25
const LIP := Vector3(0.0, 0.40, 1.10)
const INSIDE_HALF_X := 0.55
const CAPACITY_M3 := 1.1

var _fill: MeshInstance3D
var _fill_shown := -1.0

static func available() -> bool:
	for part in ["tipper_chassis", "tipper_bin", "tipper_wheel"]:
		if not FileAccess.file_exists(DIR + part + ".glb"):
			return false
	return true

func _init() -> void:
	half_track = 0.775
	axle_z = 0.10
	hitch_point = Vector3(0.0, 0.42, -1.46)
	tip_limit_rad = PI * 0.5
	tip_rate = 0.36
	wheel_radius = 0.305
	wheel_travel = 0.15
	# A tonne and a half of spoil on a short-travel axle wants a stiffer
	# spring than the farm trailer's.
	spring_n_per_m = 110000.0
	damper_ns_per_m = 11000.0
	empty_mass_kg = 320.0
	payload_kg = 0.0
	payload_capacity_kg = 1700.0

func _ready() -> void:
	name = "RolloverTipperTrailer"
	mass = empty_mass_kg
	can_sleep = false
	continuous_cd = true
	linear_damp = 0.05
	angular_damp = 0.12
	# The frame and the drawbar, kept below the bin's floor (0.71 m) so a
	# load in the bin never rests on the chassis.
	for part in [[Vector3(1.20, 0.25, 1.60), Vector3(0, 0.50, 0.0)],
			[Vector3(0.14, 0.12, 0.90), Vector3(0, 0.45, -1.05)]]:
		var box := BoxShape3D.new()
		box.size = part[0]
		var c := CollisionShape3D.new()
		c.shape = box
		c.position = part[1]
		add_child(c)
	var chassis := MODELS.instance(DIR + "tipper_chassis.glb")
	if chassis != null:
		add_child(chassis)
	var jockey_box := BoxShape3D.new()
	jockey_box.size = Vector3(0.16, 0.10, 0.16)
	jockey_shape = CollisionShape3D.new()
	jockey_shape.name = "JockeyStandFoot"
	jockey_shape.shape = jockey_box
	jockey_shape.position = Vector3(-0.22, 0.05, -1.25)
	jockey_shape.disabled = true
	add_child(jockey_shape)
	M.block(self, Vector3(0.08, 0.40, 0.08), Vector3(-0.22, 0.25, -1.25), Color("#8d918c"))
	for side in [-half_track, half_track]:
		var wheel_root := Node3D.new()
		wheel_root.name = "TipperWheel"
		wheel_root.position = Vector3(side, wheel_radius, axle_z)
		wheel_mounts.append(wheel_root.position)
		add_child(wheel_root)
		var wheel := MODELS.instance(DIR + "tipper_wheel.glb")
		if wheel != null:
			# The pack's wheel faces +X; the left one is turned to face out.
			if side < 0.0:
				wheel.rotation.y = PI
			wheel_root.add_child(wheel)
		wheel_visuals.append(wheel_root)

func build_tray(container: Node) -> void:
	tray = RigidBody3D.new()
	tray.name = "RolloverBin"
	tray.mass = 240.0
	tray.can_sleep = false
	tray.continuous_cd = true
	tray.linear_damp = 0.05
	tray.angular_damp = 0.30
	container.add_child(tray)
	tray.global_transform = Transform3D(global_transform.basis, to_global(BIN_AXIS))
	var wall := 0.05
	var depth := RIM_Y - FLOOR_Y
	var rise := Vector2(LIP.z - KNEE_Z, LIP.y - FLOOR_Y)
	var shapes: Array = []
	# Floor, headboard and the discharge face, full width.
	var floor_box := BoxShape3D.new()
	floor_box.size = Vector3(INSIDE_HALF_X * 2.0 + wall * 2.0, wall, KNEE_Z - FRONT_Z)
	shapes.append([floor_box, Transform3D(Basis(), Vector3(0, FLOOR_Y + wall * 0.5, (FRONT_Z + KNEE_Z) * 0.5))])
	var head := BoxShape3D.new()
	head.size = Vector3(INSIDE_HALF_X * 2.0 + wall * 2.0, depth, wall)
	shapes.append([head, Transform3D(Basis(), Vector3(0, (FLOOR_Y + RIM_Y) * 0.5, FRONT_Z + wall * 0.5))])
	var face := BoxShape3D.new()
	face.size = Vector3(INSIDE_HALF_X * 2.0 + wall * 2.0, wall, rise.length())
	shapes.append([face, Transform3D(Basis(Vector3.RIGHT, -atan2(rise.y, rise.x)),
		Vector3(0, FLOOR_Y + rise.y * 0.5 + wall * 0.5, KNEE_Z + rise.x * 0.5))])
	# The two sides: the bin's own wedge outline, as thin prisms.
	for side in [-1.0, 1.0]:
		var points := PackedVector3Array()
		for x in [INSIDE_HALF_X, INSIDE_HALF_X + wall]:
			for p in [Vector2(FRONT_Z, FLOOR_Y), Vector2(KNEE_Z, FLOOR_Y), Vector2(LIP.z, RIM_Y), Vector2(FRONT_Z, RIM_Y)]:
				points.append(Vector3(x * side, p.y, p.x))
		var prism := ConvexPolygonShape3D.new()
		prism.points = points
		shapes.append([prism, Transform3D()])
	for entry in shapes:
		var c := CollisionShape3D.new()
		c.shape = entry[0]
		c.transform = entry[1]
		tray.add_child(c)
	var bin := MODELS.instance(DIR + "tipper_bin.glb")
	if bin != null:
		tray.add_child(bin)
	var steel := PhysicsMaterial.new()
	steel.friction = 0.30
	steel.bounce = 0.0
	tray.physics_material_override = steel
	_fill = MeshInstance3D.new()
	_fill.name = "BinLoad"
	var soil := StandardMaterial3D.new()
	soil.albedo_color = Color("#6a4c31")
	soil.roughness = 1.0
	soil.cull_mode = BaseMaterial3D.CULL_DISABLED
	_fill.material_override = soil
	_fill.visible = false
	tray.add_child(_fill)
	# The bearing pin. As on the farm trailer, positive on the hinge drops
	# the front, so rolling the bin rearward is the negative side.
	tray_joint = HingeJoint3D.new()
	tray_joint.name = "BinBearingAxis"
	container.add_child(tray_joint)
	tray_joint.global_transform = Transform3D(
		Basis(Quaternion(Vector3.BACK, global_transform.basis.x.normalized())),
		to_global(BIN_AXIS))
	tray_joint.node_a = tray_joint.get_path_to(self)
	tray_joint.node_b = tray_joint.get_path_to(tray)
	tray_joint.exclude_nodes_from_collision = true
	tray_joint.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
	tray_joint.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, -tip_limit_rad)
	tray_joint.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, 0.0)
	tray_joint.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR, true)
	tray_joint.set_param(HingeJoint3D.PARAM_MOTOR_MAX_IMPULSE,
		TIP_TORQUE_LIMIT_NM / float(Engine.physics_ticks_per_second))

# The soil catcher: the bin's square part and the face above it. Anything
# landing in here is in the bin.
func catch_size() -> Vector3:
	return Vector3(INSIDE_HALF_X * 2.0, RIM_Y - FLOOR_Y - 0.04, LIP.z - FRONT_Z - 0.12)

func catch_centre() -> Vector3:
	return Vector3(0.0, (FLOOR_Y + RIM_Y) * 0.5 - 0.01, (FRONT_Z + LIP.z) * 0.5 - 0.04)

# It empties once its open top is turned past level - well into the roll -
# and fast, as a rollover bin does, out across the face of the opening.
func discharge_point() -> Vector3:
	return tray.to_global(Vector3(0.0, RIM_Y + 0.14, KNEE_Z))

func discharge_direction() -> Vector3:
	return (tray.global_basis.y - Vector3.UP * 0.30).normalized()

func discharge_rate() -> float:
	var tip := tip_angle_rad()
	if tip < 1.0:
		return 0.0
	return 0.30 * clampf((tip - 1.0) / 0.45, 0.0, 1.0)

# The load drawn in the bin: soil level across it to the height that holds
# this volume, the face side following the 45-degree floor.
func update_fill(volume_m3: float) -> void:
	if _fill == null:
		return
	if absf(volume_m3 - _fill_shown) < 0.01:
		return
	_fill_shown = volume_m3
	if volume_m3 < 0.01:
		_fill.visible = false
		return
	var width := INSIDE_HALF_X * 2.0 - 0.02
	var slope := (LIP.z - KNEE_Z) / (LIP.y - FLOOR_Y)
	var base := KNEE_Z - FRONT_Z
	# volume = width * (base*h + slope*h^2/2), solved for h.
	var a := 0.5 * slope
	var area := volume_m3 / width
	var h := (-base + sqrt(base * base + 4.0 * a * area)) / (2.0 * a)
	h = clampf(h, 0.0, RIM_Y - FLOOR_Y - 0.02)
	var y0 := FLOOR_Y + 0.05
	var y1 := y0 + h
	var outline := [Vector2(FRONT_Z + 0.05, y0), Vector2(KNEE_Z, y0),
		Vector2(KNEE_Z + slope * h, y1), Vector2(FRONT_Z + 0.05, y1)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x := width * 0.5
	var corner := func(k: int, side: float) -> Vector3:
		var p: Vector2 = outline[k]
		return Vector3(x * side, p.y, p.x)
	# Top, the two sides, and the four edges round.
	st.add_vertex(corner.call(3, -1.0)); st.add_vertex(corner.call(2, -1.0)); st.add_vertex(corner.call(2, 1.0))
	st.add_vertex(corner.call(3, -1.0)); st.add_vertex(corner.call(2, 1.0)); st.add_vertex(corner.call(3, 1.0))
	for side in [-1.0, 1.0]:
		var order := [0, 1, 2, 0, 2, 3] if side > 0.0 else [0, 2, 1, 0, 3, 2]
		for k in order:
			st.add_vertex(corner.call(k, side))
	for k in 4:
		var n := (k + 1) % 4
		st.add_vertex(corner.call(k, -1.0)); st.add_vertex(corner.call(k, 1.0)); st.add_vertex(corner.call(n, 1.0))
		st.add_vertex(corner.call(k, -1.0)); st.add_vertex(corner.call(n, 1.0)); st.add_vertex(corner.call(n, -1.0))
	st.generate_normals()
	_fill.mesh = st.commit()
	_fill.visible = true
