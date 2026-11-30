# Hydraulic hose runs along the boom and arm.
#
# The concept art carries a pair of fat hoses up the side of the boom, held
# off the steel on clips and sagging a little between them. The rigged model
# has the material for them - Rubber_Hose is already on the boom and on both
# cylinder barrels - but almost none of the geometry, which is a large part
# of why the arm reads as a clean CAD part next to the painting.
#
# The routes are MEASURED off the part, not typed in. Every visible mesh
# under the body is sampled, the vertices binned along the part's length,
# and the top-outer corner of each bin taken; the hose then follows that
# corner outboard by its own radius and a little clearance. Typed-in
# coordinates would have to be re-typed the moment the model is replaced,
# and would float in mid air the first time the boom's curve changed.
extends RefCounted

const SLICES := 16
const SIDES := 8
const RADIUS := 0.034
const CLEARANCE := 0.014
# How far below the top corner the run sits, and how much it bellies out
# between clips. Both in metres.
const DROP := 0.10
const SAG := 0.035
# Where the clips sit, as FRACTIONS of the run rather than fixed indices.
#
# These were [3, 8, 13], which assumes the spine is at least 14 points long.
# It is not fixed: _spine keeps only the bins that caught enough vertices,
# so its length varies with the part and with how finely the model happens
# to be tessellated there, and fit() accepts a spine as short as 3. Any run
# shorter than 14 points indexed off the end and took the whole dressing
# pass down with it.
const CLIP_FRACTIONS := [0.18, 0.5, 0.82]

static func _clip_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.resource_name = "Hose_Clamp_Steel"
	material.albedo_color = Color("#77766e")
	material.metallic = 0.38
	material.roughness = 0.55
	return material

static func _vertices(body: Node3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	var inverse: Transform3D = body.global_transform.affine_inverse()
	var stack: Array[Node] = [body]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is MeshInstance3D:
			var mesh_node := node as MeshInstance3D
			if mesh_node.mesh != null and mesh_node.visible:
				var rel: Transform3D = inverse * mesh_node.global_transform
				for surface in range(mesh_node.mesh.get_surface_count()):
					var arrays: Array = mesh_node.mesh.surface_get_arrays(surface)
					if arrays.is_empty():
						continue
					var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
					for point in points:
						out.append(rel * point)
		for child in node.get_children():
			stack.append(child)
	return out

# The top-outer corner of the part, sampled along its length. Returns points
# in body-local space, running from the pin end outward.
static func _spine(body: Node3D) -> Array[Vector3]:
	var verts := _vertices(body)
	var spine: Array[Vector3] = []
	if verts.size() < 16:
		return spine
	var near := INF
	var far := -INF
	for v in verts:
		near = minf(near, v.z)
		far = maxf(far, v.z)
	var span: float = far - near
	if span < 0.4:
		return spine
	var top := PackedFloat32Array()
	var wide := PackedFloat32Array()
	var seen := PackedInt32Array()
	top.resize(SLICES); wide.resize(SLICES); seen.resize(SLICES)
	for i in range(SLICES):
		top[i] = -INF; wide[i] = 0.0; seen[i] = 0
	for v in verts:
		var slot: int = clampi(int((v.z - near) / span * float(SLICES)), 0, SLICES - 1)
		top[slot] = maxf(top[slot], v.y)
		wide[slot] = maxf(wide[slot], absf(v.x))
		seen[slot] += 1
	for i in range(SLICES):
		if seen[i] < 4:
			continue
		var z: float = near + span * (float(i) + 0.5) / float(SLICES)
		# Belly between the clips: zero at the ends, deepest mid-run.
		var t: float = (float(i) + 0.5) / float(SLICES)
		# One belly, not three. At three the run zigzagged along the limb
		# instead of draping, which the clips made plain the moment they
		# marked where the path actually went.
		var belly: float = sin(t * PI) * SAG
		spine.append(Vector3(wide[i] + CLEARANCE + RADIUS, top[i] - DROP - belly, z))
	return _relax(spine)

# A hose is stiff: it does not reproduce every step in the steel it follows.
#
# The raw spine takes the highest and widest vertex in each slice, so wherever
# the limb changes section - a boss, a rib, the knuckle at either end - the
# path jumps, and the run came out as a row of sharp kinks rather than a line
# a fitter would route. Averaging each point against its neighbours keeps the
# ends pinned, where the hose really is anchored, and takes the corners off
# everything between them.
static func _relax(spine: Array[Vector3]) -> Array[Vector3]:
	if spine.size() < 3:
		return spine
	var smoothed := spine.duplicate()
	for sweep in range(3):
		var pass_result := smoothed.duplicate()
		for i in range(1, smoothed.size() - 1):
			pass_result[i] = (smoothed[i - 1] + smoothed[i] * 2.0
				+ smoothed[i + 1]) * 0.25
		smoothed = pass_result
	return smoothed

static func _tube(path: Array[Vector3], side: float, radius: float) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in range(path.size()):
		var centre := Vector3(path[i].x * side, path[i].y, path[i].z)
		var tangent: Vector3
		if i == 0:
			tangent = (path[1] - path[0])
		elif i == path.size() - 1:
			tangent = (path[i] - path[i - 1])
		else:
			tangent = (path[i + 1] - path[i - 1])
		tangent.x *= side
		if tangent.length() < 0.0001:
			tangent = Vector3(0, 0, 1)
		tangent = tangent.normalized()
		var reference := Vector3.UP
		if absf(tangent.dot(reference)) > 0.95:
			reference = Vector3.RIGHT
		var u: Vector3 = tangent.cross(reference).normalized()
		var v: Vector3 = u.cross(tangent).normalized()
		for s in range(SIDES):
			var a: float = TAU * float(s) / float(SIDES)
			var normal: Vector3 = (u * cos(a) + v * sin(a)).normalized()
			verts.append(centre + normal * radius)
			normals.append(normal)
	for i in range(path.size() - 1):
		for s in range(SIDES):
			var n: int = (s + 1) % SIDES
			var a0: int = i * SIDES + s
			var a1: int = i * SIDES + n
			var b0: int = (i + 1) * SIDES + s
			var b1: int = (i + 1) * SIDES + n
			# Wound for the chosen side so the tube is not inside out when
			# the run is mirrored to the other flank.
			if side > 0.0:
				indices.append_array([a0, b0, a1, a1, b0, b1])
			else:
				indices.append_array([a0, a1, b0, a1, b1, b0])
	if verts.is_empty():
		return null
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

# Reuses the model's OWN hose material where it has one, so the added runs
# shade exactly like the stubs already on the cylinder barrels instead of
# sitting next to them in a slightly different black.
static func _rubber(body: Node3D) -> StandardMaterial3D:
	var stack: Array[Node] = [body]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
			var mesh_node := node as MeshInstance3D
			for surface in range(mesh_node.mesh.get_surface_count()):
				var found: Material = mesh_node.mesh.surface_get_material(surface)
				if found is StandardMaterial3D and found.resource_name == "Rubber_Hose":
					return (found as StandardMaterial3D).duplicate()
		for child in node.get_children():
			stack.append(child)
	var made := StandardMaterial3D.new()
	made.resource_name = "Rubber_Hose"
	made.albedo_color = Color(0.09, 0.09, 0.10)
	made.roughness = 0.86
	made.metallic = 0.0
	return made

# Adds a pair of runs down one flank of `body`. Returns how many were built,
# so a caller can report it rather than assume it worked.
static func fit(body: Node3D, side: float) -> int:
	var spine := _spine(body)
	if spine.size() < 3:
		return 0
	var rubber := _rubber(body)
	var clamp_material := _clip_material()
	var built := 0
	var clips_built := 0
	# A fat pressure hose and a thinner return beside it.
	for pair in [[0.0, RADIUS], [2.2 * RADIUS, RADIUS * 0.78]]:
		var shifted: Array[Vector3] = []
		for point in spine:
			shifted.append(Vector3(point.x, point.y - float(pair[0]), point.z))
		var mesh: ArrayMesh = _tube(shifted, side, float(pair[1]))
		if mesh == null:
			continue
		var node := MeshInstance3D.new()
		node.name = "Hose_%d" % built
		node.mesh = mesh
		node.material_override = rubber
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		body.add_child(node)
		built += 1
		# Three narrow steel bands secure each hose to its run. Their positions
		# and tangent follow the sampled route, so the clips move with the limb.
		for fraction in CLIP_FRACTIONS:
			var clip_index: int = clampi(
				int(round(float(fraction) * float(shifted.size() - 1))),
				0, shifted.size() - 1)
			var previous: Vector3 = shifted[maxi(clip_index - 1, 0)]
			var following: Vector3 = shifted[mini(clip_index + 1, shifted.size() - 1)]
			var tangent := following - previous
			tangent.x *= side
			if tangent.length_squared() < 0.000001:
				tangent = Vector3.BACK
			else:
				tangent = tangent.normalized()
			var centre := shifted[clip_index]
			centre.x *= side
			var clamp_mesh := TorusMesh.new()
			clamp_mesh.inner_radius = float(pair[1]) + 0.0015
			clamp_mesh.outer_radius = float(pair[1]) + 0.005
			clamp_mesh.rings = 16
			clamp_mesh.ring_segments = 6
			var clamp_node := MeshInstance3D.new()
			clamp_node.name = "Hose_Clamp_%d_%d" % [built - 1, clip_index]
			clamp_node.mesh = clamp_mesh
			clamp_node.material_override = clamp_material
			clamp_node.position = centre
			clamp_node.quaternion = Quaternion(Vector3.UP, tangent)
			clamp_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			body.add_child(clamp_node)
			clips_built += 1
	print("MACHINE_HOSE_CLIPS body=", body.name, " count=", clips_built)
	return built
