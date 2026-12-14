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
#   OUTSIDE it, out to the painted backdrop, a visual-only ring of country
#   carries on from the edge of the heightfield at the same height (same
#   function, so there is no seam), down to the river and up into the
#   ranges. Nothing out there has collision; nothing can reach it.
#
# Everything repeated - fence parts, trees, rocks, reeds - is a MultiMesh,
# so thousands of them cost a handful of draw calls.
extends Node3D

const EARTH = preload("res://landworks/scripts/earthworks.gd")
const SEED := 4417

# Paddock boundaries: fence lines in x (both sides, mirrored) and z. The
# first of each runs inside the world, as post-and-rail, and is solid; the
# rest are post-and-wire out in the ring.
const FENCE_X := [57.0, 105.0, 153.0, 201.0]
const FENCE_Z_SOUTH := [52.5, 96.5, 140.5, 184.5]
const FENCE_Z_NORTH := [-72.0, -116.0, -160.0, -204.0]
const GATE_HALF_M := 4.5
const FENCE_HEIGHT_M := 1.3
const RING_REACH_M := 430.0
const FENCE_REACH_M := 200.0
# The river: water level, and where its channel runs.
const RIVER_LEVEL := -1.0
const RIVER_HALF_M := 7.0

var keep_clear: Array = []
var earth: Node3D
var solid: Node3D
var rng := RandomNumberGenerator.new()
var _materials := {}
var _unit_box := BoxMesh.new()
var _unit_cylinder := CylinderMesh.new()
var _fence_parts: Array = []
var _trees := {"gum": [], "gum_far": [], "shrub": [], "jacaranda": [], "reeds": []}
var _rocks: Array = []
var _painted: Shader
var stats := {"buildings": 0, "fence_m": 0.0, "solid_fence_m": 0.0,
	"fence_parts": 0, "trees": 0, "solid_trees": 0, "rocks": 0, "colliders": 0}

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

# The country beyond the edge. At the edge it IS the world's own untouched
# ground; going out it rolls into low hills, dips to the river, and far out
# climbs into the ranges.
static func outer_height(x: float, z: float) -> float:
	var near := origin.y + EARTH.BASE_HEIGHT + rise(x, z)
	var away := outside_m(x, z)
	var hills := 3.5 + 3.0 * sin(x * 0.031 + 1.1) * cos(z * 0.027 + 0.3) \
		+ 1.5 * sin(x * 0.07 - z * 0.05)
	var ranges := 24.0 + 14.0 * sin(x * 0.012 + 0.5) * cos(z * 0.010 - 0.2) \
		+ 7.0 * sin(x * 0.027 - z * 0.019 + 2.0)
	var h := near + _smooth(0.0, 55.0, away) * maxf(hills, 0.3) \
		+ _smooth(120.0, 280.0, away) * maxf(ranges, 4.0)
	# The river valley: a bed below the water, banks easing up either side.
	# It runs only out in the ring; the world's edge is 30 m short of it.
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
	_country()
	_river()
	_fences()
	_outcrops()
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

# A collider for something that stands inside the world. Outside it there is
# nothing to collide with, so nothing is made.
func _solid_box(size: Vector3, xform: Transform3D) -> void:
	if not in_grid(xform.origin.x, xform.origin.z):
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
	_box(node, Vector3(half.x * 2.0 + 0.2, plinth, half.y * 2.0 + 0.2),
		Vector3(0, -plinth * 0.5 + 0.06, 0), Color("#a39b8c"))
	keep_clear.append([Vector2(x, z), half.length() + 2.5])
	stats["buildings"] += 1
	return node

func _cleared(x: float, z: float, margin := 0.0) -> bool:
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
	# A jacaranda off the front corner, a wattle or two by the tank.
	var corner := s.to_global(Vector3(-w * 0.5 - 4.5, 0, -d * 0.5 - deep - 3.0))
	_add_tree("jacaranda", Vector2(corner.x, corner.z), rng.randf_range(0.9, 1.1), true)
	var bush := s.to_global(Vector3(w * 0.5 + 3.8, 0, -d * 0.3))
	_add_tree("shrub", Vector2(bush.x, bush.z), 1.0, true)
	return s

# An open-sided hay barn: posts, a curved iron roof and round bales.
func hay_barn(x: float, z: float, yaw: float) -> Node3D:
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
	hay_barn(82.0, 120.0, 0.4)
	homestead(-70.0, 122.0, 0.1, 1.1, Color("#9aa2a3"))
	# Farmhouses up on the slopes, small in the distance as in the paintings.
	homestead(-62.0, -132.0, 0.15, 0.9)
	iron_shed(-44.0, -140.0, -0.2, 0.9, "FarShed")
	homestead(78.0, -150.0, -0.3, 0.85, Color("#4e6b4f"))

# ------------------------------------------------------------------ the land

# Coordinates for the ring mesh: the given edges exactly, fine near them and
# coarser going out.
static func _axis(low: float, high: float, reach: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var outward := PackedFloat32Array()
	var step := 4.5
	var at := low
	while at > -reach:
		outward.append(at)
		at -= step
		step *= 1.05
	outward.append(-reach)
	outward.reverse()
	out.append_array(outward)
	var inner := int(ceil((high - low) / 4.5))
	for k in range(1, inner):
		out.append(low + (high - low) * float(k) / float(inner))
	step = 4.5
	at = high
	while at < reach:
		out.append(at)
		at += step
		step *= 1.05
	out.append(reach)
	return out

const PADDOCKS := [Color("#7f9a50"), Color("#8fa055"), Color("#6d8f48"),
	Color("#b9a862"), Color("#a3a45a"), Color("#c8b36c"), Color("#7b9550")]

# Paddocks in green and dry gold near; bush going to blue on the ranges.
static func land_colour(x: float, z: float) -> Color:
	var fx := floorf((x + 9.0 + 6.0 * sin(z * 0.02)) / 48.0)
	var fz := floorf((z - 8.5 + 5.0 * sin(x * 0.025)) / 44.0)
	var pick := absf(sin(fx * 12.9898 + fz * 78.233) * 43758.5453)
	pick -= floorf(pick)
	var c: Color = PADDOCKS[int(pick * PADDOCKS.size()) % PADDOCKS.size()]
	var away := outside_m(x, z)
	c = Color("#789354").lerp(c, _smooth(6.0, 30.0, away))
	# River flats: greener, lusher, right down to the water.
	c = c.lerp(Color("#6c9a4c"), 1.0 - _smooth(10.0, 40.0, river_distance(x, z)))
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
	var corner := {}
	for j in range(zs.size()):
		for i in range(xs.size()):
			var x := xs[i]
			var z := zs[j]
			var h := outer_height(x, z)
			if x > low.x - tuck + 0.01 and x < high.x + tuck - 0.01 \
					and z > low.y - tuck + 0.01 and z < high.y + tuck - 0.01:
				h -= 0.05
			var nx := outer_height(x + 0.5, z) - outer_height(x - 0.5, z)
			var nz := outer_height(x, z + 0.5) - outer_height(x, z - 0.5)
			var colour := land_colour(x, z)
			# The farm track carries on south from the yard's access road.
			if absf(x) < 3.2 and z > high.y and z < 200.0:
				colour = lane
			corner[Vector2i(i, j)] = [Vector3(x, h, z), Vector3(-nx, 1.0, -nz).normalized(), colour]
	for j in range(zs.size() - 1):
		for i in range(xs.size() - 1):
			var cx := (xs[i] + xs[i + 1]) * 0.5
			var cz := (zs[j] + zs[j + 1]) * 0.5
			if cx > low.x and cx < high.x and cz > low.y and cz < high.y:
				continue
			var st := near if outside_m(cx, cz) < 70.0 else far
			var points := [corner[Vector2i(i, j)], corner[Vector2i(i + 1, j)],
				corner[Vector2i(i + 1, j + 1)], corner[Vector2i(i, j + 1)]]
			for idx in [0, 1, 2, 0, 2, 3]:
				st.set_color(points[idx][2])
				st.set_normal(points[idx][1])
				st.add_vertex(points[idx][0])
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
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var edge := grid_max().x + 1.0
	var z := -RING_REACH_M
	var half := 16.0
	while z < RING_REACH_M:
		var z1 := z + 5.0
		var a := river_x(z)
		var b := river_x(z1)
		var q := [Vector3(maxf(a - half, edge), RIVER_LEVEL, z), Vector3(a + half, RIVER_LEVEL, z),
			Vector3(b + half, RIVER_LEVEL, z1), Vector3(maxf(b - half, edge), RIVER_LEVEL, z1)]
		for idx in [0, 1, 2, 0, 2, 3]:
			st.set_normal(Vector3.UP)
			st.add_vertex(q[idx])
		z = z1
	var water := MeshInstance3D.new()
	water.name = "River"
	water.mesh = st.commit()
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_disabled, unshaded;
varying vec3 at;
float hash21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}
void vertex() { at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	// The sky in it, brighter at a glancing look, broken by a slow ripple
	// drifting downstream; no reflections in this renderer, so painted.
	float ripple = vnoise(vec2(at.x * 0.5, at.z * 0.12 - TIME * 0.35))
		+ 0.5 * vnoise(at.xz * 1.4 + vec2(TIME * 0.2, -TIME * 0.5));
	float glance = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
	vec3 deep = vec3(0.20, 0.36, 0.50);
	vec3 sky = vec3(0.55, 0.70, 0.84);
	vec3 water = mix(deep, sky, clamp(glance * 0.55 + (ripple - 0.6) * 0.25, 0.0, 1.0));
	// The odd glint where the ripple catches the sun.
	water += vec3(0.25, 0.24, 0.20) * smoothstep(1.15, 1.35, ripple);
	ALBEDO = water;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	water.material_override = mat
	add_child(water)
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

# ------------------------------------------------------------------- fences

# Every paddock boundary, as fence runs between gateways. A run inside the
# world is post-and-rail and solid; out in the ring it is post-and-wire on
# star pickets, drawn only, to FENCE_REACH_M.
func _fences() -> void:
	var runs: Array = []
	var far := FENCE_REACH_M
	for side in [-1.0, 1.0]:
		for k in range(FENCE_X.size()):
			var x: float = side * FENCE_X[k]
			runs.append([Vector2(x, -far), Vector2(x, 15.0 - GATE_HALF_M)])
			runs.append([Vector2(x, 15.0 + GATE_HALF_M), Vector2(x, far + 20.0)])
	for z in FENCE_Z_SOUTH + FENCE_Z_NORTH:
		runs.append([Vector2(-far, z), Vector2(-GATE_HALF_M - 1.5, z)])
		runs.append([Vector2(GATE_HALF_M + 1.5, z), Vector2(far, z)])
	for run in runs:
		_fence_run(run[0], run[1])
	# Steel gates, swung open into the paddocks.
	for side in [-1.0, 1.0]:
		_gate(Vector2(side * (GATE_HALF_M + 1.5), FENCE_Z_SOUTH[0]), Vector2(0, 1))
		_gate(Vector2(side * FENCE_X[0], 15.0 - GATE_HALF_M), Vector2(side, 0))

func _fence_run(a: Vector2, b: Vector2) -> void:
	var dir := (b - a).normalized()
	var length := a.distance_to(b)
	var piece := 3.0
	var t := 0.0
	var count := 0
	while t < length:
		var t1 := minf(t + piece, length)
		var p0 := a + dir * t
		var p1 := a + dir * t1
		var mid := (p0 + p1) * 0.5
		t = t1
		count += 1
		# Not across the world's working yard, nor through a building, nor
		# into the river, nor past the reach of the fenced country.
		if in_grid(mid.x, mid.y) and rise(mid.x, mid.y) <= 0.0:
			continue
		if not _cleared(mid.x, mid.y, 1.0) or river_distance(mid.x, mid.y) < 14.0:
			continue
		if maxf(absf(mid.x), absf(mid.y - 20.0)) > FENCE_REACH_M:
			continue
		var inside := in_grid(p0.x, p0.y) and in_grid(p1.x, p1.y)
		if inside:
			_rail_piece(p0, p1)
		else:
			_wire_piece(p0, p1, count % 3 == 0)
		if rng.randf() < 0.06:
			var off := Vector2(-dir.y, dir.x) * (2.2 if rng.randf() < 0.5 else -2.2)
			_add_tree("gum", mid + off, rng.randf_range(0.7, 1.15))


# One part of a fence: a box between two points, or standing at one.
func _part(from: Vector3, to: Vector3, section: Vector2, colour: Color) -> void:
	var along := to - from
	var basis := Basis.looking_at(along.normalized(), Vector3.UP) if along.length() > 0.001 else Basis()
	basis = basis * Basis.from_scale(Vector3(section.x, section.y, along.length()))
	_fence_parts.append([Transform3D(basis, (from + to) * 0.5), colour])

func _post(at: Vector2, height: float, width: float, colour: Color) -> void:
	var g := ground(at.x, at.y)
	var basis := Basis(Vector3.UP, rng.randf_range(-0.2, 0.2)) \
		* Basis(Vector3.RIGHT, rng.randf_range(-0.03, 0.03)) * Basis.from_scale(Vector3(width, height + 0.2, width))
	_fence_parts.append([Transform3D(basis, Vector3(at.x, g + height * 0.5 - 0.1, at.y)), colour])

func _timber() -> Color:
	return [Color("#8f8576"), Color("#857a69"), Color("#9a8f7d"), Color("#7d7262")][rng.randi() % 4]

func _rail_piece(p0: Vector2, p1: Vector2) -> void:
	var g0 := ground(p0.x, p0.y)
	var g1 := ground(p1.x, p1.y)
	_post(p0, FENCE_HEIGHT_M, 0.16, _timber())
	_post(p1, FENCE_HEIGHT_M, 0.16, _timber())
	for y in [0.45, 0.85, 1.2]:
		_part(Vector3(p0.x, g0 + y, p0.y), Vector3(p1.x, g1 + y, p1.y), Vector2(0.06, 0.13), _timber())
	var length := p0.distance_to(p1)
	var dir := (p1 - p0).normalized()
	var forward := Vector3(dir.x * length, g1 - g0, dir.y * length).normalized()
	var mid := (p0 + p1) * 0.5
	_solid_box(Vector3(0.25, FENCE_HEIGHT_M + 0.3, length),
		Transform3D(Basis.looking_at(forward, Vector3.UP), Vector3(mid.x, (g0 + g1) * 0.5 + (FENCE_HEIGHT_M + 0.3) * 0.5 - 0.3, mid.y)))
	stats["fence_m"] += length
	stats["solid_fence_m"] += length

func _wire_piece(p0: Vector2, p1: Vector2, strainer: bool) -> void:
	var g0 := ground(p0.x, p0.y)
	var g1 := ground(p1.x, p1.y)
	if strainer:
		_post(p0, 1.15, 0.13, _timber())
	else:
		_post(p0, 1.05, 0.045, Color("#4a4f4c"))
	if outside_m(p0.x, p0.y) < 90.0:
		for y in [0.3, 0.55, 0.8, 1.05]:
			_part(Vector3(p0.x, g0 + y, p0.y), Vector3(p1.x, g1 + y, p1.y), Vector2(0.014, 0.014), Color("#6e7270"))
	stats["fence_m"] += p0.distance_to(p1)

# A five-bar galvanised gate, hung on a post at `hinge` and swung open along
# `toward`.
func _gate(hinge: Vector2, toward: Vector2) -> void:
	var g := ground(hinge.x, hinge.y)
	var tip := hinge + toward * 3.6
	var gt := ground(tip.x, tip.y)
	_post(hinge, 1.4, 0.2, _timber())
	var steel := Color("#b4babb")
	for k in range(5):
		var y := 0.25 + k * 0.22
		_part(Vector3(hinge.x, g + y, hinge.y), Vector3(tip.x, gt + y, tip.y), Vector2(0.04, 0.04), steel)
	for end in [0.05, 3.55]:
		var p: Vector2 = hinge + toward * float(end)
		var gp := ground(p.x, p.y)
		_part(Vector3(p.x, gp + 0.2, p.y), Vector3(p.x, gp + 1.18, p.y), Vector2(0.05, 0.05), steel)
	_part(Vector3(hinge.x, g + 0.25, hinge.y), Vector3(tip.x, gt + 1.13, tip.y), Vector2(0.035, 0.035), steel)
	var mid := (hinge + tip) * 0.5
	var forward := Vector3(toward.x, 0, toward.y)
	_solid_box(Vector3(0.12, 1.3, 3.6), Transform3D(Basis.looking_at(forward, Vector3.UP),
		Vector3(mid.x, (g + gt) * 0.5 + 0.65, mid.y)))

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

func _add_tree(kind: String, at: Vector2, scale: float, by_house := false) -> void:
	if not by_house and not _cleared(at.x, at.y, 2.0):
		return
	if river_distance(at.x, at.y) < RIVER_HALF_M + 3.0 and not in_grid(at.x, at.y):
		return
	var inside := in_grid(at.x, at.y)
	if inside and not by_house:
		# Only out in the paddocks: never on the working yard, which can be
		# dug out from under a tree, and clear of the lane through the gate.
		if rise(at.x, at.y) < 0.3 or absf(at.x) < 10.0:
			return
	_add_instance(kind, at, scale)
	if inside and kind != "shrub":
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
			_add_tree("gum" if rng.randf() < 0.85 else "shrub", spot, rng.randf_range(0.7, 1.25))
	# Lone paddock gums, the shade trees cattle stand under.
	for _n in range(120):
		var spot := Vector2(rng.randf_range(-240.0, 240.0), rng.randf_range(-230.0, 270.0))
		if outside_m(spot.x, spot.y) > 140.0:
			continue
		_add_tree("gum" if rng.randf() < 0.88 else "shrub", spot, rng.randf_range(0.65, 1.2))
	# Timber on the ranges: dense where the noise says bush, cheaper trees.
	var planted := 0
	var tries := 0
	while planted < 2600 and tries < 14000:
		tries += 1
		var spot := Vector2(rng.randf_range(-RING_REACH_M, RING_REACH_M),
			rng.randf_range(-RING_REACH_M, RING_REACH_M + 20.0))
		var away := outside_m(spot.x, spot.y)
		if away < 120.0:
			continue
		var bush := 0.5 + 0.5 * sin(spot.x * 0.021 + 0.3) * cos(spot.y * 0.026 - 0.8)
		if rng.randf() > (0.35 + 0.65 * bush) * _smooth(120.0, 180.0, away):
			continue
		if river_distance(spot.x, spot.y) < 20.0:
			continue
		_add_instance("gum_far", spot, rng.randf_range(0.9, 1.4))
		planted += 1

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

static func _split(items: Array) -> Array:
	var near: Array = []
	var far: Array = []
	for item in items:
		var at: Vector3 = item[0].origin
		(far if outside_m(at.x, at.z) > SHADOW_REACH_M else near).append(item)
	return [near, far]

func _commit_instances() -> void:
	var parts := _split(_fence_parts)
	_instanced("Fences", _unit_box, parts[0], _mat(Color.WHITE, true))
	_instanced("Fences_Far", _unit_box, parts[1], _mat(Color.WHITE, true), false)
	stats["fence_parts"] = _fence_parts.size()
	var rocks := _split(_rocks)
	var stone := rock_mesh()
	_instanced("GraniteOutcrops", stone, rocks[0], _mat(Color.WHITE, true))
	_instanced("GraniteOutcrops_Far", stone, rocks[1], _mat(Color.WHITE, true), false)
	for kind in _trees:
		var mesh := tree_mesh(kind)
		# Tall gums would whip about at the crown with the meadow's sway.
		var sway: float = {"gum": 0.22, "gum_far": 0.0, "jacaranda": 0.5, "reeds": 1.5, "shrub": 0.0}[kind]
		var material := _mat(Color.WHITE, true, sway)
		var trees := _split(_trees[kind])
		_instanced("Trees_" + kind, mesh, trees[0], material)
		_instanced("Trees_" + kind + "_Far", mesh, trees[1], material, false)
