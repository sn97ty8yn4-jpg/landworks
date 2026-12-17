# The rotating grab: M cycles bucket, auger, grab and back; the grab is
# fixed to the bucket knuckle and tilts with it; its jaws open and close and
# hold where they are left; the offset buttons turn it round; it grips a shed timber by
# friction alone, lifts it and lets it go; it squeezes the car, which takes
# damage; it pulls a standing piece out of the old shed; and taking it off
# gives the bucket back as it was.
extends SceneTree

const SANDBOX = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")

var report: Array[String] = []

func _initialize() -> void:
	MEMORY.forget()
	var sandbox := SANDBOX.instantiate()
	root.add_child.call_deferred(sandbox)
	call_deferred("_run", sandbox)

func _fail(code: int, why: String) -> void:
	push_error("GRAB_FAIL " + why)
	print("GRAB_FAIL " + why)
	MEMORY.forget()
	quit(code)

func _ticks(n: int) -> void:
	for _i in n:
		await physics_frame

# A shed piece's transform lying across the jaws (its long axis along the
# hinge pins), centred at `at`.
func _across(grab, dims: Array, at: Vector3) -> Transform3D:
	var size := Vector3(dims[0], dims[1], dims[2])
	var long_axis := 0 if size.x >= size.y and size.x >= size.z else (1 if size.y >= size.z else 2)
	var across: Vector3 = grab.head.global_basis.z.normalized()
	var axes := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
	axes[long_axis] = across
	var other := (long_axis + 1) % 3
	axes[other] = Vector3.UP
	axes[3 - long_axis - other] = across.cross(Vector3.UP).normalized()
	return Transform3D(Basis(axes[0], axes[1], axes[2]), at)

func _run(sandbox: Node3D) -> void:
	await _ticks(240)
	for d in sandbox.damages:
		d.restore({})
	var digger = sandbox.digger
	var grab = sandbox.grab
	if grab == null:
		_fail(2, "no grab built (assets/grab missing?)")
		return
	sandbox._select_machine(1)
	# 1. M cycles: bucket, auger, grab, bucket.
	var seen: Array = [sandbox.tool_name()]
	for _i in 3:
		sandbox.cycle_tool()
		await _ticks(10)
		seen.append(sandbox.tool_name())
	var want: Array = ["bucket", "auger", "grab", "bucket"] if sandbox.auger != null else ["bucket", "grab", "bucket", "grab"]
	if seen != want:
		_fail(3, "M cycled %s" % str(seen))
		return
	report.append("M cycles %s" % " > ".join(seen))
	for _i in 3:
		if sandbox.tool_name() != "grab":
			sandbox.cycle_tool()
	await _ticks(10)
	if sandbox.tool_name() != "grab" or not grab.mounted or not digger.grab_mode:
		_fail(4, "the grab did not go on")
		return
	# 2. On the knuckle: it tilts with the bucket joint, the bucket hidden and
	# out of the physics, 430 kg. Then pointed straight down for the rest.
	# Boom well up and the arm half in, so the 1.5 m grab is clear of the
	# ground; waited for, since a big change of pose takes the hydraulics a
	# few seconds.
	digger.target_angles["boom"] = 0.85
	digger.target_angles["stick"] = -1.0
	for _i in 1500:
		await physics_frame
		if absf(digger._joint_angle("boom") - 0.85) < 0.03 and absf(digger._joint_angle("stick") + 1.0) < 0.03:
			break
	digger.target_angles["bucket"] = grab.plumb_angle()
	await _ticks(240)
	var clear: float = grab.throat().y - sandbox.earth.surface_height(grab.throat())
	if clear < 0.8:
		_fail(5, "the grab's throat is only %.2f m off the ground at boom %.2f, stick %.2f" % [clear, digger._joint_angle("boom"), digger._joint_angle("stick")])
		return
	var band: Vector2 = digger.joint_limits("bucket")
	var toward := signf((band.x + band.y) * 0.5 - grab.plumb_angle())
	digger.target_angles["bucket"] = grab.plumb_angle() + 0.4 * toward
	await _ticks(180)
	var tilted_up: Vector3 = digger.stick.global_basis.inverse() * grab.up()
	var bucket_from: float = digger._joint_angle("bucket")
	digger.target_angles["bucket"] = grab.plumb_angle()
	await _ticks(240)
	var level_up: Vector3 = digger.stick.global_basis.inverse() * grab.up()
	var tilt := absf(atan2(tilted_up.z, tilted_up.y) - atan2(level_up.z, level_up.y))
	var joint_moved := absf(bucket_from - digger._joint_angle("bucket"))
	if absf(tilt - joint_moved) > 0.03 or joint_moved < 0.3:
		_fail(5, "the bucket joint turned %.2f rad, the grab tilted %.2f (throat %.2f m above ground, touching %s)" % [joint_moved, tilt,
			grab.throat().y - sandbox.earth.surface_height(grab.throat()), str(grab.touching().map(func(b): return str(b.name)))])
		return
	report.append("tilts with the knuckle (%.2f rad for %.2f)" % [tilt, joint_moved])
	var plumb: float = grab.up().dot(Vector3.UP)
	if plumb < 0.97:
		_fail(5, "pointed down, the grab is %.0f deg off" % rad_to_deg(acos(clampf(plumb, -1.0, 1.0))))
		return
	for child in digger.bucket.get_children():
		if child is CollisionShape3D and not (child as CollisionShape3D).disabled \
				and not grab._hanger_shapes.has(child):
			_fail(6, "the bucket's own shell still collides")
			return
	var kg: float = digger.bucket.mass
	for body in grab.bodies():
		kg += body.mass
	if absf(kg - 430.0) > 1.0:
		_fail(7, "the grab weighs %.0f kg" % kg)
		return
	report.append("points down within %.1f deg, %.0f kg" % [rad_to_deg(acos(clampf(plumb, -1.0, 1.0))), kg])
	# 3. Close and open on the lever; it holds where it is left.
	grab.command_override = Vector2(1.0, 0.0)
	await _ticks(300)
	var closed: float = grab.open_fraction()
	grab.command_override = Vector2(-1.0, 0.0)
	await _ticks(130)
	grab.command_override = Vector2(0.0, 0.0)
	await _ticks(10)
	var part: float = grab.open_fraction()
	await _ticks(120)
	var held: float = grab.open_fraction()
	grab.command_override = Vector2(-1.0, 0.0)
	await _ticks(300)
	var opened: float = grab.open_fraction()
	if closed > 0.08 or opened < 0.92 or absf(held - part) > 0.03 or part < 0.2 or part > 0.9:
		_fail(8, "jaws: closed %.2f, part %.2f then %.2f, open %.2f" % [closed, part, held, opened])
		return
	report.append("jaws close to %.2f, open to %.2f, hold at %.2f" % [closed, opened, held])
	# 4. Rotate, and hold where let go.
	grab.command_override = Vector2(0.0, 1.0)
	await _ticks(240)
	var turned: float = grab.rotation_rad()
	grab.command_override = Vector2(0.0, 0.0)
	await _ticks(30)
	var stopped: float = grab.rotation_rad()
	await _ticks(120)
	var drift := absf(wrapf(grab.rotation_rad() - stopped, -PI, PI))
	if absf(turned) < 1.2 or drift > 0.05:
		_fail(9, "rotator turned %.2f rad in 2 s, drifted %.3f after" % [turned, drift])
		return
	report.append("rotates %.0f deg in 2 s, holds within %.1f deg" % [rad_to_deg(absf(turned)), rad_to_deg(drift)])
	grab.command_override = Vector2(0.0, -1.0)
	await _ticks(240)
	grab.command_override = Vector2(0.0, 0.0)
	await _ticks(60)
	# 5a. A shed post, closed round: carried in the closed tines, lifted,
	# and dropped when they open.
	var shed = sandbox.demolition
	var beam: RigidBody3D = null
	for id in shed.parts:
		var size: Array = shed.parts[id]["collision_box_m"]
		var longest := maxf(size[0], maxf(size[1], size[2]))
		if str(shed.parts[id]["salvage_type"]) != "<null>" and longest > 2.5 and longest < 4.0 \
				and float(shed.parts[id]["mass_kg"]) > 30.0 and not bool(shed.parts[id]["fixed"]):
			beam = shed.bodies[id]
			break
	if beam == null:
		_fail(10, "no timber to lift")
		return
	shed.release(str(beam.get_meta("shed_piece_id")))
	await physics_frame
	beam.freeze = false
	beam.gravity_scale = 0.0
	beam.global_transform = _across(grab, shed.parts[str(beam.get_meta("shed_piece_id"))]["collision_box_m"], grab.throat())
	beam.linear_velocity = Vector3.ZERO
	beam.angular_velocity = Vector3.ZERO
	grab.command_override = Vector2(1.0, 0.0)
	await _ticks(300)
	grab.command_override = Vector2(0.0, 0.0)
	beam.gravity_scale = 1.0
	await _ticks(120)
	var start_y := beam.global_position.y
	for _i in 120:
		digger._advance_target("boom", 0.2 / 120.0)
		await physics_frame
	await _ticks(240)
	var still_in := beam.global_position.distance_to(grab.throat())
	if still_in > 0.5 or beam.global_position.y < start_y + 0.05:
		_fail(11, "the %.0f kg post fell out of the closed grab: %.2f m from the throat, lifted %.2f m" % [beam.mass, still_in, beam.global_position.y - start_y])
		return
	report.append("carried a %.0f kg post in the closed tines, lifted %.2f m" % [beam.mass, beam.global_position.y - start_y])
	grab.command_override = Vector2(-1.0, 0.0)
	await _ticks(240)
	var fell: float = beam.global_position.distance_to(grab.throat())
	if fell < 0.5:
		_fail(12, "opened, the post stayed %.2f m from the throat" % fell)
		return
	report.append("opened, it dropped")
	# 5b. A bulky load, an 800 kg block 0.8 m on a side: squeezed between
	# the jaws and held by friction alone.
	var crate := RigidBody3D.new()
	crate.name = "TestBlock800"
	crate.mass = 800.0
	crate.collision_layer = 1
	crate.collision_mask = 3
	var rough := PhysicsMaterial.new()
	rough.friction = 0.8
	crate.physics_material_override = rough
	var block_shape := CollisionShape3D.new()
	var block_box := BoxShape3D.new()
	block_box.size = Vector3(0.8, 0.8, 0.8)
	block_shape.shape = block_box
	crate.add_child(block_shape)
	sandbox.add_child(crate)
	await _ticks(60)
	crate.gravity_scale = 0.0
	crate.global_transform = Transform3D(grab.head.global_basis.orthonormalized(), grab.throat())
	crate.linear_velocity = Vector3.ZERO
	crate.angular_velocity = Vector3.ZERO
	grab.command_override = Vector2(1.0, 0.0)
	var squeezed := false
	for _i in 360:
		await physics_frame
		crate.linear_velocity = Vector3.ZERO
		crate.angular_velocity = Vector3.ZERO
		if grab.gripped().has(crate) and grab.squeeze > 0.6:
			squeezed = true
			break
	grab.command_override = Vector2(0.0, 0.0)
	if not squeezed:
		_fail(13, "never squeezed the crate (squeeze %.2f, touching %d, jaws %.2f/%.2f) crate at %s in the head frame, layers %d/%d, frozen %s, shapes %s" % [grab.squeeze, grab.touching().size(), grab.opening(0), grab.opening(1),
			str(grab.head.to_local(crate.global_position).snappedf(0.01)), crate.collision_layer, crate.collision_mask, crate.freeze,
			str(crate.get_children().filter(func(c): return c is CollisionShape3D).map(func(c): return str(c.shape.get("size")) + ("off" if c.disabled else "")))])
		return
	await _ticks(30)
	var held_at: Vector3 = grab.head.to_local(crate.global_position)
	crate.gravity_scale = 1.0
	var squeeze_trace := []
	for t in 240:
		await physics_frame
		if t % 30 == 0:
			squeeze_trace.append("%.2f/%.2f,%.2f" % [grab.squeeze, grab.opening(0), grab.opening(1)])
	var slid: float = grab.head.to_local(crate.global_position).distance_to(held_at)
	# Held by the squeeze, not sat in the closed tines: the clamp is still on.
	if slid > 0.15 or not grab.gripped().has(crate) or grab.squeeze < 0.3:
		_fail(14, "the %.0f kg block slipped %.2f m in the jaws (squeeze %.2f) trace %s" % [crate.mass, slid, grab.squeeze, str(squeeze_trace)])
		return
	report.append("held an %.0f kg block by friction alone (squeeze %.2f, slipped %.0f mm)" % [crate.mass, grab.squeeze, slid * 1000.0])
	grab.command_override = Vector2(-1.0, 0.0)
	await _ticks(240)
	grab.command_override = Vector2(0.0, 0.0)
	crate.queue_free()
	# 6. A standing rail of the shed, pinched at the tips and pulled out.
	var standing := ""
	for id in shed.parts:
		if not shed.down.has(id) and not bool(shed.parts[id]["fixed"]) \
				and str(id).begins_with("wall_rail"):
			standing = id
			break
	if standing == "":
		_fail(15, "no standing rail to pull")
		return
	var rail: RigidBody3D = shed.bodies[standing]
	await physics_frame
	# Still frozen, so standing; moved into the open jaws, as if the grab had
	# been brought to it.
	rail.global_transform = _across(grab, shed.parts[standing]["collision_box_m"], grab.tips())
	grab.command_override = Vector2(1.0, 0.0)
	await _ticks(240)
	grab.command_override = Vector2(0.0, 0.0)
	var pulled := false
	for _i in 360:
		digger._advance_target("boom", 0.25 / 360.0)
		await physics_frame
		if shed.down.has(standing):
			pulled = true
			break
	if not pulled:
		_fail(16, "pinched and pulled, %s stayed standing (squeeze %.2f, gripped %s, touching %d)" % [standing, grab.squeeze, grab.gripped().has(rail), grab.touching().size()])
		return
	report.append("pulled %s out of the shed" % standing)
	grab.command_override = Vector2(-1.0, 0.0)
	await _ticks(240)
	grab.command_override = Vector2(0.0, 0.0)
	# 7. The car, squeezed: it takes damage, the grab none.
	var car: RigidBody3D = sandbox.car
	var cd = sandbox.damages[2]
	var ed = sandbox.damages[1]
	cd.restore({})
	ed.restore({})
	await physics_frame
	var roof: Vector3 = grab.head.to_global(Vector3(0, -0.6, 0) * grab.SIZE)
	car.global_transform = Transform3D(Basis(Vector3.UP, grab.head.global_basis.get_euler().y), roof + Vector3.DOWN * 1.55)
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	await _ticks(60)
	grab.command_override = Vector2(1.0, 0.0)
	var crushed := false
	for _i in 480:
		await physics_frame
		if cd.damage > 0.5:
			crushed = true
			break
	grab.command_override = Vector2(-1.0, 0.0)
	if not crushed:
		_fail(17, "closed on the car: car %.1f%%, squeeze %.2f, touching car %s" % [cd.damage, grab.squeeze, grab.touching().has(car)])
		return
	await _ticks(120)
	if ed.damage > 0.0:
		_fail(18, "the grab hurt the excavator: %.1f%%" % ed.damage)
		return
	report.append("squeezed the car: +%.1f%%, excavator 0%%" % cd.damage)
	grab.command_override = Vector2(0.0, 0.0)
	# 8. Off again: the bucket back as it was.
	sandbox.cycle_tool()
	await _ticks(30)
	if sandbox.tool_name() != "bucket" or grab.mounted or digger.grab_mode:
		_fail(19, "M after the grab gave %s" % sandbox.tool_name())
		return
	for child in digger.bucket.get_children():
		if child is CollisionShape3D and (child as CollisionShape3D).disabled:
			_fail(20, "the bucket came back without its shell")
			return
	if absf(digger.bucket.mass - sandbox.bucket_empty_mass) > 1.0 or not grab.bodies().is_empty():
		_fail(21, "bucket back at %.0f kg, %d grab bodies left" % [digger.bucket.mass, grab.bodies().size()])
		return
	report.append("bucket back at %.0f kg" % digger.bucket.mass)
	print("GRAB PASS " + " | ".join(report))
	MEMORY.forget()
	quit(0)
