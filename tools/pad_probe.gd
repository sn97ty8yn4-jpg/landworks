# Records exactly what Windows reports for each control on the connected pad.
#
#   runtime/Godot_v4.6.3-stable_win64.exe --path . --script res://tools/pad_probe.gd
#
# A window asks for each control in turn: press it (or push the stick that
# way) and let go. A control the pad does not have can be skipped by waiting
# eight seconds. The result goes to field_test_results/pad_probe.json: the
# pad's name, GUID, whether Godot knows its layout, the axes at rest, and for
# each control the raw button or axis that moved. Nothing is changed in the
# game.
extends SceneTree

const STEPS := [
	["a", "Press A (right face button)"],
	["b", "Press B (bottom face button)"],
	["x", "Press X (top face button)"],
	["y", "Press Y (left face button)"],
	["l", "Press L (left shoulder)"],
	["r", "Press R (right shoulder)"],
	["zl", "Press ZL (left trigger) all the way"],
	["zr", "Press ZR (right trigger) all the way"],
	["minus", "Press Minus (-)"],
	["plus", "Press Plus (+)"],
	["home", "Press Home"],
	["capture", "Press Capture (square button)"],
	["ls_click", "Click the LEFT stick down"],
	["rs_click", "Click the RIGHT stick down"],
	["dpad_up", "Press D-pad UP"],
	["dpad_down", "Press D-pad DOWN"],
	["dpad_left", "Press D-pad LEFT"],
	["dpad_right", "Press D-pad RIGHT"],
	["paddle_left", "Press the LEFT rear paddle (wait to skip)"],
	["paddle_right", "Press the RIGHT rear paddle (wait to skip)"],
	["ls_right", "Push the LEFT stick fully RIGHT"],
	["ls_up", "Push the LEFT stick fully UP (away from you)"],
	["rs_right", "Push the RIGHT stick fully RIGHT"],
	["rs_up", "Push the RIGHT stick fully UP (away from you)"],
]
const SKIP_S := 8.0
const BUTTONS := 128
const AXES := 10

var label: Label
var pad := -1
var rest_axes: Array = []
var step := 0
var waiting_release := false
var waited := 0.0
var found: Dictionary = {}
var result := {}

func _initialize() -> void:
	root.size = Vector2i(900, 420)
	label = Label.new()
	label.add_theme_font_size_override("font_size", 30)
	label.position = Vector2(30, 30)
	label.size = Vector2(840, 360)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD
	root.add_child.call_deferred(label)

func _process(delta: float) -> bool:
	if label == null or not label.is_inside_tree():
		return false
	if pad < 0:
		var pads := Input.get_connected_joypads()
		if pads.is_empty():
			label.text = "No controller found.\nPlug the pad in; this waits for it."
			return false
		pad = int(pads[0])
		result = {"name": Input.get_joy_name(pad), "guid": Input.get_joy_guid(pad),
			"known_layout": Input.is_joy_known(pad), "info": Input.get_joy_info(pad),
			"all_pads": pads.map(func(p): return {"id": p, "name": Input.get_joy_name(p), "guid": Input.get_joy_guid(p)}),
			"controls": {}}
		waited = -1.0
		return false
	# Let go of everything for a second first, and take the rest reading then.
	if waited < 0.0:
		waited -= delta
		label.text = "Found: %s\n\nHands off the pad..." % Input.get_joy_name(pad)
		if waited < -1.5:
			rest_axes = []
			for a in AXES:
				rest_axes.append(Input.get_joy_axis(pad, a))
			result["axes_at_rest"] = rest_axes.duplicate()
			waited = 0.0
		return false
	if step >= STEPS.size():
		return false
	var id: String = STEPS[step][0]
	var moved := _moved()
	if waiting_release:
		if moved.is_empty():
			waiting_release = false
			step += 1
			waited = 0.0
			if step >= STEPS.size():
				_finish()
		return false
	waited += delta
	label.text = "%d / %d\n\n%s\n\n(wait %d s to skip)" % [step + 1, STEPS.size(), STEPS[step][1], int(ceil(SKIP_S - waited))]
	if not moved.is_empty():
		result["controls"][id] = moved
		waiting_release = true
	elif waited > SKIP_S:
		result["controls"][id] = "skipped"
		step += 1
		waited = 0.0
		if step >= STEPS.size():
			_finish()
	return false

# Everything that differs from rest right now.
func _moved() -> Dictionary:
	var out := {}
	var buttons := []
	for b in BUTTONS:
		if Input.is_joy_button_pressed(pad, b):
			buttons.append(b)
	if not buttons.is_empty():
		out["buttons"] = buttons
	var axes := {}
	for a in AXES:
		var v := Input.get_joy_axis(pad, a)
		if absf(v - float(rest_axes[a])) > 0.5:
			axes[str(a)] = snappedf(v, 0.01)
	if not axes.is_empty():
		out["axes"] = axes
	return out

func _finish() -> void:
	var path := ProjectSettings.globalize_path("res://field_test_results/pad_probe.json")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(result, "  "))
	f.close()
	label.text = "Done - thank you.\n\nSaved to field_test_results/pad_probe.json\nThis window closes in a moment."
	create_timer(3.0).timeout.connect(func(): quit(0))
