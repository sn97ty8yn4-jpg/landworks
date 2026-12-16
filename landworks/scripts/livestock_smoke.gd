# The MIT livestock pack in the world: the rigged cow and the chickens.
#
#   1. every herd is drawn with the rigged cow, and the two flocks are there,
#      each a rooster and his hens, out of the yard and the buildings
#   2. the cow's bones move: hooves swing walking, the muzzle goes down to
#      graze, the tail swishes
#   3. left to themselves for three minutes the flocks keep together, peck,
#      scratch, follow the rooster to new ground and he crows; none goes
#      through a fence, into a building or out of the paddock
#   4. a machine coming up scatters a flock, wings going, and once it has
#      gone they come back together
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")
const RIG = preload("res://landworks/scripts/livestock_rig.gd")

var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	MEMORY.forget()
	var world: Node3D = WORLD.instantiate()
	root.add_child(world)
	for _n in 30:
		await physics_frame
	var animals = world.animals
	var poultry = animals.poultry
	var country = world.countryside
	# Nothing to scare them but what the test brings.
	animals.watch = []

	# --- 1. they are all there ---
	var rigged := 0
	for a in animals.herd:
		if a.has("rig"):
			rigged += 1
	check(rigged == animals.herd.size(), "Only %d of %d cattle have the rigged cow" % [rigged, animals.herd.size()])
	check(poultry.birds.size() >= 12, "Too few chickens: %d" % poultry.birds.size())
	check(poultry.count_of("rooster") == poultry.flocks.size() and poultry.flocks.size() == 2,
		"Want two flocks with a rooster each: %d flocks, %d roosters" % [poultry.flocks.size(), poultry.count_of("rooster")])
	print("LIVESTOCK cattle=%d rigged=%d chickens=%d roosters=%d homes=%s" % [animals.herd.size(), rigged,
		poultry.birds.size(), poultry.count_of("rooster"), str(poultry.flocks.map(func(f): return f["home"]))])

	# --- 2. the cow moves ---
	var cow: Dictionary = animals.herd[0]
	var rig: Dictionary = cow["rig"]
	var skeleton: Skeleton3D = rig["skeleton"]
	var hoof: int = rig["bones"]["L Finger0"]
	var head: int = rig["bones"]["Head"]
	var tail: int = rig["bones"]["Tail4"]
	var lowest := INF
	var highest := -INF
	var front := INF
	var back := -INF
	for n in 120:
		RIG.pose_cow(rig, 1.0 / 30.0, "walk", 0.9, 1.0)
		var at := _bone(skeleton, hoof)
		front = minf(front, at.x)
		back = maxf(back, at.x)
		lowest = minf(lowest, at.z)
		highest = maxf(highest, at.z)
	var stride := back - front
	var lift := highest - lowest
	for n in 90:
		RIG.pose_cow(rig, 1.0 / 30.0, "watch", 0.0, 1.0)
	var head_up := _bone(skeleton, head).z
	for n in 120:
		RIG.pose_cow(rig, 1.0 / 30.0, "graze", 0.0, 1.0)
	var head_down := _bone(skeleton, head).z
	var swish := 0.0
	var tail_was := _bone(skeleton, tail)
	for n in 300:
		RIG.pose_cow(rig, 1.0 / 30.0, "graze", 0.0, 1.0)
		swish = maxf(swish, _bone(skeleton, tail).distance_to(tail_was))
	print("LIVESTOCK cow stride_m=%.2f hoof_lift_m=%.2f head_drop_m=%.2f tail_swish_m=%.2f" % [stride, lift, head_up - head_down, swish])
	check(stride > 0.3, "The cow's hooves hardly swing walking: %.2f m" % stride)
	check(lift > 0.08, "The cow's hooves do not lift: %.2f m" % lift)
	check(head_up - head_down > 0.5, "The cow does not get her head down to graze: %.2f m" % (head_up - head_down))
	check(swish > 0.05, "The cow's tail never moves: %.2f m" % swish)

	# --- 3. the flocks, left to themselves ---
	var bounds: Rect2 = poultry.paddock
	var crossed := 0
	var strayed := 0
	var in_building := 0
	var pecks := 0
	var scratches := 0
	var follows := 0
	var crows := 0
	var spread_sum := 0.0
	var spread_n := 0
	var worst_spread := 0.0
	var moved := [0.0, 0.0]
	var last_spot: Array = poultry.flocks.map(func(f): return f["spot"])
	var was_state := {}
	for n in 3600:
		var before: Array = poultry.birds.map(func(b): return b["pos"])
		poultry.step(0.05)
		for k in poultry.birds.size():
			var b: Dictionary = poultry.birds[k]
			var p: Vector2 = b["pos"]
			if country.fence_hit(before[k], p, 0.0) != Vector2.ZERO:
				crossed += 1
			if not bounds.has_point(p) or (absf(p.x) < 48.0 and p.y < 52.5):
				strayed += 1
			if not animals._walkable(p, "chicken"):
				in_building += 1
			var s: String = b["state"]
			if s != was_state.get(k, ""):
				if s == "peck": pecks += 1
				elif s == "scratch": scratches += 1
				elif s == "follow": follows += 1
				elif s == "crow": crows += 1
				was_state[k] = s
		if n % 20 == 0:
			for f in poultry.flocks.size():
				var flock: Dictionary = poultry.flocks[f]
				moved[f] += Vector2(flock["spot"]).distance_to(last_spot[f])
				last_spot[f] = flock["spot"]
				var middle: Vector2 = poultry.centre_of(flock)
				var spread := 0.0
				for b in flock["members"]:
					spread += Vector2(b["pos"]).distance_to(middle)
				spread /= float(flock["members"].size())
				if n > 400:
					spread_sum += spread
					spread_n += 1
					worst_spread = maxf(worst_spread, spread)
	var mean_spread := spread_sum / maxf(float(spread_n), 1.0)
	print("LIVESTOCK flocks crossed=%d strayed=%d in_building=%d pecks=%d scratches=%d follows=%d crows=%d mean_spread_m=%.2f worst_spread_m=%.2f patches_moved_m=%s" % [
		crossed, strayed, in_building, pecks, scratches, follows, crows, mean_spread, worst_spread, str(moved)])
	check(crossed == 0, "Chickens went through a fence %d times" % crossed)
	check(strayed == 0, "Chickens left their paddock %d times" % strayed)
	check(in_building == 0, "Chickens were in a building or the water %d times" % in_building)
	check(pecks > 100 and scratches > 10, "The hens hardly forage: %d pecking bouts, %d scratches" % [pecks, scratches])
	check(follows > 10, "The hens never follow the rooster: %d" % follows)
	check(crows >= 2, "The roosters never crow: %d" % crows)
	check(mean_spread < 2.5, "The flocks do not keep together: %.2f m from the middle" % mean_spread)
	check(worst_spread < 5.0, "A flock spread out %.2f m from its middle" % worst_spread)
	check(moved[0] > 5.0 and moved[1] > 5.0, "A flock stayed on one patch: %s m" % str(moved))

	# --- 4. a machine scatters a flock; it comes back together ---
	var flock: Dictionary = poultry.flocks[0]
	var middle: Vector2 = poultry.centre_of(flock)
	var machine := Node3D.new()
	root.add_child(machine)
	machine.global_position = Vector3(middle.x, 0.0, middle.y)
	animals.watch = [machine]
	var flapped := false
	for n in 60:
		poultry.step(0.05)
		for b in flock["members"]:
			if float(b["flap"]) > 0.5 and b["state"] == "run":
				flapped = true
	var off := 0.0
	for b in flock["members"]:
		off += Vector2(b["pos"]).distance_to(middle)
	off /= float(flock["members"].size())
	animals.watch = []
	machine.queue_free()
	for n in 900:
		poultry.step(0.05)
	var regrouped := 0.0
	var again: Vector2 = poultry.centre_of(flock)
	for b in flock["members"]:
		regrouped += Vector2(b["pos"]).distance_to(again)
	regrouped /= float(flock["members"].size())
	print("LIVESTOCK scatter off_m=%.2f flapped=%s regrouped_spread_m=%.2f" % [off, flapped, regrouped])
	check(off > 4.0, "A machine in the middle of the flock did not scatter it: %.2f m off" % off)
	check(flapped, "No hen flapped running from the machine")
	check(regrouped < 3.0, "The flock did not come back together: %.2f m" % regrouped)

	if failures.is_empty():
		print("LIVESTOCK PASS")
		quit(0)
	else:
		for f in failures:
			push_error(f)
		print("LIVESTOCK FAIL ", failures)
		quit(1)

# A bone's place in the skeleton's own space (x forward, z up), metres.
func _bone(skeleton: Skeleton3D, bone: int) -> Vector3:
	return skeleton.get_bone_global_pose(bone).origin
