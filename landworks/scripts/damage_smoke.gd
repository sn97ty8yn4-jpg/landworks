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
	# 4. The excavator keeps the books too.
	var xd = sandbox.damages[1]
	xd.take(40.0)
	await _ticks(4)
	if sandbox.digger.power_factor >= 1.0 or not xd.smoking():
		_fail(14, "excavator damage takes no power or makes no smoke")
		return
	var score: Dictionary = sandbox.damage_score()
	print("DAMAGE PASS %s | serviced in %s | tractor power by state %s | site %s" % [crash, bay[2], powers, score])
	MEMORY.forget()
	quit(0)
