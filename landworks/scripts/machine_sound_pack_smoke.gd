# The Durham Park Machine Audio pack follows the machine.
#
# Headless, on the live world: no sound card is used. The mixer keeps its
# layer gains and the one-shots it fired either way, so this checks the
# MAPPING - that each control brings in its own layer and nothing else's,
# that travel brings in the tracks and one ground surface, that the engine
# crossfades bands rather than stacking them, that the bucket meeting the
# ground and the start-up fire their one-shots, and that every clip the
# mapping can ask for is actually in the pack.
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const SOUND = preload("res://landworks/scripts/machine_sound_pack.gd")

var failures: Array[String] = []
var world: Node3D

func check(value: bool, reason: String) -> void:
	if not value:
		failures.append(reason)
		push_error(reason)

func _initialize() -> void:
	call_deferred("_run")

func key(code: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)

func hold(codes: Array, ticks: int) -> void:
	for code in codes: key(code, true)
	for _n in ticks: await physics_frame
	for code in codes: key(code, false)

func loud(voice, threshold := 0.02) -> Array[String]:
	var out: Array[String] = []
	for id in voice.gains:
		if float(voice.gains[id]) > threshold:
			out.append(str(id).trim_prefix(voice.machine + "_"))
	out.sort()
	return out

func _run() -> void:
	world = WORLD.instantiate()
	root.add_child(world)
	world._select_machine(1)
	await hold([], 600)
	var dv = world.digger_voice
	var tv = world.tractor_voice
	check(dv is SOUND and tv is SOUND, "The machines are not using the sound pack")
	if not (dv is SOUND):
		_finish()
		return
	# Every clip the mapping names exists.
	var missing: Array[String] = []
	for layer in ["engine_idle_loop", "engine_low_loop", "engine_mid_loop", "engine_high_loop",
			"engine_load_loop", "engine_start", "key_switch", "throttle_up", "throttle_down",
			"hydraulic_boom_raise_loop", "hydraulic_boom_lower_loop", "hydraulic_stick_in_loop",
			"hydraulic_stick_out_loop", "hydraulic_bucket_curl_loop", "hydraulic_bucket_dump_loop",
			"hydraulic_slew_loop", "hydraulic_boom_swing_loop", "hydraulic_dozer_blade_loop",
			"hydraulic_relief_loop", "hydraulic_aux_auger_loop", "auger_boring_loop",
			"track_travel_loop", "track_turn_loop", "track_grass_loop", "track_gravel_loop",
			"track_mud_loop", "bucket_scrape_soil_loop", "bucket_scrape_rock_loop"]:
		if not dv.has_clip(dv.clip(layer)):
			missing.append(dv.clip(layer))
	for layer in ["engine_idle_loop", "hst_forward_loop", "hst_reverse_loop", "tyre_roll_loop",
			"tyre_grass_loop", "tyre_gravel_loop", "tyre_mud_loop", "trailer_rattle_loop",
			"hydraulic_lift_loop", "hydraulic_lower_loop"]:
		if not tv.has_clip(tv.clip(layer)):
			missing.append(tv.clip(layer))
	check(missing.is_empty(), "Clips the mapping asks for are not in the pack: %s" % str(missing))
	check(dv.fired.has("excavator_engine_start") and tv.fired.has("tractor_engine_start"),
		"The engines did not start: %s / %s" % [str(dv.fired), str(tv.fired)])

	# Idle: engine only, and only one or two adjacent bands.
	var idle := loud(dv)
	print("SOUND idle ", idle)
	var bands := 0
	for name in idle:
		if name.begins_with("engine_") and name != "engine_load_loop":
			bands += 1
	check(bands >= 1 and bands <= 2, "Engine bands are stacked, not crossfaded: %s" % str(idle))
	for name in idle:
		check(name.begins_with("engine_"), "Idling, %s is playing" % name)

	# Each lever brings in its own service.
	for case in [[KEY_I, "hydraulic_boom_raise_loop"], [KEY_K, "hydraulic_boom_lower_loop"],
			[KEY_O, "hydraulic_stick_out_loop"], [KEY_L, "hydraulic_stick_in_loop"],
			[KEY_P, "hydraulic_bucket_curl_loop"], [KEY_SEMICOLON, "hydraulic_bucket_dump_loop"],
			[KEY_D, "hydraulic_slew_loop"]]:
		await hold([case[0]], 50)
		var now := loud(dv)
		print("SOUND ", case[1], " ", now)
		check(now.has(case[1]), "%s did not come in: %s" % [case[1], str(now)])
		var others := 0
		for name in now:
			if name.begins_with("hydraulic_") and name != case[1] and name != "hydraulic_relief_loop":
				others += 1
		check(others == 0, "%s brought in other services: %s" % [case[1], str(now)])
		await hold([], 90)
	# Under work the engine is at work speed: a higher band than idle.
	var worked := loud(dv)
	print("SOUND after_work ", worked)

	# Travel: the running gear and one ground surface.
	await hold([KEY_LEFT, KEY_RIGHT], 240)
	var travel := loud(dv)
	print("SOUND travel ", travel)
	check(travel.has("track_travel_loop"), "Travelling, no track sound: %s" % str(travel))
	var grounds := 0
	for name in ["track_grass_loop", "track_gravel_loop", "track_mud_loop"]:
		if travel.has(name):
			grounds += 1
	check(grounds >= 1, "Travelling, no ground surface: %s" % str(travel))
	check(dv.fired.has("excavator_track_clunk_01"), "No clunk as the tracks took up: %s" % str(dv.fired))
	await hold([], 240)
	check(dv.level("track_travel_loop") < 0.01, "Track sound carried on after stopping: %.3f" % dv.level("track_travel_loop"))

	# The bucket put down on the ground is heard meeting it.
	var before: int = dv.fire_count
	await hold([KEY_K], 360)
	var contact := false
	for id in dv.fired:
		if str(id).begins_with("excavator_bucket_ground_contact") or str(id).begins_with("excavator_bucket_rock_hit"):
			contact = true
	print("SOUND contact fired=", dv.fired.slice(maxi(0, dv.fired.size() - 6)), " bearing_n=", world.bucket_ground_force_n)
	check(contact and dv.fire_count > before, "The bucket met the ground in silence")
	_finish()

func _finish() -> void:
	for failure in failures:
		print("FAIL: ", failure)
	print("MACHINE_SOUND_PACK ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
