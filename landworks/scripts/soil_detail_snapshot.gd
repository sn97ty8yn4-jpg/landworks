# The soil, close up: a loaded bucket and a discharge in flight.
#
# Both were changed without anything ever looking at them. The bucket load was
# a flat-coloured box and the discharge a stream of identical smooth spheres,
# and neither appears in any existing frame - the machine previews are framed
# on the machine with an empty bucket, and the site frame is too far away to
# see either.
#
# So this digs. It drives the bucket into a bank until it has a load, lifts
# and photographs it, then turns the bucket over and photographs the stream
# coming out. A frame of an empty bucket would prove nothing about either.
extends SceneTree

const SCENE = preload("res://landworks/scenes/sandbox_world.tscn")

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	var sandbox := SCENE.instantiate()
	root.add_child.call_deferred(sandbox)
	call_deferred("_capture", sandbox)

func _frame(output: String, name: String) -> bool:
	await RenderingServer.frame_post_draw
	var shot := root.get_texture().get_image()
	if shot == null or shot.get_width() < 1000:
		push_error("Invalid rendered screenshot — no GL context")
		return false
	var target: String = output.path_join(name)
	if shot.save_png(target) != OK:
		push_error("Unable to write rendered preview: " + target)
		return false
	print("RENDERED_FRAME_OK ", target, " ", shot.get_width(), "x",
		shot.get_height())
	return true

func _capture(sandbox: Node3D) -> void:
	await process_frame
	var output := "user://"
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--preview-dir="):
			output = argument.trim_prefix("--preview-dir=")
	if not output.begins_with("user://"):
		DirAccess.make_dir_recursive_absolute(output)

	var digger = sandbox.digger
	for _settle in range(240):
		await physics_frame

	# Cut until there is a load. The pose is the same working cycle the frame
	# profiler drives: drop the boom, draw the arm through the bank, close the
	# bucket on what it has.
	var ticks := 0
	while sandbox.soil_bucket_m3 < 0.12 and ticks < 1800:
		var phase: float = fmod(float(ticks) / 120.0, 3.2)
		if phase < 1.6:
			digger.target_angles["boom"] = -0.62
			digger.target_angles["arm"] = -1.95
			digger.target_angles["bucket"] = -1.35
		else:
			digger.target_angles["bucket"] = -1.58
			digger.target_angles["arm"] = -1.15
			digger.target_angles["boom"] = 0.30
		await physics_frame
		ticks += 1
	print("SOIL_DETAIL load_m3=", sandbox.soil_bucket_m3,
		" material=", sandbox.soil_bucket_material, " ticks=", ticks)
	if sandbox.soil_bucket_m3 < 0.02:
		push_error("Dug nothing, so there is no load to photograph")
		quit(4)
		return

	# Lift it clear and look into the bucket from in front and above, which is
	# the only angle a heaped load reads from.
	# Right up and drawn in, and held there.
	#
	# A short lift left the bucket still in the bank - it kept cutting all the
	# way through it, which is why the load reads 0.24 m3 by the time it gets
	# here - and soil released from a tooth that is underground is deposited
	# on the tick it is created. A full bucket poured out with not one parcel
	# ever visible.
	for _lift in range(420):
		digger.target_angles["boom"] = 0.70
		digger.target_angles["arm"] = -1.25
		digger.target_angles["bucket"] = -1.58
		await physics_frame
	var eye := Camera3D.new()
	eye.fov = 36.0
	sandbox.add_child(eye)
	eye.current = true
	var tip: Vector3 = digger.bucket.global_position
	eye.global_position = tip + Vector3(1.5, 1.25, 2.3)
	eye.look_at(tip, Vector3.UP)
	for _f in range(10):
		await process_frame
	if not await _frame(output, "landworks_bucket_load.png"):
		quit(2)
		return

	# Turn it over. Soil tips out when the bucket does - there is no dump
	# button - so this is the real discharge, caught in flight.
	# All the way over, to the top of the bucket's band. Soil tips out when
	# the bucket does - there is no dump button - and at 0.60 the opening was
	# only just past the threshold, so whether anything poured at all varied
	# between runs with the pose the dig happened to finish in.
	print("SOIL_DETAIL before_tip load_m3=", sandbox.soil_bucket_m3,
		" bucket_angle=", digger._joint_angle("bucket"))
	var spilling := 0
	for _tip in range(700):
		digger.target_angles["bucket"] = 0.72
		await physics_frame
		spilling = maxi(spilling, sandbox.earth.mobile.size())
		if sandbox.earth.mobile.size() > 25:
			break
	if spilling == 0:
		push_error(("No parcel was ever in flight: load_m3=%.4f angle=%.3f"
			+ " spill_events=%d peak_particles=%d deposited_m3=%.4f")
			% [sandbox.soil_bucket_m3, digger._joint_angle("bucket"),
			sandbox.earth.spill_events, sandbox.earth.peak_particles,
			sandbox.earth.deposited_total_m3])
		quit(5)
		return
	eye.global_position = tip + Vector3(1.2, 0.35, 1.9)
	eye.look_at(tip + Vector3(0.0, -0.9, 0.0), Vector3.UP)
	for _f in range(3):
		await process_frame
	print("SOIL_DETAIL parcels_in_flight=", sandbox.earth.mobile.size(),
		" peak=", spilling)
	if not await _frame(output, "landworks_discharge.png"):
		quit(2)
		return
	quit(0)
