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
# A service in a shed bay (sandbox_world, service step) brings it back to
# nothing. Heavy-impact models are to be supplied; `stage` (0 sound, 1 dented,
# 2 battered, 3 wrecked) is what they will be swapped on.
extends Node3D

signal knocked(amount: float, at: Vector3)

const DUST = preload("res://landworks/scripts/dust_fx.gd")
const WINDOW_TICKS := 3
# Damage below this shows no smoke.
const SMOKE_FROM := 15.0
const STAGES := [25.0, 55.0, 85.0]

var label := "Vehicle"
var body: RigidBody3D
# Velocity change over the window (m/s) that is still only driving.
var threshold_mps := 2.2
# Damage, in %, for each m/s past the threshold.
var percent_per_mps := 10.0
# Vertical change counts this much: a hard landing is a knock, but not the
# way a wall is.
var vertical_weight := 0.5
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
		var jolt := sqrt(flat * flat + pow(change.y * vertical_weight, 2.0))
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
	_show(delta)

func _commit(peak: float) -> void:
	var amount := minf((peak - threshold_mps) * percent_per_mps, 100.0)
	if amount < 0.5:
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

func repair(amount: float) -> void:
	damage = maxf(damage - amount, 0.0)
	stage = 0
	for limit in STAGES:
		if damage >= limit:
			stage += 1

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

func smoking() -> bool:
	return _smoke != null and _smoke.emitting

func status_text() -> String:
	var line := "Damage %d%%" % roundi(damage)
	if knocks > 0:
		line += " (%d knock%s, worst %d%%)" % [knocks, "" if knocks == 1 else "s", roundi(worst)]
	if service_progress > 0.0:
		line += "  |  SERVICING %d%%" % roundi(service_progress * 100.0)
	elif damage >= 1.0:
		line += "  |  drive into a shed bay for a service"
	return line
