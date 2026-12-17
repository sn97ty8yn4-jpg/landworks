# A machine's voice from the Durham Park Machine Audio v1 pack
# (assets/audio/machine, PACK_README.md there): recorded-style loops and
# one-shots, mixed from what the machine is actually doing.
#
# The sandbox sets a TARGET gain (and pitch) for every loop layer each
# physics tick from the machine's own state - engine rpm and load, each
# hydraulic service's command, the pressure gauge, track and wheel speed,
# the ground under them, the cut at the bucket - and fires one-shots on
# real events (contact, dump, hitch, tip). This node only smooths those
# targets into fades, so a layer never clicks in or out, and keeps a player
# running only while its layer is audible.
#
# The mixing itself is plain state: gains, pitches and the list of one-shots
# fired are kept whether or not there is a sound card, which is how
# machine_sound_pack_smoke checks the mapping headless. Players are made
# only when there is somewhere to send them.
extends Node3D

const PACK_DIR := "res://landworks/assets/audio/machine/"
# Where else clips are looked for, and as what: the XC90's own sounds are
# synthesised WAVs (assets/audio/car/make_car_sounds.py).
const CLIP_DIRS := [PACK_DIR, "res://landworks/assets/audio/car/"]
const CLIP_EXTS := [".ogg", ".wav"]
# The pack's own suggested starting balance (PACK_README.md, Integration).
const GROUP_GAIN := {"engine": 0.8, "hydraulic": 0.35, "track": 0.35,
	"tyre": 0.35, "hst": 0.30, "surface": 0.25, "scrape": 0.45,
	"auger": 0.45, "impact": 0.65, "trailer": 0.30, "beep": 0.30}
# Engine band centres, from the pack's manifest.
const ENGINE_BANDS := {
	"excavator": [["idle", 850.0], ["low", 1250.0], ["mid", 1750.0], ["high", 2200.0]],
	"tractor": [["idle", 900.0], ["low", 1300.0], ["mid", 1900.0], ["high", 2500.0]],
	"car": [["idle", 850.0], ["low", 1800.0], ["mid", 3000.0], ["high", 4600.0]]}
const LOAD_RPM := {"excavator": 2000.0, "tractor": 2250.0, "car": 3000.0}
# How far a band is pitched toward the rpm. The pack's diesels keep to its
# README's 0.90-1.12; the car's bands are synthesised clean, an octave and
# more apart over 800-6200 rpm, and stretch further.
const BAND_PITCH := {"car": Vector2(0.70, 1.45)}
# The README's 150-350 ms crossfade, as a time constant.
const FADE_S := 0.09
# Below this a layer is silent and its player is stopped.
const SILENT := 0.002

var machine := "excavator"
var volume_db := 0.0
# The engine speed and load last mixed, as machine_audio.gd exposes them
# (site_fx_smoke reads the auto-idle from here).
var rpm := 0.0
var engine_load := 0.0
# Every loop layer by clip id: where the smoothing is heading, where it is.
var targets := {}
var gains := {}
var pitches := {}
# One-shots fired, most recent last (kept short), for tests and the HUD.
var fired: Array[String] = []
var fire_count := 0
# Where each family of sound comes from. A prefix of the clip id after the
# machine name ("track_", "bucket_") to a node; anything unlisted plays here.
var anchors := {}

var _audible := false
var _players := {}
var _streams := {}
var _rng := RandomNumberGenerator.new()
# How badly the engine runs, 0..1 (set from its damage): it misfires - the
# note drops out for a few hundredths of a second, more often the rougher it
# is and the faster it turns - and the pitch hunts.
var rough := 0.0
var _miss_left := 0.0
var _hunt := 0.0

func _ready() -> void:
	_rng.seed = hash(name)
	# No speaker, no players: headless runs use the dummy driver, and a
	# smoke test never needs to hear it.
	_audible = DisplayServer.get_name() != "headless" and AudioServer.get_output_device() != ""

# The full clip id for a layer of this machine ("engine_idle_loop" ->
# "excavator_engine_idle_loop"); "common_" ids are shared.
func clip(layer: String) -> String:
	# A layer already named for a machine is taken as it is: the car borrows
	# the tractor's tyre-on-dirt loops, and every machine the car's crash.
	for prefix in ["common_", "tractor_", "excavator_", "car_"]:
		if layer.begins_with(prefix):
			return layer
	return machine + "_" + layer

func has_clip(id: String) -> bool:
	return _path(id) != ""

func _path(id: String) -> String:
	for dir in CLIP_DIRS:
		for ext in CLIP_EXTS:
			if ResourceLoader.exists(dir + id + ext):
				return dir + id + ext
	return ""

func _group(id: String) -> String:
	for key in ["engine", "hydraulic", "track_travel", "track_turn", "tyre_roll",
			"tyre_squeal", "hst", "scrape", "auger", "trailer", "beep"]:
		if id.find(key) >= 0:
			return {"track_travel": "track", "track_turn": "track",
				"tyre_roll": "tyre", "tyre_squeal": "tyre"}.get(key, key)
	if id.find("track_") >= 0 or id.find("tyre_") >= 0:
		return "surface"
	return "impact"

# Set where a loop layer should be heading this tick. gain is 0..1 of the
# layer's own share (GROUP_GAIN); unset layers fade to silence.
func set_layer(layer: String, gain: float, pitch: float = 1.0) -> void:
	var id := clip(layer)
	targets[id] = clampf(gain, 0.0, 1.0) * float(GROUP_GAIN[_group(id)])
	pitches[id] = clampf(pitch, 0.5, 2.2)

# The engine: equal-power crossfade between the two bands either side of
# the rpm, each pitched toward it within the README's 0.90-1.12, and the
# load band faded in under work.
func set_engine(rpm_now: float, load_now: float) -> void:
	rpm = rpm_now
	engine_load = clampf(load_now, 0.0, 1.0)
	var bands: Array = ENGINE_BANDS[machine]
	var below := 0
	for i in bands.size():
		if rpm >= float(bands[i][1]):
			below = i
	var above := mini(below + 1, bands.size() - 1)
	var t := 0.0
	if above != below:
		t = clampf((rpm - float(bands[below][1])) / (float(bands[above][1]) - float(bands[below][1])), 0.0, 1.0)
	var quiet := 1.0 - 0.45 * engine_load
	if _miss_left > 0.0:
		quiet *= 0.22
	var hunting := 1.0 + rough * 0.035 * sin(_hunt * 6.1) * sin(_hunt * 2.3)
	var reach: Vector2 = BAND_PITCH.get(machine, Vector2(0.90, 1.12))
	for i in bands.size():
		var weight := 0.0
		if i == below:
			weight = cos(t * PI * 0.5) if above != below else 1.0
		elif i == above:
			weight = sin(t * PI * 0.5)
		set_layer("engine_%s_loop" % bands[i][0], weight * quiet,
			clampf(rpm / float(bands[i][1]), reach.x, reach.y) * hunting)
	set_layer("engine_load_loop", engine_load * (0.3 if _miss_left > 0.0 else 1.0),
		clampf(rpm / float(LOAD_RPM[machine]), reach.x, reach.y) * hunting)

# A one-shot. Takes a base name and picks among its numbered variants
# ("bucket_soil_dump" -> _01 or _02), as the README asks for variety.
func fire(layer: String, gain: float = 1.0, at: Variant = null) -> void:
	var base := clip(layer)
	var choices: Array[String] = []
	if has_clip(base):
		choices.append(base)
	for n in range(1, 4):
		var variant := "%s_%02d" % [base, n]
		if has_clip(variant):
			choices.append(variant)
	if choices.is_empty():
		return
	var id: String = choices[_rng.randi() % choices.size()]
	fired.append(id)
	fire_count += 1
	if fired.size() > 32:
		fired.pop_front()
	if not _audible:
		return
	var player := AudioStreamPlayer3D.new()
	player.stream = _stream(id, false)
	player.unit_size = 9.0
	player.max_db = 3.0
	player.volume_db = volume_db + linear_to_db(maxf(0.0001,
		clampf(gain, 0.0, 1.5) * float(GROUP_GAIN["impact"])))
	player.pitch_scale = _rng.randf_range(0.94, 1.06)
	_parent_for(id).add_child(player)
	if at is Vector3:
		player.global_position = at
	player.finished.connect(player.queue_free)
	player.play()

func _parent_for(id: String) -> Node:
	var layer := id.trim_prefix(machine + "_")
	for prefix in anchors:
		if layer.begins_with(prefix) and is_instance_valid(anchors[prefix]):
			return anchors[prefix]
	return self

func _stream(id: String, looped: bool) -> AudioStream:
	if not _streams.has(id):
		var stream = load(_path(id))
		if stream is AudioStreamOggVorbis and looped:
			stream = stream.duplicate()
			stream.loop = true
		elif stream is AudioStreamWAV and looped:
			# The WAVs' import settings are not kept in the repository, so the
			# loop is set here: the whole clip, which is how they are made.
			stream = stream.duplicate()
			stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			stream.loop_begin = 0
			stream.loop_end = int(stream.get_length() * float(stream.mix_rate))
		_streams[id] = stream
	return _streams[id]

# Smooth every layer toward its target and keep the players in step. Layers
# not set since the last step fade out.
func step(delta: float) -> void:
	_hunt += delta
	_miss_left = maxf(_miss_left - delta, 0.0)
	if rough > 0.05 and _miss_left <= 0.0 and rpm > 0.0:
		# Firing strokes a second, times the share that miss.
		var misses := rpm / 60.0 * 0.5 * 0.06 * rough * rough * 4.0
		if _rng.randf() < misses * delta:
			_miss_left = _rng.randf_range(0.04, 0.09)
	var fade := FADE_S * (0.25 if rough > 0.05 else 1.0)
	var k := 1.0 - exp(-maxf(delta, 0.0) / fade)
	var ids := gains.keys()
	for id in targets:
		if not gains.has(id):
			gains[id] = 0.0
			ids.append(id)
	for id in ids:
		var goal: float = float(targets.get(id, 0.0))
		gains[id] = float(gains[id]) + (goal - float(gains[id])) * k
		if _audible:
			_drive_player(id, float(gains[id]))
	targets.clear()

func _drive_player(id: String, gain: float) -> void:
	var player: AudioStreamPlayer3D = _players.get(id)
	if gain < SILENT:
		if player != null and player.playing:
			player.stop()
		return
	if player == null:
		player = AudioStreamPlayer3D.new()
		player.name = id
		player.stream = _stream(id, true)
		player.unit_size = 9.0
		player.max_db = 3.0
		player.attenuation_filter_cutoff_hz = 8000.0
		_parent_for(id).add_child(player)
		_players[id] = player
	player.volume_db = volume_db + linear_to_db(gain)
	player.pitch_scale = float(pitches.get(id, 1.0))
	if not player.playing:
		# Start each loop somewhere different so two machines, or a layer
		# that comes and goes, never phase against themselves.
		player.play(_rng.randf() * 4.0)

func level(layer: String) -> float:
	return float(gains.get(clip(layer), 0.0))

func _exit_tree() -> void:
	for id in _players:
		var player: AudioStreamPlayer3D = _players[id]
		if is_instance_valid(player):
			player.stop()
