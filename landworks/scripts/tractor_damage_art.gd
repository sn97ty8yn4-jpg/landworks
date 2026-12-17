# The B7100's impact damage, made visible and felt: the Kubota B7100 V2L
# Impact Damage R2 pack (assets/engineered/damage, README_B7100_Impact_R2.md
# there) - a left-front impact in three states, 1 major, 2 steering
# compromised, 3 near immobilised.
#
# The state comes from the tractor's machine_damage.gd stage (25 / 55 / 85 %).
# On each change:
#  * the body patch's meshes replace the same-named meshes of the loaded
#    V2L body (bonnet, nose, bumper, chassis and engine fronts, portals,
#    steering links), and the two portal knuckles take the patch's pose;
#  * the front wheels' meshes are swapped for the bent ones;
#  * each front wheel's carrier takes the pack's offset and basis, composed
#    between the steering and the spin (tractor.gd, "carrier");
#  * the tractor takes the pack's handling profile (tractor.gd
#    apply_damage_profile): power, speed ceiling, front grip, steering
#    response and bias, rolling drag, PTO.
# State 0 puts every original mesh, pose and figure back.
#
# PROFILES and CARRIERS are the pack's own figures (tractor_damage_profile.gd
# in the pack), copied as data; its README calls them tunable gameplay
# values, not crash-test data. None of the pack's scripts are run.
extends Node

const DIR := "res://landworks/assets/engineered/damage/"
const PROFILES := [
	{"power": 1.0, "traction": 1.0, "speed": 1.0, "steer": 1.0, "drag": 0.0, "bias": 0.0, "pto": true},
	{"power": 0.82, "traction": 0.85, "speed": 0.78, "steer": 0.85, "drag": 65, "bias": 3, "pto": true},
	{"power": 0.48, "traction": 0.6, "speed": 0.42, "steer": 0.55, "drag": 180, "bias": 9, "pto": false},
	{"power": 0.18, "traction": 0.3, "speed": 0.16, "steer": 0.25, "drag": 380, "bias": 17, "pto": false},
]
const CARRIERS := [
	{},
	{"L": {"offset_m": [-0.004413878841952545, 0.01691945171123338, 0.03658471329216606], "basis_rows": [[0.9937680178757644, 0.06949102930147368, 0.08715574274765817], [-0.0697564737441253, 0.9975640502598242, 0.0], [-0.08694343573875718, -0.006079677280626756, 0.9961946980917455]], "toe_degrees": 5, "camber_degrees": -4, "nominal_radius_scale": 0.96}, "R": {"offset_m": [0.0026331195237790928, 0.0021613214277877435, 0.00673041438111055], "basis_rows": [[0.9996097584807287, -0.01744825323716102, -0.02181488503456112], [0.01745240643728351, 0.9998476951563913, 0.0], [0.02181156252190759, -0.00038072224000577427, 0.9997620270799091]], "toe_degrees": -1.25, "camber_degrees": 1.0, "nominal_radius_scale": 0.9912}},
	{"L": {"offset_m": [-0.003270755670916614, 0.0481970851968932, 0.12371082231193609], "basis_rows": [[0.9481790482794956, 0.18430733652247605, 0.25881904510252074], [-0.1908089953765448, 0.981627183447664, 0.0], [-0.25406381026660135, -0.04938500198032862, 0.9659258262890683]], "toe_degrees": 15, "camber_degrees": -11, "nominal_radius_scale": 0.88}, "R": {"offset_m": [0.006953003261695068, 0.00605426616045196, 0.02208479810560393], "basis_rows": [[0.9967097754164893, -0.047875403665311594, -0.06540312923014306], [0.04797812852134394, 0.9988483864849507, 0.0], [0.06532781010259511, -0.0031379197399018705, 0.9978589232386035]], "toe_degrees": -3.75, "camber_degrees": 2.75, "nominal_radius_scale": 0.9736}},
	{"L": {"offset_m": [0.012644695520483307, 0.08325316978016667, 0.24040546823423353], "basis_rows": [[0.8269691796855331, 0.28474832390523197, 0.48480962024633706], [-0.3255681544571567, 0.9455185755993168, 0.0], [-0.45839650157216233, -0.15783857332667495, 0.8746197071393957]], "toe_degrees": 29, "camber_degrees": -19, "nominal_radius_scale": 0.79}, "R": {"offset_m": [0.011225000329566803, 0.01067171596146399, 0.0426119687353661], "basis_rows": [[0.9885979111578317, -0.08214615172621166, -0.12619896913582976], [0.08280820751220434, 0.9965655024977614, 0.0], [0.12576553909154767, -0.010450310424026062, 0.992004949679715]], "toe_degrees": -7.25, "camber_degrees": 4.75, "nominal_radius_scale": 0.9538}},
]

var tractor: RigidBody3D
var state := 0
var _original_meshes := {}
var _original_overrides := {}
var _original_poses := {}

# However battered, it keeps 60 % of its top speed and the power to make
# it, so it can always limp to a shed (the pack's own wreck crawls at 16 %).
const LIMP_SHARE := 0.6

static func profile(level: int) -> Dictionary:
	var p: Dictionary = PROFILES[clampi(level, 0, 3)].duplicate()
	p["speed"] = maxf(float(p["speed"]), LIMP_SHARE)
	p["power"] = maxf(float(p["power"]), LIMP_SHARE)
	return p

static func carrier_delta(level: int, side: String) -> Transform3D:
	if level <= 0 or not CARRIERS[clampi(level, 0, 3)].has(side):
		return Transform3D.IDENTITY
	var w: Dictionary = CARRIERS[clampi(level, 0, 3)][side]
	var a: Array = w["basis_rows"]
	var basis := Basis(Vector3(a[0][0], a[1][0], a[2][0]), Vector3(a[0][1], a[1][1], a[2][1]),
		Vector3(a[0][2], a[1][2], a[2][2]))
	var t: Array = w["offset_m"]
	return Transform3D(basis, Vector3(t[0], t[1], t[2]))

static func available() -> bool:
	return ResourceLoader.exists(DIR + "b7100_r2_body_patch_1.glb")

func set_state(level: int) -> void:
	level = clampi(level, 0, 3)
	if level == state or tractor == null:
		return
	_restore()
	state = level
	if level > 0 and available():
		var body := tractor.find_child("Engineered_b7100_body", true, false)
		if body != null:
			_patch(body, DIR + "b7100_r2_body_patch_%d.glb" % level, ["portal_L", "portal_R"])
		for wheel in tractor.wheel_data:
			if not bool(wheel["steering"]):
				continue
			var side := "L" if Vector3(wheel["mount"]).x < 0.0 else "R"
			var art := (wheel["visual"] as Node3D).find_child("Engineered_b7100_wheel_front_" + side.to_lower(), true, false)
			if art != null:
				_patch(art, DIR + "b7100_r2_wheel_%s_%d.glb" % [side, level], [])
	for wheel in tractor.wheel_data:
		if bool(wheel["steering"]):
			var side := "L" if Vector3(wheel["mount"]).x < 0.0 else "R"
			wheel["carrier"] = carrier_delta(level, side)
	if tractor.has_method("apply_damage_profile"):
		tractor.apply_damage_profile(profile(level))

# Same-named meshes from the patch scene onto the target; the overrides the
# engineered art put on a surface stay only where the patch keeps that
# surface's material, so the damage's own lamp and paint come through.
func _patch(target: Node, path: String, poses: Array) -> void:
	var packed := load(path) as PackedScene
	if packed == null:
		return
	var variant := packed.instantiate()
	var by_name := {}
	_collect(target, by_name)
	var source := {}
	_collect(variant, source)
	for key in source:
		var from: Node = source[key]
		if not (from is MeshInstance3D) or (from as MeshInstance3D).mesh == null or not by_name.has(key):
			continue
		var to := by_name[key] as MeshInstance3D
		if to == null:
			continue
		if not _original_meshes.has(to):
			_original_meshes[to] = to.mesh
			var kept := []
			for s in to.get_surface_override_material_count():
				kept.append(to.get_surface_override_material(s))
			_original_overrides[to] = kept
		var old_mesh: Mesh = _original_meshes[to]
		var new_mesh: Mesh = (from as MeshInstance3D).mesh
		to.mesh = new_mesh
		var kept: Array = _original_overrides[to]
		for s in new_mesh.get_surface_count():
			var same := s < old_mesh.get_surface_count() and s < kept.size() \
				and old_mesh.surface_get_material(s) != null and new_mesh.surface_get_material(s) != null \
				and old_mesh.surface_get_material(s).resource_name == new_mesh.surface_get_material(s).resource_name
			to.set_surface_override_material(s, kept[s] if same else null)
	for key in poses:
		if source.has(key) and by_name.has(key):
			var node: Node3D = by_name[key]
			if not _original_poses.has(node):
				_original_poses[node] = node.transform
			node.transform = (source[key] as Node3D).transform
	variant.free()

func _collect(node: Node, into: Dictionary) -> void:
	if node is Node3D and not into.has(String(node.name)):
		into[String(node.name)] = node
	for child in node.get_children():
		_collect(child, into)

func _restore() -> void:
	for node in _original_meshes:
		if is_instance_valid(node):
			var m := node as MeshInstance3D
			m.mesh = _original_meshes[node]
			var kept: Array = _original_overrides.get(node, [])
			for s in kept.size():
				m.set_surface_override_material(s, kept[s])
	for node in _original_poses:
		if is_instance_valid(node):
			(node as Node3D).transform = _original_poses[node]
	_original_meshes.clear()
	_original_overrides.clear()
	_original_poses.clear()
	if tractor != null:
		for wheel in tractor.wheel_data:
			wheel["carrier"] = Transform3D.IDENTITY
		if tractor.has_method("apply_damage_profile"):
			tractor.apply_damage_profile(profile(0))
	state = 0
