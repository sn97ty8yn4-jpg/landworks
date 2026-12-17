# Water on the ground: rain that runs off and gathers in what has been dug,
# ground water that seeps into a hole dug below it, and the creek in the
# east paddock, all on the soil's own height grid.
#
# A shallow-water "virtual pipes" model (the standard heightfield method):
# every cell holds a depth of water and four outflows, one to each
# neighbour, which are accelerated by the difference in water surface and
# slowed by bed friction. Outflow is never more than the cell holds, so it
# is stable at a step a heightfield of this size can afford in script. It
# runs on cells two soil cells square (0.9 m) and only where there is
# water, so dry ground costs nothing.
#
# It is coupled to the soil both ways. The bed is the soil's own surface,
# re-read wherever the soil changes, so a bucket of spoil tipped into a
# pond raises the water, a hole dug beside the creek fills when it is
# opened up to it, and a dam wall holds water back until it is overtopped.
# Machines displace water as they wade in (their hulls lift the bed under
# them), take drag and buoyancy from it, and throw spray.
#
# Time-lapsed where real time would be tedious: a storm here is about a
# fifty-fold hurry of a heavy one, so a dug hole fills over minutes of play.
extends Node3D

const EARTH = preload("res://landworks/scripts/earthworks.gd")
const SPAN := 2
const W := (EARTH.N + 1) / 2
const DX := EARTH.CELL * SPAN
const AREA := DX * DX
const G := 9.81
const RHO := 1000.0
# Physics ticks per water step: 120 Hz ticks, 15 Hz water. Waves in a
# 2 m pond cross a cell in a fifth of a second, so this is well inside the
# step the scheme can take.
const SIM_EVERY := 8
const DT := float(SIM_EVERY) / 120.0
# Under this a cell is damp ground, not water.
const WET_M := 0.002
# And drawn from this depth.
const SHOW_M := 0.01
# Bed friction, as a linear drag that bites harder the shallower the water.
const FRICTION := 0.07
# A free fall over the world's south edge, as over a broad weir. The east
# edge falls the same way: past it the paddocks run down to the river, so a
# creek in flood spills out over its east bank and away, as well as spreading
# toward the yard. (Before, the east edge was a wall, and every drop over the
# banks ran west into the yard.)
const WEIR := 0.55
# The creek's base flow, and what a storm upstream brings down: a storm
# brings it bank-full in a minute or two. What puts it over its banks is the
# river: a few minutes into a storm the river is up at the world's edges
# (river_stage), the creek can no longer get away, and it backs up and
# spreads over the low ground either side. Dammed, it does the same sooner
# and wider. (At 4 m3/s the creek alone spilled into the yard inside three
# minutes, over a bank lip only 5 cm above the yard's grade.)
const CREEK_BASE_M3S := 1.0
const CREEK_STORM_M3S := 3.5
# Rain at full storm, time-lapsed (m/s of rainfall).
const STORM_RAIN_MS := 0.0016
# What fraction of the rain on each kind of ground runs off rather than
# soaks in, and how fast standing water soaks away into it (m/s).
const RUNOFF := {"topsoil": 0.45, "clay": 0.85, "gravel": 0.30, "rock": 0.95}
const SOAK_MS := {"topsoil": 0.00003, "clay": 0.000002, "gravel": 0.0001, "rock": 0.0}
# Ground water. Out in the yard it stands this far below grade, near the
# creek it rises to the creek, and a long wet spell lifts it.
const TABLE_DEPTH_M := 2.2
const TABLE_WET_RISE_M := 0.7
const SEEP_PER_S := 0.0025
const MAX_SEEP_MS := 0.0012
# Simulated seconds run before the first frame, for the creek to settle.
const PRIME_S := 25.0

var earth: Node3D
var ground := PackedFloat32Array()
# The water's surface, bed + held + depth, kept current wherever any of them
# changes: the outflow pass reads it five times a cell.
var sf := PackedFloat32Array()
var held := PackedFloat32Array()
var depth := PackedFloat32Array()
var fl := PackedFloat32Array()
var fr := PackedFloat32Array()
var fu := PackedFloat32Array()
var fd := PackedFloat32Array()
var mud := PackedFloat32Array()
var table := PackedFloat32Array()
var kind := PackedByteArray()
var creek_bed := PackedByteArray()
var active := PackedInt32Array()
var _stamp := PackedInt32Array()
var _stamp_n := 1
var _wake := PackedInt32Array()
var _sources := PackedInt32Array()
# The cells along the east and south edges, where the river is met.
var _edges := PackedInt32Array()
var _below_table := PackedInt32Array()
var _listed_below := PackedByteArray()
var _sinks := PackedInt32Array()
var _sink_area := PackedFloat32Array()
var _catch_dirty := true
var _catch_clock := 0.0
var _tick := 0

# Weather, set by weather.gd: rain falling now (0..1), and a slower
# measure of how wet the season has been, which the creek and the ground
# water follow.
var rain := 0.0
var wet_spell := 0.0
# The river's level (world height) at the world's east and south edges,
# where the creek and its flood water leave for it. Low, they fall away
# freely; once the river is up above the ground at an edge, they are drowned:
# what runs out is only what stands above the river, and where the river
# stands higher than the water inside, it comes in over the edge. Set by
# weather.gd from the river's own slow flood; -INF lets every edge run free.
var river_stage := -INF

# The budget, for the tests and the HUD.
var total_in_creek := 0.0
var total_in_rain := 0.0
var total_in_seep := 0.0
var total_in_river := 0.0
var total_out_edge := 0.0
var total_out_soak := 0.0
var total_lost := 0.0
var last_step_ms := 0.0
var peak_step_ms := 0.0

var bodies: Array[Dictionary] = []
# Things the water cannot go through - blocks, crates, walls, tanks, trunks.
# Each stands on the bed where it covers at least half a cell, raising it to
# the thing's top, so water coming at one stops against it, banks up, and
# finds its way round or, once high enough, over. Mass is kept: water a
# block is set down in stands on top of it and runs off.
var solid := PackedFloat32Array()
var _obstacles: Array[Dictionary] = []
# A list of loose bodies owned elsewhere (the world's props, which grows as
# blocks are made), read again each step.
var loose: Array = []
var _known := {}
var _soil := PackedFloat32Array()
const OBSTACLE_MIN_M := 0.35
var _held_cells := PackedInt32Array()
var watch: Dictionary = {}

var surface: Node3D
# Drawn in square pieces, each rebuilt only when its water has moved.
const PIECE := 10
const PIECES := (W + PIECE - 1) / PIECE
var _pieces: Array[MeshInstance3D] = []
var _piece_dirty := PackedByteArray()
var _drawn := PackedFloat32Array()
var _dried := PackedInt32Array()
var _mesh_clock := 0.0
var water_material: ShaderMaterial
var splash_pool: Array[GPUParticles3D] = []
var _splash_next := 0
var drips: Dictionary = {}

func _ready() -> void:
	var count := W * W
	for array in [ground, sf, held, depth, fl, fr, fu, fd, mud, table, _drawn, solid]:
		array.resize(count)
		array.fill(0.0)
	kind.resize(count)
	creek_bed.resize(count)
	_stamp.resize(count)
	_stamp.fill(0)
	for c in count:
		if c % W == W - 1 or c >= W * (W - 1):
			_edges.append(c)
	for c in count:
		_read_ground(c)
		var p := _local(c)
		var cut: Vector2 = EARTH.creek_cut(p.x, p.y)
		creek_bed[c] = 1 if cut.x < -0.2 else 0
		if c / W == 0 and creek_bed[c] == 1:
			_sources.append(c)
	_refresh_table()
	_build_visuals()
	if earth != null:
		earth.water_dirty.fill(0)
	# Start the creek running rather than empty: filled to about its usual
	# level, then run for a while so it settles into its own flow.
	for c in W * W:
		if creek_bed[c] == 1 or EARTH.creek_cut(_local(c).x, _local(c).y).x < -0.05:
			var level: float = EARTH.BASE_HEIGHT - EARTH.creek_depth(_local(c).y) + 0.20
			depth[c] = maxf(0.0, level - ground[c])
			sf[c] = ground[c] + depth[c]
			if depth[c] > WET_M:
				active.append(c)
	total_in_creek = volume_m3()
	prime(PRIME_S)

func _local(c: int) -> Vector2:
	var i := c % W
	var j := c / W
	return EARTH.GRID_MIN + Vector2((SPAN * i + 0.5) * EARTH.CELL, (SPAN * j + 0.5) * EARTH.CELL)

func _read_ground(c: int) -> void:
	var i := (c % W) * SPAN
	var j := (c / W) * SPAN
	var n: int = EARTH.N
	var i1 := mini(i + 1, n - 1)
	var j1 := mini(j + 1, n - 1)
	var h: PackedFloat32Array = earth.height_values
	ground[c] = 0.25 * (h[j * n + i] + h[j * n + i1] + h[j1 * n + i] + h[j1 * n + i1]) + solid[c]
	sf[c] = ground[c] + held[c] + depth[c]
	kind[c] = earth.material_ids[j * n + i]

func _refresh_table() -> void:
	_below_table.clear()
	_listed_below.resize(W * W)
	_listed_below.fill(0)
	for c in W * W:
		var p := _local(c)
		var near := clampf(EARTH.creek_offset(p.x, p.y) / 30.0, 0.0, 1.0)
		var creek_level: float = EARTH.BASE_HEIGHT - EARTH.creek_depth(p.y) + 0.35
		var dry_level: float = EARTH.BASE_HEIGHT - TABLE_DEPTH_M + TABLE_WET_RISE_M * wet_spell
		table[c] = lerpf(creek_level, dry_level, near * near * (3.0 - 2.0 * near))
		if ground[c] < table[c] - 0.01 and creek_bed[c] == 0:
			_below_table.append(c)
			_listed_below[c] = 1

# --- the simulation ---------------------------------------------------------

func _physics_process(_delta: float) -> void:
	_apply_forces()
	_tick += 1
	if _tick % SIM_EVERY != 0:
		return
	var started := Time.get_ticks_usec()
	_read_changed_ground()
	_catch_clock += DT
	if rain > 0.0 and (_catch_dirty and _catch_clock > 4.0):
		_route_runoff()
	_stand_obstacles()
	_hold_bodies()
	step(DT)
	last_step_ms = float(Time.get_ticks_usec() - started) / 1000.0
	peak_step_ms = maxf(peak_step_ms, last_step_ms)
	_mesh_clock += DT
	if _mesh_clock >= 0.13:
		_mesh_clock = 0.0
		rebuild_mesh(false)

# Run the water forward without drawing it: the creek's spin-up, and tests.
func prime(seconds: float) -> void:
	var steps := int(seconds / DT)
	for n in steps:
		step(DT)
	rebuild_mesh()

func _read_changed_ground() -> void:
	if earth == null:
		return
	var across: int = earth._chunks_across
	var marks: PackedByteArray = earth.water_dirty
	var changed := false
	for k in marks.size():
		if marks[k] == 0:
			continue
		marks[k] = 0
		changed = true
		var cx := k % across
		var cz := k / across
		var span := EARTH.CHUNK / SPAN
		var i1 := W - 1 if cx == across - 1 else cx * span + span - 1
		var j1 := W - 1 if cz == across - 1 else cz * span + span - 1
		for j in range(cz * span, j1 + 1):
			for i in range(cx * span, i1 + 1):
				var c := j * W + i
				var before := ground[c]
				_read_ground(c)
				var moved := ground[c] - before
				# Dug below the ground water: list it to seep. Never taken off
				# the list - filled back in, it is simply above it and nothing
				# seeps.
				if _listed_below[c] == 0 and ground[c] < table[c] - 0.01 and creek_bed[c] == 0:
					_listed_below[c] = 1
					_below_table.append(c)
				if absf(moved) > 0.004:
					if depth[c] > WET_M:
						# Soil going into water, or a bucket cutting under it,
						# stirs it up.
						mud[c] = 1.0
						if moved > 0.05:
							_splash_at(c)
					_wake.append(c)
	earth.water_dirty = marks
	if changed:
		_catch_dirty = true

# Where the rain on every cell ends up: down the steepest way to a low point
# (D8), computed on the bed as it is. A low point with somewhere lower
# beside it is a hole, and rain from its whole catchment gathers there.
# Ground that is simply flat keeps its rain - it soaks in where it falls.
func _route_runoff() -> void:
	_catch_dirty = false
	_catch_clock = 0.0
	var count := W * W
	# On the soil, not on what stands on it: rain on a block runs off it to
	# where the ground goes, and the gaps between blocks are not holes.
	_soil = ground.duplicate()
	for c in W * W:
		if solid[c] > 0.0:
			_soil[c] -= solid[c]
	var g := _soil
	var to := PackedInt32Array()
	to.resize(count)
	var diag := 0.70711
	for j in W:
		var row := j * W
		for i in W:
			var c := row + i
			var h := g[c]
			var best := 0.0
			var target := c
			var drop := 0.0
			if i > 0:
				drop = h - g[c - 1]
				if drop > best: best = drop; target = c - 1
			if i < W - 1:
				drop = h - g[c + 1]
				if drop > best: best = drop; target = c + 1
			if j > 0:
				drop = h - g[c - W]
				if drop > best: best = drop; target = c - W
				if i > 0:
					drop = (h - g[c - W - 1]) * diag
					if drop > best: best = drop; target = c - W - 1
				if i < W - 1:
					drop = (h - g[c - W + 1]) * diag
					if drop > best: best = drop; target = c - W + 1
			if j < W - 1:
				drop = h - g[c + W]
				if drop > best: best = drop; target = c + W
				if i > 0:
					drop = (h - g[c + W - 1]) * diag
					if drop > best: best = drop; target = c + W - 1
				if i < W - 1:
					drop = (h - g[c + W + 1]) * diag
					if drop > best: best = drop; target = c + W + 1
			to[c] = target
	# Follow every cell to its end, remembering the answer on the way.
	var end := PackedInt32Array()
	end.resize(count)
	end.fill(-1)
	var path := PackedInt32Array()
	var coefficient := PackedFloat32Array()
	for k in EARTH.KIND_ORDER:
		coefficient.append(float(RUNOFF.get(k, 0.45)) * AREA)
	var area := PackedFloat32Array()
	area.resize(count)
	area.fill(0.0)
	for c in count:
		var sink := end[c]
		if sink < 0:
			path.clear()
			var at := c
			while end[at] < 0 and to[at] != at:
				path.append(at)
				at = to[at]
			sink = end[at] if end[at] >= 0 else at
			end[at] = sink
			for p in path:
				end[p] = sink
		area[sink] += coefficient[kind[c]]
	_sinks.clear()
	_sink_area.clear()
	for c in count:
		if area[c] <= 0.0:
			continue
		# A low point on ground that is simply flat is not a hole: unless it
		# already holds water, its rain soaks in where it fell.
		if not _is_hollow(c) and depth[c] < SHOW_M:
			continue
		_sinks.append(c)
		_sink_area.append(area[c])

func _is_hollow(c: int) -> bool:
	var i := c % W
	var j := c / W
	# Anything dug below the ground's own lie is a hole, flat floor or not.
	var fine: int = EARTH.N
	var grade: float = earth.meadow_level[mini(j * SPAN, fine - 1) * fine + mini(i * SPAN, fine - 1)]
	if _soil[c] < grade - 0.03:
		return true
	var rim := 0.0
	for n in [c - 1, c + 1, c - W, c + W]:
		if n < 0 or n >= W * W:
			continue
		if (n == c - 1 and i == 0) or (n == c + 1 and i == W - 1):
			continue
		rim = maxf(rim, _soil[n] - _soil[c])
	return rim > 0.03 or j == W - 1

func _mark(c: int, into: PackedInt32Array) -> void:
	if _stamp[c] != _stamp_n:
		_stamp[c] = _stamp_n
		into.append(c)

# One step of the water. Everything that adds or takes water is counted, so
# the tests can hold the budget to the litre.
func step(dt: float) -> void:
	var g := ground
	var o := held
	var d := depth
	var top := sf
	var a_fl := fl
	var a_fr := fr
	var a_fu := fu
	var a_fd := fd
	var m := mud
	# Sources first: the creek's inflow along its bed at the north edge,
	# rain gathered at the low points, and ground water into deep holes.
	var flow: float = lerpf(CREEK_BASE_M3S, CREEK_STORM_M3S, wet_spell)
	if _sources.size() > 0:
		var each := flow * dt / float(_sources.size()) / AREA
		var silt := 0.12 + 0.6 * wet_spell
		for c in _sources:
			d[c] += each
			top[c] += each
			m[c] += (silt - m[c]) * 0.2
			_wake.append(c)
		total_in_creek += flow * dt
	var rate := rain * STORM_RAIN_MS
	if rate > 0.0:
		for k in _sinks.size():
			var c := _sinks[k]
			var v := rate * _sink_area[k] * dt
			d[c] += v / AREA
			top[c] += v / AREA
			# Run-off carries the ground with it.
			m[c] = minf(1.0, m[c] + v / AREA / maxf(d[c], 0.05))
			total_in_rain += v
			_wake.append(c)
	for c in _below_table:
		var surface_at := g[c] + d[c]
		if surface_at < table[c]:
			var v := minf((table[c] - surface_at) * SEEP_PER_S, MAX_SEEP_MS) * dt
			d[c] += v
			top[c] += v
			total_in_seep += v * AREA
			_wake.append(c)
	# The river in flood, coming in over the edges where it stands above the
	# water inside: over a broad weir, as the water leaving does.
	if river_stage > -1e6:
		var weir_in := WEIR * DX * sqrt(G)
		for c in _edges:
			var head := river_stage - top[c]
			if head <= 0.0 or river_stage <= g[c] + o[c]:
				continue
			var v := minf(weir_in * head * sqrt(head) * dt, head * AREA * 0.5)
			d[c] += v / AREA
			top[c] += v / AREA
			total_in_river += v
			_wake.append(c)
	# Gather the cells to work on: every wet cell and its neighbours.
	_stamp_n += 1
	var stamp := _stamp
	var tag := _stamp_n
	var work := PackedInt32Array()
	for c in active:
		if d[c] > WET_M and stamp[c] != tag:
			stamp[c] = tag
			work.append(c)
	for c in _wake:
		if d[c] > WET_M and stamp[c] != tag:
			stamp[c] = tag
			work.append(c)
	_wake.clear()
	var wet_count := work.size()
	var last_row := W * (W - 1)
	for k in wet_count:
		var c := work[k]
		var i := c % W
		if i > 0 and stamp[c - 1] != tag:
			stamp[c - 1] = tag
			work.append(c - 1)
		if i < W - 1 and stamp[c + 1] != tag:
			stamp[c + 1] = tag
			work.append(c + 1)
		if c >= W and stamp[c - W] != tag:
			stamp[c - W] = tag
			work.append(c - W)
		if c < last_row and stamp[c + W] != tag:
			stamp[c + W] = tag
			work.append(c + W)
	# The cells that have dried out since last step give their scraps up.
	for c in active:
		if stamp[c] != tag:
			total_lost += d[c] * AREA
			_dried.append(c)
			d[c] = 0.0
			top[c] = g[c] + o[c]
			a_fl[c] = 0.0
			a_fr[c] = 0.0
			a_fu[c] = 0.0
			a_fd[c] = 0.0
	var push := dt * G * DX
	var weir := WEIR * DX * sqrt(G)
	var stage := river_stage
	var hold := AREA / dt
	var rub := dt * FRICTION
	# 1. Outflows.
	for c in work:
		var h := d[c]
		# Only water moves: a film under WET_M stays where it is. (A cell that
		# is in the work only as a neighbour can have dry cells beside it that
		# are not, and anything sent to them would be lost.)
		if h <= WET_M:
			a_fl[c] = 0.0
			a_fr[c] = 0.0
			a_fu[c] = 0.0
			a_fd[c] = 0.0
			continue
		var i := c % W
		var here := top[c]
		var damp := 1.0 / (1.0 + rub / (h if h > 0.02 else 0.02))
		var l := 0.0
		var r := 0.0
		var u := 0.0
		var w := 0.0
		if i > 0:
			l = (a_fl[c] + push * (here - top[c - 1])) * damp
			if l < 0.0: l = 0.0
		if i < W - 1:
			r = (a_fr[c] + push * (here - top[c + 1])) * damp
			if r < 0.0: r = 0.0
		else:
			r = _over_edge(h, here, stage, weir)
		if c >= W:
			u = (a_fu[c] + push * (here - top[c - W])) * damp
			if u < 0.0: u = 0.0
		if c < last_row:
			w = (a_fd[c] + push * (here - top[c + W])) * damp
			if w < 0.0: w = 0.0
		else:
			w = _over_edge(h, here, stage, weir)
		var out := l + r + u + w
		if out > h * hold:
			var s := h * hold / out
			l *= s
			r *= s
			u *= s
			w *= s
		a_fl[c] = l
		a_fr[c] = r
		a_fu[c] = u
		a_fd[c] = w
	# 2. Depths, and what the water carries.
	var settle := 1.0 - dt / 240.0
	for c in work:
		var i := c % W
		var inflow := 0.0
		var carried := 0.0
		var f := 0.0
		if i > 0:
			f = a_fr[c - 1]
			if f > 0.0:
				inflow += f
				carried += f * m[c - 1]
		if i < W - 1:
			f = a_fl[c + 1]
			if f > 0.0:
				inflow += f
				carried += f * m[c + 1]
		else:
			total_out_edge += a_fr[c] * dt
		if c >= W:
			f = a_fd[c - W]
			if f > 0.0:
				inflow += f
				carried += f * m[c - W]
		if c < last_row:
			f = a_fu[c + W]
			if f > 0.0:
				inflow += f
				carried += f * m[c + W]
		else:
			total_out_edge += a_fd[c] * dt
		var out := a_fl[c] + a_fr[c] + a_fu[c] + a_fd[c]
		var before := d[c]
		if inflow == 0.0 and out == 0.0:
			continue
		var kept := before - out / hold
		if kept < 0.0: kept = 0.0
		var after := before + (inflow - out) / hold
		if after < 0.0: after = 0.0
		if after > 1e-6:
			# Silt settles out of still water over a few minutes.
			var silt := (m[c] * kept + carried / hold) / after * settle
			m[c] = 1.0 if silt > 1.0 else silt
		# Standing water soaks into the ground under it, unless the ground
		# water is already up to it.
		if after > 0.0 and creek_bed[c] == 0 and g[c] + after > table[c]:
			var soak: float = float(SOAK_MS[EARTH.KIND_ORDER[kind[c]]]) * dt
			if soak > after: soak = after
			after -= soak
			total_out_soak += soak * AREA
		d[c] = after
		top[c] = g[c] + o[c] + after
	active = work
	depth = d
	sf = top
	fl = a_fl
	fr = a_fr
	fu = a_fu
	fd = a_fd
	mud = m
	_stamp = stamp

# --- reading the water ------------------------------------------------------

func _cell_at_world(world: Vector3) -> int:
	if earth == null:
		return -1
	var p: Vector3 = earth.to_local(world)
	var i := int(floor((p.x - EARTH.GRID_MIN.x) / DX))
	var j := int(floor((p.z - EARTH.GRID_MIN.y) / DX))
	if i < 0 or j < 0 or i >= W or j >= W:
		return -1
	return j * W + i

# Water past the grid - the river out in the country - as the countryside
# gives it (countryside.gd sets these): its top over (x, z), -INF where dry,
# and its current.
static var outer_surface := Callable()
static var outer_flow := Callable()

func depth_at(world: Vector3) -> float:
	var c := _cell_at_world(world)
	return depth[c] if c >= 0 else 0.0

# The water's surface over a point in world space, or -INF where it is dry.
func surface_at(world: Vector3) -> float:
	var c := _cell_at_world(world)
	if c < 0 and outer_surface.is_valid():
		return float(outer_surface.call(world.x, world.z))
	if c < 0 or depth[c] <= WET_M:
		return -INF
	return earth.global_position.y + ground[c] + held[c] + depth[c]

func velocity_of(c: int) -> Vector2:
	var h := depth[c]
	if h <= WET_M:
		return Vector2.ZERO
	var i := c % W
	var x := fr[c] - fl[c]
	var z := fd[c] - fu[c]
	if i > 0: x += fr[c - 1]
	if i < W - 1: x -= fl[c + 1]
	if c >= W: z += fd[c - W]
	if c < W * (W - 1): z -= fu[c + W]
	return Vector2(x, z) * 0.5 / (DX * maxf(h, 0.05))

func velocity_at(world: Vector3) -> Vector2:
	var c := _cell_at_world(world)
	if c < 0 and outer_flow.is_valid():
		return outer_flow.call(world.x, world.z)
	return velocity_of(c) if c >= 0 else Vector2.ZERO

# Every cell, not just the wet ones: rain gathering in a low point is
# counted from its first fraction of a millimetre.
func volume_m3() -> float:
	var total := 0.0
	for c in W * W:
		total += depth[c]
	return total * AREA

# What has come in less what has gone out, against what is here: zero when
# the books balance.
# Water over an edge cell's outer side: a free fall while the river is
# below the ground there, and once it is up, only the head above it.
static func _over_edge(h: float, here: float, stage: float, weir: float) -> float:
	var bed := here - h
	if stage <= bed:
		return weir * h * sqrt(h)
	var head := here - stage
	if head <= 0.0:
		return 0.0
	return weir * head * sqrt(head)

func budget_error_m3() -> float:
	return volume_m3() - (total_in_creek + total_in_rain + total_in_seep + total_in_river
		- total_out_edge - total_out_soak - total_lost)

# --- things in the way --------------------------------------------------------

# A body the water goes round: its boxes (the box round each collision
# shape) are stood on the bed wherever they cover half a cell or more.
# Anything thinner than OBSTACLE_MIN_M across - a fence post, a wire, a rail
# - lets the water by, as it would.
func add_obstacle(body: CollisionObject3D) -> void:
	if _known.has(body.get_instance_id()):
		return
	_known[body.get_instance_id()] = true
	var shapes: Array = []
	for child in body.get_children():
		var shape := child as CollisionShape3D
		if shape == null or shape.shape == null or shape.disabled:
			continue
		# A surface to drive on (the lanes, the drivable country) is ground,
		# not something standing in the water's way: its bounding box would
		# stand a wall as high as its highest hill over the whole world.
		if shape.shape is ConcavePolygonShape3D:
			continue
		var box: AABB
		if shape.shape is BoxShape3D:
			var size: Vector3 = (shape.shape as BoxShape3D).size
			box = AABB(-size * 0.5, size)
		elif shape.shape is CylinderShape3D:
			var cyl := shape.shape as CylinderShape3D
			box = AABB(Vector3(-cyl.radius * 0.85, -cyl.height * 0.5, -cyl.radius * 0.85),
				Vector3(cyl.radius * 1.7, cyl.height, cyl.radius * 1.7))
		else:
			var mesh := shape.shape.get_debug_mesh()
			if mesh == null:
				continue
			box = mesh.get_aabb()
		if minf(box.size.x, box.size.z) < OBSTACLE_MIN_M and minf(box.size.x, box.size.y) < OBSTACLE_MIN_M:
			continue
		shapes.append([shape.transform, box])
	if shapes.is_empty():
		return
	_obstacles.append({"body": body, "id": body.get_instance_id(), "shapes": shapes, "xf": Transform3D(),
		"cells": PackedInt32Array(), "tops": PackedFloat32Array(), "placed": false})

func remove_obstacle(body: CollisionObject3D) -> void:
	for k in _obstacles.size():
		if _obstacles[k]["body"] == body:
			_restand(_obstacles[k]["cells"], k)
			_obstacles.remove_at(k)
			_known.erase(body.get_instance_id())
			return

# Where an obstacle stands and how high, worked out afresh.
func _footprint(entry: Dictionary) -> void:
	var body: Node3D = entry["body"]
	var cells := PackedInt32Array()
	var tops := PackedFloat32Array()
	var base_y: float = earth.global_position.y
	var to_earth: Transform3D = earth.global_transform.affine_inverse()
	for pair in entry["shapes"]:
		var xf: Transform3D = to_earth * body.global_transform * Transform3D(pair[0])
		var box: AABB = pair[1]
		var reach: AABB = xf * box
		var top_y: float = reach.end.y
		var inv := xf.affine_inverse()
		var i0 := int(floor((reach.position.x - EARTH.GRID_MIN.x) / DX))
		var i1 := int(floor((reach.end.x - EARTH.GRID_MIN.x) / DX))
		var j0 := int(floor((reach.position.z - EARTH.GRID_MIN.y) / DX))
		var j1 := int(floor((reach.end.z - EARTH.GRID_MIN.y) / DX))
		if i1 < 0 or j1 < 0 or i0 >= W or j0 >= W:
			continue
		for j in range(maxi(j0, 0), mini(j1, W - 1) + 1):
			for i in range(maxi(i0, 0), mini(i1, W - 1) + 1):
				var c := j * W + i
				var mid := _local(c)
				var covered := 0
				for q in 4:
					var at := Vector2(mid.x + (0.25 if q & 1 else -0.25) * DX,
						mid.y + (0.25 if q & 2 else -0.25) * DX)
					var local: Vector3 = inv * Vector3(at.x, top_y - 0.05, at.y)
					if local.x >= box.position.x and local.x <= box.end.x \
							and local.z >= box.position.z and local.z <= box.end.z:
						covered += 1
				if covered < 2:
					continue
				var soil := ground[c] - solid[c]
				var above := top_y - soil
				if above <= 0.02:
					continue
				cells.append(c)
				tops.append(above)
	entry["cells"] = cells
	entry["tops"] = tops
	entry["xf"] = body.global_transform
	entry["placed"] = true

# Each cell takes the highest thing standing on it.
func _restand(cells: PackedInt32Array, skip := -1) -> void:
	for c in cells:
		var best := 0.0
		for k in _obstacles.size():
			if k == skip:
				continue
			var entry: Dictionary = _obstacles[k]
			var at: int = (entry["cells"] as PackedInt32Array).find(c)
			if at >= 0:
				best = maxf(best, (entry["tops"] as PackedFloat32Array)[at])
		if absf(best - solid[c]) < 0.005:
			continue
		var soil := ground[c] - solid[c]
		solid[c] = best
		ground[c] = soil + best
		sf[c] = ground[c] + held[c] + depth[c]
		if depth[c] > WET_M:
			mud[c] = minf(1.0, mud[c] + 0.3)
		_wake.append(c)
		_dirty_round(c)
		_catch_dirty = true

func _stand_obstacles() -> void:
	if earth == null:
		return
	for body in loose:
		if is_instance_valid(body) and body is CollisionObject3D:
			add_obstacle(body)
	var changed := PackedInt32Array()
	var k := 0
	while k < _obstacles.size():
		var entry: Dictionary = _obstacles[k]
		var body = entry["body"]
		if not is_instance_valid(body) or not (body as Node3D).is_inside_tree():
			changed.append_array(entry["cells"])
			_known.erase(entry["id"])
			_obstacles.remove_at(k)
			continue
		var xf: Transform3D = (body as Node3D).global_transform
		var last: Transform3D = entry["xf"]
		if not entry["placed"] or xf.origin.distance_squared_to(last.origin) > 0.0025 \
				or not xf.basis.is_equal_approx(last.basis):
			changed.append_array(entry["cells"])
			_footprint(entry)
			changed.append_array(entry["cells"])
		k += 1
	if not changed.is_empty():
		_restand(changed)

# --- machines in the water --------------------------------------------------

# A body that can go into the water. Its hull is the box round its own
# collision shapes; `fill` is how much of that box is solid - what pushes
# water aside and what floats.
func add_body(body: RigidBody3D, fill: float, spray_size := 1.0) -> void:
	var box := AABB()
	var first := true
	for child in body.get_children():
		var shape := child as CollisionShape3D
		if shape == null or shape.shape == null or shape.disabled:
			continue
		var mesh := shape.shape.get_debug_mesh()
		if mesh == null:
			continue
		var part: AABB = shape.transform * mesh.get_aabb()
		box = part if first else box.merge(part)
		first = false
	if first:
		box = AABB(Vector3(-0.6, 0.0, -1.0), Vector3(1.2, 0.8, 2.0))
	# Wheels and tracks are in the water before the bodywork is: the hull
	# reaches down to the ground the machine stands on.
	if earth != null and earth.has_position(body.global_position):
		var floor_at: Vector3 = body.global_transform.affine_inverse() * Vector3(body.global_position.x,
			earth.surface_height(body.global_position), body.global_position.z)
		if floor_at.y < box.position.y:
			box.size.y += box.position.y - floor_at.y
			box.position.y = floor_at.y
	var spray := _make_spray("Spray_" + body.name, spray_size)
	add_child(spray)
	bodies.append({"body": body, "box": box, "fill": fill, "spray": spray,
		"wet": 0.0, "drag": Vector3.ZERO, "lift": 0.0})

# The hulls push the water aside: under a hull the bed is lifted by the
# part of it that is under water, so the water stands up round it - a bow
# wave going in, a trough behind it coming out - with not a litre made or
# lost.
func _hold_bodies() -> void:
	for c in _held_cells:
		if held[c] != 0.0:
			held[c] = 0.0
			sf[c] = ground[c] + depth[c]
			_wake.append(c)
	_held_cells.clear()
	for entry in bodies:
		var body: RigidBody3D = entry["body"]
		if not is_instance_valid(body) or float(entry["wet"]) <= 0.0:
			continue
		var box: AABB = entry["box"]
		var xf := body.global_transform
		var centre: Vector3 = xf * box.get_center()
		var reach := box.size.length() * 0.5
		var a := _cell_at_world(centre - Vector3(reach, 0, reach))
		var b := _cell_at_world(centre + Vector3(reach, 0, reach))
		if a < 0 or b < 0:
			continue
		var inv := xf.affine_inverse()
		var bottom: float = (xf * box.position).y
		var top: float = bottom + box.size.y
		var fill: float = entry["fill"]
		var moving := body.linear_velocity.length() > 0.3
		for j in range(a / W, b / W + 1):
			for i in range(a % W, b % W + 1):
				var c := j * W + i
				if depth[c] <= WET_M:
					continue
				var p := _local(c)
				var world: Vector3 = earth.to_global(Vector3(p.x, ground[c], p.y))
				var inside: Vector3 = inv * world
				if not box.grow(0.05).has_point(Vector3(inside.x, box.get_center().y, inside.z)):
					continue
				var base: float = earth.global_position.y + ground[c]
				var water_top := base + depth[c] + held[c]
				var under := maxf(0.0, minf(water_top, top) - maxf(bottom, base))
				held[c] = maxf(held[c], fill * under)
				sf[c] = ground[c] + held[c] + depth[c]
				_held_cells.append(c)
				_wake.append(c)
				if moving:
					mud[c] = minf(1.0, mud[c] + 0.08)

# Buoyancy and drag, every physics tick, at the four corners of each hull.
func _apply_forces() -> void:
	for entry in bodies:
		var body: RigidBody3D = entry["body"]
		if not is_instance_valid(body):
			continue
		var box: AABB = entry["box"]
		var xf := body.global_transform
		var lift := 0.0
		var drag := Vector3.ZERO
		var wet := 0.0
		var corners := [Vector3(box.position.x, box.position.y, box.position.z),
			Vector3(box.end.x, box.position.y, box.position.z),
			Vector3(box.position.x, box.position.y, box.end.z),
			Vector3(box.end.x, box.position.y, box.end.z)]
		var quarter := box.size.x * box.size.z * 0.25
		var forces: Array = []
		for corner in corners:
			var at: Vector3 = xf * corner
			var top := surface_at(at)
			if top == -INF:
				continue
			var sunk := clampf(top - at.y, 0.0, box.size.y)
			if sunk <= 0.0:
				continue
			wet = maxf(wet, sunk)
			var flow := velocity_at(at)
			var rel: Vector3 = body.linear_velocity + body.angular_velocity.cross(at - body.global_position) \
				- Vector3(flow.x, 0.0, flow.y)
			var up := RHO * G * quarter * sunk * float(entry["fill"])
			# Quadratic drag on the part in the water: across the flow on the
			# side it presents, and a heavier damping on rising and falling.
			var side := sqrt(quarter) * sunk
			var horizontal := Vector3(rel.x, 0.0, rel.z)
			var f := Vector3.UP * up - horizontal * horizontal.length() * 0.5 * RHO * 1.1 * side \
				- Vector3.UP * rel.y * absf(rel.y) * 0.5 * RHO * 1.2 * quarter * minf(1.0, sunk * 4.0)
			forces.append([f, at])
			lift += up
			drag += f - Vector3.UP * up
		entry["wet"] = wet
		var spray: GPUParticles3D = entry["spray"]
		if forces.is_empty():
			entry["lift"] = 0.0
			entry["drag"] = Vector3.ZERO
			spray.amount_ratio = 0.0
			spray.emitting = false
			continue
		# Never more than most of the machine's weight: water lightens and
		# slows a machine, it does not throw it.
		var limit := body.mass * G * 0.85
		var total := Vector3.ZERO
		for pair in forces:
			total += pair[0]
		var scale := minf(1.0, limit / maxf(total.length(), 1.0))
		for pair in forces:
			body.apply_force(pair[0] * scale, pair[1] - body.global_position)
		entry["lift"] = lift * scale
		entry["drag"] = drag * scale
		var speed := Vector2(body.linear_velocity.x, body.linear_velocity.z).length()
		var throw := clampf((speed - 0.25) / 2.0, 0.0, 1.0) * clampf(wet / 0.25, 0.0, 1.0)
		spray.emitting = throw > 0.02
		spray.amount_ratio = throw
		var ahead := body.linear_velocity
		ahead.y = 0.0
		var front: Vector3 = xf * box.get_center()
		if speed > 0.1:
			front += ahead.normalized() * box.size.z * 0.45
		spray.global_position = Vector3(front.x, surface_at(front) if surface_at(front) != -INF else front.y, front.z)

# A point that splashes when it goes in and drips when it comes out: the
# bucket, the blade.
func watch_point(key: String, world: Vector3) -> void:
	var top := surface_at(world)
	var under := top != -INF and world.y < top
	var was: Dictionary = watch.get(key, {"under": false, "at": world, "drip": 0.0})
	var speed: float = (world.y - Vector3(was["at"]).y) * 120.0
	if under and not bool(was["under"]) and speed < -0.4:
		_burst(Vector3(world.x, top, world.z), clampf(-speed * 0.4, 0.3, 1.0))
		var c := _cell_at_world(world)
		if c >= 0:
			mud[c] = 1.0
	var drip: float = was["drip"]
	if not under and bool(was["under"]):
		drip = 1.8
	drip = maxf(0.0, drip - 1.0 / 120.0)
	if not drips.has(key):
		var fx := _make_drip("Drip_" + key)
		add_child(fx)
		drips[key] = fx
	var stream: GPUParticles3D = drips[key]
	stream.emitting = drip > 0.0
	if drip > 0.0:
		stream.global_position = world + Vector3(0, -0.1, 0)
	watch[key] = {"under": under, "at": world, "drip": drip}

func _splash_at(c: int) -> void:
	var p := _local(c)
	_burst(earth.to_global(Vector3(p.x, ground[c] + depth[c], p.y)), 0.6)

# A splash: the next of a few one-shot emitters, moved to the spot and
# fired. Bursts in quick succession each get their own.
func _burst(at: Vector3, size: float) -> void:
	if splash_pool.is_empty():
		return
	var fx := splash_pool[_splash_next]
	_splash_next = (_splash_next + 1) % splash_pool.size()
	fx.global_position = at
	fx.amount_ratio = clampf(size, 0.1, 1.0)
	fx.restart()
	fx.emitting = true

# --- drawing it -------------------------------------------------------------

func _build_visuals() -> void:
	surface = Node3D.new()
	surface.name = "WaterSurface"
	add_child(surface)
	water_material = ShaderMaterial.new()
	water_material.shader = water_shader()
	_piece_dirty.resize(PIECES * PIECES)
	_piece_dirty.fill(0)
	_drawn.fill(-1000.0)
	for k in PIECES * PIECES:
		var piece := MeshInstance3D.new()
		piece.name = "Water_%d_%d" % [k % PIECES, k / PIECES]
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		piece.material_override = water_material
		surface.add_child(piece)
		_pieces.append(piece)
	for n in 4:
		var fx := _make_burst("WaterSplash%d" % n)
		add_child(fx)
		splash_pool.append(fx)

func _droplet_material(size: float) -> StandardMaterial3D:
	var look := StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	look.vertex_color_use_as_albedo = true
	look.albedo_color = Color(0.86, 0.90, 0.88, 0.75)
	look.albedo_texture = _soft_dot()
	return look

static var _dot: Texture2D
static func _soft_dot() -> Texture2D:
	if _dot != null:
		return _dot
	var image := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var r := Vector2(x - 15.5, y - 15.5).length() / 15.5
			image.set_pixel(x, y, Color(1, 1, 1, clampf(1.0 - r, 0.0, 1.0) ** 1.6))
	_dot = ImageTexture.create_from_image(image)
	return _dot

func _make_burst(label: String) -> GPUParticles3D:
	var fx := GPUParticles3D.new()
	fx.name = label
	fx.amount = 40
	fx.lifetime = 1.1
	fx.one_shot = true
	fx.explosiveness = 0.92
	fx.emitting = false
	fx.local_coords = false
	fx.visibility_aabb = AABB(Vector3(-4, -2, -4), Vector3(8, 6, 8))
	var motion := ParticleProcessMaterial.new()
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	motion.emission_sphere_radius = 0.4
	motion.direction = Vector3.UP
	motion.spread = 35.0
	motion.initial_velocity_min = 1.4
	motion.initial_velocity_max = 3.6
	motion.gravity = Vector3(0, -9.8, 0)
	motion.scale_min = 0.5
	motion.scale_max = 1.4
	motion.color_ramp = _fade()
	fx.process_material = motion
	var quad := QuadMesh.new()
	quad.size = Vector2(0.24, 0.24)
	quad.material = _droplet_material(1.0)
	fx.draw_pass_1 = quad
	return fx

func _make_drip(label: String) -> GPUParticles3D:
	var fx := GPUParticles3D.new()
	fx.name = label
	fx.amount = 36
	fx.lifetime = 0.8
	fx.emitting = false
	fx.local_coords = false
	fx.visibility_aabb = AABB(Vector3(-2, -6, -2), Vector3(4, 8, 4))
	var motion := ParticleProcessMaterial.new()
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	motion.emission_box_extents = Vector3(0.6, 0.05, 0.25)
	motion.direction = Vector3.DOWN
	motion.initial_velocity_min = 0.0
	motion.initial_velocity_max = 0.4
	motion.gravity = Vector3(0, -9.8, 0)
	motion.color_ramp = _fade()
	fx.process_material = motion
	var quad := QuadMesh.new()
	quad.size = Vector2(0.06, 0.11)
	quad.material = _droplet_material(1.0)
	fx.draw_pass_1 = quad
	return fx

static func _fade() -> GradientTexture1D:
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.85))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	return ramp

func _make_spray(label: String, size: float) -> GPUParticles3D:
	var fx := GPUParticles3D.new()
	fx.name = label
	fx.amount = 90
	fx.lifetime = 0.9
	fx.local_coords = false
	fx.emitting = false
	fx.amount_ratio = 0.0
	fx.visibility_aabb = AABB(Vector3(-8, -3, -8), Vector3(16, 8, 16))
	var motion := ParticleProcessMaterial.new()
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	motion.emission_box_extents = Vector3(0.7 * size, 0.05, 0.4 * size)
	motion.direction = Vector3.UP
	motion.spread = 55.0
	motion.initial_velocity_min = 1.0
	motion.initial_velocity_max = 2.6
	motion.gravity = Vector3(0, -9.8, 0)
	motion.scale_min = 0.6
	motion.scale_max = 1.6
	motion.color_ramp = _fade()
	fx.process_material = motion
	var quad := QuadMesh.new()
	quad.size = Vector2(0.28, 0.28) * size
	quad.material = _droplet_material(size)
	fx.draw_pass_1 = quad
	return fx

# The surface: one quad per wet cell, corners shared and set to the mean
# surface of the wet cells round them, plus a skirt one cell into the dry
# ground that dives under it, so the shore is wherever the ground rises
# through the water rather than a stepped edge. Only pieces whose water has
# moved by more than a few millimetres are rebuilt, a few at a time; the
# shader animates the rest.
func rebuild_mesh(everything := true) -> void:
	if surface == null:
		return
	for c in active:
		var shown := depth[c] > SHOW_M and held[c] <= 0.0
		var want := sf[c] if shown else -1000.0
		if absf(want - _drawn[c]) > 0.004:
			_dirty_round(c)
	for c in _dried:
		if _drawn[c] > -999.0:
			_dirty_round(c)
	_dried.clear()
	var budget := 1000000 if everything else 5
	for k in _piece_dirty.size():
		if _piece_dirty[k] == 0:
			continue
		_piece_dirty[k] = 0
		_build_piece(k)
		budget -= 1
		if budget <= 0:
			break

func _dirty_round(c: int) -> void:
	var i := c % W
	var j := c / W
	for q in [Vector2i(0, 0), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
		var ni: int = clampi(i + q.x, 0, W - 1)
		var nj: int = clampi(j + q.y, 0, W - 1)
		_piece_dirty[(nj / PIECE) * PIECES + ni / PIECE] = 1

func _shown(c: int) -> bool:
	return depth[c] > SHOW_M and held[c] <= 0.0

func _build_piece(k: int) -> void:
	var i0 := (k % PIECES) * PIECE
	var j0 := (k / PIECES) * PIECE
	var i1 := mini(i0 + PIECE, W)
	var j1 := mini(j0 + PIECE, W)
	var span := PIECE + 1
	var corner := PackedInt32Array()
	corner.resize(span * span)
	corner.fill(-1)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	var flows := PackedVector2Array()
	var index := PackedInt32Array()
	for j in range(j0, j1):
		for i in range(i0, i1):
			var c := j * W + i
			var draw := _shown(c)
			_drawn[c] = sf[c] if draw else -1000.0
			if not draw:
				# Skirt: a dry cell beside a wet one.
				if not ((i > 0 and _shown(c - 1)) or (i < W - 1 and _shown(c + 1))
						or (j > 0 and _shown(c - W)) or (j < W - 1 and _shown(c + W))):
					continue
			var ids := PackedInt32Array([0, 0, 0, 0])
			for q in 4:
				var ci := i + (q & 1)
				var cj := j + (q >> 1)
				var key := (cj - j0) * span + (ci - i0)
				if corner[key] < 0:
					corner[key] = verts.size()
					_corner_vertex(ci, cj, verts, normals, colours, flows)
				ids[q] = corner[key]
			index.append_array(PackedInt32Array([ids[0], ids[1], ids[2], ids[1], ids[3], ids[2]]))
	var piece := _pieces[k]
	if index.is_empty():
		piece.mesh = null
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_TEX_UV] = flows
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	piece.mesh = mesh

func _corner_vertex(ci: int, cj: int, verts: PackedVector3Array, normals: PackedVector3Array,
		colours: PackedColorArray, flows: PackedVector2Array) -> void:
	var top := 0.0
	var low := INF
	var deep := 0.0
	var fast := 0.0
	var silt := 0.0
	var flow := Vector2.ZERO
	var n := 0
	var shore := 0
	var struck := 0.0
	for q in 4:
		var i := ci - 1 + (q & 1)
		var j := cj - 1 + (q >> 1)
		if i < 0 or j < 0 or i >= W or j >= W:
			continue
		var c := j * W + i
		low = minf(low, ground[c] - solid[c])
		if depth[c] > SHOW_M and held[c] <= 0.0:
			top += ground[c] + depth[c] + _bow(c)
			deep += depth[c]
			var v := velocity_of(c)
			flow += v
			fast = maxf(fast, v.length())
			silt += mud[c]
			struck = maxf(struck, _bow(c))
			n += 1
		else:
			shore += 1
	var x: float = EARTH.GRID_MIN.x + (float(SPAN * ci) - 0.5) * EARTH.CELL
	var z: float = EARTH.GRID_MIN.y + (float(SPAN * cj) - 0.5) * EARTH.CELL
	if n == 0:
		verts.append(Vector3(x, low - 0.08, z))
		normals.append(Vector3.UP)
		colours.append(Color(0, 0, 0, 1))
		flows.append(Vector2.ZERO)
		return
	var fn := float(n)
	verts.append(Vector3(x, top / fn, z))
	normals.append(Vector3.UP)
	# r depth, g speed, b silt, a foam at the shore and in fast water.
	var foam := clampf(float(shore) * 0.25 + (fast - 0.9) * 0.4 + struck * 3.0, 0.0, 1.0)
	colours.append(Color(clampf(deep / fn / 2.0, 0, 1), clampf(fast / 2.0, 0, 1), silt / fn, foam))
	flows.append(flow / fn)

# Water running at something standing in it heaps up on the face it strikes:
# the velocity head, v^2/2g, which is where the moving water's energy goes
# when it is brought up short. Drawn (doubled - a few centimetres reads as
# nothing at this scale) and frothed; the solver already banks the water
# up behind it.
func _bow(c: int) -> float:
	var v := velocity_of(c)
	var speed := v.length()
	if speed < 0.15:
		return 0.0
	var i := c % W
	var hit := 0.0
	var here := ground[c] + depth[c]
	if v.x > 0.0 and i < W - 1 and solid[c + 1] > 0.0 and ground[c + 1] > here:
		hit = maxf(hit, v.x / speed)
	if v.x < 0.0 and i > 0 and solid[c - 1] > 0.0 and ground[c - 1] > here:
		hit = maxf(hit, -v.x / speed)
	if v.y > 0.0 and c < W * (W - 1) and solid[c + W] > 0.0 and ground[c + W] > here:
		hit = maxf(hit, v.y / speed)
	if v.y < 0.0 and c >= W and solid[c - W] > 0.0 and ground[c - W] > here:
		hit = maxf(hit, -v.y / speed)
	if hit <= 0.0:
		return 0.0
	return minf(speed * speed / (2.0 * G) * 2.0 * hit, 0.15)

static func water_shader() -> Shader:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode blend_mix, cull_disabled, unshaded, shadows_disabled, depth_draw_opaque;
uniform float rain = 0.0;
uniform float daylight = 1.0;
uniform vec3 sky_colour : source_color = vec3(0.56, 0.67, 0.78);
uniform vec3 sun_direction = vec3(0.45, 0.62, 0.64);
uniform vec3 clear_shallow : source_color = vec3(0.27, 0.33, 0.22);
uniform vec3 clear_deep : source_color = vec3(0.06, 0.12, 0.11);
uniform vec3 silty : source_color = vec3(0.40, 0.32, 0.21);
varying vec3 world;
varying vec4 data;
varying vec2 flow;
float hash21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
    vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash21(i), hash21(i + vec2(1, 0)), f.x),
        mix(hash21(i + vec2(0, 1)), hash21(i + vec2(1, 1)), f.x), f.y);
}
float streaks(vec2 p) {
    return vnoise(p * 0.7) * 0.5 + vnoise(p * 1.9 + 1.7) * 0.3 + vnoise(p * 4.3 + 3.1) * 0.2;
}
// Rings spreading where drops land: one per cell, each at its own moment.
float drops(vec2 p, float t) {
    vec2 cell = floor(p);
    float ring = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 c = cell + vec2(float(x), float(y));
            float h = hash21(c);
            vec2 centre = c + vec2(h, fract(h * 13.7));
            float age = fract(t * (0.8 + h * 0.6) + h);
            float r = length(p - centre) - age * 0.9;
            ring += (1.0 - age) * smoothstep(0.07, 0.0, abs(r));
        }
    }
    return ring;
}
void vertex() {
    world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    data = COLOR;
    flow = UV;
}
void fragment() {
    float deep = data.r * 2.0;
    float speed = data.g * 2.0;
    float silt = clamp(data.b, 0.0, 1.0);
    // Flow-mapped streaks: the same pattern dragged along the current in two
    // phases, cross-faded so it never stretches out.
    float t = TIME * 0.45;
    float a = fract(t);
    float b = fract(t + 0.5);
    vec2 p = world.xz;
    float s = mix(streaks(p - flow * a * 1.6), streaks(p - flow * b * 1.6 + 0.37), abs(1.0 - 2.0 * a));
    float ripple = rain * (drops(p * 1.4, TIME) + drops(p * 2.3 + 5.1, TIME * 1.3) * 0.7);
    vec3 n = normalize(vec3((s - 0.5) * 0.10 * min(speed, 1.5) + ripple * 0.10,
        1.0, (vnoise(p * 1.3 + t) - 0.5) * 0.06 + ripple * 0.08));
    vec3 v = normalize(CAMERA_POSITION_WORLD - world);
    float fresnel = pow(1.0 - clamp(dot(n, v), 0.0, 1.0), 5.0);
    vec3 body = mix(clear_shallow, clear_deep, smoothstep(0.05, 1.6, deep));
    body = mix(body, silty, silt * 0.85);
    // The sky in it at a glancing look, darker water looking down into it.
    vec3 col = mix(body, sky_colour * daylight, fresnel * 0.45 * (1.0 - silt * 0.4));
    // A slow, broad shimmer of light and dark along the current.
    col *= 0.92 + 0.16 * s;
    float glint = pow(max(dot(reflect(-normalize(sun_direction), n), v), 0.0), 90.0);
    col += vec3(1.0, 0.95, 0.82) * glint * 0.9 * daylight * (1.0 - rain);
    // Broken water: at the shore, over fast shallows, and where it riffles.
    float foam = clamp(data.a, 0.0, 1.0);
    foam += smoothstep(0.85, 1.6, speed) * smoothstep(0.55, 0.0, deep) * 0.6;
    foam *= smoothstep(0.35, 0.75, s + 0.15);
    col = mix(col, vec3(0.86, 0.88, 0.84) * daylight, clamp(foam, 0.0, 0.8));
    col *= mix(1.0, daylight, 0.6);
    ALBEDO = col;
    float clear = smoothstep(0.0, 0.22, deep);
    ALPHA = clamp(0.40 + 0.55 * clear + fresnel * 0.2 + foam * 0.5, 0.0, 0.97);
}
"""
	return shader
