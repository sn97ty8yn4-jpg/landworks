# The damage and service layer, end to end in the real sandbox: drive the
# XC90 into a wall at speed and see it scored as one knock that takes power
# and makes smoke; park it in the yard shed's bay, on the slab, and see it
# serviced back to new; run the tractor through the three impact states of
# the supplied B7100 damage models and back; and check the excavator scores
# too. The car is driven on its benchmark inputs, the player's physics path.
extends SceneTree

const SANDBOX = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")

func _initialize() -> void:
	MEMORY.forget()
	var sandbox := SANDBOX.instantiate()
	root.add_child.call_deferred(sandbox)
	call_deferred("_run", sandbox)

func _fail(code: int, why: String) -> void:
	push_error("DAMAGE_FAIL " + why)
	print("DAMAGE_FAIL ", why)
	MEMORY.forget()
	quit(code)

func _ticks(n: int) -> void:
	for _i in n:
		await physics_frame

func _run(sandbox: Node3D) -> void:
	await _ticks(240)
	if sandbox.damages.size() != 3:
		_fail(1, "damage is kept on %d vehicles, not 3" % sandbox.damages.size())
		return
	var car: RigidBody3D = sandbox.car
	var cd = sandbox.damages[2]
	if cd.damage > 0.0:
		_fail(2, "car damaged %.1f%% just standing" % cd.damage)
		return
	# 1. A wall 11 m ahead of the car's park, in its clear run.
	var ahead: Vector3 = -car.global_basis.z
	ahead.y = 0.0
	ahead = ahead.normalized()
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(6, 3, 1)
	shape.shape = box
	wall.add_child(shape)
	sandbox.add_child(wall)
	wall.global_transform = Transform3D(Basis.looking_at(ahead), car.global_position + ahead * 11.0 + Vector3.UP * 1.5)
	car.benchmark_enabled = true
	car.benchmark_throttle = 1.0
	var at_kmh := 0.0
	for _i in 120 * 6:
		await physics_frame
		if cd.knocks == 0:
			at_kmh = maxf(at_kmh, car.speed_kmh)
		elif cd.knocks > 0:
			break
	car.benchmark_throttle = 0.0
	car.benchmark_brake = 1.0
	await _ticks(120)
	if cd.knocks != 1:
		_fail(3, "wall at %.0f km/h scored %d knocks, not 1" % [at_kmh, cd.knocks])
		return
	if cd.damage < 10.0 or not cd.smoking() or car.power_factor >= 1.0:
		_fail(4, "wall at %.0f km/h: damage %.1f%%, smoke %s, power %.2f" % [at_kmh, cd.damage, cd.smoking(), car.power_factor])
		return
	var crash := "car hit wall at %.0f km/h: %.1f%% damage, power %.2f" % [at_kmh, cd.damage, car.power_factor]
	wall.queue_free()
	# 2. Into the yard shed's bay, on its slab, and wait.
	var bay: Array = []
	for b in sandbox.countryside.service_bays:
		if str(b[2]) == "FarmShed":
			bay = b
	if bay.is_empty():
		_fail(5, "the yard shed has no service bay")
		return
	var frame: Transform3D = bay[0]
	car.benchmark_brake = 0.0
	car.global_transform = Transform3D(frame.basis, frame * Vector3(0, 0.9, 0))
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	await _ticks(120)
	var slab_top: float = (frame * Vector3(0, 0.06, 0)).y
	if absf(car.global_position.y - slab_top) > 0.08:
		_fail(6, "car stands at %.2f m on a slab whose top is %.2f m" % [car.global_position.y, slab_top])
		return
	var knocks_before: int = cd.knocks
	await _ticks(120 * 8)
	if cd.damage > 0.0 or cd.services != 1 or car.power_factor < 1.0:
		_fail(7, "after 8 s in the bay: damage %.1f%%, services %d, power %.2f" % [cd.damage, cd.services, car.power_factor])
		return
	if cd.knocks != knocks_before:
		_fail(8, "settling on the shed slab scored a knock")
		return
	# 3. The tractor through the supplied impact states and back.
	var td = sandbox.damages[0]
	var art = sandbox.tractor_damage_art
	if art == null:
		_fail(9, "the B7100 impact models are not loaded")
		return
	var bonnet: MeshInstance3D = sandbox.tractor.find_child("bonnet", true, false)
	if bonnet == null:
		_fail(10, "tractor body has no bonnet node to damage")
		return
	var healthy_mesh: Mesh = bonnet.mesh
	var powers := []
	for state in [1, 2, 3]:
		td.take(30.0)
		await _ticks(4)
		if art.state != state or td.stage != state or bonnet.mesh == healthy_mesh:
			_fail(11, "tractor at %.0f%% shows state %d (stage %d)" % [td.damage, art.state, td.stage])
			return
		powers.append(snappedf(sandbox.tractor.power_factor, 0.01))
	if bool(sandbox.tractor.pto_available):
		_fail(12, "a near-immobilised tractor still has its PTO")
		return
	td.repair(100.0)
	await _ticks(4)
	if art.state != 0 or bonnet.mesh != healthy_mesh or sandbox.tractor.power_factor != 1.0:
		_fail(13, "a repaired tractor is not back to new")
		return
	# 3b. Driven into: the parked tractor, rammed by the car at 3 m/s. The
	# tractor, which was standing still, is damaged - and more than the car,
	# near four times its mass, which only feels its own stop.
	for k in [0, 2]:
		sandbox.damages[k].repair(100.0)
	await _ticks(4)
	var tractor: RigidBody3D = sandbox.tractor
	var aim: Vector3 = tractor.global_position
	var side: Vector3 = tractor.global_basis.x
	side.y = 0.0
	side = side.normalized()
	car.benchmark_enabled = true
	car.benchmark_throttle = 0.0
	car.benchmark_brake = 0.0
	car.global_transform = Transform3D(Basis.looking_at(side), aim + side * -7.0 + Vector3.UP * 0.3)
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	await _ticks(90)
	var tractor_knocks: int = td.knocks
	for i in 120 * 4:
		if td.knocks == tractor_knocks and i < 360:
			car.linear_velocity = Vector3(side.x * 3.0, car.linear_velocity.y, side.z * 3.0)
		await physics_frame
		if td.knocks > tractor_knocks:
			break
	await _ticks(30)
	if td.knocks <= tractor_knocks or td.damage <= 0.0:
		_fail(21, "a parked tractor rammed by the car at 3 m/s took no damage")
		return
	if cd.damage >= td.damage:
		_fail(22, "the car ramming at 3 m/s took %.1f%%, the parked tractor only %.1f%%" % [cd.damage, td.damage])
		return
	var rammed := "parked tractor rammed by car at 3 m/s: tractor %.1f%%, car %.1f%%" % [td.damage, cd.damage]
	cd.repair(100.0)
	td.repair(100.0)
	await _ticks(4)
	# 3c. Steel on sheet metal: the car comes down on the excavator's bucket.
	# The car is damaged by the contact; the excavator, whose bucket is made
	# to hit things, takes nothing.
	var xd0 = sandbox.damages[1]
	var bucket_at: Vector3 = sandbox.digger.bucket.global_position
	car.global_transform = Transform3D(Basis.IDENTITY, bucket_at + Vector3(0.0, 1.6, 0.0))
	car.linear_velocity = Vector3(0.0, -2.5, 0.0)
	car.angular_velocity = Vector3.ZERO
	var car_was: int = cd.knocks
	for _i in 120 * 2:
		await physics_frame
	if cd.knocks <= car_was or xd0.damage > 0.0:
		_fail(23, "car on the bucket: car knocks %d -> %d, excavator %.1f%%" % [car_was, cd.knocks, xd0.damage])
		return
	var on_bucket := "car dropped on the bucket: car %.1f%%, excavator %.1f%%" % [cd.damage, xd0.damage]
	cd.repair(100.0)
	car.global_transform = Transform3D(Basis.IDENTITY, Vector3(2.0, 0.3, 24.0))
	car.linear_velocity = Vector3.ZERO
	await _ticks(60)
	# 4. The excavator keeps the books too.
	var xd = sandbox.damages[1]
	xd.take(40.0)
	await _ticks(4)
	if sandbox.digger.power_factor >= 1.0 or not xd.smoking():
		_fail(14, "excavator damage takes no power or makes no smoke")
		return
	# 5. The XC90 through the crash states and back.
	var car_body: MeshInstance3D = car.body_visual.get_node("Body")
	var car_new: Mesh = car_body.mesh
	var car_states := []
	for state in [1, 2, 3]:
		cd.take(30.0)
		await _ticks(4)
		var fr: Node3D = null
		for wheel in car.wheel_data:
			if str(wheel["corner"]) == "FR":
				fr = wheel["carrier"]
		if car.damage_state != state or car_body.mesh == car_new or fr.position.length() < 0.01:
			_fail(15, "car at %.0f%% shows crash state %d" % [cd.damage, car.damage_state])
			return
		car_states.append("D%d cap %s steer %.2f" % [state, str(car.damage_speed_cap_kmh), car.damage_steer])
	if car.damage_drive <= 0.0 or car.damage_speed_cap_kmh <= 0.0:
		_fail(16, "a D3 car cannot limp to the shed")
		return
	cd.repair(100.0)
	await _ticks(4)
	if car.damage_state != 0 or car_body.mesh != car_new or car.damage_speed_cap_kmh != INF:
		_fail(17, "a repaired car is not back to new")
		return
	# 6. The KX080 shows its impact states (loaded on a thread) and restores.
	var xart = sandbox.excavator_damage_art
	if xart == null:
		_fail(18, "the KX080 impact models are not loaded")
		return
	xd.take(50.0)
	var waited := 0
	while xart.state != int(xd.stage) and waited < 120 * 20:
		await physics_frame
		waited += 1
	var swapped: int = xart._original.size()
	var dented_state: int = xart.state
	if xart.state != int(xd.stage) or xart.state < 2 or swapped < 20:
		_fail(19, "excavator at %.0f%% shows state %d with %d parts dented" % [xd.damage, xart.state, swapped])
		return
	xd.repair(100.0)
	await _ticks(4)
	if xart.state != 0 or not xart._original.is_empty():
		_fail(20, "a repaired excavator is not back to new")
		return
	var score: Dictionary = sandbox.damage_score()
	print("DAMAGE PASS %s | %s | %s | serviced in %s | tractor power by state %s | car %s | KX080 D%d dents %d parts, loaded in %.0f ms | site %s" % [crash, rammed, on_bucket, bay[2], powers, car_states, dented_state, swapped, xart.last_load_ms, score])
	MEMORY.forget()
	quit(0)
