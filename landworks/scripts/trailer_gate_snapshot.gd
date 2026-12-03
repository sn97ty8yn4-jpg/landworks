# The trailer tailgate, shut and open.
#
# It is a new body on a pin at the back of the tray, and nothing rendered
# looks at the trailer at all - the machine previews are framed on the
# machines and the site frame is too far away to see a 340 mm panel. A gate
# hung backwards, binding on the side walls, or sunk into the tray floor all
# pass a headless check that only reads the hinge angle.
#
# Run with the GL Compatibility renderer under xvfb, like the other frames.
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
	for _settle in range(300):
		await physics_frame

	var trailer = sandbox.trailer
	if not is_instance_valid(trailer.tailgate):
		push_error("There is no tailgate to photograph")
		quit(4)
		return

	# Behind and a little above the back of the trailer, which is the only
	# place the gate can be seen from.
	var eye := Camera3D.new()
	eye.fov = 42.0
	sandbox.add_child(eye)
	eye.current = true
	var back: Vector3 = trailer.tray.to_global(Vector3(0.0, 0.2, 0.3))

	# Put a load in so the gate has something behind it.
	var inside: Vector3 = trailer.tray.to_global(Vector3(0.0, 0.30, -1.0))
	for _cut in range(90):
		sandbox.earth.cut_sweep(Vector3(-2.8, 0.34, -21.4),
			Vector3(-2.4, 0.34, -21.4), 0.76, 0.24)
	for _pour in range(120):
		sandbox.earth.release_soil(inside, Vector3.DOWN, 0.004, "clay")
		await physics_frame
	for _rest in range(180):
		await physics_frame

	eye.global_position = back + Vector3(2.6, 1.5, 2.9)
	eye.look_at(back, Vector3.UP)
	for _f in range(10):
		await process_frame
	print("TRAILER_FRAME shut_deg=%.2f" % rad_to_deg(trailer.tailgate_open_rad()))
	if not await _frame(output, "landworks_tailgate_shut.png"):
		quit(2)
		return

	# Raise the bin until the gate is well open, then photograph it mid-tip.
	var widest := 0.0
	for _tip in range(900):
		trailer.command_tip(1.0, 1.0 / 120.0)
		await physics_frame
		widest = maxf(widest, trailer.tailgate_open_rad())
		if trailer.tailgate_open_rad() > deg_to_rad(30.0):
			break
	back = trailer.tray.to_global(Vector3(0.0, 0.2, 0.3))
	eye.global_position = back + Vector3(2.6, 1.3, 2.9)
	eye.look_at(back + Vector3(0.0, -0.3, 0.0), Vector3.UP)
	for _f in range(6):
		await process_frame
	print("TRAILER_FRAME open_deg=%.2f tip_rad=%.2f"
		% [rad_to_deg(trailer.tailgate_open_rad()), trailer.tip_angle_rad()])
	if not await _frame(output, "landworks_tailgate_open.png"):
		quit(2)
		return
	quit(0)
