# The old shed to pull down: a derelict 12 x 8 m four-bay timber machinery
# shed (assets/demolition, the "Derelict timber machinery shed V1" pack), and
# the salvage bay its timber is stacked in for use again.
#
# Every piece of the shed is its own body, built from the pack's manifest:
# its box, mass, and what it rests on. Nothing is glued. A piece stands while
# what holds it up stands:
#  * posts on their footings;
#  * ties and eave beams on posts;
#  * rafters, braces, purlins and rails on those;
#  * the iron on the rails and purlins.
# It comes down when:
#  * it is hit hard enough, over one blow or several (`hit`): the pack's
#    break impulses, N*s;
#  * enough of what it rests on is gone - pull a post and its tie, roof and
#    iron follow;
#  * it is taken by the excavator's chain. Taken from the top down, the shed
#    comes apart piece by piece.
#
# A standing piece is frozen in place, as cheap as a wall. A piece that has
# come down falls and tumbles as itself. Once it has stayed where it is -
# within 8 cm and 7 degrees - for 1.5 s, it is frozen there too, costing the
# physics nothing. It moves again when:
#  * a machine moving near it comes within reach (WAKE_M past its bounds);
#  * the chain takes it;
#  * a piece moving near it, which also wakes whatever lies on it, so a
#    stack never hangs in the air.
# Judged by where it is, not how fast: a thin sheet wedged in the pile can
# buzz on the spot for ever, and the physics' own sleep, which needs a whole
# touching pile still at once, never comes; while a sheet sliding off
# slowly is not still, however slow.
#
# The salvage bay: a gravel pad with three bearers across it, so timber
# stacks off the ground crosswise, the way a yard stacks it. Timber lying
# still in the bay is salvaged; the job is done when the shed is down and
# STACK_GOAL timbers are stacked.
#
# The pack's own adapter script is not used: this is written from its data.
#
# The same script stands up every destructible structure (2026-12-18): the
# farm's working sheds (the same derelict shed, front opened up, no loose
# timber, no job) and the Rural Reuse pack's lean-to, windbreak, stockyard,
# loading ramp and bridge, whose manifests are in the same form. What
# differs is set before build(): the model and manifest, the title, whether
# there is a salvage bay and job, and which pieces are left out.
extends Node3D

const MODEL := "res://landworks/assets/demolition/derelict_shed.glb"
const MANIFEST := "res://landworks/assets/demolition/shed_manifest.json"
# A touch slower than this is a machine resting against it, not a blow.
const BLOW_FROM_MPS := 0.25
const STACK_GOAL := 30
const BAY_SIZE := Vector3(9.0, 3.0, 6.0)
# The bay lies 15 m to the west of the shed, clear of the paddock fence that
# runs past its east side.
const BAY_X := -15.0
const BEARER_X := [-3.0, 0.0, 3.0]
const TIMBER := Color("#7a6248")

signal piece_down(id: String)

var model_path := MODEL
var manifest_path := MANIFEST
var title := "OLD SHED"
# The salvage bay and the job that goes with it.
var with_bay := true
var job := true
var stack_goal := STACK_GOAL
var bay_offset := Vector3(BAY_X, 0.0, 0.0)
var bay_size := BAY_SIZE
var bearers: Array = BEARER_X
# Pieces the manifest marks as lying loose from the start are made loose.
var loose_start := true
# Pieces not built at all (and taken out of what anything rests on).
var omit: Array = []
# Pieces vehicles drive on (a bridge or ramp deck): only coming down onto
# one is a blow, never rolling across it.
var deck_prefixes: Array = []
# Pieces drawn no further away than this, m (0 = always).
var draw_range := 0.0

var parts := {}          # id -> the manifest entry
var bodies := {}         # id -> the body (StaticBody3D for footings)
var down := {}           # id -> true once it has come down
var damage := {}         # id -> N*s taken so far
var _dependants := {}    # id -> ids that rest on it
var _radius := {}        # id -> bounding sphere radius
var _anchor := {}        # id -> [origin, rotation, seconds there]
var _drift := {}         # id -> [origin, seconds within STIRS_M of it]
var _resting := {}       # id -> true: down, still, frozen where it lies
var machines: Array = []
var bay: Transform3D
var salvaged := 0
var timbers_down := 0
var standing := 0
var completed := false
var _tick := 0
var _count_clock := 0.0

func build(ground: Callable) -> void:
	_read_manifest()
	var scene := load(model_path) as PackedScene
	if scene == null or parts.is_empty():
		push_warning("Landworks: the demolition shed's model or manifest is missing")
		return
	var model := scene.instantiate() as Node3D
	var timber := PhysicsMaterial.new()
	timber.friction = 0.85
	timber.bounce = 0.0
	for id in parts:
		var part: Dictionary = parts[id]
		var node := model.find_child(id, true, false) as Node3D
		if node == null:
			continue
		var body: PhysicsBody3D
		if bool(part["fixed"]):
			body = StaticBody3D.new()
		else:
			var rb := RigidBody3D.new()
			rb.mass = float(part["mass_kg"])
			rb.physics_material_override = timber
			rb.angular_damp = 0.5
			rb.linear_damp = 0.1
			rb.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
			rb.freeze = true
			rb.can_sleep = true
			# The chain lifts from the pack's grip points.
			var grips: Array = []
			for g in part["grip_points_local_m"]:
				grips.append(Vector3(g[0], g[1], g[2]))
			rb.set_meta("coupler_points", grips)
			body = rb
		body.name = id
		body.collision_layer = 1
		body.collision_mask = 3
		body.set_meta("shed_owner", self)
		body.set_meta("shed_piece_id", id)
		body.set_meta("salvage_type", part["salvage_type"])
		if _is_deck(id):
			body.set_meta("deck", true)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		# A centimetre's clearance all round, so pieces let go do not start
		# inside each other.
		var size := Vector3(part["collision_box_m"][0], part["collision_box_m"][1], part["collision_box_m"][2])
		box.size = Vector3(maxf(size.x - 0.01, 0.02), maxf(size.y - 0.01, 0.02), maxf(size.z - 0.01, 0.02))
		shape.shape = box
		body.add_child(shape)
		body.transform = node.transform
		node.get_parent().remove_child(node)
		node.transform = Transform3D.IDENTITY
		if draw_range > 0.0:
			for g in [node] + node.find_children("*", "GeometryInstance3D", true, false):
				if g is GeometryInstance3D:
					(g as GeometryInstance3D).visibility_range_end = draw_range
					(g as GeometryInstance3D).visibility_range_end_margin = 10.0
					(g as GeometryInstance3D).visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		body.add_child(node)
		add_child(body)
		bodies[id] = body
		_radius[id] = size.length() * 0.5
		damage[id] = 0.0
	model.free()
	if with_bay:
		_build_bay(ground)
	if loose_start:
		for id in parts:
			if bool(parts[id]["initially_loose"]):
				_let_go(id)
	_count()

func _is_deck(id: String) -> bool:
	for prefix in deck_prefixes:
		if id.begins_with(str(prefix)):
			return true
	return false

func _read_manifest() -> void:
	var file := FileAccess.open(manifest_path, FileAccess.READ)
	if file == null:
		return
	var data = JSON.parse_string(file.get_as_text())
	if not (data is Dictionary):
		return
	for part in data.get("parts", []):
		if str(part["id"]) in omit:
			continue
		parts[str(part["id"])] = part
	# What rested on a piece left out rests on what is left; it still needs
	# as many of those as it can have.
	for id in parts:
		var kept: Array = []
		for support in parts[id]["supports"]:
			if parts.has(support):
				kept.append(support)
		if kept.size() != parts[id]["supports"].size():
			parts[id]["supports"] = kept
			parts[id]["minimum_supports"] = mini(int(parts[id]["minimum_supports"]), kept.size())
	for id in parts:
		for support in parts[id]["supports"]:
			if not _dependants.has(support):
				_dependants[support] = []
			_dependants[support].append(id)

# The bay: a gravel pad west of the shed, and three bearers across it.
func _build_bay(ground: Callable) -> void:
	var centre := global_transform * bay_offset
	var g: float = ground.call(centre.x, centre.z)
	bay = Transform3D(global_transform.basis, Vector3(centre.x, g, centre.z))
	var pad := MeshInstance3D.new()
	pad.name = "SalvageBayPad"
	var pad_mesh := BoxMesh.new()
	pad_mesh.size = Vector3(bay_size.x, 0.04, bay_size.z)
	var gravel := StandardMaterial3D.new()
	gravel.albedo_color = Color("#9a9182")
	gravel.roughness = 0.95
	pad_mesh.material = gravel
	pad.mesh = pad_mesh
	pad.transform = Transform3D.IDENTITY.translated(bay_offset + Vector3(0.0, g - global_position.y + 0.02, 0.0))
	add_child(pad)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = TIMBER
	wood.roughness = 0.9
	for x in bearers:
		var bearer := StaticBody3D.new()
		bearer.name = "SalvageBearer"
		bearer.collision_layer = 1
		bearer.collision_mask = 0
		var size := Vector3(0.2, 0.16, bay_size.z - 0.4)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		bearer.add_child(shape)
		var mesh := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		bm.material = wood
		mesh.mesh = bm
		bearer.add_child(mesh)
		bearer.transform = Transform3D.IDENTITY.translated(bay_offset + Vector3(float(x), g - global_position.y + 0.08, 0.0))
		add_child(bearer)

# --- coming down ---

# A blow of `impulse` N*s on the piece `body`. Returns whether it came down.
func hit(body: Node, impulse: float) -> bool:
	var id := str(body.get_meta("shed_piece_id", ""))
	if id == "" or down.has(id) or bool(parts[id]["fixed"]):
		return false
	damage[id] = float(damage[id]) + impulse
	if float(damage[id]) >= float(parts[id]["break_impulse_ns"]):
		release(id)
		return true
	return false

# The piece comes down, and everything that no longer has enough to rest on
# follows it.
func release(id: String) -> void:
	var queue: Array[String] = [id]
	while not queue.is_empty():
		var at: String = queue.pop_front()
		if down.has(at) or bool(parts[at]["fixed"]):
			continue
		_let_go(at)
		for dependant in _dependants.get(at, []):
			if down.has(dependant):
				continue
			var holding := 0
			for support in parts[dependant]["supports"]:
				if not down.has(support):
					holding += 1
			if holding < int(parts[dependant]["minimum_supports"]):
				queue.append(dependant)
	_count()

func _let_go(id: String) -> void:
	down[id] = true
	_wake(id)
	piece_down.emit(id)

func _wake(id: String) -> void:
	var rb := bodies[id] as RigidBody3D
	if rb == null:
		return
	_resting.erase(id)
	_anchor.erase(id)
	_drift.erase(id)
	rb.freeze = false
	rb.sleeping = false

# The chain (or a test) takes a piece: out of the structure if it is still
# standing, awake if it lay asleep. Returns whether it is free to move.
func free_piece(body: Node) -> bool:
	var id := str(body.get_meta("shed_piece_id", ""))
	if id == "" or bool(parts[id]["fixed"]):
		return false
	if not down.has(id):
		release(id)
	elif _resting.has(id):
		_wake_around(id)
	else:
		(body as RigidBody3D).sleeping = false
	return true

func is_frozen(body: Node) -> bool:
	return body is RigidBody3D and (body as RigidBody3D).freeze

# --- settling ---

const STILL_M := 0.08
const STILL_RAD := 0.12
# Moved this far from where it lay, it is really on the move (falling,
# sliding off the pile), not buzzing where it is wedged: what it passes is
# stirred.
const STIRS_M := 0.3
const STILL_S := 1.5
const DRIFT_S := 6.0
const WAKE_M := 1.5
const WAKE_EVERY := 6
# A machine slower than this is parked, and wakes nothing by being near.
const MACHINE_STIRS_MPS := 0.15

func _physics_process(delta: float) -> void:
	_tick += 1
	for id in down:
		if _resting.has(id):
			continue
		var rb := bodies[id] as RigidBody3D
		if rb.sleeping:
			_anchor.erase(id)
			continue
		var t := rb.global_transform
		var a: Array = _anchor.get(id, [])
		# However it buzzes, a piece that has gone nowhere in DRIFT_S is still.
		var d: Array = _drift.get(id, [])
		if d.is_empty() or t.origin.distance_to(d[0]) > STIRS_M:
			_drift[id] = [t.origin, 0.0]
		else:
			d[1] = float(d[1]) + delta
			if float(d[1]) >= DRIFT_S:
				_settle(id)
				continue
		var moved: float = t.origin.distance_to(a[0]) if not a.is_empty() else INF
		if a.is_empty() or moved > STILL_M \
				or (a[1] as Quaternion).angle_to(t.basis.get_rotation_quaternion()) > STILL_RAD:
			_anchor[id] = [t.origin, t.basis.get_rotation_quaternion(), 0.0]
			if moved > STIRS_M and moved < INF:
				_wake_near(t.origin, float(_radius[id]) + 0.3)
			continue
		a[2] = float(a[2]) + delta
		if float(a[2]) >= STILL_S:
			_settle(id)
	if _tick % WAKE_EVERY == 0 and not _resting.is_empty():
		for machine in machines:
			if is_instance_valid(machine) and (machine as RigidBody3D).linear_velocity.length() > MACHINE_STIRS_MPS:
				_wake_near((machine as Node3D).global_position, WAKE_M + 3.0)
	_count_clock += delta
	if _count_clock >= 0.5:
		_count_clock = 0.0
		_count()

func _settle(id: String) -> void:
	_anchor.erase(id)
	_drift.erase(id)
	_resting[id] = true
	(bodies[id] as RigidBody3D).freeze = true

# Frozen pieces down within `reach` of a point (to their bounding spheres)
# move again, and so does whatever lies on them.
func _wake_near(at: Vector3, reach: float) -> void:
	for id in _resting.keys():
		if _resting.has(id) and (bodies[id] as Node3D).global_position.distance_to(at) < reach + float(_radius[id]):
			_wake_around(id)

func _wake_around(id: String) -> void:
	var queue: Array[String] = [id]
	while not queue.is_empty():
		var at: String = queue.pop_front()
		if not _resting.has(at):
			continue
		_wake(at)
		var here := (bodies[at] as Node3D).global_position
		for other in _resting.keys():
			var there := (bodies[other] as Node3D).global_position
			if there.y > here.y - 0.05 and there.distance_to(here) < float(_radius[at]) + float(_radius[other]) + 0.3:
				queue.append(other)

func _is_moving(id: String) -> bool:
	var rb := bodies[id] as RigidBody3D
	return rb != null and down.has(id) and not rb.freeze and not rb.sleeping

# --- the job ---

func _count() -> void:
	var stacked := 0
	var fallen := 0
	var up := 0
	var to_bay := bay.affine_inverse()
	for id in parts:
		var part: Dictionary = parts[id]
		if bool(part["fixed"]):
			continue
		if not down.has(id):
			up += 1
			continue
		if part["salvage_type"] == null:
			continue
		fallen += 1
		var local := to_bay * (bodies[id] as Node3D).global_position
		if absf(local.x) < bay_size.x * 0.5 and absf(local.z) < bay_size.z * 0.5 \
				and local.y > 0.0 and local.y < bay_size.y and not _is_moving(id):
			stacked += 1
	if not with_bay:
		stacked = 0
	salvaged = stacked
	timbers_down = fallen
	standing = up
	if job and not completed and standing == 0 and salvaged >= stack_goal:
		completed = true

func salvage_total() -> int:
	var n := 0
	for id in parts:
		if parts[id]["salvage_type"] != null:
			n += 1
	return n

# Pieces down and awake; and down and asleep.
func moving_count() -> int:
	var n := 0
	for id in down:
		if _is_moving(id):
			n += 1
	return n

func resting_count() -> int:
	return down.size() - moving_count()

func hud_text() -> String:
	if not job:
		return "%s: %d pieces standing, %d down" % [title, standing, down.size()]
	if completed:
		return "%s: taken down, %d timbers stacked for reuse - job done" % [title, salvaged]
	return "%s: %d pieces standing | %d of %d timbers down | %d stacked in the salvage bay (goal %d)" % [
		title, standing, timbers_down, salvage_total(), salvaged, stack_goal]

# How much of the roof is still up: rafters, purlins, ridge caps and sheets.
# 1.0 for a structure with no roof.
const ROOF_KINDS := ["rafter", "purlin", "roof_sheet", "ridge_cap"]
func roof_share() -> float:
	var roof := 0
	var up := 0
	for id in parts:
		if str(parts[id]["kind"]) in ROOF_KINDS:
			roof += 1
			if not down.has(id):
				up += 1
	return 1.0 if roof == 0 else float(up) / float(roof)

# --- the site save ---

# Each piece that has come down: where it lies. Standing pieces need nothing.
func record() -> Dictionary:
	var lying := {}
	for id in down:
		var t: Transform3D = (bodies[id] as Node3D).global_transform
		lying[id] = [t.basis.x, t.basis.y, t.basis.z, t.origin]
	var hurt := {}
	for id in damage:
		if float(damage[id]) > 0.0 and not down.has(id):
			hurt[id] = damage[id]
	return {"down": lying, "damage": hurt}

func restore(saved: Dictionary) -> void:
	var lying: Dictionary = saved.get("down", {})
	for id in lying:
		if not bodies.has(id) or bool(parts[id]["fixed"]):
			continue
		var t: Array = lying[id]
		var rb := bodies[id] as RigidBody3D
		rb.global_transform = Transform3D(Basis(t[0], t[1], t[2]), t[3])
		down[id] = true
		_resting[id] = true
		rb.freeze = true
	var hurt: Dictionary = saved.get("damage", {})
	for id in hurt:
		if damage.has(id):
			damage[id] = float(hurt[id])
	_count()
