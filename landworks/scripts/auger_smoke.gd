# The post-hole auger (auger_tool.gd): it goes on in the bucket's place,
# bores a hole when it turns and not when it does not, holds the machine up
# on the ground it is pushed into, throws its spoil round the hole when it
# is spun out, and gives the bucket back when it comes off. Nothing is made
# or lost. Then on the machine itself: lowered on the boom, spinning, it
# bores where the arm puts it.
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")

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

func _run() -> void:
	MEMORY.forget()
	var world = WORLD.instantiate()
	root.add_child(world)
	await frames(240)
	var earth: Node3D = world.earth
	var auger: Node3D = world.auger
	check(auger != null, "There is no auger in the world")
	if auger == null:
		_finish()
		return
	var digger = world.digger
	auger.mount(true)
	await frames(10)
	check(digger.auger_mode and auger.visible, "The auger did not go on")
	var bucket_shown := 0
	for node in digger.bucket.find_children("*", "GeometryInstance3D", true, false):
		# The quick hitch stays on the dipper for every tool.
		if (node as GeometryInstance3D).visible and not node.has_meta("quick_hitch"):
			bucket_shown += 1
	check(bucket_shown == 0, "The bucket still shows with the auger on: %d pieces" % bucket_shown)

	# --- 1. boring ---
	var spot := Vector3(-14.0, 0.0, -32.0)
	var collar: float = earth.surface_height(spot)
	var mass0: Dictionary = earth.mass_totals()
	auger.spin_override = 1.0
	var tip_y := collar + 0.15
	for _n in 120 * 8:
		tip_y = maxf(tip_y - 0.15 / 120.0, collar - 1.0)
		auger.tip_override = Vector3(spot.x, tip_y, spot.z)
		await physics_frame
	var depth: float = collar - earth.surface_height(spot)
	check(depth > 0.85, "The auger did not bore down: %.2f m" % depth)
	check(auger.bored_m3 > 0.05, "Nothing came out of the hole: %.3f m3" % auger.bored_m3)
	# --- 2. spun out: the spoil goes round the hole ---
	for _n in 120 * 3:
		tip_y = minf(tip_y + 0.6 / 120.0, collar + 0.6)
		auger.tip_override = Vector3(spot.x, tip_y, spot.z)
		await physics_frame
	await frames(240)
	# The highest ground in a ring round the hole, against what was there.
	var ring := -INF
	for k in 12:
		var a := TAU * k / 12.0
		for r in [0.7, 1.0, 1.3]:
			var p := spot + Vector3(cos(a), 0, sin(a)) * float(r)
			ring = maxf(ring, earth.surface_height(p) - collar)
	var mass1: Dictionary = earth.mass_totals()
	var drift := 0.0
	for key in mass0:
		drift = maxf(drift, absf(float(mass1.get(key, 0.0)) - float(mass0[key])))
	check(auger.carried_m3 < 0.002, "The flights kept their load: %.3f m3" % auger.carried_m3)
	# Thrown out loose, it bulks: more volume than the bank it came from,
	# the same mass (checked below).
	check(auger.spoiled_m3 >= auger.bored_m3 * 0.98 and auger.spoiled_m3 < auger.bored_m3 * 1.35,
		"Spoil %.3f m3 against %.3f bored" % [auger.spoiled_m3, auger.bored_m3])
	check(ring > 0.03, "No spoil round the hole: %+.3f m" % ring)
	check(drift < 1.0, "Boring made or lost %.2f kg of soil" % drift)
	var held: float = collar - earth.surface_height(spot)
	check(held > 0.6, "The hole did not stand: %.2f m left of %.2f" % [held, depth])
	print("AUGER bore depth_m=%.2f held_m=%.2f bored_m3=%.3f spoil_m3=%.3f ring_m=%.3f mass_drift_kg=%.3f" % [
		depth, held, auger.bored_m3, auger.spoiled_m3, ring, drift])

	# --- 3. not turning, it does not go in ---
	var still := Vector3(-11.0, 0.0, -32.0)
	var top: float = earth.surface_height(still)
	var bored_before: float = auger.bored_m3
	auger.spin_override = 0.0
	await frames(120)
	var most_push := 0.0
	for _n in 120:
		auger.tip_override = Vector3(still.x, top - 0.08, still.z)
		await physics_frame
		most_push = maxf(most_push, auger.push_n)
	check(auger.bored_m3 - bored_before < 0.0005, "The auger bored without turning")
	check(most_push > 20000.0, "Pushed into the ground still, it met nothing: %.0f N" % most_push)
	print("AUGER still push_n=%.0f" % most_push)

	# --- 4. on the machine: lowered on the boom, spinning ---
	auger.tip_override = Vector3(NAN, NAN, NAN)
	auger.spin_override = 1.0
	var start_tip: Vector3 = auger.tip()
	var ground_at: float = earth.surface_height(start_tip)
	var bored_on_arm: float = auger.bored_m3
	var lowest := INF
	# Lowered steadily, about as fast as the auger feeds, until a post's
	# depth is reached.
	for _n in 120 * 14:
		if auger.hole_depth_m > 0.9:
			break
		digger.target_angles["boom"] = maxf(float(digger.target_angles["boom"]) - 0.03 / 120.0, -0.6)
		await physics_frame
		lowest = minf(lowest, auger.tip().y)
	var under: Vector3 = auger.tip()
	var dug_on_arm: float = auger.bored_m3 - bored_on_arm
	check(dug_on_arm > 0.02, "Lowered on the boom it bored nothing: tip %.2f m over ground %.2f" % [lowest, ground_at])
	var tilt: float = rad_to_deg(digger.undercarriage.global_basis.y.angle_to(Vector3.UP))
	check(tilt < 12.0, "Boring tipped the machine %.1f degrees" % tilt)
	print("AUGER on_arm bored_m3=%.3f tip_low=%.2f ground=%.2f push_n=%.0f tilt=%.1f" % [
		dug_on_arm, lowest, ground_at, auger.push_n, tilt])

	# --- 5. off again ---
	auger.spin_override = NAN
	auger.mount(false)
	await frames(10)
	bucket_shown = 0
	for node in digger.bucket.find_children("*", "GeometryInstance3D", true, false):
		if (node as GeometryInstance3D).visible:
			bucket_shown += 1
	check(not digger.auger_mode and not auger.visible and bucket_shown > 0, "The bucket did not come back")
	_finish()

func _finish() -> void:
	MEMORY.forget()
	if failures.is_empty():
		print("AUGER PASS")
	else:
		print("AUGER FAIL ", failures)
	quit(0 if failures.is_empty() else 1)
