# Bounded hybrid earthmoving terrain: conserved heightfield + moving soil parcels.
# Godot 4.6/Jolt compatible. NO full DEM/SPH or excavator attachment calibration.
extends Node3D

const GROUND_TEX = preload("res://landworks/scripts/ground_textures.gd")
const BATCH = preload("res://landworks/scripts/soil/material_batch.gd")
const PROBE = preload("res://landworks/scripts/frame_probe.gd")
# How wet the ground is from rain, 0..1, set by the weather; and the surface
# water, for whether a point is under it. Both soften the grip a little.
var wetness := 0.0
var water: Node3D
var material_mechanics := false # Enabled by the playable sandbox; legacy fixtures remain available.
var columns: Array[MaterialBatch] = []
var bucket_inventory := MaterialBatch.new()
var offsite_inventory := MaterialBatch.new()
# The dozer blade never carries material: it holds a cut only for the tick in
# which it pushes it back out in front. Its own store keeps blade spoil from
# mixing with whatever the bucket happens to be carrying, and mass_totals()
# counts it, so a push is conserved like every other movement.
var blade_inventory := MaterialBatch.new()
var containers: Array[Dictionary] = []
var initial_mass: Dictionary = {}
var terrain_revision := 0
var last_receipt_id := 0
var rejected_cuts := 0
var partial_cuts := 0

# Mutable soil spans the full 140 m playable yard. The 45 cm cells trade some
# fine bucket-edge detail for a world-scale deformable heightfield; chunked
# updates keep edits local, and the grass is generated in the same chunks so
# cut ground never leaves floating blades behind.
const N := 313
const CELL := 0.45
const GRID_MIN := Vector2(-70.2, -50.0)
# Recess the unloaded heightmap 3 cm below the flat Jolt yard.
# Previously the 45mm collision lip at the boundary could arrest rigid
# box-track edges; the inset permits a level ingress, while real banks still
# rise naturally above the yard.
const BASE_HEIGHT := -0.03
# Ten metres of digging. Depth is nearly free - it is a value per cell, not
# more cells - and it is well past what the machine reaches from the surface,
# so getting down there means cutting a ramp or benching in.
const BEDROCK_HEIGHT := -10.0
# Which shape of countryside the ground ships with. A saved site from a
# different landform is refused, the same as one from a different grid: the
# rolling paddocks would otherwise be poured back as flat ground.
const LANDFORM := 3
# The working yard the rolling ground stays out of, in plan, in this node's
# own frame (the sandbox sets it 20 m north, so z 68 here is z 48 in the
# world). Everything the tests cut, push and measure, and the stacked block
# groups, are inside it, and inside it the ground is exactly as it was
# before the hills. They start past the fences.
const YARD_HALF_X := 46.0
const YARD_SOUTH_Z := 68.0
const HILL_FEATHER_M := 14.0
const HILL_HEIGHT_M := 1.8
const EDGE_FLAT_M := 2.5
const EDGE_FADE_M := 16.0
# The ground the countryside lies at before anyone touches it. Grass grows
# where the surface is still at this level, so a hillside reads as meadow
# and a cut into one as bare soil.
var meadow_level: PackedFloat32Array

# What is under the surface, as depths below grade rather than zones across
# the pad. Dig down and what comes up in the bucket changes.
#
# Each entry is the level its layer reaches DOWN to. The last one runs to
# bedrock. Rock is the floor of the dig in practice: its cut pressure is far
# past what an eight-tonne machine develops at the tooth, so the bucket rides
# on it instead of cutting it, which is what bedrock does on a real site.
const STRATA := [
    {"to": -0.35, "kind": "topsoil"},
    {"to": -3.20, "kind": "clay"},
    {"to": -6.40, "kind": "gravel"},
    {"to": -10.0, "kind": "rock"},
]
# Smaller sub-litre parcels model aggregate flow more convincingly.
# Mobile volume is conserved; particles remain non-interacting proxies.
const MAX_PARTICLES := 800
const PARCEL_M3 := 0.00075
# The 1.05 m fitted GP bucket. The V15D model ships a 0.574 m bucket (0.28
# m3 heaped), but the larger one is kept by choice (2026-12-16).
const MAX_BUCKET_M3 := 1.15
const GRAVITY := 9.81
# Maximum persistent tread deformation by material. These are game-scale
# bearing/shear assumptions, not site measurements; the rut is formed by
# moving conserved soil to the shoulders rather than deleting a heightfield.
const TRACK_RUT_LIMIT_M := {"topsoil":0.105, "clay":0.075,
    "gravel":0.040, "rock":0.004}
const TRACK_RUT_PER_CELL_M := 0.008
# Steepest in-situ face the 0.225 m grid represents (true vertical is not
# resolvable on a heightfield).
const MAX_FACE_DEG := 85.0
# Legacy (non-mechanics) cutting edge allowance kept for old fixtures only.
const LEGACY_EDGE_DROP_M := 0.045

const SOIL_TYPES := {
    "topsoil": {"density": 1350.0, "repose_deg": 33.0,
        "cut_pressure_pa": 36000.0, "flow_drag": 1.1, "tint": Color("#5a4129")},
    "gravel": {"density": 1700.0, "repose_deg": 36.0,
        "cut_pressure_pa": 34000.0, "flow_drag": 1.3, "tint": Color("#8e7458")},
    "clay": {"density": 1850.0, "repose_deg": 48.0,
        "cut_pressure_pa": 65000.0, "flow_drag": 3.8, "tint": Color("#9a5a38")},
    # Steep, heavy and effectively uncuttable by this machine.
    "rock": {"density": 2400.0, "repose_deg": 60.0,
        "cut_pressure_pa": 900000.0, "flow_drag": 9.0, "tint": Color("#6f6a64")}
}
# The two the conserved mixture model carries profiles for. Topsoil and rock
# behave as their own materials for cutting, standing and colour, but their
# mass is accounted as the nearest of these, because MaterialBatch is built
# on two measured profiles and inventing numbers for two more would put
# unverified figures inside the one part of the soil model that is
# conservation-critical.
const BANKED_AS := {"topsoil": "gravel", "clay": "clay", "gravel": "gravel",
    "rock": "gravel"}
# material_ids holds an index into this. Gravel stays 0 and clay stays 1 so
# that everything written against the two-material pad still means what it
# said.
const KIND_ORDER := ["gravel", "clay", "topsoil", "rock"]
# How much harder than ordinary ground each layer is to cut. In the mixture
# model the resistance comes from the conserved batch, which only knows
# gravel and clay, so the stratum scales it - otherwise rock would bank as
# gravel and cut like gravel too.
# How much bank has to stand above the tooth before a bite leaves a brow.
#
# Below this a deep cut just planes the face back, which is what a bucket
# actually does to a low bank. A metre of material above the bite is where it
# starts behaving like a roof instead. It also keeps the two calibrated bank
# cuts - earthworks_smoke and material_mechanics_smoke bite about 0.75 m down
# a 1.1 m bank - on exactly the path they were grounded on, which is stated
# here rather than left to be discovered.
const UNDERCUT_MIN_M := 1.0
# How far a shelf may reach from the nearest ground still holding it up.
const SHELF_REACH_M := 1.35

const CUT_HARDNESS := {"topsoil": 1.60, "clay": 1.05, "gravel": 1.42,
    "rock": 28.0}
# How much of that the diggable layers actually put up (2026-12-16, asked
# for: "reduce the strength of the ground so it's more easily dug"). Every
# cut - bucket, dozer blade, rear blade - takes its force from propose_cut,
# so this one factor softens them all alike and keeps their order: clay is
# still the easiest, topsoil still the stiffest of the three. Rock is left
# at full strength: it is the refusal floor, and softening it would let a
# bucket dig to the bottom of the map.
# Lowered again to 0.45 (2026-12-17, asked for: "make the ground more easily
# moved (softer?) as the excavator frequently bounces off").
const DIG_EASE := 0.45
# A blade - the dozer's or the tractor's rear blade - shears a thin, wide
# slice and rolls it ahead, which costs far less per cubic metre than a
# bucket's bite, but it was charged the bucket's price and with only the
# drive's pull to pay it, it hardly moved anything (2026-12-17, asked for:
# "tractor and dozer seem ineffective ... make them more useful"). The pull
# goes 1/BLADE_EASE as far; the reaction on the blade is unchanged.
const BLADE_EASE := 0.4

# Overhangs: a second span of solid ground above the floor.
#
# A heightfield has one height per cell, which is why this ground has never
# been able to undercut a bench, hold a vertical face or carry a tunnel. Each
# cell can now also carry a SHELF - a slab of material sitting above a void.
# Solid material in a column is therefore BEDROCK up to height_values, and
# again from shelf_base up to shelf_top where one exists.
#
# Kept as two plain arrays rather than a general voxel stack on purpose. One
# shelf per cell is enough for the thing an excavator actually does - bite
# into the foot of a bank and leave the brow standing over it - and it keeps
# the conserved per-column mixture model, every calibrated gate and the whole
# save format intact. A full voxel column would replace all of that.
var shelf_base := PackedFloat32Array()
var shelf_top := PackedFloat32Array()
var height_values := PackedFloat32Array()
# Thickness (m) of disturbed/loose material at the top of each column.
# Deposited spoil, slumped debris and failed faces are loose; the rest is
# undisturbed bank material that can stand on a cut face by cohesion.
var loose_depth := PackedFloat32Array()
# Track rut depth is separate from bucket cuts: it fades as soil is cut away
# or deposited back, and saturates so repeated passes do not tunnel through
# the ground.
var track_rut_depth := PackedFloat32Array()
# Cells bored by the auger. Their walls stand (a post hole in any cohesive
# ground does, for days), so the slump pass sends nothing into them. Cleared
# when a bucket or blade cuts the cell.
var bored := PackedByteArray()
var material_ids := PackedByteArray()
var mobile: Array[Dictionary] = []
var terrain_mesh: MeshInstance3D
var terrain_collider: CollisionShape3D
var height_shape: HeightMapShape3D
var granular: MultiMeshInstance3D
var mobile_dirty := true
var terrain_dirty := true

# Which cells are worth testing for slope failure.
#
# The slump pass used to walk the whole grid every 0.12 s, and measured on the
# 81x81 pad with the machine working that cost 23 ms at the 95th percentile
# and 37 ms at worst - in the single tick it ran. That one pass was the
# unexplained p95 the handover has carried for weeks. A grid five times the
# area would have made it a sixth of a second.
#
# Almost none of a work pad is doing anything on a given pass. Only a cell
# whose own height, or a neighbour's, has changed can have become unstable, so
# every height change marks a neighbourhood and the pass walks that instead of
# the grid. _sync_column is the funnel for the mechanics path; the legacy path
# and the slump's own writes mark themselves.
#
# A slow background sweep visits the rest of the grid a slice at a time
# regardless. It is insurance: if a mutation is ever added that forgets to
# mark, the ground stays correct and merely settles late, rather than leaving
# a cliff standing for the rest of the session.
var _slump_flag := PackedByteArray()
var _slump_queue := PackedInt32Array()
var _sweep_cursor := 0
# Cells tested per pass from the marked set, and from the background sweep.
# The budget bounds the worst tick; anything left over is simply tested next
# pass, 0.12 s later. Measured on the 54 m pad: 3,000 cost 25 ms in the tick
# it ran, 1,100 costs about a third of that, and nothing about the ground
# settling looks different because a cave-in that needs more than one pass
# was always going to take several.
const SLUMP_BUDGET := 1100
const SWEEP_SLICE := 128

# Where the machines are, and how far out the ground is kept live.
#
# A 140 m field is mostly nowhere near anybody. Ground that nothing has
# touched does not need its chunk mesh rebuilt this tick and does not need
# the background stability sweep run over it - it is already at rest, and it
# will still be at rest in a minute. Marked cells are never dropped, only
# deferred: drive back over and the work happens then.
#
# The radius is generous. An excavator reaches about 6 m and can throw spoil
# a good deal further, and a cave-in should be visible from across the yard,
# so this is about what fits on screen rather than what the arm can touch.
const LIVE_RADIUS_M := 48.0
var focus_points: Array[Vector3] = []

# Called each tick by the sandbox with the machines' WORLD positions, which
# are converted to the grid's own frame once here rather than per cell. With
# none given everything is live and the behaviour is exactly as before, which
# is what the headless soil fixtures rely on.
func set_focus(points: Array[Vector3]) -> void:
    focus_points.clear()
    for point in points:
        var here := to_local(point)
        focus_points.append(Vector3(here.x, 0.0, here.z))

# Distance in metres from the nearest machine to a point in the grid's frame,
# or 0 when nothing is watching - so with no focus everything reads as near
# and nothing is deferred.
func _focus_distance(at: Vector2) -> float:
    if focus_points.is_empty():
        return 0.0
    var best := INF
    for point in focus_points:
        best = minf(best, Vector2(at.x - point.x, at.y - point.z).length())
    return best

func _chunk_distance(cx: int, cz: int) -> float:
    return _focus_distance(_grid_local(cx * CHUNK + CHUNK / 2,
        cz * CHUNK + CHUNK / 2))

# The surface is drawn as a grid of chunks, each its own mesh, and only the
# ones whose ground actually moved are rebuilt.
#
# Rebuilding the single whole-pad mesh cost 50 ms in the tick it ran, measured
# on the 81x81 pad - every vertex, normal, colour and index rebuilt in
# GDScript because one bucketful at one corner had changed. On a grid five
# times the area that is a quarter of a second. A bucket touches one or two
# chunks, so this is the difference between paying for what changed and
# paying for the whole pad.
const CHUNK := 20
# Chunks rebuilt per pass. A cave-in can dirty a wide area at once; this
# bounds the worst tick and the rest follow 0.18 s later.
const CHUNK_BUDGET := 3
var surface_chunks: Array[MeshInstance3D] = []
# A shelf cannot be in the height field - that is the whole point of it - so
# it carries its own collision: one box per shelf cell, grouped per chunk and
# rebuilt with that chunk's mesh. Only chunks inside the live radius get
# them, which is the same rule the meshes follow: an overhang nobody is near
# has nothing to stand on it.
var shelf_bodies: Array[StaticBody3D] = []
var _chunk_dirty := PackedByteArray()
# The same chunks, marked for the surface water (water.gd) to re-read; it
# clears them itself.
var water_dirty := PackedByteArray()
var _chunks_across := 0
# The collision heightmap, kept between rebuilds and patched where the ground
# moved. Rebuilding it meant a division per cell across the whole grid every
# time any part of it changed.
var _collision_map := PackedFloat32Array()
var _collision_dirty := true
var _ground_m3 := 0.0
var _shelf_m3 := 0.0
# A parcel counter that runs across releases, not within one.
#
# Tipping a bucket is a trickle: the sandbox releases delta * rate each tick,
# which is one parcel, and `requested` is then 1 - so the ring spread computed
# from the index WITHIN a release was always sqrt(0/1) = 0 and every parcel of
# a long pour spawned at exactly the same point. It fell as a single rope, and
# once the parcels were irregular clods it read as a screw thread hanging off
# the tooth. Spreading on a counter that keeps going between ticks is what
# makes a pour a curtain.
var _spill_index := 0
# Volume in the bucket, per layer it was cut from.
#
# The conserved batch only knows the two measured profiles, so it cannot say
# whether a load is topsoil or rock. This keeps the layer breakdown alongside
# it purely so the load can be SHOWN correctly - it is display bookkeeping
# and nothing reads it for mass.
var bucket_kinds: Dictionary = {}
var dirty_clock := 0.0
var slump_clock := 0.0
var initial_ground_m3 := 0.0
var extracted_total_m3 := 0.0
var deposited_total_m3 := 0.0
var offsite_m3 := 0.0
var peak_particles := 0
var last_cut_force_n := 0.0
var peak_cut_force_n := 0.0
var cut_events := 0
var spill_events := 0
# When a trailer or tray last tipped soil out, so the sandbox can treat the
# machine doing it as working ground.
var last_discharge_ms := -100000

# ------------------------------------------------------------- fine ground
#
# Close to a working machine the ground is drawn, felt and cut at 0.15 m;
# everywhere else it stays at the 0.45 m of the soil ledger.
#
# The ledger does not change. Every coarse cell still owns one conserved
# MaterialBatch and one height, and that height is still the cell's mean.
# What the fine ground adds is SHAPE inside a cell: nine offsets, one per
# 0.15 m point, that always sum to zero. A trench wall can then stand in the
# middle of a cell instead of being smeared across 0.45 m, a track leaves a
# rut with an edge, a blade leaves a cut line - and none of it can create or
# destroy a gram, because the offsets carry no volume of their own.
#
# Offsets are given by what made the change. A cut takes its volume from the
# points under the tooth that stand above it, a track from the points under
# the shoes; soil arriving (spoil, berms, slumps) raises the cell evenly and
# keeps the shape it had. Each material then holds its own steepest face at
# 0.15 m - clay a near-vertical cut, loose spoil its angle of repose.
#
# Only chunks within FINE_RADIUS_M of a machine working ground are drawn and
# collided fine. Ten seconds after the machine leaves, the chunk goes back to
# the coarse mesh; its offsets are kept, so the ground it left is exactly
# what it finds when it comes back.
const FINE_CELL := CELL / 3.0
const FINE_N := (N - 1) * 3 + 1
const FINE_SPAN := CHUNK * 3
const FINE_RADIUS_M := 12.0
const FINE_LINGER_S := 10.0
# Under a fine chunk the coarse collider is dropped out of the way, so the
# fine one is the ground; it is lowered rather than removed so that nothing
# can ever fall out of the world through a gap between the two.
const FINE_SINK_M := 4.0
# Steepest a face can stand at 0.15 m, as rise over run, per material.
const FINE_STEEPEST := {"topsoil": 1.6, "clay": 2.7, "gravel": 0.9, "rock": 6.0}
const FINE_LOOSE_STEEPEST := 0.75
const FINE_SLUMP_BUDGET := 80
# Saved offsets are whole steps of this, in a signed byte each.
const FINE_SAVE_STEP_M := 0.02
var fine_detail := PackedFloat32Array()
var fine_focus: Array[Vector3] = []
# Active fine chunks, by chunk slot.
var fine_chunks: Dictionary = {}
# Per coarse cell: 0 coarse, 1 inside some fine chunk, 2 inside fine chunks
# on every side (its coarse collider is sunk).
var _fine_cell := PackedByteArray()
var _fine_relax: Dictionary = {}
# Cells whose offsets are not all zero, so a save need not walk the grid.
var _fine_worked: Dictionary = {}
var _fine_time := 0.0
var _fine_check := 0.0
# What is changing the ground right now, set by the operation doing it.
var _tool: Dictionary = {}
# Set while the fine slump moves soil between cells: the coarse heights
# change and the fine shape must not move with them.
var _fine_holding := false
var _fine_meshes: Dictionary = {}
var _fine_retiring: Array[Dictionary] = []
var _fine_root: Node3D
var _fine_shader: Shader
# Distant ground. The meadow blades are their own instance per chunk and
# are not drawn past this; the painted ground shader carries the grass there.
const GRASS_VISIBLE_M := 60.0

func _ready() -> void:
    _initialise_data()
    if material_mechanics:
        for id in range(N*N):
            columns.append(BATCH.bank(BANKED_AS[KIND_ORDER[material_ids[id]]],
                maxf(0.0,height_values[id]-BEDROCK_HEIGHT)*CELL*CELL))
        initial_mass = mass_totals()
    _make_collision()
    _make_visuals()
    _fine_setup()
    _ground_m3 = measure_ground_volume_m3()
    initial_ground_m3 = _ground_m3
    for id in range(N * N):
        _collision_map[id] = height_values[id] / CELL
    _collision_dirty = true
    # Every chunk, not a budgeted few: the pad must be whole on the first
    # frame rather than filling itself in over the next second.
    _rebuild_terrain(_chunks_across * _chunks_across)

func _idx(i: int, j: int) -> int:
    return j * N + i

func _world_at(i: int, j: int) -> Vector3:
    return to_global(Vector3(GRID_MIN.x + i * CELL, height_values[_idx(i, j)],
        GRID_MIN.y + j * CELL))

func _grid_local(i: int, j: int) -> Vector2:
    return Vector2(GRID_MIN.x + i * CELL, GRID_MIN.y + j * CELL)

func _soil_type(i: int, j: int) -> String:
    return KIND_ORDER[material_ids[_idx(i, j)]]

func _kind_index(kind: String) -> int:
    var at: int = KIND_ORDER.find(kind)
    return at if at >= 0 else 0

# Which layer the ground is made of at this height.
func _stratum_at(height: float) -> String:
    for layer in STRATA:
        if height > float(layer["to"]):
            return str(layer["kind"])
    return str(STRATA[STRATA.size() - 1]["kind"])

# What the top of this column is. Spoil lying on it is whatever was tipped
# there; undisturbed ground is whatever layer the surface has been cut down
# to, which is what makes digging deep bring up something different.
#
# The conserved batch underneath stays homogeneous - it is built on two
# measured profiles and does not carry a layer stack - so a column that has
# been dug out and refilled is spoil, not strata, and reports as such.
func _surface_kind(id: int) -> String:
    # Anything standing above original grade is a heap - a stockpile, spoil,
    # whatever was tipped there - and so is anything with disturbed cover on
    # it. Both keep the material they are made of. Only ground at or below
    # grade reports the layer it has been cut down to.
    if height_values[id] > meadow_level[id] + 0.02 or loose_depth[id] > 0.02:
        if material_mechanics and columns.size() > id                 and columns[id].volume() > 1e-9:
            return "clay" if columns[id].kind() == "clay" else "gravel"
        return KIND_ORDER[material_ids[id]]
    return _stratum_at(height_values[id] - (meadow_level[id] - BASE_HEIGHT))

# The creek. It comes down out of the north-east hills, crosses the east
# paddock just past the yard fence and leaves by the south edge for the
# river. Local coordinates, like everything here. The channel is part of the
# landform, so the water simulation (water.gd) finds a bed to run in and the
# painted country outside carries it on without a seam.
#
# Floodplain at the yard's own level; the bed deepens downstream, 0.6 m at
# the north edge to 1.16 m at the south, which is the fall that makes it
# run. Banks are as wide as they need to be to stay under ~11 degrees, so a
# machine can be driven down into it and out again.
const CREEK_X := 60.0
const CREEK_BED_HALF_M := 1.4
const CREEK_DEPTH_M := 0.6
const CREEK_FALL := 0.004
const CREEK_BANK_GRADE := 0.13
const CREEK_BLEND_M := 9.0

static func creek_centre_x(z: float) -> float:
    var x := CREEK_X + 1.5 * sin(z * 0.045 + 0.6)
    # Out past the grid it bends away: north-east up into the hills it comes
    # from, south-east down to the river.
    var north := -50.0 - z
    if north > 0.0:
        x += north * north * 0.004
    var south := z - 85.0
    if south > 0.0:
        x += south * south * 0.012
    return x

static func creek_depth(z: float) -> float:
    return CREEK_DEPTH_M + CREEK_FALL * maxf(z + 50.0, 0.0)

# Distance across the creek from its centre line, measured square to the
# line rather than along x, so the bends out in the country stay as wide as
# the straight.
static func creek_offset(x: float, z: float) -> float:
    var slope := (creek_centre_x(z + 0.5) - creek_centre_x(z - 0.5))
    return absf(x - creek_centre_x(z)) / sqrt(1.0 + slope * slope)

static func creek_half_width(z: float) -> float:
    return CREEK_BED_HALF_M + creek_depth(z) / CREEK_BANK_GRADE

# The channel's depth below the floodplain at a point (<= 0), and how much
# of the ground there belongs to the creek's corridor rather than the hills.
static func creek_cut(x: float, z: float) -> Vector2:
    var d := creek_offset(x, z)
    var depth := creek_depth(z)
    var bank := depth / CREEK_BANK_GRADE
    var reach := CREEK_BED_HALF_M + bank + CREEK_BLEND_M
    if d >= reach:
        return Vector2.ZERO
    var s := clampf((d - CREEK_BED_HALF_M) / bank, 0.0, 1.0)
    var cut := -depth * (1.0 - s * s * (3.0 - 2.0 * s))
    var w := clampf((d - CREEK_BED_HALF_M - bank) / CREEK_BLEND_M, 0.0, 1.0)
    return Vector2(cut, 1.0 - w * w * (3.0 - 2.0 * w))

# How far the untouched countryside stands above the yard level at a point.
# Zero inside the working yard; low rolling paddocks beyond the fences that
# carry on, without a seam, into the painted hills past the edge of the
# world (countryside.gd reads this same function). Slopes stay under about
# ten degrees so the tractor can work them.
static func landform_rise(x: float, z: float) -> float:
    var hill := _hill_rise(x, z)
    var creek := creek_cut(x, z)
    if creek.y <= 0.0:
        return hill
    # Never inside the yard itself: the corridor stops at the yard's edge.
    var outside := maxf(absf(x) - YARD_HALF_X, z - YARD_SOUTH_Z)
    var keep := clampf(outside / 4.0, 0.0, 1.0)
    keep = keep * keep * (3.0 - 2.0 * keep)
    return lerpf(hill, creek.x, creek.y * keep)

static func _hill_rise(x: float, z: float) -> float:
    var outside := maxf(absf(x) - YARD_HALF_X, z - YARD_SOUTH_Z)
    var t := clampf(outside / HILL_FEATHER_M, 0.0, 1.0)
    var mask := t * t * (3.0 - 2.0 * t)
    if mask <= 0.0:
        return 0.0
    # And back down to the flat apron round the world's edge, so nothing is
    # driven off a bank there (below_grade_smoke holds the apron level).
    var span := float(N - 1) * CELL
    var margin := minf(minf(x - GRID_MIN.x, GRID_MIN.x + span - x),
        minf(z - GRID_MIN.y, GRID_MIN.y + span - z))
    var e := clampf((margin - EDGE_FLAT_M) / (EDGE_FADE_M - EDGE_FLAT_M), 0.0, 1.0)
    mask *= e * e * (3.0 - 2.0 * e)
    if mask <= 0.0:
        return 0.0
    var roll := 0.6 * sin(x * 0.12 + 0.7) * cos(z * 0.10 - 0.4) \
        + 0.4 * sin((x + z) * 0.08 + 1.3)
    return HILL_HEIGHT_M * mask * (0.55 + 0.45 * roll)

func _initialise_data() -> void:
    height_values.resize(N * N)
    meadow_level.resize(N * N)
    material_ids.resize(N * N)
    loose_depth.resize(N * N)
    bored.resize(N * N)
    bored.fill(0)
    loose_depth.fill(0.0)
    track_rut_depth.resize(N * N)
    track_rut_depth.fill(0.0)
    _slump_flag.resize(N * N)
    _slump_flag.fill(0)
    shelf_base.resize(N * N)
    shelf_base.fill(0.0)
    shelf_top.resize(N * N)
    shelf_top.fill(0.0)
    _chunks_across = int(ceil(float(N - 1) / float(CHUNK)))
    _chunk_dirty.resize(_chunks_across * _chunks_across)
    water_dirty.resize(_chunks_across * _chunks_across)
    water_dirty.fill(1)
    _chunk_dirty.fill(1)
    _collision_map.resize(N * N)
    if _fine_cell.size() != N * N:
        _fine_cell.resize(N * N)
        _fine_cell.fill(0)
    # A 54 m site rather than a flat square: the two original banks, two
    # stockpiles, a bench to cut into and a basin already open below grade.
    # Nine times the ground of a flat pad would otherwise just be more flat.
    #
    # The gravel and clay banks keep their exact positions and heights from
    # the 18 m pad. They are not decoration: earthworks_smoke and
    # material_mechanics_smoke cut into them at fixed coordinates and check
    # measured volumes, forces, half-slices and a two-constituent scoop
    # against them. Moving them would mean re-grounding those gates to suit a
    # terrain change, which is the one thing this project does not do.
    for j in range(N):
        for i in range(N):
            var x := GRID_MIN.x + i * CELL
            var z := GRID_MIN.y + j * CELL
            var height := BASE_HEIGHT
            var heap := -1
            var gravel_d2 := pow((x + 1.8) / 2.55, 2) + pow((z + 1.4) / 2.15, 2)
            var clay_d2 := pow((x - 4.8) / 2.25, 2) + pow((z - 2.9) / 2.3, 2)
            var gravel_h := maxf(0.0, 1.32 * (1.0 - gravel_d2))
            var clay_h := maxf(0.0, 1.45 * (1.0 - clay_d2))
            if maxf(gravel_h, clay_h) > 0.0:
                height = BASE_HEIGHT + maxf(gravel_h, clay_h)
                heap = 1 if clay_h > gravel_h else 0
            # Two stockpiles down the yard end, to load from.
            for pile in [[Vector2(-7.5, 15.0), 3.6, 1.45, 0],
                    [Vector2(8.5, 16.5), 4.2, 1.70, 1]]:
                var centre: Vector2 = pile[0]
                var away: float = Vector2(x, z).distance_to(centre) / float(pile[1])
                var tall: float = float(pile[2]) * maxf(0.0, 1.0 - away * away)
                if tall > 0.0 and BASE_HEIGHT + tall > height:
                    height = BASE_HEIGHT + tall
                    heap = int(pile[3])
            # A local bench beside the active work yard. It crests near z=-17
            # and eases back to meadow on both sides instead of extending a
            # full-world-height ridge after the grid grows.
            var bench_in := clampf((z + 28.0) / 11.0, 0.0, 1.0)
            bench_in = bench_in * bench_in * (3.0 - 2.0 * bench_in)
            var bench_out := clampf((-8.0 - z) / 9.0, 0.0, 1.0)
            bench_out = bench_out * bench_out * (3.0 - 2.0 * bench_out)
            var bench_side := clampf((35.0 - absf(x)) / 10.0, 0.0, 1.0)
            bench_side = bench_side * bench_side * (3.0 - 2.0 * bench_side)
            height = maxf(height, BASE_HEIGHT + 2.1 * bench_in * bench_out * bench_side)
            # A dished area already open below grade, so the layers underneath
            # are showing from the first frame and there is somewhere to tip.
            var basin: float = Vector2(x, z).distance_to(Vector2(14.0, -6.0)) / 7.5
            if basin < 1.0:
                height = minf(height, BASE_HEIGHT - 1.75 * (1.0 - basin * basin))
                heap = -1
            # A flat apron right round the boundary. The pad and the yard meet
            # there, and a bank running out to the edge would put a step in
            # the seam for a track to catch on.
            var margin: float = minf(minf(float(i), float(N - 1 - i)),
                minf(float(j), float(N - 1 - j))) * CELL
            if margin < 2.5:
                height = lerpf(BASE_HEIGHT, height, clampf(margin / 2.5, 0.0, 1.0))
            # The paddocks beyond the fences roll, easing back to the flat
            # apron before the edge; the painted country outside carries on
            # from that same level.
            var rise := landform_rise(x, z)
            height += rise
            var id := _idx(i, j)
            height_values[id] = height
            meadow_level[id] = BASE_HEIGHT + rise
            # A heap carries its own material; untouched ground is whatever
            # layer its surface has reached.
            # Layers follow the lie of the land, so the creek's banks are the
            # same topsoil as the paddock above them; its bed is gravel.
            material_ids[id] = heap if heap >= 0 else _kind_index(_stratum_at(height - rise))
            if heap < 0 and creek_cut(x, z).x < -(creek_depth(z) - 0.22):
                material_ids[id] = _kind_index("gravel")

func _make_collision() -> void:
    var ground := StaticBody3D.new()
    ground.name = "MutableSoilCollider"
    ground.collision_layer = 1
    ground.collision_mask = 3
    add_child(ground)
    terrain_collider = CollisionShape3D.new()
    ground.add_child(terrain_collider)
    # The shape has a one-unit grid. Uniform scaling keeps map and mesh
    # coordinates coincident under both GodotPhysics and Jolt.
    terrain_collider.scale = Vector3.ONE * CELL
    terrain_collider.position = Vector3(
        GRID_MIN.x + (N - 1) * CELL * 0.5, 0.0,
        GRID_MIN.y + (N - 1) * CELL * 0.5)
    height_shape = HeightMapShape3D.new()
    height_shape.map_width = N
    height_shape.map_depth = N
    terrain_collider.shape = height_shape
    var mat := PhysicsMaterial.new()
    mat.friction = 0.80
    ground.physics_material_override = mat
    if material_mechanics:
        # Separate from the mutable surface: the bucket's soil-contact
        # exception must never permit digging through the refusal floor.
        var bedrock := StaticBody3D.new()
        bedrock.name = "RefusalSubstrate"
        add_child(bedrock)
        var base := CollisionShape3D.new()
        var box := BoxShape3D.new()
        box.size = Vector3((N-1)*CELL,0.30,(N-1)*CELL)
        base.shape = box
        base.position.x = GRID_MIN.x + (N - 1) * CELL * 0.5
        base.position.z = GRID_MIN.y + (N - 1) * CELL * 0.5
        base.position.y = BEDROCK_HEIGHT-0.15
        bedrock.add_child(base)

func _make_visuals() -> void:
    terrain_mesh = MeshInstance3D.new()
    terrain_mesh.name = "ContinuumSoilSurface"
    add_child(terrain_mesh)
    var material := StandardMaterial3D.new()
    # Material is derived from actual soil ID, surface slope and layered
    # stratification, then broken up with small-scale world-space pigment
    # variation in a cheap Compatibility-renderer spatial shader.
    var soil_shader := Shader.new()
    # Painted, not printed. The ground is the largest thing on screen and it
    # was the one surface still drawn as a photograph's noise: a per-pixel
    # hash speckle that shimmered at distance and fought the hand-painted
    # backdrop behind it. This paints it instead -
    #   - broad, soft washes of colour, so a meadow drifts between warm
    #     sunlit yellow-green and cool blue-green the way a painted field does;
    #   - brush strokes, value noise stretched along a slowly turning angle;
    #   - cloud shadows that drift across the whole field;
    #   - a soft painted terminator instead of the hard toon step, with the
    #     shadow side left to the environment's cool ambient.
    # Blades of grass are in the same mesh: their vertex alpha carries how far
    # up the blade a vertex is (1 on the ground, 0.5 at a tip), which is what
    # the wind bends. Grass and soil are told apart by the cell colour itself,
    # so the soil types, strata and ruts still read exactly as before.
    soil_shader.code = """
shader_type spatial;
render_mode cull_disabled, specular_disabled;
uniform vec3 cloud_shadow_tint = vec3(0.70, 0.76, 0.93);
// Graded to the painted backdrop's pastures: golden in the sun, olive in
// the cool of a wash, not the lime of a lawn.
uniform vec3 meadow_sun = vec3(0.66, 0.59, 0.26);
uniform vec3 meadow_cool = vec3(0.24, 0.32, 0.13);
// The supplied ground tiles (assets/ground), 2 m repeats mirrored so no seam
// shows: kikuyu in the grass, clay-gravel in bare soil. Used for their
// light and shade only, so each soil keeps its own colour.
uniform sampler2D grass_tile : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_tile : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tiles_on = 0.0;
// The pack's two grass decals (assets/ground), seen from above: a creeping
// kikuyu runner and a strip of dry tufts. Scattered over bare, undisturbed
// topsoil (the yard, the access strip, the clay work area), where grass
// creeps in from the edges; one at most per 3.5 m cell, in 70% of them.
uniform sampler2D runner_decal : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D tuft_decal : source_color, filter_linear_mipmap, repeat_disable;
uniform float decals_on = 0.0;
uniform vec3 topsoil_tint = vec3(0.353, 0.255, 0.161);
// Rain on it (weather.gd): wet soil goes dark, wet grass a little.
uniform float wetness = 0.0;
varying vec3 soil_world;
varying float sway;
float hash21(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
        mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
    float amount = 0.5;
    float total = 0.0;
    for (int k = 0; k < 4; k++) {
        total += amount * vnoise(p);
        p = p * 2.03 + vec2(17.3, 9.1);
        amount *= 0.5;
    }
    return total;
}
void vertex() {
    soil_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    sway = clamp((1.0 - COLOR.a) * 2.0, 0.0, 1.0);
    if (sway > 0.001) {
        float wave = sin(TIME * 1.3 + soil_world.x * 0.45 + soil_world.z * 0.31);
        float gust = fbm(soil_world.xz * 0.05 + vec2(TIME * 0.12, TIME * 0.05));
        float bend = (wave * 0.30 + gust * 1.15) * 0.055 * sway * sway;
        VERTEX.xz += vec2(0.85, 0.40) * bend;
    }
}
void fragment() {
    vec2 p = soil_world.xz;
    vec3 base = COLOR.rgb;
    float grassy = smoothstep(0.0, 0.07, base.g - base.r);
    float wash = fbm(p * 0.045);
    float mid = fbm(p * 0.35 + 3.1);
    float turn = fbm(p * 0.03) * 6.2832;
    vec2 q = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * p;
    float stroke = vnoise(vec2(q.x * 1.6, q.y * 4.0));
    float dab = fbm(p * 2.2 + 7.7);
    vec3 meadow = mix(meadow_cool, meadow_sun,
        smoothstep(0.30, 0.84, wash * 0.7 + mid * 0.3));
    meadow = mix(base, meadow, 0.82) * (0.90 + 0.14 * stroke + 0.08 * dab) * (1.0 + 0.12 * sway);
    vec3 soil = base * (0.88 + 0.12 * mid + 0.05 * stroke + 0.10 * dab);
    if (tiles_on > 0.5) {
        vec2 tuv = p / 2.0;
        vec2 fold = clamp(1.0 - abs(mod(tuv, 2.0) - 1.0), vec2(0.0001), vec2(0.9999));
        vec3 kik = textureGrad(grass_tile, fold, dFdx(tuv), dFdy(tuv)).rgb;
        vec3 grit = textureGrad(soil_tile, fold, dFdx(tuv), dFdy(tuv)).rgb;
        float kl = dot(kik, vec3(0.30, 0.59, 0.11)) / 0.44;
        float gl = dot(grit, vec3(0.30, 0.59, 0.11)) / 0.545;
        // Fade the detail out with distance, where it would only shimmer.
        float near = 1.0 - smoothstep(25.0, 70.0, length(soil_world - CAMERA_POSITION_WORLD));
        meadow *= mix(1.0, clamp(kl, 0.45, 1.5), 0.55 * near * (1.0 - sway));
        soil *= mix(1.0, clamp(gl, 0.6, 1.4), 0.45 * near);
    }
    if (decals_on > 0.5) {
        // Only on flat ground still the colour of undisturbed topsoil: ruts
        // are darker, clay and gravel faces another colour, banks steep, and
        // the grass is already grass.
        vec3 flat_n = normalize(cross(dFdx(soil_world), dFdy(soil_world)));
        float level = smoothstep(0.95, 0.985, abs(flat_n.y));
        float topsoil = 1.0 - smoothstep(0.035, 0.07, distance(base, topsoil_tint));
        float room = level * topsoil * (1.0 - grassy)
            * (1.0 - smoothstep(40.0, 90.0, length(soil_world - CAMERA_POSITION_WORLD)));
        if (room > 0.001) {
            vec2 g = p / 3.5 - 0.5;
            vec2 c0 = floor(g);
            vec2 dpx = dFdx(p);
            vec2 dpy = dFdy(p);
            vec4 decal = vec4(0.0);
            float dry = 0.0;
            for (int k = 0; k < 4; k++) {
                vec2 c = c0 + vec2(float(k % 2), float(k / 2));
                float pick = hash21(c + vec2(41.0, 7.0));
                if (pick < 0.70) {
                    float runner = step(pick, 0.38);
                    vec2 centre = (c + 0.5 + (vec2(hash21(c + 3.1), hash21(c + 8.7)) - 0.5) * 0.3) * 3.5;
                    float ang = hash21(c + 5.3) * 6.2832;
                    mat2 turn_m = mat2(vec2(cos(ang), -sin(ang)), vec2(sin(ang), cos(ang)));
                    vec2 half_size = mix(vec2(1.5, 0.5), vec2(0.7, 1.4), runner);
                    vec2 duv = turn_m * (p - centre) / (2.0 * half_size) + 0.5;
                    if (duv.x > 0.0 && duv.x < 1.0 && duv.y > 0.0 && duv.y < 1.0) {
                        vec2 gx = turn_m * dpx / (2.0 * half_size);
                        vec2 gy = turn_m * dpy / (2.0 * half_size);
                        vec4 t = runner > 0.5 ? textureGrad(runner_decal, duv, gx, gy)
                            : textureGrad(tuft_decal, duv, gx, gy);
                        decal = vec4(mix(decal.rgb, t.rgb, t.a), max(decal.a, t.a));
                        dry = mix(dry, 1.0 - runner, t.a);
                    }
                }
            }
            // Graded to the painted meadow's olive and straw, as the tiles
            // are: the photographs are far lighter than the painted ground,
            // and read as pale specks on it at full strength.
            float lum = dot(decal.rgb, vec3(0.30, 0.59, 0.11));
            vec3 green = mix(meadow_cool, meadow_sun, smoothstep(0.35, 0.75, lum));
            vec3 straw = mix(meadow_sun * vec3(0.80, 0.74, 0.62), meadow_sun * vec3(1.05, 0.95, 0.70),
                smoothstep(0.35, 0.80, lum));
            vec3 painted = mix(green, straw, dry) * (0.62 + 0.40 * lum);
            soil = mix(soil, painted, decal.a * room * 0.9);
        }
    }
    // The odd darker clod or stone, as single dabs of a darker brush.
    soil *= 1.0 - 0.10 * smoothstep(0.66, 0.80, fbm(p * 9.0 + 2.3));
    soil = mix(soil, soil * vec3(1.06, 0.98, 0.90), smoothstep(0.4, 0.8, wash));
    vec3 colour = mix(soil, meadow, grassy);
    colour *= mix(1.0, mix(0.66, 0.86, grassy), wetness);
    float cloud = smoothstep(0.50, 0.68,
        fbm(p * 0.012 + vec2(TIME * 0.006, TIME * 0.0025)));
    ALBEDO = colour * mix(vec3(1.0), cloud_shadow_tint, cloud);
    // The chunk triangles are wound so the ground is drawn BACK-facing from
    // above, and with culling off Godot turns a back face's normal round -
    // every ground normal pointed into the earth and the sun never reached
    // it. The toon diffuse this replaced happened to hide that. Turn it back
    // so the normal is the one the chunk supplied, whichever side is drawn.
    if (!FRONT_FACING) { NORMAL = -NORMAL; }
    ROUGHNESS = 1.0;
}
void light() {
    float facing = dot(NORMAL, LIGHT);
    // Ground: a soft painted edge. Blades: lit through, so a sunlit meadow
    // glows rather than showing the dark backs of half its blades.
    float painted = smoothstep(-0.05, 0.45, facing);
    float through = 0.45 + 0.40 * abs(facing);
    float lit = mix(painted, through, step(0.001, sway));
    DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * lit / PI;
}
"""
    var soil_mat := ShaderMaterial.new()
    soil_mat.shader = soil_shader
    _fine_shader = _make_fine_shader(soil_shader.code)
    var grass_tex: Texture2D = GROUND_TEX.tile("kikuyu")
    var soil_tex: Texture2D = GROUND_TEX.tile("clay_gravel")
    if grass_tex != null and soil_tex != null:
        soil_mat.set_shader_parameter("grass_tile", grass_tex)
        soil_mat.set_shader_parameter("soil_tile", soil_tex)
        soil_mat.set_shader_parameter("tiles_on", 1.0)
    var runner_tex: Texture2D = GROUND_TEX.tile("sparse_kikuyu")
    var tuft_tex: Texture2D = GROUND_TEX.tile("dry_grass")
    if runner_tex != null and tuft_tex != null:
        soil_mat.set_shader_parameter("runner_decal", runner_tex)
        soil_mat.set_shader_parameter("tuft_decal", tuft_tex)
        soil_mat.set_shader_parameter("decals_on", 1.0)
        soil_mat.set_shader_parameter("topsoil_tint", SOIL_TYPES["topsoil"]["tint"])
    terrain_mesh.material_override = soil_mat
    # The surface itself is the chunks, parented to the old node so that
    # anything holding a reference to it still owns the whole surface. They
    # share one material: the shader reads vertex COLOR and world position,
    # so nothing about it is per chunk.
    for cz in range(_chunks_across):
        for cx in range(_chunks_across):
            var piece := MeshInstance3D.new()
            piece.name = "SoilChunk_%d_%d" % [cx, cz]
            piece.material_override = soil_mat
            terrain_mesh.add_child(piece)
            surface_chunks.append(piece)
            var solid := StaticBody3D.new()
            solid.name = "SoilShelf_%d_%d" % [cx, cz]
            solid.collision_layer = 1
            solid.collision_mask = 3
            add_child(solid)
            shelf_bodies.append(solid)
    granular = MultiMeshInstance3D.new()
    granular.name = "MovingGranularParcels"
    add_child(granular)
    var mm := MultiMesh.new()
    mm.transform_format = MultiMesh.TRANSFORM_3D
    mm.use_colors = true
    mm.instance_count = MAX_PARTICLES
    mm.visible_instance_count = 0
    var clod := _clod_mesh()
    var pmat := StandardMaterial3D.new()
    pmat.vertex_color_use_as_albedo = true
    pmat.roughness = 1.0
    clod.surface_set_material(0, pmat)
    mm.mesh = clod
    granular.multimesh = mm

# A soft rectangular blend around the compact working yard and the access road.
# Coordinates are local to the earthworks node, so moving the sandbox site
# does not move its material transitions relative to the work benches.
func _soft_rect_cover(x: float, z: float, bounds: Rect2, feather: float) -> float:
    var edge := minf(minf(x - bounds.position.x, bounds.end.x - x),
        minf(z - bounds.position.y, bounds.end.y - z))
    var t := clampf((edge + feather) / maxf(2.0 * feather, 0.001), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)

func _dirt_zone_cover(x: float, z: float) -> float:
    var yard := _soft_rect_cover(x, z, Rect2(-29.0, -29.0, 58.0, 58.0), 5.0)
    var access := _soft_rect_cover(x, z, Rect2(-5.8, 8.0, 12.0, 48.0), 4.0)
    var clay_work := _soft_rect_cover(x, z, Rect2(17.0, -15.0, 38.0, 70.0), 5.0)
    return maxf(yard, maxf(access, clay_work))

func _grass_cover(i: int, j: int, id: int, normal: Vector3) -> float:
    if _soil_type(i, j) != "topsoil" or normal.y < 0.94:
        return 0.0
    if height_values[id] < meadow_level[id] - 0.055 or \
            height_values[id] > meadow_level[id] + 0.045 or loose_depth[id] > 0.012 or \
            track_rut_depth[id] > 0.008:
        return 0.0
    var point := _grid_local(i, j)
    return 1.0 - _dirt_zone_cover(point.x, point.y)

# The colour of one cell: soil type, how steep it is, and a little variation
# so a flat bank is not one flat tone. Pulled out of the rebuild loop so the
# chunk version and any future one cannot drift apart.
func _cell_colour(i: int, j: int, id: int, normal: Vector3) -> Color:
    var tint: Color = SOIL_TYPES[_soil_type(i, j)]["tint"]
    var grass_cover := _grass_cover(i, j, id, normal)
    if grass_cover > 0.0:
        tint = Color("#6f8a48").lerp(tint, 1.0 - grass_cover)
    var steepness: float = 1.0 - normal.y
    var band: float = 0.035 * sin(height_values[id] * 15.0)
    # No per-cell mottling: it was one plane wave, sin(1.83 i + 2.31 j), and
    # painted the whole field in regular diagonal stripes. The ground shader
    # paints the variation now, as noise rather than a wave.
    var mottling := 0.0
    if material_ids[id] == 1 and steepness > 0.18:
        tint = tint.darkened(clampf(0.10 + steepness * 0.35, 0, 0.39))
    # Compacted, damp-looking soil reads darker than the loose shoulder. The
    # colour follows the actual deformation, so new treads blend into the
    # same terrain mesh and update with its normals.
    var rut_limit := float(TRACK_RUT_LIMIT_M.get(_soil_type(i, j), 0.08))
    var rut_tint := clampf(track_rut_depth[id] / maxf(rut_limit, 0.001), 0.0, 1.0)
    tint = tint.darkened(rut_tint * 0.14)
    return tint.lightened(maxf(0.0, band + mottling)).darkened(
        maxf(0.0, -band - mottling))

func track_grip_factor(world_pos: Vector3) -> float:
    if not material_mechanics or not has_position(world_pos):
        return 1.0
    var cell := _index_from_world(world_pos)
    var id := _idx(cell.x, cell.y)
    var kind := _soil_type(cell.x, cell.y)
    var rut_limit := float(TRACK_RUT_LIMIT_M.get(kind, 0.08))
    var rut := clampf(track_rut_depth[id] / maxf(rut_limit, 0.001), 0.0, 1.0)
    var loose := clampf(loose_depth[id] / 0.16, 0.0, 1.0)
    # Wet clay and topsoil are slick; gravel drains and keeps its bite.
    var slick := 0.0
    if wetness > 0.0 and kind != "gravel":
        slick = wetness * (0.20 if kind == "clay" else 0.12)
    if water != null and water.depth_at(world_pos) > 0.08:
        slick += 0.10
    return clampf(1.0 - rut * 0.25 - loose * 0.12 - slick, 0.55, 1.0)

# Sink the crawler's tread through the same mutable soil used by the bucket.
# The deformation advances with travel distance, is pressure- and slip-scaled,
# transfers material into low shoulders, and has a material-specific depth
# limit. No soil is added to the bucket and the column inventories remain
# conserved.
func deform_track_sweep(previous: Transform3D, current: Transform3D,
        track_width_m: float, track_length_m: float, pressure_kpa: float,
        slip_ratio: float) -> float:
    if not material_mechanics or columns.size() != N * N or pressure_kpa < 8.0:
        return 0.0
    var candidates: Dictionary = {}
    var right := current.basis.x.normalized()
    var pressure_scale := clampf(pressure_kpa / 34.0, 0.40, 1.35)
    var slip_scale := 1.0 + clampf(slip_ratio, 0.0, 1.2) * 1.25
    var z := -track_length_m * 0.5
    while z <= track_length_m * 0.5 + 0.001:
        for side in [-1.0, 1.0]:
            var local := Vector3(0.86 * side, 0.23, z)
            var start: Vector3 = previous * local
            var finish: Vector3 = current * local
            var travel := Vector2(finish.x - start.x, finish.z - start.z).length()
            if travel < 0.001:
                continue
            var steps := maxi(1, int(ceil(travel / (CELL * 0.45))))
            var pass_fraction := minf(1.0, travel / CELL)
            var base_sink := TRACK_RUT_PER_CELL_M * pressure_scale * slip_scale * pass_fraction
            for step in range(steps + 1):
                var centre := start.lerp(finish, float(step) / float(steps))
                for across in [-0.18, 0.0, 0.18]:
                    var point: Vector3 = centre + right * across
                    if not has_position(point):
                        continue
                    var ground_y := surface_height(point)
                    if point.y - ground_y > 0.32 or ground_y - point.y > 0.18:
                        continue
                    var cell := _index_from_world(point)
                    var id := _idx(cell.x, cell.y)
                    var kind := _soil_type(cell.x, cell.y)
                    var softness: float = float({"topsoil":1.0, "clay":0.76,
                        "gravel":0.40, "rock":0.0}.get(kind, 0.0))
                    if softness <= 0.0:
                        continue
                    var limit := float(TRACK_RUT_LIMIT_M.get(kind, 0.04))
                    var rut_room := maxf(0.0, limit - track_rut_depth[id])
                    var sink := minf(base_sink * softness, rut_room)
                    if sink <= 0.00002:
                        continue
                    var record: Dictionary = candidates.get(id, {})
                    if float(record.get("sink", 0.0)) < sink:
                        candidates[id] = {"sink":sink,"side":side}
        z += 0.15
    var moved := 0.0
    # The ruts are pressed by the shoes, so in fine ground the soil goes from
    # under the two track footprints and the edges of the rut stay sharp.
    var boxes: Array = []
    var forward2 := Vector2(current.basis.z.x, current.basis.z.z).normalized()
    var right2 := Vector2(right.x, right.z).normalized()
    for side in [-1.0, 1.0]:
        var middle := to_local(current * Vector3(0.86 * side, 0.0, 0.0))
        boxes.append([Vector2(middle.x, middle.z), right2, forward2,
            track_width_m * 0.5, track_length_m * 0.5])
    _tool = {"kind": "boxes", "boxes": boxes}
    for id_value in candidates:
        var id := int(id_value)
        var record: Dictionary = candidates[id]
        var area := CELL * CELL
        var max_bulk := maxf(0.0, height_values[id] - (BEDROCK_HEIGHT + 0.08)) * area
        # A coarse cell sinks whole by the rut depth. A fine one gives up
        # only what is under the shoes, to that same depth: all of the
        # cell's sink put under the part a shoe covers dug ruts deeper than
        # the rut limit, and the machine settled into them.
        if _fine_cell[id] != 0:
            area *= _fine_cover(id)
        var amount := minf(float(record["sink"]) * area, max_bulk)
        amount = minf(amount, columns[id].volume() * 0.08)
        if amount <= 0.000001:
            continue
        var i := id % N
        var j := id / N
        var centre: Vector3 = _world_at(i, j)
        var outboard := right * float(record["side"])
        var shoulder_offset := outboard * (track_width_m * 0.5 + CELL * 1.10)
        var inner_world := centre - shoulder_offset
        var outer_world := centre + shoulder_offset
        if not has_position(inner_world) or not has_position(outer_world):
            continue
        var inner_cell := _index_from_world(inner_world)
        var outer_cell := _index_from_world(outer_world)
        var inner_id := _idx(inner_cell.x, inner_cell.y)
        var outer_id := _idx(outer_cell.x, outer_cell.y)
        if inner_id == id or outer_id == id or inner_id == outer_id:
            continue
        var displaced := columns[id].split(amount)
        var half_volume := displaced.volume() * 0.5
        var inner_piece := displaced.split(half_volume)
        var inner_volume := inner_piece.volume()
        var outer_volume := displaced.volume()
        columns[inner_id].absorb(inner_piece)
        columns[outer_id].absorb(displaced)
        _sync_column(id)
        _sync_column(inner_id)
        _sync_column(outer_id)
        var rut_depth := amount / area
        track_rut_depth[id] = minf(float(TRACK_RUT_LIMIT_M.get(_soil_type(i, j), 0.04)),
            track_rut_depth[id] + rut_depth)
        loose_depth[inner_id] += inner_volume / area
        loose_depth[outer_id] += outer_volume / area
        moved += amount
    _tool = {}
    if moved > 0.0:
        terrain_dirty = true
        terrain_revision += 1
    return moved

func _cell_normal(i: int, j: int) -> Vector3:
    var left_h := height_values[_idx(maxi(i - 1, 0), j)]
    var right_h := height_values[_idx(mini(i + 1, N - 1), j)]
    var near_h := height_values[_idx(i, maxi(j - 1, 0))]
    var far_h := height_values[_idx(i, mini(j + 1, N - 1))]
    return Vector3(left_h - right_h, 2.0 * CELL, near_h - far_h).normalized()

# One chunk of the surface. Vertices carry world-grid coordinates rather than
# chunk-local ones, so neighbouring chunks share exact vertex positions and
# there is no seam to hide.
func _rebuild_chunk(cx: int, cz: int) -> void:
    var i0: int = cx * CHUNK
    var j0: int = cz * CHUNK
    var i1: int = mini(i0 + CHUNK, N - 1)
    var j1: int = mini(j0 + CHUNK, N - 1)
    var wide: int = i1 - i0 + 1
    var v := PackedVector3Array()
    var normal := PackedVector3Array()
    var colour := PackedColorArray()
    var triangles := PackedInt32Array()
    for j in range(j0, j1 + 1):
        for i in range(i0, i1 + 1):
            var id := _idx(i, j)
            var grid_pos := _grid_local(i, j)
            v.append(Vector3(grid_pos.x, height_values[id], grid_pos.y))
            var face := _cell_normal(i, j)
            normal.append(face)
            colour.append(_cell_colour(i, j, id, face))
    # Under a fine chunk the ground itself is drawn by the fine mesh; this
    # one keeps the blades and the shelves, and hands it the colours.
    var fine_rec = fine_chunks.get(cz * _chunks_across + cx)
    if fine_rec != null:
        _fine_colours(fine_rec, colour, wide)
    else:
        for j in range(j1 - j0):
            for i in range(i1 - i0):
                var a: int = j * wide + i
                var b: int = a + 1
                var c: int = a + wide
                var d: int = c + 1
                triangles.append_array(PackedInt32Array([a, c, b, b, c, d]))
    var gv := PackedVector3Array()
    var gn := PackedVector3Array()
    var gc := PackedColorArray()
    var gt := PackedInt32Array()
    # Meadow blades are part of the editable terrain chunk. They are rebuilt
    # with the surface, so topsoil cuts, spoil deposits and grading remove or
    # regrow grass without leaving decorative plants hanging in the air.
    for j in range(j0, j1):
        for i in range(i0, i1):
            var id := _idx(i, j)
            var face := _cell_normal(i, j)
            if _grass_cover(i, j, id, face) < 0.70:
                continue
            # A real hash of the cell. The linear one this replaced, taken mod a
            # small number, picks cells on regular diagonals - the meadow came
            # out in rows, like a planted crop.
            var hash: int = hash(Vector2i(i, j)) & 0x7fffffff
            # Denser clumps, with varied curved blades, read as meadow grass
            # at game distance instead of a field of identical triangle flags.
            if hash % 2 != 0:
                continue
            var here := _grid_local(i, j)
            var offset_x := (float(hash % 101) / 100.0 - 0.5) * CELL * 0.60
            var offset_z := (float(posmod(hash * 17 + 31, 101)) / 100.0 - 0.5) * CELL * 0.60
            var root_y: float = height_values[id]
            if fine_rec != null:
                root_y = _fine_surface(here.x + CELL * 0.5 + offset_x,
                    here.y + CELL * 0.5 + offset_z)
            var centre := Vector3(here.x + CELL * 0.5 + offset_x,
                root_y + 0.012, here.y + CELL * 0.5 + offset_z)
            var blade_count := 3 + int(posmod(hash * 7 + 19, 3))
            # About one clump in twenty-five carries a flower: white, butter
            # yellow or pale pink, on a stem a little above the grass.
            var bloom := posmod(hash * 13 + 5, 25) == 0
            for blade_index in range(blade_count):
                var seed := int(posmod(hash * (blade_index * 37 + 101) + 7919, 2147483647))
                var azimuth := float(posmod(seed * 31 + 17, 6283)) * 0.001
                var lean_axis := Vector3(cos(azimuth), 0.0, sin(azimuth))
                var side_axis := Vector3(-lean_axis.z, 0.0, lean_axis.x)
                var lean := lean_axis * (0.025 + float(posmod(seed * 13 + 9, 100)) * 0.00055)
                lean += side_axis * (float(posmod(seed * 19 + 3, 81)) - 40.0) * 0.0008
                var blade_height := 0.10 + float(posmod(seed * 29 + 7, 100)) * 0.0019
                var blade_width := 0.010 + float(posmod(seed * 11 + 3, 30)) * 0.00045
                var blade_base := centre + side_axis * (float(blade_index) - float(blade_count - 1) * 0.5) * 0.012
                var mid_centre := blade_base + Vector3.UP * blade_height * 0.58 + lean * 0.42
                var tip := blade_base + Vector3.UP * blade_height + lean
                var left_base := blade_base - side_axis * blade_width
                var right_base := blade_base + side_axis * blade_width
                var left_mid := mid_centre - side_axis * blade_width * 0.58
                var right_mid := mid_centre + side_axis * blade_width * 0.58
                var vertex_start := gv.size()
                gv.append_array(PackedVector3Array([
                    left_base, right_base, left_mid, right_mid, tip]))
                var blade_normal := side_axis.cross(Vector3.UP).normalized()
                for _vertex in range(5):
                    gn.append(blade_normal)
                # The painting's grass: green blades with straw-gold ones
                # through them, not one lime.
                var base_colour: Color = [Color("#4d6d2a"), Color("#66873a"),
                    Color("#b39a4a")][int(posmod(seed, 3))]
                # Dark at the root, sunlit at the tip, and the alpha says how
                # far up the blade each vertex is so the shader bends the top.
                var root_colour: Color = base_colour.darkened(0.18)
                var tip_colour: Color = base_colour.lightened(0.24)
                if bloom and blade_index == 0:
                    tip_colour = [Color("#f6efd9"), Color("#f2d77a"),
                        Color("#efb7b4")][int(posmod(hash, 3))]
                root_colour.a = 1.0
                var mid_colour: Color = base_colour.lightened(0.08)
                mid_colour.a = 0.71
                tip_colour.a = 0.5
                gc.append_array(PackedColorArray([root_colour, root_colour,
                    mid_colour, mid_colour, tip_colour]))
                gt.append_array(PackedInt32Array([
                    vertex_start, vertex_start + 2, vertex_start + 1,
                    vertex_start + 1, vertex_start + 2, vertex_start + 3,
                    vertex_start + 2, vertex_start + 4, vertex_start + 3]))
    # Overhangs. Each shelf cell is a slab: a top you can stand on, an
    # underside you can see from beneath, and sides wherever the neighbour has
    # no shelf to continue into. A face shared with another shelf is left out,
    # so a run of undercut cells reads as one brow rather than a row of boxes.
    for j in range(j0, j1):
        for i in range(i0, i1):
            var id := _idx(i, j)
            if not has_shelf(id):
                continue
            var here := _grid_local(i, j)
            var x0: float = here.x
            var x1: float = here.x + CELL
            var z0: float = here.y
            var z1: float = here.y + CELL
            var low: float = shelf_base[id]
            var high: float = shelf_top[id]
            var shade: Color = _cell_colour(i, j, id, Vector3.UP)
            var under: Color = shade.darkened(0.42)
            _slab_face(v, normal, colour, triangles,
                Vector3(x0, high, z0), Vector3(x1, high, z0),
                Vector3(x1, high, z1), Vector3(x0, high, z1),
                Vector3.UP, shade)
            _slab_face(v, normal, colour, triangles,
                Vector3(x0, low, z1), Vector3(x1, low, z1),
                Vector3(x1, low, z0), Vector3(x0, low, z0),
                Vector3.DOWN, under)
            for side in [[-1, 0], [1, 0], [0, -1], [0, 1]]:
                var nx: int = i + int(side[0])
                var nz: int = j + int(side[1])
                var open_side := true
                if nx >= 0 and nz >= 0 and nx < N and nz < N:
                    var neighbour := _idx(nx, nz)
                    if has_shelf(neighbour)                             and absf(shelf_base[neighbour] - low) < 0.05:
                        open_side = false
                if not open_side:
                    continue
                var a: Vector3
                var b: Vector3
                var face_normal: Vector3
                if int(side[0]) == -1:
                    a = Vector3(x0, low, z0); b = Vector3(x0, low, z1)
                    face_normal = Vector3.LEFT
                elif int(side[0]) == 1:
                    a = Vector3(x1, low, z1); b = Vector3(x1, low, z0)
                    face_normal = Vector3.RIGHT
                elif int(side[1]) == -1:
                    a = Vector3(x1, low, z0); b = Vector3(x0, low, z0)
                    face_normal = Vector3.FORWARD
                else:
                    a = Vector3(x0, low, z1); b = Vector3(x1, low, z1)
                    face_normal = Vector3.BACK
                _slab_face(v, normal, colour, triangles, a, b,
                    b + Vector3.UP * (high - low), a + Vector3.UP * (high - low),
                    face_normal, shade.darkened(0.18))

    _rebuild_shelf_collision(cx, cz, i0, j0, i1, j1)

    var node: MeshInstance3D = surface_chunks[cz * _chunks_across + cx]
    _set_grass(node, gv, gn, gc, gt)
    if triangles.is_empty():
        node.mesh = null
        return
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = v
    arrays[Mesh.ARRAY_NORMAL] = normal
    arrays[Mesh.ARRAY_COLOR] = colour
    arrays[Mesh.ARRAY_INDEX] = triangles
    var result := ArrayMesh.new()
    result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    node.mesh = result

# Rebuilds the chunks whose ground moved, up to the budget, and patches the
# collision heightmap over the same cells. Returns true while work remains.
# One quad of a shelf slab, wound so it faces the way it is told to.
static func _slab_face(v: PackedVector3Array, normals: PackedVector3Array,
        colours: PackedColorArray, triangles: PackedInt32Array,
        a: Vector3, b: Vector3, c: Vector3, d: Vector3,
        facing: Vector3, shade: Color) -> void:
    var base: int = v.size()
    v.append_array(PackedVector3Array([a, b, c, d]))
    for _n in range(4):
        normals.append(facing)
        colours.append(shade)
    triangles.append_array(PackedInt32Array([
        base, base + 2, base + 1, base, base + 3, base + 2]))

# Boxes under the brows of one chunk, so a shelf can be stood on and driven
# under. Replaced wholesale when the chunk is rebuilt, which is cheap because
# a chunk holds four hundred cells and almost never more than a handful of
# shelves.
func _rebuild_shelf_collision(cx: int, cz: int, i0: int, j0: int,
        i1: int, j1: int) -> void:
    var slot := cz * _chunks_across + cx
    if slot >= shelf_bodies.size():
        return
    var solid: StaticBody3D = shelf_bodies[slot]
    for child in solid.get_children():
        child.queue_free()
    for j in range(j0, j1):
        for i in range(i0, i1):
            var id := _idx(i, j)
            if not has_shelf(id):
                continue
            var here := _grid_local(i, j)
            var thickness: float = shelf_top[id] - shelf_base[id]
            var box := BoxShape3D.new()
            box.size = Vector3(CELL, thickness, CELL)
            var shape := CollisionShape3D.new()
            shape.shape = box
            shape.position = Vector3(here.x + CELL * 0.5,
                shelf_base[id] + thickness * 0.5, here.y + CELL * 0.5)
            solid.add_child(shape)

func _rebuild_terrain(budget := CHUNK_BUDGET) -> void:
    var done := 0
    var remaining := false
    # Nearest first, and anything beyond the live radius waits.
    #
    # A dirty chunk on the far side of a 140 m field is ground nobody is
    # looking at. Its mesh is stale and it STAYS marked, so it is rebuilt the
    # moment a machine comes near; what it does not do is take one of the
    # three rebuild slots from the trench being dug right now.
    var queued: Array = []
    for cz in range(_chunks_across):
        for cx in range(_chunks_across):
            var slot := cz * _chunks_across + cx
            if _chunk_dirty[slot] == 0:
                continue
            var away := _chunk_distance(cx, cz)
            if away > LIVE_RADIUS_M:
                remaining = true
                continue
            queued.append([away, cx, cz, slot])
    queued.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
    for entry in queued:
        if done >= budget:
            remaining = true
            break
        _rebuild_chunk(int(entry[1]), int(entry[2]))
        _chunk_dirty[int(entry[3])] = 0
        done += 1
    if _collision_dirty:
        PROBE.enter("    collision upload")
        height_shape.map_data = _collision_map
        _collision_dirty = false
        PROBE.leave("    collision upload")
    for n in range(_fine_retiring.size() - 1, -1, -1):
        var old: Dictionary = _fine_retiring[n]
        var back: int = old["slot"]
        if fine_chunks.has(back) or _chunk_dirty[back] == 0:
            (old["node"] as Node).queue_free()
            (old["body"] as Node).queue_free()
            _fine_retiring.remove_at(n)
    if not _fine_retiring.is_empty():
        remaining = true
    # Leave the flag up while chunks are still queued, so the next pass picks
    # them up instead of the surface staying stale until something else moves.
    terrain_dirty = remaining

# A clod, not a ball bearing.
#
# Discharge was a stream of identical smooth spheres at identical sizes and
# orientations, which reads as bubbles rather than as soil coming out of a
# bucket. This is a low sphere with its vertices pushed about and flat
# normals, so each face catches the light separately - and because every
# parcel carries its own rotation and scale, no two in the stream look alike.
static func _clod_mesh() -> ArrayMesh:
    var source := SphereMesh.new()
    # Small enough that neighbours in a stream do not merge into one body.
    source.radius = 0.048
    source.height = 0.092
    source.radial_segments = 6
    source.rings = 3
    var arrays: Array = source.get_mesh_arrays()
    var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
    # Deterministic: the same lump every run, so a rendered frame can be
    # compared with the one before it.
    var jitter := RandomNumberGenerator.new()
    jitter.seed = 0x5010
    var pushed := PackedVector3Array()
    pushed.resize(points.size())
    for i in range(points.size()):
        pushed[i] = points[i] * jitter.randf_range(0.74, 1.22)
    var verts := PackedVector3Array()
    var normals := PackedVector3Array()
    for t in range(0, indices.size(), 3):
        var a: Vector3 = pushed[indices[t]]
        var b: Vector3 = pushed[indices[t + 1]]
        var c: Vector3 = pushed[indices[t + 2]]
        var face: Vector3 = (b - a).cross(c - a)
        if face.length_squared() < 1e-12:
            continue
        face = face.normalized()
        for point in [a, b, c]:
            verts.append(point)
            normals.append(face)
    var built: Array = []
    built.resize(Mesh.ARRAY_MAX)
    built[Mesh.ARRAY_VERTEX] = verts
    built[Mesh.ARRAY_NORMAL] = normals
    var mesh := ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, built)
    return mesh

func _rebuild_particles() -> void:
    var mm := granular.multimesh
    mm.visible_instance_count = mobile.size()
    for i in range(mobile.size()):
        var particle: Dictionary = mobile[i]
        var global_point: Vector3 = particle["pos"]
        var point := to_local(global_point)
        var ratio: float = clampf(float(particle["m3"]) / PARCEL_M3,0.15,1.0)
        var size: float = pow(ratio,1.0/3.0) * float(particle.get("bulk",1.0))
        var turn: Basis = particle.get("spin", Basis())
        mm.set_instance_transform(i,
            Transform3D(turn.scaled(Vector3.ONE * size), point))
        var tint: Color = SOIL_TYPES[str(particle["material"])]["tint"]
        var shade: float = float(particle.get("shade", 1.0))
        mm.set_instance_color(i, Color(tint.r * shade, tint.g * shade,
            tint.b * shade))
    mobile_dirty = false

# Which layer the load in the bucket should be DRAWN as: the one there is
# most of. Falls back to what the conserved batch says when nothing has been
# cut, which is the case for soil tipped in from somewhere else.
func bucket_display_kind() -> String:
    var best := ""
    var most := 0.0
    for kind in bucket_kinds:
        if float(bucket_kinds[kind]) > most:
            most = float(bucket_kinds[kind])
            best = str(kind)
    return best if best != "" else bucket_inventory.kind()

func has_position(world_pos: Vector3) -> bool:
    var p := to_local(world_pos)
    var max_x := GRID_MIN.x + (N - 1) * CELL
    var max_z := GRID_MIN.y + (N - 1) * CELL
    return p.x >= GRID_MIN.x and p.x <= max_x and p.z >= GRID_MIN.y and p.z <= max_z

func _index_from_world(pos: Vector3) -> Vector2i:
    var p := to_local(pos)
    return Vector2i(
        clampi(int(round((p.x - GRID_MIN.x) / CELL)), 0, N - 1),
        clampi(int(round((p.z - GRID_MIN.y) / CELL)), 0, N - 1))

func surface_height(world_pos: Vector3) -> float:
    var coordinates := _index_from_world(world_pos)
    return position.y + height_values[_idx(coordinates.x, coordinates.y)]

# The ground as it is DRAWN: the same two triangles per cell that
# _rebuild_chunk emits (a,c,b and b,c,d, split on the b-c diagonal),
# interpolated between the column heights at the cell corners.
#
# surface_height above answers with the NEAREST column, a staircase of
# 0.45 m treads. That is right for anything that means "this column", and
# wrong for steel touching the ground: a side plate crossing from a dug
# cell into its neighbour met a 55 mm riser that is not on screen, the shell
# guard answered it with ~50 kN in one tick, and the bucket was kicked from
# 1.5 to 3.4 rad/s. Measured in playable_dig_regression's curl, both of its
# penetration peaks (93 and 83 mm) were single-tick crossings of exactly
# that kind.
func surface_height_mesh(world_pos: Vector3) -> float:
    var p := to_local(world_pos)
    if not fine_chunks.is_empty():
        var near := Vector2i(
            clampi(int(round((p.x - GRID_MIN.x) / CELL)), 0, N - 1),
            clampi(int(round((p.z - GRID_MIN.y) / CELL)), 0, N - 1))
        if _fine_cell[_idx(near.x, near.y)] != 0:
            return position.y + _fine_surface(p.x, p.z)
    var gx: float = clampf((p.x - GRID_MIN.x) / CELL, 0.0, float(N - 1) - 0.0001)
    var gz: float = clampf((p.z - GRID_MIN.y) / CELL, 0.0, float(N - 1) - 0.0001)
    var i: int = int(floor(gx))
    var j: int = int(floor(gz))
    var fx: float = gx - float(i)
    var fz: float = gz - float(j)
    var ha: float = height_values[_idx(i, j)]
    var hb: float = height_values[_idx(i + 1, j)]
    var hc: float = height_values[_idx(i, j + 1)]
    var hd: float = height_values[_idx(i + 1, j + 1)]
    var h: float
    if fx + fz <= 1.0:
        h = ha + (hb - ha) * fx + (hc - ha) * fz
    else:
        h = hd + (hc - hd) * (1.0 - fx) + (hb - hd) * (1.0 - fz)
    return position.y + h

# Kept as a running total rather than summed on demand.
#
# The sandbox asks for this EVERY TICK to show the conservation figure, which
# on the 18 m pad was 6,561 additions and on this one is 32,761 - four
# million a second, for a number that changes only when the ground does.
# _set_height keeps it current at the one cell that moved.
func ground_volume_m3() -> float:
    return _ground_m3 + _shelf_m3

# The one place a cell's height is written. Everything that moves soil goes
# through here so the running volume, the collision map, the slump's marked
# set and the surface chunks all stay in step with it; the previous
# arrangement had five separate assignments and each new one was a chance to
# forget one of the four.
func _set_height(id: int, value: float) -> void:
    if _fine_cell[id] != 0:
        var dh: float = value - height_values[id]
        if _fine_holding:
            _fine_hold(id, dh)
        elif dh < -1e-7 and not _tool.is_empty():
            _fine_imprint(id, dh)
        _fine_mark(id)
    _ground_m3 += (maxf(0.0, value - BEDROCK_HEIGHT)
        - maxf(0.0, height_values[id] - BEDROCK_HEIGHT)) * CELL * CELL
    height_values[id] = value
    _touch(id)

# Sums the grid from scratch. Only for setup and for a test that wants to
# check the running total has not drifted.
# How much material is standing in shelves. Counted separately so the running
# floor volume stays exactly what it was and the two can be checked apart.
func shelf_volume_m3() -> float:
    var volume := 0.0
    for id in range(N * N):
        volume += maxf(0.0, shelf_top[id] - shelf_base[id]) * CELL * CELL
    return volume

func has_shelf(id: int) -> bool:
    return shelf_top[id] - shelf_base[id] > 0.001

func measure_ground_volume_m3() -> float:
    var volume := 0.0
    for h in height_values:
        # Include the below-grade soil inventory. Clamping at the original
        # surface would silently lose excavated volume from trench accounting.
        volume += maxf(0.0, h - BEDROCK_HEIGHT) * CELL * CELL
    # Material standing in overhangs is still material.
    return volume + shelf_volume_m3()

func mobile_volume_m3() -> float:
    var volume := 0.0
    for p in mobile:
        volume += float(p["m3"])
    return volume

func _point_to_segment_sq(p: Vector2, a: Vector2, b: Vector2) -> float:
    var line := b - a
    var t := clampf((p - a).dot(line) / maxf(line.length_squared(), 0.000001),
        0.0, 1.0)
    return p.distance_squared_to(a + line * t)

func cut_sweep(start: Vector3, finish: Vector3, tool_width_m: float,
        bucket_room_m3: float) -> Dictionary:
    # Compatibility entry point for controlled standalone fixtures.
    return commit_cut(propose_cut(start,finish,tool_width_m,bucket_room_m3),INF,INF)

# The shell pressing DOWN into soil displaces it, which the sweep below
# cannot see: that one smears along the direction of travel and needs
# horizontal distance to do anything at all. A boom-down plunge has almost
# none - measured 5.56 m of descent against 0.31 m of travel across
# playable_dig_regression's lower phase - so nothing was clearing the soil
# the shell was arriving in, and the only thing stopping it was the contact
# spring, at 89 mm of penetration against the 60 mm the visual gate allows.
#
# Soil comes out from under the footprint and goes to the ring just outside
# it, which is what a bucket pressed into dirt actually leaves behind. Volume
# is conserved exactly - every parcel taken from a column is absorbed by
# another column - and NOTHING enters the bucket here. Only real cutting
# does that.
#
# Returns the volume actually moved.
func press_surface(centre: Vector3, tool_width_m: float,
        max_transfer_m3: float) -> float:
    if not material_mechanics or max_transfer_m3 <= 0.0:
        return 0.0
    if not has_position(centre):
        return 0.0
    var reach: int = maxi(1, int(ceil(tool_width_m * 0.5 / CELL)))
    var middle: Vector2i = _index_from_world(centre)
    # Under the tool, and the ring one cell outside it.
    var under: Array[int] = []
    var around: Array[int] = []
    for dz in range(-reach - 1, reach + 2):
        for dx in range(-reach - 1, reach + 2):
            var cx: int = middle.x + dx
            var cz: int = middle.y + dz
            if cx < 0 or cz < 0 or cx >= N or cz >= N:
                continue
            var id: int = _idx(cx, cz)
            if absi(dx) <= reach and absi(dz) <= reach:
                under.append(id)
            else:
                around.append(id)
    if under.is_empty() or around.is_empty():
        return 0.0
    # Take from the highest column under the tool first: that is the one in
    # the shell's way, and lowering it is what lets the tool down.
    under.sort_custom(func(a, b): return height_values[a] > height_values[b])
    var moved := 0.0
    var next_out := 0
    # In fine ground the soil under the tool's own footprint gives way.
    var pressed := to_local(centre)
    _tool = {"kind": "seg", "a": Vector2(pressed.x, pressed.z),
        "b": Vector2(pressed.x, pressed.z),
        "r2": pow(maxf(tool_width_m * 0.5, FINE_CELL * 1.5), 2.0),
        "level": pressed.y, "flat": true}
    for id in under:
        if moved >= max_transfer_m3:
            break
        if columns[id].volume() <= 1e-8:
            continue
        var parcel_m3: float = minf(max_transfer_m3 - moved,
            minf(columns[id].volume() * 0.08, CELL * CELL * 0.06))
        if parcel_m3 <= 1e-8:
            continue
        # Spread outward evenly, so the berm goes round the tool instead of
        # piling against one side of it.
        var dest: int = around[next_out % around.size()]
        next_out += 1
        var parcel: MaterialBatch = columns[id].split(parcel_m3)
        columns[dest].absorb(parcel)
        _sync_column(id)
        _sync_column(dest)
        moved += parcel_m3
    _tool = {}
    if moved > 0.0:
        terrain_dirty = true
        terrain_revision += 1
    return moved

# The bucket shell may press, smear and smooth the surface, but this operation
# never adds material to the bucket. It transfers a small amount between
# neighbouring surface columns along the contact path, conserving the soil
# batch and its water while forming a low, loose displacement ahead of the tool.
func displace_surface_sweep(start: Vector3, finish: Vector3,
        tool_width_m: float, max_transfer_m3: float) -> float:
    if not material_mechanics or max_transfer_m3 <= 0.0:
        return 0.0
    var horizontal := Vector2(finish.x - start.x, finish.z - start.z)
    var distance := horizontal.length()
    if distance < 0.002:
        return 0.0
    var direction := Vector3(horizontal.x / distance, 0.0, horizontal.y / distance)
    var lateral := Vector3(-direction.z, 0.0, direction.x)
    var samples := maxi(1, int(ceil(distance / (CELL * 0.75))))
    var side_steps := maxi(1, int(ceil(tool_width_m / (CELL * 1.5))))
    var moved := 0.0
    var from_l := to_local(start)
    var to_l := to_local(finish)
    _tool = {"kind": "seg", "a": Vector2(from_l.x, from_l.z), "b": Vector2(to_l.x, to_l.z),
        "r2": pow(maxf(tool_width_m * 0.5, CELL), 2.0),
        "level": minf(from_l.y, to_l.y), "flat": true}
    for sample in range(samples + 1):
        var t := float(sample) / float(samples)
        var centre := start.lerp(finish, t)
        for side in range(-side_steps, side_steps + 1):
            if moved >= max_transfer_m3:
                break
            var source_world := centre + lateral * float(side) * CELL * 0.72
            var contact_depth := surface_height(source_world) - centre.y
            if contact_depth < -0.04 or contact_depth > 0.13:
                continue
            var dest_world := source_world + direction * CELL
            if not has_position(source_world) or not has_position(dest_world):
                continue
            var source_cell := _index_from_world(source_world)
            var dest_cell := _index_from_world(dest_world)
            var source_id := _idx(source_cell.x, source_cell.y)
            var dest_id := _idx(dest_cell.x, dest_cell.y)
            if source_id == dest_id or columns[source_id].volume() <= 1e-8:
                continue
            var height_difference := height_values[source_id] - height_values[dest_id]
            if height_difference <= 0.012:
                continue
            var parcel_m3 := minf(max_transfer_m3 - moved,
                minf(columns[source_id].volume() * 0.06,
                    height_difference * CELL * CELL * 0.12))
            if parcel_m3 <= 1e-8:
                continue
            var parcel: MaterialBatch = columns[source_id].split(parcel_m3)
            columns[dest_id].absorb(parcel)
            track_rut_depth[dest_id] = maxf(0.0,
                track_rut_depth[dest_id] - parcel_m3 / (CELL * CELL))
            _sync_column(source_id)
            _sync_column(dest_id)
            moved += parcel_m3
        if moved >= max_transfer_m3:
            break
    _tool = {}
    if moved > 0.0:
        terrain_dirty = true
        terrain_revision += 1
    return moved

# rake_rad and surcharge_pa feed MaterialBatch.resistance: how the tooth is
# presented to its own travel, and what the soil already in the bucket bears
# on the slice. Left at their defaults the cut resists as it was calibrated.
func propose_cut(start: Vector3, finish: Vector3, tool_width_m: float,
        bucket_room_m3: float, rake_rad: float = -1.0,
        surcharge_pa: float = 0.0) -> Dictionary:
    # Read-only: the machine applies this reaction BEFORE the next Jolt step.
    # Sample the actual moving bucket lip; no removal if motion stalls.
    var horizontal := Vector2(finish.x - start.x, finish.z - start.z)
    var movement := finish - start
    var moved := movement.length()
    if moved < (0.00001 if material_mechanics else 0.018) or bucket_room_m3 <= 0.00001 or not has_position(finish):
        return {"volume_m3": 0.0, "force_n": 0.0}
    # Mechanics mode: start/finish ARE the steel cutting edge (the caller
    # passes the toe's lowest front edge), so cut exactly there. The legacy
    # path kept a fixed 45 mm allowance below its reference point.
    var cut_level := minf(start.y, finish.y) - position.y - (0.0 if material_mechanics else LEGACY_EDGE_DROP_M)
    var segment_a := Vector2(start.x, start.z)
    var segment_b := Vector2(finish.x, finish.z)
    var width_sq := pow(maxf(0.25, tool_width_m * 0.52), 2)
    var volume := 0.0
    var pressure_sum := 0.0
    var cut_gravel_m3 := 0.0
    var cut_clay_m3 := 0.0
    # Volume per layer, so the bucket can show what is actually in it rather
    # than the nearest of the two the mixture model banks as.
    var cut_kinds: Dictionary = {}
    var candidate_count := 0
    var entries: Array[Dictionary] = []
    var occupied := 0.0
    var a_cell := _index_from_world(start)
    var b_cell := _index_from_world(finish)
    var start_l := to_local(start)
    var finish_l := to_local(finish)
    var local_a := Vector2(start_l.x, start_l.z)
    var local_b := Vector2(finish_l.x, finish_l.z)
    var margin := int(ceil(sqrt(width_sq)/CELL))+1
    for j in range(maxi(1,mini(a_cell.y,b_cell.y)-margin),mini(N-2,maxi(a_cell.y,b_cell.y)+margin)+1):
        for i in range(maxi(1,mini(a_cell.x,b_cell.x)-margin),mini(N-2,maxi(a_cell.x,b_cell.x)+margin)+1):
            var world_point := _world_at(i, j)
            var d2 := _point_to_segment_sq(Vector2(world_point.x, world_point.z),
                segment_a, segment_b)
            if d2 > width_sq:
                continue
            var id := _idx(i, j)
            var penetrated := height_values[id] - cut_level
            # In fine ground the tooth meets the points actually in its
            # path: a groove already cut to this level has nothing left in
            # it, and a ridge the cell average hides is still there to cut.
            if _fine_cell[id] != 0:
                penetrated = _fine_penetration(i, j, local_a, local_b, width_sq, cut_level)
            if penetrated <= 0.0:
                continue
            var cell_capacity := minf(minf(0.044, penetrated * 0.38),
                maxf(0.0, height_values[id] - BEDROCK_HEIGHT))
            if material_mechanics:
                cell_capacity = minf(cell_capacity,maxf(0.0,tool_width_m*minf(penetrated,0.5)*moved-volume)/(CELL*CELL))
            var swell := 1.0
            if material_mechanics:
                swell = (1.0+maxf(columns[id].void_ratio,columns[id].weighted("void_ratio_loose")))/(1.0+columns[id].void_ratio)
            var removed := minf(cell_capacity, (bucket_room_m3 - occupied) / (CELL * CELL*swell))
            if removed <= 0.0:
                break
            var parcel_volume := removed * CELL * CELL
            entries.append({"id":id,"m3":parcel_volume})
            volume += parcel_volume
            occupied += parcel_volume*swell
            var cut_kind: String = _soil_type(i, j)
            if cut_kind == "clay":
                cut_clay_m3 += parcel_volume
            else:
                cut_gravel_m3 += parcel_volume
            cut_kinds[cut_kind] = float(cut_kinds.get(cut_kind, 0.0)) + parcel_volume
            var soil: Dictionary = SOIL_TYPES[cut_kind]
            var hardness: float = float(CUT_HARDNESS.get(cut_kind, 1.0))
            if cut_kind != "rock":
                hardness *= DIG_EASE
            pressure_sum += hardness * (columns[id].resistance(tool_width_m,minf(penetrated,0.5),rake_rad,surcharge_pa) if material_mechanics else float(soil["cut_pressure_pa"]) * removed * tool_width_m)
            candidate_count += 1
    var force := pressure_sum/maxf(1.0,float(candidate_count)*(1.0 if material_mechanics else 0.25))
    if not material_mechanics: force = minf(22000.0,force)
    return {"volume_m3":volume,"loose_m3":occupied,"force_n":force,
        "gravel_m3":cut_gravel_m3,"clay_m3":cut_clay_m3,"kinds":cut_kinds,
        "entries":entries,"revision":terrain_revision,"travel_m":moved,
        "cut_level":cut_level,"tool":[local_a, local_b, width_sq, cut_level]}

func commit_cut(proposal: Dictionary, available_force: float, available_work: float,
        receipt_id: int = 0, sink: MaterialBatch = null) -> Dictionary:
    var empty := {"volume_m3":0.0,"loose_m3":0.0,"force_n":float(proposal.get("force_n",0.0))}
    if not proposal.has("entries"): return empty
    if receipt_id == 0: receipt_id = last_receipt_id+1
    var force := float(proposal["force_n"])
    last_cut_force_n = force
    peak_cut_force_n = maxf(peak_cut_force_n,force)
    if receipt_id <= last_receipt_id or int(proposal["revision"]) != terrain_revision or available_work <= 0.0 or available_force <= 0.0:
        rejected_cuts += 1
        return empty
    if not material_mechanics and available_force < force:
        rejected_cuts += 1
        return empty
    last_receipt_id = receipt_id
    var fraction := minf(1.0,available_work/maxf(force*float(proposal["travel_m"]),1e-9))
    # Short of force the tooth takes a thinner slice rather than refusing the
    # whole cut. Removed volume scales with the force actually mobilised.
    var force_fraction := clampf(available_force/maxf(force,1e-9),0.0,1.0)
    if force_fraction < 1.0: partial_cuts += 1
    fraction = minf(fraction,force_fraction)
    var volume := 0.0
    var loose := 0.0
    var tooth: float = float(proposal.get("cut_level", -INF))
    var path: Array = proposal.get("tool", [])
    if path.size() == 4:
        _tool = {"kind": "seg", "a": path[0], "b": path[1], "r2": path[2], "level": path[3]}
    for entry in proposal["entries"]:
        var id := int(entry["id"])
        if bored.size() == N * N:
            bored[id] = 0
        var amount := float(entry["m3"])*fraction
        # A deep bite into the foot of a bank leaves the brow standing.
        #
        # Without this the tooth could be a metre under the top of a face and
        # the cut would still take the material off the TOP, because a
        # heightfield has nowhere else to put it. That is why this ground has
        # never been able to undercut anything. The material above the bite
        # becomes a shelf; the floor drops to the tooth; and because the
        # conserved batch is unchanged by the move, only what the bucket
        # actually takes leaves the column.
        _open_undercut(id, tooth)
        if material_mechanics:
            var extracted := columns[id].split(amount)
            extracted.loosen()
            loose += extracted.volume()
            (sink if sink != null else bucket_inventory).absorb(extracted)
            track_rut_depth[id] = maxf(0.0,
                track_rut_depth[id] - amount / (CELL * CELL))
            _sync_column(id)
        else:
            _set_height(id, height_values[id] - amount / (CELL * CELL))
            loose += amount
        # Cutting removes from the top: any loose cover goes first.
        loose_depth[id] = clampf(loose_depth[id]-amount/(CELL*CELL),0.0,maxf(0.0,height_values[id]-BEDROCK_HEIGHT))
        volume += amount
    _tool = {}
    if volume > 0.0:
        terrain_dirty = true
        extracted_total_m3 += volume
        cut_events += 1
        terrain_revision += 1
        if sink == null:
            for kind in proposal.get("kinds", {}):
                bucket_kinds[kind] = float(bucket_kinds.get(kind, 0.0))                     + float(proposal["kinds"][kind]) * fraction
    return {"volume_m3": volume, "loose_m3":loose,"force_n": force*fraction,
        "fraction":fraction,
        "work_j":force*float(proposal["travel_m"])*fraction,
        "gravel_m3":float(proposal["gravel_m3"])*fraction,
        "clay_m3":float(proposal["clay_m3"])*fraction}

# Turns the material standing above a deep bite into a shelf. Does nothing
# unless the tooth is well under the top of the column and there is no shelf
# there already.
func _open_undercut(id: int, tooth: float) -> void:
    if tooth == -INF or has_shelf(id):
        return
    var brow: float = height_values[id] - tooth
    if brow < UNDERCUT_MIN_M:
        return
    if tooth - BEDROCK_HEIGHT < 0.05:
        return
    shelf_base[id] = tooth
    shelf_top[id] = height_values[id]
    _shelf_m3 += (shelf_top[id] - shelf_base[id]) * CELL * CELL
    # The floor is the column less whatever now stands in the shelf, which
    # _sync_column works out; the legacy path has no column to ask.
    if material_mechanics:
        _sync_column(id)
    else:
        _set_height(id, tooth)
    # Loose cover rode up with the brow; it is on the shelf now, not the floor.
    loose_depth[id] = 0.0

# Drops a shelf onto the floor beneath it as loose material.
func _collapse_shelf(id: int) -> void:
    if not has_shelf(id):
        return
    var thickness: float = shelf_top[id] - shelf_base[id]
    shelf_base[id] = 0.0
    shelf_top[id] = 0.0
    _shelf_m3 -= thickness * CELL * CELL
    if material_mechanics:
        _sync_column(id)
    else:
        _set_height(id, height_values[id] + thickness)
    # What falls is disturbed, so it lands loose and runs to repose.
    loose_depth[id] = minf(loose_depth[id] + thickness,
        maxf(0.0, height_values[id] - BEDROCK_HEIGHT))
    _touch(id)

# Is this shelf still attached to ground that can hold it up? A shelf cell is
# supported when bank within SHELF_REACH_M still rises to meet its underside.
func _shelf_supported(id: int) -> bool:
    var reach: int = maxi(1, int(ceil(SHELF_REACH_M / CELL)))
    var i := id % N
    var j := id / N
    for dj in range(-reach, reach + 1):
        for di in range(-reach, reach + 1):
            var x := i + di
            var z := j + dj
            if x < 0 or z < 0 or x >= N or z >= N:
                continue
            if Vector2(float(di), float(dj)).length() * CELL > SHELF_REACH_M:
                continue
            var other := _idx(x, z)
            if other == id:
                continue
            if height_values[other] >= shelf_base[id] - 0.02:
                return true
    return false

func _sync_column(id: int) -> void:
    # The batch is still the whole column's material. A shelf is a GEOMETRIC
    # split of it, not a second store: whatever stands in the shelf is not
    # also standing on the floor, so the floor is the column less the shelf.
    # That way one conserved batch per cell keeps being the single truth and
    # nothing about the mass ledger has to learn a new shape.
    var shelf: float = maxf(0.0, shelf_top[id] - shelf_base[id])
    _set_height(id, BEDROCK_HEIGHT
        + columns[id].volume() / (CELL * CELL) - shelf)
    material_ids[id] = _kind_index(_surface_kind(id))
    # Every height change in the mechanics path comes through here, which is
    # why this one line is enough to keep the slump's marked set honest.
    _touch(id)

func mass_totals() -> Dictionary:
    var totals := {"water":0.0}
    var batches: Array = columns.duplicate()
    batches.append(bucket_inventory)
    batches.append(offsite_inventory)
    batches.append(blade_inventory)
    for container in containers:
        batches.append(container["inventory"])
    for parcel in mobile:
        if parcel.has("batch"): batches.append(parcel["batch"])
    for batch in batches:
        totals["water"] += batch.water+batch.free_water
        for key in batch.dry:
            totals[key] = float(totals.get(key,0.0))+float(batch.dry[key])
    return totals

func mass_error_kg() -> float:
    var current := mass_totals()
    var largest := 0.0
    for key in initial_mass:
        largest = maxf(largest,absf(float(current.get(key,0.0))-float(initial_mass[key])))
    return largest

# Soil a FULL bucket cuts has nowhere to go but over the lip ahead of it.
# It leaves as loose parcels where the particle budget allows, and whatever
# is left over is laid on the column just ahead of the tooth, so the
# conserved batch always lands somewhere and the ground stays exact.
func spill_ahead(batch: MaterialBatch, world_tip: Vector3, velocity: Vector3) -> float:
    var volume: float = batch.volume()
    if volume <= 1e-10:
        return 0.0
    var ahead := Vector3(velocity.x, 0.0, velocity.z)
    ahead = ahead.normalized() if ahead.length_squared() > 1e-8 else Vector3.ZERO
    release_soil(world_tip + ahead * 0.15 + Vector3.UP * 0.10, velocity,
        volume, batch.kind(), batch)
    if batch.volume() > 1e-10:
        var landing := world_tip + ahead * CELL
        if not has_position(landing):
            landing = world_tip
        var cell := _index_from_world(landing)
        var id := _idx(cell.x, cell.y)
        columns[id].absorb(batch)
        _sync_column(id)
        terrain_dirty = true
        terrain_revision += 1
    spill_events += 1
    return volume

func release_soil(world_tip: Vector3, direction: Vector3,
        amount_m3: float, kind: String = "gravel",
        source: MaterialBatch = null) -> float:
    var store: MaterialBatch = source if source != null else bucket_inventory
    if amount_m3 <= 0.0:
        return 0.0
    if material_mechanics:
        amount_m3 = minf(amount_m3,store.volume())
        if amount_m3 < 1e-10: return 0.0
        kind = store.kind()
    var available := MAX_PARTICLES - mobile.size()
    if available <= 0:
        return 0.0
    var requested := mini(available, maxi(1, int(ceil(amount_m3 / PARCEL_M3))))
    var released := minf(amount_m3, float(requested) * PARCEL_M3)
    for n in range(requested):
        var volume := minf(PARCEL_M3, released - float(n) * PARCEL_M3)
        if volume <= 0.0000001:
            continue
        _spill_index += 1
        var phase := float(_spill_index) * 2.3999632
        # Spread across roughly the width of the bucket, not a 130 mm disc.
        #
        # Every parcel of a tipping load spawns on the same tick, and at the
        # old radius forty-odd of them landed inside each other and fell as a
        # single rope - with the clods in place it read as a screw thread
        # hanging off the tooth. The golden angle keeps successive parcels
        # well apart around the ring; the radius and the sideways velocity
        # are what turn the rope into a curtain.
        # The stream is fanned by VELOCITY, not by where parcels start.
        #
        # Spreading the spawn point across the bucket's width looked like the
        # obvious way to turn a pour into a curtain, and it is the wrong one:
        # a tooth is usually in or against a bank, so an offset of even 150 mm
        # drops parcels inside terrain, and a parcel inside terrain is
        # deposited on the tick it is created. Measured, a full bucket poured
        # out with 814 spill events and not one parcel ever in flight.
        #
        # So they start in a tight group just clear of the tooth and fan out
        # as they fall, which is both safe and what a pour actually does.
        var radial := 0.05 * sqrt(fmod(float(_spill_index) * 0.6180339, 1.0))
        var point := world_tip + Vector3(cos(phase) * radial,
            0.10 + fmod(float(_spill_index) * 0.013, 0.06), sin(phase) * radial)
        var velocity := direction * 0.8 + Vector3(sin(phase) * 0.78,
            0.40 + float(_spill_index % 4) * 0.08, cos(phase) * 0.78)
        # Each parcel gets its own turn, size and shade, settled once when it
        # is created. A stream of lumps that are all the same size, the same
        # way up and the same colour reads as one object sliding out.
        mobile.append({"pos": point, "vel": velocity, "m3": volume,
            "material": kind, "age": 0.0, "bounces": 0,
            "spin": Basis.from_euler(Vector3(
                fmod(phase * 1.7, TAU), fmod(phase * 2.9, TAU),
                fmod(phase * 0.6, TAU))),
            "bulk": 0.78 + fmod(float(_spill_index) * 0.37, 0.52),
            "shade": 0.86 + fmod(float(_spill_index) * 0.23, 0.30)})
        if material_mechanics:
            mobile.back()["batch"] = store.split(volume)
    # Tipping takes the layers out in the proportions they went in.
    if source == null and not bucket_kinds.is_empty():
        var left: float = maxf(0.0, bucket_inventory.volume())
        var was: float = left + released
        var keep: float = 0.0 if was <= 1e-9 else clampf(left / was, 0.0, 1.0)
        for layer in bucket_kinds.keys():
            bucket_kinds[layer] = float(bucket_kinds[layer]) * keep
            if float(bucket_kinds[layer]) < 1e-7:
                bucket_kinds.erase(layer)
    peak_particles = maxi(peak_particles, mobile.size())
    spill_events += 1
    mobile_dirty = true
    return released

# Open containers that catch falling material instead of the ground, such as
# the trailer tray. Each holds its own batch and is counted in mass_totals().
func register_container(node: Node3D, size: Vector3, centre: Vector3) -> int:
    containers.append({"node":node,"size":size,"centre":centre,
        "inventory":BATCH.new(),"kinds":{}})
    return containers.size()-1

# What a container is holding, for drawing it. The mixture model banks as
# clay or gravel, so this is the nearer of the two rather than the layer it
# was cut from - a tray is filled from several places and ends up a mix.
# Puts a saved site back.
#
# The columns are re-banked from the restored heights rather than restored
# themselves - see site_memory.gd for why - so the mass ledger is re-based
# here too. Everything downstream is marked dirty through the normal path, so
# the surface, the collision map and the stability sweep all pick it up
# exactly as they would after a cut.
# Puts the ground back the way it ships, discarding everything dug.
func reset_ground() -> void:
    _initialise_data()
    _fine_clear()
    _shelf_m3 = 0.0
    if material_mechanics:
        columns.clear()
        for id in range(N * N):
            columns.append(BATCH.bank(BANKED_AS[KIND_ORDER[material_ids[id]]],
                maxf(0.0, height_values[id] - BEDROCK_HEIGHT) * CELL * CELL))
        initial_mass = mass_totals()
    mobile.clear()
    mobile_dirty = true
    for id in range(N * N):
        _collision_map[id] = height_values[id] / CELL
    _ground_m3 = measure_ground_volume_m3()
    initial_ground_m3 = _ground_m3
    extracted_total_m3 = 0.0
    deposited_total_m3 = 0.0
    offsite_m3 = 0.0
    bucket_inventory = BATCH.new()
    offsite_inventory = BATCH.new()
    bucket_kinds.clear()
    _chunk_dirty.fill(1)
    _collision_dirty = true
    terrain_revision += 1
    _rebuild_terrain(_chunks_across * _chunks_across)

func restore_ground(heights: PackedFloat32Array, materials: PackedByteArray,
        loose: PackedFloat32Array, base: PackedFloat32Array,
        top: PackedFloat32Array) -> void:
    _fine_clear()
    _shelf_m3 = 0.0
    for id in range(N * N):
        material_ids[id] = materials[id]
        loose_depth[id] = loose[id]
        shelf_base[id] = base[id]
        shelf_top[id] = top[id]
        _shelf_m3 += maxf(0.0, top[id] - base[id]) * CELL * CELL
        if material_mechanics:
            # The batch is the whole column: floor plus whatever stands in
            # the shelf above it.
            columns[id] = BATCH.bank(BANKED_AS[KIND_ORDER[materials[id]]],
                (maxf(0.0, heights[id] - BEDROCK_HEIGHT)
                    + maxf(0.0, top[id] - base[id])) * CELL * CELL)
        _set_height(id, heights[id])
    _ground_m3 = measure_ground_volume_m3()
    initial_ground_m3 = _ground_m3
    extracted_total_m3 = 0.0
    deposited_total_m3 = 0.0
    offsite_m3 = 0.0
    bucket_inventory = BATCH.new()
    offsite_inventory = BATCH.new()
    bucket_kinds.clear()
    if material_mechanics:
        initial_mass = mass_totals()
    _chunk_dirty.fill(1)
    _collision_dirty = true
    terrain_dirty = true
    terrain_revision += 1
    _rebuild_terrain(_chunks_across * _chunks_across)

func container_kind(index: int) -> String:
    if index < 0 or index >= containers.size():
        return "gravel"
    var store: MaterialBatch = containers[index]["inventory"]
    return "clay" if store.kind() == "clay" else "gravel"

# The soil a container's load looks like: whichever layer most of it came
# from. container_kind stays the mechanical answer.
func container_display_kind(index: int) -> String:
    if index < 0 or index >= containers.size():
        return "topsoil"
    var best := ""
    var most := 0.0
    var seen: Dictionary = containers[index]["kinds"]
    for kind in seen:
        if float(seen[kind]) > most:
            most = float(seen[kind])
            best = str(kind)
    return best if best != "" else container_kind(index)

func container_volume_m3(index: int) -> float:
    if index < 0 or index >= containers.size(): return 0.0
    return float(containers[index]["inventory"].volume())

# What a container is carrying, in kilogrammes. Asked for by the trailer HUD:
# a cubic metre of dry clay and a cubic metre of saturated gravel are not the
# same load, and the batch already knows which it is holding.
func container_mass_kg(index: int) -> float:
    if index < 0 or index >= containers.size(): return 0.0
    return float(containers[index]["inventory"].mass())

# Tip material back out of a container. Returns the volume actually released.
func discharge_container(index: int, world_point: Vector3, direction: Vector3,
        amount_m3: float) -> float:
    if index < 0 or index >= containers.size(): return 0.0
    var store: MaterialBatch = containers[index]["inventory"]
    if amount_m3 > 0.0 and store.volume() > 0.0:
        last_discharge_ms = Time.get_ticks_msec()
    return release_soil(world_point,direction,minf(amount_m3,store.volume()),
        store.kind(),store)

func _catching_container(world_pos: Vector3) -> int:
    # Containers hold a material batch, which only the mechanics path creates.
    # Catching in the legacy path would drop the parcel's mass on the floor.
    if not material_mechanics:
        return -1
    for n in range(containers.size()):
        var node: Node3D = containers[n]["node"]
        if not is_instance_valid(node): continue
        var local: Vector3 = node.to_local(world_pos)-Vector3(containers[n]["centre"])
        var half: Vector3 = Vector3(containers[n]["size"])*0.5
        if absf(local.x)<half.x and absf(local.z)<half.z and absf(local.y)<half.y:
            return n
    return -1

func _deposit_particle(p: Dictionary) -> void:
    var volume: float = p["m3"]
    var caught := _catching_container(p["pos"])
    if caught >= 0:
        if material_mechanics and p.has("batch"):
            containers[caught]["inventory"].absorb(p["batch"])
        # What it looks like: the layer each parcel was cut from, as the
        # bucket shows it. The conserved mixture only banks as clay or
        # gravel, and a topsoil load reported as gravel drew near-white.
        var seen: Dictionary = containers[caught]["kinds"]
        var shown := str(p["material"])
        seen[shown] = float(seen.get(shown, 0.0)) + volume
        deposited_total_m3 += volume
        return
    var coords := _index_from_world(p["pos"])
    if has_position(p["pos"]):
        var id := _idx(coords.x, coords.y)
        if material_mechanics:
            # Height and material ID are derived from the column inventory.
            columns[id].absorb(p["batch"])
            track_rut_depth[id] = maxf(0.0,
                track_rut_depth[id] - volume / (CELL * CELL))
            _sync_column(id)
        else:
            _set_height(id, height_values[id] + volume / (CELL * CELL))
            # Deposited clay must turn the receiving cell into clay.
            material_ids[id] = _kind_index(str(p["material"]))
        loose_depth[id] += volume / (CELL * CELL)
        deposited_total_m3 += volume
        terrain_dirty = true
    else:
        offsite_m3 += volume
        if material_mechanics: offsite_inventory.absorb(p["batch"])
    terrain_revision += 1

func _step_mobile(dt: float) -> void:
    for n in range(mobile.size() - 1, -1, -1):
        var p: Dictionary = mobile[n]
        var v: Vector3 = p["vel"]
        var point: Vector3 = p["pos"]
        var soil: Dictionary = SOIL_TYPES[str(p["material"])]
        v.y -= GRAVITY * dt
        v.x *= maxf(0.0, 1.0 - float(soil["flow_drag"]) * dt * 0.14)
        v.z *= maxf(0.0, 1.0 - float(soil["flow_drag"]) * dt * 0.14)
        point += v * dt
        # A parcel that enters an open container is caught there and never
        # reaches the ground, so it must be tested on the way through.
        if _catching_container(point) >= 0:
            p["pos"] = point
            _deposit_particle(p)
            mobile.remove_at(n)
            mobile_dirty = true
            continue
        var contact_height := surface_height(point) + 0.06
        if point.y <= contact_height:
            if int(p["bounces"]) < (2 if str(p["material"]) == "gravel" else 0) and v.length() > 1.8:
                point.y = contact_height + 0.02
                v.y = absf(v.y) * 0.16
                v.x *= 0.57
                v.z *= 0.57
                p["bounces"] = int(p["bounces"]) + 1
            else:
                p["pos"] = point
                _deposit_particle(p)
                mobile.remove_at(n)
                terrain_dirty = true
                mobile_dirty = true
                continue
        p["pos"] = point
        p["vel"] = v
        p["age"] = float(p["age"]) + dt
        mobile[n] = p
    mobile_dirty = true

func _strength(id: int) -> Dictionary:
    # Drained c-phi and bulk unit weight for the in-situ column. Disturbance
    # degrades peak toward residual cohesion, matching cut resistance.
    if material_mechanics:
        var col: MaterialBatch = columns[id]
        if col.volume() <= 1e-9:
            return {"c":0.0,"phi":deg_to_rad(33.0),"gamma":17000.0,"repose":deg_to_rad(37.0)}
        var c := lerpf(col.weighted("effective_cohesion_peak_pa"),
            col.weighted("effective_cohesion_residual_pa"),col.damage)
        return {"c":c,"phi":deg_to_rad(col.weighted("phi_peak_deg")),
            "gamma":col.mass()/col.volume()*GRAVITY,
            "repose":deg_to_rad(col.weighted("repose_static_deg"))}
    BATCH.setup()
    var kind: String = KIND_ORDER[material_ids[id]]
    var key := "moist_silty_clay" if BANKED_AS[kind] == "clay" else "loose_gravel"
    var p: Dictionary = BATCH.profiles[key]
    var soil: Dictionary = SOIL_TYPES[kind]
    return {"c":float(p["effective_cohesion_peak_pa"]),"phi":deg_to_rad(float(p["phi_peak_deg"])),
        "gamma":float(soil["density"])*GRAVITY,"repose":deg_to_rad(float(soil["repose_deg"]))}

static func culmann_critical_height(c: float, phi: float, gamma: float, beta: float) -> float:
    # Culmann planar-wedge critical height of a face at angle beta.
    if beta <= phi + 1e-4: return INF
    return 4.0*c/gamma*sin(beta)*cos(phi)/maxf(1.0-cos(beta-phi),1e-9)

static func stable_face_angle(c: float, phi: float, gamma: float, height: float) -> float:
    # Steepest face (rad) that stands at this height. Hc falls monotonically
    # with beta, so bisect between phi and the grid's steepest face.
    var top := deg_to_rad(MAX_FACE_DEG)
    if c <= 0.0 or height <= 0.0: return phi if c <= 0.0 else top
    if culmann_critical_height(c,phi,gamma,top) >= height: return top
    var lo := phi
    var hi := top
    for _n in range(18):
        var mid := 0.5*(lo+hi)
        if culmann_critical_height(c,phi,gamma,mid) >= height: lo = mid
        else: hi = mid
    return lo

func _face_height(high: int, low: int, step: int, threshold: float) -> float:
    # Measure the whole steep face, not one 0.225 m cell step: walk uphill
    # from the high cell and downhill from the low cell while the gradient
    # stays steeper than the friction angle.
    var top := high
    var toe := low
    for _n in range(24):
        var nxt := top - step
        if nxt < 0 or nxt >= N*N or absi((nxt % N) - (top % N)) > 1: break
        if height_values[nxt] - height_values[top] <= threshold: break
        top = nxt
    for _n in range(24):
        var nxt := toe + step
        if nxt < 0 or nxt >= N*N or absi((nxt % N) - (toe % N)) > 1: break
        if height_values[toe] - height_values[nxt] <= threshold: break
        toe = nxt
    return height_values[top] - height_values[toe]

func _mark_slump(id: int) -> void:
    if id < 0 or id >= N * N or _slump_flag[id] != 0:
        return
    _slump_flag[id] = 1
    _slump_queue.append(id)

# Marks a cell and its four neighbours. Both of them, because the pass walks
# EDGES owned by a cell - the one to its +i and the one to its +j - so a cell
# that changes needs its -i and -j neighbours tested as well, and those edges
# belong to those neighbours.
func _touch(id: int) -> void:
    _mark_slump(id)
    _mark_chunk(id)
    # The collision heightmap is patched at the one cell that moved. Every
    # caller sets the height and then marks, so this is always the new value,
    # and it replaces re-dividing every cell in the grid on each rebuild.
    _collision_map[id] = (height_values[id]
        - (FINE_SINK_M if _fine_cell[id] == 2 else 0.0)) / CELL
    var i := id % N
    var j := id / N
    if i > 0: _mark_slump(id - 1)
    if i < N - 1: _mark_slump(id + 1)
    if j > 0: _mark_slump(id - N)
    if j < N - 1: _mark_slump(id + N)
    # A vertex on a chunk edge is shared with the chunk next door, and the
    # normal at it is computed from neighbours that may lie across the seam,
    # so both sides are rebuilt or the join shows as a crease.
    if i > 0: _mark_chunk(id - 1)
    if i < N - 1: _mark_chunk(id + 1)
    if j > 0: _mark_chunk(id - N)
    if j < N - 1: _mark_chunk(id + N)

func _mark_chunk(id: int) -> void:
    var cx: int = mini((id % N) / CHUNK, _chunks_across - 1)
    var cz: int = mini((id / N) / CHUNK, _chunks_across - 1)
    _chunk_dirty[cz * _chunks_across + cx] = 1
    _collision_dirty = true
    water_dirty[cz * _chunks_across + cx] = 1

# The cells this pass will test: everything marked since the last one, up to
# the budget, plus a slice of the background sweep.
func _slump_work() -> PackedInt32Array:
    var work := PackedInt32Array()
    while not _slump_queue.is_empty() and work.size() < SLUMP_BUDGET:
        var id: int = _slump_queue[_slump_queue.size() - 1]
        _slump_queue.remove_at(_slump_queue.size() - 1)
        _slump_flag[id] = 0
        work.append(id)
    for _n in range(SWEEP_SLICE):
        # The background sweep is insurance against a missed mark, and only
        # ground somebody is near needs that insurance promptly. Cells out in
        # the far field are skipped rather than tested; the cursor still
        # walks past them, so when a machine arrives they come straight back
        # into the rotation.
        var at := _grid_local(_sweep_cursor % N, _sweep_cursor / N)
        if _focus_distance(at) <= LIVE_RADIUS_M:
            work.append(_sweep_cursor)
        _sweep_cursor = (_sweep_cursor + 1) % (N * N)
    return work

var moved_shelf := false

func _slump(dt: float) -> void:
    # Two-state slope stability, evaluated on a snapshot and applied at once
    # so the result does not depend on sweep order (no corner drift).
    #  * Loose material (spoil, debris, failed faces) runs to its static
    #    angle of repose.
    #  * Undisturbed bank stands on a cut face by cohesion up to the Culmann
    #    critical height for that face angle; beyond it the face fails and
    #    the failed material becomes loose and runs to repose.
    var rate := clampf(dt * 2.2, 0.0, 0.25)
    var flows: Array[Vector2i] = []      # (donor, receiver)
    var amounts := PackedFloat32Array()
    var from_loose := PackedFloat32Array()
    var outflow := PackedFloat32Array()
    outflow.resize(N*N)
    outflow.fill(0.0)
    var strength_cache: Dictionary = {}
    var work := _slump_work()
    # A brow that has lost the ground holding it up comes down. Checked on
    # the same marked set as slope failure, because an undercut is a slope
    # failure the heightfield could not previously express.
    for shelf_id in work:
        if has_shelf(shelf_id) and not _shelf_supported(shelf_id):
            _collapse_shelf(shelf_id)
            moved_shelf = true
    for source_id in work:
            var i := source_id % N
            var j := source_id / N
            # The original walked i and j from 1 to N-2, so the outermost ring
            # never owned an edge. Same here, stated as a test because the
            # cells now arrive in any order.
            if i < 1 or j < 1 or i > N - 2 or j > N - 2: continue
            for k in range(2):
                if (k == 0 and i >= N - 2) or (k == 1 and j >= N - 2): continue
                var step := 1 if k == 0 else N
                var neighbor := source_id + step
                var dh := height_values[source_id] - height_values[neighbor]
                if absf(dh) < 1e-6: continue
                var high := source_id if dh > 0.0 else neighbor
                var low := neighbor if dh > 0.0 else source_id
                if bored.size() == N * N and bored[low] != 0: continue
                var walk := step if high == source_id else -step
                dh = absf(dh)
                if not strength_cache.has(high): strength_cache[high] = _strength(high)
                var st: Dictionary = strength_cache[high]
                var repose_excess := dh - tan(float(st["repose"])) * CELL
                if repose_excess <= 0.0: continue
                var available := maxf(0.0, height_values[high] - BEDROCK_HEIGHT)
                var loose_here := minf(loose_depth[high], available)
                var phi: float = st["phi"]
                var face := _face_height(high, low, walk, tan(phi) * CELL)
                var beta := stable_face_angle(float(st["c"]), phi, float(st["gamma"]), face)
                var face_fails := dh > tan(beta) * CELL
                var move_h := 0.0
                var loose_part := 0.0
                if face_fails:
                    move_h = repose_excess * rate
                    loose_part = minf(move_h, loose_here)
                else:
                    move_h = minf(repose_excess, loose_here) * rate
                    loose_part = move_h
                if move_h < 0.000001: continue
                flows.append(Vector2i(high, low))
                amounts.append(move_h)
                from_loose.append(loose_part)
                outflow[high] += move_h
    if flows.is_empty(): return
    # Never drain a column below bedrock or its loose layer below zero when
    # several neighbours pull from it in the same pass.
    for n in range(flows.size()):
        var donor := flows[n].x
        var cap := maxf(0.0, height_values[donor] - BEDROCK_HEIGHT)
        var factor := 1.0 if outflow[donor] <= cap else cap / outflow[donor]
        amounts[n] *= factor
        from_loose[n] = minf(from_loose[n] * factor, amounts[n])
    var moved := false
    for n in range(flows.size()):
        var donor := flows[n].x
        var receiver := flows[n].y
        var move_h := amounts[n]
        if move_h < 0.000001: continue
        var arrived := move_h
        if material_mechanics:
            var piece := columns[donor].split(move_h*CELL*CELL)
            # Failed bank is disturbed material once it has moved; it bulks.
            piece.loosen()
            arrived = piece.volume()/(CELL*CELL)
            columns[receiver].absorb(piece)
            track_rut_depth[receiver] = maxf(0.0,
                track_rut_depth[receiver] - arrived)
            _sync_column(donor)
            _sync_column(receiver)
        else:
            _set_height(donor, height_values[donor] - move_h)
            _set_height(receiver, height_values[receiver] + move_h)
        loose_depth[donor] = maxf(0.0, loose_depth[donor] - from_loose[n])
        loose_depth[receiver] += arrived
        # Both ends have changed height, so both neighbourhoods go back in for
        # the next pass: this is what lets a slump run downhill over several
        # passes instead of stopping after one.
        _touch(donor)
        _touch(receiver)
        moved = true
    for n in range(flows.size()):
        var d := flows[n].x
        loose_depth[d] = minf(loose_depth[d], maxf(0.0, height_values[d] - BEDROCK_HEIGHT))
    if moved or moved_shelf:
        terrain_dirty = true
        terrain_revision += 1
        moved_shelf = false

func _physics_process(delta: float) -> void:
    PROBE.enter("earthworks")
    PROBE.enter("  mobile parcels")
    _step_mobile(delta)
    PROBE.leave("  mobile parcels")
    slump_clock += delta
    dirty_clock += delta
    _fine_update(delta)
    if slump_clock >= 0.12:
        PROBE.enter("  slump sweep")
        _slump(slump_clock)
        PROBE.leave("  slump sweep")
        PROBE.enter("  fine slump")
        _fine_slump()
        PROBE.leave("  fine slump")
        slump_clock = 0.0
    if terrain_dirty and dirty_clock >= 0.18:
        PROBE.enter("  terrain rebuild")
        _rebuild_terrain()
        PROBE.leave("  terrain rebuild")
        dirty_clock = 0.0
    if mobile_dirty:
        PROBE.enter("  particle rebuild")
        _rebuild_particles()
        PROBE.leave("  particle rebuild")
    # Fine colliders follow the ground every tick, as the cut does: on the
    # drawn frame they lagged by a varying number of ticks, and what the
    # machine stood on depended on the frame rate.
    if not fine_chunks.is_empty():
        PROBE.enter("  fine collider")
        for slot in fine_chunks:
            var rec: Dictionary = fine_chunks[slot]
            if bool(rec["full"]) or not (rec["dirty"] as Dictionary).is_empty():
                _fine_refresh(rec, false)
        PROBE.leave("  fine collider")
    PROBE.leave("earthworks")

# Dozer blade. The blade cuts below grade and pushes what it cuts straight
# ahead as a surface pile; it never carries material. Volume moves from the
# bank, through the blade's own store, to loose material in a single tick,
# so mass accounting never sees a gap and nothing is created or destroyed.
func blade_push(start: Vector3, finish: Vector3, blade_width_m: float,
        available_force: float, available_work: float,
        release_point: Vector3, direction: Vector3) -> Dictionary:
    var proposal := propose_cut(start,finish,blade_width_m,MAX_BUCKET_M3)
    if float(proposal.get("force_n",0.0)) <= 0.0:
        return {"volume_m3":0.0,"force_n":0.0}
    # The pull buys more cut, but the soil still pushes back with its own
    # force: taking the force down instead took the blade's reaction with it
    # (rear_blade_smoke, 84 N where it asks for a real push-back).
    var result := commit_cut(proposal,available_force/BLADE_EASE,available_work/BLADE_EASE,0,blade_inventory)
    if float(result["volume_m3"]) > 0.0:
        release_soil(release_point,direction,blade_inventory.volume(),"gravel",blade_inventory)
    return result

# ------------------------------------------------------------- fine ground

func _fine_setup() -> void:
    fine_detail.resize(FINE_N * FINE_N)
    fine_detail.fill(0.0)
    _fine_cell.resize(N * N)
    _fine_cell.fill(0)
    _fine_root = Node3D.new()
    _fine_root.name = "FineGround"
    add_child(_fine_root)

# The machines working ground, in world space; the sandbox calls this every
# tick. Nothing given, nothing is fine - which is what the headless soil
# fixtures get.
func set_fine_focus(points: Array[Vector3]) -> void:
    fine_focus.clear()
    for point in points:
        var here := to_local(point)
        fine_focus.append(Vector3(here.x, 0.0, here.z))

func is_fine_at(world_pos: Vector3) -> bool:
    if fine_chunks.is_empty() or not has_position(world_pos):
        return false
    var cell := _index_from_world(world_pos)
    return _fine_cell[_idx(cell.x, cell.y)] != 0

func fine_chunk_count() -> int:
    return fine_chunks.size()

# The ground shader, with its vertex stage replaced by one that lifts a flat
# 0.15 m grid onto the heights in a texture. Everything the fragment stage
# paints - soil colour, strata, wet, grass wash, cloud shadow - is the same
# code, so fine and coarse ground cannot drift apart in look.
func _make_fine_shader(code: String) -> Shader:
    var from := code.find("void vertex() {")
    var to := code.find("void fragment() {")
    if from < 0 or to < 0:
        return null
    var vertex := """uniform sampler2D fine_heights : filter_nearest;
uniform sampler2D fine_colours : filter_linear;
uniform float fine_cell = 0.15;
uniform vec2 coarse_size = vec2(21.0);
void vertex() {
    // UV carries the fine vertex index; the height texture has a one-vertex
    // border so the normals at a chunk edge see the next chunk's ground.
    ivec2 k = ivec2(UV + vec2(0.5)) + ivec2(1);
    float h = texelFetch(fine_heights, k, 0).r;
    float hl = texelFetch(fine_heights, k - ivec2(1, 0), 0).r;
    float hr = texelFetch(fine_heights, k + ivec2(1, 0), 0).r;
    float hn = texelFetch(fine_heights, k - ivec2(0, 1), 0).r;
    float hf = texelFetch(fine_heights, k + ivec2(0, 1), 0).r;
    VERTEX.y = h;
    NORMAL = normalize(vec3(hl - hr, 2.0 * fine_cell, hn - hf));
    COLOR = vec4(texture(fine_colours, (UV / 3.0 + vec2(0.5)) / coarse_size).rgb, 1.0);
    soil_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    sway = 0.0;
}
"""
    var shader := Shader.new()
    shader.code = code.substr(0, from) + vertex + code.substr(to)
    return shader

# A flat grid of w x d vertices 0.15 m apart, shared by every chunk of that
# size. Wound like the coarse chunks, split on the same diagonal, so with no
# offsets it lies exactly in the coarse ground's triangles.
func _fine_grid_mesh(w: int, d: int) -> ArrayMesh:
    var key := Vector2i(w, d)
    if _fine_meshes.has(key):
        return _fine_meshes[key]
    var v := PackedVector3Array()
    var uv := PackedVector2Array()
    var normal := PackedVector3Array()
    var triangles := PackedInt32Array()
    for l in range(d):
        for k in range(w):
            v.append(Vector3(k * FINE_CELL, 0.0, l * FINE_CELL))
            uv.append(Vector2(k, l))
            normal.append(Vector3.UP)
    for l in range(d - 1):
        for k in range(w - 1):
            var a: int = l * w + k
            var b: int = a + 1
            var c: int = a + w
            triangles.append_array(PackedInt32Array([a, c, b, b, c, c + 1]))
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = v
    arrays[Mesh.ARRAY_NORMAL] = normal
    arrays[Mesh.ARRAY_TEX_UV] = uv
    arrays[Mesh.ARRAY_INDEX] = triangles
    var mesh := ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    _fine_meshes[key] = mesh
    return mesh

# Height of the coarse surface at a fine vertex: the same two triangles per
# cell the coarse mesh draws.
func _fine_base(k: int, l: int) -> float:
    var i := mini(k / 3, N - 2)
    var j := mini(l / 3, N - 2)
    var fx := float(k - i * 3) / 3.0
    var fz := float(l - j * 3) / 3.0
    var a := j * N + i
    var ha: float = height_values[a]
    var hb: float = height_values[a + 1]
    var hc: float = height_values[a + N]
    var hd: float = height_values[a + N + 1]
    if fx + fz <= 1.0:
        return ha + (hb - ha) * fx + (hc - ha) * fz
    return hd + (hc - hd) * (1.0 - fx) + (hb - hd) * (1.0 - fz)

# Whether every chunk a fine vertex on a chunk edge belongs to is fine.
# Where one is not, that edge must lie exactly on the coarse ground next
# door or the two would show a crack, so its offset is not used.
func _fine_open(k: int, l: int) -> bool:
    var xs := [mini(k / FINE_SPAN, _chunks_across - 1)]
    if k % FINE_SPAN == 0 and k > 0 and k / FINE_SPAN <= _chunks_across:
        xs.append(k / FINE_SPAN - 1)
    var zs := [mini(l / FINE_SPAN, _chunks_across - 1)]
    if l % FINE_SPAN == 0 and l > 0 and l / FINE_SPAN <= _chunks_across:
        zs.append(l / FINE_SPAN - 1)
    for cz in zs:
        for cx in xs:
            if not fine_chunks.has(int(cz) * _chunks_across + int(cx)):
                return false
    return true

func _fine_vertex_height(k: int, l: int) -> float:
    var detail: float = fine_detail[l * FINE_N + k]
    if detail != 0.0 and (k % FINE_SPAN == 0 or l % FINE_SPAN == 0) \
            and not _fine_open(k, l):
        detail = 0.0
    return _fine_base(k, l) + detail

# The fine ground at a point in the grid's frame, between its vertices the
# way the fine mesh draws it.
func _fine_surface(x: float, z: float) -> float:
    var gx: float = clampf((x - GRID_MIN.x) / FINE_CELL, 0.0, float(FINE_N - 1) - 0.0001)
    var gz: float = clampf((z - GRID_MIN.y) / FINE_CELL, 0.0, float(FINE_N - 1) - 0.0001)
    var k: int = int(gx)
    var l: int = int(gz)
    var fx: float = gx - float(k)
    var fz: float = gz - float(l)
    var ha := _fine_vertex_height(k, l)
    var hb := _fine_vertex_height(k + 1, l)
    var hc := _fine_vertex_height(k, l + 1)
    var hd := _fine_vertex_height(k + 1, l + 1)
    if fx + fz <= 1.0:
        return ha + (hb - ha) * fx + (hc - ha) * fz
    return hd + (hc - hd) * (1.0 - fx) + (hb - hd) * (1.0 - fz)

# How deep the tooth is into the points of cell (i, j) that lie in its path.
func _fine_penetration(i: int, j: int, a: Vector2, b: Vector2, width_sq: float,
        level: float) -> float:
    var deepest := 0.0
    for q in range(3):
        for r in range(3):
            var k := 3 * i - 1 + r
            var l := 3 * j - 1 + q
            var at := Vector2(GRID_MIN.x + k * FINE_CELL, GRID_MIN.y + l * FINE_CELL)
            if _point_to_segment_sq(at, a, b) > width_sq:
                continue
            deepest = maxf(deepest, _fine_vertex_height(k, l) - level)
    return deepest

# The share of cell `id`'s nine fine points the current tool covers.
func _fine_cover(id: int) -> float:
    var ci := id % N
    var cj := id / N
    var covered := 0
    for q in range(3):
        for r in range(3):
            var k := 3 * ci - 1 + r
            var l := 3 * cj - 1 + q
            var at := Vector2(GRID_MIN.x + k * FINE_CELL, GRID_MIN.y + l * FINE_CELL)
            if _tool_share(at, 0.0).x > 0.0:
                covered += 1
    return float(covered) / 9.0

# How much of a lowering one fine point should take, and the most it can
# take, from what the current tool is.
func _tool_share(at: Vector2, height: float) -> Vector2:
    var kind: String = _tool.get("kind", "")
    if kind == "seg":
        if _point_to_segment_sq(at, _tool["a"], _tool["b"]) > float(_tool["r2"]):
            return Vector2.ZERO
        # The shell pressing or smearing: everything under it gives way
        # alike.
        if _tool.has("flat"):
            return Vector2(1.0, INF)
        var above := maxf(0.0, height - float(_tool["level"]))
        return Vector2(above + 0.002, above)
    if kind == "boxes":
        for box in _tool["boxes"]:
            var off: Vector2 = at - box[0]
            if absf(off.dot(box[1])) <= float(box[3]) \
                    and absf(off.dot(box[2])) <= float(box[4]):
                return Vector2(1.0, INF)
    return Vector2.ZERO

# A coarse cell has just gone down by dh (negative) under a tool.
#
# The cut is put where the tool is: the cell's nine points share the lowered
# volume by how far each stands above the tooth inside its reach, and no
# point is taken below the tooth. Everything else is held where it was - the
# coarse surface under the neighbouring points has sagged a little with this
# cell, and their offsets take that back, so a cut changes the ground only
# where it cut and the rim of a trench never heaves as it is deepened.
# Arriving soil (dh > 0, or no tool) leaves the offsets alone and so follows
# the coarse surface, soft-edged, as spoil does.
func _fine_imprint(id: int, dh: float) -> void:
    var ci := id % N
    var cj := id / N
    if ci < 2 or cj < 2 or ci > N - 3 or cj > N - 3 or has_shelf(id):
        return
    if _fine_weights.is_empty():
        _fine_weight_table()
    var weight := PackedFloat32Array()
    var room := PackedFloat32Array()
    weight.resize(9)
    room.resize(9)
    var total := 0.0
    for q in range(3):
        for r in range(3):
            var k := 3 * ci - 1 + r
            var l := 3 * cj - 1 + q
            var at := Vector2(GRID_MIN.x + k * FINE_CELL, GRID_MIN.y + l * FINE_CELL)
            var share := _tool_share(at, _fine_vertex_height(k, l))
            weight[q * 3 + r] = share.x
            room[q * 3 + r] = share.y
            total += share.x
    if total <= 1e-9:
        return
    var change := dh * 9.0
    var change_at := PackedFloat32Array()
    change_at.resize(9)
    var left := 0.0
    for s in range(9):
        var want := change * weight[s] / total
        var got := maxf(want, -room[s])
        change_at[s] = got
        left += want - got
    for b in range(5):
        var row := (3 * cj - 2 + b) * FINE_N + 3 * ci - 2
        for a in range(5):
            var moved := 0.0
            if a >= 1 and a <= 3 and b >= 1 and b <= 3:
                moved = change_at[(b - 1) * 3 + a - 1] + left / 9.0
            fine_detail[row + a] += moved - dh * _fine_weights[b * 5 + a]
    _fine_worked[id] = true
    _fine_relax[id] = true
    for n in [id - 1, id + 1, id - N, id + N]:
        _fine_worked[n] = true

# How much the coarse surface at each of the 25 fine points around a coarse
# vertex moves when that vertex moves by one: the same two triangles per
# cell, so the same table everywhere.
var _fine_weights := PackedFloat32Array()
func _fine_weight_table() -> void:
    _fine_weights.resize(25)
    for b in range(-2, 3):
        for a in range(-2, 3):
            var fx: float = float(a + 3) / 3.0 if a < 0 else float(a) / 3.0
            var fz: float = float(b + 3) / 3.0 if b < 0 else float(b) / 3.0
            var cx := 1 if a < 0 else 0
            var cz := 1 if b < 0 else 0
            var w := 0.0
            if fx + fz <= 1.0:
                if cx == 0 and cz == 0: w = 1.0 - fx - fz
                elif cx == 1 and cz == 0: w = fx
                elif cx == 0 and cz == 1: w = fz
            else:
                if cx == 1 and cz == 0: w = 1.0 - fz
                elif cx == 0 and cz == 1: w = 1.0 - fx
                elif cx == 1 and cz == 1: w = fx + fz - 1.0
            _fine_weights[(b + 2) * 5 + a + 2] = w

# Holds every fine point where it is while cell `id` moves by dh: their
# offsets take back exactly what the coarse surface under them did.
func _fine_hold(id: int, dh: float) -> void:
    var ci := id % N
    var cj := id / N
    if ci < 2 or cj < 2 or ci > N - 3 or cj > N - 3:
        return
    if _fine_weights.is_empty():
        _fine_weight_table()
    for b in range(5):
        var row := (3 * cj - 2 + b) * FINE_N + 3 * ci - 2
        for a in range(5):
            fine_detail[row + a] -= dh * _fine_weights[b * 5 + a]

# Soil settling from a point in one cell to a point in the next is real soil
# changing cells, so it goes through the ledger: the volume of a 0.15 m
# column `m` high is split off one cell's batch and absorbed by the other's,
# and the fine shape is held while their coarse heights catch up. Returns
# false, and moves nothing, where it cannot be done honestly.
func _fine_ledger_move(from_id: int, to_id: int, m: float) -> bool:
    if columns.size() != N * N or has_shelf(from_id) or has_shelf(to_id):
        return false
    var source := from_id
    var target := to_id
    var volume := m * FINE_CELL * FINE_CELL
    if volume < 0.0:
        source = to_id
        target = from_id
        volume = -volume
    if columns[source].volume() <= volume * 1.01:
        return false
    _fine_holding = true
    columns[target].absorb(columns[source].split(volume))
    _sync_column(source)
    _sync_column(target)
    _fine_holding = false
    terrain_dirty = true
    terrain_revision += 1
    return true

# The fine faces settle to what each material can hold at 0.15 m. Only
# cells whose shape changed are visited, a bounded number per pass.
const _RING := [-1, 1, -5, 5]
func _fine_slump() -> void:
    if _fine_relax.is_empty():
        return
    var done := 0
    var again: Array = []
    for id_value in _fine_relax.keys():
        if done >= FINE_SLUMP_BUDGET:
            break
        _fine_relax.erase(id_value)
        var id := int(id_value)
        if _fine_cell[id] == 0:
            continue
        done += 1
        if _fine_relax_cell(id):
            again.append(id)
    for id in again:
        _fine_relax[id] = true
        for n in [id - 1, id + 1, id - N, id + N]:
            if n >= 0 and n < N * N and _fine_worked.has(n):
                _fine_relax[n] = true

func _fine_relax_cell(id: int) -> bool:
    var ci := id % N
    var cj := id / N
    if ci < 2 or cj < 2 or ci > N - 3 or cj > N - 3 or has_shelf(id):
        return false
    if bored.size() == N * N and bored[id] != 0:
        return false
    var steep: float = float(FINE_STEEPEST.get(_soil_type(ci, cj), 1.6))
    if loose_depth[id] > 0.03:
        steep = minf(steep, FINE_LOOSE_STEEPEST)
    var limit := steep * FINE_CELL
    var k0 := 3 * ci - 2
    var l0 := 3 * cj - 2
    var h := PackedFloat32Array()
    h.resize(25)
    for b in range(5):
        for a in range(5):
            h[b * 5 + a] = _fine_vertex_height(k0 + a, l0 + b)
    var moved := false
    for b in range(1, 4):
        for a in range(1, 4):
            var s := b * 5 + a
            for step in _RING:
                var n: int = s + int(step)
                var diff: float = h[s] - h[n]
                if absf(diff) <= limit + 0.004:
                    continue
                var m: float = (absf(diff) - limit) * 0.25 * signf(diff)
                var na: int = n % 5
                var nb: int = n / 5
                if na == 0 or na == 4 or nb == 0 or nb == 4:
                    # Into the next cell: the soil changes cells in the
                    # ledger too, or it does not move at all.
                    var owner := _idx((k0 + na + 1) / 3, (l0 + nb + 1) / 3)
                    if not _fine_ledger_move(id, owner, m):
                        continue
                    _fine_mark(owner)
                    _fine_worked[owner] = true
                    _fine_relax[owner] = true
                h[s] -= m
                h[n] += m
                fine_detail[(l0 + b) * FINE_N + k0 + a] -= m
                fine_detail[(l0 + nb) * FINE_N + k0 + na] += m
                moved = true
    if not moved:
        return false
    _fine_mark(id)
    return true

# Which chunks a coarse vertex belongs to (two on a chunk edge).
func _chunks_of(i: int) -> Array:
    var list := [mini(i / CHUNK, _chunks_across - 1)]
    if i % CHUNK == 0 and i > 0 and i / CHUNK < _chunks_across:
        list.append(i / CHUNK - 1)
    return list

func _fine_state(i: int, j: int) -> int:
    var any := false
    var every := true
    for cz in _chunks_of(j):
        for cx in _chunks_of(i):
            if fine_chunks.has(int(cz) * _chunks_across + int(cx)):
                any = true
            else:
                every = false
    if not any:
        return 0
    return 2 if every else 1

# Re-reads which cells are fine across a block, and moves their coarse
# collision out of the way or back.
func _fine_flags(i0: int, j0: int, i1: int, j1: int) -> void:
    for j in range(maxi(0, j0), mini(N - 1, j1) + 1):
        for i in range(maxi(0, i0), mini(N - 1, i1) + 1):
            var id := _idx(i, j)
            _fine_cell[id] = _fine_state(i, j)
            _collision_map[id] = (height_values[id]
                - (FINE_SINK_M if _fine_cell[id] == 2 else 0.0)) / CELL

# A cell's height or shape changed: every fine chunk that draws any of the
# fine points it moves is told.
func _fine_mark(id: int) -> void:
    var ci := id % N
    var cj := id / N
    for cz in range(maxi(0, (cj - 1) / CHUNK), mini(_chunks_across - 1, (cj + 1) / CHUNK) + 1):
        for cx in range(maxi(0, (ci - 1) / CHUNK), mini(_chunks_across - 1, (ci + 1) / CHUNK) + 1):
            var rec = fine_chunks.get(cz * _chunks_across + cx)
            if rec != null:
                rec["dirty"][id] = true

func _chunk_rect_distance(cx: int, cz: int, point: Vector3) -> float:
    var lo := _grid_local(cx * CHUNK, cz * CHUNK)
    var hi := _grid_local(mini(cx * CHUNK + CHUNK, N - 1), mini(cz * CHUNK + CHUNK, N - 1))
    var dx := maxf(0.0, maxf(lo.x - point.x, point.x - hi.x))
    var dz := maxf(0.0, maxf(lo.y - point.z, point.z - hi.y))
    return sqrt(dx * dx + dz * dz)

# Which chunks should be fine: brought in nearest first, one per check so no
# single tick pays for more than one, and let go FINE_LINGER_S after the
# last working machine has left.
func _fine_update(delta: float) -> void:
    _fine_time += delta
    _fine_check -= delta
    if _fine_check > 0.0:
        return
    _fine_check = 0.1
    var span := CHUNK * CELL
    var best := -1
    var best_away := INF
    for point in fine_focus:
        var cx0 := clampi(int(floor((point.x - FINE_RADIUS_M - GRID_MIN.x) / span)), 0, _chunks_across - 1)
        var cx1 := clampi(int(floor((point.x + FINE_RADIUS_M - GRID_MIN.x) / span)), 0, _chunks_across - 1)
        var cz0 := clampi(int(floor((point.z - FINE_RADIUS_M - GRID_MIN.y) / span)), 0, _chunks_across - 1)
        var cz1 := clampi(int(floor((point.z + FINE_RADIUS_M - GRID_MIN.y) / span)), 0, _chunks_across - 1)
        for cz in range(cz0, cz1 + 1):
            for cx in range(cx0, cx1 + 1):
                var away := _chunk_rect_distance(cx, cz, point)
                if away > FINE_RADIUS_M:
                    continue
                var slot := cz * _chunks_across + cx
                if fine_chunks.has(slot):
                    fine_chunks[slot]["seen"] = _fine_time
                elif away < best_away:
                    best_away = away
                    best = slot
    if best >= 0:
        _fine_activate(best)
    for slot in fine_chunks.keys():
        if _fine_time - float(fine_chunks[slot]["seen"]) > FINE_LINGER_S:
            _fine_deactivate(int(slot))

func _fine_activate(slot: int) -> void:
    var cx := slot % _chunks_across
    var cz := slot / _chunks_across
    var i0 := cx * CHUNK
    var j0 := cz * CHUNK
    var i1 := mini(i0 + CHUNK, N - 1)
    var j1 := mini(j0 + CHUNK, N - 1)
    var w := (i1 - i0) * 3 + 1
    var d := (j1 - j0) * 3 + 1
    var heights := PackedFloat32Array()
    heights.resize((w + 2) * (d + 2))
    var map := PackedFloat32Array()
    map.resize(w * d)
    var rec := {"slot": slot, "i0": i0, "j0": j0, "i1": i1, "j1": j1,
        "w": w, "d": d, "heights": heights, "map": map, "dirty": {},
        "full": true, "seen": _fine_time, "lo": INF, "hi": -INF}
    fine_chunks[slot] = rec
    var image := Image.create(w + 2, d + 2, false, Image.FORMAT_RF)
    rec["image"] = image
    rec["tex"] = ImageTexture.create_from_image(image)
    var colours := Image.create(i1 - i0 + 1, j1 - j0 + 1, false, Image.FORMAT_RGBA8)
    rec["colours"] = colours
    for j in range(j0, j1 + 1):
        for i in range(i0, i1 + 1):
            var id := _idx(i, j)
            colours.set_pixel(i - i0, j - j0, _cell_colour(i, j, id, _cell_normal(i, j)))
    rec["ctex"] = ImageTexture.create_from_image(colours)
    var material := ShaderMaterial.new()
    material.shader = _fine_shader
    material.set_shader_parameter("fine_heights", rec["tex"])
    material.set_shader_parameter("fine_colours", rec["ctex"])
    material.set_shader_parameter("fine_cell", FINE_CELL)
    material.set_shader_parameter("coarse_size", Vector2(i1 - i0 + 1, j1 - j0 + 1))
    var coarse: ShaderMaterial = terrain_mesh.material_override
    for key in ["grass_tile", "soil_tile", "tiles_on", "wetness",
            "runner_decal", "tuft_decal", "decals_on", "topsoil_tint"]:
        material.set_shader_parameter(key, coarse.get_shader_parameter(key))
    rec["material"] = material
    var node := MeshInstance3D.new()
    node.name = "FineSoil_%d_%d" % [cx, cz]
    node.mesh = _fine_grid_mesh(w, d)
    node.material_override = material
    var corner := _grid_local(i0, j0)
    node.position = Vector3(corner.x, 0.0, corner.y)
    _fine_root.add_child(node)
    rec["node"] = node
    # A shape on the soil's own body, not a body of its own: everything that
    # knows the ground by its collider - the bucket's exception from it, the
    # tracks' grip on it - then knows the fine ground too.
    var holder := CollisionShape3D.new()
    holder.name = "FineSoilShape_%d_%d" % [cx, cz]
    holder.scale = Vector3.ONE * FINE_CELL
    holder.position = Vector3(corner.x + (w - 1) * FINE_CELL * 0.5, 0.0,
        corner.y + (d - 1) * FINE_CELL * 0.5)
    var shape := HeightMapShape3D.new()
    shape.map_width = w
    shape.map_depth = d
    holder.shape = shape
    rec["shape"] = shape
    rec["body"] = holder
    _fine_refresh(rec)
    terrain_collider.get_parent().add_child(holder)
    # Edges this chunk now shares with fine neighbours open up on both sides.
    _fine_flags(i0, j0, i1, j1)
    _fine_mark_edges(rec)
    # The coarse collider is sunk at the next regular upload rather than
    # now: uploading the whole field is 3.6 ms, and until it lands the two
    # colliders simply agree everywhere the ground has not been worked.
    _collision_dirty = true
    _chunk_dirty[slot] = 1
    terrain_dirty = true

func _fine_deactivate(slot: int) -> void:
    var rec: Dictionary = fine_chunks[slot]
    fine_chunks.erase(slot)
    var i0: int = rec["i0"]
    var j0: int = rec["j0"]
    var i1: int = rec["i1"]
    var j1: int = rec["j1"]
    _fine_flags(i0, j0, i1, j1)
    # The fine mesh and collider stay until the coarse chunk has been rebuilt
    # and the coarse collider raised back, both of which happen on the
    # regular terrain pass: so there is never a frame with no ground drawn
    # or none to stand on, and letting go costs nothing in this tick.
    _fine_retiring.append({"slot": slot, "node": rec["node"], "body": rec["body"]})
    _collision_dirty = true
    _chunk_dirty[slot] = 1
    terrain_dirty = true
    _fine_mark_edges(rec)
    for j in range(j0, j1 + 1):
        for i in range(i0, i1 + 1):
            _fine_relax.erase(_idx(i, j))

# The cells along a chunk's edges, marked for whichever fine neighbours draw
# them, because whether those edges may carry offsets just changed.
func _fine_mark_edges(rec: Dictionary) -> void:
    var i0: int = rec["i0"]
    var j0: int = rec["j0"]
    var i1: int = rec["i1"]
    var j1: int = rec["j1"]
    for i in range(i0, i1 + 1):
        _fine_mark(_idx(i, j0))
        _fine_mark(_idx(i, j1))
    for j in range(j0, j1 + 1):
        _fine_mark(_idx(i0, j))
        _fine_mark(_idx(i1, j))

# Brings one fine chunk's heights up to date and hands them to the GPU and
# the physics. Only the points the dirty cells can have moved are redone.
# Brings a chunk's heights, collider and bounds up to date with the ground;
# with draw false the height texture is left for the next drawn frame.
func _fine_refresh(rec: Dictionary, draw := true) -> void:
    var w: int = rec["w"]
    var d: int = rec["d"]
    var k0 := 3 * int(rec["i0"])
    var l0 := 3 * int(rec["j0"])
    var cells: Dictionary = rec["dirty"]
    # Taken out of the record while they are written, so each write goes
    # straight into the one array instead of copying it.
    var heights: PackedFloat32Array = rec["heights"]
    var map: PackedFloat32Array = rec["map"]
    rec["heights"] = PackedFloat32Array()
    rec["map"] = PackedFloat32Array()
    var lo: float = rec["lo"]
    var hi: float = rec["hi"]
    if bool(rec["full"]) or cells.size() > 120:
        lo = INF
        hi = -INF
        # The whole chunk, with the coarse triangle worked out inline: this
        # is the cost of bringing a chunk in, and calls are what it was.
        for ll in range(-1, d + 1):
            var l := clampi(l0 + ll, 0, FINE_N - 1)
            var j := mini(l / 3, N - 2)
            var fz := float(l - j * 3) / 3.0
            var l_edge := l % FINE_SPAN == 0
            var out := (ll + 1) * (w + 2)
            for kk in range(-1, w + 1):
                var k := clampi(k0 + kk, 0, FINE_N - 1)
                var i := mini(k / 3, N - 2)
                var fx := float(k - i * 3) / 3.0
                var a := j * N + i
                var h: float
                if fx + fz <= 1.0:
                    var ha: float = height_values[a]
                    h = ha + (height_values[a + 1] - ha) * fx + (height_values[a + N] - ha) * fz
                else:
                    var hd: float = height_values[a + N + 1]
                    h = hd + (height_values[a + N] - hd) * (1.0 - fx) \
                        + (height_values[a + 1] - hd) * (1.0 - fz)
                var detail: float = fine_detail[l * FINE_N + k]
                if detail != 0.0 and (l_edge or k % FINE_SPAN == 0) and not _fine_open(k, l):
                    detail = 0.0
                h += detail
                heights[out + kk + 1] = h
                if kk >= 0 and ll >= 0 and kk < w and ll < d:
                    map[ll * w + kk] = h / FINE_CELL
                    lo = minf(lo, h)
                    hi = maxf(hi, h)
        rec["full"] = false
    else:
        for id_value in cells:
            var id := int(id_value)
            var ci := id % N
            var cj := id / N
            for ll in range(3 * cj - 2 - l0, 3 * cj + 3 - l0):
                if ll < -1 or ll > d:
                    continue
                var l := clampi(l0 + ll, 0, FINE_N - 1)
                for kk in range(3 * ci - 2 - k0, 3 * ci + 3 - k0):
                    if kk < -1 or kk > w:
                        continue
                    var h := _fine_vertex_height(clampi(k0 + kk, 0, FINE_N - 1), l)
                    heights[(ll + 1) * (w + 2) + kk + 1] = h
                    if kk >= 0 and ll >= 0 and kk < w and ll < d:
                        map[ll * w + kk] = h / FINE_CELL
                        lo = minf(lo, h)
                        hi = maxf(hi, h)
    rec["heights"] = heights
    rec["map"] = map
    rec["lo"] = lo
    rec["hi"] = hi
    rec["dirty"] = {}
    (rec["shape"] as HeightMapShape3D).map_data = map
    rec["drawn"] = false
    if draw:
        _fine_draw(rec)
    (rec["node"] as MeshInstance3D).custom_aabb = AABB(Vector3(-0.2, lo - 0.5, -0.2),
        Vector3((w - 1) * FINE_CELL + 0.4, hi - lo + 1.0, (d - 1) * FINE_CELL + 0.4))

func _fine_draw(rec: Dictionary) -> void:
    var image: Image = rec["image"]
    image.set_data(int(rec["w"]) + 2, int(rec["d"]) + 2, false, Image.FORMAT_RF,
        (rec["heights"] as PackedFloat32Array).to_byte_array())
    (rec["tex"] as ImageTexture).update(image)
    rec["drawn"] = true

func _fine_colours(rec: Dictionary, colour: PackedColorArray, wide: int) -> void:
    var image: Image = rec["colours"]
    for j in range(image.get_height()):
        for i in range(image.get_width()):
            image.set_pixel(i, j, colour[j * wide + i])
    (rec["ctex"] as ImageTexture).update(image)

func _process(_delta: float) -> void:
    if fine_chunks.is_empty():
        return
    PROBE.enter("fine ground upload")
    for slot in fine_chunks:
        var rec: Dictionary = fine_chunks[slot]
        if bool(rec["full"]) or not (rec["dirty"] as Dictionary).is_empty():
            _fine_refresh(rec)
        elif not bool(rec.get("drawn", true)):
            _fine_draw(rec)
    var wet = terrain_mesh.material_override.get_shader_parameter("wetness")
    for slot in fine_chunks:
        (fine_chunks[slot]["material"] as ShaderMaterial).set_shader_parameter("wetness", wet)
    PROBE.leave("fine ground upload")

# Everything back to coarse and every offset gone: a reset or a reload.
func _fine_clear() -> void:
    for old in _fine_retiring:
        (old["node"] as Node).queue_free()
        (old["body"] as Node).queue_free()
    _fine_retiring.clear()
    for slot in fine_chunks.keys():
        var rec: Dictionary = fine_chunks[slot]
        (rec["node"] as Node).queue_free()
        (rec["body"] as Node).queue_free()
    fine_chunks.clear()
    if _fine_cell.size() == N * N:
        _fine_cell.fill(0)
    if fine_detail.size() == FINE_N * FINE_N:
        fine_detail.fill(0.0)
    _fine_worked.clear()
    _fine_relax.clear()

# The worked ground's shape for the save: the offsets of every cell that
# has any, each as a signed byte of FINE_SAVE_STEP_M.
func fine_snapshot() -> Dictionary:
    var cells := PackedInt32Array()
    var steps := PackedByteArray()
    for id_value in _fine_worked:
        var id := int(id_value)
        var ci := id % N
        var cj := id / N
        var row := PackedByteArray()
        row.resize(9)
        var any := false
        for s in range(9):
            var v: float = fine_detail[(3 * cj - 1 + s / 3) * FINE_N + 3 * ci - 1 + s % 3]
            var q := clampi(roundi(v / FINE_SAVE_STEP_M), -127, 127)
            any = any or q != 0
            row[s] = q & 0xff
        if any:
            cells.append(id)
            steps.append_array(row)
    return {"cells": cells, "steps": steps}

func restore_fine(snapshot: Dictionary) -> void:
    var cells = snapshot.get("cells", null)
    var steps = snapshot.get("steps", null)
    if not (cells is PackedInt32Array) or not (steps is PackedByteArray) \
            or steps.size() != cells.size() * 9:
        return
    for n in range(cells.size()):
        var id: int = cells[n]
        if id < 0 or id >= N * N:
            continue
        var ci := id % N
        var cj := id / N
        if ci < 1 or cj < 1 or ci > N - 2 or cj > N - 2:
            continue
        for s in range(9):
            var q: int = steps[n * 9 + s]
            if q > 127:
                q -= 256
            fine_detail[(3 * cj - 1 + s / 3) * FINE_N + 3 * ci - 1 + s % 3] = q * FINE_SAVE_STEP_M
        _fine_worked[id] = true

# The blades of one chunk, as their own instance so they can stop being
# drawn at distance without touching the ground under them.
func _set_grass(node: MeshInstance3D, gv: PackedVector3Array, gn: PackedVector3Array,
        gc: PackedColorArray, gt: PackedInt32Array) -> void:
    var grass: MeshInstance3D = node.get_node_or_null("Grass")
    if gt.is_empty():
        if grass != null:
            grass.mesh = null
        return
    if grass == null:
        grass = MeshInstance3D.new()
        grass.name = "Grass"
        grass.material_override = node.material_override
        grass.visibility_range_end = GRASS_VISIBLE_M
        grass.visibility_range_end_margin = 6.0
        node.add_child(grass)
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = gv
    arrays[Mesh.ARRAY_NORMAL] = gn
    arrays[Mesh.ARRAY_COLOR] = gc
    arrays[Mesh.ARRAY_INDEX] = gt
    var blades := ArrayMesh.new()
    blades.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    grass.mesh = blades
