# Pictures of the mowing job in the real sandbox, windowed, and what the
# long grass costs a frame. Picks the job, drives over the deck, mows a
# pass, and saves views of the tractor, the deck, the cut strip and the
# discharge; then times frames looking over the paddock with the long grass
# drawn and hidden.
#
#   Godot --path . --script res://landworks/scripts/mowing_snapshot.gd -- --output-dir=<dir>
extends SceneTree

const SANDBOX = preload("res://landworks/scenes/sandbox_world.tscn")
const GRADING = preload("res://landworks/scripts/grading_jobs.gd")

var out := "user://mowing_snapshot"
var shot: Camera3D

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output-dir="):
			out = arg.trim_prefix("--output-dir=")
	DirAccess.make_dir_recursive_absolute(out)
	var sandbox := SANDBOX.instantiate()
	root.add_child.call_deferred(sandbox)
	call_deferred("_run", sandbox)

func _save(name: String) -> void:
	await process_frame
	await process_frame
	var image := root.get_viewport().get_texture().get_image()
	image.save_png(out.path_join(name + ".png"))
	print("MOWING_SNAPSHOT ", name)

func _look(from: Vector3, at: Vector3, fov := 50.0) -> void:
	shot.global_position = from
	shot.look_at(at, Vector3.UP)
	shot.fov = fov
	shot.current = true

func _frames(seconds: float) -> float:
	var start := Time.get_ticks_usec()
	var frames := 0
	while Time.get_ticks_usec() - start < int(seconds * 1e6):
		await process_frame
		frames += 1
	return (Time.get_ticks_usec() - start) / 1000.0 / maxf(frames, 1)

func _run(sandbox: Node3D) -> void:
	for n in 10:
		await process_frame
	shot = Camera3D.new()
	sandbox.add_child(shot)
	var tractor: RigidBody3D = sandbox.tractor
	var deck: Node3D = sandbox.mower
	sandbox._pick_job(GRADING.JOBS.size())
	for n in 60:
		await physics_frame
	var t := tractor.global_position
	_look(t + Vector3(-3.0, 2.2, 4.5), t + Vector3(2.0, 0.3, 0.0))
	await _save("01_start_tractor_and_deck")
	# Frame cost over the paddock: grass drawn, then hidden.
	_look(Vector3(-24.0, 6.0, 47.0), Vector3(-2.0, 0.0, 62.0), 58.0)
	await _frames(1.0)
	var with_grass := await _frames(4.0)
	sandbox.long_grass.visible = false
	await _frames(1.0)
	var without := await _frames(4.0)
	sandbox.long_grass.visible = true
	print("MOWING_FRAME_MS with_grass=%.2f without=%.2f cost=%.2f" % [with_grass, without, with_grass - without])
	await _save("02_paddock_long_grass")
	tractor.benchmark_enabled = true
	tractor.benchmark_throttle = 0.30
	var waited := 0.0
	while not deck.mounted and waited < 12.0:
		await physics_frame
		waited += 1.0 / 120.0
	tractor.benchmark_throttle = 0.0
	for n in 60:
		await physics_frame
	t = tractor.global_position
	_look(t + Vector3(1.5, 1.0, 3.2), t + Vector3(0.0, 0.1, 0.0), 45.0)
	await _save("03_deck_mounted")
	deck.toggle_pto()
	tractor.benchmark_throttle = 0.35
	waited = 0.0
	while tractor.global_position.x < -3.0 and waited < 30.0:
		await physics_frame
		waited += 1.0 / 120.0
	t = tractor.global_position
	_look(t + Vector3(4.0, 2.0, 5.0), t + Vector3(-1.0, 0.2, 0.5), 50.0)
	await _save("04_mowing_discharge")
	_look(t + Vector3(-1.5, 1.6, -3.5), t + Vector3(0.0, 0.3, 0.0), 50.0)
	await _save("05_mowing_front")
	while tractor.global_position.x < 4.0 and waited < 40.0:
		await physics_frame
		waited += 1.0 / 120.0
	tractor.benchmark_throttle = 0.0
	tractor.benchmark_brake = 1.0
	for n in 120:
		await physics_frame
	_look(Vector3(-20.0, 5.0, 52.0), Vector3(-6.0, 0.0, 59.0), 50.0)
	await _save("06_cut_strip")
	# The seat view.
	sandbox.tractor_seat = true
	sandbox._select_machine(0)
	shot.current = false
	sandbox.camera.current = true
	for n in 30:
		await process_frame
	await _save("07_seat_view")
	print("MOWING_SNAPSHOT_DONE mown=", sandbox.long_grass.mown_cells)
	quit(0)
