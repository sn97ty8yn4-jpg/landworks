# The B7100's 60-inch mid-mount deck: hung under the tractor's belly, lifted
# by the three-point linkage's lift arms, driven by the PTO, and dropped on
# the ground or picked up again by driving over it.
#
# It is not a rigid body. The deck rides on its four gauge wheels and its
# lift links, so its height comes from the ground under those wheels and
# where the linkage holds it: on a hollow it hangs on the links, over a
# rise the wheels carry it up, and over a crest too sharp for the wheels to
# follow the middle blade goes into the dirt. That is scalping, and it is
# the one way to mow badly that the grass remembers.
#
# What it cuts it tells the long grass (long_grass.gd): the strip its blades
# swept each tick, the height it cut to, and where the clippings landed off
# the side chute. The discharge itself - the stream of clippings, the dust
# and the litter - is the mowing effects pack's (assets/mowing/).
#
# Nothing here changes the tractor's physics: no mass, no drag. A real deck
# is about 120 kg and takes some power to drive; neither is modelled.
extends Node3D

const DECK_GLB := "res://landworks/assets/mowing/b7100_mower_60in.glb"
const FX := preload("res://landworks/assets/mowing/mowing_fx.gd")
# The deck's model is in the tractor body's frame, whose origin is this far
# above the ground with the tractor standing level on its tyres.
const BODY_ORIGIN_M := 0.5083
const CUT_WIDTH_M := 1.524
const BLADE_RADIUS_M := 0.254
# Blade plane, in the body frame, at the model's nominal mounting.
const BLADE_PLANE_Y := 0.055 - BODY_ORIGIN_M
const BLADES := [Vector2(-0.508, 0.025), Vector2(0.0, -0.055), Vector2(0.508, 0.025)]
const GAUGES := [Vector2(-0.765, -0.29), Vector2(-0.765, 0.265), Vector2(0.765, -0.29), Vector2(0.765, 0.265)]
const GAUGE_RADIUS_M := 0.065
# The two cutting heights asked for, set on the gauge wheels.
const CUT_HEIGHTS := [0.05, 0.10]
# How far the lift arms carry the deck up off the ground, how far below its
# nominal mounting the links let it hang to reach the ground, and how far
# the gauge wheels can push it up before the links bottom out.
const RAISE_M := 0.14
const DROP_M := 0.40
const FLOAT_M := 0.11
# The lift arms: at or below LIFT_DOWN the deck is down on its wheels; it is
# fully up by LIFT_DOWN + LIFT_SPAN (metres of three-point lift).
const LIFT_DOWN := 0.0
const LIFT_SPAN := 0.16
# Blade tip under this off the ground is in the dirt.
const SCALP_M := 0.012
# The PTO winds the blades up and down over about this long.
const SPOOL_UP_S := 1.3
const SPOOL_DOWN_S := 2.0
# Picking it up: the tractor's centre over the deck's within this, pointing
# within this of the same way, going no faster. Forgiving, as asked.
const PICKUP_M := 1.0
const PICKUP_YAW := 0.9
const PICKUP_SPEED_MPS := 2.2
const PRESS_PICKUP_M := 1.6
const PRESS_PICKUP_YAW := 1.25
# After a drop it will not take the deck back until the tractor has been
# this far away, or it would pick it straight up again.
const REARM_M := 2.8
const SEAT_S := 0.6
# Where clippings land: off the chute on the right, this far out.
const WINDROW_OUT_M := 1.35
const WINDROW_HALF_M := 0.45
# The deck's footprint, in its own frame, for what is under it.
const FOOTPRINT := Vector2(0.95, 0.48)

# Pivots of the parts that move, in the ground frame of the model's manifest
# (y measured up from the ground).
const PIVOTS := {
	"deck_blade_1": Vector3(-0.508, 0.055, 0.025), "deck_blade_2": Vector3(0.0, 0.055, -0.055),
	"deck_blade_3": Vector3(0.508, 0.055, 0.025),
	"deck_pulley_1": Vector3(-0.508, 0.207, 0.025), "deck_pulley_2": Vector3(0.0, 0.207, -0.055),
	"deck_pulley_3": Vector3(0.508, 0.207, 0.025),
	"deck_chute": Vector3(0.815, 0.142, 0.0),
	"deck_gauge_-1_-0.29": Vector3(-0.765, 0.071, -0.29), "deck_gauge_-1_0.265": Vector3(-0.765, 0.071, 0.265),
	"deck_gauge_1_-0.29": Vector3(0.765, 0.071, -0.29), "deck_gauge_1_0.265": Vector3(0.765, 0.071, 0.265),
	"deck_lift_front_-1": Vector3(-0.23, 0.204, -0.26), "deck_lift_rear_-1": Vector3(-0.23, 0.204, 0.24),
	"deck_lift_front_1": Vector3(0.23, 0.204, -0.26), "deck_lift_rear_1": Vector3(0.23, 0.204, 0.24),
}

var tractor: RigidBody3D
var grass: Node3D
# World ground height at (x, z).
var ground_fn: Callable
var model: Node3D
var fx: Node3D
var mount_node: Node3D
var mounted := false
var armed := true
var pto_on := false
var rpm_share := 0.0
var cut_index := 0
var raise_m := 0.0
var lowered := true
var deck_offset := 0.0
# Set by the sandbox each tick: the three-point lift (metres) and how dry
# the cut is, 0 wet to 1 dust.
var lift_m := 0.0
var dryness := 0.3
var cut_m2 := 0.0
var scalp_hits := 0
var last_feed := 0.0
var tripped_by := ""
var _seat := 1.0
var _seat_from := Transform3D.IDENTITY
var _last_centre := Vector2.ZERO
var _has_last := false
var _gauges: Array[Node3D] = []
var _links: Array[Node3D] = []

func build(machine: RigidBody3D, long_grass: Node3D, ground: Callable) -> bool:
	tractor = machine
	grass = long_grass
	ground_fn = ground
	if not ResourceLoader.exists(DECK_GLB):
		push_warning("Landworks: mower deck model missing: " + DECK_GLB)
		return false
	var scene := load(DECK_GLB) as PackedScene
	if scene == null:
		return false
	model = scene.instantiate() as Node3D
	model.name = "MowerDeck60"
	for part in PIVOTS:
		var at: Vector3 = PIVOTS[part]
		var holder := repivot(model, part, Vector3(at.x, at.y - BODY_ORIGIN_M, at.z))
		if holder == null:
			continue
		if part.begins_with("deck_gauge"):
			_gauges.append(holder)
		elif part.begins_with("deck_lift"):
			_links.append(holder)
	mount_node = Node3D.new()
	mount_node.name = "MidMountDeck"
	tractor.add_child(mount_node)
	add_child(model)
	fx = FX.new()
	fx.name = "MowingFX"
	# A third fewer particles than the pack's caps: it is the dust's overdraw
	# that costs, and the stream still reads as a stream.
	fx.max_clippings = 256
	fx.max_dust = 64
	fx.max_litter = 120
	add_child(fx)
	if grass != null:
		fx.ground_height = func(x: float, z: float) -> float: return grass.ground_at(x, z)
	else:
		fx.ground_height = ground_fn
	fx.bind_deck(model)
	return true

# A moving part of the model is a mesh at the model's origin; put it under a
# node at its real pivot, named as it was, so it turns about that pivot.
# A part whose node already stands at the pivot (the deck's blades,
# pulleys, chute, gauge wheels and lift links: modelled about their own
# centres and placed by the node) is hung there as it is. Taking the pivot
# as an offset on top of that turned each one about a point twice as far
# out - the outer blades swung round 0.5 m outside the deck. A part
# modelled in place at the origin is hung at the pivot and drawn back by it.
static func repivot(root: Node, part: String, pivot: Vector3) -> Node3D:
	var node := root.find_child(part, true, false) as Node3D
	if node == null:
		# Godot's importer reads some name endings as node-type hints
		# (`steering_wheel` becomes a VehicleWheel3D called `steering`),
		# and the .import option that stops it is not in the repository.
		# The part's own surface meshes keep their names: take their parent.
		var surface := root.find_child(part + "_surface*", true, false)
		node = surface.get_parent() as Node3D if surface != null else null
	if node == null:
		return null
	var parent := node.get_parent()
	var holder := Node3D.new()
	node.name = part + "_mesh"
	holder.name = part
	parent.add_child(holder)
	# Same owner as the part, so the imported scene stays consistent.
	holder.owner = node.owner
	var placed := node.transform.origin.distance_to(pivot) < 0.01
	holder.transform = node.transform if placed else node.transform * Transform3D(Basis(), pivot)
	var owned_by := node.owner
	node.owner = null
	parent.remove_child(node)
	holder.add_child(node)
	node.owner = owned_by
	node.transform = Transform3D.IDENTITY if placed else Transform3D(Basis(), -pivot)
	return holder

func cut_height() -> float:
	return float(CUT_HEIGHTS[cut_index])

func set_cut(index: int) -> void:
	cut_index = clampi(index, 0, CUT_HEIGHTS.size() - 1)

# ------------------------------------------------------------ on and off

# Lays the deck on the ground where it is, facing `yaw`.
func park(at: Vector3, yaw: float) -> void:
	mounted = false
	pto_on = false
	if model.get_parent() != self:
		model.reparent(self, true)
	model.global_transform = Transform3D(Basis(Vector3.UP, yaw), _parked_origin(Vector2(at.x, at.z)))
	_has_last = false

func _parked_origin(at: Vector2) -> Vector3:
	var y := float(ground_fn.call(at.x, at.y))
	return Vector3(at.x, y + cut_height() - BLADE_PLANE_Y, at.y)

func drop() -> String:
	if not mounted:
		return ""
	if absf(tractor.linear_velocity.length()) > 0.8:
		return "Stop the tractor to drop the deck"
	var yaw := model.global_basis.get_euler().y
	var at := model.global_position
	mounted = false
	pto_on = false
	armed = false
	model.reparent(self, true)
	park(at, yaw)
	return "Deck down: drive clear, then drive back over it to pick it up"

func _yaw_gap() -> float:
	var deck_fwd := -model.global_basis.z
	var tractor_fwd := -tractor.global_basis.z
	return absf(wrapf(atan2(-tractor_fwd.x, -tractor_fwd.z) - atan2(-deck_fwd.x, -deck_fwd.z), -PI, PI))

func _gap() -> float:
	var a := tractor.global_position
	var b := model.global_position
	return Vector2(a.x - b.x, a.z - b.z).length()

# Over it, lined up, slow: it comes up onto the links. Called every tick
# while it is on the ground; `pressed` is the hitch button, which reaches a
# little further.
func try_pickup(pressed: bool) -> bool:
	if mounted or model == null:
		return false
	var gap := _gap()
	if not armed:
		if gap > REARM_M:
			armed = true
		if not pressed:
			return false
	var reach := PRESS_PICKUP_M if pressed else PICKUP_M
	var turn := PRESS_PICKUP_YAW if pressed else PICKUP_YAW
	if gap > reach or _yaw_gap() > turn or tractor.linear_velocity.length() > PICKUP_SPEED_MPS:
		return false
	mounted = true
	armed = true
	_seat = 0.0
	model.reparent(mount_node, true)
	_seat_from = model.transform
	_has_last = false
	return true

func near_parked() -> bool:
	return not mounted and model != null and _gap() < PRESS_PICKUP_M + 0.5

# --------------------------------------------------------------- working

func toggle_pto() -> String:
	if not mounted:
		return ""
	pto_on = not pto_on
	tripped_by = ""
	return "PTO on - blades turning" if pto_on else "PTO off"

# `beasts` are the ground positions of anything that could be under it.
func step(delta: float, beasts: Array) -> void:
	if model == null:
		return
	var spinning := mounted and pto_on
	rpm_share = move_toward(rpm_share, 1.0 if spinning else 0.0,
		delta / (SPOOL_UP_S if spinning else SPOOL_DOWN_S))
	if not mounted:
		fx.set_work_state(false, false, Vector3.ZERO, 0.0, dryness, cut_height())
		# Rests on its wheels: keep it on the ground as the ground changes.
		var p := model.global_position
		var rest := _parked_origin(Vector2(p.x, p.z))
		if absf(rest.y - p.y) > 0.005:
			model.global_position = Vector3(p.x, move_toward(p.y, rest.y, delta * 0.8), p.z)
		return
	_hang(delta)
	if pto_on and _under(beasts):
		pto_on = false
	var centre := _blade_centre()
	var flat := Vector2(centre.x, centre.z)
	var velocity := tractor.linear_velocity
	var cutting := lowered and rpm_share > 0.6
	last_feed = 0.0
	if cutting and grass != null:
		var fwd3 := -model.global_basis.z
		var fwd := Vector2(fwd3.x, fwd3.z).normalized()
		var right := Vector2(-fwd.y, fwd.x)
		if _has_last and flat.distance_to(_last_centre) < 1.0:
			var plane := model.to_global(Vector3(0.0, BLADE_PLANE_Y, 0.0)).y
			var height := maxf(0.02, plane - float(ground_fn.call(flat.x, flat.y)))
			var stripe := 0
			if absf(fwd.x) >= absf(fwd.y):
				stripe = 0 if fwd.x >= 0.0 else 1
			else:
				stripe = 0 if fwd.y >= 0.0 else 1
			var taken: float = grass.cut(_last_centre, flat, CUT_WIDTH_M * 0.5, height, stripe)
			cut_m2 += taken
			var travelled := maxf(flat.distance_to(_last_centre), 0.01)
			grass.drop_clippings(_last_centre + right * WINDROW_OUT_M, flat + right * WINDROW_OUT_M,
				WINDROW_HALF_M, taken / (travelled * WINDROW_HALF_M * 2.0) * 0.6)
			_scalp_blades()
		if not _has_last or flat.distance_to(_last_centre) > 0.05:
			_last_centre = flat
			_has_last = true
		var ahead := flat + fwd * 0.6
		last_feed = grass.standing(flat, ahead, CUT_WIDTH_M * 0.5, cut_height())
	else:
		_has_last = false
	fx.set_work_state(pto_on and rpm_share > 0.05, lowered, velocity, last_feed, dryness, cut_height())
	# The gauge wheels roll when they are on the ground.
	if lowered:
		var roll := velocity.dot(-model.global_basis.z) * delta / GAUGE_RADIUS_M
		for wheel in _gauges:
			wheel.rotate_object_local(Vector3.RIGHT, -roll)

# Where the links and the gauge wheels between them put the deck.
func _hang(delta: float) -> void:
	raise_m = clampf((lift_m - LIFT_DOWN) / LIFT_SPAN, 0.0, 1.0) * RAISE_M
	lowered = raise_m < 0.02
	var nominal := tractor.to_global(Vector3(0.0, BLADE_PLANE_Y, 0.0)).y
	var floor_plane := -INF
	for g in GAUGES:
		var at := tractor.to_global(Vector3(g.x, 0.0, g.y))
		floor_plane = maxf(floor_plane, float(ground_fn.call(at.x, at.z)) + cut_height())
	# Down, it rides on its gauge wheels; the links reach from DROP_M below
	# the nominal mounting (the body rides higher on its suspension than the
	# model's 0.508 m) to FLOAT_M above it. Up, the lift arms carry it to
	# the mounting, and always clear of the ground under the wheels.
	var down_plane := clampf(floor_plane, nominal - DROP_M, nominal + FLOAT_M)
	var up_plane := maxf(nominal + 0.03, floor_plane + RAISE_M)
	var plane := lerpf(down_plane, up_plane, raise_m / RAISE_M)
	var want := plane - nominal
	deck_offset = move_toward(deck_offset, want, delta * 1.2)
	if _seat < 1.0:
		_seat = minf(1.0, _seat + delta / SEAT_S)
		var t := smoothstep(0.0, 1.0, _seat)
		var target := Transform3D(Basis(), Vector3(0.0, deck_offset, 0.0))
		model.transform = _seat_from.interpolate_with(target, t)
	else:
		model.transform = Transform3D(Basis(), Vector3(0.0, deck_offset, 0.0))
	for link in _links:
		link.rotation.x = -(raise_m / RAISE_M) * 0.45 + (deck_offset - raise_m) * 2.0

func _blade_centre() -> Vector3:
	return model.to_global(Vector3(0.0, BLADE_PLANE_Y, 0.0))

# Any blade whose tip is down in the ground takes the turf with it.
func _scalp_blades() -> void:
	for b in BLADES:
		var at := model.to_global(Vector3(b.x, BLADE_PLANE_Y, b.y))
		var ground := float(ground_fn.call(at.x, at.z))
		if at.y - ground < SCALP_M:
			scalp_hits += grass.scalp(Vector2(at.x, at.z), Vector2(at.x, at.z), BLADE_RADIUS_M * 0.8)

func _under(beasts: Array) -> bool:
	for p in beasts:
		var at: Vector2 = p[0]
		var local := model.to_local(Vector3(at.x, model.global_position.y, at.y))
		if absf(local.x) < FOOTPRINT.x and absf(local.z) < FOOTPRINT.y:
			tripped_by = str(p[1])
			return true
	return false

func status() -> String:
	if model == null:
		return ""
	if not mounted:
		return "Mower deck on the ground"
	var what := "Deck %s, cutting at %d mm, PTO %s" % ["down" if lowered else "up",
		int(round(cut_height() * 1000.0)), "on" if pto_on else "off"]
	if tripped_by != "":
		what += " - blades stopped: a %s got under it" % tripped_by
	return what

func clear_for_teleport() -> void:
	_has_last = false
	if fx != null:
		fx.clear_for_teleport()
