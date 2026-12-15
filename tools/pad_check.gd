# Checks the game's controls on the pad in your hands, as the game reads them.
#
#   runtime/Godot_v4.6.3-stable_win64.exe --path . --script res://tools/pad_check.gd
#
# A window asks you to hold each control. It waits until the matching game
# action reads on, and fails a step if a DIFFERENT game action reads on
# instead, or if nothing does within ten seconds. The result goes to
# field_test_results/pad_check.json. Nothing in the game is changed.
extends SceneTree

const PAD = preload("res://landworks/scripts/pad_bindings.gd")
const WAIT_S := 10.0
# What to hold, and the game action that must read on.
const STEPS := [
	["Hold ZR", "drive_forward", "tractor forward / right track forward"],
	["Hold ZL", "drive_reverse", "tractor reverse / left track forward"],
	["Hold L", "track_left_rev", "left track reverse"],
	["Hold R", "track_right_rev", "right track reverse"],
	["Hold Minus (-)", "swap_machine", "change machine"],
	["Hold Plus (+)", "reset_machines", "reset machines"],
	["Hold A", "couple", "strap / hitch"],
	["Hold D-pad UP", "blade_up", "blade up"],
	["Hold D-pad DOWN", "blade_down", "blade down"],
	["Hold D-pad LEFT", "offset_left", "boom offset left"],
	["Hold D-pad RIGHT", "offset_right", "boom offset right"],
	["Push the LEFT stick fully UP", "arm", "arm out"],
	["Push the LEFT stick fully RIGHT", "swing", "slew right / steer right"],
	["Pull the RIGHT stick fully BACK", "boom", "boom up"],
	["Push the RIGHT stick fully LEFT", "bucket", "bucket curl"],
]
# Actions that share a control by design and so read together.
const SHARED := {
	"drive_forward": ["track_right_fwd"], "drive_reverse": ["track_left_fwd"],
	"swing": ["steer"],
}

var pad
var label: Label
var step := -1
var waited := 0.0
var held_for := 0.0
var releasing := false
var results := []

func _initialize() -> void:
	pad = PAD.new()
	root.size = Vector2i(900, 420)
	label = Label.new()
	label.add_theme_font_size_override("font_size", 30)
	label.position = Vector2(30, 30)
	label.size = Vector2(840, 360)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD
	root.add_child.call_deferred(label)

func _on() -> Array:
	var on := []
	for action in PAD.ACTIONS:
		var id := String(action["id"])
		if absf(pad.value(id)) > 0.5:
			on.append(id)
	return on

func _process(delta: float) -> bool:
	if label == null or not label.is_inside_tree():
		return false
	if not PAD.connected():
		label.text = "No controller found.\nPlug the pad in; this waits for it."
		return false
	if step < 0:
		label.text = "Found: %s\n\nHands off the pad..." % Input.get_joy_name(PAD.pad_id())
		waited += delta
		if waited > 1.5:
			step = 0
			waited = 0.0
		return false
	if step >= STEPS.size():
		return false
	var on := _on()
	if releasing:
		if on.is_empty():
			releasing = false
			step += 1
			waited = 0.0
			held_for = 0.0
			if step >= STEPS.size():
				_finish()
		else:
			label.text = "Let go..."
		return false
	var want: String = STEPS[step][1]
	var allowed: Array = [want] + SHARED.get(want, [])
	waited += delta
	label.text = "%d / %d\n\n%s\n(should do: %s)\n\n%d s" % [step + 1, STEPS.size(), STEPS[step][0], STEPS[step][2], int(ceil(WAIT_S - waited))]
	if not on.is_empty():
		held_for += delta
		# A short hold, so the moment of pressing is not judged mid-travel.
		if held_for > 0.25:
			var stray := on.filter(func(id): return not allowed.has(id))
			var ok: bool = on.has(want) and stray.is_empty()
			results.append({"control": STEPS[step][0], "expected": want, "read_on": on, "ok": ok})
			releasing = true
	else:
		held_for = 0.0
	if not releasing and waited > WAIT_S:
		results.append({"control": STEPS[step][0], "expected": want, "read_on": [], "ok": false})
		step += 1
		waited = 0.0
		if step >= STEPS.size():
			_finish()
	return false

func _finish() -> void:
	var bad := results.filter(func(r): return not r["ok"])
	var out := {"pad": Input.get_joy_name(PAD.pad_id()), "guid": Input.get_joy_guid(PAD.pad_id()),
		"passed": bad.is_empty(), "steps": results}
	var path := ProjectSettings.globalize_path("res://field_test_results/pad_check.json")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "  "))
	f.close()
	var text := "ALL CONTROLS CORRECT" if bad.is_empty() else "%d WRONG:\n" % bad.size()
	for r in bad:
		text += "%s -> %s\n" % [r["control"], ", ".join(r["read_on"]) if not r["read_on"].is_empty() else "nothing"]
	label.text = text + "\n\nSaved to field_test_results/pad_check.json"
	create_timer(6.0).timeout.connect(func(): quit(0))
