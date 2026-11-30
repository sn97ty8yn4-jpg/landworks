# Counterweight shoulder for the KX080-3 upper.
#
# The concept art has the counterweight as a heavy rounded casting wrapping
# the back of the house, where the model had only a thin bumper strip, so
# its back end looked light beside the painting. This builds the missing
# mass.
#
# It is anchored to the skin, SAMPLED off the model. An earlier version of
# this file placed parts off the bounding box of the housing, which is not
# a surface: the housing is rounded, so at the back the real skin sits a
# long way inboard of the box, and the casting came out as a black lens
# floating over the panel.
#
# This file also carried a recessed engine louvre block, which is REMOVED.
# It was reported as completely in the wrong place and it was: the only
# face on that flank flat enough to mount a vent on is the one carrying the
# Kubota decal, which is not where the vent belongs. Finding the right home
# for it needs the model changed rather than geometry laid over the top,
# so there is nothing here pretending otherwise.
extends RefCounted

# The height band the shoulder grows through, and how far clear of the skin
# it stands. These are the only typed positions here; everything else is
# sampled.
const SHOULDER_BOTTOM := 1.04
const SHOULDER_TOP := 1.30
const SHOULDER_STEPS := 32
const SHOULDER_ROWS := 13
const HALF_WIDTH := 1.05
const PROUD := 0.016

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
					for point in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array):
						out.append(rel * point)
		for child in node.get_children():
			stack.append(child)
	return out

# The rear skin at a given height, across the machine width.
static func _rear_profile(verts: PackedVector3Array, y0: float, y1: float,
		steps: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var seen := PackedInt32Array()
	out.resize(steps + 1)
	seen.resize(steps + 1)
	for i in range(steps + 1):
		out[i] = -INF
		seen[i] = 0
	for v in verts:
		if v.y < y0 or v.y > y1:
			continue
		var t: float = (v.x + HALF_WIDTH) / (2.0 * HALF_WIDTH)
		if t < 0.0 or t > 1.0:
			continue
		var slot: int = clampi(int(round(t * float(steps))), 0, steps)
		out[slot] = maxf(out[slot], v.z)
		seen[slot] += 1
	# Empty bins are left EMPTY on purpose. Filling them from a neighbour
	# was the first attempt and it carried the band out to the full half
	# width even where the body had already ended, so the casting flared
	# into two flat tabs sticking out past the flanks. A bin with nothing
	# behind it gets no casting.
	return out

static func _smooth_profile(profile: PackedFloat32Array) -> PackedFloat32Array:
	# The source model is triangulated, so a raw max-vertex sample can change
	# abruptly from one bin to the next. A light three-point filter rounds the
	# overlay without pulling it away from the measured body.
	var smooth := profile.duplicate()
	for i in range(1, SHOULDER_STEPS):
		if profile[i - 1] == -INF or profile[i] == -INF or profile[i + 1] == -INF:
			continue
		if absf(profile[i - 1] - profile[i]) > 0.22 or absf(profile[i + 1] - profile[i]) > 0.22:
			continue
		smooth[i] = profile[i - 1] * 0.22 + profile[i] * 0.56 + profile[i + 1] * 0.22
	return smooth

static func _surface_normal(profiles: Array, heights: PackedFloat32Array,
		bulge: PackedFloat32Array,
		row: int, column: int) -> Vector3:
	var left := maxi(0, column - 1)
	var right := mini(SHOULDER_STEPS, column + 1)
	var low_row := maxi(0, row - 1)
	var high_row := mini(SHOULDER_ROWS - 1, row + 1)
	var centre_profile: PackedFloat32Array = profiles[row]
	if centre_profile[column] == -INF:
		return Vector3.BACK
	var left_z: float = centre_profile[left] + bulge[row] if centre_profile[left] != -INF else centre_profile[column] + bulge[row]
	var right_z: float = centre_profile[right] + bulge[row] if centre_profile[right] != -INF else centre_profile[column] + bulge[row]
	var lower_profile: PackedFloat32Array = profiles[low_row]
	var upper_profile: PackedFloat32Array = profiles[high_row]
	var lower_z: float = lower_profile[column] + bulge[low_row] if lower_profile[column] != -INF else centre_profile[column] + bulge[row]
	var upper_z: float = upper_profile[column] + bulge[high_row] if upper_profile[column] != -INF else centre_profile[column] + bulge[row]
	var dx := (float(right - left) * 2.0 * HALF_WIDTH) / float(SHOULDER_STEPS)
	var dy := maxf(heights[high_row] - heights[low_row], 0.0001)
	var dz_dx := (right_z - left_z) / maxf(dx, 0.0001)
	var dz_dy := (upper_z - lower_z) / dy
	return Vector3(-dz_dx, -dz_dy, 1.0).normalized()

static func _steel(shade: Color, rough: float) -> StandardMaterial3D:
	var made := StandardMaterial3D.new()
	made.resource_name = "Paint_Black"
	made.albedo_color = shade
	made.roughness = rough
	made.metallic = 0.0
	return made

static func _box(parent: Node3D, where: Vector3, size: Vector3,
		material: StandardMaterial3D, tag: String) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var node := MeshInstance3D.new()
	node.name = tag
	node.mesh = mesh
	node.position = where
	node.material_override = material
	parent.add_child(node)

# The counterweight shoulder, growing UPWARD from the bumper. It must not
# grow outward across the lamps - Lens_Red sits at y 0.92 to 0.99 - because
# burying them under a casting would be worse than leaving the back thin.
static func counterweight(upper: Node3D) -> int:
	var verts := _vertices(upper)
	# Each row follows the skin at its own height: the housing tucks in as it
	# rises, so one profile would stand off the body at the top and sink into
	# it at the bottom.
	var heights := PackedFloat32Array()
	var bulge := PackedFloat32Array()
	for row in range(SHOULDER_ROWS):
		var t := float(row) / float(SHOULDER_ROWS - 1)
		heights.append(lerpf(SHOULDER_BOTTOM, SHOULDER_TOP, t))
		# A soft cast crown, with enough stand-off at the centre to catch light.
		bulge.append(PROUD + 0.036 * sin(t * PI))
	var profiles: Array = []
	for y in heights:
		# A wide band: a tight slice measures how coarse the mesh is, not
		# whether there is a body behind the casting.
		var band := _rear_profile(verts, float(y) - 0.13, float(y) + 0.13, SHOULDER_STEPS)
		var filled := 0
		for i in range(SHOULDER_STEPS + 1):
			if band[i] != -INF:
				filled += 1
		if filled < SHOULDER_STEPS / 2:
			return 0
		# Trim the ends back past any STEP in the surface. A bin out near
		# the flank can catch a vertex belonging to something else - the
		# step, the track frame - whose z sits nowhere near the rear skin,
		# and the casting then flares into a flat tab pointing out past the
		# side of the machine. A jump this large between neighbours is a
		# different surface, not a curve.
		var middle: int = int(SHOULDER_STEPS / 2)
		for i in range(middle, 0, -1):
			if band[i - 1] == -INF or absf(band[i - 1] - band[i]) > 0.22:
				for k in range(i - 1, -1, -1):
					band[k] = -INF
				break
		for i in range(middle, SHOULDER_STEPS):
			if band[i + 1] == -INF or absf(band[i + 1] - band[i]) > 0.22:
				for k in range(i + 1, SHOULDER_STEPS + 1):
					band[k] = -INF
				break
		profiles.append(_smooth_profile(band))
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for r in range(heights.size()):
		var band: PackedFloat32Array = profiles[r]
		for i in range(SHOULDER_STEPS + 1):
			var x: float = lerpf(-HALF_WIDTH, HALF_WIDTH, float(i) / float(SHOULDER_STEPS))
			# An empty bin still needs a vertex to keep the indexing
			# regular, but it must be FINITE: no triangle references it,
			# and an infinity here would poison the bounding box of the
			# whole mesh and with it the culling.
			var z: float = (band[i] + float(bulge[r])) if band[i] != -INF else 0.0
			points.append(Vector3(x, float(heights[r]), z))
			normals.append(_surface_normal(profiles, heights, bulge, r, i))
	var stride: int = SHOULDER_STEPS + 1
	for r in range(heights.size() - 1):
		var low: PackedFloat32Array = profiles[r]
		var high: PackedFloat32Array = profiles[r + 1]
		for i in range(SHOULDER_STEPS):
			# Only where all four corners have real body behind them.
			if low[i] == -INF or low[i + 1] == -INF:
				continue
			if high[i] == -INF or high[i + 1] == -INF:
				continue
			var a0: int = r * stride + i
			var a1: int = r * stride + i + 1
			var b0: int = (r + 1) * stride + i
			var b1: int = (r + 1) * stride + i + 1
			indices.append_array([a0, b0, a1, a1, b0, b1])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var node := MeshInstance3D.new()
	node.name = "Counterweight_Shoulder"
	node.mesh = mesh
	var cast_iron := _steel(Color(0.085, 0.088, 0.092), 0.80)
	cast_iron.cull_mode = BaseMaterial3D.CULL_DISABLED
	node.material_override = cast_iron
	upper.add_child(node)
	return 1
