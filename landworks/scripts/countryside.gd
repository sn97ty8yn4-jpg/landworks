# The countryside round the working yard: the Hunter Valley, NSW, as the
# concept paintings have it. Rolling paddocks of green and dry gold, gum
# trees standing alone and in stands, post-and-wire fences on star pickets
# with post-and-rail and steel gates nearer the house, granite outcrops on
# the rises, an iron shed with a rusting roof and its rainwater tank, a
# weatherboard homestead or two with a verandah and a jacaranda, a river
# with reeds and river gums down in the valley, and the ranges going blue
# behind it all.
#
# Two kinds of ground carry it.
#
#   INSIDE the world (the diggable heightfield), past the yard fences, the
#   paddocks roll (earthworks.landform_rise). What stands there - fences,
#   gates, the shed, the farm, the paddock gums and boulders - is SOLID: a
#   machine stops against a fence rather than driving through it. The
#   working yard is not touched; nothing stands on ground a test measures.
#
#   OUTSIDE it, a ring of country carries on from the edge of the
#   heightfield at the same height (same function, so there is no seam),
#   down to the river and up into the ranges. Out to DRIVE_HALF_M it is
#   real ground: a collider on the drawn surface itself, solid fences and
#   trees and sheds, gates that swing for a machine, and the river to wade.
#   It cannot be dug - the diggable world is the heightfield - and a
#   boundary fence closes it. Past that it is drawn only, sinking under
#   the painted panorama.
#
# Everything repeated - fence parts, trees, rocks, reeds - is a MultiMesh,
# so thousands of them cost a handful of draw calls.
extends Node3D

const EARTH = preload("res://landworks/scripts/earthworks.gd")
const SEED := 4417

# Paddock boundaries: fence lines in x (both sides, mirrored) and z. The
# first of each runs inside the world, as post-and-rail, and is solid; the
# rest are post-and-wire out in the ring.
# The yard's own fence is at 48 so the creek runs clear past it, outside.
const FENCE_X := [48.0, 105.0, 153.0, 201.0]
const FENCE_Z_SOUTH := [52.5, 96.5, 140.5, 184.5]
const FENCE_Z_NORTH := [-72.0, -116.0, -160.0, -204.0]
# Half a gateway: two 3.6 m gates meeting in the middle close it.
const GATE_HALF_M := 3.6
# A gate a machine can reach opens as one comes this close to it, takes
# GATE_SWING_S to swing, and shuts GATE_HOLD_S after the last has gone.
const GATE_REACH_M := 12.0
const GATE_SWING_S := 1.2
const GATE_HOLD_S := 3.0
# What a beast may not walk through is kept as lines on the ground, in cells.
const BARRIER_CELL_M := 10.0
const WATER = preload("res://landworks/scripts/water.gd")
const MODELS = preload("res://landworks/scripts/model_library.gd")
const GROUND_TEX = preload("res://landworks/scripts/ground_textures.gd")
# Where the creek runs on past the world, how deep it is in its bed.
const CREEK_FLOW_M := 0.18
const FENCE_HEIGHT_M := 1.3
# The modelled country stops here; past it the painted 360 panorama is the
# distance, as it was before the country was built. The ring's outer edge
# sinks under the backdrop's skirt (landscape_backdrop.gd), below the
# painted horizon, so no 3D ridge stands in front of the painting.
const RING_REACH_M := 320.0
const SINK_FROM_M := 185.0
const SINK_TO_M := 245.0
# The drivable country: |x| and |z| within this of the world's centre. Its
# ground is laid in DRIVE_STEP_M squares, drawn and solid alike, and a
# boundary fence runs round it with a wall just past it (DRIVE_WALL_M out)
# where the river goes through. Its corners are still short of the sink.
const DRIVE_HALF_M := 195.0
const DRIVE_STEP_M := 3.0
const DRIVE_WALL_M := 2.0
# The river: water level, and where its channel runs.
const RIVER_LEVEL := -1.0
const RIVER_HALF_M := 7.0
# How far it rises in full flood: out of its channel and over the low flats
# either side, to a quarter of a metre under the yard's grade. At the world's
# east and south edges the simulated water meets it at the same level
# (water.gd's river_stage), so the flood runs on into the world with no seam:
# it fills the low strip east of the creek and backs the creek up, so a long
# storm puts the creek over its banks. Raised to the yard's lip it drowned
# the whole yard on its own and cost the water three times the time.
const RIVER_FLOOD_RISE_M := 0.75
# Its sheet is drawn this wide, so in flood it spreads as far as the ground
# lets it; where the ground stands higher, the ground hides it.
const RIVER_SHEET_HALF_M := 45.0

var keep_clear: Array = []
# Shed bays a vehicle can be serviced in: [frame (bays open toward local -z,
# no scale), half extents, label]. Only sheds inside the drivable country.
var service_bays: Array = []
# The farm's working sheds are destructible timber sheds (2026-12-18). The
# site, its level pad and its service bay are made here; sandbox_world
# stands the shed on the pad (demolition_shed.gd), because its pieces are
# bodies the machines hit, the chain lifts and the site save keeps. Off,
# the drawn iron sheds stand instead.
var destructible_sheds := true
var timber_sheds: Array = []
const TIMBER_SHED_HALF := Vector2(6.4, 4.4)
# Inside the posts, in the shed's own frame: open front toward local -z.
const TIMBER_SHED_BAY := Vector3(5.6, 2.0, 3.6)
# The timber bridge (sandbox_world builds it) crosses the creek on this
# line, where the creek swings furthest west inside the world. A gravel road
# runs to it on the same line: from the yard through a gate in its side
# fence (x = 48), up to the bridge's west approach; from its east approach
# to the world's edge, and out as a lane into the country. Not over the
# bridge itself: its boards are the road there. Trees and reeds are kept
# off the line.
const BRIDGE_Z := -60.0
const BRIDGE_ROAD_FROM_X := 40.0
# The approaches' outer ends, from the creek's middle.
const BRIDGE_REACH_M := 8.5
var earth: Node3D
var solid: Node3D
var rng := RandomNumberGenerator.new()
var _materials := {}
var _unit_box := BoxMesh.new()
var _unit_cylinder := CylinderMesh.new()
var _fence_parts: Array = []
# Where supplied fence models go if there are any (see model_library.gd):
# posts [base, yaw, height, "post"/"picket"], rail bays [from, to] at the
# ground, gates [hinge base, direction].
var _posts: Array = []
var _bays: Array = []
var _gates: Array = []
# Every fence and shut gate as a line on the ground [a, b], which cattle do
# not cross (see fence_hit), indexed by BARRIER_CELL_M cell.
var barriers: Array = []
var _barrier_cells := {}
# The gates that swing (one entry a leaf; see _swing_gates), the machines
# that open them, and where the cattle are, so no gate shuts on one.
var swinging: Array = []
var machines: Array = []
var crowd: Array = []
# Wire fence pieces [from, to] at the ground, and the strainer posts that end
# each unbroken stretch of them [base, direction the brace leans].
var _spans: Array = []
var _strainers: Array = []
var _tree_turn := 0
var _trees := {"gum": [], "gum_far": [], "shrub": [], "jacaranda": [], "reeds": []}
var _rocks: Array = []
var _painted: Shader
var stats := {"buildings": 0, "fence_m": 0.0, "solid_fence_m": 0.0,
	"fence_parts": 0, "trees": 0, "solid_trees": 0, "rocks": 0, "colliders": 0,
	"gateways": 0, "gates": 0, "swinging_gates": 0}

# Where the earthworks node sits. Its grid and its landform are in its own
# frame; everything here is in the world's. Read from the node when built.
static var origin := Vector3(0, 0, -20.0)

static func grid_min() -> Vector2:
	return EARTH.GRID_MIN + Vector2(origin.x, origin.z)

static func grid_max() -> Vector2:
	var span := float(EARTH.N - 1) * EARTH.CELL
	return grid_min() + Vector2(span, span)

# The world's untouched rise at a world point.
static func rise(x: float, z: float) -> float:
	return EARTH.landform_rise(x - origin.x, z - origin.z)

# Whether a point is in the drivable country (the world included).
static func in_drive(x: float, z: float, margin := 0.0) -> bool:
	return absf(x) <= DRIVE_HALF_M - margin and absf(z) <= DRIVE_HALF_M - margin

static func in_grid(x: float, z: float) -> bool:
	var low := grid_min()
	var high := grid_max()
	return x >= low.x and x <= high.x and z >= low.y and z <= high.y

# How far a point lies outside the diggable world, in plan.
static func outside_m(x: float, z: float) -> float:
	var low := grid_min()
	var high := grid_max()
	var dx := maxf(maxf(low.x - x, x - high.x), 0.0)
	var dz := maxf(maxf(low.y - z, z - high.y), 0.0)
	return sqrt(dx * dx + dz * dz)

static func _smooth(edge0: float, edge1: float, v: float) -> float:
	var t := clampf((v - edge0) / (edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

# The river's centre line, east of the yard, meandering north-south.
static func river_x(z: float) -> float:
	return 120.0 + 14.0 * sin(z * 0.018) + 6.0 * sin(z * 0.047 + 1.0)

static func river_distance(x: float, z: float) -> float:
	return absf(x - river_x(z))

# The river as water a machine wades in (water.gd asks, out past its own
# grid): its level now, the top of it over a point or -INF where the ground
# stands above it, and its current.
static var river_now := RIVER_LEVEL
static var river_flood_now := 0.0
static func river_surface_at(x: float, z: float) -> float:
	if in_grid(x, z) or river_distance(x, z) > RIVER_SHEET_HALF_M:
		return -INF
	if outer_height(x, z) >= river_now - 0.02:
		return -INF
	return river_now

static func river_flow_at(x: float, z: float) -> Vector2:
	if river_surface_at(x, z) == -INF:
		return Vector2.ZERO
	var along := Vector2(river_x(z + 1.0) - river_x(z), 1.0).normalized()
	# Fastest mid-channel, slack over the drowned flats.
	var channel := 1.0 - _smooth(RIVER_HALF_M - 2.0, RIVER_HALF_M + 8.0, river_distance(x, z))
	return along * (0.25 + channel * (0.6 + 1.2 * river_flood_now))

# The country beyond the edge. At the edge it IS the world's own untouched
# ground; going out it rolls into low hills, dips to the river, and far out
# climbs into the ranges.
static func outer_height(x: float, z: float) -> float:
	var near := origin.y + EARTH.BASE_HEIGHT + rise(x, z)
	var away := outside_m(x, z)
	var hills := 3.5 + 3.0 * sin(x * 0.031 + 1.1) * cos(z * 0.027 + 0.3) \
		+ 1.5 * sin(x * 0.07 - z * 0.05)
	var h := near + _smooth(0.0, 55.0, away) * maxf(hills, 0.3)
	# Down under the skirt, which falls from 2.5 m below the world's edge to
	# 100 m below at 1730 m out.
	var skirt := -2.5 - away * (97.5 / 1730.0) - 0.6
	h = lerpf(h, skirt, _smooth(SINK_FROM_M, SINK_TO_M, away))
	# The river valley: a bed below the water, banks easing up either side.
	# It runs only out in the ring; the world's edge is 30 m short of it.
	# The creek's corridor keeps its own fall: the hills are taken out of
	# it, and upstream it climbs steadily into them instead of over their
	# rolls. At the world's edge both are nothing, so there is no seam.
	if away > 0.0:
		var lz := z - origin.z
		var cut: Vector2 = EARTH.creek_cut(x - origin.x, lz)
		if cut.y > 0.0:
			var climb := 0.035 * maxf(-50.0 - lz, 0.0)
			h = lerpf(h, near + climb, cut.y)
	var d := river_distance(x, z)
	if d < 45.0 and away > 0.0:
		h = lerpf(RIVER_LEVEL - 1.6, h, _smooth(RIVER_HALF_M - 1.0, 24.0, d))
	return h

# The ground at a point: the world's own surface where there is one.
func ground(x: float, z: float) -> float:
	if earth != null and in_grid(x, z):
		return earth.surface_height(Vector3(x, 0, z))
	return outer_height(x, z)

func _ready() -> void:
	if earth != null:
		origin = earth.global_position
	WATER.outer_surface = river_surface_at
	WATER.outer_flow = river_flow_at
	var started := Time.get_ticks_msec()
	rng.seed = SEED
	_unit_cylinder.top_radius = 0.5
	_unit_cylinder.bottom_radius = 0.5
	_unit_cylinder.height = 1.0
	_unit_cylinder.radial_segments = 12
	_unit_cylinder.rings = 1
	_painted = _painted_shader()
	solid = Node3D.new()
	solid.name = "CountrysideSolids"
	add_child(solid)
	_place_buildings()
	_plan_lanes()
	_country()
	_river()
	_fences()
	_edge_fence()
	_drive_bounds()
	# The drawn granite outcrops are gone with the other drawn props.
	_plant_trees()
	_commit_instances()
	print("LANDWORKS_COUNTRYSIDE buildings=", stats["buildings"],
		" fence_m=", int(stats["fence_m"]), " fence_parts=", stats["fence_parts"],
		" trees=", stats["trees"], " solid_trees=", stats["solid_trees"],
		" rocks=", stats["rocks"], " colliders=", stats["colliders"],
		" ms=", Time.get_ticks_msec() - started)

# ---------------------------------------------------------------- materials

func _painted_shader() -> Shader:
	var shader := Shader.new()
	# The same soft painted terminator as the ground, so the buildings and
	# trees sit in the same light. Colour comes from the material, or from
	# vertex and instance colour for the instanced and built meshes. Trees
	# sway from the crown, never at the root.
	shader.code = """
shader_type spatial;
render_mode specular_disabled, cull_disabled;
uniform vec4 tint : source_color = vec4(1.0);
uniform float use_vertex = 0.0;
uniform float sway = 0.0;
varying vec3 painted_at;
float hash21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}
void vertex() {
	if (sway > 0.0) {
		vec3 root = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
		float above = max(VERTEX.y - 1.2, 0.0);
		float wave = sin(TIME * 0.9 + root.x * 0.31 + root.z * 0.23) * 0.6
			+ sin(TIME * 2.1 + root.x * 0.7) * 0.25;
		VERTEX.x += above * above * sway * wave * 0.012;
		VERTEX.z += above * above * sway * cos(TIME * 0.7 + root.z * 0.4) * 0.006;
	}
	painted_at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec3 base = mix(tint.rgb, COLOR.rgb * tint.rgb, use_vertex);
	float dab = vnoise(painted_at.xz * 2.6 + painted_at.y * 1.7);
	float wash = vnoise(painted_at.xz * 0.21 + vec2(painted_at.y * 0.3));
	ALBEDO = base * (0.90 + 0.10 * dab + 0.06 * wash);
	// Drawn two-sided; a back face keeps the normal the mesh supplied.
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
	ROUGHNESS = 1.0;
}
void light() {
	float facing = dot(NORMAL, LIGHT);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * smoothstep(-0.05, 0.45, facing) / PI;
}
"""
	return shader

func _mat(colour: Color, vertex := false, sway := 0.0) -> ShaderMaterial:
	var key := "%s_%s_%.2f" % [colour.to_html(), vertex, sway]
	if _materials.has(key):
		return _materials[key]
	var m := ShaderMaterial.new()
	m.shader = _painted
	m.set_shader_parameter("tint", colour)
	m.set_shader_parameter("use_vertex", 1.0 if vertex else 0.0)
	m.set_shader_parameter("sway", sway)
	_materials[key] = m
	return m

# ------------------------------------------------------------------ helpers

func _box(parent: Node3D, size: Vector3, at: Vector3, colour: Color,
		spin := Vector3.ZERO) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = _unit_box
	node.material_override = _mat(colour)
	node.position = at
	node.rotation = spin
	node.scale = size
	parent.add_child(node)
	return node

# A cylinder standing on y, or lying along x or z.
func _drum(parent: Node3D, radius: float, length: float, at: Vector3,
		colour: Color, lying := "") -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = _unit_cylinder
	node.material_override = _mat(colour)
	node.position = at
	if lying == "x":
		node.rotation.z = PI * 0.5
	elif lying == "z":
		node.rotation.x = PI * 0.5
	node.scale = Vector3(radius * 2.0, length, radius * 2.0)
	parent.add_child(node)
	return node

# A triangular gable end, in the building's own frame: base on y = base_y,
# spanning z from -half to +half, apex at base_y + rise, at x.
func _gable(parent: Node3D, x: float, half: float, base_y: float, rise_m: float,
		thick: float, colour: Color) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a := Vector3(0, base_y, -half)
	var b := Vector3(0, base_y, half)
	var c := Vector3(0, base_y + rise_m, 0)
	for side in [-1.0, 1.0]:
		var o := Vector3(side * thick * 0.5, 0, 0)
		st.set_normal(Vector3(side, 0, 0))
		st.add_vertex(a + o); st.add_vertex(c + o); st.add_vertex(b + o)
	var node := MeshInstance3D.new()
	node.mesh = st.commit()
	node.material_override = _mat(colour)
	node.position.x = x
	parent.add_child(node)

# Each collider is a small static body of its own, so none of them has a
# bounding box reaching into the yard.
func _hold(shape: CollisionShape3D) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.transform = shape.transform
	shape.transform = Transform3D.IDENTITY
	body.add_child(shape)
	solid.add_child(body)

# A collider for something that stands in the drivable country. Past it
# there is nothing to collide with, so nothing is made.
func _solid_box(size: Vector3, xform: Transform3D, anywhere := false) -> void:
	if not anywhere and not in_drive(xform.origin.x, xform.origin.z):
		return
	var shape := BoxShape3D.new()
	shape.size = size
	var c := CollisionShape3D.new()
	c.shape = shape
	c.transform = xform
	_hold(c)
	stats["colliders"] += 1

# Somewhere level to build: the highest ground under the footprint, with a
# slab or stumps down to the lowest so nothing hangs over a slope.
func _site(name: String, x: float, z: float, yaw: float, half: Vector2) -> Node3D:
	var low := INF
	var high := -INF
	var basis := Basis(Vector3.UP, yaw)
	for u in [-1.0, 0.0, 1.0]:
		for v in [-1.0, 0.0, 1.0]:
			var p: Vector3 = basis * Vector3(u * half.x, 0, v * half.y)
			var h := ground(x + p.x, z + p.z)
			low = minf(low, h)
			high = maxf(high, h)
	var node := Node3D.new()
	node.name = name
	node.position = Vector3(x, high + 0.04, z)
	node.rotation.y = yaw
	add_child(node)
	var plinth := (high - low) + 0.45
	_slab(node, Vector2(half.x + 0.1, half.y + 0.1), plinth, Color("#a39b8c"))
	keep_clear.append([Vector2(x, z), half.length() + 2.5])
	stats["buildings"] += 1
	return node

# The concrete a building stands on: its top 60 mm over the site's origin,
# its foot `depth` below that, and its sides battered out so the foot is
# wider than the top. It used to be a drawn box only, standing up to half
# a metre proud of the lower ground with nothing solid in it, so a vehicle's
# wheels went through it to the ground underneath (2026-12-17, asked for:
# "the shed slab is currently not supporting and can be driven through").
# Now what is drawn is what is solid, and the battered edge is a ramp up
# onto it from any side - about 1 in 2.5 where it stands proud.
func _slab(node: Node3D, top_half: Vector2, depth: float, colour: Color) -> void:
	var top := 0.06
	var foot := top - depth
	var spread := depth * 2.5
	var t := [Vector3(-top_half.x, top, -top_half.y), Vector3(top_half.x, top, -top_half.y),
		Vector3(top_half.x, top, top_half.y), Vector3(-top_half.x, top, top_half.y)]
	var b := [Vector3(-top_half.x - spread, foot, -top_half.y - spread),
		Vector3(top_half.x + spread, foot, -top_half.y - spread),
		Vector3(top_half.x + spread, foot, top_half.y + spread),
		Vector3(-top_half.x - spread, foot, top_half.y + spread)]
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	# Clockwise seen from above, Godot's front face; the sides below are
	# wound the same way against their outward normals.
	for tri in [[t[0], t[1], t[2]], [t[0], t[2], t[3]]]:
		for v in tri:
			verts.append(v)
			normals.append(Vector3.UP)
	for k in 4:
		var a: Vector3 = t[k]
		var c: Vector3 = t[(k + 1) % 4]
		var d: Vector3 = b[(k + 1) % 4]
		var e: Vector3 = b[k]
		var n := (d - a).cross(c - a).normalized()
		if n.y < 0.0:
			n = -n
		for pair in [[c, d], [d, e]]:
			var p1: Vector3 = pair[0]
			var p2: Vector3 = pair[1]
			# Wound to face out and up, the same way as the top.
			if (p1 - a).cross(p2 - a).dot(n) > 0.0:
				var swap := p1
				p1 = p2
				p2 = swap
			for v in [a, p1, p2]:
				verts.append(v)
				normals.append(n)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var draw := MeshInstance3D.new()
	draw.name = "Slab"
	draw.mesh = mesh
	draw.material_override = _mat(colour)
	node.add_child(draw)
	var origin_world := node.global_position
	if not in_drive(origin_world.x, origin_world.z):
		return
	var hull := ConvexPolygonShape3D.new()
	hull.points = PackedVector3Array(t + b)
	var c := CollisionShape3D.new()
	c.shape = hull
	c.transform = node.global_transform
	_hold(c)
	stats["colliders"] += 1

# How far a point is from the creek's centre line, and how far it is from
# the creek's edge (negative inside it).
static func creek_offset(x: float, z: float) -> float:
	return EARTH.creek_offset(x - origin.x, z - origin.z)

static func creek_clearance(x: float, z: float) -> float:
	return creek_offset(x, z) - EARTH.creek_half_width(z - origin.z)

func _cleared(x: float, z: float, margin := 0.0) -> bool:
	if creek_clearance(x, z) < margin + 1.0:
		return false
	for spot in keep_clear:
		if Vector2(x, z).distance_to(spot[0]) < float(spot[1]) + margin:
			return false
	return true

# --------------------------------------------------------------- buildings

const GALV := [Color("#a9b0b0"), Color("#9aa2a3"), Color("#b7bdbc"), Color("#a3a9a6")]
const RUST := [Color("#a5582f"), Color("#b8683b"), Color("#8f4a2a"), Color("#9c6240")]

# Corrugated iron on a two-slope roof, ridge along x. Rust comes in drifts
# across the sheets, not sheet by sheet at random, the way an old roof goes.
func _iron_roof(parent: Node3D, width: float, depth: float, eave_y: float,
		rise_m: float, overhang: float, rust: float, paint := Color(0, 0, 0, 0)) -> void:
	var half := depth * 0.5 + overhang
	var run := Vector2(half, rise_m + overhang * rise_m / (depth * 0.5))
	var slope := run.length()
	var pitch := atan2(run.y, run.x)
	var ridge_y := eave_y + rise_m
	var span := width + overhang * 2.0
	for side in [-1.0, 1.0]:
		var face := Node3D.new()
		face.position = Vector3(0, ridge_y, 0)
		face.rotation.x = pitch * side
		parent.add_child(face)
		var down := Vector3(0, 0, side)
		var sheet: Color = paint if paint.a > 0.0 else Color("#8d8f88")
		_box(face, Vector3(span, 0.04, slope), down * slope * 0.5, sheet.darkened(0.15))
		var ribs := int(span / 0.2)
		for k in range(ribs):
			var x := -span * 0.5 + 0.1 + float(k) * 0.2
			var drift := 0.5 + 0.5 * sin(float(k) * 0.29 + side * 1.7) * sin(float(k) * 0.083 + 0.4)
			var c: Color
			if paint.a > 0.0:
				c = paint.lightened(0.06 if k % 2 == 0 else 0.0)
				if drift * rust > 0.35 and rng.randf() < 0.5:
					c = c.lerp(RUST[rng.randi() % RUST.size()], 0.45)
			elif drift < rust or rng.randf() < rust * 0.25:
				c = RUST[rng.randi() % RUST.size()]
			else:
				c = GALV[rng.randi() % GALV.size()]
			_box(face, Vector3(0.09, 0.035, slope), down * slope * 0.5 + Vector3(x, 0.03, 0), c)
	_box(parent, Vector3(span + 0.04, 0.08, 0.34), Vector3(0, ridge_y + 0.05, 0), GALV[0].darkened(0.1))

# A corrugated-iron wall panel, ribs running up, in the building's frame.
func _iron_wall(parent: Node3D, length: float, height: float, centre: Vector3,
		along_x: bool, rust: float) -> void:
	var size := Vector3(length, height, 0.05) if along_x else Vector3(0.05, height, length)
	_box(parent, size, centre, Color("#959b9a"))
	var ribs := int(length / 0.28)
	for k in range(ribs):
		var t := -length * 0.5 + 0.14 + float(k) * 0.28
		var c: Color = GALV[rng.randi() % GALV.size()]
		if rng.randf() < rust * 0.6:
			c = c.lerp(RUST[rng.randi() % RUST.size()], 0.5)
		var at := centre + (Vector3(t, 0, 0) if along_x else Vector3(0, 0, t))
		var rib := Vector3(0.07, height, 0.08) if along_x else Vector3(0.08, height, 0.07)
		_box(parent, rib, at, c)

func _steel_drum(parent: Node3D, at: Vector3, colour: Color) -> void:
	_drum(parent, 0.29, 0.88, at + Vector3(0, 0.44, 0), colour)
	for y in [0.3, 0.6]:
		_drum(parent, 0.295, 0.03, at + Vector3(0, y, 0), colour.darkened(0.25))

func _round_bale(parent: Node3D, at: Vector3, lying := "z") -> void:
	_drum(parent, 0.74, 1.25, at, Color("#cdb36a").darkened(rng.randf_range(0.0, 0.12)), lying)

# A corrugated rainwater tank on a timber stand, roof and all.
func tank(parent: Node3D, at: Vector3, radius := 1.4, height := 2.3, stand := 0.7) -> void:
	# The supplied corrugated rain tank, when there is one.
	var supplied := MODELS.variants("rain_tank")
	if not supplied.is_empty():
		var model := MODELS.instance(supplied[0])
		if model != null:
			model.name = "RainTank"
			model.position = at
			parent.add_child(model)
			return
	for px in [-radius * 0.75, radius * 0.75]:
		for pz in [-radius * 0.75, radius * 0.75]:
			_box(parent, Vector3(0.16, stand, 0.16), at + Vector3(px, stand * 0.5, pz), Color("#7a6a55"))
	_box(parent, Vector3(radius * 2.1, 0.1, radius * 2.1), at + Vector3(0, stand + 0.05, 0), Color("#6e5a44"))
	_drum(parent, radius, height, at + Vector3(0, stand + 0.1 + height * 0.5, 0), Color("#a4acab"))
	for k in range(int(height / 0.15)):
		_drum(parent, radius + 0.02, 0.035, at + Vector3(0, stand + 0.17 + k * 0.15, 0), Color("#878f8e"))
	var roof := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.1
	cone.bottom_radius = radius + 0.08
	cone.height = 0.45
	roof.mesh = cone
	roof.material_override = _mat(Color("#8f9796"))
	roof.position = at + Vector3(0, stand + 0.1 + height + 0.22, 0)
	parent.add_child(roof)

# The iron shed of the paintings: galvanised walls gone dull, a rusting
# roof, an open bay with hay and drums in it, its tank at the back. Front
# faces local -z.
func iron_shed(x: float, z: float, yaw: float, size := 1.0, label := "FarmShed") -> Node3D:
	if destructible_sheds:
		var site := _site(label, x, z, yaw, TIMBER_SHED_HALF)
		timber_sheds.append(site)
		if in_drive(x, z):
			service_bays.append([site.global_transform, TIMBER_SHED_BAY, label])
		return site
	var supplied := shed_precinct(x, z, yaw, size, label)
	if supplied != null:
		return supplied
	var w := 7.2 * size
	var d := 4.8 * size
	var wall_h := 3.0 * size
	var s := _site(label, x, z, yaw, Vector2(w * 0.5, d * 0.5))
	_box(s, Vector3(w + 0.2, 0.1, d + 0.2), Vector3(0, 0.05, 0), Color("#b3ab9b"))
	for px in [-w * 0.5, -w / 6.0, w / 6.0, w * 0.5]:
		for pz in [-d * 0.5, d * 0.5]:
			_box(s, Vector3(0.12, wall_h, 0.12), Vector3(px, wall_h * 0.5 + 0.1, pz), Color("#7d7466"))
	_iron_wall(s, w, wall_h, Vector3(0, wall_h * 0.5 + 0.1, d * 0.5), true, 0.25)
	for side in [-1.0, 1.0]:
		_iron_wall(s, d, wall_h, Vector3(side * w * 0.5, wall_h * 0.5 + 0.1, 0), false, 0.2)
		_gable(s, side * w * 0.5, d * 0.5, wall_h + 0.1, 1.0 * size, 0.06, Color("#a0a7a6"))
	# The closed third of the front, with its sliding door on a rail.
	_iron_wall(s, w / 3.0, wall_h, Vector3(-w / 3.0, wall_h * 0.5 + 0.1, -d * 0.5), true, 0.3)
	_box(s, Vector3(w / 3.0 * 0.8, wall_h * 0.82, 0.06), Vector3(-w / 3.0 + 0.2, wall_h * 0.41 + 0.1, -d * 0.5 - 0.08), Color("#9aa09d"))
	_box(s, Vector3(w / 3.0 + 0.6, 0.06, 0.08), Vector3(-w / 3.0, wall_h * 0.86, -d * 0.5 - 0.1), Color("#5a5a55"))
	_box(s, Vector3(w * 0.67, 0.2, 0.14), Vector3(w / 6.0, wall_h + 0.02, -d * 0.5), Color("#7d7466"))
	# In the bay: dark at the back, a stack of rounds and square bales, drums.
	_box(s, Vector3(w * 0.64, wall_h - 0.2, 0.04), Vector3(w / 6.0, wall_h * 0.5, d * 0.5 - 0.1), Color("#4a453d"))
	_round_bale(s, Vector3(w * 0.32, 0.75, 0.9), "x")
	_round_bale(s, Vector3(w * 0.32, 2.17, 0.9), "x")
	for k in range(3):
		_box(s, Vector3(1.0, 0.45, 0.5), Vector3(-0.2 + k * 0.05, 0.33 + k * 0.45, 1.3), Color("#d2bd7a").darkened(k * 0.05))
	_steel_drum(s, Vector3(0.6, 0.1, -0.9), Color("#3f6f8f"))
	_steel_drum(s, Vector3(1.25, 0.1, -1.1), Color("#a8432e"))
	_iron_roof(s, w, d, wall_h + 0.1, 1.0 * size, 0.35, 0.55)
	tank(s, Vector3(w * 0.5 + 1.6, 0.0, d * 0.5 - 1.2), 1.25, 2.1, 0.6)
	_solid_box(Vector3(w + 0.3, wall_h + 1.1, d + 0.3), s.global_transform * Transform3D(Basis(), Vector3(0, (wall_h + 1.1) * 0.5, 0)))
	_solid_box(Vector3(2.8, 3.0, 2.8), s.global_transform * Transform3D(Basis(), Vector3(w * 0.5 + 1.6, 1.5, d * 0.5 - 1.2)))
	keep_clear[keep_clear.size() - 1][1] += 2.0
	return s

# The supplied shed precinct (assets/nature: shed, rain_tank, firewood,
# trough, grass_tuft), when it is there, in place of the drawn iron shed:
# a three-bay open-front shed, its tank on a stand, split firewood against
# the back, a concrete trough and a few tufts. Laid out as the pack lays
# them out, about the middle bay; the pack's open front faces its +z, ours
# local -z, so all of it turns half round. Solid as the pack makes it: the
# back and end walls, the bay posts, the tank, the wood - the bays stay open
# to drive into. Returns null when there is no shed model.
func shed_precinct(x: float, z: float, yaw: float, size := 1.0, label := "FarmShed") -> Node3D:
	var shed := MODELS.variants("shed")
	if shed.is_empty():
		return null
	var s := _site(label, x, z, yaw, Vector2(7.6 * size, 3.6 * size))
	var turn := Transform3D(Basis(Vector3.UP, PI).scaled(Vector3.ONE * size), Vector3.ZERO)
	var pieces := [["shed", Vector3(0, 0, 0), 0.0], ["rain_tank", Vector3(6.05, 0, 0), 0.0],
		["firewood", Vector3(2.8, 0, -1.22), 0.0], ["trough", Vector3(-6.4, 0, 2.6), 0.1]]
	for piece in pieces:
		var files := MODELS.variants(str(piece[0]))
		if files.is_empty():
			continue
		var node := MODELS.instance(files[0])
		if node == null:
			continue
		node.name = str(piece[0]).capitalize().replace(" ", "")
		node.transform = turn * Transform3D(Basis(Vector3.UP, float(piece[2])), piece[1])
		s.add_child(node)
	var tuft := MODELS.variants("grass_tuft")
	if not tuft.is_empty():
		var spots: Array = []
		for k in range(16):
			var along := rng.randf_range(-7.5, 8.0)
			var off := 3.35 + rng.randf_range(0.0, 0.7)
			var at := Vector3(along, 0, -off if k % 3 else off)
			spots.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(Vector3.ONE * rng.randf_range(0.5, 1.0)), at))
		MODELS.multimesh(s, "Tufts", tuft[0], turn, spots, false, 90.0)
	# Colliders, from the pack, in the shed's own frame (centre of the
	# middle bay, open front toward +z before the turn).
	var boxes := [[Vector3(8.84, 3.23, 0.11), Vector3(0, 1.61, -3.01)],
		[Vector3(0.12, 3.23, 6.1), Vector3(-4.39, 1.61, 0)],
		[Vector3(0.12, 3.23, 6.1), Vector3(4.39, 1.61, 0)],
		[Vector3(0.38, 3.3, 0.38), Vector3(-1.44, 1.65, 2.9)],
		[Vector3(0.38, 3.3, 0.38), Vector3(1.44, 1.65, 2.9)],
		[Vector3(2.3, 2.84, 2.29), Vector3(6.05, 1.45, 0)],
		[Vector3(2.47, 1.15, 0.77), Vector3(2.8, 0.58, -1.22)],
		[Vector3(2.54, 0.65, 0.84), Vector3(-6.4, 0.3, 2.6)]]
	for box in boxes:
		_solid_box(box[0] * size, s.global_transform * turn * Transform3D(Basis(), box[1]))
	# The three bays, inside the walls and back to the posts: where a
	# vehicle is serviced. In the shed's frame before the turn the bays open
	# toward +z; after it, toward the site's -z.
	if in_drive(x, z):
		service_bays.append([s.global_transform * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO),
			Vector3(4.25, 2.0, 3.05) * size, label])
	stats["model_sheds"] = int(stats.get("model_sheds", 0)) + 1
	return s

# A weatherboard homestead on stumps: iron roof, a verandah across the front
# with a white rail, a brick chimney, and a jacaranda by the corner.
func homestead(x: float, z: float, yaw: float, size := 1.0, roof := Color("#8e3a2e")) -> Node3D:
	var w := 10.0 * size
	var d := 7.0 * size
	var wall_h := 3.0 * size
	var s := _site("Homestead", x, z, yaw, Vector2(w * 0.5, d * 0.5 + 2.2 * size))
	var floor_y := 0.6
	for px in range(5):
		for pz in range(3):
			_box(s, Vector3(0.2, floor_y, 0.2), Vector3(-w * 0.45 + px * w * 0.225, floor_y * 0.5, -d * 0.45 + pz * d * 0.45), Color("#8a7a64"))
	var paint := Color("#efe9dc")
	_box(s, Vector3(w, wall_h, d), Vector3(0, floor_y + wall_h * 0.5, 0), paint)
	# Weatherboards: a shadow line under each board.
	for k in range(int(wall_h / 0.2)):
		var y := floor_y + 0.18 + k * 0.2
		for side in [-1.0, 1.0]:
			_box(s, Vector3(w + 0.03, 0.025, 0.03), Vector3(0, y, side * (d * 0.5 + 0.005)), Color("#cfc8b8"))
			_box(s, Vector3(0.03, 0.025, d + 0.03), Vector3(side * (w * 0.5 + 0.005), y, 0), Color("#cfc8b8"))
	for side in [-1.0, 1.0]:
		_gable(s, side * w * 0.5, d * 0.5, floor_y + wall_h, 1.6 * size, 0.08, paint)
	_iron_roof(s, w, d, floor_y + wall_h, 1.6 * size, 0.45, 0.25, roof)
	# Verandah: a shallower skirt roof out over the front, on posts.
	var deep := 2.2 * size
	var veranda := Node3D.new()
	veranda.position = Vector3(0, floor_y + wall_h - 0.05, -d * 0.5)
	veranda.rotation.x = 0.16
	s.add_child(veranda)
	_box(veranda, Vector3(w + 0.3, 0.04, deep + 0.3), Vector3(0, 0, -(deep + 0.3) * 0.5), roof.darkened(0.1))
	for k in range(int((w + 0.3) / 0.2)):
		_box(veranda, Vector3(0.08, 0.035, deep + 0.3), Vector3(-w * 0.5 - 0.15 + 0.1 + k * 0.2, 0.03, -(deep + 0.3) * 0.5), roof.lightened(0.05 if k % 2 == 0 else 0.0))
	_box(s, Vector3(w + 0.2, 0.12, deep), Vector3(0, floor_y, -d * 0.5 - deep * 0.5), Color("#8a7a64"))
	var posts := int(w / 2.0) + 1
	for k in range(posts):
		var px := -w * 0.5 + w * float(k) / float(posts - 1)
		_box(s, Vector3(0.12, wall_h - 0.3, 0.12), Vector3(px, floor_y + (wall_h - 0.3) * 0.5, -d * 0.5 - deep + 0.1), Color("#f2eee4"))
		if k < posts - 1 and k != posts / 2:
			_box(s, Vector3(w / float(posts - 1), 0.06, 0.06), Vector3(px + w * 0.5 / float(posts - 1), floor_y + 0.85, -d * 0.5 - deep + 0.1), Color("#f2eee4"))
			for b in range(int(w / float(posts - 1) / 0.16)):
				_box(s, Vector3(0.03, 0.75, 0.03), Vector3(px + 0.1 + b * 0.16, floor_y + 0.45, -d * 0.5 - deep + 0.1), Color("#f2eee4"))
	_box(s, Vector3(1.4, 0.18, 0.5), Vector3(0, floor_y * 0.33, -d * 0.5 - deep - 0.2), Color("#9b8f7c"))
	_box(s, Vector3(1.4, 0.18, 0.3), Vector3(0, floor_y * 0.66, -d * 0.5 - deep - 0.05), Color("#9b8f7c"))
	# Door and sash windows, framed white, green trim.
	_box(s, Vector3(1.0, 2.1, 0.06), Vector3(0, floor_y + 1.05, -d * 0.5 - 0.03), Color("#3f5a48"))
	for wx in [-w * 0.32, -w * 0.15, w * 0.15, w * 0.32]:
		_box(s, Vector3(0.95, 1.45, 0.05), Vector3(wx, floor_y + 1.55, -d * 0.5 - 0.04), Color("#2f3a40"))
		_box(s, Vector3(1.1, 0.08, 0.08), Vector3(wx, floor_y + 2.32, -d * 0.5 - 0.06), Color("#f7f4ec"))
		_box(s, Vector3(1.1, 0.08, 0.1), Vector3(wx, floor_y + 0.8, -d * 0.5 - 0.06), Color("#f7f4ec"))
		_box(s, Vector3(0.95, 0.05, 0.07), Vector3(wx, floor_y + 1.55, -d * 0.5 - 0.06), Color("#f7f4ec"))
	_box(s, Vector3(0.8, 2.4 * size, 0.6), Vector3(w * 0.5 - 0.6, floor_y + wall_h + 0.6 * size, d * 0.18), Color("#8a4a36"))
	_box(s, Vector3(0.9, 0.12, 0.7), Vector3(w * 0.5 - 0.6, floor_y + wall_h + 1.85 * size, d * 0.18), Color("#6e3a2b"))
	tank(s, Vector3(w * 0.5 + 1.7, 0.0, d * 0.25), 1.3, 2.2, 0.5)
	_solid_box(Vector3(w + 0.3, wall_h + floor_y + 1.6, d + deep + 0.3),
		s.global_transform * Transform3D(Basis(), Vector3(0, (wall_h + floor_y + 1.6) * 0.5, -deep * 0.5)))
	_solid_box(Vector3(2.8, 3.0, 2.8), s.global_transform * Transform3D(Basis(), Vector3(w * 0.5 + 1.7, 1.5, d * 0.25)))
	# Gums off the front corner and by the tank. These were a drawn
	# jacaranda and a drawn shrub, gone with the other drawn props.
	var corner := s.to_global(Vector3(-w * 0.5 - 4.5, 0, -d * 0.5 - deep - 3.0))
	_add_tree("gum", Vector2(corner.x, corner.z), rng.randf_range(0.8, 1.0), true)
	var bush := s.to_global(Vector3(w * 0.5 + 3.8, 0, -d * 0.3))
	_add_tree("gum", Vector2(bush.x, bush.z), 0.7, true)
	_bake(s)
	return s

# Merges the plain painted parts under a building into one mesh per colour.
#
# A homestead is about 300 boxes - every weatherboard, rail and stump its own
# node - and six of them were 1,800 nodes for the renderer to cull and draw
# one at a time: measured, hiding the countryside saved 15 ms a frame. Same
# boxes, same colours, same places; just drawn as a few meshes.
func _bake(site: Node3D) -> void:
	var groups := {}
	for node in site.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null or mi.material_override == null or mi.get_child_count() > 0:
			continue
		var xform := mi.transform
		var up := mi.get_parent()
		while up != null and up != site:
			if up is Node3D:
				xform = (up as Node3D).transform * xform
			up = up.get_parent()
		if up != site:
			continue
		var key := mi.material_override
		if not groups.has(key):
			groups[key] = []
		groups[key].append([mi, xform])
	var made := 0
	for material in groups:
		var st := SurfaceTool.new()
		for entry in groups[material]:
			var mesh: Mesh = entry[0].mesh
			for surface in range(mesh.get_surface_count()):
				st.append_from(mesh, surface, entry[1])
		var merged := MeshInstance3D.new()
		merged.name = "Baked_%d" % made
		merged.mesh = st.commit()
		merged.material_override = material
		site.add_child(merged)
		for entry in groups[material]:
			entry[0].get_parent().remove_child(entry[0])
			entry[0].free()
		made += 1

# An open-sided hay barn: posts, a curved iron roof and round bales.
func hay_barn(x: float, z: float, yaw: float) -> Node3D:
	# The supplied shed precinct stands in for the drawn hay barn.
	var supplied := shed_precinct(x, z, yaw, 1.0, "HayShed")
	if supplied != null:
		return supplied
	var w := 9.0
	var d := 6.0
	var s := _site("HayBarn", x, z, yaw, Vector2(w * 0.5, d * 0.5))
	for px in [-w * 0.5, -w / 6.0, w / 6.0, w * 0.5]:
		for pz in [-d * 0.5, d * 0.5]:
			_box(s, Vector3(0.18, 4.0, 0.18), Vector3(px, 2.0, pz), Color("#7d7466"))
		_box(s, Vector3(0.14, 0.22, d + 0.4), Vector3(px, 4.05, 0), Color("#7d7466"))
	var radius := 4.6
	var centre_y := 4.1 - sqrt(radius * radius - pow(d * 0.5 + 0.4, 2))
	var reach := asin((d * 0.5 + 0.4) / radius)
	for k in range(10):
		var a0 := -reach + 2.0 * reach * float(k) / 10.0
		var a1 := -reach + 2.0 * reach * float(k + 1) / 10.0
		var mid := (a0 + a1) * 0.5
		var at := Vector3(0, centre_y + cos(mid) * radius, sin(mid) * radius)
		var c: Color = RUST[rng.randi() % RUST.size()] if absf(mid) > reach * 0.55 and rng.randf() < 0.6 else GALV[k % GALV.size()]
		_box(s, Vector3(w + 0.6, 0.05, radius * (a1 - a0) + 0.04), at, c, Vector3(mid, 0, 0))
	for row in range(2):
		for k in range(4):
			_round_bale(s, Vector3(-w * 0.5 + 1.2 + k * 1.35 + row * 0.6, 0.75 + row * 1.42, 0.8))
	for at in [Vector3(w * 0.5 + 1.4, 0.75, -1.0), Vector3(w * 0.5 + 1.6, 0.75, 1.0)]:
		_round_bale(s, at, "x")
	keep_clear[keep_clear.size() - 1][1] += 1.5
	_solid_box(Vector3(w + 0.4, 4.4, d + 0.4), s.global_transform * Transform3D(Basis(), Vector3(0, 2.2, 0)))
	_solid_box(Vector3(1.8, 1.5, 3.6), s.global_transform * Transform3D(Basis(), Vector3(w * 0.5 + 1.5, 0.75, 0)))
	return s

func _place_buildings() -> void:
	# The iron shed stands behind where the rear blade parks, its open bay
	# facing the blade; its tank at the back corner.
	iron_shed(-16.5, 19.8, 0.0)
	# A farm in the south paddocks, inside the world and solid.
	homestead(-30.0, 60.0, 0.2, 0.9)
	hay_barn(26.0, 61.0, -0.15)
	var tank_site := _site("PaddockTank", 38.0, 57.5, 0.0, Vector2(1.6, 1.6))
	tank(tank_site, Vector3.ZERO)
	_solid_box(Vector3(3.1, 3.7, 3.1), tank_site.global_transform * Transform3D(Basis(), Vector3(0, 1.85, 0)))
	# Out in the country.
	homestead(-118.0, 24.0, 1.2, 1.0, Color("#4e6b4f"))
	hay_barn(-112.0, 44.0, 1.35)
	iron_shed(-132.0, 32.0, 1.5, 1.2, "MachineryShed")
	homestead(160.0, -20.0, -1.45, 0.9)
	iron_shed(158.0, 2.0, -1.6, 0.9, "RiverShed")
	hay_barn(60.0, 128.0, 0.4)
	homestead(-70.0, 122.0, 0.1, 1.1, Color("#9aa2a3"))
	# Farmhouses up on the slopes, small in the distance as in the paintings.
	homestead(-62.0, -132.0, 0.15, 0.9)
	iron_shed(-44.0, -140.0, -0.2, 0.9, "FarShed")
	homestead(38.0, -150.0, -0.3, 0.85, Color("#4e6b4f"))

# ------------------------------------------------------------------ the land

# Coordinates for the ring mesh: the given edges exactly, fine near them and
# coarser going out.
# Even DRIVE_STEP_M steps out to the drivable country's edge (a line falls
# on it exactly), so the drawn ground is the solid ground; widening past it.
static func _axis(low: float, high: float, reach: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var outward := PackedFloat32Array()
	var n := int(ceil((low + DRIVE_HALF_M) / DRIVE_STEP_M))
	for k in n:
		outward.append(low - (low + DRIVE_HALF_M) * float(k) / float(n))
	var step := DRIVE_STEP_M * 1.4
	var at := -DRIVE_HALF_M
	while at > -reach:
		outward.append(at)
		at -= step
		step *= 1.07
	outward.append(-reach)
	outward.reverse()
	out.append_array(outward)
	var inner := int(ceil((high - low) / 4.5))
	for k in range(1, inner):
		out.append(low + (high - low) * float(k) / float(inner))
	n = int(ceil((DRIVE_HALF_M - high) / DRIVE_STEP_M))
	for k in n:
		out.append(high + (DRIVE_HALF_M - high) * float(k) / float(n))
	step = DRIVE_STEP_M * 1.4
	at = DRIVE_HALF_M
	while at < reach:
		out.append(at)
		at += step
		step *= 1.07
	out.append(reach)
	return out

# Graded to the painted backdrop's pastures (olive to straw gold).
const PADDOCKS := [Color("#7c8a3c"), Color("#8f9844"), Color("#6c7f37"),
	Color("#a89a48"), Color("#93963f"), Color("#b3a14e"), Color("#75883d")]

# Paddocks in green and dry gold near; bush going to blue on the ranges.
static func land_colour(x: float, z: float) -> Color:
	var fx := floorf((x + 9.0 + 6.0 * sin(z * 0.02)) / 48.0)
	var fz := floorf((z - 8.5 + 5.0 * sin(x * 0.025)) / 44.0)
	var pick := absf(sin(fx * 12.9898 + fz * 78.233) * 43758.5453)
	pick -= floorf(pick)
	var c: Color = PADDOCKS[int(pick * PADDOCKS.size()) % PADDOCKS.size()]
	var away := outside_m(x, z)
	c = Color("#74853a").lerp(c, _smooth(6.0, 30.0, away))
	# River flats: greener, lusher, right down to the water.
	c = c.lerp(Color("#5d8037"), 1.0 - _smooth(10.0, 40.0, river_distance(x, z)))
	# Up into the timbered ranges, then the blue of distance.
	c = c.lerp(Color("#4f6f4c"), _smooth(100.0, 190.0, away))
	return c.lerp(Color("#6f8aa0"), _smooth(200.0, 420.0, away) * 0.7)

func _country() -> void:
	var high := grid_max()
	# The fields reach a little way in under the world's own edge, just
	# below it, so no sliver shows along the seam.
	var tuck := 0.9
	var low := grid_min() + Vector2(tuck, tuck)
	high -= Vector2(tuck, tuck)
	var xs := _axis(low.x, high.x, RING_REACH_M)
	var zs := _axis(low.y, high.y, RING_REACH_M + 20.0)
	# Two meshes: near the world the ground uses the world's own soil
	# material, so the seam cannot show; further out, where the colour goes
	# to bush and blue that material would turn back to meadow, the painted
	# one.
	var near := SurfaceTool.new()
	near.begin(Mesh.PRIMITIVE_TRIANGLES)
	var far := SurfaceTool.new()
	far.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lane := Color("#a98d68")
	# Each corner once: height, normal and colour, shared by its four quads.
	# Heights first; the normals come from the neighbouring corners.
	var heights := PackedFloat32Array()
	heights.resize(xs.size() * zs.size())
	for j in range(zs.size()):
		for i in range(xs.size()):
			heights[j * xs.size() + i] = outer_height(xs[i], zs[j])
	var corner := {}
	for j in range(zs.size()):
		for i in range(xs.size()):
			var x := xs[i]
			var z := zs[j]
			var h := heights[j * xs.size() + i]
			var i0 := maxi(i - 1, 0)
			var i1 := mini(i + 1, xs.size() - 1)
			var j0 := maxi(j - 1, 0)
			var j1 := mini(j + 1, zs.size() - 1)
			var nx := (heights[j * xs.size() + i1] - heights[j * xs.size() + i0]) / (xs[i1] - xs[i0])
			var nz := (heights[j1 * xs.size() + i] - heights[j0 * xs.size() + i]) / (zs[j1] - zs[j0])
			if x > low.x - tuck + 0.01 and x < high.x + tuck - 0.01 \
					and z > low.y - tuck + 0.01 and z < high.y + tuck - 0.01:
				h -= 0.05
			var colour := land_colour(x, z)
			# The farm track carries on south from the yard's access road.
			if absf(x) < 3.2 and z > high.y and z < 200.0:
				colour = lane
			corner[Vector2i(i, j)] = [Vector3(x, h, z), Vector3(-nx, 1.0, -nz).normalized(), colour]
	# The drivable part is solid on the very triangles that are drawn.
	var faces := PackedVector3Array()
	for j in range(zs.size() - 1):
		for i in range(xs.size() - 1):
			var cx := (xs[i] + xs[i + 1]) * 0.5
			var cz := (zs[j] + zs[j + 1]) * 0.5
			if cx > low.x and cx < high.x and cz > low.y and cz < high.y:
				continue
			var st := near if outside_m(cx, cz) < 70.0 else far
			var points := [corner[Vector2i(i, j)], corner[Vector2i(i + 1, j)],
				corner[Vector2i(i + 1, j + 1)], corner[Vector2i(i, j + 1)]]
			var solid_here := in_drive(cx, cz)
			for idx in [0, 1, 2, 0, 2, 3]:
				st.set_color(points[idx][2])
				st.set_normal(points[idx][1])
				st.add_vertex(points[idx][0])
				if solid_here:
					faces.append(points[idx][0])
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var ground_body := StaticBody3D.new()
	ground_body.name = "DriveCountry"
	ground_body.collision_layer = 1
	ground_body.collision_mask = 0
	var ground_shape := CollisionShape3D.new()
	ground_shape.shape = shape
	ground_body.add_child(ground_shape)
	solid.add_child(ground_body)
	stats["colliders"] += 1
	stats["drive_triangles"] = faces.size() / 3
	for part in [[near, "PaintedCountry_Near", true], [far, "PaintedCountry_Far", false]]:
		var node := MeshInstance3D.new()
		node.name = part[1]
		node.mesh = (part[0] as SurfaceTool).commit()
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if part[2] and earth != null and earth.terrain_mesh != null:
			node.material_override = earth.terrain_mesh.material_override
		else:
			node.material_override = _mat(Color.WHITE, true)
		add_child(node)

func _river() -> void:
	# A ribbon of water along the channel, wide enough that the banks rise
	# out of it on both sides; it stops short of the world's edge.
	# Drawn with the same water as the simulated creek and ponds, so all of
	# it rains, runs and catches the light alike: two metres deep, a steady
	# current downstream, a little colour in it.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var edge := grid_max().x + 1.0
	var z := -RING_REACH_M
	var half := RIVER_SHEET_HALF_M
	while z < RING_REACH_M:
		var z1 := z + 5.0
		var a := river_x(z)
		var b := river_x(z1)
		var along := Vector2(b - a, z1 - z).normalized() * 0.7
		var q := [Vector3(maxf(a - half, edge), RIVER_LEVEL, z), Vector3(a + half, RIVER_LEVEL, z),
			Vector3(b + half, RIVER_LEVEL, z1), Vector3(maxf(b - half, edge), RIVER_LEVEL, z1)]
		for idx in [0, 1, 2, 0, 2, 3]:
			st.set_normal(Vector3.UP)
			st.set_color(Color(1.0, 0.35, 0.3, 0.0))
			st.set_uv(along)
			st.add_vertex(q[idx])
		z = z1
	var water := MeshInstance3D.new()
	water.name = "River"
	water.mesh = st.commit()
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.material_override = water_look()
	add_child(water)
	river = water
	_creek()
	# Reeds along both banks, where the water meets the ground.
	for _n in range(420):
		var rz := rng.randf_range(-260.0, 300.0)
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var rx := river_x(rz) + side * rng.randf_range(RIVER_HALF_M + 1.0, RIVER_HALF_M + 5.0)
		if in_grid(rx, rz):
			continue
		var h := outer_height(rx, rz)
		if h < RIVER_LEVEL - 0.2 or h > RIVER_LEVEL + 1.2:
			continue
		_add_instance("reeds", Vector2(rx, rz), rng.randf_range(0.8, 1.3))
	# River gums along the banks above them.
	for _n in range(150):
		var gz := rng.randf_range(-280.0, 320.0)
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var gx := river_x(gz) + side * rng.randf_range(12.0, 26.0)
		_add_tree("gum", Vector2(gx, gz), rng.randf_range(0.8, 1.25))

# One material for every piece of water the country draws, which the
# weather sets along with the simulated water's.
static var _water_look: ShaderMaterial
static func water_look() -> ShaderMaterial:
	if _water_look == null:
		_water_look = ShaderMaterial.new()
		_water_look.shader = WATER.water_shader()
	return _water_look

var river: MeshInstance3D
var creek_ribbons: Array[MeshInstance3D] = []

# The creek past the world's edge, upstream into the hills and down to the
# river: drawn water on the carved bed, at about the depth the simulated
# creek runs at, so it carries on from the world without a break.
func _creek() -> void:
	var north := -50.0 - 110.0
	_creek_ribbon("CreekUpstream", north, -50.0)
	var lz := grid_max().y - origin.z
	var end := lz
	while end < 400.0:
		var cx: float = EARTH.creek_centre_x(end) + origin.x
		if river_distance(cx, end + origin.z) < RIVER_HALF_M + 3.0:
			break
		end += 2.0
	_creek_ribbon("CreekDownstream", lz, end + 6.0)
	# Reeds in the shallows and river gums along the top of the banks, in
	# the world and out of it.
	for _n in range(300):
		var rz := rng.randf_range(north, end)
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var half: float = EARTH.creek_half_width(rz)
		var off := rng.randf_range(EARTH.CREEK_BED_HALF_M + 1.6, half - 0.4)
		var at := Vector2(EARTH.creek_centre_x(rz) + origin.x + side * off, rz + origin.z)
		if in_grid(at.x, at.y) and rng.randf() < 0.4:
			continue
		if absf(at.y - BRIDGE_Z) < LANE_HALF_M + 2.0:
			continue
		_add_instance("reeds", at, rng.randf_range(0.6, 1.1))
	var solid_left := 6
	for _n in range(90):
		var gz := rng.randf_range(north, end)
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var half: float = EARTH.creek_half_width(gz)
		var at := Vector2(EARTH.creek_centre_x(gz) + origin.x + side * rng.randf_range(half + 1.5, half + 7.0),
			gz + origin.z)
		var inside := in_grid(at.x, at.y)
		if inside:
			# A few in the world, along the banks outside the yard fence.
			if solid_left <= 0 or at.x < FENCE_X[0] + 2.5 or at.x > grid_max().x - 1.5:
				continue
			solid_left -= 1
		_add_tree("gum", at, rng.randf_range(0.8, 1.2), false, true)

func _creek_ribbon(label: String, z0: float, z1: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var z := z0
	var rows: Array = []
	while z <= z1:
		var cx: float = EARTH.creek_centre_x(z) + origin.x
		var wz := z + origin.z
		var y := outer_height(cx, wz) + CREEK_FLOW_M
		var ahead: float = EARTH.creek_centre_x(z + 1.0) - EARTH.creek_centre_x(z)
		var across := Vector2(1.0, -ahead).normalized()
		var flow := Vector2(ahead, 1.0).normalized() * 0.8
		var half: float = EARTH.CREEK_BED_HALF_M + CREEK_FLOW_M / EARTH.CREEK_BANK_GRADE + 1.2
		rows.append([Vector3(cx - across.x * half, y, wz - across.y * half),
			Vector3(cx + across.x * half, y, wz + across.y * half), flow])
		z += 2.0
	for k in range(rows.size() - 1):
		var r0: Array = rows[k]
		var r1: Array = rows[k + 1]
		var q := [r0[0], r0[1], r1[1], r1[0]]
		for idx in [0, 1, 2, 0, 2, 3]:
			st.set_normal(Vector3.UP)
			st.set_color(Color(0.09, 0.3, 0.15, 0.0))
			st.set_uv(r0[2])
			st.add_vertex(q[idx])
	var ribbon := MeshInstance3D.new()
	ribbon.name = label
	ribbon.mesh = st.commit()
	ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ribbon.material_override = water_look()
	add_child(ribbon)
	creek_ribbons.append(ribbon)

# The river's level in a flood of `river_flood` (0..1).
static func river_level(river_flood: float) -> float:
	return RIVER_LEVEL + RIVER_FLOOD_RISE_M * clampf(river_flood, 0.0, 1.0)

# Rain raises the river and the creek out in the country; `flood` is the
# wet spell, 0..1, which the creek follows, and `river_flood` the river's
# own slower flood. Low down the creek runs into the river, so with the
# river up it is backed up to the river's level.
func set_flood(flood: float, river_flood := -1.0) -> void:
	if river_flood < 0.0:
		river_flood = flood
	var level := river_level(river_flood)
	river_now = level
	river_flood_now = clampf(river_flood, 0.0, 1.0)
	if river != null:
		river.position.y = level - RIVER_LEVEL
	for ribbon in creek_ribbons:
		var rise := 0.45 * flood
		if ribbon.name == "CreekDownstream":
			rise = maxf(rise, level - RIVER_LEVEL - 0.1)
		ribbon.position.y = rise

# ------------------------------------------------------------------- fences

# Every paddock boundary. Each fence line runs between the lines that cross
# it, and each stretch between two crossings has a gateway in its middle -
# a gap of 2 * GATE_HALF_M closed by a pair of gates - so every paddock has a
# way in. Where a lane crosses a line the line stops at the lane's own
# fences, which carry on across. Inside the world it is post-and-rail; out
# in the ring post-and-wire on star pickets, and solid as far as the
# boundary fence at DRIVE_HALF_M, which has no gateways. Every gateway in
# the drivable country swings open for a machine.
#
# The yard's side fences (x = +/-48) stop at the paddock line at z = 52.5:
# the strip between the yard and the world's south edge is one paddock.
const YARD_GATE_Z := 15.0

func _fences() -> void:
	var far := DRIVE_HALF_M
	var lo := grid_min() + Vector2(EDGE_INSET_M, EDGE_INSET_M)
	var hi := grid_max() - Vector2(EDGE_INSET_M, EDGE_INSET_M)
	var z_lines := _z_lines()
	var x_lines := _x_lines()
	for x: float in x_lines:
		if absf(x) < hi.x:
			# The yard's side: north of the world, along the yard (one
			# gateway, on the yard's gate line), and south of the world.
			_paddock_line(true, x, -far, lo.y, z_lines)
			_paddock_line(true, x, lo.y, FENCE_Z_SOUTH[0], [],
				[YARD_GATE_Z, BRIDGE_Z] if x > 0.0 else [YARD_GATE_Z])
			_paddock_line(true, x, hi.y, far, z_lines)
		else:
			_paddock_line(true, x, -far, far, z_lines)
	for z: float in z_lines:
		var cross: Array = x_lines.duplicate()
		if z > lo.y and z < hi.y:
			# Meets the world's own edge fence.
			cross.append_array([lo.x, hi.x])
		_paddock_line(false, z, -far, far, cross)

static func _x_lines() -> Array:
	var out: Array = []
	for x: float in FENCE_X:
		if x < DRIVE_HALF_M - 10.0:
			out.append_array([-x, x])
	# The boundary fence.
	out.append_array([-DRIVE_HALF_M, DRIVE_HALF_M])
	out.sort()
	return out

static func _z_lines() -> Array:
	var out: Array = []
	for z: float in FENCE_Z_NORTH + FENCE_Z_SOUTH:
		if absf(z) < DRIVE_HALF_M - 10.0:
			out.append(z)
	out.append_array([-DRIVE_HALF_M, DRIVE_HALF_M])
	out.sort()
	return out

# One fence line: x = `at` from z = c0 to c1 if `vertical`, else z = `at`
# from x = c0 to c1. `crossings` are where other lines meet it; `gate_at`,
# if given, are its gateways instead of one in each stretch.
func _paddock_line(vertical: bool, at: float, c0: float, c1: float, crossings: Array, gate_at: Array = []) -> void:
	var along := Vector2(0, 1) if vertical else Vector2(1, 0)
	var base := Vector2(at, 0.0) if vertical else Vector2(0.0, at)
	# Where lanes cross it.
	var cuts: Array = []
	for lane in lanes:
		var start: Vector2 = lane[0]
		var dir: Vector2 = lane[1]
		if absf(dir.dot(along)) > 0.5:
			continue
		var c := start.dot(along)
		var s := (base + along * c - start).dot(dir)
		if s > -EDGE_INSET_M and s < float(lane[2]) - EDGE_INSET_M and c > c0 and c < c1:
			cuts.append([c - LANE_HALF_M, c + LANE_HALF_M])
	# Its gateways.
	var breaks: Array = [c0, c1]
	for c: float in crossings:
		if c > c0 + 0.5 and c < c1 - 0.5:
			breaks.append(c)
	breaks.sort()
	var wanted: Array = gate_at.duplicate()
	# The boundary has no way out.
	var boundary := absf(at) > DRIVE_HALF_M - 1.0
	if wanted.is_empty() and not boundary:
		for k in breaks.size() - 1:
			if float(breaks[k + 1]) - float(breaks[k]) > GATE_HALF_M * 2.0 + 4.0:
				wanted.append((float(breaks[k]) + float(breaks[k + 1])) * 0.5)
	var gateways: Array = []
	for c: float in wanted:
		# One asked for is where it is asked for (the yard's gates).
		var fits := not gate_at.is_empty() or _gate_fits(base + along * c)
		for cut in cuts:
			if c + GATE_HALF_M + 1.0 > float(cut[0]) and c - GATE_HALF_M - 1.0 < float(cut[1]):
				fits = false
		if fits:
			gateways.append(c)
			cuts.append([c - GATE_HALF_M, c + GATE_HALF_M])
	# The fence: the line less the lanes and the gateways.
	cuts.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var from := c0
	for cut in cuts:
		if float(cut[0]) > from + 0.05:
			_fence_run(base + along * from, base + along * float(cut[0]))
		from = maxf(from, float(cut[1]))
	if c1 > from + 0.05:
		_fence_run(base + along * from, base + along * c1)
	# The gates open away from the yard.
	var into := Vector2(signf(at), 0.0) if vertical else Vector2(0.0, signf(at))
	for c: float in gateways:
		var centre := base + along * c
		var reach := in_drive(centre.x, centre.y)
		_gateway(centre, along, GATE_HALF_M, into, reach, reach)

# Somewhere a gateway can go: on fenced ground, not in a building, the creek,
# the river or the working yard.
func _gate_fits(at: Vector2) -> bool:
	if not in_drive(at.x, at.y, GATE_HALF_M):
		return false
	if in_grid(at.x, at.y) and rise(at.x, at.y) <= 0.0:
		return false
	if river_distance(at.x, at.y) < 14.0 + GATE_HALF_M or creek_clearance(at.x, at.y) < GATE_HALF_M + 2.0:
		return false
	return _clear_of_buildings(at, GATE_HALF_M + 1.0)

func _clear_of_buildings(at: Vector2, margin: float) -> bool:
	for spot in keep_clear:
		if spot.size() == 2 and at.distance_to(spot[0]) < float(spot[1]) + margin:
			return false
	return true

func _fence_run(a: Vector2, b: Vector2) -> void:
	var dir := (b - a).normalized()
	var length := a.distance_to(b)
	var piece := 3.0
	var t := 0.0
	var count := 0
	# An unbroken stretch of wire fence starts and ends on a strainer.
	var open := false
	var last_end := Vector2.ZERO
	while t < length - 0.01:
		var t1 := minf(t + piece, length)
		var p0 := a + dir * t
		var p1 := a + dir * t1
		var mid := (p0 + p1) * 0.5
		t = t1
		count += 1
		# Not past the reach of the fenced country. Where it meets a
		# building, the creek or the river nothing is drawn, but cattle still
		# may not pass: the fence ends on a strainer at the bank, and the
		# water is the boundary. (No paddock line crosses the working yard;
		# the flat apron along the world's edge is fenced like the rest.)
		var beyond := not in_drive(mid.x, mid.y, -0.5)
		var creek := creek_clearance(mid.x, mid.y) < 2.0
		var skip := beyond or creek or not _clear_of_buildings(mid, 1.0) \
			or river_distance(mid.x, mid.y) < 14.0
		if not beyond:
			_add_barrier(p0, p1)
		var inside := in_grid(p0.x, p0.y) and in_grid(p1.x, p1.y)
		if open and (skip or inside):
			_strainers.append([Vector3(last_end.x, ground(last_end.x, last_end.y), last_end.y), -dir])
			open = false
		if skip:
			continue
		if inside:
			_rail_piece(p0, p1)
		else:
			if not open:
				_strainers.append([Vector3(p0.x, ground(p0.x, p0.y), p0.y), dir])
				open = true
			last_end = p1
			_wire_piece(p0, p1, count % 3 == 0)
			_wire_solid(p0, p1)
		if rng.randf() < 0.06:
			var off := Vector2(-dir.y, dir.x) * (2.2 if rng.randf() < 0.5 else -2.2)
			_add_tree("gum", mid + off, rng.randf_range(0.7, 1.15))
	if open:
		_strainers.append([Vector3(last_end.x, ground(last_end.x, last_end.y), last_end.y), -dir])

# (Fences once slung two wires across the creek here, bank to bank with no
# posts in the water. They read as wire hanging in the air, so the fence now
# stops at each bank and the creek is the boundary.)

# --- what cattle cannot cross ---

func _add_barrier(a: Vector2, b: Vector2) -> void:
	var index := barriers.size()
	barriers.append([a, b])
	var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2.ONE
	var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2.ONE
	for cx in range(floori(lo.x / BARRIER_CELL_M), floori(hi.x / BARRIER_CELL_M) + 1):
		for cz in range(floori(lo.y / BARRIER_CELL_M), floori(hi.y / BARRIER_CELL_M) + 1):
			var key := Vector2i(cx, cz)
			if not _barrier_cells.has(key):
				_barrier_cells[key] = PackedInt32Array()
			_barrier_cells[key].append(index)

# Whether a beast `radius` wide stepping from `from` to `to` walks into a
# fence or a gate (as it stands now): the way along whatever it met, or
# Vector2.ZERO if the way is clear. It may always step further from a fence
# it is already too close to, so nothing is ever caught in one.
func fence_hit(from: Vector2, to: Vector2, radius: float) -> Vector2:
	var reach := Vector2.ONE * (radius + 0.1)
	var lo := Vector2(minf(from.x, to.x), minf(from.y, to.y)) - reach
	var hi := Vector2(maxf(from.x, to.x), maxf(from.y, to.y)) + reach
	for cx in range(floori(lo.x / BARRIER_CELL_M), floori(hi.x / BARRIER_CELL_M) + 1):
		for cz in range(floori(lo.y / BARRIER_CELL_M), floori(hi.y / BARRIER_CELL_M) + 1):
			var cell: PackedInt32Array = _barrier_cells.get(Vector2i(cx, cz), PackedInt32Array())
			for index in cell:
				var line: Array = barriers[index]
				if _crosses(from, to, line[0], line[1], radius):
					return (Vector2(line[1]) - Vector2(line[0])).normalized()
	for leaf in swinging:
		var hinge: Vector2 = leaf["hinge"]
		if hinge.distance_to(to) > float(leaf["length"]) + radius + 1.5:
			continue
		var tip := hinge + _leaf_dir(leaf) * float(leaf["length"])
		if _crosses(from, to, hinge, tip, radius):
			return (tip - hinge).normalized()
	return Vector2.ZERO

static func _crosses(from: Vector2, to: Vector2, a: Vector2, b: Vector2, radius: float) -> bool:
	var end_gap := _to_line(to, a, b)
	if end_gap < radius and end_gap < _to_line(from, a, b) - 0.0001:
		return true
	return Geometry2D.segment_intersects_segment(from, to, a, b) != null

static func _to_line(p: Vector2, a: Vector2, b: Vector2) -> float:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))

# --- the parts ---

# One part of a fence: a box between two points, or standing at one.
func _part(from: Vector3, to: Vector3, section: Vector2, colour: Color, tag := "rail") -> void:
	var along := to - from
	# A standing part looks along the up axis, so it takes another up.
	var up := Vector3.UP if absf(along.normalized().y) < 0.99 else Vector3.BACK
	var basis := Basis.looking_at(along.normalized(), up) if along.length() > 0.001 else Basis()
	basis = basis * Basis.from_scale(Vector3(section.x, section.y, along.length()))
	_fence_parts.append([Transform3D(basis, (from + to) * 0.5), colour, tag])

func _post(at: Vector2, height: float, width: float, colour: Color, tag := "post") -> void:
	var g := ground(at.x, at.y)
	var yaw := rng.randf_range(-0.2, 0.2)
	var basis := Basis(Vector3.UP, yaw) \
		* Basis(Vector3.RIGHT, rng.randf_range(-0.03, 0.03)) * Basis.from_scale(Vector3(width, height + 0.2, width))
	_fence_parts.append([Transform3D(basis, Vector3(at.x, g + height * 0.5 - 0.1, at.y)), colour, tag])
	# Turned by where it stands rather than by another draw on the shared
	# generator, which would move every tree planted after it.
	var turn := fmod(absf(at.x * 12.9898 + at.y * 78.233), TAU)
	_posts.append([Vector3(at.x, g, at.y), turn, height, tag])

func _timber() -> Color:
	return [Color("#8f8576"), Color("#857a69"), Color("#9a8f7d"), Color("#7d7262")][rng.randi() % 4]

func _rail_piece(p0: Vector2, p1: Vector2, anywhere := false) -> void:
	var g0 := ground(p0.x, p0.y)
	var g1 := ground(p1.x, p1.y)
	_post(p0, FENCE_HEIGHT_M, 0.16, _timber())
	_post(p1, FENCE_HEIGHT_M, 0.16, _timber())
	for y in [0.45, 0.85, 1.2]:
		_part(Vector3(p0.x, g0 + y, p0.y), Vector3(p1.x, g1 + y, p1.y), Vector2(0.06, 0.13), _timber())
	_bays.append([Vector3(p0.x, g0, p0.y), Vector3(p1.x, g1, p1.y)])
	var length := p0.distance_to(p1)
	var dir := (p1 - p0).normalized()
	var forward := Vector3(dir.x * length, g1 - g0, dir.y * length).normalized()
	var mid := (p0 + p1) * 0.5
	var before := solid.get_child_count()
	_solid_box(Vector3(0.25, FENCE_HEIGHT_M + 0.3, length),
		Transform3D(Basis.looking_at(forward, Vector3.UP), Vector3(mid.x, (g0 + g1) * 0.5 + (FENCE_HEIGHT_M + 0.3) * 0.5 - 0.3, mid.y)), anywhere)
	_tag_new(before, "rail")
	stats["fence_m"] += length
	stats["solid_fence_m"] += length

func _wire_piece(p0: Vector2, p1: Vector2, strainer: bool) -> void:
	var g0 := ground(p0.x, p0.y)
	var g1 := ground(p1.x, p1.y)
	if strainer:
		_post(p0, 1.15, 0.13, _timber(), "strainer")
	else:
		_post(p0, 1.05, 0.045, Color("#4a4f4c"), "picket")
	_spans.append([Vector3(p0.x, g0, p0.y), Vector3(p1.x, g1, p1.y)])
	if in_drive(p0.x, p0.y, -1.0):
		for y in [0.3, 0.55, 0.8, 1.05]:
			_part(Vector3(p0.x, g0 + y, p0.y), Vector3(p1.x, g1 + y, p1.y), Vector2(0.014, 0.014), Color("#6e7270"), "wire")
	stats["fence_m"] += p0.distance_to(p1)

# --- fences that give way ---

# Fence and gate colliders made since `before` are marked, so a vehicle that
# runs into one knows what it hit (sandbox_world, damage).
func _tag_new(before: int, kind: String) -> void:
	for i in range(before, solid.get_child_count()):
		solid.get_child(i).set_meta("fence", kind)

var fences_broken := 0

# A vehicle has gone through the fence or gate `body` near `near`, heading
# `travel`: the piece it hit stops being solid, and its posts, wire, rails or
# gate are knocked over the way it was going. Returns whether anything gave.
func break_fence(body: Node, near: Vector3, travel: Vector3) -> bool:
	var kind := str(body.get_meta("fence", ""))
	if kind == "":
		return false
	var gone: Array[Vector3] = []
	if kind == "wire":
		# One body for every wire fence: only the bays by the vehicle go.
		var best: CollisionShape3D = null
		var best_d := INF
		for c in body.get_children():
			if not (c is CollisionShape3D) or (c as CollisionShape3D).disabled:
				continue
			var shape := c as CollisionShape3D
			var d := _to_segment(shape, near)
			if d < best_d:
				best_d = d
				best = shape
		if best == null or best_d > 4.0:
			return false
		for c in body.get_children():
			if c is CollisionShape3D and not (c as CollisionShape3D).disabled \
					and (c == best or _to_segment(c, near) < 1.2):
				(c as CollisionShape3D).disabled = true
				gone.append_array(_segment_points(c))
	elif kind == "leaf":
		var leaf: Dictionary = swinging[int(body.get_meta("leaf"))]
		if leaf.get("broken", false):
			return false
		leaf["broken"] = true
		(leaf["shape"] as CollisionShape3D).disabled = true
		var node := leaf["node"] as Node3D
		node.basis = Basis(_tip_axis(travel), 1.35) * node.basis
		node.position.y = float(leaf["ground"]) + 0.05
		gone.append(node.global_position)
	else:
		for c in body.get_children():
			if c is CollisionShape3D and not (c as CollisionShape3D).disabled:
				(c as CollisionShape3D).disabled = true
				gone.append_array(_segment_points(c))
	if gone.is_empty():
		return false
	_knock_over(gone, travel)
	fences_broken += 1
	return true

static func _tip_axis(travel: Vector3) -> Vector3:
	var flat := Vector3(travel.x, 0.0, travel.z)
	if flat.length() < 0.01:
		flat = Vector3.FORWARD
	return flat.normalized().cross(Vector3.UP).normalized() * -1.0

# How far `at` is from the long axis of a fence box (its local Z).
func _to_segment(shape: CollisionShape3D, at: Vector3) -> float:
	var local := shape.global_transform.affine_inverse() * at
	var half := (shape.shape as BoxShape3D).size.z * 0.5 if shape.shape is BoxShape3D else 1.5
	return Vector2(local.x, maxf(absf(local.z) - half, 0.0)).length()

func _segment_points(shape: CollisionShape3D) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var half := (shape.shape as BoxShape3D).size.z * 0.5 if shape.shape is BoxShape3D else 1.5
	var steps := maxi(1, ceili(half * 2.0))
	for k in range(steps + 1):
		out.append(shape.global_transform * Vector3(0, 0, -half + 2.0 * half * float(k) / float(steps)))
	return out

# Every fence or gate instance standing at those points goes down, tipped
# about its foot the way the vehicle was going.
func _knock_over(points: Array[Vector3], travel: Vector3) -> void:
	var axis := _tip_axis(travel)
	var down: Array[Vector3] = []
	var wire_holders: Array[MultiMeshInstance3D] = []
	var pending: Array[Node] = [self]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		pending.append_array(node.get_children())
		if not (node is MultiMeshInstance3D):
			continue
		var label := String(node.name)
		if not (label.begins_with("Fence") or label.begins_with("Gates")):
			continue
		var holder := node as MultiMeshInstance3D
		var mm := holder.multimesh
		if mm == null:
			continue
		var to_local := holder.global_transform.affine_inverse()
		# A wire bay runs from its post along its own x for a bay's length:
		# it goes down if any of it is by the break.
		var reach := float(MODELS.settings("fence_wire_span").get("span_m", 2.5)) if label.begins_with("FenceWire") else 0.0
		for i in mm.instance_count:
			var t := mm.get_instance_transform(i)
			var at := holder.global_transform * t.origin
			var tip := holder.global_transform * (t * Vector3(reach, 0.0, 0.0))
			var close := false
			for q in points:
				var flat := Geometry2D.get_closest_point_to_segment(Vector2(q.x, q.z), Vector2(at.x, at.z), Vector2(tip.x, tip.z))
				if flat.distance_to(Vector2(q.x, q.z)) < 1.2:
					close = true
					break
			if not close:
				continue
			var key := "%s:%d" % [holder.get_instance_id(), i]
			if _knocked.has(key):
				continue
			_knocked[key] = true
			var foot := Vector3(at.x, ground(at.x, at.z) + 0.06, at.z)
			var world_basis := holder.global_transform.basis * t.basis
			var fallen := Transform3D(Basis(axis, 1.3 + randf() * 0.2) * world_basis, foot)
			mm.set_instance_transform(i, to_local * fallen)
			if reach > 0.0:
				down.append(at)
		if reach > 0.0:
			wire_holders.append(holder)
	# The bay that ran up to a post now lying down has its wire dragged to
	# the ground with it, rather than ending in the air where the post was.
	var reach_m := float(MODELS.settings("fence_wire_span").get("span_m", 2.5))
	for holder in wire_holders:
		var mm := holder.multimesh
		for i in mm.instance_count:
			var key := "%s:%d" % [holder.get_instance_id(), i]
			if _knocked.has(key):
				continue
			var t := mm.get_instance_transform(i)
			var tip := holder.global_transform * (t * Vector3(reach_m, 0.0, 0.0))
			for fell in down:
				if Vector2(tip.x - fell.x, tip.z - fell.z).length() < 0.5:
					_knocked[key] = true
					var sloped := t.basis
					sloped.x = sloped.x + Vector3(0.0, -FENCE_HEIGHT_M / reach_m, 0.0)
					mm.set_instance_transform(i, Transform3D(sloped, t.origin))
					break

var _knocked := {}

# A wire fence piece out in the drivable country stops a machine as the
# rails do. All of them are one body, put together before it goes in the
# world (see _drive_bounds), so it is built once.
var _wire_body: StaticBody3D
func _wire_solid(p0: Vector2, p1: Vector2) -> void:
	if not in_drive((p0.x + p1.x) * 0.5, (p0.y + p1.y) * 0.5):
		return
	if _wire_body == null:
		_wire_body = StaticBody3D.new()
		_wire_body.name = "WireFences"
		_wire_body.set_meta("fence", "wire")
		_wire_body.collision_layer = 1
		_wire_body.collision_mask = 0
	var g0 := ground(p0.x, p0.y)
	var g1 := ground(p1.x, p1.y)
	var length := p0.distance_to(p1)
	var dir := (p1 - p0).normalized()
	var forward := Vector3(dir.x * length, g1 - g0, dir.y * length).normalized()
	var mid := (p0 + p1) * 0.5
	var box := BoxShape3D.new()
	box.size = Vector3(0.2, FENCE_HEIGHT_M + 0.3, length)
	var c := CollisionShape3D.new()
	c.shape = box
	c.transform = Transform3D(Basis.looking_at(forward, Vector3.UP),
		Vector3(mid.x, (g0 + g1) * 0.5 + (FENCE_HEIGHT_M + 0.3) * 0.5 - 0.3, mid.y))
	_wire_body.add_child(c)
	stats["solid_fence_m"] += length

# The drivable country's last line: the wire fences go in as one body, and
# an unseen wall stands just past the boundary fence, which is all that
# closes it where the river runs through.
func _drive_bounds() -> void:
	if _wire_body != null:
		solid.add_child(_wire_body)
		stats["colliders"] += 1
	var wall := StaticBody3D.new()
	wall.name = "DriveBoundary"
	wall.collision_layer = 1
	wall.collision_mask = 0
	var reach := DRIVE_HALF_M + DRIVE_WALL_M
	for side in 4:
		var box := BoxShape3D.new()
		var along_x := side % 2 == 0
		box.size = Vector3(reach * 2.0 + 2.0, 40.0, 1.0) if along_x else Vector3(1.0, 40.0, reach * 2.0 + 2.0)
		var c := CollisionShape3D.new()
		c.shape = box
		var sgn := -1.0 if side < 2 else 1.0
		c.position = Vector3(0.0, 0.0, sgn * reach) if along_x else Vector3(sgn * reach, 0.0, 0.0)
		wall.add_child(c)
	solid.add_child(wall)
	stats["colliders"] += 1

# --- gates ---

# A gateway: a gap 2 * `half` wide centred on `centre` in a fence running
# along `along`, closed by two gates hung on posts at its sides that meet in
# the middle and open into the side `into`. One that `swings` opens as a
# machine comes up to it and shuts behind it; the rest stay shut. `solid`
# gives a shut gate a collider, as the rails beside it have.
func _gateway(centre: Vector2, along: Vector2, half: float, into: Vector2, swings: bool, solid_too: bool) -> void:
	for side: float in [-1.0, 1.0]:
		_gate(centre + along * side * half, -along * side, into, half, centre, swings, solid_too)
	if swings:
		# The pair work together: neither shuts on a beast in the other's way.
		swinging[-1]["pair"] = swinging[-2]
		swinging[-2]["pair"] = swinging[-1]
	stats["gateways"] += 1

# A five-bar galvanised gate `length` long, hung at `hinge`, lying along
# `shut` when shut and along `open` when open.
func _gate(hinge: Vector2, shut: Vector2, open: Vector2, length: float, centre: Vector2,
		swings := false, solid_too := false) -> void:
	var g := ground(hinge.x, hinge.y)
	_post(hinge, 1.4, 0.2, _timber(), "gatepost")
	stats["gates"] += 1
	if swings:
		_swing_gate(hinge, g, shut, open, length, centre)
		return
	_gates.append([Vector3(hinge.x, g, hinge.y), shut, length])
	_add_barrier(hinge, hinge + shut * length)
	var tip := hinge + shut * length
	var gt := ground(tip.x, tip.y)
	var steel := Color("#b4babb")
	for k in range(5):
		var y := 0.25 + k * 0.22
		_part(Vector3(hinge.x, g + y, hinge.y), Vector3(tip.x, gt + y, tip.y), Vector2(0.04, 0.04), steel, "gate")
	for end in [0.05, length - 0.05]:
		var p: Vector2 = hinge + shut * float(end)
		var gp := ground(p.x, p.y)
		_part(Vector3(p.x, gp + 0.2, p.y), Vector3(p.x, gp + 1.18, p.y), Vector2(0.05, 0.05), steel, "gate")
	_part(Vector3(hinge.x, g + 0.25, hinge.y), Vector3(tip.x, gt + 1.13, tip.y), Vector2(0.035, 0.035), steel, "gate")
	if solid_too:
		var mid := (hinge + tip) * 0.5
		var before := solid.get_child_count()
		_solid_box(Vector3(0.12, 1.3, length), Transform3D(Basis.looking_at(Vector3(shut.x, 0, shut.y), Vector3.UP),
			Vector3(mid.x, (g + gt) * 0.5 + 0.65, mid.y)), true)
		_tag_new(before, "gate")

# A gate that swings: drawn as a node of its own turning on its hinge, with
# a collider that stands where the gate is when it is shut or open and is
# out of the way while it moves, so a swinging gate never knocks a machine.
func _swing_gate(hinge: Vector2, g: float, shut: Vector2, open: Vector2, length: float, centre: Vector2) -> void:
	var leaf := {"hinge": hinge, "shut": shut, "open": open, "length": length, "centre": centre,
		"amount": 0.0, "held": 0.0}
	var node := Node3D.new()
	node.name = "Gate%d" % swinging.size()
	node.position = Vector3(hinge.x, g, hinge.y)
	add_child(node)
	var models := MODELS.variants("gate")
	var model: Node3D = MODELS.instance(models[0]) if not models.is_empty() else null
	if model != null:
		var model_m := float(MODELS.settings("gate").get("length_m", 3.6))
		model.transform = Transform3D(Basis.from_scale(Vector3(length / model_m, 1.0, 1.0)), Vector3.ZERO)
		node.add_child(model)
	else:
		var steel := _mat(Color("#b4babb"), false, 0.0)
		for k in range(5):
			_leaf_bar(node, Vector3(length * 0.5, 0.25 + k * 0.22, 0), Vector3(length, 0.04, 0.04), steel)
		for end in [0.05, length - 0.05]:
			_leaf_bar(node, Vector3(float(end), 0.69, 0), Vector3(0.05, 0.98, 0.05), steel)
	leaf["node"] = node
	var body := StaticBody3D.new()
	body.name = "GateLeaf"
	body.collision_layer = 1
	body.collision_mask = 0
	var box := BoxShape3D.new()
	box.size = Vector3(length, 1.3, 0.12)
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position = Vector3(length * 0.5, 0.0, 0.0)
	body.add_child(shape)
	solid.add_child(body)
	leaf["body"] = body
	leaf["shape"] = shape
	body.set_meta("fence", "leaf")
	body.set_meta("leaf", swinging.size())
	leaf["ground"] = g
	stats["colliders"] += 1
	stats["swinging_gates"] += 1
	swinging.append(leaf)
	_pose_leaf(leaf)

func _leaf_bar(node: Node3D, at: Vector3, size: Vector3, material: Material) -> void:
	var bar := MeshInstance3D.new()
	bar.mesh = _unit_box
	bar.material_override = material
	bar.position = at
	bar.scale = size
	node.add_child(bar)

# Which way a leaf lies now, from shut (0) to open (1), turning the short way.
static func _leaf_dir(leaf: Dictionary) -> Vector2:
	var shut: Vector2 = leaf["shut"]
	return shut.rotated(shut.angle_to(leaf["open"]) * float(leaf["amount"]))

func _pose_leaf(leaf: Dictionary) -> void:
	if leaf.get("broken", false):
		return
	var dir := _leaf_dir(leaf)
	var turn := Basis(Vector3.UP, atan2(-dir.y, dir.x))
	var hinge: Vector2 = leaf["hinge"]
	(leaf["node"] as Node3D).basis = turn
	var amount: float = leaf["amount"]
	var settled := amount <= 0.0 or amount >= 1.0
	var shape: CollisionShape3D = leaf["shape"]
	shape.disabled = not settled
	if settled:
		(leaf["body"] as StaticBody3D).transform = Transform3D(turn, Vector3(hinge.x, float(leaf["ground"]) + 0.65, hinge.y))

# Open for a machine coming up; shut behind it once it has gone and no beast
# stands where the gate would swing.
func _physics_process(delta: float) -> void:
	if swinging.is_empty():
		return
	var near: Array[Vector2] = []
	for body in machines:
		if is_instance_valid(body) and body is Node3D:
			var at: Vector3 = (body as Node3D).global_position
			near.append(Vector2(at.x, at.z))
	for leaf in swinging:
		if leaf.get("broken", false):
			continue
		var centre: Vector2 = leaf["centre"]
		var wanted := false
		for at in near:
			if at.distance_to(centre) < GATE_REACH_M:
				wanted = true
				break
		var amount: float = leaf["amount"]
		var was := amount
		if wanted:
			leaf["held"] = GATE_HOLD_S
			amount = minf(amount + delta / GATE_SWING_S, 1.0)
		else:
			leaf["held"] = float(leaf["held"]) - delta
			if float(leaf["held"]) <= 0.0 and amount > 0.0 and not _in_the_swing(leaf):
				amount = maxf(amount - delta / (GATE_SWING_S * 1.5), 0.0)
		if amount != was:
			leaf["amount"] = amount
			_pose_leaf(leaf)

func _in_the_swing(leaf: Dictionary) -> bool:
	var hinges: Array[Vector2] = [leaf["hinge"]]
	if leaf.has("pair"):
		hinges.append(leaf["pair"]["hinge"])
	var reach := float(leaf["length"]) + 0.9
	for at in crowd:
		for hinge in hinges:
			if hinge.distance_to(at) < reach:
				return true
	return false

# For tests and the HUD: how far open a gateway's gates stand (0 shut, 1
# open) nearest a point, or -1 if no swinging gate is within 8 m.
func gate_open_near(at: Vector2) -> float:
	var best := -1.0
	var closest := 8.0
	for leaf in swinging:
		var d := at.distance_to(leaf["centre"])
		if d < closest:
			closest = d
			best = float(leaf["amount"])
	return best

# ------------------------------------------------------------- the world's edge

# The diggable world is fenced right round, post-and-rail and solid, just
# inside its edge. Four gateways, gates swung open, lead out onto lanes,
# fenced both sides and gravelled, running out into the paddocks to a gate
# at the far end short of the river; gateways along them open onto the
# paddocks either side.
const EDGE_INSET_M := 0.8
const LANE_HALF_M := 3.4
const LANE_REACH_M := 90.0
# [where it leaves the world (on the edge), which way]
var lanes: Array = []

func _plan_lanes() -> void:
	var lo := grid_min()
	var hi := grid_max()
	var plans := [[Vector2(0.0, hi.y), Vector2(0, 1)], [Vector2(lo.x, 15.0), Vector2(-1, 0)],
		[Vector2(hi.x, 15.0), Vector2(1, 0)], [Vector2(-20.0, lo.y), Vector2(0, -1)],
		[Vector2(hi.x, BRIDGE_Z), Vector2(1, 0)]]
	# The bridge road inside the world, kept clear like a lane.
	var x := BRIDGE_ROAD_FROM_X
	while x <= hi.x:
		keep_clear.append([Vector2(x, BRIDGE_Z), LANE_HALF_M + 1.5, "lane"])
		x += 3.0
	for plan in plans:
		var start: Vector2 = plan[0]
		var dir: Vector2 = plan[1]
		var length := 6.0
		while length < LANE_REACH_M:
			var ahead := start + dir * (length + 4.0)
			if river_distance(ahead.x, ahead.y) < RIVER_HALF_M + 7.0 or outside_m(ahead.x, ahead.y) > SINK_FROM_M - 10.0:
				break
			length += 2.0
		lanes.append([start, dir, length])
		var t := 0.0
		while t <= length + 2.0:
			keep_clear.append([start + dir * t, LANE_HALF_M + 1.5, "lane"])
			t += 4.0

func on_lane(x: float, z: float, margin := 0.0) -> bool:
	for lane in lanes:
		var rel := Vector2(x, z) - Vector2(lane[0])
		var along := rel.dot(lane[1])
		var across := absf(rel.dot(Vector2(-lane[1].y, lane[1].x)))
		if along > -2.0 and along < float(lane[2]) and across < LANE_HALF_M + margin:
			return true
	return false

func _edge_fence() -> void:
	var lo := grid_min() + Vector2(EDGE_INSET_M, EDGE_INSET_M)
	var hi := grid_max() - Vector2(EDGE_INSET_M, EDGE_INSET_M)
	var corners := [lo, Vector2(hi.x, lo.y), hi, Vector2(lo.x, hi.y)]
	for side in 4:
		var a: Vector2 = corners[side]
		var b: Vector2 = corners[(side + 1) % 4]
		var dir := (b - a).normalized()
		var length := a.distance_to(b)
		# The gateways on this side, as distances along it.
		var gaps: Array = []
		for lane in lanes:
			var at := (Vector2(lane[0]) - a).dot(dir)
			var off := absf((Vector2(lane[0]) - a).dot(Vector2(-dir.y, dir.x)))
			if off < 2.0 and at > 0.0 and at < length:
				gaps.append(at)
		var t := 0.0
		while t < length - 0.01:
			var t1 := minf(t + 3.0, length)
			for gap in gaps:
				if t < gap - LANE_HALF_M and t1 > gap - LANE_HALF_M:
					t1 = gap - LANE_HALF_M
			var skip := false
			for gap in gaps:
				if t >= gap - LANE_HALF_M - 0.01 and t < gap + LANE_HALF_M - 0.01:
					skip = true
					t1 = gap + LANE_HALF_M
			if not skip and t1 - t > 0.3:
				_rail_piece(a + dir * t, a + dir * t1)
				_add_barrier(a + dir * t, a + dir * t1)
			t = t1
	# Each gateway is shut by a pair of gates that swing open, into the
	# world, as a machine comes up to go out.
	for lane in lanes:
		var start: Vector2 = lane[0]
		var dir: Vector2 = lane[1]
		_gateway(start - dir * EDGE_INSET_M, Vector2(-dir.y, dir.x), LANE_HALF_M, -dir, true, true)
	for lane in lanes:
		_lane(lane)
	stats["lanes"] = lanes.size()

# A drawn gravel road along z = `z` from x0 to x1, lane-wide and faded at
# its edges like a lane, on the ground `height(x, z)` gives: inside the
# world that is the soil, which stands above the country's own ground and
# is what carries a machine there (sandbox_world draws the bridge road).
func gravel_strip(x0: float, x1: float, z: float, height: Callable) -> void:
	if x1 <= x0:
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := maxi(int(ceil((x1 - x0) / 1.0)), 1)
	for i in steps:
		var xa := lerpf(x0, x1, float(i) / steps)
		var xb := lerpf(x0, x1, float(i + 1) / steps)
		for k in 4:
			var sa := lerpf(-LANE_HALF_M - 1.0, LANE_HALF_M + 1.0, float(k) / 4.0)
			var sb := lerpf(-LANE_HALF_M - 1.0, LANE_HALF_M + 1.0, float(k + 1) / 4.0)
			var q: Array = [Vector3(xa, 0, z + sa), Vector3(xa, 0, z + sb), Vector3(xb, 0, z + sa), Vector3(xb, 0, z + sb)]
			for idx in [0, 1, 2, 1, 3, 2]:
				var v: Vector3 = q[idx]
				v.y = float(height.call(v.x, v.z)) + 0.04
				var fade := clampf((LANE_HALF_M + 0.6 - absf(v.z - z)) / 1.6, 0.0, 1.0)
				# Faded out too over the last metre at each end.
				fade *= clampf(minf(v.x - x0, x1 - v.x) / 1.0 + 0.2, 0.0, 1.0)
				st.set_color(Color(1, 1, 1, fade))
				st.set_normal(Vector3.UP)
				st.add_vertex(v)
	var track := MeshInstance3D.new()
	track.name = "BridgeRoad"
	track.mesh = st.commit()
	track.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	track.material_override = gravel_material()
	add_child(track)

func _lane(lane: Array) -> void:
	var start: Vector2 = lane[0]
	var dir: Vector2 = lane[1]
	var length: float = lane[2]
	var across := Vector2(-dir.y, dir.x)
	# The ground, from a little inside the world (lapping under its edge, at
	# the same height) out to the end: a strip three wide, every 2 m.
	var rows: Array = []
	var t := -3.0
	while t <= length + 0.01:
		var row: Array = []
		for k in 5:
			var s: float = lerpf(-LANE_HALF_M - 1.0, LANE_HALF_M + 1.0, float(k) / 4.0)
			var p := start + dir * t + across * s
			row.append(Vector3(p.x, ground(p.x, p.y), p.y))
		rows.append(row)
		t += 2.0
	var faces := PackedVector3Array()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in rows.size() - 1:
		for k in 4:
			var q: Array = [rows[r][k], rows[r][k + 1], rows[r + 1][k], rows[r + 1][k + 1]]
			for idx in [0, 2, 1, 1, 2, 3]:
				faces.append(q[idx])
			# The gravel: only on the lane itself, faded at its sides.
			for idx in [0, 1, 2, 1, 3, 2]:
				var v: Vector3 = q[idx]
				var side := absf((Vector2(v.x, v.z) - start).dot(across))
				st.set_color(Color(1, 1, 1, clampf((LANE_HALF_M + 0.6 - side) / 1.6, 0.0, 1.0)))
				st.set_normal(Vector3.UP)
				st.add_vertex(v + Vector3(0, 0.04, 0))
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var body := StaticBody3D.new()
	body.name = "Lane"
	var c := CollisionShape3D.new()
	c.shape = shape
	body.add_child(c)
	solid.add_child(body)
	stats["colliders"] += 1
	var track := MeshInstance3D.new()
	track.name = "LaneTrack"
	track.mesh = st.commit()
	track.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	track.material_override = gravel_material()
	add_child(track)
	# Fenced both sides, from the world's edge to a shut gateway at the end.
	# The paddock fences it crosses stop at its fences (_paddock_line); the
	# paddocks either side open onto it through a gateway in each stretch
	# between them; they swing open for a machine like the rest.
	var breaks: Array = [-EDGE_INSET_M, length - EDGE_INSET_M]
	for crossing in _lane_crossings(lane):
		breaks.append(crossing)
	breaks.sort()
	var gateways: Array = []
	for k in breaks.size() - 1:
		if float(breaks[k + 1]) - float(breaks[k]) > GATE_HALF_M * 2.0 + 4.0:
			gateways.append((float(breaks[k]) + float(breaks[k + 1])) * 0.5)
	for side: float in [-1.0, 1.0]:
		var from := start + across * side * LANE_HALF_M
		var d := -EDGE_INSET_M
		for m: float in gateways + [INF]:
			var stop := minf(m - GATE_HALF_M, length - EDGE_INSET_M)
			while d < stop - 0.01:
				var d1 := minf(d + 3.0, stop)
				_rail_piece(from + dir * d, from + dir * d1, true)
				_add_barrier(from + dir * d, from + dir * d1)
				d = d1
			if m != INF:
				_gateway(from + dir * m, dir, GATE_HALF_M, across * side, true, true)
				d = m + GATE_HALF_M
	_gateway(start + dir * (length - EDGE_INSET_M), across, LANE_HALF_M, dir, true, true)

# Where the paddock fence lines cross a lane, as distances along it.
func _lane_crossings(lane: Array) -> Array:
	var start: Vector2 = lane[0]
	var dir: Vector2 = lane[1]
	var length: float = lane[2]
	var out: Array = []
	var lines: Array = _x_lines() if absf(dir.x) > 0.5 else _z_lines()
	for c: float in lines:
		var s := (c - (start.x if absf(dir.x) > 0.5 else start.y)) * (dir.x if absf(dir.x) > 0.5 else dir.y)
		if s > -EDGE_INSET_M and s < length - EDGE_INSET_M:
			out.append(s)
	return out

# The pack's clay-gravel tile (assets/ground), repeating every 2 m on the
# world's own coordinates with mirrored repeats so no seam shows. Faded by
# vertex alpha.
static var _gravel: ShaderMaterial
static func gravel_material() -> ShaderMaterial:
	if _gravel != null:
		return _gravel
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode blend_mix, specular_disabled, depth_draw_opaque, cull_disabled;
uniform sampler2D ground_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float metres_per_sample = 2.0;
uniform float has_texture = 0.0;
varying vec2 at;
void vertex() { at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz; }
void fragment() {
	vec2 uv = at / metres_per_sample;
	vec2 m = 1.0 - abs(mod(uv, 2.0) - 1.0);
	vec3 col = mix(vec3(0.55, 0.42, 0.29), textureGrad(ground_color, clamp(m, vec2(0.0001), vec2(0.9999)), dFdx(uv), dFdy(uv)).rgb, has_texture);
	ALBEDO = col * tint.rgb;
	ALPHA = COLOR.a;
	ROUGHNESS = 1.0;
}
"""
	_gravel = ShaderMaterial.new()
	_gravel.shader = shader
	var tex := GROUND_TEX.tile("clay_gravel")
	if tex != null:
		_gravel.set_shader_parameter("ground_color", tex)
		_gravel.set_shader_parameter("has_texture", 1.0)
	_gravel.set_shader_parameter("tint", Color(0.95, 0.9, 0.84))
	return _gravel

# ------------------------------------------------------------------- rocks

# Granite on the rises: clusters of lichened boulders, half buried.
func _outcrops() -> void:
	for _n in range(70):
		var at := Vector2(rng.randf_range(-300.0, 300.0), rng.randf_range(-300.0, 330.0))
		var inside := in_grid(at.x, at.y)
		if inside and (rise(at.x, at.y) < 0.6 or absf(at.x) < 22.0):
			continue
		if not _cleared(at.x, at.y, 4.0) or river_distance(at.x, at.y) < 16.0:
			continue
		for _k in range(rng.randi_range(2, 6)):
			var spot := at + Vector2(rng.randf_range(-3.5, 3.5), rng.randf_range(-3.5, 3.5))
			var size := Vector3(rng.randf_range(0.8, 2.2), rng.randf_range(0.5, 1.3), rng.randf_range(0.8, 2.0))
			var g := ground(spot.x, spot.y)
			var b := Basis(Vector3.UP, rng.randf_range(0.0, TAU)) * Basis.from_scale(size)
			var shade := Color(1, 1, 1).darkened(rng.randf_range(0.0, 0.15))
			_rocks.append([Transform3D(b, Vector3(spot.x, g + size.y * 0.25, spot.y)), shade])
			stats["rocks"] += 1
			if inside:
				var shape := SphereShape3D.new()
				shape.radius = minf(size.x, size.z) * 0.85
				var c := CollisionShape3D.new()
				c.shape = shape
				c.position = Vector3(spot.x, g + size.y * 0.25 - shape.radius * 0.35, spot.y)
				_hold(c)
				stats["colliders"] += 1

static func rock_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segments := 9
	var rings := 6
	var points := []
	for r in range(rings + 1):
		var row := []
		var v := PI * float(r) / float(rings)
		for s in range(segments):
			var u := TAU * float(s) / float(segments)
			var unit := Vector3(sin(v) * cos(u), cos(v), sin(v) * sin(u))
			var bump := 1.0 + 0.22 * sin(float(s) * 2.7 + float(r) * 1.9) * cos(float(s) * 1.3 - float(r) * 0.7)
			var p := unit * bump
			p.y = maxf(p.y, -0.35)
			row.append(p)
		points.append(row)
	for r in range(rings):
		for s in range(segments):
			var s1 := (s + 1) % segments
			var quad := [points[r][s], points[r + 1][s], points[r + 1][s1], points[r][s1]]
			for tri in [[0, 2, 1], [0, 3, 2]]:
				var a: Vector3 = quad[tri[0]]
				var b: Vector3 = quad[tri[1]]
				var c: Vector3 = quad[tri[2]]
				var n := (b - a).cross(c - a).normalized()
				if n.dot(a + b + c) < 0.0:
					n = -n
				# Granite grey; lichen, pale green-gold, on the faces to the sky.
				var lichen := sin(float(s) * 3.1 + float(r) * 2.3) > 0.45 and n.y > 0.35
				var colour := Color("#c2bd8c") if lichen else Color("#aaa69c").darkened(0.05 * float(r % 2))
				if lichen and (s + r) % 5 == 0:
					colour = Color("#cf9f5e")
				for p in [a, b, c]:
					st.set_color(colour)
					st.set_normal(n)
					st.add_vertex(p)
	return st.commit()

# ------------------------------------------------------------------- trees

func _add_instance(kind: String, at: Vector2, scale: float) -> void:
	var h := ground(at.x, at.y) - 0.1
	var b := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * scale)
	var tint := Color(1, 1, 1).lerp(Color(rng.randf_range(0.85, 1.1),
		rng.randf_range(0.88, 1.12), rng.randf_range(0.8, 1.05)), 0.8)
	_trees[kind].append([Transform3D(b, Vector3(at.x, h, at.y)), tint])
	stats["trees"] += 1

func _add_tree(kind: String, at: Vector2, scale: float, by_house := false, by_water := false) -> void:
	if not by_house and not _cleared(at.x, at.y, 0.0 if by_water else 2.0):
		return
	# Not out where the ground goes down under the painted distance.
	if outside_m(at.x, at.y) > SINK_FROM_M:
		return
	if river_distance(at.x, at.y) < RIVER_HALF_M + 3.0 and not in_grid(at.x, at.y):
		return
	var inside := in_grid(at.x, at.y)
	if inside and not by_house:
		# Only out in the paddocks: never on the working yard, which can be
		# dug out from under a tree, and clear of the lane through the gate.
		if (rise(at.x, at.y) < 0.3 and not by_water) or absf(at.x) < 10.0:
			return
	# Half the trees, as asked: every other one that would stand, so the
	# timber keeps its pattern and is just thinner, while each tree keeps
	# its full canopy. The ones by the houses always stand. A skipped tree
	# still draws its random numbers, so everything placed after it lands
	# exactly where it did before.
	if not by_house:
		_tree_turn += 1
		if _tree_turn % 2 == 0:
			rng.randf_range(0.0, TAU)
			rng.randf_range(0.85, 1.1)
			rng.randf_range(0.88, 1.12)
			rng.randf_range(0.8, 1.05)
			return
	_add_instance(kind, at, scale)
	if in_drive(at.x, at.y) and kind != "shrub":
		var shape := CylinderShape3D.new()
		shape.radius = 0.4 * scale
		shape.height = 3.0
		var c := CollisionShape3D.new()
		c.shape = shape
		c.position = Vector3(at.x, ground(at.x, at.y) + 1.4, at.y)
		_hold(c)
		stats["colliders"] += 1
		stats["solid_trees"] += 1

func _plant_trees() -> void:
	# Stands of gums on the rises.
	for _n in range(14):
		var angle := rng.randf_range(0.0, TAU)
		var dist := rng.randf_range(110.0, 220.0)
		var centre := Vector2(sin(angle), -cos(angle)) * dist + Vector2(0, 20)
		if in_grid(centre.x, centre.y):
			continue
		var radius := rng.randf_range(10.0, 24.0)
		for _k in range(int(radius * 1.0)):
			var r := radius * sqrt(rng.randf())
			var a := rng.randf_range(0.0, TAU)
			var spot := centre + Vector2(cos(a), sin(a)) * r
			_add_tree("gum", spot, rng.randf_range(0.7, 1.25))
	# Lone paddock gums, the shade trees cattle stand under.
	for _n in range(120):
		var spot := Vector2(rng.randf_range(-240.0, 240.0), rng.randf_range(-230.0, 270.0))
		if outside_m(spot.x, spot.y) > 140.0:
			continue
		_add_tree("gum", spot, rng.randf_range(0.65, 1.2))
	# No 3D timbered ranges: the painted panorama carries the distance.
	pass

# ---------------------------------------------------------------- instances

static func _lobe(st: SurfaceTool, centre: Vector3, radii: Vector3, colour: Color,
		segments := 7, rings := 4) -> void:
	var grid := []
	for r in range(rings + 1):
		var row := []
		var v := PI * float(r) / float(rings)
		for s in range(segments + 1):
			var u := TAU * float(s) / float(segments)
			row.append(Vector3(sin(v) * cos(u), cos(v), sin(v) * sin(u)))
		grid.append(row)
	for r in range(rings):
		for s in range(segments):
			var quad := [grid[r][s], grid[r + 1][s], grid[r + 1][s + 1], grid[r][s + 1]]
			for idx in [0, 2, 1, 0, 3, 2]:
				var unit: Vector3 = quad[idx]
				# Lighter on top, the way a crown catches the sky.
				st.set_color(colour.lightened(clampf(unit.y, 0.0, 1.0) * 0.16))
				st.set_normal(Vector3(unit.x / radii.x, unit.y / radii.y, unit.z / radii.z).normalized())
				st.add_vertex(centre + unit * radii)

# A tapered limb from a to b, its bark in bands of cream and grey-tan.
static func _limb(st: SurfaceTool, a: Vector3, b: Vector3, r0: float, r1: float,
		bark: Array, segments := 6) -> void:
	var axis := (b - a).normalized()
	var side := axis.cross(Vector3.FORWARD if absf(axis.z) < 0.9 else Vector3.RIGHT).normalized()
	var up := side.cross(axis).normalized()
	var bands := 3
	for k in range(bands):
		var t0 := float(k) / float(bands)
		var t1 := float(k + 1) / float(bands)
		var c0 := a.lerp(b, t0)
		var c1 := a.lerp(b, t1)
		var ra := lerpf(r0, r1, t0)
		var rb := lerpf(r0, r1, t1)
		var colour: Color = bark[k % bark.size()]
		for s in range(segments):
			var u0 := TAU * float(s) / float(segments)
			var u1 := TAU * float(s + 1) / float(segments)
			var d0 := side * cos(u0) + up * sin(u0)
			var d1 := side * cos(u1) + up * sin(u1)
			var q := [c0 + d0 * ra, c1 + d0 * rb, c1 + d1 * rb, c0 + d1 * ra]
			var n := [d0, d0, d1, d1]
			for idx in [0, 2, 1, 0, 3, 2]:
				st.set_color(colour)
				st.set_normal(n[idx])
				st.add_vertex(q[idx])

static func tree_mesh(kind: String) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pale := [Color("#e2dacb"), Color("#c9b9a0"), Color("#d8ceb9")]
	var leaf := [Color("#6f8450"), Color("#82955a"), Color("#5f7447"), Color("#8c9a60")]
	match kind:
		"gum":
			# A spotted-gum sort of tree: a pale trunk that forks into a few
			# long limbs, the leaves in separate clumps at their ends with
			# sky between them - not a ball.
			var fork := Vector3(0.3, 5.2, 0.1)
			_limb(st, Vector3.ZERO, fork, 0.46, 0.3, pale)
			var tips := [Vector3(-2.6, 9.2, 0.9), Vector3(2.8, 10.0, -0.7),
				Vector3(0.5, 12.0, 0.4), Vector3(1.2, 8.4, 2.4)]
			for k in range(tips.size()):
				_limb(st, fork, tips[k], 0.24, 0.08, pale, 5)
			_limb(st, Vector3(0.15, 3.4, 0.05), Vector3(-3.0, 6.0, -1.4), 0.18, 0.07, pale, 5)
			# Rounded, uneven masses of leaf that overlap into a crown, with
			# a gap or two of sky - the gums in the paintings, not discs.
			var clumps := [[Vector3(-2.9, 9.8, 0.9), Vector3(2.3, 1.7, 2.1)],
				[Vector3(3.1, 10.6, -0.8), Vector3(2.5, 1.8, 2.2)],
				[Vector3(0.6, 12.6, 0.4), Vector3(2.4, 1.7, 2.1)],
				[Vector3(1.6, 9.2, 2.6), Vector3(1.9, 1.5, 1.7)],
				[Vector3(-3.3, 6.8, -1.6), Vector3(1.7, 1.3, 1.6)],
				[Vector3(-0.8, 11.4, -1.6), Vector3(2.0, 1.5, 1.8)],
				[Vector3(-1.6, 12.0, 1.4), Vector3(1.6, 1.3, 1.5)],
				[Vector3(2.2, 12.2, 1.0), Vector3(1.6, 1.2, 1.4)],
				[Vector3(0.2, 9.6, -2.4), Vector3(1.6, 1.3, 1.5)]]
			for k in range(clumps.size()):
				_lobe(st, clumps[k][0], clumps[k][1], leaf[k % leaf.size()], 8, 5)
		"gum_far":
			_limb(st, Vector3.ZERO, Vector3(0, 6.0, 0), 0.45, 0.3, [Color("#8d8a7c")], 4)
			for clump in [[Vector3(-1.9, 8.2, 0.4), Vector3(3.2, 2.6, 3.0)],
					[Vector3(2.0, 9.0, -0.3), Vector3(3.3, 2.7, 3.1)],
					[Vector3(0.2, 10.8, 0.6), Vector3(2.8, 2.3, 2.7)],
					[Vector3(0.3, 7.6, -2.2), Vector3(2.6, 2.1, 2.4)]]:
				_lobe(st, clump[0], clump[1], Color("#4c6648"), 6, 3)
		"jacaranda":
			_limb(st, Vector3.ZERO, Vector3(0, 2.4, 0), 0.3, 0.2, [Color("#6b5a48")])
			for limb in [Vector3(-1.8, 4.4, 0.5), Vector3(1.9, 4.6, -0.4), Vector3(0.2, 5.2, 1.2)]:
				_limb(st, Vector3(0, 2.4, 0), limb, 0.16, 0.07, [Color("#6b5a48")], 5)
			var bloom := [Color("#9a86c8"), Color("#b19fd8"), Color("#8a77bb")]
			for k in range(5):
				var a := TAU * float(k) / 5.0
				_lobe(st, Vector3(cos(a) * 1.7, 4.8 + 0.4 * sin(a * 2.0), sin(a) * 1.7),
					Vector3(1.6, 0.9, 1.5), bloom[k % 3])
			_lobe(st, Vector3(0, 5.6, 0), Vector3(1.8, 1.0, 1.7), bloom[1])
		"reeds":
			for k in range(7):
				var a := TAU * float(k) / 7.0
				var lean := Vector3(cos(a), 0, sin(a)) * 0.18
				_lobe(st, Vector3(cos(a) * 0.25, 0.75, sin(a) * 0.25) + lean,
					Vector3(0.07, 0.85, 0.07), Color("#8fa14e").lerp(Color("#c3b46a"), float(k % 3) / 3.0), 4, 3)
		_:
			# Wattle: a dark bush with a few clouds of yellow through it.
			for lobe in [[Vector3(0, 0.8, 0), Vector3(1.2, 0.9, 1.1)],
					[Vector3(0.7, 0.7, 0.4), Vector3(0.8, 0.65, 0.8)],
					[Vector3(-0.6, 0.75, -0.3), Vector3(0.85, 0.7, 0.8)]]:
				_lobe(st, lobe[0], lobe[1], Color("#566f41"), 6, 3)
			for flower in [Vector3(0.6, 1.35, 0.4), Vector3(-0.5, 1.25, -0.5), Vector3(0.1, 1.55, -0.1)]:
				_lobe(st, flower, Vector3(0.35, 0.25, 0.35), Color("#d9b83a"), 5, 3)
	return st.commit()

func _instanced(name: String, mesh: Mesh, items: Array, material: Material,
		shadows := true) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = items.size()
	for i in range(items.size()):
		mm.set_instance_transform(i, items[i][0])
		mm.set_instance_color(i, items[i][1])
	var node := MultiMeshInstance3D.new()
	node.name = name
	node.multimesh = mm
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node

# Near things cast shadows; out in the far country nobody sees them, and
# thousands of shadow-casting trees are not free.
const SHADOW_REACH_M := 45.0

# Supplied tree models (model_library.gd) take the place of the drawn ones.
# The pack's gums are 63k triangles each, with 6.5k-triangle distance meshes
# of the same tree ("lod_" + file). Several hundred full trees would be far
# too heavy, so the trees are grouped into 40 m patches and each patch draws
# the full tree near the camera and the distance mesh beyond it. Sized
# together, so a young tree comes out the height a young tree should be
# beside a mature one: the tallest model stands as tall as the drawn tree it
# replaces. Returns the trees still to be drawn (none, unless near_m is set).
const TREE_DETAIL_M := 55.0
const TREE_PATCH_M := 40.0

func _place_trees(kind: String, slot: String, models: Array[String], drawn_height: float) -> Array:
	var settings: Dictionary = MODELS.settings(slot)
	var near_m := float(settings.get("near_m", INF))
	var tallest := 0.0
	for path in models:
		tallest = maxf(tallest, AABB(MODELS.parts(path)["bounds"]).size.y)
	var scale := drawn_height / maxf(tallest, 0.1)
	var young_share := float(settings.get("young_share", 0.3))
	var pick := RandomNumberGenerator.new()
	pick.seed = SEED + kind.hash()
	# model index -> patch key -> [transforms]
	var patches: Array = []
	for _m in models:
		patches.append({})
	var left: Array = []
	for item in _trees[kind]:
		var xform: Transform3D = item[0]
		if outside_m(xform.origin.x, xform.origin.z) > near_m:
			left.append(item)
			continue
		var m := 0
		if models.size() > 1:
			var young := pick.randf() < young_share
			m = 1 if young else 0
			for k in range(models.size()):
				if models[k].contains("young") == young:
					m = k
					break
		var key := Vector2i(floori(xform.origin.x / TREE_PATCH_M), floori(xform.origin.z / TREE_PATCH_M))
		if not patches[m].has(key):
			patches[m][key] = []
		patches[m][key].append(xform)
	for m in range(models.size()):
		var path: String = models[m]
		var lod: String = path.get_base_dir().path_join("lod_" + path.get_file())
		var has_lod := FileAccess.file_exists(lod)
		# The trunk stands on the model's own origin; it is not recentred on
		# the crown, which leans.
		var fit := Transform3D(Basis(Vector3.UP, deg_to_rad(float(settings.get("yaw_deg", 0.0))))
			.scaled(Vector3.ONE * scale), Vector3.ZERO)
		for key in patches[m]:
			var trees: Array = patches[m][key]
			var centre := (Vector2(key) + Vector2(0.5, 0.5)) * TREE_PATCH_M
			var near_yard := outside_m(centre.x, centre.y) < SHADOW_REACH_M
			var label := "Trees_%s_%d_%d_%d" % [kind, m, key.x, key.y]
			if has_lod:
				MODELS.multimesh(self, label + "_full", path, fit, trees, true, TREE_DETAIL_M)
				# Simplified sooner: measured on this machine's integrated GPU, the
				# distant gums were 15 ms of a 37 ms frame at full detail, and
				# 0.25 brings that to about 3 ms with no change at that range.
				MODELS.multimesh(self, label + "_far", lod, fit, trees, near_yard, 0.0, TREE_DETAIL_M, 0.25)
			else:
				MODELS.multimesh(self, label, path, fit, trees, near_yard)
			stats["model_trees"] = int(stats.get("model_trees", 0)) + trees.size()
	return left

# The supplied riverbank kit (assets/nature: river_reeds, river_rush,
# river_pebbles, river_cobbles, driftwood, roots_gum, leaf_litter) along the
# river and the creek. The reeds stand where the drawn reeds were placed -
# already at the waterline - and take their place; the stones, rushes and
# the odd flood-washed branch gather about them, root fans spread at the
# foot of the gums on the banks, and leaf litter lies under those. Visual
# only, as the kit is: nothing here is solid.
func _dress_banks() -> void:
	var reeds := MODELS.variants("river_reeds")
	if reeds.is_empty() or _trees["reeds"].is_empty():
		return
	var pick := RandomNumberGenerator.new()
	pick.seed = SEED + 77
	var sets := {"river_reeds": [], "river_rush": [], "river_pebbles": [],
		"river_cobbles": [], "driftwood": [], "roots_gum": [], "leaf_litter": []}
	var spot := func(at: Vector2, scale: float) -> Transform3D:
		return Transform3D(Basis(Vector3.UP, pick.randf_range(0.0, TAU)).scaled(Vector3.ONE * scale),
			Vector3(at.x, ground(at.x, at.y) - 0.02, at.y))
	for item in _trees["reeds"]:
		var xform: Transform3D = item[0]
		var at := Vector2(xform.origin.x, xform.origin.z)
		if outside_m(at.x, at.y) > SINK_FROM_M:
			continue
		sets["river_reeds"].append(spot.call(at, pick.randf_range(0.7, 1.15)))
		var near := func(reach: float) -> Vector2:
			var a := pick.randf_range(0.0, TAU)
			return at + Vector2(cos(a), sin(a)) * pick.randf_range(0.6, reach)
		if pick.randf() < 0.45:
			sets["river_pebbles"].append(spot.call(near.call(1.6), pick.randf_range(0.8, 1.3)))
		if pick.randf() < 0.18:
			sets["river_cobbles"].append(spot.call(near.call(2.0), pick.randf_range(0.7, 1.2)))
		if pick.randf() < 0.5:
			sets["river_rush"].append(spot.call(near.call(2.6), pick.randf_range(0.7, 1.1)))
		if pick.randf() < 0.035:
			sets["driftwood"].append(spot.call(near.call(3.0), pick.randf_range(0.8, 1.2)))
	_trees["reeds"] = []
	# Gums on the banks: within reach of the river or the creek.
	for item in _trees["gum"]:
		var xform: Transform3D = item[0]
		var x := xform.origin.x
		var z := xform.origin.z
		var lz := z - origin.z
		var by_creek := absf(x - origin.x - EARTH.creek_centre_x(lz)) < EARTH.creek_half_width(lz) + 6.0
		if river_distance(x, z) > 28.0 and not by_creek:
			continue
		if outside_m(x, z) > SINK_FROM_M:
			continue
		var size := xform.basis.get_scale().y
		sets["roots_gum"].append(Transform3D(Basis(Vector3.UP, pick.randf_range(0.0, TAU))
			.scaled(Vector3.ONE * clampf(size, 0.7, 1.4)), Vector3(x, ground(x, z) - 0.05, z)))
		for _k in range(2):
			var a := pick.randf_range(0.0, TAU)
			var at := Vector2(x, z) + Vector2(cos(a), sin(a)) * pick.randf_range(1.0, 4.0)
			sets["leaf_litter"].append(spot.call(at, pick.randf_range(0.9, 1.6)))
	for slot in sets:
		var files := MODELS.variants(slot)
		if files.is_empty() or sets[slot].is_empty():
			continue
		var low: bool = slot in ["river_pebbles", "leaf_litter"]
		MODELS.multimesh(self, "Bank_" + slot, files[0], Transform3D.IDENTITY, sets[slot],
			not low, 60.0 if low else 120.0)
		stats["bank_" + slot] = sets[slot].size()

# A transform carrying a model's +X from a to b (stretched to the gap from
# its own length), level across, sheared to follow the ground.
func _along(a: Vector3, b: Vector3, model_length: float) -> Transform3D:
	var run := b - a
	var flat := Vector3(run.x, 0.0, run.z)
	var side := flat.normalized().cross(Vector3.UP).normalized()
	return Transform3D(Basis(run / model_length, Vector3.UP, -side), a)

func _place_posts(models: Array[String], tag: String, label: String, slot: String) -> void:
	var path: String = models[0]
	# Sized once to the slot's height at its own proportions, then each post
	# stretched to its own height and sunk 100 mm into the ground.
	var model_height := float(MODELS.settings(slot)["height_m"])
	var fit := MODELS.fitted(path, slot, model_height, "height")
	var placements: Array = []
	for post in _posts:
		if post[3] != tag:
			continue
		var stretch: float = (float(post[2]) + 0.1) / model_height
		placements.append(Transform3D(Basis(Vector3.UP, post[1]).scaled(Vector3(1.0, stretch, 1.0)),
			Vector3(post[0]) - Vector3(0, 0.1, 0)))
	MODELS.multimesh(self, label, path, fit, placements)

static func _split(items: Array) -> Array:
	var near: Array = []
	var far: Array = []
	for item in items:
		var at: Vector3 = item[0].origin
		(far if outside_m(at.x, at.z) > SHADOW_REACH_M else near).append(item)
	return [near, far]

func _commit_instances() -> void:
	# Supplied fence models take the place of the drawn parts they cover
	# (see model_library.gd and assets/nature/README.md).
	var replaced: Array[String] = []
	var end_post := MODELS.variants("fence_end_post")
	var span_model := MODELS.variants("fence_wire_span")
	if not span_model.is_empty() and not _spans.is_empty():
		# One bay of barbed wire with its own post at the start: each piece
		# of wire fence is one bay, stretched to its length and sheared to
		# the fall of the ground. The pack's bays are 2.5 m; ours are 3.
		replaced.append_array(["wire", "picket", "strainer"])
		var span_m := float(MODELS.settings("fence_wire_span").get("span_m", 2.5))
		var placements: Array = []
		for span in _spans:
			placements.append(_along(span[0], span[1], span_m))
		MODELS.multimesh(self, "FenceWire", span_model[0], Transform3D.IDENTITY, placements, true, 140.0)
		# Strainers close each stretch, brace leaning into the fence. The
		# model's brace runs along its -X.
		var strainer := MODELS.variants("fence_strainer")
		var finish: Array[String] = strainer if not strainer.is_empty() else end_post
		if not finish.is_empty():
			var ends: Array = []
			for item in _strainers:
				var into: Vector2 = item[1]
				ends.append(Transform3D(Basis(Vector3.UP, atan2(into.y, -into.x)), item[0]))
			MODELS.multimesh(self, "FenceStrainers", finish[0], Transform3D.IDENTITY, ends, true, 140.0)
	if not end_post.is_empty():
		# The yard's post-and-rail keeps its rails on the pack's posts, and
		# each gate hangs on one. The model is 1.18 m out of the ground.
		replaced.append_array(["post", "gatepost"])
		var above := AABB(MODELS.parts(end_post[0])["bounds"]).end.y
		var placements: Array = []
		for post in _posts:
			if post[3] != "post" and post[3] != "gatepost":
				continue
			var stretch: float = float(post[2]) / maxf(above, 0.1)
			placements.append(Transform3D(Basis(Vector3.UP, post[1]).scaled(Vector3(1.0, stretch, 1.0)), post[0]))
		MODELS.multimesh(self, "FencePosts", end_post[0], Transform3D.IDENTITY, placements)
	var gate_model := MODELS.variants("gate")
	if not gate_model.is_empty():
		# Hinge line at the model's origin, swinging along its +X.
		replaced.append("gate")
		var placements: Array = []
		var model_m := float(MODELS.settings("gate").get("length_m", 3.6))
		for gate in _gates:
			var dir: Vector2 = gate[1]
			placements.append(Transform3D(Basis(Vector3.UP, atan2(-dir.y, dir.x))
				* Basis.from_scale(Vector3(float(gate[2]) / model_m, 1.0, 1.0)), gate[0]))
		MODELS.multimesh(self, "Gates", gate_model[0], Transform3D.IDENTITY, placements)
	if not replaced.is_empty():
		var kept: Array = []
		for part in _fence_parts:
			if not replaced.has(str(part[2])):
				kept.append(part)
		_fence_parts = kept
	var parts := _split(_fence_parts)
	_instanced("Fences", _unit_box, parts[0], _mat(Color.WHITE, true))
	_instanced("Fences_Far", _unit_box, parts[1], _mat(Color.WHITE, true), false)
	stats["fence_parts"] = _fence_parts.size()
	var rocks := _split(_rocks)
	var stone := rock_mesh()
	_instanced("GraniteOutcrops", stone, rocks[0], _mat(Color.WHITE, true))
	_instanced("GraniteOutcrops_Far", stone, rocks[1], _mat(Color.WHITE, true), false)
	_dress_banks()
	for kind in _trees:
		var mesh := tree_mesh(kind)
		var slot: String = "gum" if kind == "gum_far" else kind
		var models := MODELS.variants(slot)
		if not models.is_empty() and not _trees[kind].is_empty():
			_trees[kind] = _place_trees(kind, slot, models, mesh.get_aabb().size.y)
			if _trees[kind].is_empty():
				continue
		# Tall gums would whip about at the crown with the meadow's sway.
		var sway: float = {"gum": 0.22, "gum_far": 0.0, "jacaranda": 0.5, "reeds": 1.5, "shrub": 0.0}[kind]
		var material := _mat(Color.WHITE, true, sway)
		var trees := _split(_trees[kind])
		_instanced("Trees_" + kind, mesh, trees[0], material)
		_instanced("Trees_" + kind + "_Far", mesh, trees[1], material, false)
