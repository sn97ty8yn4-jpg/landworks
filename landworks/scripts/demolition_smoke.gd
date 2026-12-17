# The old shed, pulled down in the real sandbox (demolition_shed.gd):
# built from the pack's manifest with only its three loose rails loose; a
# sheet comes away on its own; a post taken out brings down exactly what
# rested on it (the pack's own acceptance count); a light knock leaves a post
# standing and a hard one brings it down; the car driven into the end of the
# shed knocks a post out and carries on; everything that fell settles and is
# frozen where it lies, costing the physics nothing; a machine driving up to
# it wakes it; thirty-odd timbers stacked crosswise on the salvage bay's
# bearers stay stacked and finish the job; and it all goes in the site save.
extends SceneTree

const SANDBOX = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")
const SHED = preload("res://landworks/scripts/demolition_shed.gd")

func _initialize() -> void:
	MEMORY.forget()
	var sandbox := SANDBOX.instantiate()
	root.add_child.call_deferred(sandbox)
	call_deferred("_run", sandbox)

func _fail(code: int, why: String) -> void:
	push_error("DEMOLITION_FAIL " + why)
	print("DEMOLITION_FAIL ", why)
	MEMORY.forget()
	quit(code)

func _ticks(n: int) -> void:
	for _i in n:
		await physics_frame

# Ticks until nothing of the shed is moving, up to `limit`.
func _settle(shed: Node, limit: int) -> int:
	for i in limit:
		await physics_frame
		if shed.moving_count() == 0:
			return i
	return limit

func _run(sandbox: Node3D) -> void:
	await _ticks(120)
	var shed = sandbox.demolition
	if shed == null:
		_fail(1, "no old shed in the sandbox")
		return
	# 1. As built.
	var fixed := 0
	for id in shed.bodies:
		if shed.bodies[id] is StaticBody3D:
			fixed += 1
	if shed.bodies.size() != 209 or fixed != 12 or shed.down.size() != 3:
		_fail(2, "built %d pieces, %d fixed, %d loose (want 209, 12, 3)" % [shed.bodies.size(), fixed, shed.down.size()])
		return
	var settled_in := await _settle(shed, 600)
	if shed.moving_count() != 0:
		_fail(3, "the loose rails are still moving after 5 s")
		return
	var centre: Vector3 = shed.global_position
	# 2. One sheet comes away on its own.
	shed.release("wall_0_R_0")
	if shed.down.size() != 4:
		_fail(4, "taking one sheet brought down %d pieces" % (shed.down.size() - 3))
		return
	# 3. A light knock on a post leaves it; a hard one takes it, and the
	# pack's 47 come down.
	var post: Node = shed.bodies["post_1_F"]
	if shed.hit(post, 300.0) or shed.down.has("post_1_F"):
		_fail(5, "a 300 N*s knock took a post out")
		return
	if not shed.hit(post, 1500.0) or shed.down.size() != 48:
		_fail(6, "a hard knock on post_1_F brought down %d (want 47 + the sheet)" % shed.down.size())
		return
	var collapse := "post_1_F out: %d pieces down" % shed.down.size()
	settled_in = await _settle(shed, 120 * 20)
	var flew := 0.0
	for id in shed.down:
		var at: Vector3 = (shed.bodies[id] as Node3D).global_position
		flew = maxf(flew, Vector2(at.x - centre.x, at.z - centre.z).length())
		if at.y < centre.y - 1.0:
			_fail(7, "%s fell through the ground to %.1f m" % [id, at.y - centre.y])
			return
	if shed.moving_count() > 0 or flew > 20.0:
		_fail(8, "after 20 s: %d still moving, one %.1f m from the shed" % [shed.moving_count(), flew])
		return
	for id in shed.down:
		var rb := shed.bodies[id] as RigidBody3D
		if not rb.freeze and not rb.sleeping:
			_fail(9, "%s lies still but is neither frozen nor asleep" % id)
			return
	var settled := "collapse settled (frozen or asleep) in %.1f s, nothing beyond %.0f m" % [settled_in / 120.0, flew]
	# 4. The car into the far end of the shed at 3 m/s.
	var car: RigidBody3D = sandbox.car
	var target: Node3D = shed.bodies["post_4_R"]
	if shed.down.has("post_4_R"):
		_fail(10, "post_4_R came down with post_1_F")
		return
	var start: Vector3 = shed.global_transform * Vector3(6.0, 0.0, 13.0)
	start.y = sandbox.countryside.ground(start.x, start.z) + 0.45
	var heading := (target.global_position - start)
	heading.y = 0.0
	heading = heading.normalized()
	car.global_transform = Transform3D(Basis.looking_at(heading), start)
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	await _ticks(60)
	var car_damage: float = sandbox.damages[2].damage
	for i in 120 * 5:
		if not shed.down.has("post_4_R") and i < 120 * 4:
			car.linear_velocity = Vector3(heading.x * 3.0, car.linear_velocity.y, heading.z * 3.0)
		await physics_frame
		if shed.down.has("post_4_R") and i > 60:
			break
	if not shed.down.has("post_4_R"):
		_fail(11, "the car at 3 m/s did not knock out post_4_R (took %.0f N*s)" % shed.damage["post_4_R"])
		return
	var rammed := "car at 3 m/s took out post_4_R: %d down, car +%.1f%%" % [shed.down.size(), sandbox.damages[2].damage - car_damage]
	car.global_transform = Transform3D(Basis.IDENTITY, Vector3(2.0, 0.3, 24.0))
	car.linear_velocity = Vector3.ZERO
	await _settle(shed, 120 * 20)
	# 5. Settled, the pile costs nothing; a machine coming near wakes it.
	var resting: int = shed.resting_count()
	var started := Time.get_ticks_usec()
	await _ticks(240)
	var cost := (Time.get_ticks_usec() - started) / 1000.0 / 240.0
	var pile: Vector3 = (shed.bodies["post_1_F"] as Node3D).global_position
	# Driven up to the pile, the car wakes what is in reach.
	car.global_transform = Transform3D(Basis.IDENTITY, pile + Vector3(0, 2.0, 5.5))
	car.linear_velocity = Vector3(0, 0, -1.0)
	await _ticks(WAKE_TICKS)
	if shed.resting_count() >= resting:
		_fail(12, "the car driving up to the pile woke nothing (%d resting)" % resting)
		return
	var woke: int = resting - shed.resting_count()
	car.global_transform = Transform3D(Basis.IDENTITY, Vector3(2.0, 0.3, 24.0))
	car.linear_velocity = Vector3.ZERO
	await _settle(shed, 120 * 15)
	# 6. The rest down, and timber stacked crosswise on the bearers.
	for id in shed.parts:
		if not shed.down.has(id) and not bool(shed.parts[id]["fixed"]):
			shed.release(id)
	await _settle(shed, 120 * 25)
	if shed.standing != 0:
		_fail(13, "%d pieces still standing with every one released" % shed.standing)
		return
	var timbers: Array = []
	for id in shed.parts:
		var size: Array = shed.parts[id]["collision_box_m"]
		var longest := maxf(size[0], maxf(size[1], size[2]))
		if shed.parts[id]["salvage_type"] != null and longest > 2.9 and longest < 4.9:
			timbers.append(id)
	var bay: Transform3D = shed.bay
	var placed := 0
	for layer in 3:
		var along_x := layer % 2 == 0
		for k in 12:
			var id: String = timbers[placed]
			placed += 1
			var rb := shed.bodies[id] as RigidBody3D
			shed.free_piece(rb)
			var size: Array = shed.parts[id]["collision_box_m"]
			var dims := Vector3(size[0], size[1], size[2])
			var long_axis := 0 if dims.x >= dims.y and dims.x >= dims.z else (1 if dims.y >= dims.z else 2)
			var thin_axis := 0 if dims.x <= dims.y and dims.x <= dims.z else (1 if dims.y <= dims.z else 2)
			var along := Vector3.RIGHT if along_x else Vector3.BACK
			var axes := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
			axes[long_axis] = along
			axes[thin_axis] = Vector3.UP
			axes[3 - long_axis - thin_axis] = along.cross(Vector3.UP) * -1.0
			var lay := Basis(axes[0], axes[1], axes[2])
			var spot: Vector3
			if along_x:
				spot = Vector3(-1.5 if k % 2 == 0 else 1.5, 0.0, -2.5 + k * 0.45)
			else:
				spot = Vector3(-3.0 + k * 0.5, 0.0, 0.0)
			spot.y = 0.16 + 0.32 * layer + dims[thin_axis] * 0.5 + 0.03
			rb.global_transform = Transform3D(bay.basis * lay, bay * spot)
			rb.linear_velocity = Vector3.ZERO
			rb.angular_velocity = Vector3.ZERO
		await _ticks(40)
	await _settle(shed, 120 * 20)
	await _ticks(70)
	if shed.salvaged < shed.STACK_GOAL or not shed.completed:
		_fail(14, "stacked 36 crosswise, the bay counts %d (goal %d), job done %s" % [shed.salvaged, shed.STACK_GOAL, shed.completed])
		return
	var stacked := "%d timbers stacked crosswise in 3 layers, job done" % shed.salvaged
	# 7. The site save keeps where it all lies.
	var kept: Dictionary = shed.record()
	if not MEMORY.save_site(sandbox.earth, sandbox.block_yard, sandbox._damage_record(), kept):
		_fail(15, "the site would not save")
		return
	var back: Dictionary = MEMORY.load_shed()
	MEMORY.forget()
	var fresh = SHED.new()
	sandbox.add_child(fresh)
	fresh.global_position = shed.global_position + Vector3(0, 0, 0)
	fresh.build(Callable(sandbox.countryside, "ground"))
	for id in fresh.bodies:
		(fresh.bodies[id] as CollisionObject3D).collision_layer = 0
	fresh.restore(back)
	var same: bool = fresh.down.size() == shed.down.size() and fresh.salvaged == shed.salvaged
	fresh.queue_free()
	if not same:
		_fail(16, "restored: %d down, %d stacked; saved %d, %d" % [fresh.down.size(), fresh.salvaged, shed.down.size(), shed.salvaged])
		return
	print("DEMOLITION PASS %s | sheet alone ok | %s | %s | %d resting, whole sandbox %.2f ms/tick, car woke %d | %s | save round trip ok | %s" % [
		collapse, settled, rammed, resting, cost, woke, stacked, shed.hud_text()])
	MEMORY.forget()
	quit(0)

const WAKE_TICKS := 45
