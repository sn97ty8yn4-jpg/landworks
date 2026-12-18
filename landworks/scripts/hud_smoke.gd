# The HUD (2026-12-18): short by default, the full readout on F12, a round
# map with a compass in the top-right corner, and a bucket gauge that floats
# by whatever holds soil and goes when it is empty.
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")

var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value:
		failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func _frames(n: int) -> void:
	for _i in n:
		await process_frame

func _run() -> void:
	MEMORY.forget()
	var world = WORLD.instantiate()
	root.add_child(world)
	for _i in 120:
		await physics_frame
	await _frames(4)
	var short_lines: int = world.status.text.count("\n") + 1
	check(short_lines <= 2, "The HUD shows %d lines by default: %s" % [short_lines, world.status.text])
	check(world.job_label.text.begins_with("JOB 1/3") and world.job_label.text.count("\n") == 0,
		"The job panel is not one line: '%s'" % world.job_label.text)
	world.hud_details = true
	await _frames(3)
	var long_lines: int = world.status.text.count("\n") + 1
	check(long_lines > short_lines + 2, "F12 shows only %d lines" % long_lines)
	world.hud_details = false
	await _frames(3)
	# The map.
	check(world.minimap != null and world.minimap.visible, "There is no minimap")
	if world.minimap != null:
		check(world.minimap._captures >= 1, "The minimap never photographed the site")
		var cam: Camera3D = world.get_viewport().get_camera_3d()
		var f := -cam.global_basis.z
		var expect := atan2(f.x, -f.z)
		check(absf(angle_difference(world.minimap.heading, expect)) < 0.05,
			"The compass reads %.2f rad, the camera faces %.2f" % [world.minimap.heading, expect])
	# The floating gauge: none while the bucket is empty, one by the bucket
	# with soil in it, gone again when it is tipped out.
	var gauge = world.floating_gauges.get("Bucket")
	check(gauge == null or not gauge.visible, "A gauge floats by an empty bucket")
	world.earth.bucket_inventory.absorb(MaterialBatch.bank("clay", 0.2))
	for _i in 10:
		await physics_frame
	await _frames(3)
	gauge = world.floating_gauges.get("Bucket")
	var shown: bool = gauge != null and gauge.visible
	check(shown, "No gauge floats by a bucket with %.0f L in it" % (world.soil_bucket_m3 * 1000.0))
	if shown:
		var cam: Camera3D = world.get_viewport().get_camera_3d()
		var at: Vector2 = cam.unproject_position(world.digger.bucket.global_position)
		var foot: Vector2 = gauge.position + Vector2(gauge.size.x * 0.5, gauge.size.y)
		check(foot.distance_to(at) < 250.0, "The gauge hangs %.0f px from the bucket" % foot.distance_to(at))
		check(not world.fill_gauges.visible, "The corner gauges are still drawn as well")
	world.earth.bucket_inventory = MaterialBatch.new()
	for _i in 10:
		await physics_frame
	await _frames(3)
	check(gauge == null or not gauge.visible, "The gauge stayed after the bucket was emptied")
	print("HUD short %d lines, F12 %d lines, map captures %d" % [short_lines, long_lines,
		world.minimap._captures if world.minimap != null else 0])
	MEMORY.forget()
	if failures.is_empty():
		print("HUD PASS")
		quit(0)
	else:
		for f in failures:
			push_error("HUD_FAIL " + f)
		print("HUD FAIL ", failures)
		quit(1)
