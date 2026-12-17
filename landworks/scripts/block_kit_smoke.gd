# Interlocking blocks: the catalogue, forgiving placement, and an interlock
# that resists a topple to a point and then lets go.
#
# This runs on a bare floor rather than in the sandbox, so what it measures is
# the block mechanics and nothing else. Every placement below goes through the
# game's own rule - the blocks are put down roughly and the yard decides - and
# every joint is a real Jolt constraint. Nothing here asserts on a scripted
# attachment or a transform written by the test.
#
# The topple gates run a LOOSE CONTROL COLUMN alongside the interlocked one:
# same blocks, same stack, same impulse, no joints. A number saying the
# interlocked column survived is worth nothing on its own, because a column
# that was never going to fall survives too. The control is what makes the
# comparison mean anything.
extends SceneTree

const MEMORY = preload("res://landworks/scripts/site_memory.gd")
const YARD = preload("res://landworks/scripts/block_yard.gd")
const KIT = preload("res://landworks/scripts/block_kit.gd")
const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")

const TICK := 1.0 / 120.0
var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _floor(parent: Node) -> StaticBody3D:
	var ground := StaticBody3D.new()
	ground.name = "BenchFloor"
	ground.collision_layer = 1
	ground.collision_mask = 3
	var shape := BoxShape3D.new()
	shape.size = Vector3(80.0, 1.0, 80.0)
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(0.0, -0.5, 0.0)
	ground.add_child(col)
	var phys := PhysicsMaterial.new()
	phys.friction = 0.92
	phys.bounce = 0.0
	ground.physics_material_override = phys
	parent.add_child(ground)
	return ground

func _step(yard: Node, ticks: int) -> void:
	for _i in range(ticks):
		await physics_frame
		if yard != null:
			yard.step(TICK)

# A SUSTAINED push, which is what a bucket or a blade does.
#
# The first version of the topple gates used an impulse on the top block
# instead, and it measured the wrong thing entirely: 2,600 N-s on a 205 kg
# block is 12.7 m/s, so it sheared the top block off and threw it ten metres
# while the three blocks underneath stood there untouched. A column goes over
# because something leans on it, and the moment that puts about its base is
# the whole point.
func _push(yard: Node, bodies: Array, force: Vector3, ticks: int) -> void:
	for _i in range(ticks):
		for item in bodies:
			if is_instance_valid(item):
				var body: RigidBody3D = item
				body.apply_central_force(force)
		await physics_frame
		if yard != null:
			yard.step(TICK)

# A free-standing stack with no yard and no joints: the control.
func _loose_column(parent: Node, kind: String, high: int, at: Vector3) -> Array:
	var made: Array = []
	var size: Vector3 = KIT.size_of(kind)
	for level in range(high):
		var body: RigidBody3D = KIT.build(kind)
		parent.add_child(body)
		body.global_position = at + Vector3(0.0,
			size.y * (0.5 + float(level)), 0.0)
		made.append(body)
	return made

func _tallest(bodies: Array) -> float:
	var top := -INF
	for item in bodies:
		if is_instance_valid(item):
			var body: RigidBody3D = item
			top = maxf(top, body.global_position.y)
	return top

func _spread(bodies: Array, centre: Vector3) -> float:
	var worst := 0.0
	for item in bodies:
		if is_instance_valid(item):
			var body: RigidBody3D = item
			var gap: Vector3 = body.global_position - centre
			gap.y = 0.0
			worst = maxf(worst, gap.length())
	return worst

func _run() -> void:
	var stage := Node3D.new()
	stage.name = "BlockBench"
	root.add_child(stage)
	_floor(stage)
	var yard = YARD.new()
	yard.name = "BlockYard"
	stage.add_child(yard)
	await physics_frame

	# ---------------------------------------------------- the catalogue ---
	# Every block must be a whole number of studs and courses, because the
	# lattice is what placement snaps to: a size that is not on the lattice
	# can never land on it, so it would look placed and refuse to interlock.
	for kind in KIT.SERIES:
		var size: Vector3 = KIT.size_of(kind)
		var studs: Vector2i = KIT.studs_of(kind)
		check(absf(size.x / KIT.PITCH - roundf(size.x / KIT.PITCH)) < 0.0001,
			"%s is not a whole number of studs across x" % kind)
		check(absf(size.z / KIT.PITCH - roundf(size.z / KIT.PITCH)) < 0.0001,
			"%s is not a whole number of studs across z" % kind)
		check(absf(size.y / KIT.COURSE - roundf(size.y / KIT.COURSE)) < 0.0001,
			"%s is not a whole number of courses high" % kind)
		check(absf(float(studs.x) * KIT.PITCH - size.x) < 0.0001,
			"%s stud grid does not span its own width" % kind)
		var mass: float = KIT.mass_of(kind)
		check(absf(mass - size.x * size.y * size.z * KIT.DENSITY) < 0.01,
			"%s mass does not match its own volume" % kind)
		# It has to be liftable. A block the machine cannot pick up is not a
		# block anything can be built with, and the field cases put a lift of
		# 1,000 kg at the top of what this machine handles.
		check(mass <= 1000.0, "%s at %.0f kg is past what the machine lifts"
			% [kind, mass])
	print("BLOCK_CATALOGUE pitch_m=", KIT.PITCH, " kinds=", KIT.SERIES.size(),
		" heaviest_kg=", KIT.mass_of("Block_Full"))

	# ------------------------------------------- forgiving placement ---
	var base: RigidBody3D = yard.add_block("Block_Full", Vector3(0.0, 0.40, 0.0))
	await _step(yard, 60)
	check(is_instance_valid(base), "The yard would not make a block")
	var base_rest := base.global_transform

	# Released off square by 140 mm and 12 degrees, which is about what an
	# eight-tonne machine on a strap actually manages.
	var miss := Vector3(0.14, 0.0, -0.11)
	var placed: RigidBody3D = yard.add_block("Block_Half",
		base.global_position + Vector3(0.0, 0.60, 0.0) + miss, deg_to_rad(12.0))
	await _step(yard, 90)
	var lattice_error := INF
	if is_instance_valid(placed):
		var local: Vector3 = base_rest.affine_inverse() * placed.global_position
		lattice_error = Vector2(
			local.x - roundf(local.x / KIT.PITCH) * KIT.PITCH,
			local.z - roundf(local.z / KIT.PITCH) * KIT.PITCH).length()
	check(yard.locks_on(placed) >= 1,
		"A block dropped 140 mm and 12 degrees off did not interlock")
	check(lattice_error < 0.006,
		"Placed block sits %.3f m off the lattice" % lattice_error)
	var squared: float = rad_to_deg(absf(wrapf(
		placed.global_transform.basis.get_euler(EULER_ORDER_YXZ).y
		- base_rest.basis.get_euler(EULER_ORDER_YXZ).y, -PI, PI)))
	check(squared < 0.6, "Placed block is still %.1f degrees off square" % squared)
	print("BLOCK_PLACEMENT forgiven_miss_m=", miss.length(),
		" lattice_error_m=", lattice_error, " off_square_deg=", squared,
		" interlocks=", yard.locks_on(placed))

	# It must REFUSE things that are not placements. Overhanging with no
	# bearing, and arriving fast, are both wrong for different reasons.
	var overhang: RigidBody3D = yard.add_block("Block_Cube",
		base.global_position + Vector3(2.60, 0.60, 0.0))
	await _step(yard, 40)
	check(yard.locks_on(overhang) == 0,
		"A block hanging clear of the one below interlocked with it anyway")
	if is_instance_valid(overhang):
		overhang.queue_free()
	await _step(yard, 5)

	var thrown: RigidBody3D = yard.add_block("Block_Cube",
		base.global_position + Vector3(0.0, 1.40, 0.0))
	# Held at speed for several times the placement stagger. A single tick
	# would have passed this gate for the wrong reason the moment placement
	# stopped being searched for on every tick: not because the yard refused a
	# block travelling at 4 m/s, but because it never looked at it.
	for _held_fast in range(YARD.PLACE_EVERY * 3):
		thrown.linear_velocity = Vector3(0.0, 0.0, 4.0)
		await physics_frame
		yard.step(TICK)
	check(yard.locks_on(thrown) == 0, "A block moving at 4 m/s was placed")
	if is_instance_valid(thrown):
		thrown.queue_free()
	await _step(yard, 5)

	# --------------------------------------- the interlock holds load ---
	# Shove the upper block hard enough to slide it off a plain stack.
	var before: Transform3D = base.global_transform.affine_inverse() * placed.global_transform
	placed.apply_central_impulse(Vector3(0.0, 0.0, 420.0))
	await _step(yard, 90)
	var after: Transform3D = base.global_transform.affine_inverse() * placed.global_transform
	var slid: float = (after.origin - before.origin).length()
	check(yard.locks_on(placed) >= 1,
		"The interlock let go under a shove it should have carried")
	check(slid < 0.05, "Interlocked block shifted %.3f m under load" % slid)
	print("BLOCK_INTERLOCK shift_under_load_m=", slid,
		" still_locked=", yard.locks_on(placed))

	# ------------------------------------------- lifting breaks it ---
	var cut_before: int = yard.cut
	var broken_before: int = yard.broken
	yard.step(TICK, placed)
	check(yard.locks_on(placed) == 0,
		"A block on the strap kept its interlocks, so it cannot be lifted out")
	check(yard.cut > cut_before,
		"Cutting an interlock to lift a block was not counted as a cut")
	check(yard.broken == broken_before,
		"Lifting a block out was counted as the interlock failing")
	print("BLOCK_LIFT cut=", yard.cut, " broken=", yard.broken)
	for leftover in yard.blocks.duplicate():
		if is_instance_valid(leftover):
			leftover.queue_free()
	await _step(yard, 10)
	yard.blocks.clear()
	yard.release_all()

	# ------------------------------------------- the running bond ---
	# A block laid across the joint between two below it must take hold of
	# BOTH. That cross-linking is the structural claim the whole feature rests
	# on - it is what makes a wall one body instead of a row of independent
	# columns - and it was asserted in a comment long before anything measured
	# it.
	var bond_z := 6.0
	var low: Vector3 = KIT.size_of("Block_Low")
	var left: RigidBody3D = yard.add_block("Block_Low",
		Vector3(-low.x * 0.5, low.y * 0.5, bond_z))
	var right: RigidBody3D = yard.add_block("Block_Low",
		Vector3(low.x * 0.5, low.y * 0.5, bond_z))
	await _step(yard, 90)
	# Laid across the joint, half a block over, and 90 mm out as usual.
	var bridge: RigidBody3D = yard.add_block("Block_Low",
		Vector3(0.09, low.y * 1.5 + 0.05, bond_z - 0.07))
	await _step(yard, 120)
	check(yard.locks_on(bridge) == 2,
		"A block bridging two below it took %d interlocks, not 2"
			% yard.locks_on(bridge))
	print("BLOCK_BOND bearing_each_m=", low.x * 0.5,
		" interlocks_on_bridge=", yard.locks_on(bridge),
		" total=", yard.lock_count())
	for item in [left, right, bridge]:
		if is_instance_valid(item):
			yard.release(item, false)
			item.queue_free()
	# The yard drops freed blocks from its own list on the next step.
	await _step(yard, 10)

	# ------------------------------------------------ topple: control ---
	# Two identical four-high columns, 6 m apart so neither can touch the
	# other. One is interlocked by the yard; the other has no joints at all.
	var locked_at := Vector3(-3.0, 0.0, 0.0)
	var loose_at := Vector3(3.0, 0.0, 0.0)
	var kind := "Block_Cube"
	var cube: Vector3 = KIT.size_of(kind)
	var locked: Array = []
	for level in range(4):
		locked.append(yard.add_block(kind, locked_at + Vector3(0.0,
			cube.y * (0.5 + float(level)), 0.0)))
	var loose := _loose_column(stage, kind, 4, loose_at)
	await _step(yard, 150)
	check(yard.lock_count() >= 3,
		"A four-high column came out with %d interlocks" % yard.lock_count())
	print("BLOCK_COLUMN interlocks=", yard.lock_count(),
		" locked_top_m=", _tallest(locked), " loose_top_m=", _tallest(loose))

	# The two forces below are worked out from the column, not picked to make
	# the gate pass, and from the catalogue's own masses so a density change
	# moves them with it. For four cubes of mass m, w wide and h high each:
	#   tipping the whole column about its base edge needs
	#     4m * g * (w/2) / 4h   at the top;
	#   sliding the top block off a LOOSE stack needs
	#     0.74 * m * g.
	# A push between those two figures separates the cases exactly: the loose
	# column loses its top block and the interlocked one must not move,
	# because an interlocked block cannot slide off on its own. At 550 kg/m3
	# that is 1,022 N to slide and 1,381 N to tip, so the hold is 1,202 N.
	var cube_kg: float = KIT.mass_of(kind)
	var tip_n: float = 4.0 * cube_kg * 9.81 * (cube.x * 0.5) / (cube.y * 4.0)
	var slide_n: float = 0.74 * cube_kg * 9.81
	var hold := Vector3(0.0, 0.0, (tip_n + slide_n) * 0.5)
	await _push(yard, [locked[3]], hold, 120)
	await _push(yard, [loose[3]], hold, 120)
	await _step(yard, 180)
	var locked_spread: float = _spread(locked, locked_at)
	var loose_spread: float = _spread(loose, loose_at)
	check(_tallest(locked) > cube.y * 3.0,
		"Interlocked column lost height under a push a wall should carry")
	check(yard.lock_count() >= 3,
		"A push below the tipping moment broke the interlock: %d left"
			% yard.lock_count())
	check(locked_spread < loose_spread * 0.5,
		"The interlocked column moved as far as the loose one: %.3f vs %.3f"
			% [locked_spread, loose_spread])
	print("BLOCK_LOAD after_hold peak_joint_N=", yard.peak_load_n)
	print("BLOCK_SHOVE force_N=", hold.z,
		" locked_spread_m=", locked_spread, " loose_spread_m=", loose_spread,
		" locked_top_m=", _tallest(locked), " loose_top_m=", _tallest(loose),
		" interlocks=", yard.lock_count())

	# ----------------------------------- topple: it still goes over ---
	# Past the tipping moment. It must go over, and it must come APART on the
	# way down rather than landing as one casting.
	# Thirty per cent past the tipping force, as 3,100 N was on the 950 kg/m3
	# blocks this was first written for.
	var shove := Vector3(0.0, 0.0, tip_n * 1.3)
	yard.peak_load_n = 0.0
	var locks_before: int = yard.lock_count()
	var broken_before_topple: int = yard.broken
	await _push(yard, [locked[3]], shove, 150)
	await _step(yard, 360)
	var standing: int = 0
	for item in locked:
		if is_instance_valid(item):
			var body: RigidBody3D = item
			if body.global_transform.basis.y.angle_to(Vector3.UP) < deg_to_rad(20.0) \
					and body.global_position.y > cube.y:
				standing += 1
	# What matters is that the interlock FAILED and the stack stopped being one
	# piece - not the joint count afterwards. A collapse does not have to take
	# the whole column: here the top courses shear away, which relieves the
	# moment on the ones below, and the stub settles back upright, exactly as a
	# real block wall sheds its top courses first. Blocks that then land square
	# on something level re-interlock, which is the same rule that placed them
	# in the first place and is how the heap gets rebuilt.
	check(yard.lock_count() < locks_before,
		"The column went over with every joint intact: %d of %d survived"
			% [yard.lock_count(), locks_before])
	check(yard.broken - broken_before_topple >= 2,
		"A topple broke only %d joints"
			% (yard.broken - broken_before_topple))
	# At least one joint must have gone on MEASURED LOAD and not on the lean
	# backstop. Without this the rating could drift up to a figure nothing
	# ever reaches, the gates would all still pass, and the interlock would
	# quietly be a lean rule again - which is exactly what happened at the
	# first attempt.
	check(yard.last_break_n > 0.0,
		"Nothing broke on measured force: the whole topple came off the lean"
			+ " backstop, so the %.0f N rating is doing nothing"
			% yard.SHEAR_RATING_N)
	check(yard.last_break_n >= yard.SHEAR_RATING_N,
		"A joint broke below its own rating")
	check(_tallest(locked) < cube.y * 2.5,
		"The column did not come down: top still at %.2f m" % _tallest(locked))
	check(_spread(locked, locked_at) > cube.x,
		"The blocks landed in a heap rather than coming apart")
	print("BLOCK_LOAD after_topple peak_joint_N=", yard.peak_load_n,
		" broke_at_N=", yard.last_break_n)
	print("BLOCK_TOPPLE force_N=", shove.z, " interlocks=", yard.lock_count(),
		" broken=", yard.broken, " top_m=", _tallest(locked),
		" spread_m=", _spread(locked, locked_at), " still_upright=", standing)
	print(yard.report())

	stage.queue_free()
	await _step(null, 5)

	# ------------------------------------------------ in the sandbox ---
	# The bench above proves the mechanics. This proves the WIRING, which is a
	# different thing and the part that actually ships: the starting wall has
	# to interlock on its own once it settles, the blocks have to be in the
	# list the lifting strap searches, and the global reset has to survive a
	# yard full of constrained bodies.
	# A game open on this machine saves its site every half minute, and the
	# bench above takes longer than that: forget it here, or this world opens
	# on the player's yard instead of the starting one.
	MEMORY.forget()
	var world = WORLD.instantiate()
	root.add_child(world)
	await _step(null, 420)
	var bay = world.block_yard
	check(bay != null, "The sandbox built no block yard")
	check(bay.lock_count() >= 4,
		"The starting wall settled with %d interlocks, not the 4 a two-course"
			% bay.lock_count() + " running bond makes")
	var in_props := 0
	for block in bay.blocks:
		if block in world.props:
			in_props += 1
	check(in_props == bay.blocks.size(),
		"%d of %d blocks are missing from the loose-load list, so the strap"
			% [bay.blocks.size() - in_props, bay.blocks.size()]
			+ " cannot see them")
	var stocked: int = bay.blocks.size()
	print("BLOCK_SANDBOX blocks=", bay.blocks.size(), " interlocks=", bay.lock_count(),
		" in_prop_list=", in_props, " props_total=", world.props.size())

	# The spawn key.
	var stock_before: int = bay.blocks.size()
	var said: String = world._spawn_block()
	await _step(null, 150)
	check(bay.blocks.size() == stock_before + 1,
		"The spawn key did not add a block")
	check(bay.blocks[bay.blocks.size() - 1] in world.props,
		"A spawned block was never added to the loose-load list")
	print("BLOCK_SPAWN said=\"", said, "\" blocks=", bay.blocks.size())

	# Clearing the bay. The starting wall and stock come back - all of it, the
	# wall, the loose four and the extra stock round the field - and the new
	# blocks have to rejoin the reset snapshot: without that, clearing once
	# quietly took the blocks out of the global reset for the rest of the
	# session.
	var cleared: String = world._clear_blocks()
	check(bay.blocks.size() == stocked,
		"Clearing the bay left %d blocks, not the %d it starts with"
			% [bay.blocks.size(), stocked])
	var snapshotted := 0
	var listed := 0
	for block in bay.blocks:
		if world.start_state.has(block):
			snapshotted += 1
		if block in world.props:
			listed += 1
	check(snapshotted == bay.blocks.size(),
		"%d restocked blocks are missing from the reset snapshot"
			% (bay.blocks.size() - snapshotted))
	check(listed == bay.blocks.size(),
		"%d restocked blocks are missing from the loose-load list"
			% (bay.blocks.size() - listed))
	await _step(null, 420)
	check(bay.lock_count() >= 4,
		"The restocked wall did not interlock: %d joints" % bay.lock_count())
	print("BLOCK_CLEAR said=\"", cleared, "\" blocks=", bay.blocks.size(),
		" in_snapshot=", snapshotted, " interlocks=", bay.lock_count())

	# The global reset, with the wall interlocked. Every joint must be cut
	# before anything is placed back, and the wall must come back together
	# afterwards by the yard's own rule rather than staying loose.
	var locks_at_reset: int = bay.lock_count()
	world.reset_machines()
	check(bay.lock_count() == 0,
		"Reset left %d interlocks standing while it teleported the blocks home"
			% bay.lock_count())
	await _step(null, 420)
	check(bay.lock_count() >= 4,
		"The wall did not interlock again after a reset: %d joints"
			% bay.lock_count())
	var adrift := 0
	for block in bay.blocks:
		if is_instance_valid(block) and block.global_position.y < -1.0:
			adrift += 1
	check(adrift == 0, "%d blocks fell out of the world after a reset" % adrift)
	print("BLOCK_RESET locks_before=", locks_at_reset,
		" locks_after_settle=", bay.lock_count(), " adrift=", adrift)
	print(bay.report())

	# ------------------------------------------------ a full bay ---
	# The cap went from 28 to 120, and three things had to change for that to
	# be more than a number: placement stopped scanning every block against
	# every other, settled blocks sleep, and the interlock bookkeeping has to
	# hold up. Fill the bay and check all three.
	#
	# The yard starts with 20 blocks (109 until 2026-12-18), loose stock
	# spread round the field. The stock is taken away first - joints cut, out of the strap's list - so
	# the wall laid here is most of the cap and the interlock count means
	# something.
	for block in bay.blocks.duplicate():
		bay.release(block, false)
		world.props.erase(block)
		block.queue_free()
	await _step(null, 5)
	check(bay.blocks.is_empty(), "%d blocks survived clearing the bay for the wall"
		% bay.blocks.size())
	var wall_at: Vector3 = world.BLOCK_BAY + Vector3(0.0, 0.0, 4.0)
	var course_size: Vector3 = KIT.size_of("Block_Low")
	var want: int = bay.MAX_BLOCKS - bay.blocks.size()
	var laid := 0
	for course in range(12):
		for along in range(12):
			if laid >= want:
				break
			var stagger: float = course_size.x * 0.5 * float(course % 2)
			var made: RigidBody3D = bay.add_block("Block_Low", wall_at
				+ Vector3(course_size.x * float(along) - 5.0 + stagger,
					course_size.y * (0.5 + float(course)) + 0.02, 0.0))
			if made == null:
				break
			world.props.append(made)
			laid += 1
	await _step(null, 600)
	var asleep := 0
	for block in bay.blocks:
		if is_instance_valid(block) and block.sleeping:
			asleep += 1
	check(bay.blocks.size() >= 100,
		"The bay holds only %d blocks" % bay.blocks.size())
	check(bay.blocks.size() <= bay.MAX_BLOCKS,
		"The bay went past its own cap: %d" % bay.blocks.size())
	check(bay.lock_count() >= 40,
		"A six-course wall of %d blocks made only %d interlocks"
			% [laid, bay.lock_count()])
	# Most of a settled wall must be asleep, or the cap is a number the frame
	# budget cannot actually afford.
	check(asleep >= bay.blocks.size() / 2,
		"Only %d of %d settled blocks are asleep"
			% [asleep, bay.blocks.size()])
	var fell := 0
	for block in bay.blocks:
		if is_instance_valid(block) and block.global_position.y < -1.0:
			fell += 1
	check(fell == 0, "%d blocks fell out of the world" % fell)
	print("BLOCK_SCALE laid=", laid, " blocks=", bay.blocks.size(),
		" interlocks=", bay.lock_count(), " asleep=", asleep,
		" cap=", bay.MAX_BLOCKS)
	print(bay.report())

	for failure in failures: push_error(failure)
	print("BLOCK_KIT ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)

func _initialize() -> void:
	call_deferred("_run")
