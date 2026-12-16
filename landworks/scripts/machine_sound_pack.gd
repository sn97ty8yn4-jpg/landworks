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
# The pack's own suggested starting balance (PACK_README.md, Integration).
const GROUP_GAIN := {"engine": 0.8, "hydraulic": 0.35, "track": 0.35,
	"tyre": 0.35, "hst": 0.30, "surface": 0.25, "scrape": 0.45,
	"auger": 0.45, "impact": 0.65, "trailer": 0.30, "beep": 0.30}
# Engine band centres, from the pack's manifest.
const ENGINE_BANDS := {
	"excavator": [["idle", 850.0], ["low", 1250.0], ["mid", 1750.0], ["high", 2200.0]],
	"tractor": [["idle", 900.0], ["low", 1300.0], ["mid", 1900.0], ["high", 2500.0]]}
const LOAD_RPM := {"excavator": 2000.0, "tractor": 2250.0}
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

func _ready() -> void:
	_rng.seed = hash(name)
	# No speaker, no players: headless runs use the dummy driver, and a
	# smoke test never needs to hear it.
	_audible = DisplayServer.get_name() != "headless" and AudioServer.get_output_device() != ""

# The full clip id for a layer of this machine ("engine_idle_loop" ->
# "excavator_engine_idle_loop"); "common_" ids are shared.
func clip(layer: String) -> String:
	return layer if layer.begins_with("common_") else machine + "_" + layer

func has_clip(id: String) -> bool:
	return ResourceLoader.exists(PACK_DIR + id + ".ogg")

func _group(id: String) -> String:
	for key in ["engine", "hydraulic", "track_travel", "track_turn", "tyre_roll",
			"hst", "scrape", "auger", "trailer", "beep"]:
		if id.find(key) >= 0:
			return {"track_travel": "track", "track_turn": "track",
				"tyre_roll": "tyre"}.get(key, key)
	if id.find("track_") >= 0 or id.find("tyre_") >= 0:
		return "surface"
	return "impact"

# Set where a loop layer should be heading this tick. gain is 0..1 of the
# layer's own share (GROUP_GAIN); unset layers fade to silence.
func set_layer(layer: String, gain: float, pitch: float = 1.0) -> void:
	var id := clip(layer)
	targets[id] = clampf(gain, 0.0, 1.0) * float(GROUP_GAIN[_group(id)])
	pitches[id] = clampf(pitch, 0.5, 2.0)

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
	for i in bands.size():
		var weight := 0.0
		if i == below:
			weight = cos(t * PI * 0.5) if above != below else 1.0
		elif i == above:
			weight = sin(t * PI * 0.5)
		set_layer("engine_%s_loop" % bands[i][0], weight * quiet,
			clampf(rpm / float(bands[i][1]), 0.90, 1.12))
	set_layer("engine_load_loop", engine_load,
		clampf(rpm / float(LOAD_RPM[machine]), 0.90, 1.12))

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
		var stream = load(PACK_DIR + id + ".ogg")
		if stream is AudioStreamOggVorbis and looped:
			stream = stream.duplicate()
			stream.loop = true
		_streams[id] = stream
	return _streams[id]

# Smooth every layer toward its target and keep the players in step. Layers
# not set since the last step fade out.
func step(delta: float) -> void:
	var k := 1.0 - exp(-maxf(delta, 0.0) / FADE_S)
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
