# Procedural motion for the MIT livestock pack's rigs (assets/nature: cow,
# hens, rooster). The pack has skeletons and skin weights but no clips, so
# the bones are turned here, each time the animal is posed, from what it is
# doing and how fast it is going.
#
# All three rigs are 3ds Max bipeds hung under a "Bip01" node, so in
# skeleton space +X is forward (to the nose), +Y the animal's left and +Z
# up; the model itself faces +Z in the world, metres, standing on y = 0.
#
# A turn is asked for in skeleton space about a bone's own joint (pitch,
# yaw, roll below) and carried into the bone's rest frame, so a child's
# turn is made in its parent's turned frame, as forward kinematics wants.
#
# Two things about these rigs shape the poses:
#   - the cow's forelegs (its clavicles) and the hens' wings hang off the
#     first neck bone. A hen pecks with the upper neck and head only; the
#     cow, to reach the grass, bends the first neck bone too, and its
#     clavicles are turned back and PINNED where they stand at rest, so the
#     forelegs stay put under it;
#   - a hen pecks with her whole body tipping forward over her hips; the
#     thighs are turned back by as much, so the feet stay where they stand.
extends RefCounted

# Nose forward and down (+) or a leg's foot back (+).
static func pitch(a: float) -> Basis:
	return Basis(Vector3(0, 1, 0), a)

# Turn toward the animal's left (+).
static func yaw(a: float) -> Basis:
	return Basis(Vector3(0, 0, 1), a)

# Left side up (+).
static func roll(a: float) -> Basis:
	return Basis(Vector3(1, 0, 0), a)

# The rig of a model just instanced, or an empty Dictionary if it has none.
static func make(model: Node3D, kind: String, seed_value: int) -> Dictionary:
	var found := model.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		return {}
	var skeleton: Skeleton3D = found[0]
	var bones := {}
	for b in skeleton.get_bone_count():
		# "cow L Thigh" -> "L Thigh": the rigs prefix every bone with the beast.
		var full := skeleton.get_bone_name(b)
		var space := full.find(" ")
		bones[full.substr(space + 1) if space >= 0 else full] = b
	var frames := {}
	var rests := {}
	for b in skeleton.get_bone_count():
		frames[b] = skeleton.get_bone_global_rest(b).basis.orthonormalized()
		rests[b] = skeleton.get_bone_rest(b).basis.orthonormalized().get_rotation_quaternion()
	var noise := RandomNumberGenerator.new()
	noise.seed = seed_value
	return {"skeleton": skeleton, "kind": kind, "bones": bones, "frames": frames, "rests": rests,
		"want": {}, "driven": {}, "step": noise.randf(), "t": noise.randf() * 100.0,
		"graze": 0.0, "alert": 0.0, "look": 0.0, "look_to": 0.0, "look_at": 0.0,
		"swish": 0.0, "swish_at": noise.randf_range(2.0, 8.0), "ear": 0.0, "ear_at": noise.randf_range(1.0, 5.0),
		"peck": 0.0, "scratch": 0.0, "flap": 0.0, "crow": 0.0, "fluff": 0.0, "noise": noise,
		"pins": []}

# Asks for a turn of a bone this pose, on top of any already asked for.
static func _turn(rig: Dictionary, bone: String, r: Basis) -> void:
	var b = rig["bones"].get(bone)
	if b == null:
		return
	var want: Dictionary = rig["want"]
	want[b] = r * want[b] if want.has(b) else r

# Sets every bone asked for this pose, and puts back any asked for before
# but not now.
static func _apply(rig: Dictionary) -> void:
	var skeleton: Skeleton3D = rig["skeleton"]
	var want: Dictionary = rig["want"]
	var driven: Dictionary = rig["driven"]
	for b in want:
		driven[b] = true
	for b in driven:
		var rest: Quaternion = rig["rests"][b]
		if want.has(b):
			var frame: Basis = rig["frames"][b]
			var local := (frame.inverse() * Basis(want[b]) * frame).orthonormalized()
			skeleton.set_bone_pose_rotation(b, rest * local.get_rotation_quaternion())
		else:
			skeleton.set_bone_pose_rotation(b, rest)
	want.clear()
	# Pinned bones keep their rest place, whatever their parents did.
	for b in rig["pins"]:
		var parent := skeleton.get_bone_parent(b)
		var home := skeleton.get_bone_global_rest(b).origin
		skeleton.set_bone_pose_position(b, skeleton.get_bone_global_pose(parent).affine_inverse() * home)

static func _ease(now: float, target: float, rate: float, delta: float) -> float:
	return move_toward(now, target, rate * delta)

# Where a leg is in its stride: how far forward its foot is (+1 front, -1
# back) and how high it is lifted (0..1), for phase p in 0..1 with the foot
# down for the first `duty` of it.
static func _stride(p: float, duty: float) -> Vector2:
	if p < duty:
		return Vector2(1.0 - 2.0 * p / duty, 0.0)
	var u := (p - duty) / (1.0 - duty)
	return Vector2(-1.0 + 2.0 * smoothstep(0.0, 1.0, u), sin(PI * u))

# --- the cow ----------------------------------------------------------------

# `state` is what animals.gd calls it (graze, walk, follow, drink, drinking,
# watch, flee, huddle); `speed` its ground speed; `size` its scale against
# the model; `look` which way a thing it is watching lies (radians, + left);
# `turning` how fast it is coming round (radians a second).
static func pose_cow(rig: Dictionary, delta: float, state: String, speed: float, size: float, look := 0.0,
		turning := 0.0) -> void:
	var noise: RandomNumberGenerator = rig["noise"]
	rig["t"] = float(rig["t"]) + delta
	var t: float = rig["t"]
	# The gait: a four-beat walk, easing into a diagonal trot.
	var trot := clampf((speed - 1.15) / 0.7, 0.0, 1.0)
	var cycle := lerpf(1.55, 2.6, trot) * size
	# Coming round, it walks its feet round too: its ends swing about its
	# middle, so a turn is stepped as if walking at the speed its ends move
	# (about 0.75 m a radian), and the legs never stand still under a body
	# that turns on them.
	var stepping := maxf(speed, absf(turning) * 0.75 * size)
	# Coming round slowly it pivots: the forelegs side-step round toward the
	# turn, crossing as they go, while the hind legs shuffle a little the
	# other way under the hindquarters it turns about. The steps are short
	# and quicker than a walk's, and mostly sideways, not forward.
	var pivot := clampf(absf(turning) / 0.35, 0.0, 1.0) * (1.0 - clampf(speed / 0.5, 0.0, 1.0))
	var toward := signf(turning)
	# Its forefeet are a little over a metre from the hindquarters it turns
	# about, so they must cover that much ground a radian: about three
	# short side-steps a radian, or they would skate.
	var rate := lerpf(stepping / cycle, absf(turning) * 3.0, pivot)
	rig["step"] = fposmod(float(rig["step"]) + rate * delta, 1.0)
	var phase: float = rig["step"]
	var moving := clampf(stepping / 0.35, 0.0, 1.0)
	var swing := lerpf(0.3, 0.46, trot) * moving * (1.0 - 0.95 * pivot)
	var duty := lerpf(0.68, 0.5, trot)
	var legs := [["L Thigh", 0.0, true], ["L UpperArm", lerpf(0.25, 0.5, trot), false],
		["R Thigh", 0.5, true], ["R UpperArm", lerpf(0.75, 1.0, trot), false]]
	for leg in legs:
		var s := _stride(fposmod(phase + float(leg[1]), 1.0), duty)
		var reach := s.x * swing
		var lift := s.y * moving * (1.0 + 0.25 * pivot)
		var side: String = str(leg[0]).substr(0, 2)
		# Sideways: each foot is set down toward where it is going and the
		# body turns over it (+ to the left, as roll swings a hanging leg).
		var aside := s.x * moving * pivot * toward * (-0.015 if leg[2] else 0.17)
		if leg[2]:
			# Hind: the thigh swings from the hip; in the swing the stifle and
			# hock fold the hoof up under the body.
			_turn(rig, leg[0], pitch(-reach) * roll(aside))
			_turn(rig, side + "Calf", pitch(0.42 * lift))
			_turn(rig, side + "Foot", pitch(-0.75 * lift))
			_turn(rig, side + "Toe0", pitch(0.35 * lift))
		else:
			# Fore: the shoulder swings; in the swing the knee folds the
			# cannon and hoof back and up.
			_turn(rig, leg[0], pitch(-reach) * roll(aside))
			_turn(rig, side + "Forearm", pitch(-0.12 * lift))
			_turn(rig, side + "Hand", pitch(1.0 * lift))
			_turn(rig, side + "Finger0", pitch(0.45 * lift))
	# The back gives a little with each step.
	# Pivoting, the back bends into the turn, and it leans a little out of it.
	var bend := toward * pivot
	_turn(rig, "Spine1", roll(sin(TAU * phase * 2.0) * 0.025 * moving - 0.03 * bend) * yaw(0.06 * bend))
	_turn(rig, "Spine2", yaw(sin(TAU * phase) * 0.03 * moving + 0.08 * bend))
	# Head down to graze or drink, standing still; up and looking when
	# watching something; low and still huddled in the rain.
	var down := 1.0 if (state == "graze" or state == "drinking") and speed < 0.25 else 0.0
	if state == "huddle":
		down = 0.3
	rig["graze"] = _ease(float(rig["graze"]), down, 1.1, delta)
	var graze: float = rig["graze"]
	var watching := 1.0 if state == "watch" or state == "flee" else 0.0
	rig["alert"] = _ease(float(rig["alert"]), watching, 2.0, delta)
	var alert: float = rig["alert"]
	# Now and then it looks about; watching, it looks at what it watches.
	if t > float(rig["look_at"]):
		rig["look_at"] = t + noise.randf_range(3.0, 9.0)
		rig["look_to"] = noise.randf_range(-0.5, 0.5)
	var aim: float = lerpf(float(rig["look_to"]), clampf(look, -1.1, 1.1), alert)
	rig["look"] = lerp_angle(float(rig["look"]), aim, minf(1.0, delta * 2.0))
	# Pivoting, the head leads round into the turn.
	var turned: float = rig["look"] + 0.7 * bend
	var nod := sin(TAU * phase * 2.0) * 0.06 * moving
	var sweep := sin(t * 0.6) * 0.22 * graze
	if rig["pins"].is_empty():
		for bone in ["L Clavicle", "R Clavicle"]:
			if rig["bones"].has(bone):
				rig["pins"].append(rig["bones"][bone])
	# Grazing, the neck drops from the withers in one near-straight line
	# and the head tips back on it, so the face hangs down and the muzzle
	# reaches the grass just ahead of the forefeet. (Bent along its length
	# instead, the neck hooked and the head curled under the chest, short
	# of the ground.)
	var base := 1.8 * graze
	_turn(rig, "Neck", pitch(base))
	_turn(rig, "L Clavicle", pitch(-base))
	_turn(rig, "R Clavicle", pitch(-base))
	_turn(rig, "Neck1", pitch(0.0 * graze - 0.18 * alert + nod) * yaw(turned * 0.25 + sweep * 0.5))
	_turn(rig, "Neck2", pitch(-0.1 * graze - 0.1 * alert) * yaw(turned * 0.35 + sweep * 0.5))
	_turn(rig, "Head", pitch(-0.75 * graze - 0.12 * alert + nod * 0.5) * yaw(turned * 0.25))
	# Chewing, head down.
	_turn(rig, "Xtra Mouth", pitch(-0.1 * maxf(0.0, sin(t * 8.5)) * graze))
	# Ears: a flick now and then, forward when it watches.
	if t > float(rig["ear_at"]):
		rig["ear_at"] = t + noise.randf_range(1.5, 6.0)
		rig["ear"] = 1.0
	rig["ear"] = maxf(0.0, float(rig["ear"]) - delta * 4.0)
	var flick := sin(float(rig["ear"]) * PI * 3.0) * 0.35 * float(rig["ear"])
	_turn(rig, "Ear L", yaw(flick - 0.3 * alert))
	_turn(rig, "Ear R", yaw(-flick * 0.6 + 0.3 * alert))
	# The tail: a slow sway, a swish at the flies every few seconds.
	if t > float(rig["swish_at"]):
		rig["swish_at"] = t + noise.randf_range(3.0, 10.0)
		rig["swish"] = 1.0
	rig["swish"] = maxf(0.0, float(rig["swish"]) - delta * 0.8)
	var swish: float = rig["swish"]
	for k in 4:
		var bone: String = ["Tail1", "Tail2", "Tail3", "Tail4"][k]
		var wave := sin(t * (1.3 + swish * 6.0) - float(k) * 0.7)
		# It hangs straight down, so a swish is a swing to the side.
		_turn(rig, bone, roll(wave * (0.05 + 0.22 * swish + 0.05 * moving)) * pitch(-0.04 * float(k) * moving))
	_apply(rig)

# --- the chickens ------------------------------------------------------------

# `state` is what poultry.gd calls it (peck, scratch, step, look, follow,
# run, alert, crow, shelter); `peck` and `scratch` are how far through a
# peck or a scratch it is (0..1, 0 when not), `flap` 0..1.
static func pose_chicken(rig: Dictionary, delta: float, state: String, speed: float, size: float,
		peck: float, scratch: float, flap: float) -> void:
	var noise: RandomNumberGenerator = rig["noise"]
	rig["t"] = float(rig["t"]) + delta
	var t: float = rig["t"]
	var running := clampf((speed - 0.6) / 0.8, 0.0, 1.0)
	var cycle := lerpf(0.26, 0.5, running) * size
	rig["step"] = fposmod(float(rig["step"]) + speed * delta / cycle, 1.0)
	var phase: float = rig["step"]
	var moving := clampf(speed / 0.12, 0.0, 1.0)
	var swing := lerpf(0.42, 0.62, running) * moving
	# Down at the ground: pecking, or the hen's whole body tips forward
	# over her hips (the thighs turned back as much keep her feet put).
	var dip := 0.0
	if peck > 0.0:
		# Fast down, a moment there, back up.
		dip = smoothstep(0.0, 0.3, peck) * (1.0 - smoothstep(0.55, 1.0, peck))
	var tip := 0.42 * dip + 0.12 * running
	_turn(rig, "Pelvis", pitch(tip))
	for leg in [["L ", 0.0], ["R ", 0.5]]:
		var side: String = leg[0]
		var s := _stride(fposmod(phase + float(leg[1]), 1.0), 0.56)
		var reach := s.x * swing
		var lift := s.y * moving
		var rake := 0.0
		if scratch > 0.0 and side == ("L " if int(t * 0.5) % 2 == 0 else "R "):
			# Two rakes back through the litter.
			rake = maxf(0.0, sin(scratch * TAU * 2.0)) * 0.75
		_turn(rig, side + "Thigh", pitch(-tip - reach + rake * 0.6))
		_turn(rig, side + "Calf", pitch(0.55 * lift + rake * 0.4))
		_turn(rig, side + "Foot", pitch(-0.95 * lift - rake * 0.3))
		_turn(rig, side + "Toe0", pitch(0.7 * lift))
		_turn(rig, side + "Toe1", pitch(0.7 * lift))
	# The head: held still in the air while the body walks under it, then
	# thrust forward with each step; between, quick looks about.
	var bob := (fposmod(phase * 2.0, 1.0) - 0.5) * 0.5 * moving * (1.0 - running)
	if t > float(rig["look_at"]):
		rig["look_at"] = t + noise.randf_range(0.4, 1.4)
		rig["look_to"] = noise.randf_range(-0.7, 0.7)
	if state == "alert" or state == "run":
		rig["look_to"] = 0.0
	# Hens turn their heads in snaps, not sweeps.
	rig["look"] = lerpf(float(rig["look"]), float(rig["look_to"]), minf(1.0, delta * 14.0))
	var turned: float = rig["look"] * (1.0 - dip)
	var up := 1.0 if state == "alert" or state == "crow" else 0.0
	rig["alert"] = _ease(float(rig["alert"]), up, 4.0, delta)
	var alert: float = rig["alert"]
	var crow := 0.0
	if state == "crow":
		# Chest out, neck up and back, beak open, held.
		var c := float(rig.get("crow_t", 0.0)) + delta
		rig["crow_t"] = c
		crow = smoothstep(0.0, 0.35, c) * (1.0 - smoothstep(1.6, 2.1, c))
	else:
		rig["crow_t"] = 0.0
	_turn(rig, "Neck1", pitch(0.55 * dip - bob - 0.2 * alert - 0.35 * crow) * yaw(turned * 0.3))
	_turn(rig, "Neck2", pitch(0.45 * dip + bob - 0.1 * alert - 0.3 * crow) * yaw(turned * 0.3))
	_turn(rig, "Head", pitch(0.3 * dip + bob * 0.6 + 0.1 * alert - 0.45 * crow) * yaw(turned * 0.4))
	_turn(rig, "Mouth", pitch(0.35 * crow * (0.7 + 0.3 * sin(t * 30.0))))
	# Wings: tucked; a flap running or settling them, a shake now and then.
	var beat := sin(t * 26.0)
	var lift_wing := flap * (0.55 + 0.45 * beat)
	_turn(rig, "L Clavicle", roll(0.35 * lift_wing))
	_turn(rig, "R Clavicle", roll(-0.35 * lift_wing))
	_turn(rig, "L UpperArm", roll(1.3 * lift_wing) * pitch(-0.3 * flap))
	_turn(rig, "R UpperArm", roll(-1.3 * lift_wing) * pitch(-0.3 * flap))
	_turn(rig, "L Forearm", roll(0.7 * lift_wing))
	_turn(rig, "R Forearm", roll(-0.7 * lift_wing))
	# Tail up when alert, a waggle as it walks.
	_turn(rig, "Tail", pitch(-0.25 * alert - 0.15 * running) * yaw(sin(TAU * phase) * 0.12 * moving))
	_apply(rig)
