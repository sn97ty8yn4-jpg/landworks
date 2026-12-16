# Interlocking site blocks: the catalogue, the geometry and the material.
#
# These are modelled on the big interlocking concrete blocks that get stacked
# into retaining walls and bunker bays on real sites - a stud grid on top, a
# matching socket grid underneath - which is the one piece of site kit that
# genuinely works the way a toy brick does, and the only version of it an
# eight-tonne excavator has any business lifting.
#
# EVERY dimension here is a multiple of one lattice pitch. That is not tidiness
# for its own sake: block_yard.gd snaps a placed block onto the lattice of the
# block under it, and a size that is not a whole number of studs can never land
# on that lattice, so it would look placed and refuse to interlock.
#
# These are lightweight hollow-core handling blocks, at 550 kg/m3. This keeps
# the largest at about 563 kg: heavy enough to settle and interlock, while
# remaining inside the simulated KX080's useful pickup range and the trailer's
# 1,000 kg payload rating. Solid concrete at the same outside dimensions would
# weigh about 2.5 tonnes and is outside this sandbox's lifting class.
extends RefCounted

const BODY = preload("res://landworks/scripts/block_body.gd")

# One stud, and one course of height. The whole kit is laid out on these.
const PITCH := 0.40
const COURSE := 0.40
const DENSITY := 550.0

# Stud and socket. The stud stands PROUD of the top face and the socket is
# recessed into the bottom face by the same amount, so two stacked blocks sit
# with their bodies flush and the stud occupies the socket - which is also why
# the collision box is the plain body size with no stud on it.
const STUD_RADIUS := 0.115
const STUD_RISE := 0.055
const SOCKET_RADIUS := 0.132

# name -> studs across x, courses high, studs across z, tint
const CATALOGUE := {
	"Block_Full": [4, 2, 2, Color("#7e7c76")],
	"Block_Half": [2, 2, 2, Color("#9c8e74")],
	"Block_Low": [4, 1, 2, Color("#6b7075")],
	"Block_Cube": [2, 1, 2, Color("#8d5f49")],
}

# How far the edges are knocked off. Every precast block has a draft on it,
# and without one the long face of a 1.6 m block is a single flat sheet with
# no edge to catch the light - on a renderer with no ambient occlusion and no
# reflections, that is the difference between a concrete block and a grey box.
const CHAMFER := 0.022
# The order the spawn key walks through.
const SERIES := ["Block_Full", "Block_Half", "Block_Low", "Block_Cube"]

static func size_of(kind: String) -> Vector3:
	var spec: Array = CATALOGUE[kind]
	return Vector3(float(spec[0]) * PITCH, float(spec[1]) * COURSE,
		float(spec[2]) * PITCH)

static func mass_of(kind: String) -> float:
	var s := size_of(kind)
	return s.x * s.y * s.z * DENSITY

static func studs_of(kind: String) -> Vector2i:
	var spec: Array = CATALOGUE[kind]
	return Vector2i(int(spec[0]), int(spec[2]))

# Precast concrete, weathered.
#
# The variation is in ALBEDO and the map is TRIPLANAR, for the two reasons that
# govern every surface in this project: the GL Compatibility renderer has no
# SSAO, no reflection probes and no screen-space reflection, so a roughness map
# modulates almost nothing and a metallic value only reads dark; and these
# meshes are procedural boxes and cylinders carrying no UVs at all, so an
# ordinary UV-mapped texture has nothing to sample against.
static func concrete(tint: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.resource_name = "Block_Precast_Concrete"
	# The ramp below runs from 0.76 to 1.0 and multiplies this, so the base
	# is lifted to land back on the intended tint once modulated.
	mat.albedo_color = tint.lightened(0.10)
	mat.roughness = 0.90
	mat.metallic = 0.0
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 1.5
	noise.fractal_octaves = 3
	var tex := NoiseTexture2D.new()
	tex.width = 128
	tex.height = 128
	tex.seamless = true
	tex.noise = noise
	# Grey, not coloured: the ramp modulates the tint rather than replacing
	# it, so one material recipe serves every colour in the catalogue.
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.68, 0.68, 0.68))
	ramp.set_color(1, Color(1.0, 1.0, 1.0))
	tex.color_ramp = ramp
	mat.albedo_texture = tex
	mat.uv1_triplanar = true
	# Blotches a couple of hundred millimetres across, not fine speckle. At a
	# tighter scale the variation averaged out to flat grey at any distance
	# you would actually look at a block from.
	mat.uv1_scale = Vector3(0.5, 0.5, 0.5)
	return mat

# A box with its edges knocked off, built as one mesh.
#
# Each of the six faces is inset by the chamfer, the twelve edges between them
# are bevel quads and the eight corners are triangles. Winding is settled by
# the geometry rather than by hand: the shape is convex and centred on its own
# origin, so a polygon whose normal points away from the centre is facing out,
# and one that does not is reversed. Getting that wrong by hand on 26 polygons
# is a long afternoon of hunting for the faces that vanished.
static func _chamfer_point(corner: Vector3, axis: int, h: Vector3,
		c: float) -> Vector3:
	var point := Vector3(corner.x * (h.x - c), corner.y * (h.y - c),
		corner.z * (h.z - c))
	point[axis] = corner[axis] * h[axis]
	return point

static func chamfered_box(size: Vector3, chamfer: float) -> ArrayMesh:
	var h: Vector3 = size * 0.5
	var c: float = minf(chamfer, minf(h.x, minf(h.y, h.z)) * 0.5)
	var polygons: Array = []

	# Six faces, inset by the chamfer.
	for axis in range(3):
		var across := (axis + 1) % 3
		var along := (axis + 2) % 3
		for face_sign in [-1.0, 1.0]:
			var quad: Array = []
			for ring in [[-1.0, -1.0], [1.0, -1.0], [1.0, 1.0], [-1.0, 1.0]]:
				var corner := Vector3.ZERO
				corner[axis] = face_sign
				corner[across] = float(ring[0])
				corner[along] = float(ring[1])
				quad.append(_chamfer_point(corner, axis, h, c))
			polygons.append(quad)

	# Twelve edge bevels, one for each pair of faces that meet.
	for first in range(3):
		for second in range(first + 1, 3):
			var free: int = 3 - first - second
			for sign_a in [-1.0, 1.0]:
				for sign_b in [-1.0, 1.0]:
					var quad: Array = []
					for run in [[-1.0, first], [1.0, first], [1.0, second],
							[-1.0, second]]:
						var corner := Vector3.ZERO
						corner[first] = sign_a
						corner[second] = sign_b
						corner[free] = float(run[0])
						quad.append(_chamfer_point(corner, int(run[1]), h, c))
					polygons.append(quad)

	# Eight corner triangles.
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var corner := Vector3(sx, sy, sz)
				polygons.append([
					_chamfer_point(corner, 0, h, c),
					_chamfer_point(corner, 1, h, c),
					_chamfer_point(corner, 2, h, c)])

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	for polygon in polygons:
		var points: Array = polygon
		var middle := Vector3.ZERO
		for point in points:
			middle += point
		middle /= float(points.size())
		var turn: Vector3 = (points[1] - points[0]).cross(
			points[2] - points[0])
		if turn.length_squared() < 1e-12:
			continue
		turn = turn.normalized()
		# Godot takes a triangle as front-facing when its vertices read
		# CLOCKWISE from the front, and the right-hand-rule normal of a
		# clockwise triangle points AWAY from the viewer - so a front face
		# wants its cross product pointing INWARD, back towards the centre of
		# the block, while the shading normal it carries points outward. Doing
		# this the intuitive way round built every block inside out: the near
		# faces were culled and you looked straight through to the sockets on
		# the far side.
		var outward: Vector3 = turn if turn.dot(middle) > 0.0 else -turn
		if turn.dot(middle) > 0.0:
			points = points.duplicate()
			points.reverse()
		var normal := outward
		for i in range(1, points.size() - 1):
			for point in [points[0], points[i], points[i + 1]]:
				verts.append(point)
				normals.append(normal)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

# The recess reads as a darker disc. With no ambient occlusion on this
# renderer, a darker albedo IS the shadow in a socket - there is nothing else
# available to make a hole look like a hole.
static func _socket_paint(tint: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.resource_name = "Block_Socket_Shade"
	mat.albedo_color = tint.darkened(0.52)
	mat.roughness = 0.94
	mat.metallic = 0.0
	return mat

# Meshes and materials are shared between blocks of the same kind and colour.
#
# Without this, every block built its own chamfered shell, its own stud and
# socket cylinders and - the expensive one - its own 128x128 noise texture,
# generated on a worker thread. Nine blocks at startup meant nine identical
# textures and nine identical materials, and the spawn key added another with
# every press.
static var _shell_cache: Dictionary = {}
static var _paint_cache: Dictionary = {}
static var _stud_mesh: CylinderMesh = null
static var _socket_mesh: CylinderMesh = null

static func _shell_for(kind: String) -> ArrayMesh:
	if not _shell_cache.has(kind):
		_shell_cache[kind] = chamfered_box(size_of(kind), CHAMFER)
	return _shell_cache[kind]

static func _paint_for(tint: Color, socket: bool) -> StandardMaterial3D:
	var key := "%s|%s" % [tint.to_html(false), socket]
	if not _paint_cache.has(key):
		_paint_cache[key] = _socket_paint(tint) if socket else concrete(tint)
	return _paint_cache[key]

static func _stud_for() -> CylinderMesh:
	if _stud_mesh == null:
		_stud_mesh = CylinderMesh.new()
		_stud_mesh.top_radius = STUD_RADIUS
		_stud_mesh.bottom_radius = STUD_RADIUS
		_stud_mesh.height = STUD_RISE
		_stud_mesh.radial_segments = 14
	return _stud_mesh

static func _socket_for() -> CylinderMesh:
	if _socket_mesh == null:
		_socket_mesh = CylinderMesh.new()
		_socket_mesh.top_radius = SOCKET_RADIUS
		_socket_mesh.bottom_radius = SOCKET_RADIUS
		# A shallow disc just inside the bottom face rather than a bored hole.
		# A real bore would need the shell rebuilt with the cavities cut out
		# of it, and nothing can see into a socket on a block that is sitting
		# on the ground or stacked on another one.
		_socket_mesh.height = 0.012
		_socket_mesh.radial_segments = 14
	return _socket_mesh

static func _piece(parent: Node3D, mesh: Mesh, at: Vector3,
		material: Material, tag: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = tag
	node.mesh = mesh
	node.position = at
	node.material_override = material
	parent.add_child(node)
	return node

# Builds the visible block on `parent`. Returns how many pieces it made, so a
# caller can report a real number instead of assuming the studs appeared.
static func dress(parent: Node3D, kind: String,
		tint_override := Color.TRANSPARENT) -> int:
	var spec: Array = CATALOGUE[kind]
	var tint: Color = tint_override if tint_override.a > 0.0 else spec[3]
	var size := size_of(kind)
	var grid := studs_of(kind)
	var pieces := 0

	# One mesh per block, not one per stud.
	#
	# Each block used to be a MeshInstance3D for the shell plus one for every
	# stud and every socket - seventeen nodes for a 4x2 block. At nine blocks
	# that was about a hundred and fifty draws and did not matter. The bay
	# holds a hundred and nine now, which is well over a thousand instances
	# for the blocks alone, and the measured frame carries nearly seven
	# thousand draw calls.
	#
	# The shell and the studs share the concrete paint, so they merge into one
	# surface. The sockets are a darker paint and become a second surface on
	# the same mesh. Two draws a block instead of seventeen, and no change to
	# what any of it looks like.
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	_merge_into(verts, normals, indices, _shell_for(kind).surface_get_arrays(0),
		Vector3.ZERO)

	var socket_verts := PackedVector3Array()
	var socket_normals := PackedVector3Array()
	var socket_indices := PackedInt32Array()
	var stud_arrays: Array = _stud_for().get_mesh_arrays()
	var socket_arrays: Array = _socket_for().get_mesh_arrays()

	for ix in range(grid.x):
		for iz in range(grid.y):
			var x: float = -size.x * 0.5 + (float(ix) + 0.5) * PITCH
			var z: float = -size.z * 0.5 + (float(iz) + 0.5) * PITCH
			_merge_into(verts, normals, indices, stud_arrays,
				Vector3(x, size.y * 0.5 + STUD_RISE * 0.5 - 0.004, z))
			_merge_into(socket_verts, socket_normals, socket_indices,
				socket_arrays, Vector3(x, -size.y * 0.5 + 0.007, z))
			pieces += 2

	var mesh := ArrayMesh.new()
	var body_surface: Array = []
	body_surface.resize(Mesh.ARRAY_MAX)
	body_surface[Mesh.ARRAY_VERTEX] = verts
	body_surface[Mesh.ARRAY_NORMAL] = normals
	body_surface[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, body_surface)
	mesh.surface_set_material(0, _paint_for(tint, false))
	if not socket_indices.is_empty():
		var socket_surface: Array = []
		socket_surface.resize(Mesh.ARRAY_MAX)
		socket_surface[Mesh.ARRAY_VERTEX] = socket_verts
		socket_surface[Mesh.ARRAY_NORMAL] = socket_normals
		socket_surface[Mesh.ARRAY_INDEX] = socket_indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, socket_surface)
		mesh.surface_set_material(1, _paint_for(tint, true))

	var node := MeshInstance3D.new()
	node.name = "Block_Body"
	node.mesh = mesh
	parent.add_child(node)
	pieces += 1
	return pieces

# Copies one mesh's vertices, normals and indices into the arrays being built,
# shifted by `at` and with the indices rebased.
static func _merge_into(verts: PackedVector3Array, normals: PackedVector3Array,
		indices: PackedInt32Array, source: Array, at: Vector3) -> void:
	if source.is_empty():
		return
	var base: int = verts.size()
	var points: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
	for point in points:
		verts.append(point + at)
	var source_normals = source[Mesh.ARRAY_NORMAL]
	if source_normals == null:
		for _n in range(points.size()):
			normals.append(Vector3.UP)
	else:
		for normal in (source_normals as PackedVector3Array):
			normals.append(normal)
	var source_indices = source[Mesh.ARRAY_INDEX]
	if source_indices == null:
		for i in range(points.size()):
			indices.append(base + i)
	else:
		for i in (source_indices as PackedInt32Array):
			indices.append(base + i)

# A finished block body, ready to add to a tree. Collision is ONE box of the
# nominal size.
#
# The studs are deliberately not in the collision shape. Studs are 115 mm
# features on bodies of up to 820 kg at 120 Hz, and asking the solver to
# resolve a few hundred of them is how a stack starts buzzing and walking
# across the yard. The interlock those studs represent is a real constraint
# made on placement instead - see block_yard.gd - which is both steadier and
# something that can be given a strength and broken on purpose.
static func build(kind: String, tint_override := Color.TRANSPARENT) -> RigidBody3D:
	var size := size_of(kind)
	var body: RigidBody3D = BODY.new()
	body.name = kind
	body.mass = mass_of(kind)
	# Settled blocks sleep. A finished wall is most of what is in the bay and
	# it is not doing anything; with the cap at 120 and every one of them
	# awake, a wall nobody is touching would cost as much as one being built.
	# The yard wakes a block when it snaps or cuts an interlock, and Jolt
	# wakes a sleeping body when something hits it or a joint on it changes.
	body.can_sleep = true
	body.continuous_cd = true
	# Contacts have to be reported for the block to know what load it is
	# carrying; that measurement is what the interlock fails on.
	body.contact_monitor = true
	body.max_contacts_reported = 8
	body.collision_layer = 1
	body.collision_mask = 3
	body.linear_damp = 0.04
	body.angular_damp = 0.14
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.name = "Block_Collider"
	col.shape = shape
	body.add_child(col)
	var phys := PhysicsMaterial.new()
	# Concrete on concrete. High enough that a stacked course does not creep
	# under its own weight, which matters because the first course of a wall
	# is held by friction alone and never by an interlock.
	phys.friction = 0.74
	phys.bounce = 0.0
	body.physics_material_override = phys
	body.set_meta("block_kind", kind)
	body.set_meta("block_size", size)
	# A single, visible recessed lifting insert gives the self-locating chain a
	# repeatable pick point without changing the block's collision envelope.
	var lift_point := Vector3(0.0, size.y * 0.5 + 0.045, 0.0)
	body.set_meta("coupler_points", [lift_point])
	dress(body, kind, tint_override)
	var insert := CylinderMesh.new()
	insert.top_radius = 0.082
	insert.bottom_radius = 0.082
	insert.height = 0.018
	insert.radial_segments = 20
	var insert_visual := MeshInstance3D.new()
	insert_visual.name = "Top_Lifting_Insert"
	insert_visual.mesh = insert
	insert_visual.position = Vector3(0.0, size.y * 0.5 + 0.008, 0.0)
	var insert_material := StandardMaterial3D.new()
	insert_material.resource_name = "Cast_In_Lifting_Insert"
	insert_material.albedo_color = Color("#4d5556")
	insert_material.metallic = 0.34
	insert_material.roughness = 0.62
	insert_visual.material_override = insert_material
	# Eight centimetres across: a pixel or two past 35 m, and too small to
	# throw a shadow anyone could see. Each was two draws per block, a
	# hundred blocks over.
	insert_visual.visibility_range_end = 35.0
	insert_visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(insert_visual)
	var eye := TorusMesh.new()
	eye.inner_radius = 0.043
	eye.outer_radius = 0.061
	eye.rings = 16
	eye.ring_segments = 8
	var eye_visual := MeshInstance3D.new()
	eye_visual.name = "Self_Locating_Lifting_Eye"
	eye_visual.mesh = eye
	eye_visual.position = lift_point
	eye_visual.material_override = insert_material
	eye_visual.visibility_range_end = 35.0
	eye_visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(eye_visual)
	return body
