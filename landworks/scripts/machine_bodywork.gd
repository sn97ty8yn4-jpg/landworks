# Engine grille and counterweight shoulder for the KX080-3 upper.
#
# Both come from the concept art, and both are SHAPE rather than paint. The
# painting carries a deep square block of louvres on the flank of the engine
# cover, and a counterweight that reads as a heavy rounded casting wrapping
# the back of the house. The model has a few fine slots and a thin bumper
# strip, which is why its back end looks light beside the painting.
#
# WHERE the body surface actually is gets sampled off the model. The first
# version of this file placed both parts off the BOUNDING BOX of the
# housing, which is not a surface: the housing is rounded, so at the back
# the real skin sits a long way inboard of the box. The louvres hung off the
# flank like a bolt-on cage and the counterweight became a black lens
# floating over the panel. Same lesson the hose runs already carry - measure
# the skin, never the box.
extends RefCounted

# The window on the flank the louvres sit in, and the height band the
# shoulder grows through. These are the only typed positions here.
# On the FLAT engine panel. Tank_Compartment measures x 0.24 to 1.06 and
# z -0.78 to 0.42, and that flat face is the only place on this flank a
# vent can sit square. The first placement, at z 0.52 to 1.00, was on the
# rounded rear corner of the house behind it, so the block overhung the
# curve instead of lying on a panel.
# Over the shallow louvres the model already has, rather than beside them:
# the forward half of this panel carries the Kubota decal, and a vent laid
# across lettering looks like a mistake whatever its geometry.
const GRILLE_Y := 1.17
const GRILLE_TOP := 1.43
# Kept clear of the seam at z 0.42 where Tank_Compartment meets
# Upper_Housing: the skin steps there, and the flatness check rightly
# refused a window straddling it.
const GRILLE_Z0 := -0.42
const GRILLE_Z1 := 0.06
const PROUD := 0.016
const SLATS := 8
# Shorter than the opening and pitched less steeply, so a slat stays inside
# its frame. At 0.055 deep and 26 degrees they stood out past the surround
# like a cattle grid bolted to the side.
const SLAT_DEPTH := 0.038
const SHOULDER_BOTTOM := 1.04
const SHOULDER_TOP := 1.30
const SHOULDER_STEPS := 14
const HALF_WIDTH := 1.05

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

# How far out the skin actually is within a window. Returns -INF when the
# window catches nothing, so a caller declines to build rather than hanging
# a part in mid air.
static func _skin_x(verts: PackedVector3Array, side: float, y0: float, y1: float,
		z0: float, z1: float) -> float:
	var best := -INF
	for v in verts:
		if v.x * side <= 0.0:
			continue
		if v.y >= y0 and v.y <= y1 and v.z >= z0 and v.z <= z1:
			best = maxf(best, absf(v.x))
	return best

# Is there continuous skin across the whole window on this side? A single
# max is not enough: taking the widest vertex anywhere in the window pushes
# the panel out to whatever the widest thing nearby happens to be - a step,
# a handrail - and the panel then hangs in space off the body edge, which is
# exactly how the first pair ended up floating. The window is split and
# every part of it has to have body behind it.
static func _covered(verts: PackedVector3Array, side: float) -> bool:
	# The sub-windows have to be bigger than the spacing between vertices,
	# or this measures how coarse the mesh is rather than whether there is
	# body behind the panel. Demanding a vertex inside every small window
	# rejected both flanks on a housing that plainly has sides.
	# It is not enough for there to be skin somewhere on this side: the skin
	# has to be FLAT across the window. The two flanks are not alike - one
	# carries the engine cover and the other steps inboard - and taking the
	# widest vertex anywhere in the window put a panel out at the widest
	# point of a stepped side, where most of it then hung in space. A side
	# whose skin wanders more than this is not a face to mount a vent on.
	# Empty sub-windows are IGNORED, not treated as missing body. This mesh
	# is sparse - a 0.12 by 0.15 window over a plain panel often contains no
	# vertex at all - so demanding one everywhere measured tessellation and
	# rejected a face that is provably flat at x 1.066 from z -0.44 to 0.04.
	# What matters is that the samples which do land agree with each other.
	var parts := 4
	var low := INF
	var high := -INF
	var found := 0
	for i in range(parts):
		var z0: float = lerpf(GRILLE_Z0, GRILLE_Z1, float(i) / float(parts)) - 0.04
		var z1: float = lerpf(GRILLE_Z0, GRILLE_Z1, float(i + 1) / float(parts)) + 0.04
		var at := _skin_x(verts, side, GRILLE_Y - 0.04, GRILLE_TOP + 0.04, z0, z1)
		if at == -INF:
			continue
		found += 1
		low = minf(low, at)
		high = maxf(high, at)
	return found >= 2 and high - low <= 0.10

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

# A recessed louvre block on one flank. The dark backing is what makes it an
# opening rather than slots painted on a door: without it the slats stand on
# body colour and the panel stays flat.
static func grille(upper: Node3D, side: float) -> int:
	var verts := _vertices(upper)
	if not _covered(verts, side):
		return 0
	var flank := _skin_x(verts, side, GRILLE_Y, GRILLE_TOP, GRILLE_Z0, GRILLE_Z1)
	if flank == -INF:
		return 0
	var dark := _steel(Color(0.045, 0.047, 0.050), 0.95)
	var slat := _steel(Color(0.17, 0.175, 0.18), 0.68)
	var frame := _steel(Color(0.13, 0.135, 0.14), 0.60)
	var height: float = GRILLE_TOP - GRILLE_Y
	var length: float = GRILLE_Z1 - GRILLE_Z0
	var mid_y: float = (GRILLE_Y + GRILLE_TOP) * 0.5
	var mid_z: float = (GRILLE_Z0 + GRILLE_Z1) * 0.5
	var face: float = side * (flank + PROUD)
	var built := 0
	_box(upper, Vector3(side * (flank - 0.03), mid_y, mid_z),
		Vector3(0.02, height, length), dark, "Grille_Back")
	built += 1
	for edge in [[Vector3(0.0, height * 0.5 + 0.022, 0.0), Vector3(0.045, 0.045, length + 0.09)],
			[Vector3(0.0, -height * 0.5 - 0.022, 0.0), Vector3(0.045, 0.045, length + 0.09)],
			[Vector3(0.0, 0.0, length * 0.5 + 0.022), Vector3(0.045, height + 0.09, 0.045)],
			[Vector3(0.0, 0.0, -length * 0.5 - 0.022), Vector3(0.045, height + 0.09, 0.045)]]:
		var at: Vector3 = edge[0]
		_box(upper, Vector3(face, mid_y + at.y, mid_z + at.z), edge[1], frame,
			"Grille_Frame%d" % built)
		built += 1
	# Pitched down, the way a real vent throws water off and daylight out.
	for i in range(SLATS):
		var t: float = (float(i) + 0.5) / float(SLATS)
		var y: float = lerpf(GRILLE_Y + 0.03, GRILLE_TOP - 0.03, t)
		var mesh := BoxMesh.new()
		mesh.size = Vector3(SLAT_DEPTH, 0.026, length - 0.10)
		var node := MeshInstance3D.new()
		node.name = "Grille_Slat%d" % i
		node.mesh = mesh
		node.position = Vector3(side * (flank - 0.004), y, mid_z)
		# About Z, not X. The blade is long in Z, so rotating it about X
		# tips it end over end and it reads as a diagonal bar across the
		# panel; about Z the face pitches down the way a louvre does while
		# the bar stays horizontal.
		node.rotation = Vector3(0.0, 0.0, deg_to_rad(-20.0 * side))
		node.material_override = slat
		upper.add_child(node)
		built += 1
	return built

# The counterweight shoulder, growing UPWARD from the bumper. It must not
# grow outward across the lamps - Lens_Red sits at y 0.92 to 0.99 - because
# burying them under a casting would be worse than leaving the back thin.
static func counterweight(upper: Node3D) -> int:
	var verts := _vertices(upper)
	# Three bands, each following the skin at ITS OWN height: the housing
	# tucks in as it rises, so one profile would stand off the body at the
	# top and sink into it at the bottom.
	var heights := [SHOULDER_BOTTOM, lerpf(SHOULDER_BOTTOM, SHOULDER_TOP, 0.55), SHOULDER_TOP]
	var bulge := [PROUD, PROUD + 0.030, PROUD - 0.010]
	var profiles: Array = []
	for y in heights:
		# A wide band, for the same reason the grille windows are wide: a
		# tight slice measures mesh density, not whether a body is there.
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
		profiles.append(band)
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
			normals.append(Vector3(x * 0.3, float(r) - 1.0, 1.0).normalized())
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
