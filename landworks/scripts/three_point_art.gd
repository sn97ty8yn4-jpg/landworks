# The tractor's three-point linkage, drawn to follow what the linkage is
# doing: two lower links from their pivots under the axle housing to the
# ball ends, the top link to the implement's clevis, and the rockshaft lift
# arms with their drop rods down to the lower links.
#
# Cosmetic only. The ball ends are put where the blade's hitch actually is
# when one is on, so the drawing shows the linkage carrying it; with nothing
# on, they hang at the lift's last height.
extends Node3D

const STEEL := Color("#2f3335")
const ORANGE := Color("#e3701a")

# Tractor-frame pivots.
const LOWER_PIVOT := Vector3(0.30, -0.33, 0.70)
const TOP_PIVOT := Vector3(0.0, 0.10, 0.84)
const ROCKSHAFT := Vector3(0.24, 0.20, 0.66)
const BALL_SPREAD := 0.34
const TOP_CLEVIS := Vector3(0.0, 0.52, 0.10)

var bars: Dictionary = {}

func _ready() -> void:
	for key in ["lower_l", "lower_r", "top", "arm_l", "arm_r", "rod_l", "rod_r"]:
		var bar := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3.ONE
		bar.mesh = box
		var paint := StandardMaterial3D.new()
		paint.albedo_color = ORANGE if key.begins_with("lower") or key.begins_with("arm") else STEEL
		paint.roughness = 0.6
		bar.material_override = paint
		bar.name = "ThreePoint_" + key
		add_child(bar)
		bars[key] = bar
	# Top-link turnbuckle body and the ball ends.
	for side in [-1.0, 1.0]:
		var ball := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.045
		sphere.height = 0.09
		ball.mesh = sphere
		ball.name = "BallEnd_%s" % ("l" if side < 0.0 else "r")
		add_child(ball)
		bars["ball_" + ("l" if side < 0.0 else "r")] = ball

func _bar(key: String, a: Vector3, b: Vector3, thick: Vector2) -> void:
	var bar: MeshInstance3D = bars[key]
	var span := b - a
	var length := maxf(span.length(), 0.01)
	var up := Vector3.UP if absf(span.normalized().y) < 0.95 else Vector3.FORWARD
	bar.transform = Transform3D(Basis.looking_at(span, up).scaled(Vector3(thick.x, thick.y, length)),
		(a + b) * 0.5)

# `hitch_local` is the implement's hitch point (between the ball ends) and
# `clevis_local` its top-link point, both in the tractor's frame.
func pose(hitch_local: Vector3, clevis_local: Vector3) -> void:
	for side in [-1.0, 1.0]:
		var tag := "l" if side < 0.0 else "r"
		var pivot := Vector3(LOWER_PIVOT.x * side, LOWER_PIVOT.y, LOWER_PIVOT.z)
		var ball := hitch_local + Vector3(BALL_SPREAD * side, 0, 0)
		_bar("lower_" + tag, pivot, ball, Vector2(0.05, 0.08))
		(bars["ball_" + tag] as MeshInstance3D).position = ball
		# The lift arm points back from the rockshaft; its tip sits above the
		# lower link's mid-point, swung by how high the link has been raised.
		var mid := pivot.lerp(ball, 0.55)
		var shaft := Vector3(ROCKSHAFT.x * side, ROCKSHAFT.y, ROCKSHAFT.z)
		var tip := Vector3(mid.x, shaft.y + (mid.y - LOWER_PIVOT.y) * 0.55 - 0.05, mid.z - 0.02)
		_bar("arm_" + tag, shaft, tip, Vector2(0.05, 0.07))
		_bar("rod_" + tag, tip, mid, Vector2(0.03, 0.03))
	_bar("top", TOP_PIVOT, clevis_local, Vector2(0.05, 0.05))
