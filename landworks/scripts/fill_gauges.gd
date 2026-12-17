# How full each thing that carries soil is, at a glance: a small bucket drawn
# for each - the excavator's bucket, the tipping trailer, the rollover tipper -
# filled to its level, with the percentage under it. The one belonging to the
# machine in hand is drawn bright, the others dimmed.
#
# The sandbox sets `gauges` every frame: [label, fraction 0..1+, in hand].
# Over full (heaped past the rated volume) shows as a crown over the rim.
extends Control

const SIZE := Vector2(46.0, 38.0)
const GAP := 24.0
const SOIL := Color("#8a5a34")
const SOIL_TOP := Color("#a8754a")
const RIM := Color("#fff3dc")
const BACK := Color(0.045, 0.085, 0.084, 0.70)

var gauges: Array = []

func set_gauges(list: Array) -> void:
	gauges = list
	var wide := float(list.size()) * (SIZE.x + GAP) + GAP * 0.5
	custom_minimum_size = Vector2(wide, SIZE.y + 48.0)
	size = custom_minimum_size
	queue_redraw()

func _draw() -> void:
	if gauges.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO, size), BACK)
	var font := get_theme_default_font()
	var x := GAP * 0.75
	for g in gauges:
		var label: String = g[0]
		var fraction: float = maxf(float(g[1]), 0.0)
		var in_hand: bool = g[2]
		var shade := 1.0 if in_hand else 0.55
		var top := 8.0
		# A bucket: wider at the rim than at the base.
		var rim_l := Vector2(x, top)
		var rim_r := Vector2(x + SIZE.x, top)
		var base_r := Vector2(x + SIZE.x * 0.82, top + SIZE.y)
		var base_l := Vector2(x + SIZE.x * 0.18, top + SIZE.y)
		var level := clampf(fraction, 0.0, 1.0)
		if level > 0.0:
			var y := top + SIZE.y * (1.0 - level)
			var t := (y - top) / SIZE.y
			var left := x + SIZE.x * 0.18 * t
			var right := x + SIZE.x - SIZE.x * 0.18 * t
			var soil := PackedVector2Array([Vector2(left, y), Vector2(right, y), base_r, base_l])
			draw_colored_polygon(soil, SOIL * Color(1, 1, 1, shade))
			draw_line(Vector2(left, y), Vector2(right, y), SOIL_TOP * Color(1, 1, 1, shade), 2.0)
		if fraction > 1.0:
			# Heaped: a mound over the rim, as high as the excess.
			var heap := minf(fraction - 1.0, 0.5) * SIZE.y
			var mound := PackedVector2Array()
			for k in 9:
				var a := PI * float(k) / 8.0
				mound.append(Vector2(x + SIZE.x * 0.5 - cos(a) * SIZE.x * 0.5, top - sin(a) * heap))
			draw_colored_polygon(mound, SOIL_TOP * Color(1, 1, 1, shade))
		var outline := PackedVector2Array([rim_l, base_l, base_r, rim_r])
		draw_polyline(outline, RIM * Color(1, 1, 1, shade), 2.5 if in_hand else 1.5)
		# The bail handle.
		draw_arc(Vector2(x + SIZE.x * 0.5, top + 2.0), SIZE.x * 0.42, PI * 1.08, PI * 1.92, 12,
			RIM * Color(1, 1, 1, shade * 0.8), 1.5)
		var pct := "%d%%" % int(round(fraction * 100.0))
		draw_string(font, Vector2(x - GAP * 0.4, top + SIZE.y + 17.0), pct,
			HORIZONTAL_ALIGNMENT_CENTER, SIZE.x + GAP * 0.8, 15, RIM * Color(1, 1, 1, shade))
		draw_string(font, Vector2(x - GAP * 0.4, top + SIZE.y + 33.0), label,
			HORIZONTAL_ALIGNMENT_CENTER, SIZE.x + GAP * 0.8, 12, RIM * Color(1, 1, 1, shade * 0.9))
		x += SIZE.x + GAP
