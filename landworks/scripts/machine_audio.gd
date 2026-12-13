# A machine's voice, synthesised from what the machine is actually doing.
#
# No recordings. Every sample is computed from the same numbers the physics
# runs on, so the sound cannot disagree with the machine:
#
#   engine     a diesel's firing pulses at rpm/60 x cylinders/2, each a sharp
#              knock that decays, with cycle-to-cycle roughness. Load makes it
#              louder and harder-edged and pulls the revs down.
#   hydraulics the pump's piston whine at rpm/60 x PUMP_PISTONS, as loud as
#              the oil power going through it, and the hiss of the relief
#              valve when a service is held against its stop.
#   tracks     one clank per track link passing the sprocket, so the rate is
#              the travel speed over the link pitch.
#
# The node only owns state and a generator stream. synth() is plain and
# deterministic, which is how machine_audio_smoke checks it without a sound
# card.
extends Node3D

const MIX_RATE := 22050.0
const PUMP_PISTONS := 9.0
const TRACK_PITCH_M := 0.171
const RELIEF_MPA := 29.4

# What the machine is doing. Written by the sandbox every physics tick.
var rpm := 1150.0
var cylinders := 4
var load := 0.0
var pressure_mpa := 2.0
var flow_lpm := 0.0
var travel_mps := 0.0
var has_hydraulics := true
var has_tracks := true
var volume_db := -6.0

var player: AudioStreamPlayer3D
var playback: AudioStreamGeneratorPlayback

# Synth state, smoothed per sample so a step change in the machine is never a
# click in the speaker.
var _rpm := 1150.0
var _load := 0.0
var _whine := 0.0
var _hiss := 0.0
var _fire_phase := 0.0
var _crank_phase := 0.0
var _pump_phase := 0.0
var _track_phase := 0.0
var _clank := 0.0
var _clank_phase := 0.0
var _rough := 1.0
var _low := 0.0
var _hiss_low := 0.0
var _noise := 22222

func _ready() -> void:
	# No speaker, no voice. Headless runs (every smoke test) have the dummy
	# audio driver, and a generator stream being torn down mid-push there
	# crashed Godot on exit now and then, after the test had passed. synth()
	# is still exercised directly by machine_audio_smoke.
	if DisplayServer.get_name() == "headless" or AudioServer.get_output_device() == "":
		return
	player = AudioStreamPlayer3D.new()
	player.name = "MachineVoice"
	var stream := AudioStreamGenerator.new()
	stream.mix_rate = MIX_RATE
	stream.buffer_length = 0.12
	player.stream = stream
	player.unit_size = 9.0
	player.volume_db = volume_db
	player.attenuation_filter_cutoff_hz = 6000.0
	add_child(player)
	player.play()
	playback = player.get_stream_playback()

func _exit_tree() -> void:
	# Stop feeding the stream before it goes, rather than during.
	set_process(false)
	playback = null
	if player != null:
		player.stop()

func _process(_delta: float) -> void:
	if playback == null:
		return
	player.volume_db = volume_db
	var frames := playback.get_frames_available()
	if frames > 0:
		playback.push_buffer(synth(frames))

func _random() -> float:
	# A small LCG: cheap, repeatable, and plenty for combustion noise.
	_noise = (_noise * 1103515245 + 12345) & 0x7fffffff
	return float(_noise) / float(0x7fffffff) * 2.0 - 1.0

func firing_hz() -> float:
	return _rpm / 60.0 * float(cylinders) * 0.5

func pump_hz() -> float:
	return _rpm / 60.0 * PUMP_PISTONS

func synth(frames: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(frames)
	var dt := 1.0 / MIX_RATE
	var smooth := 1.0 - exp(-dt / 0.08)
	var whine_target := 0.0
	var hiss_target := 0.0
	if has_hydraulics:
		whine_target = clampf(sqrt(flow_lpm / 144.0) * (0.35 + pressure_mpa / 30.0), 0.0, 1.2)
		hiss_target = clampf((pressure_mpa / RELIEF_MPA - 0.88) / 0.12, 0.0, 1.0)
	var link_hz := absf(travel_mps) / TRACK_PITCH_M if has_tracks else 0.0
	for n in range(frames):
		_rpm += (rpm - _rpm) * smooth
		_load += (clampf(load, 0.0, 1.0) - _load) * smooth
		_whine += (whine_target - _whine) * smooth
		_hiss += (hiss_target - _hiss) * smooth
		# --- engine ---
		_fire_phase += firing_hz() * dt
		if _fire_phase >= 1.0:
			_fire_phase -= 1.0
			# Each firing a little different from the last: a diesel is rough.
			_rough = 0.85 + 0.30 * absf(_random())
		var knock := exp(-_fire_phase * (7.0 + 6.0 * _load)) * _rough
		var combustion := knock * (0.55 + 0.45 * _random() * (0.25 + 0.5 * _load))
		_crank_phase = fmod(_crank_phase + _rpm / 60.0 * dt, 1.0)
		var crank := sin(TAU * _crank_phase) * 0.18
		var engine := (combustion - 0.25) * (0.45 + 0.55 * _load) + crank
		# Exhaust and block soften it; more load opens the tone up.
		var cutoff := 0.10 + 0.20 * _load
		_low += (engine - _low) * cutoff
		var sample := _low * 0.8
		# --- hydraulics ---
		_pump_phase = fmod(_pump_phase + pump_hz() * dt, 1.0)
		sample += (sin(TAU * _pump_phase) * 0.6
			+ sin(TAU * 2.0 * _pump_phase) * 0.25) * _whine * 0.12
		var raw_hiss := _random()
		_hiss_low += (raw_hiss - _hiss_low) * 0.35
		sample += (raw_hiss - _hiss_low) * _hiss * 0.16
		# --- tracks ---
		if link_hz > 0.0:
			_track_phase += link_hz * dt
			if _track_phase >= 1.0:
				_track_phase -= 1.0
				_clank = 1.0
		if _clank > 0.0005:
			_clank_phase = fmod(_clank_phase + 640.0 * dt, 1.0)
			sample += (sin(TAU * _clank_phase) * 0.5 + _random() * 0.5) * _clank * 0.22
			_clank *= exp(-dt / 0.025)
		# Soft clip: loud passages round off rather than crack.
		var value := tanh(sample * 1.6) * 0.75
		out[n] = Vector2(value, value)
	return out
