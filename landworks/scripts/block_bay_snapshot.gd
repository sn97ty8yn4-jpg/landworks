# Real renderer frames of the block bay, close up and at playing distance.
#
# The machine previews are framed on the machines and never show the bay at
# all, so a block could be the wrong size, floating, inside out or untextured
# and every existing visual gate would still pass. Run with the GL
# Compatibility renderer under xvfb, like the others.
extends SceneTree

const SCENE = preload("res://landworks/scenes/sandbox_world.tscn")

func _initialize() -> void:
	root.size = Vector2i(1366, 768)
	var sandbox := SCENE.instantiate()
	root.add_child.call_deferred(sandbox)
	call_deferred("_capture", sandbox)

func _capture(sandbox: Node3D) -> void:
	await process_frame
	var output := "user://"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-dir="):
			output = arg.trim_prefix("--preview-dir=")
	if not output.begins_with("user://"):
		DirAccess.make_dir_recursive_absolute(output)

	# Let the bay settle and interlock before photographing it: the wall is
	# dropped in a couple of centimetres clear of the ground and the joints
	# are made by the yard once the blocks come to rest, so a frame taken on
	# the first tick shows a wall that has not been built yet.
	for _n in range(420):
		await physics_frame

	var bay: Node3D = sandbox.block_yard
	if bay == null or bay.blocks.is_empty():
		push_error("No block bay to photograph")
		quit(4)
		return
	print("BLOCK_BAY_SETTLED blocks=", bay.blocks.size(),
		" interlocks=", bay.lock_count())

	var eye := Camera3D.new()
	eye.fov = 48.0
	sandbox.add_child(eye)
	eye.current = true
	var centre: Vector3 = sandbox.BLOCK_BAY + Vector3(0.0, 0.80, 0.0)

	# Close enough to see a stud, then back far enough to see the bay with the
	# machine in shot for scale.
	var views := [
		["landworks_blocks_detail.png", centre + Vector3(1.9, 1.5, 3.4), centre],
		["landworks_blocks.png", centre + Vector3(-5.5, 4.6, 12.0),
			centre + Vector3(-2.0, -0.4, 0.0)],
	]
	for view in views:
		eye.global_position = view[1]
		eye.look_at(view[2], Vector3.UP)
		for _f in range(12):
			await process_frame
		await RenderingServer.frame_post_draw
		var shot := root.get_texture().get_image()
		if shot == null or shot.get_width() < 1000:
			push_error("Invalid rendered screenshot — no GL context")
			quit(2)
			return
		var target: String = output.path_join(String(view[0]))
		if shot.save_png(target) != OK:
			push_error("Unable to write rendered preview: " + target)
			quit(3)
			return
		print("RENDERED_FRAME_OK ", target, " ", shot.get_width(), "x",
			shot.get_height())
	quit(0)
