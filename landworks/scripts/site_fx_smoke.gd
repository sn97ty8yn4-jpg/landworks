# Dust, sound and the job panel, wired into the running sandbox.
#
# The parts are checked on their own elsewhere; this is the wiring. Standing
# still raises no dust and idles the engine; the levers bring it up to work
# speed; cutting raises dust at the lip; driving over bare ground raises it
# behind the tracks; and the job panel is on screen with a job in it.
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")

var world: Node3D
var failures: Array[String] = []
var peak := {"lip": 0.0, "track": 0.0, "rpm": 0.0}

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func key(code: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)

func hold(codes: Array, frames: int) -> void:
	for code in codes: key(code, true)
	for _frame in range(frames):
		await physics_frame
		peak["lip"] = maxf(peak["lip"], world.lip_dust.rate)
		peak["track"] = maxf(peak["track"], world.track_dust.rate)
		peak["rpm"] = maxf(peak["rpm"], world.digger_voice.rpm)
	for code in codes: key(code, false)

func _run() -> void:
	MEMORY.forget()
	world = WORLD.instantiate()
	root.add_child(world)
	world._select_machine(1)
	# Let the machines settle onto the ground before judging what still is.
	await hold([], 240)
	peak = {"lip": 0.0, "track": 0.0, "rpm": 0.0}
	await hold([], 480)
	var still := peak.duplicate()
	check(still["lip"] < 0.02 and still["track"] < 0.02,
		"Dust with nothing moving: lip %.2f track %.2f" % [still["lip"], still["track"]])
	check(world.digger_voice.rpm < 1300.0,
		"The engine did not drop to idle when left alone: %.0f rpm" % world.digger_voice.rpm)
	check(world.job_label.text.begins_with("JOB 1/3"),
		"The job panel is not showing a job: '%s'" % world.job_label.text)
	peak = {"lip": 0.0, "track": 0.0, "rpm": 0.0}
	await hold([KEY_I], 180)
	await hold([KEY_W], 840)
	await hold([KEY_K], 480)
	await hold([KEY_L, KEY_P], 240)
	var dig := peak.duplicate()
	check(dig["rpm"] > 1800.0, "The levers did not bring the engine up: %.0f rpm" % dig["rpm"])
	check(dig["lip"] > 0.1, "Cutting raised no dust at the lip: %.2f" % dig["lip"])
	await hold([KEY_I], 200)
	peak = {"lip": 0.0, "track": 0.0, "rpm": 0.0}
	await hold([KEY_LEFT, KEY_RIGHT], 480)
	check(peak["track"] > 0.1, "Driving over the yard raised no dust: %.2f" % peak["track"])
	print("SITE_FX still_lip=%.2f still_track=%.2f dig_rpm=%.0f dig_lip=%.2f drive_track=%.2f"
		% [still["lip"], still["track"], dig["rpm"], dig["lip"], peak["track"]])
	for failure in failures: push_error(failure)
	print("SITE_FX ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
