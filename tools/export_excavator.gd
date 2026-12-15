# Exports the KX080-3 excavator exactly as the game builds it, for another
# tool or model to modify accurately.
#
#   runtime/Godot_v4.6.3-stable_win64.exe --headless --path . \
#       --script res://tools/export_excavator.gd -- <out_dir>
#
# The sandbox world is built as in play and left to settle for two seconds,
# then this writes, into <out_dir>:
#   parameters.json     every rigid body (mass, centre of mass, inertia,
#                       damping, material, layers, rest transform, collision
#                       shapes), every joint (frame, bodies, limits, motor,
#                       flags), the controller's hinge table and targets,
#                       every constant and script variable of the excavator's
#                       script chain, and the rig: the visual model's node
#                       tree, which physics body each part rides, and its
#                       transform on that body
#   kx080_as_built.glb  the assembled machine at its settled rest pose, as
#                       one glTF (visual meshes on their bodies)
# Nothing in the game is changed by running it.
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")
const CHAIN := ["res://landworks/scripts/physical_excavator_lab.gd",
	"res://landworks/scripts/excavator_work_lab.gd",
	"res://landworks/scripts/sandbox_excavator.gd",
	"res://landworks/scripts/rigged_machine_art.gd",
	"res://landworks/scripts/auger_tool.gd",
	"res://landworks/scripts/hydraulic_model.gd",
	"res://landworks/scripts/machine_input.gd"]

var out_dir := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out_dir = args[0] if args.size() > 0 else ProjectSettings.globalize_path("res://exports/kx080_excavator")
	call_deferred("_run")

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	var world = WORLD.instantiate()
	root.add_child(world)
	for _n in 240:
		await physics_frame
	var digger: Node3D = world.digger
	var data := {
		"about": "KX080-3 excavator as built by Landworks (Godot 4.6.3, Jolt, 120 Hz). Units: metres, kilograms, seconds, radians, newtons. Godot axes: +Y up, the machine faces -Z, +X is its right.",
		"physics_ticks_per_second": Engine.physics_ticks_per_second,
		"gravity": ProjectSettings.get_setting("physics/3d/default_gravity"),
		"machine_root_transform": _v(digger.global_transform),
		"bodies": _bodies(digger),
		"joints": _joints(digger),
		"controller": _controller(digger),
		"scripts": _scripts([digger, world.rig_visuals, world.auger]),
		"rig": _rig(world, digger),
		"source_glb_nodes": _glb_tree("res://landworks/assets/engineered/kx080_3_machine.glb"),
	}
	var f := FileAccess.open(out_dir.path_join("parameters.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "  ", false))
	f.close()
	print("EXPORT parameters bodies=%d joints=%d" % [data["bodies"].size(), data["joints"].size()])
	_glb(digger)
	MEMORY.forget()
	quit(0)

# --- values -----------------------------------------------------------------

func _v(value) -> Variant:
	match typeof(value):
		TYPE_VECTOR2, TYPE_VECTOR2I:
			return [value.x, value.y]
		TYPE_VECTOR3, TYPE_VECTOR3I:
			return [value.x, value.y, value.z]
		TYPE_QUATERNION:
			return [value.x, value.y, value.z, value.w]
		TYPE_COLOR:
			return "#" + value.to_html(true)
		TYPE_BASIS:
			return {"x": _v(value.x), "y": _v(value.y), "z": _v(value.z),
				"euler_deg": _v(value.get_euler() * (180.0 / PI)), "scale": _v(value.get_scale())}
		TYPE_TRANSFORM3D:
			return {"origin": _v(value.origin), "basis": _v(value.basis)}
		TYPE_AABB:
			return {"position": _v(value.position), "size": _v(value.size)}
		TYPE_DICTIONARY:
			var d := {}
			for k in value:
				d[str(k)] = _v(value[k])
			return d
		TYPE_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_STRING_ARRAY:
			if value.size() > 64:
				return "<%d items>" % value.size()
			var a := []
			for item in value:
				a.append(_v(item))
			return a
		TYPE_PACKED_VECTOR3_ARRAY:
			var pts := []
			for p in value:
				pts.append(_v(p))
			return pts
		TYPE_OBJECT:
			if value == null:
				return null
			if value is Node:
				return "<node %s>" % (value as Node).name
			if value is Resource and (value as Resource).resource_path != "":
				return "<%s %s>" % [value.get_class(), (value as Resource).resource_path]
			return "<%s>" % value.get_class()
		TYPE_NIL:
			return null
		_:
			return value

# --- bodies -----------------------------------------------------------------

func _bodies(digger: Node3D) -> Array:
	var out := []
	for node in digger.find_children("*", "RigidBody3D", true, false):
		var b := node as RigidBody3D
		var state := PhysicsServer3D.body_get_direct_state(b.get_rid())
		var entry := {
			"name": str(b.name), "path": str(digger.get_path_to(b)),
			"machine_part": b != digger.test_mass,
			"note": "Not part of the machine: the free 1500 kg crate prop the lab script builds beside it (sandbox_world parks it at (7, 0.63, -8))." if b == digger.test_mass else "",
			"mass_kg": b.mass,
			"centre_of_mass_local": _v(state.center_of_mass_local if state else b.center_of_mass),
			"centre_of_mass_mode": ["auto", "custom"][b.center_of_mass_mode],
			"inertia_diag": _v(b.inertia), "inverse_inertia_diag": _v(state.inverse_inertia if state else Vector3.ZERO),
			"linear_damp": b.linear_damp, "angular_damp": b.angular_damp,
			"gravity_scale": b.gravity_scale, "continuous_cd": b.continuous_cd, "can_sleep": b.can_sleep,
			"collision_layer": b.collision_layer, "collision_mask": b.collision_mask,
			"material": null if b.physics_material_override == null else {
				"friction": b.physics_material_override.friction, "rough": b.physics_material_override.rough,
				"bounce": b.physics_material_override.bounce, "absorbent": b.physics_material_override.absorbent},
			"rest_transform_world": _v(b.global_transform),
			"rest_transform_in_machine": _v(digger.global_transform.affine_inverse() * b.global_transform),
			"collision_exceptions": b.get_collision_exceptions().map(func(o): return str(o.name)),
			"shapes": _shapes(b),
		}
		out.append(entry)
	return out

func _shapes(body: CollisionObject3D) -> Array:
	var out := []
	for child in body.get_children():
		if not (child is CollisionShape3D):
			continue
		var c := child as CollisionShape3D
		var s := c.shape
		var e := {"name": str(c.name), "disabled": c.disabled, "local_transform": _v(c.transform),
			"type": s.get_class() if s else "none"}
		if s is BoxShape3D:
			e["size"] = _v(s.size)
		elif s is SphereShape3D:
			e["radius"] = s.radius
		elif s is CapsuleShape3D or s is CylinderShape3D:
			e["radius"] = s.radius
			e["height"] = s.height
		elif s is ConvexPolygonShape3D:
			e["points"] = _v(s.points)
		elif s is ConcavePolygonShape3D:
			e["faces"] = "<%d triangles>" % (s.get_faces().size() / 3)
		elif s is HeightMapShape3D:
			e["map"] = "<%dx%d>" % [s.map_width, s.map_depth]
		out.append(e)
	return out

# --- joints -----------------------------------------------------------------

func _joints(digger: Node3D) -> Array:
	var out := []
	var hinge_params := {"bias": HingeJoint3D.PARAM_BIAS, "limit_upper": HingeJoint3D.PARAM_LIMIT_UPPER,
		"limit_lower": HingeJoint3D.PARAM_LIMIT_LOWER, "limit_bias": HingeJoint3D.PARAM_LIMIT_BIAS,
		"limit_softness": HingeJoint3D.PARAM_LIMIT_SOFTNESS, "limit_relaxation": HingeJoint3D.PARAM_LIMIT_RELAXATION,
		"motor_target_velocity": HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY,
		"motor_max_impulse": HingeJoint3D.PARAM_MOTOR_MAX_IMPULSE}
	var hinge_flags := {"use_limit": HingeJoint3D.FLAG_USE_LIMIT, "enable_motor": HingeJoint3D.FLAG_ENABLE_MOTOR}
	var search: Array = digger.find_children("*", "Joint3D", true, false)
	# Joints made by the controller may sit beside the machine, not in it.
	for node in digger.get_parent().get_children():
		if node is Joint3D and not search.has(node):
			var j := node as Joint3D
			var a := j.get_node_or_null(j.node_a)
			var b := j.get_node_or_null(j.node_b)
			if (a != null and digger.is_ancestor_of(a)) or (b != null and digger.is_ancestor_of(b)):
				search.append(j)
	for node in search:
		var j := node as Joint3D
		var e := {"name": str(j.name), "type": j.get_class(),
			"node_a": str(j.node_a).get_file(), "node_b": str(j.node_b).get_file(),
			"frame_world": _v(j.global_transform),
			"frame_in_machine": _v(digger.global_transform.affine_inverse() * j.global_transform),
			"axis_world (hinge turns about frame +Z)": _v(j.global_transform.basis.z),
			"exclude_nodes_from_collision": j.exclude_nodes_from_collision,
			"solver_priority": j.solver_priority}
		if j is HingeJoint3D:
			var params := {}
			for key in hinge_params:
				params[key] = j.get_param(hinge_params[key])
			params["motor_max_torque_Nm (= impulse x ticks)"] = j.get_param(HingeJoint3D.PARAM_MOTOR_MAX_IMPULSE) * Engine.physics_ticks_per_second
			var flags := {}
			for key in hinge_flags:
				flags[key] = j.get_flag(hinge_flags[key])
			e["params"] = params
			e["flags"] = flags
		elif j is Generic6DOFJoint3D:
			var g := j as Generic6DOFJoint3D
			var axes := {}
			for axis_name in ["x", "y", "z"]:
				var getter_lin := "linear_limit_%s/" % axis_name
				var getter_ang := "angular_limit_%s/" % axis_name
				axes[axis_name] = {
					"linear_enabled": g.get(getter_lin + "enabled"), "linear_lower": g.get(getter_lin + "lower_distance"), "linear_upper": g.get(getter_lin + "upper_distance"),
					"angular_enabled": g.get(getter_ang + "enabled"), "angular_lower": g.get(getter_ang + "lower_angle"), "angular_upper": g.get(getter_ang + "upper_angle")}
			e["axes"] = axes
		elif j is PinJoint3D:
			e["pin"] = true
		out.append(e)
	return out

# --- controller -------------------------------------------------------------

func _controller(digger: Node3D) -> Dictionary:
	var hinges := {}
	for key in digger.hinges:
		var h: Dictionary = digger.hinges[key]
		var row := {}
		for field in h:
			row[str(field)] = _v(h[field])
		row["measured_angle_rad"] = digger._joint_angle(key)
		hinges[str(key)] = row
	return {"hinges": hinges, "target_angles": _v(digger.target_angles),
		"motor_caps_note": "slew, offset and blade motors keep the fixed caps of their *_TORQUE_LIMIT_NM. Boom, stick and bucket caps are rewritten every tick by excavator_work_lab._drive_hydraulics from hydraulic_model.allocate (pressure x CYLINDER_MOMENT_M3, flow-shared from MAIN_PUMP_FLOW_LPM) times a stall relief fraction, so the joint values in joints[] are one tick's snapshot, not constants.",
		"note": "Levers move target_angles (sandbox_excavator._physics_process: boom 1.20, stick 1.40, bucket 1.00, blade 0.30, offset 0.35 rad/s at full lever); the hydraulic allocator (excavator_work_lab._drive_hydraulics) turns target error into motor velocity under pump flow and torque caps. Tracks: _drive_tracks(left_mps, right_mps), commands clamped to TRAM_MAX_MPS."}

# --- scripts ----------------------------------------------------------------

func _scripts(holders: Array) -> Dictionary:
	var out := {}
	for path in CHAIN:
		var script: Script = load(path)
		var consts := {}
		var map := script.get_script_constant_map()
		for k in map:
			var value = map[k]
			if value is Script or value is PackedScene or value is Shader:
				continue
			consts[str(k)] = _v(value)
		var vars := {}
		var holder: Object = null
		for candidate in holders:
			if candidate != null and candidate.get_script() != null and _in_chain(candidate.get_script(), script):
				holder = candidate
		for prop in script.get_script_property_list():
			if not (int(prop["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE):
				continue
			var name := str(prop["name"])
			vars[name] = _v(holder.get(name)) if holder != null else "<type %s>" % type_string(int(prop["type"]))
		out[path.get_file()] = {"extends": str(script.get_base_script().resource_path) if script.get_base_script() else script.get_instance_base_type(),
			"constants": consts, "variables_at_rest": vars}
	return out

func _in_chain(have: Script, want: Script) -> bool:
	var s := have
	while s != null:
		if s == want:
			return true
		s = s.get_base_script()
	return false

# --- rig --------------------------------------------------------------------

# Every visual node the rigged model put on the machine: which body it rides
# and where, so a new model can be dropped onto the same bodies.
func _rig(world: Node, digger: Node3D) -> Dictionary:
	var parts := []
	for body in digger.find_children("*", "RigidBody3D", true, false):
		for node in (body as Node).get_children():
			if node is Node3D and not (node is CollisionShape3D) and not (node is RigidBody3D):
				_rig_walk(node, body as RigidBody3D, parts, 0)
	return {"source_model": "landworks/assets/engineered/kx080_3_machine.glb",
		"bucket_model": "landworks/assets/engineered/buckets_alloyzy.glb",
		"binding_script": "landworks/scripts/rigged_machine_art.gd (attach_excavator)",
		"model_yaw_rad (applied to every bound part)": world.rig_visuals.MODEL_YAW,
		"bound_parts": world.rig_visuals.bound_parts,
		"missing_parts": _v(world.rig_visuals.missing_parts),
		"cylinders (hydraulic rams aimed pin to pin each frame)": _cyl(world.rig_visuals.cylinders),
		"parts_on_bodies": parts}

func _cyl(rows: Array) -> Array:
	var out := []
	for row in rows:
		var e := {}
		for k in row:
			var value = row[k]
			if value is Node3D:
				var n := value as Node3D
				e[str(k)] = {"node": str(n.name), "on": str(n.get_parent().name), "local": _v(n.transform), "world": _v(n.global_position)}
			else:
				e[str(k)] = _v(value)
		out.append(e)
	return out

func _rig_walk(node: Node3D, body: RigidBody3D, out: Array, depth: int) -> void:
	if depth > 3:
		return
	var e := {"node": str(node.name), "class": node.get_class(), "body": str(body.name),
		"transform_on_body": _v(body.global_transform.affine_inverse() * node.global_transform)}
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		e["mesh_aabb"] = _v((node as MeshInstance3D).mesh.get_aabb())
	out.append(e)
	for child in node.get_children():
		if child is Node3D:
			_rig_walk(child, body, out, depth + 1)

# Node tree of the source model as authored (before binding): name, parent,
# local transform and mesh bounds, so pins and parts can be found by name.
func _glb_tree(path: String) -> Array:
	var out := []
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(ProjectSettings.globalize_path(path), state) != OK:
		return out
	var scene := doc.generate_scene(state)
	for node in scene.find_children("*", "Node3D", true, false):
		var n := node as Node3D
		var e := {"node": str(n.name), "parent": str(n.get_parent().name), "class": n.get_class(),
			"local": _v(n.transform), "model_space": _v(scene.global_transform.affine_inverse() * n.global_transform) if n.is_inside_tree() else _v(_model_space(scene, n))}
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			e["mesh_aabb"] = _v((n as MeshInstance3D).mesh.get_aabb())
		out.append(e)
	scene.free()
	return out

func _model_space(scene: Node3D, n: Node3D) -> Transform3D:
	var t := n.transform
	var p := n.get_parent()
	while p != null and p != scene:
		if p is Node3D:
			t = (p as Node3D).transform * t
		p = p.get_parent()
	return t

# --- glTF ---------------------------------------------------------------------

func _glb(digger: Node3D) -> void:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_scene(digger, state)
	if err != OK:
		print("EXPORT glb append failed ", err)
		return
	err = doc.write_to_filesystem(state, out_dir.path_join("kx080_as_built.glb"))
	print("EXPORT glb ", "ok" if err == OK else "failed %d" % err)
