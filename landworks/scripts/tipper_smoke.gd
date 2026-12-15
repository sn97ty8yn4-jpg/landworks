# The rollover tipper as a working trailer (rollover_trailer.gd): it stands
# parked on its stand, the tractor's ball takes its ring, it tows, it holds
# what is tipped into its bin, its bin rolls rearward to 90 degrees and
# empties behind it, and nothing is made or lost on the way.
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")
const BATCH = preload("res://landworks/scripts/soil/material_batch.gd")

var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value:
		failures.append(reason)
		push_error(reason)

func _initialize() -> void:
	call_deferred("_run")

func frames(count: int) -> void:
	for _n in count:
		await physics_frame

func tilt_deg(body: Node3D) -> float:
	return rad_to_deg(acos(clampf(body.global_basis.y.dot(Vector3.UP), -1.0, 1.0)))

func _run() -> void:
	MEMORY.forget()
	var world = WORLD.instantiate()
	root.add_child(world)
	await frames(360)
	var tipper = world.tipper
	check(tipper != null, "There is no rollover tipper")
	if tipper == null:
		_finish()
		return
	var earth = world.earth
	var parked_at: Vector3 = tipper.global_position
	# --- 1. parked ---
	print("TIPPER parked tilt=%.1f jockey=%s hitched=%s tip=%.3f" % [tilt_deg(tipper), tipper.jockey_contact, tipper.hitched, tipper.tip_angle_rad()])
	check(not tipper.hitched and tipper.jockey_contact, "The parked tipper is not on its stand")
	check(tilt_deg(tipper) < 8.0, "The parked tipper nosed over: %.1f deg" % tilt_deg(tipper))
	check(absf(tipper.tip_angle_rad()) < 0.06, "The bin does not sit level: %.3f rad" % tipper.tip_angle_rad())

	# --- 2. hitched: the tractor backed up to it ---
	var hitch = world.hitch_coupler
	hitch.release()
	var tractor: RigidBody3D = world.tractor
	var ring: Vector3 = tipper.to_global(tipper.hitch_point)
	var ride: float = tractor.global_position.y - earth.surface_height(tractor.global_position)
	var turn := Basis(Vector3.UP, tipper.global_rotation.y)
	var ball_offset: Vector3 = turn * world.TRACTOR_HITCH_LOCAL
	var place := ring - ball_offset
	place.y = earth.surface_height(place) + ride + 0.05
	tractor.global_transform = Transform3D(turn, place)
	tractor.linear_velocity = Vector3.ZERO
	tractor.angular_velocity = Vector3.ZERO
	await frames(2)
	hitch.armed = true
	await frames(120)
	check(hitch.is_coupled() and hitch.partner == tipper, "The ball did not take the tipper's ring")
	check(tipper.hitched and not world.trailer.hitched, "The hitch flags the wrong trailer")
	check(world._towed() == tipper, "N/B would not work the tipper")
	# --- 3. towed ---
	var start: Vector3 = tipper.global_position
	tractor.benchmark_enabled = true
	tractor.benchmark_throttle = 0.6
	tractor.benchmark_steer = 0.0
	await frames(120 * 6)
	tractor.benchmark_throttle = 0.0
	await frames(240)
	var towed: float = Vector2(tipper.global_position.x - start.x, tipper.global_position.z - start.z).length()
	print("TIPPER towed_m=%.2f coupled=%s tilt=%.1f" % [towed, hitch.is_coupled(), tilt_deg(tipper)])
	check(towed > 3.0, "The tipper did not follow the tractor: %.2f m" % towed)
	check(hitch.is_coupled(), "The tipper came off the ball under tow")
	check(tilt_deg(tipper) < 10.0, "The towed tipper rolled %.1f deg" % tilt_deg(tipper))

	# --- 4. loaded: soil dropped in from above the bin ---
	var load := 0.7
	earth.bucket_inventory.absorb(BATCH.bank("clay", load))
	var before: Dictionary = earth.mass_totals()
	var over: Vector3 = tipper.tray.to_global(Vector3(0, 0.9, -0.1))
	# Poured in as the bucket would, a parcel budget at a time.
	for _k in 40:
		if earth.bucket_inventory.volume() < 0.0005:
			break
		earth.release_soil(over, Vector3.DOWN, earth.bucket_inventory.volume())
		await frames(30)
	await frames(240)
	var held: float = earth.container_volume_m3(world.tipper_bin)
	print("TIPPER held_m3=%.3f of %.2f shown=%s" % [held, load, tipper._fill.visible])
	check(held > load * 0.9, "The bin did not catch what was tipped in: %.3f of %.2f m3" % [held, load])
	check(tipper._fill.visible, "The load is not drawn in the bin")

	# --- 5. rolled: rearward to 90 degrees, and it empties behind ---
	var behind: Vector3 = tipper.to_global(Vector3(0, 0, 1.6))
	var ground_before: float = earth.surface_height(behind)
	var lip_before: float = tipper.tray.to_global(Vector3(0, 0.40, 1.10)).y
	var front_before: float = tipper.tray.to_global(Vector3(0, -0.40, -0.55)).y
	var most := 0.0
	for _n in 120 * 8:
		world._towed().command_tip(1.0, 1.0 / 120.0)
		await physics_frame
		most = maxf(most, tipper.tip_angle_rad())
	await frames(120 * 3)
	var front_after: float = tipper.tray.to_global(Vector3(0, -0.40, -0.55)).y
	var lip_after: float = tipper.tray.to_global(Vector3(0, 0.40, 1.10)).y
	var left: float = earth.container_volume_m3(world.tipper_bin)
	var ground_after: float = earth.surface_height(behind)
	print("TIPPER roll_deg=%.1f front_rise=%.2f lip_drop=%.2f left_m3=%.3f heap_m=%.3f lip_y=%.2f" % [
		rad_to_deg(most), front_after - front_before, lip_before - lip_after, left, ground_after - ground_before,
		lip_after - earth.surface_height(tipper.tray.to_global(Vector3(0, 0.40, 1.10)))])
	check(most > deg_to_rad(84.0), "The bin did not roll over: %.1f deg" % rad_to_deg(most))
	check(front_after - front_before > 0.5, "The bin did not roll rearward (front rose %.2f m)" % (front_after - front_before))
	check(left < 0.02, "The bin did not empty: %.3f m3 left" % left)
	check(ground_after - ground_before > 0.03, "Nothing landed behind the tipper: %+.3f m" % (ground_after - ground_before))
	var after: Dictionary = earth.mass_totals()
	var drift := 0.0
	for key in before:
		drift = maxf(drift, absf(float(after.get(key, 0.0)) - float(before[key])))
	check(drift < 1.0, "Tipping made or lost %.2f kg" % drift)
	# --- 6. back down ---
	for _n in 120 * 6:
		world._towed().command_tip(-1.0, 1.0 / 120.0)
		await physics_frame
	check(absf(tipper.tip_angle_rad()) < 0.06, "The bin did not come back down: %.3f rad" % tipper.tip_angle_rad())
	check(hitch.is_coupled() and tilt_deg(tipper) < 10.0, "Tipping upset the outfit")
	print("TIPPER down tip=%.3f drift_kg=%.3f moved_from_park=%.1f" % [tipper.tip_angle_rad(), drift, parked_at.distance_to(tipper.global_position)])
	_finish()

func _finish() -> void:
	MEMORY.forget()
	if failures.is_empty():
		print("TIPPER PASS")
	else:
		print("TIPPER FAIL ", failures)
	quit(0 if failures.is_empty() else 1)
