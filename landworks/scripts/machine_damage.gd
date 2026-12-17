# Impact damage for one vehicle: the car, the tractor, the excavator.
#
# A knock is read from the body's own velocity: how much it changed over the
# last few physics ticks. Driving, braking hard and even landing a jump stay
# well under each machine's threshold; running into a fence post, a block,
# a building or the ground nose first does not. What gets past the threshold
# becomes damage in proportion, 0..100 %, with a running score kept of every
# knock (how many, the worst, the total taken) and of every service.
#
# Damage shows as smoke from the engine, thin and pale at first, thick and
# black near a write-off, and costs power: the vehicle reads power_factor.
# A service in the machinery shed (sandbox_world, service step) brings it
# back to nothing. `stage` (0 sound, 1 dented, 2 battered, 3 wrecked) is what
# the damage models are swapped on.
#
# Besides knocks: rolling it over is a knock of its own (roll_percent),
# landing a drop counts its vertical jolt more than a bump does, and water
# over the air intake floods the engine (soak, from the world). As it gets
# worse the engine leaks a trail of oil from 40 %, and burns from 90 %.
extends Node3D

signal knocked(amount: float, at: Vector3)

const DUST = preload("res://landworks/scripts/dust_fx.gd")
const WINDOW_TICKS := 3
# Damage below this shows no smoke.
const SMOKE_FROM := 15.0
const STAGES := [25.0, 55.0, 85.0]
const OIL_FROM := 40.0
const FIRE_FROM := 90.0
const OIL_SPOTS := 160

var label := "Vehicle"
var body: RigidBody3D
# Velocity change over the window (m/s) that is still only driving.
var threshold_mps := 2.2
# Damage, in %, for each m/s past the threshold.
var percent_per_mps := 10.0
# A knock smaller than this, in %, is a scuff and is not booked. The world
# scales it with the damage rate, so a knock that counted still counts.
var min_knock_percent := 0.5
# Vertical change counts this much: a hard landing is a knock, but not the
# way a wall is.
var vertical_weight := 0.5
# A landing (the velocity change points up: the fall was stopped) counts this
# much: dropping into a pit is a knock in a way a rut is not.
var landing_weight := 0.85
# A roll past ~70 degrees, once until it is back on its feet.
var roll_percent := 20.0
# Water deeper than this over where the vehicle stands floods the engine.
var intake_height := 0.6
# What is doing harm right now, for the HUD: "" or "flooding".
var hazard := ""
# Where the engine is, in the body's frame (or smoke_frame's, when set:
# the excavator's engine is in its house, which slews on the undercarriage).
var engine_local := Vector3.ZERO
var smoke_frame: Node3D

var damage := 0.0
var knocks := 0
var worst := 0.0
var total_taken := 0.0
var services := 0
var last_knock := 0.0
var last_knock_s := -100.0
var stage := 0
# 0..1 while a service is under way, for the HUD.
var service_progress := 0.0

var _history: Array[Vector3] = []
var _previous_position := Vector3.INF
var _event_peak := 0.0
var _event_at := Vector3.ZERO
var _quiet_ticks := 0
var _clock := 0.0
var _smoke: GPUParticles3D
var _fire: GPUParticles3D
var _fire_light: OmniLight3D
var _rolled := false
var _oil: MultiMeshInstance3D
var _oil_next := 0
var _oil_from := Vector3.INF
var _oil_clock := 0.0

func setup(target: RigidBody3D, name_text: String, threshold: float,
		per_mps: float, engine_at: Vector3) -> void:
	body = target
	label = name_text
	threshold_mps = threshold
	percent_per_mps = per_mps
	engine_local = engine_at
	name = name_text.replace(" ", "") + "Damage"
	_smoke = DUST.make(label.replace(" ", "") + "EngineSmoke", 0.55)
	var motion: ParticleProcessMaterial = _smoke.process
	motion.initial_velocity_min = 0.9
	motion.initial_velocity_max = 2.0
	motion.spread = 18.0
	motion.gravity = Vector3(0.35, 0.55, 0.12)
	_smoke.lifetime = 3.2
	_smoke.amount = 72
	add_child(_smoke)
	_build_fire()
	_build_oil()

func _build_fire() -> void:
	_fire = GPUParticles3D.new()
	_fire.name = label.replace(" ", "") + "EngineFire"
	_fire.amount = 64
	_fire.lifetime = 0.7
	_fire.randomness = 0.5
	_fire.local_coords = false
	_fire.emitting = false
	_fire.visibility_aabb = AABB(Vector3(-3, -1, -3), Vector3(6, 6, 6))
	var motion := ParticleProcessMaterial.new()
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	motion.emission_box_extents = Vector3(0.35, 0.08, 0.35)
	motion.direction = Vector3.UP
	motion.spread = 14.0
	motion.initial_velocity_min = 0.8
	motion.initial_velocity_max = 1.8
	motion.gravity = Vector3(0.0, 1.2, 0.0)
	motion.scale_min = 0.28
	motion.scale_max = 0.55
	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 0.6))
	shrink.add_point(Vector2(0.3, 1.0))
	shrink.add_point(Vector2(1.0, 0.1))
	var shrink_texture := CurveTexture.new()
	shrink_texture.curve = shrink
	motion.scale_curve = shrink_texture
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.92, 0.55, 1.0))
	ramp.set_color(1, Color(0.6, 0.08, 0.0, 0.0))
	ramp.add_point(0.35, Color(1.0, 0.5, 0.08, 0.9))
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	motion.color_ramp = ramp_texture
	_fire.process_material = motion
	var quad := QuadMesh.new()
	quad.size = Vector2(0.6, 0.8)
	var flame := StandardMaterial3D.new()
	flame.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flame.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	flame.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	flame.vertex_color_use_as_albedo = true
	flame.albedo_texture = _soft_dot()
	quad.material = flame
	_fire.draw_pass_1 = quad
	add_child(_fire)
	_fire_light = OmniLight3D.new()
	_fire_light.light_color = Color(1.0, 0.55, 0.18)
	_fire_light.omni_range = 5.0
	_fire_light.light_energy = 0.0
	add_child(_fire_light)

static func _soft_dot() -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 64
	t.height = 64
	return t

# Oil on the ground: dark, glossy spots left behind, the oldest reused first.
func _build_oil() -> void:
	_oil = MultiMeshInstance3D.new()
	_oil.name = label.replace(" ", "") + "OilTrail"
	_oil.top_level = true
	_oil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var spot := PlaneMesh.new()
	spot.size = Vector2(0.5, 0.5)
	var slick := StandardMaterial3D.new()
	slick.albedo_color = Color(0.03, 0.03, 0.025, 0.85)
	slick.albedo_texture = _soft_dot()
	slick.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# Dark first; a little sheen. Glossier than this it mirrors the sky and
	# reads pale blue from a driver's height.
	slick.roughness = 0.4
	slick.metallic_specular = 0.35
	spot.material = slick
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = spot
	mm.instance_count = OIL_SPOTS
	mm.visible_instance_count = 0
	_oil.multimesh = mm
	add_child(_oil)

# How much the engine still gives: all of it to 10 %, a third of it written off.
func power_factor() -> float:
	return clampf(1.0 - 0.65 * maxf(damage - 10.0, 0.0) / 90.0, 0.35, 1.0)

func _physics_process(delta: float) -> void:
	_clock += delta
	if body == null or not is_instance_valid(body):
		return
	var v := body.linear_velocity
	var p := body.global_position
	# A reset or any other teleport is not a crash.
	if _previous_position != Vector3.INF and (p - _previous_position).length() > 0.6 + v.length() * delta * 2.0:
		_history.clear()
		_event_peak = 0.0
	_previous_position = p
	_history.append(v)
	if _history.size() > WINDOW_TICKS + 1:
		_history.pop_front()
	if _history.size() == WINDOW_TICKS + 1:
		var change := v - _history[0]
		var flat := Vector2(change.x, change.z).length()
		var up_weight := landing_weight if change.y > 0.0 else vertical_weight
		var jolt := sqrt(flat * flat + pow(change.y * up_weight, 2.0))
		if jolt > threshold_mps:
			if _event_peak == 0.0:
				_event_at = p
			_event_peak = maxf(_event_peak, jolt)
			_quiet_ticks = 0
		elif _event_peak > 0.0:
			_quiet_ticks += 1
			# One knock is one event, however many ticks it takes.
			if _quiet_ticks >= 6:
				_commit(_event_peak)
				_event_peak = 0.0
	# Over on its side or roof: one knock for the roll, until it is righted.
	var upright := body.global_transform.basis.y.normalized().dot(Vector3.UP)
	if upright < 0.35 and not _rolled:
		_rolled = true
		_event_at = p
		take(roll_percent)
	elif upright > 0.8:
		_rolled = false
	_leak(delta)
	_show(delta)

func _commit(peak: float) -> void:
	var amount := minf((peak - threshold_mps) * percent_per_mps, 100.0)
	if amount < min_knock_percent:
		return
	damage = minf(damage + amount, 100.0)
	knocks += 1
	worst = maxf(worst, amount)
	total_taken += amount
	last_knock = amount
	last_knock_s = _clock
	stage = 0
	for limit in STAGES:
		if damage >= limit:
			stage += 1
	knocked.emit(amount, _event_at)

# Struck by another vehicle. `delta_v` is the change of speed the blow
# gives THIS vehicle (the world works it out from the closing speed and both
# masses), and steel on steel from STRIKE_FROM_MPS up does harm - lower than
# the jolt threshold, which has to let a vehicle bounce over its own ground.
# It joins any jolt of the same moment as one knock, never two.
const STRIKE_FROM_MPS := 0.6
func struck(delta_v: float, at: Vector3) -> void:
	if delta_v <= STRIKE_FROM_MPS:
		return
	if _event_peak == 0.0:
		_event_at = at
	_event_peak = maxf(_event_peak, threshold_mps + (delta_v - STRIKE_FROM_MPS))
	_quiet_ticks = 0

# A knock straight from a test or a scripted event, through the same books.
func take(amount: float) -> void:
	_commit(threshold_mps + amount / maxf(percent_per_mps, 0.001))

# Harm that builds up rather than strikes - water in the engine - through
# the same books, but no knock.
func soak(amount: float, why: String) -> void:
	hazard = why
	if amount <= 0.0 or damage >= 100.0:
		return
	var taken := minf(amount, 100.0 - damage)
	damage += taken
	total_taken += taken
	_restage()

func _restage() -> void:
	stage = 0
	for limit in STAGES:
		if damage >= limit:
			stage += 1

# What a save keeps.
func record() -> Dictionary:
	return {"damage": damage, "knocks": knocks, "worst": worst,
		"taken": total_taken, "services": services}

func restore(saved: Dictionary) -> void:
	damage = clampf(float(saved.get("damage", 0.0)), 0.0, 100.0)
	knocks = int(saved.get("knocks", 0))
	worst = float(saved.get("worst", 0.0))
	total_taken = float(saved.get("taken", 0.0))
	services = int(saved.get("services", 0))
	_restage()

func _leak(delta: float) -> void:
	if _oil == null or damage < OIL_FROM:
		_oil_from = Vector3.INF
		return
	var frame: Node3D = smoke_frame if smoke_frame != null and is_instance_valid(smoke_frame) else body
	var at := frame.global_transform * Vector3(engine_local.x, 0.3, engine_local.z)
	_oil_clock += delta
	# A spot every half metre on the move, or every few seconds standing:
	# more often the worse it is.
	var every_s := lerpf(4.0, 1.2, clampf((damage - OIL_FROM) / 60.0, 0.0, 1.0))
	if _oil_from != Vector3.INF and at.distance_to(_oil_from) < 0.5 and _oil_clock < every_s:
		return
	_oil_clock = 0.0
	_oil_from = at
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.5, at + Vector3.DOWN * 3.0)
	query.exclude = [body.get_rid()]
	var hit := body.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	var normal: Vector3 = hit["normal"]
	var across := normal.cross(Vector3.FORWARD if absf(normal.z) < 0.9 else Vector3.RIGHT).normalized()
	var size := randf_range(0.5, 1.1)
	var b := Basis(across, normal, across.cross(normal)).rotated(normal, randf() * TAU) \
		.scaled(Vector3(size, 1.0, size * randf_range(0.6, 1.0)))
	var mm := _oil.multimesh
	mm.set_instance_transform(_oil_next, Transform3D(b, Vector3(hit["position"]) + normal * 0.015))
	_oil_next = (_oil_next + 1) % OIL_SPOTS
	mm.visible_instance_count = maxi(mm.visible_instance_count, _oil_next if _oil_next > 0 else OIL_SPOTS)

func oil_spots() -> int:
	return _oil.multimesh.visible_instance_count if _oil != null else 0

func leaking() -> bool:
	return damage >= OIL_FROM

func burning() -> bool:
	return _fire != null and _fire.emitting

func repair(amount: float) -> void:
	damage = maxf(damage - amount, 0.0)
	_restage()
	if damage <= 0.0:
		hazard = ""

func _show(_delta: float) -> void:
	if _smoke == null or body == null:
		return
	var frame: Node3D = smoke_frame if smoke_frame != null and is_instance_valid(smoke_frame) else body
	_smoke.global_position = frame.global_transform * engine_local
	var level := clampf((damage - SMOKE_FROM) / (100.0 - SMOKE_FROM), 0.0, 1.0)
	_smoke.amount_ratio = 0.15 + 0.6 * level
	_smoke.emitting = level > 0.0
	# Pale grey wisps to thick black.
	# Thin enough to see the machine through, even at its worst.
	var shade := lerpf(0.78, 0.22, level)
	_smoke.process.color = Color(shade, shade, shade * 1.02, lerpf(0.45, 0.6, level))
	_smoke.process.scale_min = lerpf(0.35, 0.6, level)
	_smoke.process.scale_max = lerpf(0.7, 1.25, level)
	if _fire != null:
		var engine_at := frame.global_transform * engine_local
		_fire.global_position = engine_at
		_fire.emitting = damage >= FIRE_FROM
		_fire_light.global_position = engine_at + Vector3.UP * 0.4
		_fire_light.light_energy = (1.6 + 0.9 * sin(_clock * 23.0) * sin(_clock * 7.0)) if _fire.emitting else 0.0

func smoking() -> bool:
	return _smoke != null and _smoke.emitting

func status_text() -> String:
	var line := "Damage %d%%" % roundi(damage)
	if knocks > 0:
		line += " (%d knock%s, worst %d%%)" % [knocks, "" if knocks == 1 else "s", roundi(worst)]
	if burning():
		line += "  |  ENGINE ON FIRE"
	elif hazard == "flooding":
		line += "  |  ENGINE FLOODING"
	elif leaking():
		line += "  |  leaking oil"
	if service_progress > 0.0:
		line += "  |  SERVICING %d%%" % roundi(service_progress * 100.0)
	elif damage >= 1.0:
		line += "  |  drive into any shed for a service"
	return line
