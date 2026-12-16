# The weather: fine, rain, or a storm, and everything that follows from it.
#
# Cloud comes over first and the light goes flat and cool; the rain follows
# it. The ground darkens as it wets, the water (water.gd) takes the rain and
# the creek rises with the wet spell, and out in the country the river comes
# up too. A storm brings lightning and thunder. When it clears the cloud
# goes first, the ground dries over a few minutes and the creek falls back
# over longer.
#
# F11 steps fine -> rain -> storm -> fine. Left alone it changes by itself
# now and then; F11 holds the choice for a good while before it does.
extends Node3D

const FINE := 0
const RAIN := 1
const STORM := 2
const NAMES := ["Fine", "Rain", "Storm"]
const RAIN_AT := [0.0, 0.5, 1.0]
const MIX_RATE := 22050.0

var env: Environment
var sun: DirectionalLight3D
var sky_material: ShaderMaterial
var soil_material: ShaderMaterial
var water: Node3D
var countryside: Node3D
var camera: Camera3D
var earth: Node3D

var state := FINE
var cloud := 0.0
var rain := 0.0
var wet := 0.0
var wet_spell := 0.0
# The river, slower again: a big river peaks well after the rain on its
# catchment, so it climbs over about four minutes of storm and takes a
# quarter of an hour to go down. In flood it stands up to the world's edges,
# and the creek can no longer get away into it.
var river_flood := 0.0
const RIVER_RISE_S := 240.0
const RIVER_FALL_S := 900.0
# Below this the river is down in its own channel, under the creek's mouth.
const RIVER_REACHES := 0.3
var auto := true
var _next_change_s := 0.0
var _flash := 0.0
var _flash_clock := 0.0
var _thunder_in := -1.0
var _thunder := 0.0
var _base := {}
var rng := RandomNumberGenerator.new()

var streaks: GPUParticles3D
var splashes: GPUParticles3D
var player: AudioStreamPlayer
var playback: AudioStreamGeneratorPlayback
var _noise := 22222
var _low := 0.0
var _low2 := 0.0
var _rumble := 0.0

func _ready() -> void:
	rng.seed = 7341
	_next_change_s = rng.randf_range(240.0, 480.0)
	if env != null:
		_base = {"sun": sun.light_energy if sun != null else 1.0,
			"ambient": env.ambient_light_energy, "ambient_colour": env.ambient_light_color,
			"fog": env.fog_density, "fog_colour": env.fog_light_color,
			"saturation": env.adjustment_saturation, "brightness": env.adjustment_brightness,
			"contrast": env.adjustment_contrast, "glow": env.glow_intensity}
	_build_rain()
	if DisplayServer.get_name() != "headless" and AudioServer.get_output_device() != "":
		player = AudioStreamPlayer.new()
		player.name = "RainSound"
		var stream := AudioStreamGenerator.new()
		stream.mix_rate = MIX_RATE
		stream.buffer_length = 0.15
		player.stream = stream
		player.volume_db = -60.0
		add_child(player)
		player.play()
		playback = player.get_stream_playback()
	apply()

func _exit_tree() -> void:
	set_process(false)
	playback = null
	if player != null:
		player.stop()

func describe() -> String:
	var line: String = NAMES[state]
	if water != null:
		line += "  creek %.2f m3/s" % lerpf(water.CREEK_BASE_M3S, water.CREEK_STORM_M3S, wet_spell)
		if river_flood > RIVER_REACHES:
			line += "  river in flood"
	return line + ("" if auto else "  (held)")

# Step to the next weather; it then holds for a while before it changes by
# itself again.
func cycle() -> void:
	set_state((state + 1) % 3)
	_next_change_s = 600.0

func set_state(next: int) -> void:
	state = next
	print("WEATHER ", NAMES[state])

func _process(delta: float) -> void:
	step(delta)
	if streaks != null and camera != null:
		var at := camera.global_position
		var ahead := -camera.global_transform.basis.z
		ahead.y = 0.0
		streaks.global_position = at + ahead * 8.0 + Vector3(0, 14, 0)
		var ground := at.y - 2.0
		if earth != null and earth.has_position(at):
			ground = earth.surface_height(at)
		elif countryside != null:
			ground = countryside.ground(at.x, at.z)
		splashes.global_position = Vector3(at.x + ahead.x * 6.0, ground + 0.02, at.z + ahead.z * 6.0)
	if playback != null:
		var frames := playback.get_frames_available()
		if frames > 0:
			playback.push_buffer(_synth(frames))

# Everything that moves with time, apart from drawing. Tests call it with
# big steps to make weather happen quickly.
func step(delta: float) -> void:
	if auto:
		_next_change_s -= delta
		if _next_change_s <= 0.0:
			# Mostly fine; showers more often than storms.
			var roll := rng.randf()
			var next := FINE if state != FINE else (RAIN if roll < 0.7 else STORM)
			set_state(next)
			_next_change_s = rng.randf_range(300.0, 600.0) if next == FINE else rng.randf_range(150.0, 300.0)
	var target: float = RAIN_AT[state]
	# Cloud leads, both ways; rain only falls from a sky that is mostly cloud.
	cloud = move_toward(cloud, minf(1.0, target * 1.25), delta / 25.0)
	var falling := target * smoothstep(0.45, 0.9, cloud / minf(1.0, target * 1.25)) if target > 0.0 else 0.0
	rain = move_toward(rain, falling, delta / (8.0 if falling > rain else 5.0))
	wet = move_toward(wet, 1.0, delta * rain / 40.0) if rain > 0.05 else move_toward(wet, 0.0, delta / 240.0)
	wet_spell = move_toward(wet_spell, rain, delta / (90.0 if rain > wet_spell else 600.0))
	river_flood = move_toward(river_flood, rain, delta / (RIVER_RISE_S if rain > river_flood else RIVER_FALL_S))
	# Lightning, in a storm: a flash, and thunder after it as far off as it is.
	if state == STORM and rain > 0.6:
		_flash_clock -= delta
		if _flash_clock <= 0.0:
			_flash_clock = rng.randf_range(9.0, 24.0)
			_flash = 1.0
			_thunder_in = rng.randf_range(0.6, 4.0)
	_flash = maxf(0.0, _flash - delta * 6.0)
	if _thunder_in >= 0.0:
		_thunder_in -= delta
		if _thunder_in < 0.0:
			_thunder = 1.0
	_thunder = maxf(0.0, _thunder - delta / 3.5)
	apply()

func apply() -> void:
	var grey := cloud
	var flash := _flash * (1.0 if rng.randf() > 0.3 else 0.4)
	if env != null and not _base.is_empty():
		env.ambient_light_energy = lerpf(_base["ambient"], 0.78, grey) + flash * 0.8
		env.ambient_light_color = Color(_base["ambient_colour"]).lerp(Color("#a7b0b8"), grey)
		env.fog_density = lerpf(_base["fog"], 0.0075, rain) + 0.0012 * grey
		env.fog_light_color = Color(_base["fog_colour"]).lerp(Color("#8c979e"), grey)
		env.adjustment_saturation = lerpf(_base["saturation"], 0.80, grey)
		env.adjustment_brightness = lerpf(_base["brightness"], 0.80, grey) + flash * 0.5
		env.adjustment_contrast = lerpf(_base["contrast"], 0.97, grey)
		env.glow_intensity = lerpf(_base["glow"], 0.12, grey)
	if sun != null and not _base.is_empty():
		sun.light_energy = lerpf(_base["sun"], 0.22, grey)
		sun.shadow_opacity = lerpf(1.0, 0.25, grey)
	if sky_material != null:
		sky_material.set_shader_parameter("overcast", grey)
		sky_material.set_shader_parameter("flash", flash)
	if soil_material != null:
		soil_material.set_shader_parameter("wetness", wet)
	var daylight := lerpf(1.0, 0.62, grey) + flash * 0.4
	var sky_colour := Color(0.66, 0.76, 0.86).lerp(Color(0.56, 0.60, 0.63), grey)
	for look in _water_looks():
		look.set_shader_parameter("rain", rain)
		look.set_shader_parameter("daylight", daylight)
		look.set_shader_parameter("sky_colour", sky_colour)
	if water != null:
		water.rain = rain
		water.wet_spell = wet_spell
		water.river_stage = -INF
		if countryside != null and river_flood > RIVER_REACHES and countryside.has_method("river_level"):
			water.river_stage = countryside.river_level(river_flood)
	if earth != null:
		earth.wetness = wet
	if countryside != null and countryside.has_method("set_flood"):
		countryside.set_flood(wet_spell, river_flood)
	if streaks != null:
		streaks.emitting = rain > 0.02
		streaks.amount_ratio = clampf(rain, 0.0, 1.0)
		splashes.emitting = rain > 0.05
		splashes.amount_ratio = clampf(rain, 0.0, 1.0)

func _water_looks() -> Array:
	var looks := []
	if water != null and water.water_material != null:
		looks.append(water.water_material)
	if countryside != null:
		looks.append(countryside.water_look())
	return looks

func _build_rain() -> void:
	streaks = GPUParticles3D.new()
	streaks.name = "RainStreaks"
	streaks.amount = 7000
	streaks.lifetime = 1.6
	streaks.local_coords = false
	streaks.emitting = false
	streaks.amount_ratio = 0.0
	streaks.visibility_aabb = AABB(Vector3(-40, -40, -40), Vector3(80, 60, 80))
	var fall := ParticleProcessMaterial.new()
	fall.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	fall.emission_box_extents = Vector3(30, 2, 30)
	fall.direction = Vector3(0.10, -1.0, 0.05)
	fall.spread = 3.0
	fall.initial_velocity_min = 13.0
	fall.initial_velocity_max = 17.0
	fall.gravity = Vector3.ZERO
	fall.particle_flag_align_y = true
	streaks.process_material = fall
	var streak := QuadMesh.new()
	streak.size = Vector2(0.018, 0.75)
	var look := StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	look.billboard_keep_scale = true
	look.albedo_color = Color(0.80, 0.84, 0.88, 0.30)
	look.disable_receive_shadows = true
	streak.material = look
	streaks.draw_pass_1 = streak
	add_child(streaks)
	# Where they land: a short-lived fleck on the ground round the camera.
	splashes = GPUParticles3D.new()
	splashes.name = "RainSplashes"
	splashes.amount = 1600
	splashes.lifetime = 0.35
	splashes.local_coords = false
	splashes.emitting = false
	splashes.amount_ratio = 0.0
	splashes.visibility_aabb = AABB(Vector3(-30, -5, -30), Vector3(60, 10, 60))
	var land := ParticleProcessMaterial.new()
	land.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	land.emission_box_extents = Vector3(22, 0.02, 22)
	land.direction = Vector3.UP
	land.spread = 40.0
	land.initial_velocity_min = 0.5
	land.initial_velocity_max = 1.2
	land.gravity = Vector3(0, -7.0, 0)
	splashes.process_material = land
	var fleck := QuadMesh.new()
	fleck.size = Vector2(0.05, 0.05)
	var fleck_look := StandardMaterial3D.new()
	fleck_look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fleck_look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fleck_look.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fleck_look.albedo_color = Color(0.85, 0.88, 0.90, 0.45)
	fleck.material = fleck_look
	splashes.draw_pass_1 = fleck
	add_child(splashes)

func _random() -> float:
	_noise = (_noise * 1103515245 + 12345) & 0x7fffffff
	return float(_noise) / float(0x7fffffff) * 2.0 - 1.0

# Rain as it sounds: a soft hiss of filtered noise and the patter of single
# drops in it, and thunder as a long low roll.
func _synth(frames: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(frames)
	var hiss := clampf(rain, 0.0, 1.0)
	player.volume_db = linear_to_db(maxf(0.0005, hiss * 0.6 + _thunder * 0.9))
	for n in frames:
		var white := _random()
		_low += (white - _low) * 0.35
		var drop := 0.0
		if _random() > 1.0 - 0.0016 * hiss:
			drop = _random() * 2.5
		_low2 += (white - _low2) * 0.012
		_rumble += (_low2 * 14.0 - _rumble) * 0.02
		var sample := (_low * 0.5 + drop) * hiss + _rumble * _thunder * 0.9
		out[n] = Vector2(sample, sample * 0.96 + _low * 0.04 * hiss)
	return out
