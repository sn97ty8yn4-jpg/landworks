# Binds the rigged KX080-3 and farm-tipping-trailer GLBs onto the live physics
# bodies. Every art node follows a genuine rigid body or a solved joint angle;
# this script never writes a body transform, creates a collision shape or
# fabricates a working angle. Cylinders are aimed at their real pin partners
# each frame, the way the source rig aims them with Damped Track.
extends Node3D

const MACHINE_GLB := "res://landworks/assets/engineered/kx080_3_machine.glb"
const TRAILER_GLB := "res://landworks/assets/engineered/farm_tipping_trailer.glb"
const BUCKET_PACK := preload("res://landworks/assets/engineered/buckets_alloyzy.glb")
const BUCKET_FIT = preload("res://landworks/scripts/fitted_bucket.gd")
const FINISH = preload("res://landworks/scripts/machine_finish.gd")
const PLUMBING = preload("res://landworks/scripts/machine_plumbing.gd")
const BODYWORK = preload("res://landworks/scripts/machine_bodywork.gd")

# Both models are authored +X forward, +Y up, machine-left -Z. The sandbox
# drives every limb along -Z, so the bound art carries a quarter turn.
const MODEL_YAW := PI * 0.5

# Undercarriage running gear, from the V15D/V17N models' authored shoe loop:
# straights at +/-1.07 m, shoe centres 0.079 m and 0.591 m up, so a 0.335 m
# centre line and a 0.256 m radius, 39 shoes a side.
const TRACK_RADIUS := 0.256
const TRACK_HALF_STRAIGHT := 1.07
const TRACK_CENTRE_HEIGHT := 0.335
const TRACK_GAUGE_HALF := 0.875
const TRACK_LOOP := 2.0 * (2.0 * TRACK_HALF_STRAIGHT) + TAU * TRACK_RADIUS
const SHOES_PER_SIDE := 39

var excavator: Node3D
var trailer: Node3D
var machine_root: Node3D
var trailer_root: Node3D
var bound_parts := 0
var missing_parts: Array[String] = []
var cylinders: Array[Dictionary] = []
# Parts that pivot on one body and must keep pointing at a point on
# another, like the bucket's guide links reaching for its knuckle.
var linkage: Array[Dictionary] = []
var linkage_members: Array[Dictionary] = []
var linkage_outer_material: StandardMaterial3D
var linkage_inner_material: StandardMaterial3D
# Parts whose origin must sit on a pin that belongs to another body.
var followers: Array[Dictionary] = []
var track_shoes: Array[Array] = []
var track_belts: Array[MultiMesh] = []
var track_phase := [0.0, 0.0]
var shoe_basis := Basis.IDENTITY
var track_updates := 0
var bucket_tip: Node3D
# The V20 model hangs its bucket from its own quick hitch, and its
# Bucket_Tip is moved out by that hitch's socket. The sandbox's own hitch
# (quick_hitch.gd) already sets the tool that far out, so the socket is
# taken back off the tip rather than applied twice.
var hitch_socket: Node3D
var tray_art: Node3D
var wheel_art: Array[Node3D] = []
var blade_art: Node3D
var king_post_art: Node3D
var cab: Node3D
var bucket_fill: MeshInstance3D
var fill_step := -1
var fill_material := ""
var pin_cap_material: StandardMaterial3D
var pin_bolt_material: StandardMaterial3D
var cab_trim_material: StandardMaterial3D
var beacon_material: StandardMaterial3D

func _instantiate(path: String) -> Node3D:
	var packed := load(path) as PackedScene
	if packed == null:
		push_error("Landworks: missing rigged model " + path)
		return null
	var root := packed.instantiate() as Node3D
	# The baked demo clip must never drive a part whose angle the solver owns.
	var player := root.find_child("AnimationPlayer", true, false)
	if player != null:
		player.get_parent().remove_child(player)
		player.queue_free()
	add_child(root)
	return root

func _find(root: Node, part: String) -> Node3D:
	if root == null:
		return null
	var node := root.find_child(part, true, false) as Node3D
	if node == null:
		missing_parts.append(part)
		push_error("Landworks: rigged model has no part named " + part)
	return node

# Reparents a model part onto a physics body. `offset` is the part's rest
# position in the body's own frame; limb pivots sit exactly on the origin.
func _bind(part: Node3D, body: Node3D, offset: Vector3 = Vector3.ZERO) -> Node3D:
	if part == null or body == null:
		return null
	var parent := part.get_parent()
	if parent != null:
		parent.remove_child(part)
	body.add_child(part)
	part.transform = Transform3D(Basis(Vector3.UP, MODEL_YAW), offset)
	bound_parts += 1
	return part

# Hides every mesh in a subtree. The one-level version below missed the
# procedural tyres, because M.tyre hangs its meshes off a support node rather
# than off the wheel root, so they kept drawing through the modelled wheels.
func _hide_all_meshes(node: Node) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).visible = false
	for child in node.get_children():
		_hide_all_meshes(child)

# Binds a part that has to keep turning, preserving the orientation it carries
# in the model. _bind replaces a part's basis outright, which is right for a
# limb pivoting on its own origin and wrong for a wheel: a wheel holds its own
# rotation in the model and would be laid flat by it.
func _bind_spinning(part: Node3D, spinner: Node3D) -> Node3D:
	if part == null or spinner == null:
		return null
	var own: Basis = part.transform.basis
	var parent := part.get_parent()
	if parent != null:
		parent.remove_child(part)
	spinner.add_child(part)
	part.transform = Transform3D(Basis(Vector3.UP, MODEL_YAW) * own, Vector3.ZERO)
	bound_parts += 1
	return part

func _hide_primitive_art(body: Node) -> void:
	# The placeholder blocks and cylinders stay in the tree so collision shapes
	# and their positions are untouched; only their meshes stop drawing.
	for child in body.get_children():
		if child is MeshInstance3D:
			(child as MeshInstance3D).visible = false

# Which way a part's barrel or rod actually runs from its own pin. Barrels are
# modelled extending +X from the pin, rods extending -X, so aiming both the
# same way leaves the rods projecting out of the back of their cylinders.
# Read it from the mesh instead of assuming: the geometry is the authority.
# Which local axis a cylinder mesh runs along: 0 for X, 2 for Z. Every ram
# in V15D ran along X; V17N's swing ram is modelled along Z (it lies across
# the boom foot), and aiming its X at the pin turned it 90 degrees off.
static func _running_axis(node: Node3D) -> int:
	if not (node is MeshInstance3D) or (node as MeshInstance3D).mesh == null:
		return 0
	var size: Vector3 = (node as MeshInstance3D).mesh.get_aabb().size
	return 2 if size.z > size.x else 0

# Parts re-shaded with hard edges, and the angle past which an edge is hard.
const CREASED_PARTS := ["Counterweight_Bumper"]
const CREASE_DEG := 30.0

# The same triangles with crease normals: each corner averages only the
# faces meeting at it within max_deg of its own face, so flat panels stay
# smooth across their triangulation and real edges shade hard.
static func _crease(source: Mesh, max_deg: float) -> ArrayMesh:
	var out := ArrayMesh.new()
	var limit := cos(deg_to_rad(max_deg))
	for surface in source.get_surface_count():
		var arrays: Array = source.surface_get_arrays(surface)
		var material: Material = source.surface_get_material(surface)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if indices.is_empty():
			indices.resize(verts.size())
			for n in verts.size():
				indices[n] = n
		var uvs = arrays[Mesh.ARRAY_TEX_UV]
		var uv2s = arrays[Mesh.ARRAY_TEX_UV2]
		var colours = arrays[Mesh.ARRAY_COLOR]
		var tri_count := indices.size() / 3
		var faces := PackedVector3Array()
		faces.resize(tri_count)
		var areas := PackedFloat32Array()
		areas.resize(tri_count)
		var at_point := {}
		for t in tri_count:
			var a: Vector3 = verts[indices[t * 3]]
			var b: Vector3 = verts[indices[t * 3 + 1]]
			var c: Vector3 = verts[indices[t * 3 + 2]]
			var cross := (b - a).cross(c - a)
			areas[t] = cross.length()
			# Godot winds front faces clockwise, so the outward normal is the
			# reverse of the right-hand cross product.
			faces[t] = -cross.normalized() if areas[t] > 1e-12 else Vector3.ZERO
			for k in 3:
				var key := Vector3i((verts[indices[t * 3 + k]] * 2000.0).round())
				if not at_point.has(key):
					at_point[key] = PackedInt32Array()
				(at_point[key] as PackedInt32Array).append(t)
		var new_verts := PackedVector3Array()
		var new_normals := PackedVector3Array()
		var new_uvs := PackedVector2Array()
		var new_uv2s := PackedVector2Array()
		var new_colours := PackedColorArray()
		for t in tri_count:
			for k in 3:
				var index: int = indices[t * 3 + k]
				var position: Vector3 = verts[index]
				var sum := Vector3.ZERO
				for other in at_point[Vector3i((position * 2000.0).round())]:
					if faces[other].dot(faces[t]) >= limit:
						sum += faces[other] * areas[other]
				new_verts.append(position)
				new_normals.append(sum.normalized() if sum.length_squared() > 1e-16 else faces[t])
				if uvs != null:
					new_uvs.append(uvs[index])
				if uv2s != null:
					new_uv2s.append(uv2s[index])
				if colours != null:
					new_colours.append(colours[index])
		var built := []
		built.resize(Mesh.ARRAY_MAX)
		built[Mesh.ARRAY_VERTEX] = new_verts
		built[Mesh.ARRAY_NORMAL] = new_normals
		if uvs != null:
			built[Mesh.ARRAY_TEX_UV] = new_uvs
		if uv2s != null:
			built[Mesh.ARRAY_TEX_UV2] = new_uv2s
		if colours != null:
			built[Mesh.ARRAY_COLOR] = new_colours
		if arrays[Mesh.ARRAY_TANGENT] != null and uvs != null:
			var tool := SurfaceTool.new()
			tool.create_from_arrays(built)
			tool.generate_tangents()
			built = tool.commit_to_arrays()
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, built)
		out.surface_set_material(surface, material)
		out.surface_set_name(surface, source.surface_get_name(surface))
	return out

# The engine cover, rebuilt to the concept sheet's form: a chamfered
# hemisphere. As modelled it is a lumpy pillow (top 1.16 to 1.32 m, sides
# 0.96 to 1.12 m) that neither creased normals nor pulling its vertices onto
# a clean form made read cleanly. So its panels are taken out of the housing
# and a clean shell is built in their place, in the housing's own frame (+Y
# up, rear toward -X):
# - in plan, a D: the tail is a superellipse (COVER_PLAN_N) the full width
#   of the machine, its flanks on the counterweight's own outline;
# - in section, upright walls up to COVER_WALL_TOP_Y, then a quarter-ellipse
#   dome (COVER_DOME_IN across, up to COVER_TOP_Y), cut off by a flat top;
# - a slatted grille recessed into each rear flank.
const COVER_TOP_Y := 1.059
const COVER_BOTTOM_Y := 0.365
const COVER_WALL_TOP_Y := 0.646
const COVER_DOME_IN := 0.40
const COVER_SIDE_Z := 1.12
const COVER_FRONT_X := -0.50
const COVER_TAIL_X := -0.55
const COVER_TAIL_DEPTH := 0.89
const COVER_PLAN_N := 2.5
const COVER_PLAN_STEPS := 96
const COVER_DOME_STEPS := 20
# The dome stops short of level, so it meets the flat top on a definite
# crease all round - the chamfer of the concept's "chamfered hemisphere".
const COVER_DOME_TURN := deg_to_rad(68.0)
# A slatted grille on the top panel, as on the concept's top view, clear of
# the exhaust (which stands on the right).
const COVER_TOP_GRILLE := Rect2(-0.98, -0.60, 0.30, 0.36)
const COVER_TOP_SLATS := 7
const COVER_GRILLE_DEG := Vector2(48.0, 76.0)
const COVER_GRILLE_Y := Vector2(0.436, 0.616)
const COVER_GRILLE_DEPTH := 0.05
const COVER_GRILLE_SLATS := 5
const COVER_DECAL_SCALE := 0.75
const COVER_DECAL_FROM_Y := 0.745
const COVER_DECAL_TO_Y := 0.505
const COVER_INSIDE := Vector3(-0.95, 0.6, 0.0)
const COVER_CLAMP_X := -0.25
# The black moulded hydraulic cover on the right runs back into the engine
# cover. Its rear is drawn down from VALVE_BLEND_X to the shell's front so
# that it meets the dome's own surface there and dives under it.
const VALVE_BLEND_X := -0.10
const VALVE_TUCK_M := 0.015
const EXHAUST_STANDS_M := 0.18

static func _cover_tri(tool: SurfaceTool, uv: Vector2, a: Vector3, b: Vector3, c: Vector3,
		outward: Vector3) -> void:
	# Godot's front faces wind clockwise: the outward normal is -(b-a)x(c-a).
	if -(b - a).cross(c - a).dot(outward) < 0.0:
		var swap := b
		b = c
		c = swap
	for corner in [a, b, c]:
		tool.set_uv(uv + Vector2((corner as Vector3).x, (corner as Vector3).y + (corner as Vector3).z) * 0.0004)
		tool.add_vertex(corner)

static func _cover_quad(tool: SurfaceTool, uv: Vector2, a: Vector3, b: Vector3, c: Vector3,
		d: Vector3, outward := Vector3.ZERO) -> void:
	if outward == Vector3.ZERO:
		outward = (a + b + c + d) * 0.25 - COVER_INSIDE
	_cover_tri(tool, uv, a, b, c, outward)
	_cover_tri(tool, uv, a, c, d, outward)

# The tail outline at angle theta (0 straight back, +-90 degrees at the
# sides), as a plan point (x, z).
static func _cover_tail(theta: float) -> Vector2:
	var power := 2.0 / COVER_PLAN_N
	var c := absf(cos(theta))
	var s := sin(theta)
	return Vector2(COVER_TAIL_X - COVER_TAIL_DEPTH * pow(c, power),
		COVER_SIDE_Z * signf(s) * pow(absf(s), power))

# The footprint as [x, z, outward x, outward z, theta] samples, from the
# front of the left side, round the tail, to the front of the right side.
static func _cover_plan() -> Array:
	var plan: Array = [[COVER_FRONT_X, -COVER_SIDE_Z, 0.0, -1.0, -PI * 0.5]]
	for i in COVER_PLAN_STEPS + 1:
		var theta := lerpf(-PI * 0.5, PI * 0.5, float(i) / float(COVER_PLAN_STEPS))
		var at := _cover_tail(theta)
		var out := Vector2(0.0, signf(theta))
		if absf(theta) < PI * 0.5 - 1e-4:
			var along := _cover_tail(theta + 1e-3) - _cover_tail(theta - 1e-3)
			out = Vector2(along.y, -along.x).normalized()
			if out.dot(at - Vector2(COVER_TAIL_X, 0.0)) < 0.0:
				out = -out
		plan.append([at.x, at.y, out.x, out.y, theta])
	plan.append([COVER_FRONT_X, COVER_SIDE_Z, 0.0, 1.0, PI * 0.5])
	return plan

static func _cover_in_grille(theta: float) -> bool:
	var degrees := absf(rad_to_deg(theta))
	return degrees >= COVER_GRILLE_DEG.x - 0.01 and degrees <= COVER_GRILLE_DEG.y + 0.01

# The old cover: every triangle of the housing wholly behind the cab
# bulkhead and above the counterweight, which the new shell replaces. The
# model's louvres go with it; they were flat panels on the old flat sides.
static func _strip_old_cover(housing: MeshInstance3D) -> void:
	var source: Mesh = housing.mesh
	var out := ArrayMesh.new()
	for surface in source.get_surface_count():
		var arrays: Array = source.surface_get_arrays(surface)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array
		if arrays[Mesh.ARRAY_INDEX] != null:
			indices = arrays[Mesh.ARRAY_INDEX]
		else:
			indices.resize(verts.size())
			for n in verts.size():
				indices[n] = n
		# What is left of the old cover, back to the cab, stood above the
		# new, lower dome; it is pressed down under the dome's own surface.
		# A triangle reaching forward from inside the shell otherwise
		# rises out through the dome where it curves down at the sides.
		for n in verts.size():
			if verts[n].x < COVER_CLAMP_X and verts[n].y > COVER_WALL_TOP_Y:
				verts[n].y = minf(verts[n].y, _cover_height_at(verts[n].x, verts[n].z) - 0.01)
		arrays[Mesh.ARRAY_VERTEX] = verts
		var kept := PackedInt32Array()
		for t in indices.size() / 3:
			var inside := true
			for k in 3:
				var p: Vector3 = verts[indices[t * 3 + k]]
				if p.x > COVER_FRONT_X + 0.02 or p.y < COVER_BOTTOM_Y - 0.01:
					inside = false
			if not inside:
				kept.append(indices[t * 3])
				kept.append(indices[t * 3 + 1])
				kept.append(indices[t * 3 + 2])
		if kept.is_empty():
			# A surface may not be empty; one degenerate triangle stands in.
			kept = PackedInt32Array([0, 0, 0])
		arrays[Mesh.ARRAY_INDEX] = kept
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(surface, source.surface_get_material(surface))
		out.surface_set_name(surface, source.surface_get_name(surface))
	housing.mesh = out

# The shell's paint: the cover's own orange, read from its texture at the
# top panel, as a plain material. The machine finish weathers plain
# materials (mottle, grime, mud spatter) but leaves textured ones as
# painted, and the concept's cover is as worn as the rest of the machine.
static func _cover_paint(paint: Material, uv: Vector2) -> Material:
	var made := StandardMaterial3D.new()
	made.resource_name = "Engine_Cover_Paint"
	made.albedo_color = Color(0.93, 0.42, 0.09)
	if paint is StandardMaterial3D:
		var source := paint as StandardMaterial3D
		made.roughness = source.roughness
		made.metallic = source.metallic
		var colour := source.albedo_color
		if source.albedo_texture != null:
			var image := source.albedo_texture.get_image()
			if image != null:
				if image.is_compressed():
					image.decompress()
				var texel := Vector2i(clampi(int(fposmod(uv.x, 1.0) * image.get_width()), 0, image.get_width() - 1),
					clampi(int(fposmod(uv.y, 1.0) * image.get_height()), 0, image.get_height() - 1))
				colour *= image.get_pixelv(texel)
		made.albedo_color = Color(colour.r, colour.g, colour.b, 1.0)
	return made

static func _build_engine_cover(housing: MeshInstance3D) -> MeshInstance3D:
	var mesh: Mesh = housing.mesh
	var paint: Material = mesh.surface_get_material(0)
	var dark: Material = null
	for surface in mesh.get_surface_count():
		if "vent" in mesh.surface_get_name(surface).to_lower():
			dark = mesh.surface_get_material(surface)
	if dark == null:
		var plain := StandardMaterial3D.new()
		plain.albedo_color = Color(0.09, 0.09, 0.09)
		plain.roughness = 0.8
		dark = plain
	var shell: Array = mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = shell[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = shell[Mesh.ARRAY_NORMAL]
	var uvs = shell[Mesh.ARRAY_TEX_UV]
	# Coloured from the cover's own top panel, so the finish pass and the
	# livery treat it as the same paint.
	var uv := Vector2.ZERO
	var counted := 0
	if uvs != null:
		for i in verts.size():
			if normals[i].y > 0.95 and verts[i].x < -0.7 and verts[i].x > -1.1 and absf(verts[i].z) < 0.8:
				uv += (uvs as PackedVector2Array)[i]
				counted += 1
	if counted > 0:
		uv /= float(counted)
	_strip_old_cover(housing)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var recess := SurfaceTool.new()
	recess.begin(Mesh.PRIMITIVE_TRIANGLES)
	var plan := _cover_plan()
	var dome_up := COVER_TOP_Y - COVER_WALL_TOP_Y
	# Each plan sample swept up its section: the wall's foot, the grille's
	# sill and head, the wall's head, then the dome over into the top.
	var rings: Array = []
	for sample in plan:
		var base := Vector3(sample[0], 0.0, sample[1])
		var out := Vector3(sample[2], 0.0, sample[3])
		var section: Array = [base + Vector3.UP * COVER_BOTTOM_Y, base + Vector3.UP * COVER_GRILLE_Y.x,
			base + Vector3.UP * COVER_GRILLE_Y.y]
		for k in COVER_DOME_STEPS + 1:
			var turn := float(k) / float(COVER_DOME_STEPS) * COVER_DOME_TURN
			section.append(base - out * COVER_DOME_IN * (1.0 - cos(turn)) / (1.0 - cos(COVER_DOME_TURN))
				+ Vector3.UP * (COVER_WALL_TOP_Y + dome_up * sin(turn) / sin(COVER_DOME_TURN)))
		rings.append(section)
	var last := plan.size() - 1
	var depth_of := func(i: int, p: Vector3) -> Vector3:
		return p - Vector3(plan[i][2], 0.0, plan[i][3]) * COVER_GRILLE_DEPTH
	for i in last:
		var a: Array = rings[i]
		var b: Array = rings[i + 1]
		var grille: bool = _cover_in_grille(plan[i][4]) and _cover_in_grille(plan[i + 1][4]) \
			and i > 0 and i < last - 1
		for k in a.size() - 1:
			if k == 1 and grille:
				continue
			_cover_quad(tool, uv, a[k], b[k], b[k + 1], a[k + 1])
		if not grille:
			continue
		# The grille: a dark recess behind the opening, lined in paint, with
		# slats across it sloping down and in, like the concept's louvres.
		var out := (Vector3(plan[i][2], 0.0, plan[i][3]) + Vector3(plan[i + 1][2], 0.0, plan[i + 1][3])) * 0.5
		var a0: Vector3 = a[1]
		var a1: Vector3 = a[2]
		var b0: Vector3 = b[1]
		var b1: Vector3 = b[2]
		var da0: Vector3 = depth_of.call(i, a0)
		var da1: Vector3 = depth_of.call(i, a1)
		var db0: Vector3 = depth_of.call(i + 1, b0)
		var db1: Vector3 = depth_of.call(i + 1, b1)
		_cover_quad(recess, uv, da0, db0, db1, da1, out)
		_cover_quad(tool, uv, a1, b1, db1, da1, Vector3.DOWN)
		_cover_quad(tool, uv, a0, b0, db0, da0, Vector3.UP)
		for side_end in [[i, i - 1, a0, a1, da0, da1, b0], [i + 1, i + 2, b0, b1, db0, db1, a0]]:
			var beyond: int = side_end[1]
			if beyond >= 0 and beyond <= last and _cover_in_grille(plan[beyond][4]):
				continue
			_cover_quad(tool, uv, side_end[2], side_end[3], side_end[5], side_end[4],
				(side_end[6] as Vector3) - (side_end[2] as Vector3))
		for j in range(1, COVER_GRILLE_SLATS + 1):
			var f := float(j) / float(COVER_GRILLE_SLATS + 1)
			var ya := a0.lerp(a1, f)
			var yb := b0.lerp(b1, f)
			var drop := Vector3.DOWN * 0.035
			_cover_quad(tool, uv, ya, yb, (depth_of.call(i + 1, yb) as Vector3) + drop,
				(depth_of.call(i, ya) as Vector3) + drop, out + Vector3.UP)
	# The flat top that cuts the dome off, fanned from its middle.
	var hub := Vector3.ZERO
	for ring in rings:
		hub += (ring as Array)[-1]
	hub /= float(rings.size())
	for i in last:
		_cover_tri(tool, uv, hub, rings[i][-1], rings[i + 1][-1], Vector3.UP)
	_cover_tri(tool, uv, hub, rings[last][-1], rings[0][-1], Vector3.UP)
	# The front, where the cover meets the cab and valve bank.
	var front := PackedVector3Array()
	for p in rings[0]:
		front.append(p)
	var right: Array = (rings[last] as Array).duplicate()
	right.reverse()
	for p in right:
		front.append(p)
	var middle := Vector3.ZERO
	for p in front:
		middle += p
	middle /= float(front.size())
	for i in front.size():
		_cover_tri(tool, uv, middle, front[i], front[(i + 1) % front.size()], Vector3.RIGHT)
	# The top grille: a dark panel laid on the top, with slats across it.
	var g: Rect2 = COVER_TOP_GRILLE
	var lift := Vector3.UP * 0.004
	var at_top := func(x: float, z: float) -> Vector3: return Vector3(x, COVER_TOP_Y, z) + lift
	_cover_quad(recess, uv, at_top.call(g.position.x, g.position.y), at_top.call(g.end.x, g.position.y),
		at_top.call(g.end.x, g.end.y), at_top.call(g.position.x, g.end.y), Vector3.UP)
	for j in COVER_TOP_SLATS:
		var x := lerpf(g.position.x + 0.02, g.end.x - 0.02, float(j) / float(COVER_TOP_SLATS - 1))
		var half := 0.009
		var high := Vector3.UP * 0.025
		var a := Vector3(x - half, COVER_TOP_Y, g.position.y)
		var b := Vector3(x + half, COVER_TOP_Y, g.position.y)
		var c := Vector3(x + half, COVER_TOP_Y, g.end.y)
		var d := Vector3(x - half, COVER_TOP_Y, g.end.y)
		_cover_quad(tool, uv, a + high, b + high, c + high, d + high, Vector3.UP)
		_cover_quad(tool, uv, a, d, d + high, a + high, Vector3.LEFT)
		_cover_quad(tool, uv, b, c, c + high, b + high, Vector3.RIGHT)
	tool.generate_normals()
	tool.generate_tangents()
	var built := tool.commit()
	built.surface_set_material(0, _cover_paint(paint, uv))
	recess.generate_normals()
	recess.generate_tangents()
	built = recess.commit(built)
	built.surface_set_material(1, dark)
	var cover := MeshInstance3D.new()
	cover.name = "Engine_Cover_Shell"
	cover.mesh = _crease(built, CREASE_DEG)
	housing.add_child(cover)
	return cover

# The shell's height at a plan point: the flat top, or the dome's fall
# toward the nearest edge of the footprint. Ahead of the shell, its front
# section.
static func _cover_height_at(x: float, z: float) -> float:
	var edge := COVER_SIDE_Z - absf(z)
	if x < COVER_FRONT_X:
		var at := Vector2(x, z)
		for i in COVER_PLAN_STEPS + 1:
			var theta := lerpf(-PI * 0.5, PI * 0.5, float(i) / float(COVER_PLAN_STEPS))
			edge = minf(edge, at.distance_to(_cover_tail(theta)))
	if edge >= COVER_DOME_IN:
		return COVER_TOP_Y
	if edge <= 0.0:
		return COVER_WALL_TOP_Y
	var turn := acos(1.0 - edge / COVER_DOME_IN * (1.0 - cos(COVER_DOME_TURN)))
	return COVER_WALL_TOP_Y + (COVER_TOP_Y - COVER_WALL_TOP_Y) * sin(turn) / sin(COVER_DOME_TURN)

static func _tuck_valve_cover(housing: MeshInstance3D, valve: MeshInstance3D) -> void:
	if valve == null or valve.mesh == null:
		return
	var to_housing: Transform3D = housing.transform.affine_inverse() * valve.transform
	# Its foot, its width, and its crest where it meets the shell's front.
	var foot := INF
	var width := Vector2(INF, -INF)
	var crest := Vector3(0, -INF, 0)
	for surface in valve.mesh.get_surface_count():
		for p in (valve.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
			var at: Vector3 = to_housing * p
			foot = minf(foot, at.y)
			width = Vector2(minf(width.x, at.z), maxf(width.y, at.z))
			if absf(at.x - COVER_FRONT_X) < 0.05 and at.y > crest.y:
				crest = at
	if crest.y <= foot:
		return
	# Drawn down by a factor that depends only on the distance along it, so
	# it stays one smooth surface, easing from full height at VALVE_BLEND_X
	# to meeting the dome at the shell's front. Behind that it is inside the
	# shell's footprint, and is kept just under the dome's surface.
	var meet := clampf((_cover_height_at(COVER_FRONT_X, crest.z) - VALVE_TUCK_M - foot)
		/ (crest.y - foot), 0.0, 1.0)
	var tuck := func(at: Vector3) -> Vector3:
		if at.x >= VALVE_BLEND_X or at.y <= foot:
			return at
		var blend := clampf((VALVE_BLEND_X - at.x) / (VALVE_BLEND_X - COVER_FRONT_X), 0.0, 1.0)
		blend = blend * blend * (3.0 - 2.0 * blend)
		at.y = foot + (at.y - foot) * lerpf(1.0, meet, blend)
		if at.x < COVER_FRONT_X:
			at.y = maxf(foot, minf(at.y, _cover_height_at(at.x, at.z) - VALVE_TUCK_M))
		return at
	valve.mesh = _moved_mesh(valve.mesh, to_housing, tuck)
	# The old housing under it was hidden by its full height. Drawn down
	# by the same amount it lay against the black and showed through it, so
	# under the drawn-down stretch it is flattened to the black cover's foot.
	var under := func(at: Vector3) -> Vector3:
		if at.z < width.x - 0.03 or at.z > width.y + 0.03 or at.x >= VALVE_BLEND_X:
			return at
		at.y = minf(at.y, foot)
		return at
	housing.mesh = _moved_mesh(housing.mesh, Transform3D.IDENTITY, under)

# Every vertex of a mesh through move(), which works in the housing's frame.
static func _moved_mesh(source: Mesh, to_housing: Transform3D, move: Callable) -> ArrayMesh:
	var back: Transform3D = to_housing.affine_inverse()
	var out := ArrayMesh.new()
	for surface in source.get_surface_count():
		var arrays: Array = source.surface_get_arrays(surface)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in verts.size():
			verts[i] = back * (move.call(to_housing * verts[i]) as Vector3)
		arrays[Mesh.ARRAY_VERTEX] = verts
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(surface, source.surface_get_material(surface))
		out.surface_set_name(surface, source.surface_get_name(surface))
	return out

# The exhaust stack stood inside the old, taller cover with only its cap
# showing. It is raised to stand EXHAUST_STANDS_M clear of the new top.
static func _raise_exhaust(housing: MeshInstance3D, exhaust: MeshInstance3D) -> void:
	if exhaust == null or exhaust.mesh == null:
		return
	var to_housing: Transform3D = housing.transform.affine_inverse() * exhaust.transform
	var box: AABB = to_housing * exhaust.mesh.get_aabb()
	var middle := box.get_center()
	var lift := _cover_height_at(middle.x, middle.z) + EXHAUST_STANDS_M - box.end.y
	# The stack and the housing hang from the same parent.
	exhaust.position += housing.transform.basis * Vector3.UP * lift

# The rear lettering sat on the old cover, partly where the dome now curves
# in. It is shrunk to COVER_DECAL_SCALE, lowered onto the upright rear wall
# and laid on it, just proud.
# The KX080-3 lettering lower down is on the counterweight.
static func _move_rear_decal(housing: MeshInstance3D, decals: MeshInstance3D) -> void:
	if decals == null or decals.mesh == null:
		return
	var to_housing: Transform3D = housing.transform.affine_inverse() * decals.transform
	var back: Transform3D = to_housing.affine_inverse()
	var power := COVER_PLAN_N / 2.0
	var out := ArrayMesh.new()
	for surface in decals.mesh.get_surface_count():
		var arrays: Array = decals.mesh.surface_get_arrays(surface)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in verts.size():
			var at: Vector3 = to_housing * verts[i]
			if at.y < COVER_BOTTOM_Y or at.x > -1.2:
				continue
			at.z *= COVER_DECAL_SCALE
			var theta := asin(clampf(signf(at.z) * pow(absf(at.z) / COVER_SIDE_Z, power), -1.0, 1.0))
			var on := _cover_tail(theta)
			var along := _cover_tail(theta + 1e-3) - _cover_tail(theta - 1e-3)
			var normal := Vector2(along.y, -along.x).normalized()
			if normal.x > 0.0:
				normal = -normal
			verts[i] = back * Vector3(on.x + normal.x * 0.004, COVER_DECAL_TO_Y + (at.y - COVER_DECAL_FROM_Y) * COVER_DECAL_SCALE, on.y + normal.y * 0.004)
		arrays[Mesh.ARRAY_VERTEX] = verts
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(surface, decals.mesh.surface_get_material(surface))
		out.surface_set_name(surface, decals.mesh.surface_get_name(surface))
	decals.mesh = out

static func _axis_sign(node: Node3D) -> float:
	if not (node is MeshInstance3D) or (node as MeshInstance3D).mesh == null:
		return 1.0
	var box: AABB = (node as MeshInstance3D).mesh.get_aabb()
	var axis := _running_axis(node)
	return 1.0 if absf(box.end[axis]) >= absf(box.position[axis]) else -1.0

func _register_cylinder(barrel: Node3D, barrel_pin: Node3D,
		rod: Node3D, rod_pin: Node3D) -> void:
	if barrel == null or rod == null or barrel_pin == null or rod_pin == null:
		return
	cylinders.append({"barrel": barrel, "barrel_pin": barrel_pin,
		"rod": rod, "rod_pin": rod_pin,
		"barrel_sign": _axis_sign(barrel), "rod_sign": _axis_sign(rod),
		"barrel_axis": _running_axis(barrel), "rod_axis": _running_axis(rod)})

func _pin_hardware_materials() -> void:
	pin_cap_material = StandardMaterial3D.new()
	pin_cap_material.resource_name = "Pivot_Cap_Dark_Steel"
	pin_cap_material.albedo_color = Color("#393c3c")
	pin_cap_material.metallic = 0.30
	pin_cap_material.roughness = 0.58
	pin_bolt_material = StandardMaterial3D.new()
	pin_bolt_material.resource_name = "Pivot_Bolt_Brushed_Steel"
	pin_bolt_material.albedo_color = Color("#a6a69e")
	pin_bolt_material.metallic = 0.35
	pin_bolt_material.roughness = 0.48
	cab_trim_material = StandardMaterial3D.new()
	cab_trim_material.resource_name = "Cab_Trim_Rubber"
	cab_trim_material.albedo_color = Color("#25292a")
	cab_trim_material.roughness = 0.78
	beacon_material = StandardMaterial3D.new()
	beacon_material.resource_name = "Amber_Beacon_Lens"
	beacon_material.albedo_color = Color("#ee8a1e")
	beacon_material.emission_enabled = true
	beacon_material.emission = Color("#7a3008")
	beacon_material.emission_energy_multiplier = 0.35
	beacon_material.roughness = 0.25

func _rod_between(parent: Node3D, start: Vector3, finish: Vector3,
		radius: float, material: Material, label: String) -> MeshInstance3D:
	var delta := finish - start
	if delta.length_squared() < 0.000001:
		return null
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = delta.length()
	mesh.radial_segments = 12
	var rod := MeshInstance3D.new()
	rod.name = label
	rod.mesh = mesh
	rod.material_override = material
	rod.position = (start + finish) * 0.5
	rod.quaternion = Quaternion(Vector3.UP, delta.normalized())
	rod.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(rod)
	return rod

func _cab_box(parent: Node3D, size: Vector3, position: Vector3,
		material: Material, label: String) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var detail := MeshInstance3D.new()
	detail.name = label
	detail.mesh = mesh
	detail.material_override = material
	detail.position = position
	detail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(detail)
	return detail

func _add_cab_fittings(upper: Node3D) -> int:
	# Positions are in the imported cab frame's own model space. The fittings
	# become children of the swing house, so they follow slew with the cab.
	# Counted as they are built, not asserted at the end. _rod_between
	# declines a zero-length run and returns null, so a hard-coded total
	# would report pieces that are not on the machine.
	var pieces := 0
	for rod in [
			[Vector3(0.696, 0.43, -0.55), Vector3(0.696, 0.59, -0.73), 0.009,
				cab_trim_material, "Front_Wiper_Arm"],
			[Vector3(0.696, 0.60, -0.94), Vector3(0.696, 0.60, -0.43), 0.010,
				cab_trim_material, "Front_Wiper_Blade"],
			# A cab-side grab rail, supported at both ends rather than
			# painted on.
			[Vector3(0.12, 0.84, -1.31), Vector3(0.12, 1.02, -1.31), 0.009,
				cab_trim_material, "Cab_Grab_Rail"],
			[Vector3(0.12, 0.84, -1.27), Vector3(0.12, 0.84, -1.31), 0.007,
				pin_cap_material, "Grab_Rail_Lower_Mount"],
			[Vector3(0.12, 1.02, -1.27), Vector3(0.12, 1.02, -1.31), 0.007,
				pin_cap_material, "Grab_Rail_Upper_Mount"]]:
		if _rod_between(upper, rod[0], rod[1], float(rod[2]), rod[3],
				str(rod[4])) != null:
			pieces += 1
	# Low-profile beacon base and lens sit on the cab roof, not on the boom.
	var base := CylinderMesh.new()
	base.top_radius = 0.050
	base.bottom_radius = 0.050
	base.height = 0.025
	base.radial_segments = 20
	var base_node := MeshInstance3D.new()
	base_node.name = "Roof_Beacon_Base"
	base_node.mesh = base
	base_node.material_override = pin_cap_material
	base_node.position = Vector3(0.36, 1.858, -0.75)
	upper.add_child(base_node)
	var lens := CylinderMesh.new()
	lens.top_radius = 0.040
	lens.bottom_radius = 0.032
	lens.height = 0.060
	lens.radial_segments = 20
	var lens_node := MeshInstance3D.new()
	lens_node.name = "Amber_Roof_Beacon"
	lens_node.mesh = lens
	lens_node.material_override = beacon_material
	lens_node.position = Vector3(0.36, 1.899, -0.75)
	upper.add_child(lens_node)
	return pieces + 2

func _pin_cylinder(pin: Node3D, radius: float, depth: float, z: float,
		material: StandardMaterial3D, facets: int, label: String) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = depth
	mesh.radial_segments = facets
	var detail := MeshInstance3D.new()
	detail.name = label
	detail.mesh = mesh
	detail.material_override = material
	detail.rotation.x = PI * 0.5
	detail.position.z = z
	detail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	pin.add_child(detail)

func _add_pin_caps(pin: Node3D, radius: float) -> int:
	if pin == null:
		return 0
	var owner: Node = pin.get_parent()
	while owner != null and not (owner is MeshInstance3D):
		owner = owner.get_parent()
	if owner == null or (owner as MeshInstance3D).mesh == null:
		return 0
	var mesh_owner := owner as MeshInstance3D
	var inverse: Transform3D = pin.global_transform.affine_inverse()
	var bounds: AABB = mesh_owner.mesh.get_aabb()
	var near_z := INF
	var far_z := -INF
	for ix in range(2):
		for iy in range(2):
			for iz in range(2):
				var corner := Vector3(
					bounds.position.x if ix == 0 else bounds.end.x,
					bounds.position.y if iy == 0 else bounds.end.y,
					bounds.position.z if iz == 0 else bounds.end.z)
				var local: Vector3 = inverse * mesh_owner.to_global(corner)
				near_z = minf(near_z, local.z)
				far_z = maxf(far_z, local.z)
	if near_z == INF or far_z == -INF:
		return 0
	var cap_depth := 0.014
	var bolt_depth := 0.009
	for side in [-1.0, 1.0]:
		var face: float = far_z if side > 0.0 else near_z
		var cap_z: float = face + float(side) * (cap_depth * 0.5 + 0.001)
		var bolt_z: float = face + float(side) * (cap_depth + bolt_depth * 0.5 + 0.002)
		_pin_cylinder(pin, radius, cap_depth, cap_z, pin_cap_material, 24,
			"Pivot_Cap_%s" % ("R" if side > 0.0 else "L"))
		_pin_cylinder(pin, radius * 0.34, bolt_depth, bolt_z,
			pin_bolt_material, 6, "Pivot_Hex_Bolt_%s" % ("R" if side > 0.0 else "L"))
	return 4

# Points the part's own running axis at a world target, keeping it upright.
static func _aim(node: Node3D, target: Vector3, sign: float = 1.0,
		axis: int = 0) -> void:
	var origin := node.global_position
	var direction := target - origin
	if direction.length_squared() < 1e-8:
		return
	var run := direction.normalized() * sign
	var reference := Vector3.UP if absf(run.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	if axis == 2:
		var zx := reference.cross(run).normalized()
		node.global_transform = Transform3D(Basis(zx, run.cross(zx).normalized(), run), origin)
		return
	var x := run
	var z := x.cross(reference).normalized()
	var y := z.cross(x).normalized()
	node.global_transform = Transform3D(Basis(x, y, z), origin)

func _aim_linkage() -> void:
	for follower in followers:
		var part: Node3D = follower["part"]
		var pin: Node3D = follower["pin"]
		if is_instance_valid(part) and is_instance_valid(pin):
			part.global_position = pin.global_position
	for member in linkage_members:
		var anchor: Node3D = member["anchor"]
		var target: Node3D = member["target"]
		if not (is_instance_valid(anchor) and is_instance_valid(target)):
			continue
		# The bucket's width is its local X axis (the collision shell is
		# BUCKET_WIDTH along X). Using Z put both guide rods in the working
		# plane, where they overlapped the stick and read as loose stub ends.
		var lateral: Vector3 = excavator.bucket.global_basis.x.normalized() * float(member["side"]) * 0.115
		var start: Vector3 = anchor.global_position + lateral
		var finish: Vector3 = target.global_position + lateral
		var direction := finish - start
		var length := direction.length()
		if length < 0.015:
			continue
		var axis := direction / length
		# Keep the modelled link as two intact telescoping members. The prior
		# whole-mesh scale stretched the forged link itself and pulled its pin
		# faces apart from the bucket knuckle as the bucket curled.
		var sleeve_length := minf(0.42, length * 0.62)
		var sleeve_end := start + axis * sleeve_length
		var overlap_start := start + axis * maxf(0.0, sleeve_length - 0.12)
		_aim_cylinder(member["sleeve"], start, sleeve_end)
		_aim_cylinder(member["slider"], overlap_start, finish)
		member["pin_a"].global_position = start
		member["pin_b"].global_position = finish

func _aim_cylinder(part: MeshInstance3D, start: Vector3, finish: Vector3) -> void:
	var span := finish - start
	var length := span.length()
	if length < 0.008:
		part.visible = false
		return
	part.visible = true
	# Resize the cylinder mesh itself. Scaling a node's basis in global space
	# was discarded when its parent transform was solved, leaving a one-metre
	# rod that missed both pins by hundreds of millimetres.
	var mesh := part.mesh as CylinderMesh
	if mesh != null:
		mesh.height = length
	part.global_transform = Transform3D(
		Basis(Quaternion(Vector3.UP, span / length)), (start + finish) * 0.5)

func _make_linkage_member(name: String, radius: float,
		material: StandardMaterial3D) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = 1.0
	mesh.radial_segments = 12
	var visual := MeshInstance3D.new()
	visual.name = name
	visual.mesh = mesh
	visual.material_override = material
	add_child(visual)
	return visual

func _make_linkage_pin(name: String) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = 0.057
	mesh.height = 0.114
	mesh.radial_segments = 12
	mesh.rings = 6
	var visual := MeshInstance3D.new()
	visual.name = name
	visual.mesh = mesh
	visual.material_override = linkage_inner_material
	add_child(visual)
	return visual

func _aim_cylinders() -> void:
	_aim_linkage()
	for cylinder in cylinders:
		var barrel: Node3D = cylinder["barrel"]
		var rod: Node3D = cylinder["rod"]
		if not is_instance_valid(barrel) or not is_instance_valid(rod):
			continue
		var rod_pin: Node3D = cylinder["rod_pin"]
		var barrel_pin: Node3D = cylinder["barrel_pin"]
		_aim(barrel, rod_pin.global_position, float(cylinder["barrel_sign"]),
			int(cylinder["barrel_axis"]))
		_aim(rod, barrel_pin.global_position, float(cylinder["rod_sign"]),
			int(cylinder["rod_axis"]))

func _build_tracks(source: Node3D, body: Node3D) -> void:
	var shoe := _find(source, "Track_L_Shoe_00")
	var mesh: Mesh = (shoe as MeshInstance3D).mesh if shoe is MeshInstance3D else null
	# Lay the shoe plate square across the track. Which of the mesh's own axes
	# is the 450 mm width, which the 153 mm pitch and which the plate
	# thickness is read from the mesh itself, because the importer may bake a
	# node's rest rotation into the geometry. Without this the plate ends up
	# edge-on and the tracks look far too narrow.
	if mesh != null:
		var box := mesh.get_aabb()
		var sizes := [box.size.x, box.size.y, box.size.z]
		var width_i: int = sizes.find(sizes.max())
		var thin_i: int = sizes.find(sizes.min())
		var pitch_i: int = 3 - width_i - thin_i
		var columns := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
		columns[width_i] = Vector3.RIGHT   # gauge: across the track
		columns[pitch_i] = Vector3.BACK    # pitch: along the belt
		columns[thin_i] = Vector3.UP       # plate thickness
		var oriented := Basis(columns[0], columns[1], columns[2])
		if oriented.determinant() < 0.0:
			columns[thin_i] = Vector3.DOWN
			oriented = Basis(columns[0], columns[1], columns[2])
		shoe_basis = oriented
	# The 78 individual shoes are replaced by two MultiMeshes: the same steel
	# shoe drawn 39 times a side, circulating on the measured loop.
	for n in range(SHOES_PER_SIDE):
		for prefix in ["Track_L_Shoe_", "Track_R_Shoe_"]:
			var individual := source.find_child(prefix + "%02d" % n, true, false)
			if individual != null:
				individual.get_parent().remove_child(individual)
				individual.queue_free()
	if mesh == null:
		push_error("Landworks: rigged model has no track shoe mesh")
		return
	# Plain mesh nodes, one per shoe. A MultiMesh silently refused transform
	# writes here (a direct set_instance_transform did not read back), which
	# left every plate at identity and was the real reason the tracks looked
	# narrow. 78 static meshes cost nothing and are what the model shipped.
	for side in [-1.0, 1.0]:
		var belt := Node3D.new()
		belt.name = "CirculatingTrackShoes_Left" if side < 0.0 else "CirculatingTrackShoes_Right"
		body.add_child(belt)
		var row: Array[MeshInstance3D] = []
		for n in range(SHOES_PER_SIDE):
			var plate := MeshInstance3D.new()
			plate.name = "Shoe_%02d" % n
			plate.mesh = mesh
			# Kept as the shoe's transform, not drawn: 78 separate meshes,
			# each surface in every pass, were 1,645 draw calls a frame.
			plate.visible = false
			belt.add_child(plate)
			row.append(plate)
		track_shoes.append(row)
		# Drawn as one MultiMesh per side, copied from those transforms. The
		# format is set BEFORE the count - set after, the buffer is laid out
		# for the default and transform writes do not stick, which is what
		# defeated the earlier MultiMesh attempt.
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = SHOES_PER_SIDE
		var drawn := MultiMeshInstance3D.new()
		drawn.name = "TrackShoeBelt"
		drawn.multimesh = mm
		belt.add_child(drawn)
		track_belts.append(mm)
	_update_track_transforms()

func _track_sample(distance: float, side: float) -> Transform3D:
	# Stadium loop around the rear sprocket and front idler, tangent-continuous.
	var s := fposmod(distance, TRACK_LOOP)
	var y := TRACK_CENTRE_HEIGHT
	var z := 0.0
	var angle := 0.0
	var straight := TRACK_HALF_STRAIGHT * 2.0
	var arc := PI * TRACK_RADIUS
	if s < straight:
		z = -TRACK_HALF_STRAIGHT + s
		y -= TRACK_RADIUS
		angle = PI
	elif s < straight + arc:
		var t := (s - straight) / TRACK_RADIUS
		z = TRACK_HALF_STRAIGHT + sin(t) * TRACK_RADIUS
		y -= cos(t) * TRACK_RADIUS
		angle = PI - t
	elif s < straight * 2.0 + arc:
		z = TRACK_HALF_STRAIGHT - (s - straight - arc)
		y += TRACK_RADIUS
	else:
		var t := (s - straight * 2.0 - arc) / TRACK_RADIUS
		z = -TRACK_HALF_STRAIGHT - sin(t) * TRACK_RADIUS
		y += cos(t) * TRACK_RADIUS
		angle = -t
	return Transform3D(Basis(Vector3.RIGHT, angle) * shoe_basis,
		Vector3(side * TRACK_GAUGE_HALF, y, z))

func _update_track_transforms() -> void:
	track_updates += 1
	for index in range(track_shoes.size()):
		var side := -1.0 if index == 0 else 1.0
		var row: Array[MeshInstance3D] = track_shoes[index]
		for n in range(row.size()):
			row[n].transform = _track_sample(
				float(n) * TRACK_LOOP / float(SHOES_PER_SIDE) + track_phase[index], side)
			if index < track_belts.size():
				track_belts[index].set_instance_transform(n, row[n].transform)

func attach_excavator(machine: Node3D) -> void:
	excavator = machine
	machine_root = _instantiate(MACHINE_GLB)
	if machine_root == null:
		return
	# The rear read as a pillow: a lumpy engine cover, and a counterweight
	# whose normals the model smooths across corners of up to 56 degrees.
	# The cover gets a clean shell (_build_engine_cover); the counterweight
	# is re-shaded with hard creases, so its edges come up sharp.
	var cover := _find(machine_root, "Upper_Housing")
	if cover is MeshInstance3D and (cover as MeshInstance3D).mesh != null:
		_build_engine_cover(cover)
		_move_rear_decal(cover, _find(machine_root, "Upper_Decals") as MeshInstance3D)
		_tuck_valve_cover(cover, _find(machine_root, "Hydraulic_Valve_Bank_Moulded_Cover") as MeshInstance3D)
		_raise_exhaust(cover, _find(machine_root, "Exhaust_Stack") as MeshInstance3D)
	for crease_name in CREASED_PARTS:
		var housing := _find(machine_root, crease_name)
		if housing is MeshInstance3D and (housing as MeshInstance3D).mesh != null:
			(housing as MeshInstance3D).mesh = _crease((housing as MeshInstance3D).mesh, CREASE_DEG)
	# Collect every part before reparenting: binding a limb carries its whole
	# subtree, so the references must be taken while the rig is still intact.
	var undercarriage := _find(machine_root, "Undercarriage")
	var upper_swing := _find(machine_root, "Upper_Swing")
	var bracket := _find(machine_root, "Boom_Swing_Bracket")
	var boom := _find(machine_root, "Boom")
	var arm := _find(machine_root, "Arm")
	var bucket := _find(machine_root, "Bucket")
	var blade := _find(machine_root, "Dozer_Blade")
	bucket_tip = _find(machine_root, "Bucket_Tip")
	hitch_socket = _find(machine_root, "Quick_Hitch_AttachmentSocket")
	# The bucket linkage. Bucket_HLink rides the bucket, while the guide links
	# and the ram's rod ride the arm, so with everything rigid the knuckle
	# swung away from the links that are supposed to hold it the moment the
	# bucket turned — and the ram, having both of its pins on the arm, never
	# changed length at all.
	var hlink := _find(machine_root, "Bucket_HLink")
	var guide_links := _find(machine_root, "Bucket_Guide_Links")
	var pins := {}
	for pin in ["Pin_Boom_Base", "Pin_Boom_Rod", "Pin_Arm_Base", "Pin_Arm_Rod",
			"Pin_Bucket_Base", "Pin_HLink_Q", "Pin_Swing_Base", "Pin_Swing_Rod",
			"Pin_Blade_Base", "Pin_Blade_Rod"]:
		pins[pin] = _find(machine_root, pin)
	var barrels := {}
	for part in ["Cyl_Boom_Barrel", "Cyl_Boom_Rod", "Cyl_Arm_Barrel", "Cyl_Arm_Rod",
			"Cyl_Bucket_Barrel", "Cyl_Bucket_Rod", "Cyl_Swing_Barrel",
			"Cyl_Swing_Rod", "Cyl_Blade_Barrel", "Cyl_Blade_Rod"]:
		barrels[part] = _find(machine_root, part)
	_build_tracks(machine_root, excavator.undercarriage)
	for body in [excavator.undercarriage, excavator.upper, excavator.boom,
			excavator.stick, excavator.bucket]:
		_hide_primitive_art(body)
	# Upper_Swing sits 0.80 m above ground on the swing bearing; every other
	# bound limb pivots exactly on its body origin.
	_bind(undercarriage, excavator.undercarriage)
	_bind(upper_swing, excavator.upper, Vector3(0.0, 0.80, 0.0))
	var post_body: Node3D = excavator.get("king_post")
	if post_body != null:
		_hide_primitive_art(post_body)
		king_post_art = _bind(bracket, post_body)
	else:
		king_post_art = _bind(bracket, excavator.boom, Vector3(0.0, -0.26, 0.30))
	_bind(boom, excavator.boom)
	_bind(arm, excavator.stick)
	_bind(bucket, excavator.bucket)
	# The V15D/V17N model brings its own 0.57 m bucket, but the machine keeps the
	# larger 1.05 m GP bucket (by choice, 2026-12-16). The model's bucket
	# MESHES are hidden and the fitted one drawn in their place; the nodes
	# stay, because Bucket_Tip and Bucket_HLink carry the geometry the bucket
	# ram and its guide links are aimed at.
	_hide_all_meshes(bucket)
	BUCKET_FIT.fit(BUCKET_PACK, excavator.bucket, excavator.bucket_tip,
		excavator.bucket_width)
	# With a quick hitch on the dipper, the ram's rod and the guide links end
	# at the hitch's top link pin, a hitch's depth in from the tool's own.
	var link_local: Variant = excavator.get("bucket_link_local")
	if hlink != null and link_local is Vector3 and (link_local as Vector3).length_squared() > 0.0:
		hlink.global_position = excavator.bucket.to_global(link_local)
	# Hose runs up the boom and arm. Added BEFORE the finish pass so the
	# rubber weathers with everything else rather than staying showroom
	# black on a machine that is otherwise filthy.
	# The counterweight shoulder the concept art has and the model lacks.
	# There is no added engine vent: see machine_bodywork for why.
	# Not fitted to the V15D/V17N model: it carries its own counterweight casting
	# and boom-root hoses, and these sampled add-ons doubled them (the
	# shoulder drew as a black band across the new counterweight).
	# machine_bodywork.gd and machine_plumbing.gd stay for a model without.
	print("MACHINE_BODYWORK parts=0 (model has its own)")
	print("MACHINE_PLUMBING hoses=0 (model has its own)")
	_pin_hardware_materials()
	# Not fitted to the V17N model either: its cab carries its own beacon,
	# wiper, mirrors, grab handle and work lights, and these were placed for
	# the old cab, which sat 0.2 m further back. _add_cab_fittings stays for
	# a model without.
	print("MACHINE_CAB_FITTINGS pieces=0 (model has its own)")
	var pin_details := 0
	for pin_name in pins:
		var pin: Node3D = pins[pin_name]
		if pin == null:
			continue
		var cap_radius := 0.034
		if pin_name in ["Pin_Boom_Base", "Pin_Boom_Rod", "Pin_Swing_Base", "Pin_Swing_Rod"]:
			cap_radius = 0.050
		elif pin_name in ["Pin_Arm_Base", "Pin_Arm_Rod"]:
			cap_radius = 0.043
		elif pin_name in ["Pin_Bucket_Base", "Pin_HLink_Q"]:
			cap_radius = 0.032
		pin_details += _add_pin_caps(pin, cap_radius)
	print("MACHINE_PIVOT_HARDWARE caps_and_bolts=", pin_details)
	var blade_body: Node3D = excavator.get("dozer_blade")
	if blade_body != null:
		_hide_primitive_art(blade_body)
		blade_art = _bind(blade, blade_body)
	else:
		blade_art = _bind(blade, excavator.undercarriage, Vector3(0.0, 0.30, -0.62))
	_register_cylinder(barrels["Cyl_Boom_Barrel"], pins["Pin_Boom_Base"],
		barrels["Cyl_Boom_Rod"], pins["Pin_Boom_Rod"])
	_register_cylinder(barrels["Cyl_Arm_Barrel"], pins["Pin_Arm_Base"],
		barrels["Cyl_Arm_Rod"], pins["Pin_Arm_Rod"])
	# Aimed at the knuckle on the BUCKET, so the ram strokes as the bucket
	# turns and the rod stays pointing back at its own barrel. The rod stays
	# parented to the guide links on purpose: its ORIGIN then travels with
	# them, which is what keeps it on its pin, while _aim overrides only its
	# rotation. Lifting it out left the origin standing still and the rod
	# drifted 0.44 m off the pin.
	# The rod end rides its own pin, so it is lifted off the guide links and
	# planted on the knuckle every frame. Left parented to the links, aiming
	# those links swung its origin up to 0.64 m away from the pin it is
	# supposed to be sitting on.
	var bucket_rod: Node3D = barrels["Cyl_Bucket_Rod"]
	if guide_links != null and hlink != null and bucket_rod != null 			and bucket_rod.get_parent() == guide_links:
		var keep := bucket_rod.global_transform
		guide_links.remove_child(bucket_rod)
		guide_links.get_parent().add_child(bucket_rod)
		bucket_rod.global_transform = keep
		followers.append({"part": bucket_rod, "pin": hlink})
	_register_cylinder(barrels["Cyl_Bucket_Barrel"],
		pins["Pin_Bucket_Base"],
		bucket_rod,
		hlink if hlink != null else pins["Pin_HLink_Q"])
	# The guide links swing on the arm and hold the knuckle, so they are
	# rebuilt as two telescoping members. Scaling the imported solid mesh made
	# the casting visibly grow and shrink and left its ends looking detached.
	if guide_links != null and hlink != null:
		guide_links.visible = false
		linkage_outer_material = StandardMaterial3D.new()
		linkage_outer_material.resource_name = "Bucket_Linkage_Steel"
		linkage_outer_material.albedo_color = Color("#3f4648")
		linkage_outer_material.metallic = 0.48
		linkage_outer_material.roughness = 0.62
		linkage_inner_material = StandardMaterial3D.new()
		linkage_inner_material.resource_name = "Bucket_Linkage_Slider"
		linkage_inner_material.albedo_color = Color("#78807d")
		linkage_inner_material.metallic = 0.76
		linkage_inner_material.roughness = 0.38
		for side in [-1.0, 1.0]:
			var sleeve := _make_linkage_member("Bucket_Link_Sleeve", 0.052,
				linkage_outer_material)
			var slider := _make_linkage_member("Bucket_Link_Slider", 0.034,
				linkage_inner_material)
			var pin_a := _make_linkage_pin("Bucket_Link_Arm_Pin")
			var pin_b := _make_linkage_pin("Bucket_Link_Knuckle_Pin")
			linkage_members.append({"anchor": guide_links, "target": hlink,
				"side": side, "sleeve": sleeve, "slider": slider,
				"pin_a": pin_a, "pin_b": pin_b})
	_register_cylinder(barrels["Cyl_Swing_Barrel"], pins["Pin_Swing_Base"],
		barrels["Cyl_Swing_Rod"], pins["Pin_Swing_Rod"])
	_register_cylinder(barrels["Cyl_Blade_Barrel"], pins["Pin_Blade_Base"],
		barrels["Cyl_Blade_Rod"], pins["Pin_Blade_Rod"])
	# Seated operator station. The modelled cab interior is not split into
	# separate lever nodes, so the camera works and the levers stay static.
	cab = preload("res://landworks/scripts/detailed_cab.gd").new()
	cab.name = "DetailedOperatorStation"
	# The V17N cab, measured: x -1.13 to -0.21, z -0.97 to +0.47 (forward
	# -Z), floor 1.04 m, roof 2.40 m. The seated eye is 0.86 m over the
	# floor as before, centred across the cab and a little behind its middle,
	# where the seat is - the cab moved 0.2 m forward from V15D.
	cab.EYE_OVERRIDE = Vector3(-0.67, 1.90, -0.18)
	excavator.upper.add_child(cab)
	cab.attach(upper_swing)
	bucket_fill = MeshInstance3D.new()
	bucket_fill.name = "ActualStoredSoilVisual"
	bucket_fill.visible = false
	excavator.bucket.add_child(bucket_fill)
	# Grain, colour and working dirt. Every one of the model's 28 materials is
	# a flat untextured colour, which is what makes a well-shaded machine
	# still read as a toy.
	#
	# The SPLIT matters as much as the dirt. The concept art is not one orange
	# machine: it is a bright orange upper standing against a near-black
	# undercarriage and blade, with a rust-stained bucket, and the teeth the
	# brightest metal on the whole thing. Grading the image cannot make that
	# separation — each part is tinted before its own dirt goes on.
	var finish := {}
	var dirtied := 0
	var charcoal := Color(0.16, 0.17, 0.18)
	var oxide := Color(0.33, 0.21, 0.13)
	# These levels set how far up the machine the mud reaches, and they were
	# cut for a machine that had only a flat grime lerp. Now that the dirt is
	# spatter the same numbers read far cleaner than they did, because a
	# level of 0.16 caps the mud at 20 per cent opacity and ochre at 20 per
	# cent over orange is nothing at all. The concept has flecks well up the
	# boom and across the upper, so the top of the machine comes up while
	# the undercarriage and bucket, which were already right, stay put.
	for job in [[excavator.undercarriage, 0.88, charcoal, 0.55],
			[excavator.bucket, 0.70, oxide, 0.40],
			[excavator.stick, 0.58, charcoal, 0.10],
			[excavator.boom, 0.46, charcoal, 0.06],
			[excavator.upper, 0.34, charcoal, 0.0]]:
		var body: Node3D = job[0]
		if is_instance_valid(body):
			dirtied += FINISH.apply(body, float(job[1]), finish,
				job[2], float(job[3]), true)
	var blade_part: Node3D = excavator.get("dozer_blade")
	if blade_part != null:
		dirtied += FINISH.apply(blade_part, 0.80, finish, charcoal, 0.50, true)
	print("MACHINE_FINISH surfaces=", dirtied, " materials=", finish.size())

# Carried soil drawn inside the bucket shell. The volume comes from the soil
# solver's own inventory; this only draws it.
# What is in the bucket.
#
# This was a flat-coloured box that changed height with the load. A box is
# what a bucket of soil is not: it heaps above the rim when it is full, it
# slumps towards the tooth, and it is not one tone. The coarser 0.30 m
# terrain cell paid for this.
#
# The mesh is a heaped surface over the bucket floor, cached per fill step,
# and the material carries a triplanar grain the way every other surface in
# this project has to - the renderer has no ambient occlusion or reflections,
# so variation lives in albedo or it does not exist.
const FILL_STEPS := 24
const FILL_SPAN := Vector2(0.58, 0.52)
static var _heap_cache: Dictionary = {}
static var _soil_paint_cache: Dictionary = {}

# Colours match the strata the soil actually came out of.
# Lighter than the same soil reads on the ground, deliberately. The load sits
# inside a dark bucket under its own shadow with a toon diffuse ramp on it,
# and the first attempt used the terrain tints directly - the result was a
# black panel that read as a hole in the bucket rather than as soil in it.
const SOIL_TINT := {
	"topsoil": Color("#5e4a32"),
	"clay": Color("#8f5434"),
	"gravel": Color("#8f7558"),
	"rock": Color("#8b867f"),
}

# A heaped load, for a bucket or a tray.
#
# `span` is the footprint, `depth` how deep the body is when full, `floor_y`
# where its underside sits and `oval` whether the corners are pulled in. The
# bucket wants an oval in a curved shell; a trailer tray is a rectangular box
# and wants its corners.
static func _heap_mesh(level: int, span: Vector2 = FILL_SPAN,
		depth: float = 0.36, floor_y: float = -0.26, oval: bool = true,
		crown_scale: float = 0.46) -> ArrayMesh:
	var key := "%d|%.2f|%.2f|%.2f|%.2f|%s|%.2f" % [level, span.x, span.y, depth,
		floor_y, oval, crown_scale]
	if _heap_cache.has(key):
		return _heap_cache[key]
	var fill: float = float(level) / float(FILL_STEPS)
	# The load sits in the bowl and heaps in the middle: a shovelful lies
	# flat, a full bucket stands well proud of the rim. It used to be a flat
	# plate with every normal pointing up, which took no light and read as a
	# pane of brown glass laid across the bucket.
	var bed: float = depth * fill
	var crown: float = crown_scale * fill * fill
	var across := 15
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	var top := PackedVector3Array()
	var low := PackedVector3Array()
	for row in range(across):
		for column in range(across):
			var u: float = float(column) / float(across - 1) - 0.5
			var v: float = float(row) / float(across - 1) - 0.5
			# Corners pulled in, so the load is an oval in a curved bucket.
			var reach: float = sqrt(u * u + v * v) * 2.0
			if oval and reach > 1.0:
				u /= reach
				v /= reach
			var away: float = minf(1.0, sqrt(u * u + v * v) * 2.0)
			var lift: float = crown * maxf(0.0, 1.0 - away * away)
			# Clods, fixed per spot so the load does not boil as it changes.
			var clod: float = sin(u * 23.0 + v * 7.0) * sin(v * 19.0 - u * 5.0)
			lift += (0.02 + 0.05 * fill) * clod * (1.0 - away * 0.6)
			# Thinning to the rim, so it meets the steel rather than standing
			# off it as a slab edge.
			var edge: float = clampf((1.0 - away) / 0.18, 0.0, 1.0)
			var slump: float = 0.035 * fill * v
			var surface: float = floor_y + (bed + lift) * (0.35 + 0.65 * edge) - slump
			var dish: float = 0.03 * maxf(0.0, 1.0 - away)
			top.append(Vector3(u * span.x, maxf(surface, floor_y - dish + 0.004), v * span.y))
			low.append(Vector3(u * span.x, floor_y - dish, v * span.y))
	for row in range(across - 1):
		for column in range(across - 1):
			var a: int = row * across + column
			for k in [a, a + 1, a + across, a + 1, a + across + 1, a + across]:
				st.set_uv(Vector2(top[k].x, top[k].z))
				st.add_vertex(top[k])
			for k in [a, a + across, a + 1, a + 1, a + across, a + across + 1]:
				st.set_uv(Vector2(low[k].x, low[k].z))
				st.add_vertex(low[k])
	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	_heap_cache[key] = mesh
	return mesh

# A load of dirt in the tray: one heap where the bucket tipped, spreading to
# the boards as it grows and standing proud of them when full, with clods in
# it. The old load was a flat slab with every normal pointing up, so it took
# no shading at all and read as a painted floor - an empty trailer.
static func _tray_heap_mesh(level: int) -> ArrayMesh:
	var key := "tray|%d" % level
	if _heap_cache.has(key):
		return _heap_cache[key]
	var fill: float = float(level) / float(FILL_STEPS)
	var half := TRAY_FILL_SPAN * 0.5
	var floor_y := 0.06
	var target_m3: float = fill * TRAY_FILL_SPAN.x * TRAY_FILL_SPAN.y * TRAY_FILL_DEPTH
	var columns := 17
	var rows := 27
	# Shape before scale: a cone of spoil at its angle of repose, wider as
	# the load grows, clipped by the boards. Its height is then scaled until
	# it holds the volume, so the picture and the ledger agree.
	var reach: float = lerpf(0.55, 1.5, sqrt(fill))
	var shape := PackedFloat32Array()
	shape.resize(columns * rows)
	var cell_area: float = (TRAY_FILL_SPAN.x / float(columns - 1)) * (TRAY_FILL_SPAN.y / float(rows - 1))
	var raw_volume := 0.0
	for r in range(rows):
		for c in range(columns):
			var x: float = (float(c) / float(columns - 1) - 0.5) * TRAY_FILL_SPAN.x
			var z: float = (float(r) / float(rows - 1) - 0.5) * TRAY_FILL_SPAN.y
			var d: float = Vector2(x / 0.75, z / 1.0).length()
			var h: float = maxf(0.0, 1.0 - d / reach)
			h = h * h * (3.0 - 2.0 * h)
			# Clods: a few overlapping bumps, fixed per spot so the heap does
			# not shimmer as it grows.
			var lump: float = 0.5 + 0.5 * sin(x * 13.1 + z * 4.7) * sin(z * 11.3 - x * 3.1)
			h *= 0.86 + 0.28 * lump
			# Pinned to the floor along the boards.
			var edge: float = minf(half.x - absf(x), half.y - absf(z))
			h *= clampf(edge / 0.07 + 0.25, 0.25, 1.0)
			shape[r * columns + c] = h
			raw_volume += h * cell_area
	var scale_h: float = target_m3 / maxf(raw_volume, 1e-5)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	var top := PackedVector3Array()
	for r in range(rows):
		for c in range(columns):
			var x: float = (float(c) / float(columns - 1) - 0.5) * TRAY_FILL_SPAN.x
			var z: float = (float(r) / float(rows - 1) - 0.5) * TRAY_FILL_SPAN.y
			top.append(Vector3(x, floor_y + minf(shape[r * columns + c] * scale_h, 0.80), z))
	for r in range(rows - 1):
		for c in range(columns - 1):
			var a: int = r * columns + c
			for i in [a, a + 1, a + columns, a + 1, a + columns + 1, a + columns]:
				st.set_uv(Vector2(top[i].x, top[i].z))
				st.add_vertex(top[i])
	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	_heap_cache[key] = mesh
	return mesh

static func _soil_paint(kind: String) -> StandardMaterial3D:
	if _soil_paint_cache.has(kind):
		return _soil_paint_cache[kind]
	var tint: Color = SOIL_TINT.get(kind, SOIL_TINT["gravel"])
	var material := StandardMaterial3D.new()
	material.resource_name = "Bucket_Load_" + kind
	material.albedo_color = tint.lightened(0.08)
	material.roughness = 0.97
	material.metallic = 0.0
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 9.0
	noise.fractal_octaves = 3
	var grain := NoiseTexture2D.new()
	grain.width = 96
	grain.height = 96
	grain.seamless = true
	grain.noise = noise
	# The grain multiplies the tint, so a ramp that reaches 1.0 leaves the
	# brightest grains at full tint and, on a pale gravel under a bright sky
	# with no ambient occlusion to sit it down, the load in the tray reads as
	# a slab of white rather than as dirt. Keeping the top of the ramp below
	# one darkens it into the tray instead.
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.42, 0.40, 0.38))
	ramp.set_color(1, Color(0.80, 0.78, 0.74))
	grain.color_ramp = ramp
	material.albedo_texture = grain
	material.uv1_triplanar = true
	material.uv1_scale = Vector3(5.5, 5.5, 5.5)
	_soil_paint_cache[kind] = material
	return material

# What is in the trailer tray.
#
# The tray has counted its load since containers were added - the soil model
# knows exactly how many cubic metres are in it - and nothing has ever drawn
# it. Tipping a bucket into the trailer put the number up and left the tray
# looking empty, which is why dirt never appeared to pile up in it.
#
# Same heaped surface as the bucket load, sized to the tray and with its
# corners kept, because a tray is a box and not a curved shell. It is a child
# of the tray body, so it tips and pours with it.
const TRAY_FILL_SPAN := Vector2(1.18, 1.98)
const TRAY_FILL_DEPTH := 0.40
var tray_load: MeshInstance3D
var tray_fill_step := -1
var tray_fill_material := ""

func attach_tray_load(tray: Node3D) -> void:
	if tray == null or is_instance_valid(tray_load):
		return
	tray_load = MeshInstance3D.new()
	tray_load.name = "TrayLoadVisual"
	tray_load.visible = false
	# Sits over the tray floor, centred on the body the container is
	# registered against.
	tray_load.position = Vector3(0.0, 0.0, -1.093)
	tray.add_child(tray_load)

func update_tray_fill(volume_m3: float, capacity_m3: float,
		soil_type: String) -> void:
	if not is_instance_valid(tray_load):
		return
	var level := clampi(int(round(volume_m3 / maxf(capacity_m3, 0.01)
		* float(FILL_STEPS))), 0, FILL_STEPS)
	if level == tray_fill_step and soil_type == tray_fill_material:
		return
	tray_fill_step = level
	tray_fill_material = soil_type
	tray_load.visible = level > 0
	if level == 0:
		return
	tray_load.mesh = _tray_heap_mesh(level)
	tray_load.material_override = _soil_paint(soil_type)

# The bucket's heaped capacity, for callers that do not pass one. It must
# agree with earthworks.gd's MAX_BUCKET_M3, and detailed_skin_smoke
# checks that it does.
#
# This was a preload of earthworks.gd so the figure could not drift. With
# that preload in and nothing else changed, a block parked seventy metres
# away fell through the soil heightfield onto bedrock about one run in
# three: 10 of 10 clean without it, 2 of 6 failing with it. Pulling the
# soil model into the art layer's load graph is not free, so the number
# is passed in or checked instead of imported.
const BUCKET_CAPACITY_M3 := 1.15

func update_bucket_fill(volume_m3: float, soil_type: String,
		capacity_m3: float = 0.0) -> void:
	if bucket_fill == null:
		return
	# Against the bucket's real capacity rather than a figure copied in
	# here: the two disagreed the moment the bucket grew, and a fill visual
	# that saturates at half a load is a bucket that looks full while the
	# machine knows it is not.
	var capacity: float = BUCKET_CAPACITY_M3
	if capacity_m3 > 0.0:
		capacity = capacity_m3
	var level := clampi(int(round(volume_m3 / capacity
		* float(FILL_STEPS))), 0, FILL_STEPS)
	if level == fill_step and soil_type == fill_material:
		return
	fill_step = level
	fill_material = soil_type
	bucket_fill.visible = level > 0
	if level == 0:
		return
	bucket_fill.mesh = _heap_mesh(level)
	bucket_fill.position = Vector3(0.0, 0.0, -0.44)
	bucket_fill.material_override = _soil_paint(soil_type)

func attach_trailer(unit: Node3D) -> void:
	trailer = unit
	trailer_root = _instantiate(TRAILER_GLB)
	if trailer_root == null:
		return
	var chassis := _find(trailer_root, "Chassis")
	var tray := _find(trailer_root, "Tray_Pivot")
	# Taken before the chassis is reparented; these move with it, and the
	# references stay good.
	var model_wheels := [_find(trailer_root, "Wheel_L"), _find(trailer_root, "Wheel_R")]
	_hide_primitive_art(trailer)
	_bind(chassis, trailer)
	# The trailer still rolled on the procedural tyres: they were never hidden,
	# and the modelled wheels were left rigid inside the chassis so they could
	# not turn. Move each modelled wheel onto the root the trailer already
	# rolls, which is built left first at -HALF_TRACK, matching Wheel_L.
	var spinners: Array = trailer.get("wheel_visuals")
	if spinners != null:
		for index in range(mini(model_wheels.size(), spinners.size())):
			_hide_all_meshes(spinners[index])
			var fitted := _bind_spinning(model_wheels[index], spinners[index])
			if fitted != null:
				wheel_art.append(fitted)
	var tray_body: Node3D = trailer.get("tray")
	if tray_body != null:
		_hide_primitive_art(tray_body)
		tray_art = _bind(tray, tray_body)
	else:
		tray_art = _bind(tray, trailer, Vector3(0.0, 0.725, 0.84))

# Bucket tooth tip in the bucket body's own frame: the real cutting edge the
# soil solver should use, rather than a radial point on the pivot circle.
func bucket_tip_local() -> Vector3:
	if bucket_tip == null or excavator == null:
		return Vector3.ZERO
	var tip: Vector3 = excavator.bucket.to_local(bucket_tip.global_position)
	if hitch_socket != null and hitch_socket.get_parent() is Node3D:
		var adapter := hitch_socket.get_parent() as Node3D
		tip -= excavator.bucket.to_local(hitch_socket.global_position) \
			- excavator.bucket.to_local(adapter.global_position)
	return tip

func advance_tracks(left_speed: float, right_speed: float, delta: float) -> void:
	track_phase[0] = fposmod(track_phase[0] + left_speed * delta, TRACK_LOOP)
	track_phase[1] = fposmod(track_phase[1] + right_speed * delta, TRACK_LOOP)
	_update_track_transforms()

# Rods and links are aimed on the RENDER tick, not the physics tick.
#
# A _physics_process callback sees body transforms as they were at the START
# of the step, so anything positioned from them is a step behind whatever is
# finally drawn. For a link spanning the arm and the bucket that shows up as
# the rod trailing its knuckle - measured at 8.8 mm while the bucket was
# curling at 120 Hz, and it scales with how far the bucket moves between
# frames, so on a loaded machine running at fifteen frames a second it is
# nearer 70 mm and reads exactly like a linkage that has come apart.
#
# Aiming them here instead uses the transforms the frame is about to draw.
func _process(_delta: float) -> void:
	_aim_cylinders()

func _physics_process(delta: float) -> void:
	if excavator == null or track_shoes.is_empty():
		return
	if cab != null:
		cab.commands = excavator.cab_commands
	# Shoe travel comes from the measured body point velocity, including the
	# differential yaw term, so the tracks reverse and pivot with real motion.
	var under: RigidBody3D = excavator.undercarriage
	var forward: Vector3 = -under.global_basis.z.normalized()
	for index in range(2):
		var side := -1.0 if index == 0 else 1.0
		var arm: Vector3 = under.global_basis * Vector3(side * TRACK_GAUGE_HALF, 0.23, 0)
		var velocity: Vector3 = under.linear_velocity + under.angular_velocity.cross(arm)
		track_phase[index] = fposmod(track_phase[index] + velocity.dot(forward) * delta, TRACK_LOOP)
	_update_track_transforms()

# The same grain and dirt for the farm machines. Without this the excavator
# is the only thing in the yard with any surface to it, and the tractor
# beside it reads as the toy the excavator used to be.
#
# Lighter than the digger: a tractor works the same ground but does not live
# with its running gear buried in it. The trailer gets more, because it does.
func finish_farm_machines(farm_tractor: Node3D, farm_trailer: Node3D) -> int:
	var finish := {}
	var touched := 0
	var jobs := [[farm_tractor, 0.22]]
	if farm_trailer != null:
		jobs.append([farm_trailer, 0.44])
		var tray: Node3D = farm_trailer.get("tray")
		if tray != null:
			jobs.append([tray, 0.52])
		# The tailgate is a body of its own hung off the tray, not a child of
		# it, so the pass walking the trailer's tree never reaches it. Left
		# out it is the one clean teal panel on a weathered trailer, which is
		# exactly where the eye goes. Dirtier than the tray, because it is the
		# end everything is tipped over.
		var gate: Node3D = farm_trailer.get("tailgate")
		if gate != null:
			jobs.append([gate, 0.60])
	for job in jobs:
		var body: Node3D = job[0]
		if is_instance_valid(body):
			touched += FINISH.apply(body, float(job[1]), finish)
	print("FARM_FINISH surfaces=", touched, " materials=", finish.size())
	return touched

func report() -> String:
	return "RIGGED_ART parts=%d missing=%d shoes=%d cylinders=%d" % [
		bound_parts, missing_parts.size(), SHOES_PER_SIDE * 2, cylinders.size()]
