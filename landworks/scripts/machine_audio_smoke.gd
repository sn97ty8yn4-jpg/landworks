# The machine's voice follows the machine.
#
# Drives the synthesiser directly - no sound card is needed or used - and
# checks that it is well formed (finite, never past the clip ceiling), that
# the firing frequency is the engine's own, that load makes it louder, that a
# service held against relief adds the hiss, and that track clanks come at
# one per link.
extends SceneTree

const VOICE = preload("res://landworks/scripts/machine_audio.gd")

var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func rms(buffer: PackedVector2Array) -> float:
	var total := 0.0
	for frame in buffer:
		total += frame.x * frame.x
	return sqrt(total / float(buffer.size()))

# Mean sample-to-sample change: rises with high-frequency content.
func roughness(buffer: PackedVector2Array) -> float:
	var total := 0.0
	for n in range(1, buffer.size()):
		total += absf(buffer[n].x - buffer[n - 1].x)
	return total / float(buffer.size() - 1)

func settle(voice, seconds: float) -> PackedVector2Array:
	voice.synth(int(VOICE.MIX_RATE * 1.0))
	return voice.synth(int(VOICE.MIX_RATE * seconds))

func _run() -> void:
	var voice = VOICE.new()
	voice.rpm = 1150.0
	var idle := settle(voice, 1.0)
	var worst := 0.0
	var finite := true
	for frame in idle:
		worst = maxf(worst, absf(frame.x))
		finite = finite and is_finite(frame.x)
	check(finite, "The idle voice produced a non-finite sample")
	check(worst <= 0.75 + 1e-6, "The idle voice went past the clip ceiling: %.3f" % worst)
	check(rms(idle) > 0.01, "An idling engine is silent")
	check(absf(voice.firing_hz() - 1150.0 / 60.0 * 2.0) < 0.5,
		"Four-cylinder firing at 1150 rpm is %.1f Hz" % voice.firing_hz())

	voice.rpm = 2000.0
	voice.load = 0.9
	voice.pressure_mpa = 18.0
	voice.flow_lpm = 120.0
	var working := settle(voice, 1.0)
	check(absf(voice.firing_hz() - 2000.0 / 60.0 * 2.0) < 0.5,
		"Firing did not follow the revs: %.1f Hz" % voice.firing_hz())
	check(rms(working) > rms(idle) * 1.3,
		"Working under load is no louder than idle: %.3f vs %.3f" % [rms(working), rms(idle)])

	voice.pressure_mpa = 29.2
	var relief := settle(voice, 1.0)
	check(roughness(relief) > roughness(working) * 1.1,
		"Holding a service on relief adds no hiss: %.4f vs %.4f"
			% [roughness(relief), roughness(working)])

	# Tracks: 0.855 m/s over a 171 mm pitch is five links a second.
	var quiet = VOICE.new()
	quiet.rpm = 1150.0
	quiet.travel_mps = 0.855
	quiet.synth(int(VOICE.MIX_RATE))
	var links := 0
	var previous: float = quiet._track_phase
	for block in range(20):
		quiet.synth(int(VOICE.MIX_RATE / 10.0))
		if quiet._track_phase < previous:
			links += 1
		previous = quiet._track_phase
	check(links >= 9 and links <= 11, "Two seconds at 0.855 m/s gave %d link clanks" % links)

	print("MACHINE_AUDIO idle_rms=%.3f working_rms=%.3f idle_rough=%.4f relief_rough=%.4f links=%d"
		% [rms(idle), rms(working), roughness(working), roughness(relief), links])
	voice.free()
	quiet.free()
	for failure in failures: push_error(failure)
	print("MACHINE_AUDIO ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
