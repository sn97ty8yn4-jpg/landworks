# The excavator's quick hitch: a hydraulic pin-grabber coupler that stays on
# the dipper whatever tool is fitted.
#
# Built here from extruded steel profiles, on the bucket body, so it turns
# with the bucket joint the way a hitch turns with its linkage:
#  - two shaped cheeks, black, pinned at the top to the dipper and to the
#    knuckle link the bucket ram's rod ends at;
#  - a deep housing between them;
#  - underneath, a hitch's depth further out, the tool's own two pins sit in
#    an open front hook and a sliding latch wedge at the back, which runs
#    back to let a tool go and out again to lock the next one on.
#
# The tool's pins are the bucket model's ear bosses, so the bucket body - the
# tool with the hitch on it - is built a hitch's depth out from the arm and
# hinged at hinge_local() (sandbox_excavator). The hitch itself is art only,
# no collision and no mass of its own. A tool that hides the bucket's meshes leaves these
# alone (each carries the "quick_hitch" meta).
#
# mount_frame() is where a tool's pin datum goes: midway between the lower
# pins, its +Y up the hitch toward the dipper, its +Z along the pins.
extends Node3D

const BODY := Color(0.07, 0.07, 0.075)
const LATCH := Color(0.32, 0.62, 0.16)
const PIN := Color(0.72, 0.73, 0.74)
# The tool's two pins, in the bucket body's frame: the KX080 bucket model's
# ear bosses. They sit in the hitch's hooks.
const EAR_DIPPER := Vector3(0.0, -0.13, 0.03)
const EAR_LINK := Vector3(0.0, 0.13, -0.03)
# Out toward the teeth, for which way the hitch hangs.
const TOOL_WARD := Vector3(0.0, -0.5, -0.8)
# Cheeks just outside the bucket's ears (0.27 m each side of centre).
const CHEEK_X := 0.29
const CHEEK_T := 0.035
const BOSS_R := 0.07
const PIN_R := 0.036
# How far the tool's pins hang out from the hitch's top pins.
const DROP := 0.22
# The hooks sit inside the tool's ears.
const HOOK_X := 0.10
const HOOK_T := 0.045

var dipper_pin := Vector3.ZERO
var link_pin := Vector3.ZERO
var along := Vector3.BACK          # dipper pin toward link pin
var down := Vector3.DOWN           # off the pin line, toward the tool
var latch: Node3D
var _mid := Vector3.ZERO
var _latch_home := Vector3.ZERO
var _latch_tween: Tween

# Off the tool's pin line, toward the tool, in the bucket body's frame.
static func hang() -> Vector3:
	var a := (EAR_LINK - EAR_DIPPER).normalized()
	var d := Vector3.RIGHT.cross(a).normalized()
	return -d if d.dot(TOOL_WARD) < 0.0 else d

# The hitch's top pins in the bucket body's frame: the dipper pin (the bucket
# joint) and the knuckle link pin.
static func hinge_local() -> Vector3:
	return EAR_DIPPER - hang() * DROP

static func link_local() -> Vector3:
	return EAR_LINK - hang() * DROP

# Fits it to an excavator's bucket body.
func fit(digger: Node) -> void:
	build(digger.bucket, hinge_local(), link_local(), TOOL_WARD)

# Runs the latch back and out again, as when a tool is changed.
func cycle_latch() -> void:
	if latch == null:
		return
	if _latch_tween != null and _latch_tween.is_valid():
		_latch_tween.kill()
	_latch_tween = create_tween()
	_latch_tween.tween_property(latch, "position", _latch_home - along * 0.07, 0.35)
	_latch_tween.tween_interval(0.25)
	_latch_tween.tween_property(latch, "position", _latch_home, 0.45)

# bucket: the arm's bucket body. pin, link: the two top pins in its frame.
# toward_tool: any direction that points from the pins out toward where the
# tool works (the bucket's teeth).
func build(bucket: Node3D, pin: Vector3, link: Vector3, toward_tool: Vector3) -> void:
	name = "QuickHitch"
	bucket.add_child(self)
	transform = Transform3D.IDENTITY
	dipper_pin = Vector3(0, pin.y, pin.z)
	link_pin = Vector3(0, link.y, link.z)
	along = (link_pin - dipper_pin).normalized()
	down = Vector3.RIGHT.cross(along).normalized()
	if down.dot(Vector3(0, toward_tool.y, toward_tool.z)) < 0.0:
		down = -down
	_mid = (dipper_pin + link_pin) * 0.5
	var s := dipper_pin.distance_to(link_pin) * 0.5      # half the top span
	var l := s                                           # the tool's pins
	var body := _material(BODY, 0.25, 0.45)
	var latch_paint := _material(LATCH, 0.1, 0.5)
	var bright := _material(PIN, 0.6, 0.35)
	# The cheek: round over both top bosses, a straight back, sloping down to
	# a nose over the front hook. In (a along the pins, b down) from the
	# middle of the top pins; the dipper pin is at a = -s.
	var cheek: PackedVector2Array = []
	for i in 9:          # over the dipper boss, from the back to the top
		var t := PI - PI * 0.5 * float(i) / 8.0
		cheek.append(Vector2(-s + cos(t) * BOSS_R * 1.25, -sin(t) * BOSS_R * 1.25))
	for i in 9:          # over the link boss, top to front
		var t := PI * 0.5 - PI * 0.5 * float(i) / 8.0
		cheek.append(Vector2(s + cos(t) * BOSS_R * 1.25, -sin(t) * BOSS_R * 1.25))
	cheek.append(Vector2(s + BOSS_R * 1.25, 0.05))
	cheek.append(Vector2(l + 0.11, DROP - 0.10))
	cheek.append(Vector2(l + 0.07, DROP - 0.055))
	cheek.append(Vector2(-l - 0.05, DROP - 0.055))
	cheek.append(Vector2(-l - 0.10, DROP - 0.11))
	cheek.append(Vector2(-s - BOSS_R * 1.25, 0.06))
	for side in [-1.0, 1.0]:
		_extrude(cheek, side * CHEEK_X, CHEEK_T, body)
	# The housing between the cheeks, under the pins.
	var housing: PackedVector2Array = [Vector2(-s - 0.02, 0.075), Vector2(s + 0.03, 0.075),
		Vector2(l + 0.09, DROP - 0.095), Vector2(l + 0.05, DROP - 0.06),
		Vector2(-l - 0.04, DROP - 0.06), Vector2(-l - 0.08, DROP - 0.10)]
	_extrude(housing, 0.0, CHEEK_X * 2.0 - CHEEK_T, body)
	# Bosses, pin ends and pins at the top.
	for at in [dipper_pin, link_pin]:
		for side in [-1.0, 1.0]:
			_cylinder(BOSS_R, 0.03, Vector3(side * (CHEEK_X + CHEEK_T * 0.5 + 0.015), at.y, at.z), body)
			_cylinder(PIN_R * 1.35, 0.016, Vector3(side * (CHEEK_X + CHEEK_T * 0.5 + 0.038), at.y, at.z), bright)
		_cylinder(PIN_R, CHEEK_X * 2.0 + 0.1, Vector3(0, at.y, at.z), bright)
	# The front hook: a plate each side, notched round the tool's front pin
	# from below, its back lip longer so the pin goes in from the front.
	var hook: PackedVector2Array = [Vector2(l - 0.075, DROP - 0.07), Vector2(l + 0.085, DROP - 0.07),
		Vector2(l + 0.085, DROP - 0.005)]
	for i in 13:
		var t := float(i) / 12.0 * PI
		hook.append(Vector2(l + cos(t) * (PIN_R + 0.006), DROP - sin(t) * (PIN_R + 0.006)))
	hook.append(Vector2(l - 0.075, DROP + 0.035))
	for side in [-1.0, 1.0]:
		_extrude(hook, side * HOOK_X, HOOK_T, body)
	# The tool's own pins, between its ears.
	for b in [-l, l]:
		var at := _point(b, DROP, 0.0)
		_cylinder(PIN_R, 0.52, at, bright)
	# The latch wedge at the back: painted, notched round the rear pin from
	# the front, on its slide block. Its own node, so it can slide.
	latch = Node3D.new()
	latch.name = "Latch"
	add_child(latch)
	var wedge: PackedVector2Array = [Vector2(-l + 0.075, DROP - 0.075), Vector2(-l - 0.085, DROP - 0.075),
		Vector2(-l - 0.085, DROP + 0.02)]
	for i in 13:
		var t := PI - float(i) / 12.0 * PI
		wedge.append(Vector2(-l + cos(t) * (PIN_R + 0.006), DROP - sin(t) * (PIN_R + 0.006)))
	wedge.append(Vector2(-l + 0.06, DROP - 0.01))
	_extrude(wedge, 0.0, HOOK_X * 2.0 + HOOK_T, latch_paint, latch)

# The tool's pin datum, in the bucket's frame.
func mount_frame() -> Transform3D:
	var up := -down
	var z := Vector3.RIGHT
	var x := up.cross(z).normalized()
	return Transform3D(Basis(x, up, z), _mid + down * DROP)

func _point(a: float, b: float, x: float) -> Vector3:
	return _mid + along * a + down * b + Vector3.RIGHT * x

# A flat profile (a, b) extruded across the pins, centred at x.
func _extrude(profile: PackedVector2Array, x: float, thickness: float, mat: Material,
		parent: Node3D = null) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var tris := Geometry2D.triangulate_polygon(profile)
	if tris.is_empty():
		push_error("quick hitch: a profile did not triangulate")
	var x0 := x - thickness * 0.5
	var x1 := x + thickness * 0.5
	for k in range(0, tris.size(), 3):
		for face_x in [x0, x1]:
			for j in 3:
				var p: Vector2 = profile[tris[k + j]]
				st.add_vertex(_point(p.x, p.y, face_x))
	var n := profile.size()
	for i in n:
		var p0: Vector2 = profile[i]
		var p1: Vector2 = profile[(i + 1) % n]
		var q := [_point(p0.x, p0.y, x0), _point(p1.x, p1.y, x0), _point(p1.x, p1.y, x1), _point(p0.x, p0.y, x1)]
		for j in [0, 1, 2, 0, 2, 3]:
			st.add_vertex(q[j])
	st.generate_normals()
	var mesh := MeshInstance3D.new()
	mesh.mesh = st.commit()
	mesh.material_override = mat
	_tag(mesh, parent)

func _material(c: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metallic
	m.roughness = roughness
	# The profiles are not wound consistently; draw both faces.
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

func _tag(mesh: MeshInstance3D, parent: Node3D = null) -> void:
	mesh.set_meta("quick_hitch", true)
	(parent if parent != null else self).add_child(mesh)

# A cylinder along X (the pin axis).
func _cylinder(radius: float, length: float, at: Vector3, mat: Material) -> void:
	var mesh := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = length
	c.radial_segments = 20
	c.material = mat
	mesh.mesh = c
	mesh.transform = Transform3D(Basis(Vector3.BACK, PI * 0.5), at)
	_tag(mesh)
