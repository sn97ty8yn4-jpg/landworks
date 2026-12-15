# The gamepad mapping, checked without a gamepad.
#
# Every pad control is read through the bindings object, so the bindings can be
# driven directly here and the machine asked what it did. That tests the thing
# that actually matters — which service each control works, and which way —
# without needing a pad plugged into the build machine or into CI.
extends SceneTree
const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const PAD = preload("res://landworks/scripts/pad_bindings.gd")
var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func _settle(ticks: int) -> void:
	for _n in range(ticks):
		await physics_frame

# Stands in for the pad: every reading is whatever the test puts here, so the
# machine cannot tell the difference between this and a real controller.
class FakePad:
	extends RefCounted
	var held := {}
	func value(action: String) -> float:
		return float(held.get(action, 0.0))
	func pressed(action: String) -> bool:
		return value(action) > 0.5

func _run() -> void:
	var world = WORLD.instantiate()
	root.add_child(world)
	await process_frame
	var digger = world.digger
	world._select_machine(1)
	await _settle(240)

	# 1. The shipped defaults must cover every control the setup screen walks,
	# or a fresh install would have something silently unbound.
	var shipped: Dictionary = PAD.defaults()
	# Not an exact number: pinning one made every later correction to the
	# layout fail this gate. What matters is that it is past the versions
	# that carried the wrong Plus/Minus and the stick-driven tracks, and
	# that throwing a profile away is visible to the player rather than
	# silently putting them back on the defaults.
	check(PAD.PROFILE_VERSION >= 4,
		"Older saved pad profiles can still override the requested Switch defaults")
	check(PAD.new().get("discarded_profile") != null,
		"Discarding a stale pad profile is silent")
	for action in PAD.ACTIONS:
		check(shipped.has(str(action["id"])),
			"No default binding for %s" % str(action["id"]))
	print("PAD_DEFAULTS actions=", PAD.ACTIONS.size(), " bound=", shipped.size())

	# 1a. The PowerA Switch 2 pad's own layout.
	#
	# Godot does not know this pad, so it arrived as raw buttons: ZL/ZR were
	# buttons 6/7 (no trigger axes, so no tracks and no tractor drive) and
	# read as Godot's Minus/Plus positions, so they changed machine and reset.
	# These raw numbers are what tools/pad_probe.gd recorded off the pad. Each
	# must land on the Godot control the defaults read, or the pad goes back
	# to driving nothing.
	var powera_raw := {"b1": "a", "b2": "b", "b0": "x", "b3": "y",
		"b4": "leftshoulder", "b5": "rightshoulder",
		"b6": "lefttrigger", "b7": "righttrigger",
		"b8": "back", "b9": "start", "b10": "leftstick", "b11": "rightstick",
		"a0": "leftx", "a1": "lefty", "a2": "rightx", "a3": "righty"}
	var lines: Array[String] = PAD.layout_lines()
	check(lines.size() >= 1, "No layout for the PowerA Switch 2 pad")
	for line in lines:
		var guid := line.get_slice(",", 0)
		check(guid.length() == 32 and guid.contains("d620") and guid.contains("20a7"),
			"Layout is not for the PowerA pad (20d6:a720): %s" % guid)
		var parts := {}
		for field in line.split(",").slice(2):
			if field.contains(":"):
				parts[field.get_slice(":", 0)] = field.get_slice(":", 1)
		for raw in powera_raw:
			check(parts.get(powera_raw[raw], "") == raw,
				"PowerA %s should be raw %s, layout says %s" % [powera_raw[raw], raw, parts.get(powera_raw[raw], "nothing")])
		check(parts.get("platform", "") == "Windows", "PowerA layout has no platform")
	# And the defaults read exactly those controls: ZL/ZR as trigger axes
	# for the tracks and the tractor, Minus (back) to change machine and
	# Plus (start) to reset.
	check(int(shipped["drive_forward"].get("axis", -1)) == JOY_AXIS_TRIGGER_RIGHT, "Tractor forward is not ZR")
	check(int(shipped["drive_reverse"].get("axis", -1)) == JOY_AXIS_TRIGGER_LEFT, "Tractor reverse is not ZL")
	check(int(shipped["track_left_fwd"].get("axis", -1)) == JOY_AXIS_TRIGGER_LEFT, "Left track forward is not ZL")
	check(int(shipped["track_right_fwd"].get("axis", -1)) == JOY_AXIS_TRIGGER_RIGHT, "Right track forward is not ZR")
	check(int(shipped["swap_machine"].get("button", -1)) == JOY_BUTTON_BACK, "Change machine is not Minus")
	check(int(shipped["reset_machines"].get("button", -1)) == JOY_BUTTON_START, "Reset is not Plus")
	check(PAD.PROFILE_VERSION >= 5,
		"A profile captured while the PowerA pad was raw can still load")

	# 1b. How a RAW axis reading is interpreted.
	#
	# Everything below drives a stand-in that replaces the bindings object
	# wholesale, which is the right way to test which service a control
	# works - and it means the code that turns a raw axis into a number was
	# never covered by anything at all. A released trigger reports -1 on
	# plenty of pads, and read as a stick that is a full deflection which
	# never goes away. ZL and ZR drive the tracks, so that is a machine
	# setting off on its own that cannot be stopped: the track brake only
	# engages once the commanded speed is near zero.
	for axis in PAD.TRIGGER_AXES:
		var bind := {"type": PAD.BIND_AXIS, "axis": axis, "dir": 1.0}
		check(PAD.reading(-1.0, bind) == 0.0,
			"A trigger resting at -1 reads %.2f, which is a track stuck on"
			% PAD.reading(-1.0, bind))
		check(PAD.reading(0.0, bind) == 0.0,
			"A trigger resting at 0 is not nothing")
		check(PAD.reading(1.0, bind) > 0.9,
			"A fully pressed trigger reads only %.2f" % PAD.reading(1.0, bind))
	# A stick must keep both directions.
	var stick := {"type": PAD.BIND_AXIS, "axis": JOY_AXIS_LEFT_Y, "dir": 1.0}
	check(PAD.reading(-1.0, stick) < -0.9 and PAD.reading(1.0, stick) > 0.9,
		"Clamping the triggers has cost a stick one of its directions")
	print("PAD_AXIS trigger_at_rest=", PAD.reading(-1.0,
		{"type": PAD.BIND_AXIS, "axis": JOY_AXIS_TRIGGER_LEFT, "dir": 1.0}),
		" stick_back=", PAD.reading(-1.0, stick))

	# A trigger that does not rest at zero must still read as nothing.
	#
	# ZL and ZR drive the tracks, and the travel brake only engages below
	# 0.02 of commanded speed, so a trigger resting anywhere above its
	# deadzone drives a track for as long as the game runs: the machine
	# sets off on its own and letting go of everything does not stop it.
	# Plenty of pads sit at 0.1 or 0.2 released.
	var trigger_bind := {"type": PAD.BIND_AXIS,
		"axis": JOY_AXIS_TRIGGER_LEFT, "dir": 1.0}
	for resting in [-1.0, -0.2, 0.0, 0.12, 0.22]:
		var read: float = PAD.reading(resting, trigger_bind)
		check(read == 0.0,
			"A trigger resting at %+.2f commands %.3f of track" % [resting, read])
	check(PAD.reading(1.0, trigger_bind) > 0.9,
		"A trigger pulled fully still only reads %.2f"
			% PAD.reading(1.0, trigger_bind))
	print("PAD_TRIGGER_REST released up to %.2f reads as nothing, full reads %.2f"
		% [PAD.TRIGGER_DEADZONE, PAD.reading(1.0, trigger_bind)])

	# 1c. The tracks are on the four lower front controls, and the sticks are
	# nowhere near them. A stick axis shared with a track is how travelling
	# and slewing end up fighting each other.
	var track_axes := {}
	for id in ["track_left_fwd", "track_left_rev", "track_right_fwd",
			"track_right_rev"]:
		var bind: Dictionary = shipped[id]
		if int(bind.get("type", -1)) == PAD.BIND_AXIS:
			check(int(bind["axis"]) in PAD.TRIGGER_AXES,
				"%s is on a stick axis, not a trigger" % id)
		track_axes[id] = bind
	for id in ["arm", "swing", "boom", "bucket"]:
		var lever: Dictionary = shipped[id]
		for track_id in track_axes:
			var t: Dictionary = track_axes[track_id]
			check(not (t.get("axis", -1) == lever.get("axis", -2)),
				"%s and %s share an axis" % [id, track_id])
	check(int(shipped["track_left_fwd"]["axis"]) == JOY_AXIS_TRIGGER_LEFT
		and int(shipped["track_right_fwd"]["axis"]) == JOY_AXIS_TRIGGER_RIGHT,
		"Forward is not on ZL and ZR")
	check(int(shipped["track_left_rev"]["button"]) == JOY_BUTTON_LEFT_SHOULDER
		and int(shipped["track_right_rev"]["button"]) == JOY_BUTTON_RIGHT_SHOULDER,
		"Reverse is not on L and R")
	check(int(shipped["reset_machines"]["button"]) == JOY_BUTTON_START,
		"Reset is not on the plus button")
	check(int(shipped["swap_machine"]["button"]) == JOY_BUTTON_BACK,
		"Changing machine is not on the minus button")

	# 1d. Nothing in the playable sandbox may read the pad directly.
	#
	# Every pad control is supposed to come through the bindings, so that one
	# control works one service and the setup screen can rebind it. That rule
	# was broken in three separate places at once, and the result was a
	# machine that could not be driven: the left stick drove the tracks
	# through a raw axis read while the same stick was bound to the arm and
	# the swing; L and R slewed the house through a raw button read while
	# they were also bound to the tracks; and a second raw button worked the
	# strap. None of it was visible to the checks below, because they drive
	# a stand-in that replaces the bindings object - a raw read goes round
	# the stand-in by definition. So this reads the source.
	for path in ["res://landworks/scripts/sandbox_excavator.gd",
			"res://landworks/scripts/tractor.gd",
			"res://landworks/scripts/sandbox_world.gd"]:
		var text := FileAccess.get_file_as_string(path)
		check(text != "", "Could not read %s" % path)
		for forbidden in ["get_joy_axis", "is_joy_button_pressed",
			"stick_x(", "stick_y("]:
			# A mention inside a comment is a record of the fault, not the
			# fault. Only code counts, so lines starting with # are dropped
			# before looking.
			var in_code := false
			for line in text.split("
"):
				var bare := String(line).strip_edges()
				if not bare.begins_with("#") and bare.contains(forbidden):
					in_code = true
			check(not in_code,
				"%s reads the pad directly with %s" % [path.get_file(),
				forbidden])
	# The shared input helper is the back door the sweep above could not
	# see, because the sandbox calls it instead of reading the pad itself.
	# Three of its functions leaked: throttle() and steering() read the
	# trigger axes and the left stick - controls the player had assigned to
	# the excavator's tracks and to its arm and swing - and switch_machine()
	# read a raw face button, so an unannounced button changed machine in the
	# middle of a dig. Its raw axis() and trigger() helpers may stay, because
	# the keyboard-only test labs use them; the sandbox must not.
	var helper := FileAccess.get_file_as_string(
		"res://landworks/scripts/machine_input.gd")
	check(helper != "", "Could not read machine_input.gd")
	var helper_code := ""
	for line in helper.split(String.chr(10)):
		if not String(line).strip_edges().begins_with("#"):
			helper_code += String(line) + String.chr(10)
	check(not helper_code.contains("JOY_BUTTON"),
		"machine_input.gd reads a pad button; every button goes through the bindings")
	for leaked in ["func throttle", "func steering", "func switch_machine"]:
		var at: int = helper_code.find(leaked)
		check(at >= 0, "machine_input.gd has no %s" % leaked)
		if at < 0:
			continue
		var body: String = helper_code.substr(at, 420)
		var next: int = body.find("func ", 6)
		if next > 0:
			body = body.substr(0, next)
		for reach in ["trigger(", "axis(", "joy_id()"]:
			check(not body.contains(reach),
				"%s in machine_input.gd still reaches for the pad with %s"
					% [leaked, reach])
	print("PAD_ROUTING every sandbox control goes through the bindings")

	# 1d-ii. The tractor has controls of its own.
	#
	# It used to borrow the excavator's "arm" and "swing" bindings, so the
	# setup screen could not show them and they could not be rebound, and the
	# player's stick drove two different services depending on which machine
	# was in hand.
	for own in ["drive_forward", "drive_reverse", "steer"]:
		check(shipped.has(own), "The tractor has no %s binding of its own" % own)
	var named := {}
	for action in PAD.ACTIONS:
		named[String(action["id"])] = int(action["kind"])
	for own in ["drive_forward", "drive_reverse", "steer"]:
		check(named.has(own),
			"%s is bound but the setup screen never asks for it" % own)

	# 1d-iii. ZL and ZR must be bindable BY HAND, not only by shipping them.
	#
	# The four track controls were declared button-only. Windows reports ZL
	# and ZR as a trigger AXIS on a pad with a proper mapping, so the setup
	# screen could not accept ZL for "left track forward" at all: it waited
	# for a button, the trigger moved an axis, nothing was captured, and
	# whatever got pressed next took the binding. The shipped layout was
	# right and could not be reproduced, which is how the tracks ended up not
	# as asked for even after the defaults were corrected.
	for track in ["track_left_fwd", "track_left_rev", "track_right_fwd",
			"track_right_rev", "drive_forward", "drive_reverse"]:
		check(int(named.get(track, PAD.BIND_BUTTON)) == PAD.BIND_EITHER,
			"%s cannot be bound to a trigger, only to a button" % track)
	var screen := FileAccess.get_file_as_string(
		"res://landworks/scripts/pad_setup_screen.gd")
	check(screen.contains("BIND_EITHER"),
		"The setup screen does not know about controls that take either kind")

	# 1e. The on-screen help cannot describe a layout that is not bound.
	#
	# It used to be typed out by hand in sandbox_world.gd, and it drifted every
	# time the layout moved: it promised a PlayStation pad, it spent a release
	# saying Plus changed machines after Plus had become the reset, and it named
	# the face buttons by Godot's Xbox-shaped position names, so "A" meant the
	# button with B moulded into it. The panel is now built from the bindings,
	# so the only thing to check is that it still is - a hand-written pad line
	# is the fault itself coming back.
	var help := FileAccess.get_file_as_string(
		"res://landworks/scripts/sandbox_world.gd")
	check(help.contains("pad.human_for("),
		"The help panel no longer reads the bindings; it is typed out again")
	for typed in ["Plus (+):", "Minus (-):", "ZL / ZR:", "PS R2/L2", "Triangle"]:
		check(not help.contains(typed),
			"The help panel names \"%s\" by hand instead of reading the binding"
				% typed)
	print("PAD_HELP the control list is generated from the bindings")

	# 2. Each stick must work the service it was asked to, the way it was
	# asked to. Held one at a time, so a crossed binding cannot hide.
	var fake := FakePad.new()
	digger.pad_bindings = fake
	digger.operated = true
	var moves := {}
	for probe in [["arm", "stick"], ["boom", "boom"], ["bucket", "bucket"]]:
		var action: String = probe[0]
		var service: String = probe[1]
		var before := {}
		for id in ["boom", "stick", "bucket"]:
			before[id] = float(digger.target_angles[id])
		fake.held = {action: 1.0}
		await _settle(60)
		fake.held = {}
		var worked := ""
		var amount := 0.0
		for id in ["boom", "stick", "bucket"]:
			var moved: float = float(digger.target_angles[id]) - float(before[id])
			if absf(moved) > absf(amount):
				amount = moved
				worked = id
		moves[action] = amount
		print("PAD_STICK %-7s worked %-7s by %+.3f" % [action, worked, amount])
		check(worked == service,
			"Pushing %s worked the %s, not the %s" % [action, worked, service])

	# Direction, in the terms they were asked for: pulling the boom stick back
	# raises, pushing the arm stick away sends it out, pushing the bucket
	# stick left curls. The bindings carry the sign, so a positive reading
	# must mean the wanted direction for every one of them.
	check(float(moves["boom"]) > 0.0, "A positive boom reading lowered the boom")
	check(float(moves["arm"]) > 0.0, "A positive arm reading crowded the arm in")
	check(float(moves["bucket"]) < 0.0, "A positive bucket reading dumped instead of curling")

	# 3. The four track controls must drive one track each, and reverse the
	# same track. Measured as the tracks the machine ends up commanding.
	for probe in [["track_left_fwd", 1.0, 0.0], ["track_right_fwd", 0.0, 1.0],
			["track_left_rev", -1.0, 0.0], ["track_right_rev", 0.0, -1.0]]:
		fake.held = {str(probe[0]): 1.0}
		await _settle(30)
		var left: float = digger.cab_commands.get("left_track", 0.0)
		var right: float = digger.cab_commands.get("right_track", 0.0)
		fake.held = {}
		await _settle(20)
		print("PAD_TRACK %-16s left %+.2f right %+.2f" % [str(probe[0]), left, right])
		check(signf(left) == signf(float(probe[1])) or absf(float(probe[1])) < 0.01,
			"%s did not drive the left track the right way" % str(probe[0]))
		check(signf(right) == signf(float(probe[2])) or absf(float(probe[2])) < 0.01,
			"%s did not drive the right track the right way" % str(probe[0]))

	# 4. The D-pad works the blade and the offset on the excavator.
	for probe in [["blade_up", "blade"], ["offset_left", "offset"]]:
		var service: String = probe[1]
		var before: float = float(digger.target_angles.get(service, 0.0))
		fake.held = {str(probe[0]): 1.0}
		await _settle(60)
		fake.held = {}
		var moved: float = float(digger.target_angles.get(service, 0.0)) - before
		print("PAD_AUX %-12s moved %s by %+.3f" % [str(probe[0]), service, moved])
		check(absf(moved) > 0.001, "%s did not work the %s" % [str(probe[0]), service])

	# 5. Swing must go the way it is pushed. A positive yaw about +Y swings the
	# house to the operator's LEFT, so every control that works it was slewing
	# the wrong way until this was measured in world terms rather than read
	# off the sign of the command.
	digger.slew_target_rad = 0.0
	await _settle(120)
	var yaw_before: float = digger._relative_slew_rad()
	fake.held = {"swing": 1.0}
	await _settle(180)
	fake.held = {}
	var swung: float = digger._relative_slew_rad() - yaw_before
	# The operator faces -Z with +X to their right, so swinging right is a
	# NEGATIVE yaw about +Y.
	print("PAD_SWING pushed right, yaw moved ", String.num(swung, 4),
		" (", "right" if swung < 0.0 else "left", ")")
	check(swung < -0.01, "Pushing the swing stick right slewed the house left")

	# 6. The tractor must actually drive from the pad. Its throttle used to
	# come only from the analog triggers, which this pad does not have, so the
	# wheels turned but it went nowhere.
	digger.pad_bindings = null
	world._select_machine(0)
	world.tractor.pad_bindings = fake
	await _settle(120)
	for probe in [["forward", 1.0], ["back", -1.0]]:
		var from: Vector3 = world.tractor.global_position
		var facing: Vector3 = -world.tractor.global_transform.basis.z
		fake.held = {("drive_forward" if float(probe[1]) > 0.0
		else "drive_reverse"): 1.0}
		await _settle(240)
		fake.held = {}
		var along: float = (world.tractor.global_position - from).dot(facing)
		await _settle(90)
		print("PAD_TRACTOR %-8s moved %+.3f m along its own forward" % [
			str(probe[0]), along])
		check(signf(along) == signf(float(probe[1])) and absf(along) > 0.15,
			"The tractor would not drive %s from the pad: %+.2f m" % [
				str(probe[0]), along])

	for failure in failures: push_error(failure)
	print("PAD_MAPPING ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
