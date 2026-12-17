# What each control on the gamepad does, and where it is bound.
#
# The defaults are the PowerA Advantage wired pad for Switch 2: two Hall-effect
# sticks, D-pad, ABXY, L/R and ZL/ZR, two rear paddles, minus and plus. It has
# no rumble and no motion sensing, so neither is used.
#
# Windows does not always report a Switch pad's buttons where an Xbox pad's
# would be, so every binding here can be replaced at runtime by the setup
# screen and is then remembered in user://pad_bindings.cfg. Nothing in the game
# reads a raw joypad index; it all comes through here.
extends RefCounted

const SAVE_PATH := "user://pad_bindings.cfg"
const PROFILE_VERSION := 5
# Hall-effect sticks do not wander, so this can be tighter than the 0.12 the
# keyboard-era helper used, which makes slow, precise work possible.
const DEADZONE := 0.06
# Triggers get a much wider one, and they need it.
#
# ZL and ZR drive the tracks, and a track command only has to be a hair off
# zero for the travel brake to stay released - it engages below 0.02 of
# commanded speed - so a trigger resting anywhere above its deadzone drives a
# track for as long as the game is running, and the machine sets off on its
# own and cannot be stopped by letting go of anything. That is a frightening
# thing to be sitting in and it is indistinguishable from the ground being
# frictionless.
#
# Nothing is lost by being generous here: these triggers click rather than
# squeeze, so the bottom quarter of their travel was never usable control.
const TRIGGER_DEADZONE := 0.25

# An axis binding reads a stick; `dir` says which way counts as positive for
# the service. A button binding reads one button. A pair binding makes an axis
# out of two buttons, which is how the tracks run.
#
# BIND_EITHER is not a kind of binding, it is a kind of QUESTION: it marks an
# action the setup screen will take a button OR a trigger for, and it stores
# whichever arrives as the matching kind. The four track controls need it.
# Windows reports ZL and ZR as a trigger AXIS on a pad with a proper mapping
# and as plain BUTTONS on one without, and the player was asked for them as
# buttons only - so on this pad the setup screen could not accept ZL at all.
# It waited for a button press, ZL moved an axis, nothing was captured, and
# whatever got pressed next took the binding. The shipped layout was right and
# could not be reproduced by hand, which is how the tracks ended up not as
# asked for even after the defaults were fixed.
enum { BIND_AXIS, BIND_BUTTON, BIND_PAIR, BIND_EITHER }

# The two trigger axes, which are ONE-SIDED and must be read as such.
#
# A stick rests at 0 and swings to -1 and +1. A trigger does not: Godot
# normalises most of them to 0..1, but plenty of pads and mappings report a
# RELEASED trigger at -1. Read as if it were a stick, a released trigger is
# then a full deflection that never goes away - and ZL and ZR drive the
# tracks, so the machine sets off on its own and cannot be stopped, because
# the track brake only engages once the commanded speed is near zero.
#
# Clamping to 0..1 reads correctly either way: released is nothing whether it
# reports 0 or -1. On a pad reporting the full range this gives up the bottom
# half of the travel, which these triggers do not have - they click rather
# than squeeze.
const TRIGGER_AXES := [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]

# Order matters: the setup screen walks this list.
const ACTIONS := [
	{"id": "arm", "label": "Arm: push the stick AWAY to send it out", "kind": BIND_AXIS},
	{"id": "swing", "label": "Swing: push the stick RIGHT to slew right", "kind": BIND_AXIS},
	{"id": "boom", "label": "Boom: pull the stick BACK to raise", "kind": BIND_AXIS},
	{"id": "bucket", "label": "Bucket: push the stick LEFT to curl", "kind": BIND_AXIS},
	{"id": "track_left_fwd", "label": "Left track forward (ZL)", "kind": BIND_EITHER},
	{"id": "track_left_rev", "label": "Left track reverse (L)", "kind": BIND_EITHER},
	{"id": "track_right_fwd", "label": "Right track forward (ZR)", "kind": BIND_EITHER},
	{"id": "track_right_rev", "label": "Right track reverse (R)", "kind": BIND_EITHER},
	{"id": "blade_up", "label": "Dozer blade up (tractor: raise the rear blade, tip the tray)", "kind": BIND_BUTTON},
	{"id": "blade_down", "label": "Dozer blade down (tractor: lower the rear blade, tray back)", "kind": BIND_BUTTON},
	{"id": "offset_left", "label": "Boom offset left", "kind": BIND_BUTTON},
	{"id": "offset_right", "label": "Boom offset right", "kind": BIND_BUTTON},
	{"id": "drive_forward", "label": "Tractor forward (ZR)", "kind": BIND_EITHER},
	{"id": "drive_reverse", "label": "Tractor reverse (ZL)", "kind": BIND_EITHER},
	{"id": "steer", "label": "Tractor steering: push the stick RIGHT to turn right", "kind": BIND_AXIS},
	{"id": "couple", "label": "Strap on the excavator, hitch on the tractor", "kind": BIND_BUTTON},
	{"id": "swap_machine", "label": "Change machine", "kind": BIND_BUTTON},
	{"id": "reset_machines", "label": "Reset the machines to their start", "kind": BIND_BUTTON},
	{"id": "dump_spoil", "label": "Empty the bucket (menu: back)", "kind": BIND_BUTTON},
	{"id": "auger_run", "label": "Auger on / off, mower blades (tractor), handbrake (car)", "kind": BIND_BUTTON},
	{"id": "view", "label": "Cab or follow view", "kind": BIND_BUTTON},
	{"id": "look_reset", "label": "Centre the cab view", "kind": BIND_BUTTON},
	{"id": "site_menu", "label": "Site menu: jobs, weather, blocks, save, help", "kind": BIND_BUTTON},
]

# The pad as it is meant to be held.
#
# Tracks are the four lower front controls, one per track per direction: ZL
# and ZR drive each track FORWARD, L and R reverse that same track. The sticks
# do not touch the tracks at all - they are the two work levers and nothing
# else.
static func defaults() -> Dictionary:
	return {
		"arm": {"type": BIND_AXIS, "axis": JOY_AXIS_LEFT_Y, "dir": -1.0},
		"swing": {"type": BIND_AXIS, "axis": JOY_AXIS_LEFT_X, "dir": 1.0},
		# Pulling a stick back reads positive on Y in Godot, and pulling back
		# raises the boom on a real machine, so this one is not inverted.
		"boom": {"type": BIND_AXIS, "axis": JOY_AXIS_RIGHT_Y, "dir": 1.0},
		"bucket": {"type": BIND_AXIS, "axis": JOY_AXIS_RIGHT_X, "dir": -1.0},
		"track_left_fwd": {"type": BIND_AXIS, "axis": JOY_AXIS_TRIGGER_LEFT, "dir": 1.0},
		"track_left_rev": {"type": BIND_BUTTON, "button": JOY_BUTTON_LEFT_SHOULDER},
		"track_right_fwd": {"type": BIND_AXIS, "axis": JOY_AXIS_TRIGGER_RIGHT, "dir": 1.0},
		"track_right_rev": {"type": BIND_BUTTON, "button": JOY_BUTTON_RIGHT_SHOULDER},
		"blade_up": {"type": BIND_BUTTON, "button": JOY_BUTTON_DPAD_UP},
		"blade_down": {"type": BIND_BUTTON, "button": JOY_BUTTON_DPAD_DOWN},
		"offset_left": {"type": BIND_BUTTON, "button": JOY_BUTTON_DPAD_LEFT},
		"offset_right": {"type": BIND_BUTTON, "button": JOY_BUTTON_DPAD_RIGHT},
		# The tractor has controls of its OWN.
		#
		# It used to borrow the excavator's "arm" and "swing" bindings for
		# throttle and steering, and then add a raw read of the trigger axes and
		# the left stick on top of them. So the tractor was driven by two things
		# at once - a bound stick and an unbound axis - and the trigger that is
		# supposed to run the excavator's left track was also its accelerator.
		# Naming them here is what lets the setup screen show them and the help
		# panel describe them.
		#
		# ZR forward and ZL reverse keeps the sense it has on the excavator,
		# where ZL and ZR are the forward controls.
		"drive_forward": {"type": BIND_AXIS, "axis": JOY_AXIS_TRIGGER_RIGHT, "dir": 1.0},
		"drive_reverse": {"type": BIND_AXIS, "axis": JOY_AXIS_TRIGGER_LEFT, "dir": 1.0},
		"steer": {"type": BIND_AXIS, "axis": JOY_AXIS_LEFT_X, "dir": 1.0},
		# A on the Nintendo face layout. Godot names buttons by position, so
		# the right-hand button is JOY_BUTTON_B; the setup screen exists for
		# exactly this kind of disagreement.
		"couple": {"type": BIND_BUTTON, "button": JOY_BUTTON_B},
		# Plus resets the machines; minus changes which one is in hand. Godot
		# names these by position, so plus is START and minus is BACK.
		#
		# This was changed to Plus=switch / Home=reset in a parallel pass. It is
		# back as asked for here, and Home is a poor home for anything essential
		# in any case: the guide button is routinely swallowed by the OS or by
		# Steam and never reaches the game.
		"reset_machines": {"type": BIND_BUTTON, "button": JOY_BUTTON_START},
		"swap_machine": {"type": BIND_BUTTON, "button": JOY_BUTTON_BACK},
		# The other three face buttons and the stick clicks, so nothing the
		# keyboard can do is out of reach of the pad. By Nintendo's printing:
		# B empties the bucket (and backs out of the menu), Y starts and
		# stops the auger (swapping it on is in the menu), X changes the view, L-click centres the cab view, and
		# R-click opens the site menu, which holds what is done now and then
		# (jobs, weather, blocks, saving, help, pad setup).
		"dump_spoil": {"type": BIND_BUTTON, "button": JOY_BUTTON_A},
		"auger_run": {"type": BIND_BUTTON, "button": JOY_BUTTON_X},
		"view": {"type": BIND_BUTTON, "button": JOY_BUTTON_Y},
		"look_reset": {"type": BIND_BUTTON, "button": JOY_BUTTON_LEFT_STICK},
		"site_menu": {"type": BIND_BUTTON, "button": JOY_BUTTON_RIGHT_STICK},
	}

# Layouts for pads Godot does not know.
#
# The PowerA Advantage wired pad for Switch 2 (USB 20d6:a720) is not in
# Godot's controller database, so Windows hands it over as raw DirectInput
# buttons: ZL and ZR are buttons 6 and 7, not trigger axes, and Minus and
# Plus are 8 and 9. Read through Godot's names, that made L "Minus" and ZL
# "Plus" - so ZL/L changed machine and reset while the tractor and the
# tracks, which read the trigger AXES, got nothing at all. The real Minus
# and Plus landed on nothing.
#
# The raw numbers below are what tools/pad_probe.gd recorded off the pad
# itself (field_test_results/pad_probe.json). With this layout registered
# Godot reads the pad like any known one: Nintendo B is the bottom button
# (Godot's A), ZL/ZR are the trigger axes, Minus is BACK and Plus is START,
# which is exactly what defaults() and the setup screen were written for.
# The D-pad is the pad's hat. A pad from another batch reporting a different
# GUID CRC is covered by the CRC-free form of the same GUID.
const POWERA_SWITCH2_GUIDS := ["03007bbfd620000020a7000000000000",
	"03000000d620000020a7000000000000"]
const POWERA_SWITCH2_LAYOUT := "a:b1,b:b2,x:b0,y:b3,back:b8,start:b9,guide:b12,leftshoulder:b4,rightshoulder:b5,lefttrigger:b6,righttrigger:b7,leftstick:b10,rightstick:b11,dpup:h0.1,dpright:h0.2,dpdown:h0.4,dpleft:h0.8,leftx:a0,lefty:a1,rightx:a2,righty:a3,platform:Windows,"
static var _layouts_added := false

static func layout_lines() -> Array[String]:
	var lines: Array[String] = []
	for guid in POWERA_SWITCH2_GUIDS:
		lines.append("%s,PowerA Advantage Wired Controller for Nintendo Switch 2,%s" % [guid, POWERA_SWITCH2_LAYOUT])
	return lines

# Registered once, and applied to a pad that is already plugged in, so it
# works whether the pad was connected before the game started or after.
static func add_layouts() -> void:
	if _layouts_added:
		return
	_layouts_added = true
	for line in layout_lines():
		Input.add_joy_mapping(line, true)

var bindings: Dictionary = defaults()
# While the site menu is up the pad drives the menu, not the machines: every
# read through value() is nothing, and the menu reads through menu_value().
var menu_open := false
var saved := false
# True when a saved profile was found and thrown away for being from an older
# layout. Discarding it is right - a stale profile is how the pad ended up
# with Plus and Minus the wrong way round - but doing it SILENTLY is how a
# player who had set their pad up by hand found it back on the defaults with
# nothing on screen to say why. The sandbox says so when this is set.
var discarded_profile := false

func _init() -> void:
	add_layouts()
	load_saved()

static func pad_id() -> int:
	var found := Input.get_connected_joypads()
	return int(found[0]) if found.size() > 0 else -1

static func connected() -> bool:
	return pad_id() >= 0

# -1..1 for an axis action, 0 or 1 for a button action.
func value(id: String) -> float:
	if menu_open:
		return 0.0
	return menu_value(id)

func menu_value(id: String) -> float:
	var pad := pad_id()
	if pad < 0 or not bindings.has(id):
		return 0.0
	var bind: Dictionary = bindings[id]
	match int(bind.get("type", BIND_BUTTON)):
		BIND_AXIS:
			return reading(Input.get_joy_axis(pad, int(bind["axis"])), bind)
		BIND_PAIR:
			return float(Input.is_joy_button_pressed(pad, int(bind["plus"]))) \
				- float(Input.is_joy_button_pressed(pad, int(bind["minus"])))
		_:
			return float(Input.is_joy_button_pressed(pad, int(bind["button"])))

# What one raw axis reading means for a binding. Pulled out of value() so it
# can be tested without a pad plugged in: a released trigger reporting -1 has
# to come out as nothing, and nothing in the suite could ever have shown that,
# because the pad gate drives a stand-in that replaces this whole function.
static func reading(raw: float, bind: Dictionary) -> float:
	var trigger: bool = int(bind.get("axis", -1)) in TRIGGER_AXES
	if trigger:
		raw = clampf(raw, 0.0, 1.0)
	if absf(raw) < (TRIGGER_DEADZONE if trigger else DEADZONE):
		return 0.0
	# Rescale past the deadzone so the first movement off centre is not a
	# step, which is what makes fine work possible.
	var edge: float = TRIGGER_DEADZONE if trigger else DEADZONE
	var scaled := (absf(raw) - edge) / (1.0 - edge)
	return clampf(scaled, 0.0, 1.0) * signf(raw) * float(bind.get("dir", 1.0))

func pressed(id: String) -> bool:
	return value(id) > 0.5

func label_for(id: String) -> String:
	if not bindings.has(id):
		return "unbound"
	var bind: Dictionary = bindings[id]
	match int(bind.get("type", BIND_BUTTON)):
		BIND_AXIS:
			return "axis %d%s" % [int(bind["axis"]),
				"" if float(bind.get("dir", 1.0)) > 0.0 else " (inverted)"]
		BIND_PAIR:
			return "buttons %d/%d" % [int(bind["plus"]), int(bind["minus"])]
		_:
			return "button %d" % int(bind["button"])

# What a binding is called ON THE PAD IN THE PLAYER'S HANDS.
#
# Godot names pad controls by POSITION, using the Xbox layout: the button at
# the bottom of the diamond is "A" whatever is printed on it. On a Nintendo
# pad the printing disagrees - Godot's A is Nintendo's B, Godot's Y is
# Nintendo's X - so a control list written from the Godot names tells the
# player to press the wrong button. Every number here is translated to what
# is actually moulded into this pad, which is the only name worth printing.
const NINTENDO_BUTTONS := {
	0: "B", 1: "A", 2: "Y", 3: "X",
	4: "Minus (-)", 5: "Home", 6: "Plus (+)",
	7: "left stick click", 8: "right stick click",
	9: "L", 10: "R",
	11: "D-pad up", 12: "D-pad down", 13: "D-pad left", 14: "D-pad right",
}
const NINTENDO_AXES := {
	0: "left stick sideways", 1: "left stick forward/back",
	2: "right stick sideways", 3: "right stick forward/back",
	4: "ZL", 5: "ZR",
}

static func human(bind: Dictionary) -> String:
	match int(bind.get("type", BIND_BUTTON)):
		BIND_AXIS:
			var axis := int(bind.get("axis", -1))
			return String(NINTENDO_AXES.get(axis, "axis %d" % axis))
		BIND_PAIR:
			return "%s / %s" % [NINTENDO_BUTTONS.get(int(bind.get("plus", -1)), "?"),
				NINTENDO_BUTTONS.get(int(bind.get("minus", -1)), "?")]
		_:
			var button := int(bind.get("button", -1))
			return String(NINTENDO_BUTTONS.get(button, "button %d" % button))

func human_for(id: String) -> String:
	if not bindings.has(id):
		return "unbound"
	return human(bindings[id])

# What the pad is sending RIGHT NOW, named the way the pad is labelled.
#
# This is the one place in the game allowed to read the joypad outside the
# bindings, because reporting what the hardware says is the whole point of it:
# a control bound to nothing can still be identified by pressing it and
# reading this line. Everything that MOVES a machine goes through value().
static func raw_report(pad: int) -> String:
	if pad < 0:
		return "no controller"
	var sending := ""
	for button in range(16):
		if Input.is_joy_button_pressed(pad, button):
			sending += " %s [button %d]" % [
				NINTENDO_BUTTONS.get(button, "?"), button]
	for axis in range(6):
		var at: float = Input.get_joy_axis(pad, axis)
		if absf(at) > 0.25:
			sending += " %s [axis %d] %+.2f" % [
				NINTENDO_AXES.get(axis, "?"), axis, at]
	return sending if sending != "" else " nothing"

func bind_button(id: String, button: int) -> void:
	bindings[id] = {"type": BIND_BUTTON, "button": button}

# Captured by pushing the stick the way the prompt asks, so the direction is
# recorded along with the axis and nothing has to be guessed or inverted later.
func bind_axis(id: String, axis: int, pushed_value: float) -> void:
	bindings[id] = {"type": BIND_AXIS, "axis": axis,
		"dir": 1.0 if pushed_value > 0.0 else -1.0}

func save() -> void:
	discarded_profile = false
	var file := ConfigFile.new()
	file.set_value("meta", "profile_version", PROFILE_VERSION)
	for id in bindings:
		file.set_value("pad", str(id), bindings[id])
	if file.save(SAVE_PATH) == OK:
		saved = true

func load_saved() -> void:
	var file := ConfigFile.new()
	if file.load(SAVE_PATH) != OK:
		return
	# Discard older profiles so stale trigger/stick or Plus/Minus
	# assignment cannot override the agreed Switch-controller defaults.
	if int(file.get_value("meta", "profile_version", 0)) != PROFILE_VERSION:
		discarded_profile = true
		return
	for id in file.get_section_keys("pad"):
		var stored = file.get_value("pad", id)
		if stored is Dictionary and stored.has("type"):
			bindings[id] = stored
	saved = true

func forget() -> void:
	bindings = defaults()
	saved = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
