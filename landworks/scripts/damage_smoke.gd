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
	# A game open alongside can autosave between forget() and the world's
	# load: start from new whatever came off the disk.
	for d in sandbox.damages:
		d.restore({})
	await _ticks(120)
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
	# 14 m of run-up, not 11: damage was halved across the vehicles
	# (2026-12-18), and the 33 km/h the car reached in 11 m now does 14.6 %,
	# short of smoke; 20 m bounced the car into a second knock. The checks
	# below on a hard crash are unchanged.
	wall.global_transform = Transform3D(Basis.looking_at(ahead), car.global_position + ahead * 14.0 + Vector3.UP * 1.5)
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
	# The sheds below are tested on a car as worn as the crash used to leave
	# it (29 %): with damage halved the crash alone left too little for the
	# yard shed's half second and the bar to be seen working.
	if cd.damage < 30.0:
		cd.take(30.0 - cd.damage)
	# 2. The yard shed's slab holds the car up and starts servicing it; the
	# machinery shed finishes the job - with the bar, the sparks, the light
	# and the noise.
	sandbox._select_machine(2)
	var yard_bay: Array = []
	var bay: Array = []
	for b in sandbox.countryside.service_bays:
		if str(b[2]) == "FarmShed":
			yard_bay = b
		elif str(b[2]) == "MachineryShed":
			bay = b
	if bay.is_empty() or yard_bay.is_empty():
		_fail(5, "no machinery shed bay (or no yard shed) to test")
		return
	var yard_frame: Transform3D = yard_bay[0]
	car.benchmark_brake = 0.0
	car.global_transform = Transform3D(yard_frame.basis, yard_frame * Vector3(0, 0.9, 0))
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	await _ticks(120)
	var slab_top: float = (yard_frame * Vector3(0, 0.06, 0)).y
	if absf(car.global_position.y - slab_top) > 0.08:
		_fail(6, "car stands at %.2f m on a slab whose top is %.2f m" % [car.global_position.y, slab_top])
		return
	# Every shed services: half a second in the yard shed takes damage off.
	var unserviced: float = cd.damage
	await _ticks(60)
	if cd.damage > unserviced - 5.0 or not sandbox.service_bar.visible:
		_fail(6, "half a second in the yard shed: damage %.1f -> %.1f%%, bar %s" % [unserviced, cd.damage, sandbox.service_bar.visible])
		return
	cd.take(unserviced - cd.damage)
	await _ticks(10)
	var frame: Transform3D = bay[0]
	car.global_transform = Transform3D(frame.basis, frame * Vector3(0, 0.9, 0))
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	var knocks_before: int = cd.knocks
	await _ticks(150)
	if not (sandbox.service_bar.visible and sandbox.service_sparks.emitting and sandbox.service_fx.visible):
		_fail(7, "servicing shows no bar (%s) or sparks (%s)" % [sandbox.service_bar.visible, sandbox.service_sparks.emitting])
		return
	var bar_text: String = sandbox.service_bar_label.text
	await _ticks(120 * 8)
	if cd.damage > 0.0 or cd.services != 1 or car.power_factor < 1.0:
		_fail(7, "after 8 s in the machinery shed: damage %.1f%%, services %d, power %.2f" % [cd.damage, cd.services, car.power_factor])
		return
	if sandbox.service_bar.visible or sandbox.service_sparks.emitting:
		_fail(7, "the workshop is still at it after the service")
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
	# Limp home at 60 % of the top speed: the cap, and the power to reach it.
	var limp_cap: float = car.damage_speed_cap_kmh
	var limp_share: float = maxf(car.power_factor * car.damage_drive, car.LIMP_POWER)
	if limp_cap < 0.6 * car.GOVERNOR_KMH - 0.01 or limp_share < 0.45:
		_fail(16, "a D3 car limps at %.0f km/h cap with %.2f of its power" % [limp_cap, limp_share])
		return
	var tractor_limp: Dictionary = art.profile(3)
	if float(tractor_limp["speed"]) < 0.6 or float(tractor_limp["power"]) < 0.6:
		_fail(16, "a wrecked tractor limps at %s" % str(tractor_limp))
		return
	var digger_was: Dictionary = sandbox.damages[1].record()
	sandbox.damages[1].take(100.0)
	await _ticks(4)
	if sandbox.digger.power_factor < 0.6:
		_fail(16, "a wrecked excavator trams at %.2f of its speed" % sandbox.digger.power_factor)
		return
	sandbox.damages[1].restore(digger_was)
	await _ticks(4)
	# And it pulls: from rest, a D3 car passes 20 km/h in 3 s (a healthy one
	# makes about 40; the old crawl was held to 10). Three seconds is the
	# clear run from here, short of the excavator.
	car.global_transform = Transform3D(Basis.IDENTITY, Vector3(2.0, 0.3, 24.0))
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	await _ticks(60)
	car.benchmark_enabled = true
	car.benchmark_brake = 0.0
	car.benchmark_throttle = 1.0
	var limp_kmh := 0.0
	for _i in 120 * 3:
		await physics_frame
		limp_kmh = maxf(limp_kmh, car.speed_kmh)
	car.benchmark_throttle = 0.0
	car.benchmark_brake = 1.0
	await _ticks(240)
	car.benchmark_brake = 0.0
	if limp_kmh < 20.0:
		_fail(16, "a D3 car only made %.0f km/h in 3 s" % limp_kmh)
		return
	car_states.append("D3 makes %.0f km/h in 3 s (cap %.0f)" % [limp_kmh, limp_cap])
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
	# 7. The engine going: oil from 40 %, fire from 90 %, a rough note.
	car.global_transform = Transform3D(Basis.IDENTITY, Vector3(2.0, 0.3, 24.0))
	car.linear_velocity = Vector3.ZERO
	await _ticks(60)
	cd.take(95.0)
	await _ticks(120 * 3)
	var rough: float = sandbox.car_voice.rough if sandbox.car_voice != null else -1.0
	if not cd.leaking() or cd.oil_spots() < 1 or not cd.burning() or (sandbox.car_voice != null and rough <= 0.5):
		_fail(24, "car at %.0f%%: oil %s (%d spots), fire %s, rough %.2f" % [cd.damage, cd.leaking(), cd.oil_spots(), cd.burning(), rough])
		return
	var engine := "at %.0f%%: %d oil spots, on fire, engine rough %.2f" % [cd.damage, cd.oil_spots(), rough]
	cd.repair(100.0)
	await _ticks(4)
	if cd.burning():
		_fail(24, "a repaired car is still burning")
		return
	# 8. Over on its roof.
	var roll_knocks: int = cd.knocks
	car.global_transform = Transform3D(Basis(Vector3.FORWARD, PI), Vector3(2.0, 2.2, 24.0))
	car.linear_velocity = Vector3.ZERO
	await _ticks(240)
	# A roll-over costs the car its whole roll_percent (15 %, 7.5 % since
	# damage was halved on 2026-12-18), less a little for rounding.
	if cd.knocks <= roll_knocks or cd.damage < cd.roll_percent - 1.0:
		_fail(25, "rolled on its roof: knocks %d -> %d, damage %.1f%%" % [roll_knocks, cd.knocks, cd.damage])
		return
	var rolled := "rolled: %.1f%%" % cd.damage
	cd.repair(100.0)
	# 9. Into deep water.
	# Water a car could be driven into, over its air intake but under 2 m,
	# sounded every 4 m within the drivable country.
	var deep := Vector3.INF
	var deepest := 0.0
	if sandbox.water != null:
		for x in range(-180, 181, 4):
			for z in range(-180, 181, 4):
				var at := Vector3(x, sandbox.countryside.ground(x, z), z)
				var depth: float = sandbox.water_depth_at(at)
				deepest = maxf(deepest, depth)
				if depth > cd.intake_height + 0.25 and depth < 2.0 and deep == Vector3.INF:
					deep = at
	var flooded := "deepest water %.2f m: too shallow to flood" % deepest
	if deep != Vector3.INF:
		car.global_transform = Transform3D(Basis.IDENTITY, Vector3(deep.x, sandbox.countryside.ground(deep.x, deep.z) + 0.6, deep.z))
		car.linear_velocity = Vector3.ZERO
		car.angular_velocity = Vector3.ZERO
		var dry: float = cd.damage
		# 4 s, not 2: flooding was halved with the rest of the damage
		# (2026-12-18), and 2 s now does exactly the 5 % asked for.
		await _ticks(480)
		if cd.damage < dry + 5.0 or cd.hazard != "flooding":
			_fail(26, "a car %.1f m deep in water: damage %.1f -> %.1f%%, %s" % [sandbox.water_depth_at(car.global_position), dry, cd.damage, cd.hazard])
			return
		flooded = "flooded %.1f m deep at %s (car at %s): +%.1f%% in 4 s" % [sandbox.water_depth_at(car.global_position), str(deep.snappedf(1.0)), str(car.global_position.snappedf(0.1)), cd.damage - dry]
		cd.repair(100.0)
		car.global_transform = Transform3D(Basis.IDENTITY, Vector3(2.0, 0.3, 24.0))
		car.linear_velocity = Vector3.ZERO
		await _ticks(30)
		cd.hazard = ""
	# 10. Through a fence at 25 km/h: it goes down, the car goes on. A bay
	# with a clear, level run-up is picked (a gum by a fence would stop it
	# first), and the car is launched at speed the tick it is placed.
	var fence: CollisionShape3D = null
	var across := Vector3.ZERO
	var space: PhysicsDirectSpaceState3D = car.get_world_3d().direct_space_state
	var ground_at: Callable = func(q: Vector3) -> float: return sandbox.countryside.ground(q.x, q.z)
	for body in sandbox.countryside.solid.get_children():
		if str(body.get_meta("fence", "")) != "wire":
			continue
		for c in body.get_children():
			if not (c is CollisionShape3D) or (c as CollisionShape3D).disabled:
				continue
			var p: Vector3 = c.global_position
			if Vector2(p.x, p.z).length() < 40.0 or Vector2(p.x, p.z).length() > 140.0:
				continue
			for sgn in [1.0, -1.0]:
				var dir: Vector3 = (c as Node3D).global_transform.basis.x * sgn
				dir.y = 0.0
				dir = dir.normalized()
				var from: Vector3 = p - dir * 7.0
				var beyond: Vector3 = p + dir * 6.0
				if absf(float(ground_at.call(from)) - float(ground_at.call(p))) > 0.4 \
						or absf(float(ground_at.call(beyond)) - float(ground_at.call(p))) > 0.4:
					continue
				var ray := PhysicsRayQueryParameters3D.create(
					Vector3(from.x, float(ground_at.call(from)) + 0.9, from.z),
					Vector3(beyond.x, float(ground_at.call(beyond)) + 0.9, beyond.z))
				ray.exclude = [car.get_rid()]
				var hit := space.intersect_ray(ray)
				if not hit.is_empty() and hit["collider"] == body and hit.get("shape", -1) >= 0:
					fence = c
					across = dir
					break
			if fence != null:
				break
		if fence != null:
			break
	if fence == null:
		_fail(27, "no wire fence with a clear run-up found")
		return
	var through := fence.global_position
	var start := through - across * 7.0
	start.y = sandbox.countryside.ground(start.x, start.z) + 0.45
	var broken_before: int = sandbox.countryside.fences_broken
	var fence_damage: float = cd.damage
	car.global_transform = Transform3D(Basis.looking_at(across), start)
	car.linear_velocity = across * 7.0
	car.angular_velocity = Vector3.ZERO
	for i in 120 * 3:
		await physics_frame
		if sandbox.countryside.fences_broken == broken_before and i < 150:
			car.linear_velocity = Vector3(across.x * 7.0, car.linear_velocity.y, across.z * 7.0)
	var past: float = (car.global_position - through).dot(across)
	if sandbox.countryside.fences_broken <= broken_before or not fence.disabled or past < 1.0 or cd.damage <= fence_damage:
		_fail(28, "through a fence at 25 km/h: broken %d -> %d, collider off %s, %.1f m past, car %.1f -> %.1f%%" % [
			broken_before, sandbox.countryside.fences_broken, fence.disabled, past, fence_damage, cd.damage])
		return
	var fenced := "fence knocked down at 25 km/h: car +%.1f%%, %.1f m beyond" % [cd.damage - fence_damage, past]
	cd.repair(100.0)
	# 11. A steer hit at 40 km/h; and a block dropped on the roof.
	var cow_before: float = cd.damage
	sandbox.animals.beast_hit.emit(car, 11.0, 600.0)
	await _ticks(30)
	if cd.damage <= cow_before:
		_fail(29, "running down a 600 kg steer at 40 km/h did no damage")
		return
	var cow := "steer at 40 km/h: +%.1f%%" % (cd.damage - cow_before)
	cd.repair(100.0)
	car.global_transform = Transform3D(Basis.IDENTITY, Vector3(2.0, 0.3, 24.0))
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	await _ticks(90)
	var block: RigidBody3D = null
	for prop in sandbox.props:
		if is_instance_valid(prop) and prop.mass > 200.0:
			block = prop
			break
	var block_text := "no heavy prop"
	if block != null:
		var block_was: float = cd.damage
		block.global_transform = Transform3D(Basis.IDENTITY, car.global_position + Vector3(0, 3.0, 0))
		block.linear_velocity = Vector3(0, -6.0, 0)
		block.angular_velocity = Vector3.ZERO
		block.sleeping = false
		await _ticks(120)
		if cd.damage <= block_was:
			_fail(30, "a %.0f kg block dropped on the roof did no damage" % block.mass)
			return
		block_text = "%.0f kg block on the roof: +%.1f%%" % [block.mass, cd.damage - block_was]
		block.global_transform = Transform3D(Basis.IDENTITY, Vector3(30, 2, 30))
		cd.repair(100.0)
	# 12. Damage goes in the site save and comes back out.
	cd.take(40.0)
	var kept: Array = sandbox._damage_record()
	if not MEMORY.save_site(sandbox.earth, sandbox.block_yard, kept):
		_fail(31, "the site would not save")
		return
	var back: Array = MEMORY.load_damage()
	MEMORY.forget()
	if back.size() != 3 or absf(float(back[2].get("damage", -1.0)) - cd.damage) > 0.01:
		_fail(31, "saved damage came back as %s" % str(back))
		return
	var fresh = load("res://landworks/scripts/machine_damage.gd").new()
	fresh.restore(back[2])
	var restored_ok: bool = absf(fresh.damage - cd.damage) < 0.01 and fresh.stage == cd.stage
	fresh.free()
	if not restored_ok:
		_fail(31, "restored damage does not match")
		return
	var hazards := "%s | %s | %s | %s | %s | %s | save round trip ok" % [engine, rolled, flooded, fenced, cow, block_text]
	var score: Dictionary = sandbox.damage_score()
	print("DAMAGE PASS %s | %s | %s | serviced in %s (%s) | tractor power by state %s | car %s | KX080 D%d dents %d parts, loaded in %.0f ms | %s | site %s" % [crash, rammed, on_bucket, bay[2], bar_text, powers, car_states, dented_state, swapped, xart.last_load_ms, hazards, score])
	MEMORY.forget()
	quit(0)
