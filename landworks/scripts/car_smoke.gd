# The XC90 against road-car numbers, on a flat sealed pad with a kicker:
# 0-100 km/h, 100-0 km/h stopping distance, a hard turn at speed that must
# not roll it, and a jump that must leave the ground and land on its wheels
# without tunnelling or flying apart. Plus the ground effects: rubber laid
# where the tyres slide.
#
# Windows are realistic, not tuned to whatever the model happens to do:
# the B5 AWD is quoted at 7.7 s to 100, and a modern SUV on dry tarmac
# stops from 100 in 35-42 m.
extends SceneTree

const CAR = preload("res://landworks/scripts/car.gd")
var failures: Array[String] = []
var car: RigidBody3D

func check(value: bool, reason: String) -> void:
	if not value:
		failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func _ticks(n: int) -> void:
	for _i in range(n):
		await physics_frame

func _place(at: Vector3, yaw := 0.0) -> void:
	car.global_transform = Transform3D(Basis(Vector3.UP, yaw), at)
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	car.benchmark_throttle = 0.0
	car.benchmark_brake = 0.0
	car.benchmark_steer = 0.0
	car.benchmark_handbrake = 0.0
	car.reset_state()
	await _ticks(150)

func _upright() -> float:
	return car.global_transform.basis.y.dot(Vector3.UP)

func _build_ground(world: Node3D) -> void:
	var ground := StaticBody3D.new()
	ground.name = "SealedPad"
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(800, 2, 800)
	shape.shape = box
	shape.position = Vector3(0, -1, 0)
	ground.add_child(shape)
	world.add_child(ground)
	# A kicker on the far side of the pad: 0.7 m up over 4 m (10 degrees),
	# then a sheer drop. The car drives -Z, up the slope and off the top.
	var kicker := StaticBody3D.new()
	kicker.name = "Kicker"
	var wedge := CollisionShape3D.new()
	var hull := ConvexPolygonShape3D.new()
	hull.points = PackedVector3Array([
		Vector3(-3, 0, 0), Vector3(3, 0, 0),
		Vector3(-3, 0, -4), Vector3(3, 0, -4),
		Vector3(-3, 0.7, -4), Vector3(3, 0.7, -4)])
	wedge.shape = hull
	kicker.add_child(wedge)
	kicker.position = Vector3(200, 0, 0)
	world.add_child(kicker)

func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	_build_ground(world)
	car = CAR.new()
	car.name = "XC90"
	car.benchmark_enabled = true
	world.add_child(car)
	await _place(Vector3(0, 0.05, 300))
	var rest_y: float = car.global_position.y
	print("CAR rest height %.3f m, wheels down %d, upright %.3f" % [rest_y, car.wheels_on_ground, _upright()])
	check(car.wheels_on_ground == 4, "car is not standing on four wheels at rest")
	check(absf(rest_y) < 0.04, "car settles %.3f m off its design ride height" % rest_y)
	check(car.body_visual.get_child_count() > 0, "car has no visual")

	# 1. 0-100 km/h, flat out.
	car.benchmark_throttle = 1.0
	var t := 0.0
	var gear_at_100 := 0
	while car.speed_kmh < 100.0 and t < 20.0:
		await physics_frame
		t += 1.0 / 120.0
	gear_at_100 = car.gear
	print("CAR 0-100 km/h %.2f s (gear %d, %.0f rpm)" % [t, gear_at_100, car.engine_rpm])
	check(t >= 6.5 and t <= 9.0, "0-100 km/h took %.2f s, outside 6.5-9.0 s" % t)

	# 2. 100-0 km/h, full brake from exactly 100.
	var start: Vector3 = car.global_position
	car.benchmark_throttle = 0.0
	car.benchmark_brake = 1.0
	var stop_t := 0.0
	while car.linear_velocity.length() > 0.15 and stop_t < 10.0:
		await physics_frame
		stop_t += 1.0 / 120.0
	var stop_m := Vector2(car.global_position.x - start.x, car.global_position.z - start.z).length()
	print("CAR 100-0 km/h %.1f m in %.2f s, pitch upright %.3f, marks %d" % [stop_m, stop_t, _upright(), car.mark_count()])
	check(stop_m >= 33.0 and stop_m <= 46.0, "100-0 km/h stop took %.1f m, outside 33-46 m" % stop_m)
	check(_upright() > 0.98, "car not level after the stop")

	# 3. Hard turn: 70 km/h, then full lock held for four seconds.
	await _place(Vector3(-150, 0.05, 300))
	car.benchmark_throttle = 1.0
	while car.speed_kmh < 70.0:
		await physics_frame
	car.benchmark_throttle = 0.35
	car.benchmark_steer = 1.0
	var worst := 1.0
	var max_roll := 0.0
	var max_lat := 0.0
	var prior_v: Vector3 = car.linear_velocity
	for _i in range(480):
		await physics_frame
		worst = minf(worst, _upright())
		var right: Vector3 = car.global_transform.basis.x
		max_roll = maxf(max_roll, rad_to_deg(asin(clampf(absf(right.y), 0.0, 1.0))))
		var accel: Vector3 = (car.linear_velocity - prior_v) * 120.0
		prior_v = car.linear_velocity
		max_lat = maxf(max_lat, absf(accel.dot(right)))
	print("CAR hard turn: worst upright %.3f, max roll %.1f deg, peak lateral %.2f g, wheels down %d, marks %d" % [
		worst, max_roll, max_lat / 9.81, car.wheels_on_ground, car.mark_count()])
	check(worst > 0.85, "car rolled over (upright %.3f) in the hard turn" % worst)
	check(max_roll > 1.5 and max_roll < 12.0, "body roll %.1f deg is not a car's" % max_roll)
	check(car.wheels_on_ground >= 3, "car up on two wheels in the hard turn")

	# Handbrake turn: the rears lock and must lay rubber.
	var before: int = car.mark_count()
	car.benchmark_steer = 0.6
	car.benchmark_throttle = 0.0
	car.benchmark_handbrake = 1.0
	await _ticks(150)
	car.benchmark_handbrake = 0.0
	print("CAR handbrake: marks %d -> %d, max slide %.1f m/s" % [before, car.mark_count(), car.max_slide_mps])
	check(car.mark_count() > before, "no skid marks under a locked rear axle")

	# 4. The jump: 60 km/h at the kicker.
	await _place(Vector3(200, 0.05, 90))
	car.benchmark_throttle = 1.0
	while car.speed_kmh < 62.0 and car.global_position.z > 5.0:
		await physics_frame
	car.benchmark_throttle = 0.25
	var lowest := 10.0
	var highest := -10.0
	var max_spin := 0.0
	var max_speed := 0.0
	car.longest_airborne_s = 0.0
	for _i in range(600):
		await physics_frame
		var z: float = car.global_position.z
		# Past the kicker's lip, the floor is at 0. The body origin is the
		# car's design ground line; the underbody box starts 0.27 m above
		# it, so going below -0.20 would mean the body had reached the
		# ground through the bump stops, and below -0.27 gone through it.
		# Down to -0.117 is the suspension's own full stroke.
		if z < -4.5:
			lowest = minf(lowest, car.global_position.y)
		highest = maxf(highest, car.global_position.y)
		max_spin = maxf(max_spin, car.angular_velocity.length())
		max_speed = maxf(max_speed, car.linear_velocity.length())
		if car.global_position.z < -40.0:
			car.benchmark_throttle = 0.0
			car.benchmark_brake = 0.6
	await _ticks(240)
	print("CAR jump: airborne %.2f s, apex %.2f m, lowest %.3f m, max spin %.2f rad/s, max speed %.1f m/s, upright %.3f, wheels %d" % [
		car.longest_airborne_s, highest, lowest, max_spin, max_speed, _upright(), car.wheels_on_ground])
	check(car.longest_airborne_s > 0.25, "car did not leave the ground off the kicker (%.2f s)" % car.longest_airborne_s)
	check(lowest > -0.20, "car bottomed through its bump stops (%.3f m) on landing" % lowest)
	check(max_spin < 3.0, "car spun at %.2f rad/s off the jump" % max_spin)
	check(max_speed < 25.0, "car gained speed from nowhere (%.1f m/s)" % max_speed)
	check(_upright() > 0.97 and car.wheels_on_ground == 4, "car did not land on its wheels")

	# 5. The 180 km/h governor: no drive past it, flat out.
	await _place(Vector3(-200, 0.05, 0))
	car.linear_velocity = -car.global_transform.basis.z * (185.0 / 3.6)
	car.benchmark_throttle = 1.0
	await _ticks(30)
	print("CAR at %.0f km/h flat out: drive %.0f N, gear %d" % [car.speed_kmh, car.last_drive_force_n, car.gear])
	check(car.last_drive_force_n <= 0.0, "drive still on above the 180 km/h governor")

	if failures.is_empty():
		print("CAR PASS")
		quit(0)
	else:
		for reason in failures:
			print("CAR FAIL ", reason)
		quit(1)
