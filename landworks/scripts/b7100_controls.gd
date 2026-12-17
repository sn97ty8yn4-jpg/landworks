# The B7100's operator controls, moved by what the driver is doing: the
# steering wheel, the HST rocker pedal, the PTO lever and the lift lever.
#
# The V2L model has them as meshes at the body's origin with their pivots
# listed in its manifest; each is hung under a node at that pivot
# (mower_deck.gd's repivot) and turned about the manifest's axis. Cosmetic
# only: it reads the tractor and the sandbox, and changes nothing.
extends Node

const DECK = preload("res://landworks/scripts/mower_deck.gd")
const BODY_ORIGIN_M := 0.5083
# [pivot above the ground, axis, most it turns (rad)]
const CONTROLS := {
	"steering_wheel": [Vector3(0.0, 1.26, 0.3), Vector3(0.0, 0.9128, 0.4084), deg_to_rad(135.0)],
	"hst_rocker": [Vector3(0.403, 0.634, 0.125), Vector3(1, 0, 0), deg_to_rad(12.0)],
	"pto_lever": [Vector3(-0.27, 0.66, 0.43), Vector3(1, 0, 0), deg_to_rad(28.0)],
	"hydraulic_lever": [Vector3(0.29, 0.64, 0.57), Vector3(1, 0, 0), deg_to_rad(16.0)],
}

var tractor: RigidBody3D
var parts := {}
# Set by the sandbox: whether the PTO is engaged and how the lift is being
# worked (-1 down .. 1 up).
var pto := false
var lift_command := 0.0
var _pto_angle := 0.0
var _lift_angle := 0.0

func attach(machine: RigidBody3D) -> int:
	tractor = machine
	var body := tractor.find_child("Engineered_b7100_body", true, false)
	if body == null:
		return 0
	for part in CONTROLS:
		var pivot: Vector3 = CONTROLS[part][0]
		var holder := DECK.repivot(body, part, pivot - Vector3(0.0, BODY_ORIGIN_M, 0.0))
		if holder != null:
			parts[part] = holder
		else:
			push_warning("Landworks: B7100 control not found in the body model: " + part)
	return parts.size()

func _process(delta: float) -> void:
	if tractor == null or parts.is_empty():
		return
	_turn("steering_wheel", -float(tractor.steer_request))
	# The rocker's toe goes down for forward (the manifest's forward sign).
	_turn("hst_rocker", -float(tractor.throttle_request))
	_pto_angle = move_toward(_pto_angle, 1.0 if pto else 0.0, delta * 4.0)
	_turn("pto_lever", _pto_angle)
	_lift_angle = move_toward(_lift_angle, clampf(lift_command, -1.0, 1.0), delta * 6.0)
	_turn("hydraulic_lever", -_lift_angle)

func _turn(part: String, amount: float) -> void:
	var node: Node3D = parts.get(part)
	if node == null:
		return
	var spec: Array = CONTROLS[part]
	node.basis = Basis(Vector3(spec[1]).normalized(), clampf(amount, -1.0, 1.0) * float(spec[2]))
