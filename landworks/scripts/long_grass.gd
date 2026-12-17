# Long grass over one paddock, standing until something cuts it.
#
# The paddock is a grid of CELL_M cells. Each holds how tall its grass
# stands, how it was left (long, mown and which way, scalped to the dirt,
# buried, or under a windrow of clippings) and the ground under it. It is
# drawn as one clump of blades per cell in MultiMesh chunks, so a cut is a
# change to a few instance transforms and colours, never a rebuild, and a
# frame with nothing cut costs nothing here at all.
#
# Nothing here decides what is cut. The mower deck (mower_deck.gd) tells it
# where its blades swept, how high, and where the clippings landed; cattle
# grazing it are told by the sandbox. It only keeps the state and draws it.
extends Node3D

const CELL_M := 0.5
const LONG_M := 0.55
# A cell counts as mown at or under this: both cut heights, with a little
# for grass the deck floated over on its gauge wheels.
const MOWN_M := 0.13
# The drawn clump is a unit of this height, scaled to what stands.
const CLUMP_BLADES := 10
const CHUNK_CELLS := 16
const DRAW_TO_M := 90.0
# How often the ground under the grass is looked at again, one slice of
# cells at a time: dig a cell out or tip spoil on it and its grass goes.
const RESAMPLE_EVERY_S := 0.5
const RESAMPLE_SLICE := 160
const DISTURBED_M := 0.08

enum { LONG, MOWN_A, MOWN_B, SCALPED, BURIED }

var area := Rect2()
var cols := 0
var rows := 0
# World ground height at each cell centre, and what stands on it.
var base := PackedFloat32Array()
var height := PackedFloat32Array()
var state := PackedByteArray()
var windrow := PackedFloat32Array()
var ground_fn: Callable
var _jitter := PackedFloat32Array()
var _chunks: Array[MultiMeshInstance3D] = []
var _dirty := {}
var _resample_at := 0
var _resample_clock := 0.0
var mown_cells := 0
var scalped_cells := 0
var live_cells := 0

func setup(paddock: Rect2, ground: Callable) -> void:
	area = paddock
	ground_fn = ground
	cols = int(floor(area.size.x / CELL_M))
	rows = int(floor(area.size.y / CELL_M))
	var n := cols * rows
	base.resize(n)
	height.resize(n)
	state.resize(n)
	windrow.resize(n)
	_jitter.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150
	for k in n:
		_jitter[k] = rng.randf()
	_build_chunks()
	reset()

func cell_centre(k: int) -> Vector2:
	return area.position + Vector2((k % cols + 0.5) * CELL_M, (k / cols + 0.5) * CELL_M)

func cell_at(at: Vector2) -> int:
	var i := int(floor((at.x - area.position.x) / CELL_M))
	var j := int(floor((at.y - area.position.y) / CELL_M))
	if i < 0 or j < 0 or i >= cols or j >= rows:
		return -1
	return j * cols + i

func contains(at: Vector2) -> bool:
	return area.has_point(at)

# Everything stands long again.
func reset() -> void:
	for k in cols * rows:
		var c := cell_centre(k)
		base[k] = float(ground_fn.call(c.x, c.y))
		height[k] = LONG_M * (0.82 + 0.36 * _jitter[k])
		state[k] = LONG
		windrow[k] = 0.0
	_recount()
	for chunk in _chunks.size():
		_dirty[chunk] = true
	_flush()

# The ground under the grass, between cell centres. Cheap: the effects ask
# for it for every particle every frame.
func ground_at(x: float, z: float) -> float:
	var gx := (x - area.position.x) / CELL_M - 0.5
	var gz := (z - area.position.y) / CELL_M - 0.5
	if gx < 0.0 or gz < 0.0 or gx > cols - 1 or gz > rows - 1:
		return float(ground_fn.call(x, z))
	var i := mini(int(gx), cols - 2)
	var j := mini(int(gz), rows - 2)
	var fx := gx - i
	var fz := gz - j
	var k := j * cols + i
	return lerpf(lerpf(base[k], base[k + 1], fx), lerpf(base[k + cols], base[k + cols + 1], fx), fz)

# Cells whose centres the segment a-b passes within `half` of, called with
# each one's index and its distance along the segment's side (signed: + is
# to the right of travel).
func _swept(a: Vector2, b: Vector2, half: float, visit: Callable) -> void:
	var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(half, half)
	var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(half, half)
	var i0 := maxi(0, int(floor((lo.x - area.position.x) / CELL_M)))
	var j0 := maxi(0, int(floor((lo.y - area.position.y) / CELL_M)))
	var i1 := mini(cols - 1, int(floor((hi.x - area.position.x) / CELL_M)))
	var j1 := mini(rows - 1, int(floor((hi.y - area.position.y) / CELL_M)))
	if i1 < i0 or j1 < j0:
		return
	var line := b - a
	var length_sq := line.length_squared()
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var k := j * cols + i
			var c := cell_centre(k)
			var t := 0.0 if length_sq < 1e-8 else clampf((c - a).dot(line) / length_sq, 0.0, 1.0)
			var gap := c - (a + line * t)
			if gap.length() <= half:
				visit.call(k, gap)

# The deck's blades swept from a to b, cutting to `cut_height`. `stripe` is
# which way it was going (0 or 1), for the two tones mown grass is left in.
# Returns the square metres of standing grass that were cut, which is what
# the clippings are made of.
func cut(a: Vector2, b: Vector2, half_width: float, cut_height: float, stripe: int) -> float:
	var taken := [0.0]
	_swept(a, b, half_width, func(k: int, _gap: Vector2) -> void:
		if state[k] == SCALPED or state[k] == BURIED:
			return
		var was := height[k]
		var mown := MOWN_A if stripe == 0 else MOWN_B
		if was > cut_height + 0.01:
			taken[0] += CELL_M * CELL_M * clampf((was - cut_height) / LONG_M, 0.0, 1.0)
		if was > cut_height or state[k] != mown or windrow[k] > 0.0:
			height[k] = minf(was, cut_height)
			state[k] = mown
			# Going over a windrow picks it up and throws it on again.
			windrow[k] = 0.0
			_mark(k))
	if taken[0] > 0.0:
		_recount()
	return taken[0]

# A blade went into the ground: the grass and its roots are gone.
func scalp(a: Vector2, b: Vector2, radius: float) -> int:
	var hit := [0]
	_swept(a, b, radius, func(k: int, _gap: Vector2) -> void:
		if state[k] != SCALPED and state[k] != BURIED:
			state[k] = SCALPED
			height[k] = 0.0
			windrow[k] = 0.0
			hit[0] += 1
			_mark(k))
	if hit[0] > 0:
		_recount()
	return hit[0]

# Clippings landing in a strip (the chute's side of the deck).
func drop_clippings(a: Vector2, b: Vector2, half_width: float, amount: float) -> void:
	if amount <= 0.0:
		return
	_swept(a, b, half_width, func(k: int, _gap: Vector2) -> void:
		# On mown ground it lies as a windrow; on standing grass it settles
		# on top, and the next pass over it picks it up again.
		if state[k] != SCALPED and state[k] != BURIED:
			var was := windrow[k]
			windrow[k] = minf(1.0, was + amount)
			if int(was * 4.0) != int(windrow[k] * 4.0):
				_mark(k))

# How much of the strip a-b is still standing, 0..1. What the deck is about
# to be fed.
func standing(a: Vector2, b: Vector2, half_width: float, cut_height: float) -> float:
	var total := [0, 0.0]
	_swept(a, b, half_width, func(k: int, _gap: Vector2) -> void:
		total[0] += 1
		if state[k] == LONG or height[k] > cut_height + 0.02:
			total[1] += clampf((height[k] - cut_height) / LONG_M, 0.0, 1.0))
	return 0.0 if total[0] == 0 else float(total[1]) / float(total[0])

# A beast grazing here takes the tops off, a little at a time.
func graze(at: Vector2, radius: float, metres: float) -> void:
	_swept(at, at, radius, func(k: int, _gap: Vector2) -> void:
		if state[k] != LONG or height[k] <= 0.18:
			return
		var was := height[k]
		height[k] = maxf(0.18, was - metres)
		if int(was * 20.0) != int(height[k] * 20.0):
			_mark(k))

func _mark(k: int) -> void:
	var chunk := _chunk_of(k)
	# `true` marks a whole chunk to redraw; otherwise a list of cells.
	var list = _dirty.get(chunk, [])
	if list is Array:
		list.append(k)
		_dirty[chunk] = list

func _recount() -> void:
	mown_cells = 0
	scalped_cells = 0
	live_cells = 0
	for k in cols * rows:
		var s := state[k]
		if s == BURIED:
			continue
		live_cells += 1
		if s == SCALPED:
			scalped_cells += 1
		elif height[k] <= MOWN_M:
			mown_cells += 1

func mown_fraction() -> float:
	return float(mown_cells + scalped_cells) / float(maxi(live_cells, 1))

func scalped_fraction() -> float:
	return float(scalped_cells) / float(maxi(live_cells, 1))

func _process(delta: float) -> void:
	_resample_clock += delta
	if _resample_clock >= RESAMPLE_EVERY_S and ground_fn.is_valid():
		_resample_clock = 0.0
		var changed := false
		for n in RESAMPLE_SLICE:
			var k := _resample_at
			_resample_at = (_resample_at + 1) % (cols * rows)
			var c := cell_centre(k)
			var now := float(ground_fn.call(c.x, c.y))
			if absf(now - base[k]) < 0.01:
				continue
			# Dug out or buried: either way nothing is growing there now.
			if absf(now - base[k]) > DISTURBED_M and state[k] != BURIED:
				state[k] = BURIED
				height[k] = 0.0
				windrow[k] = 0.0
				changed = true
			base[k] = now
			_mark(k)
		if changed:
			_recount()
	_flush()

# ------------------------------------------------------------------ drawing

func _chunk_of(k: int) -> int:
	var per_row := int(ceil(float(cols) / CHUNK_CELLS))
	return (k / cols) / CHUNK_CELLS * per_row + (k % cols) / CHUNK_CELLS

func _build_chunks() -> void:
	var mesh := _clump_mesh()
	var per_row := int(ceil(float(cols) / CHUNK_CELLS))
	var per_col := int(ceil(float(rows) / CHUNK_CELLS))
	var material := ShaderMaterial.new()
	material.shader = _shader()
	mesh.surface_set_material(0, material)
	for cj in per_col:
		for ci in per_row:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.mesh = mesh
			var w := mini(CHUNK_CELLS, cols - ci * CHUNK_CELLS)
			var h := mini(CHUNK_CELLS, rows - cj * CHUNK_CELLS)
			mm.instance_count = w * h
			var node := MultiMeshInstance3D.new()
			node.name = "LongGrass_%d_%d" % [ci, cj]
			node.multimesh = mm
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.visibility_range_end = DRAW_TO_M
			node.visibility_range_end_margin = 20.0
			node.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
			add_child(node)
			_chunks.append(node)
			# Generous bounds: the clumps lean and sway.
			node.custom_aabb = AABB(Vector3(area.position.x + ci * CHUNK_CELLS * CELL_M - 1.0, -50.0,
				area.position.y + cj * CHUNK_CELLS * CELL_M - 1.0),
				Vector3(CHUNK_CELLS * CELL_M + 2.0, 100.0, CHUNK_CELLS * CELL_M + 2.0))

func _slot(k: int) -> int:
	var i := k % cols
	var j := k / cols
	var w := mini(CHUNK_CELLS, cols - (i / CHUNK_CELLS) * CHUNK_CELLS)
	return (j % CHUNK_CELLS) * w + (i % CHUNK_CELLS)

func _flush() -> void:
	if _dirty.is_empty():
		return
	for chunk in _dirty:
		var mm: MultiMesh = _chunks[chunk].multimesh
		var list = _dirty[chunk]
		if list is Array:
			for k in list:
				_draw_cell(mm, k)
		else:
			var per_row := int(ceil(float(cols) / CHUNK_CELLS))
			var ci: int = chunk % per_row
			var cj: int = chunk / per_row
			for j in range(cj * CHUNK_CELLS, mini(rows, (cj + 1) * CHUNK_CELLS)):
				for i in range(ci * CHUNK_CELLS, mini(cols, (ci + 1) * CHUNK_CELLS)):
					_draw_cell(mm, j * cols + i)
	_dirty.clear()

const LONG_TINT := Color(0.60, 0.66, 0.34)
const MOWN_A_TINT := Color(0.74, 0.86, 0.44)
const MOWN_B_TINT := Color(0.52, 0.66, 0.30)
const CLIPPING_TINT := Color(0.86, 0.84, 0.46)
const DIRT_TINT := Color(0.46, 0.36, 0.25)

func _draw_cell(mm: MultiMesh, k: int) -> void:
	var c := cell_centre(k)
	var r := _jitter[k]
	var s := state[k]
	var tall := height[k]
	var tint := LONG_TINT.lerp(Color(0.72, 0.70, 0.38), r * 0.45).lerp(CLIPPING_TINT, windrow[k] * 0.35)
	var spread := 1.0
	if s == MOWN_A or s == MOWN_B:
		tint = (MOWN_A_TINT if s == MOWN_A else MOWN_B_TINT).lerp(CLIPPING_TINT, windrow[k] * 0.75)
		tall = maxf(tall, 0.02) + windrow[k] * 0.07
		spread = 1.15
	elif s == SCALPED:
		tint = DIRT_TINT
		tall = 0.025
		spread = 1.25
	elif s == BURIED:
		tall = 0.0
	var grow := maxf(tall, 0.001)
	var turn := Basis(Vector3.UP, r * TAU).scaled(Vector3(spread, grow, spread))
	var jitter := Vector3((r - 0.5) * 0.12, 0.0, (fposmod(r * 7.3, 1.0) - 0.5) * 0.12)
	mm.set_instance_transform(_slot(k), Transform3D(turn, Vector3(c.x, base[k], c.y) + jitter))
	mm.set_instance_color(_slot(k), tint)

# One clump: CLUMP_BLADES tapered, bending blades of unit height spread over
# a cell, each three triangles, base dark to tip light in vertex colour.
func _clump_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9901
	for n in CLUMP_BLADES:
		var root := Vector3(rng.randf_range(-0.28, 0.28), 0.0, rng.randf_range(-0.28, 0.28))
		var yaw := rng.randf() * TAU
		var side := Vector3(cos(yaw), 0.0, sin(yaw))
		var lean := Vector3(-sin(yaw), 0.0, cos(yaw)) * rng.randf_range(0.08, 0.30)
		var tall := rng.randf_range(0.70, 1.0)
		var wide := rng.randf_range(0.022, 0.036)
		var mid := root + lean * 0.35 + Vector3.UP * tall * 0.55
		var tip := root + lean + Vector3.UP * tall
		var normal := side.cross(Vector3.UP).normalized()
		var v := [root - side * wide, root + side * wide,
			mid - side * wide * 0.7, mid + side * wide * 0.7, tip]
		var shade := [Color(0.42, 0.42, 0.42), Color(0.42, 0.42, 0.42),
			Color(0.78, 0.78, 0.78), Color(0.78, 0.78, 0.78), Color(1, 1, 1)]
		for tri in [[0, 2, 1], [1, 2, 3], [2, 4, 3]]:
			for idx in tri:
				st.set_color(shade[idx])
				st.set_normal(normal)
				st.add_vertex(v[idx])
	return st.commit()

func _shader() -> Shader:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_disabled, specular_disabled;
uniform float sway = 0.06;
varying vec3 tint;
void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float bend = VERTEX.y * VERTEX.y;
	float gust = sin(TIME * 1.7 + world.x * 0.35 + world.z * 0.22) * 0.6
		+ sin(TIME * 3.1 + world.x * 1.3) * 0.25;
	VERTEX.x += gust * sway * bend;
	VERTEX.z += gust * sway * 0.5 * bend;
	tint = COLOR.rgb;
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), 0.65));
}
void fragment() {
	ALBEDO = tint;
	ROUGHNESS = 0.92;
	BACKLIGHT = vec3(0.12, 0.14, 0.05);
}
"""
	return shader
