# Where the frame actually goes.
#
# The handover has carried "55 fps with a p95 of 31.9 ms, cause not
# identified" for some time, and the honest reason it stayed unidentified is
# that nothing measured it. A mean frame rate cannot tell you about a spike,
# and a spike is what a p95 twice the mean means.
#
# This is deliberately a static accumulator rather than an object threaded
# through every caller: the call sites are in the hottest loops in the
# project, and `if not active: return` on a static is the cheapest thing that
# can be written at the top of one. With `active` false the whole thing is two
# function calls and a branch per section per frame.
#
# Timings are WALL CLOCK around a section, so nested spans double-count
# against their parent on purpose - a parent's figure is meant to include its
# children, and the report prints them indented to make that plain.
extends RefCounted

static var active := false
static var _open: Dictionary = {}
static var _frame: Dictionary = {}
static var _samples: Dictionary = {}
static var _order: Array[String] = []
static var frames := 0

static func reset() -> void:
	_open.clear()
	_frame.clear()
	_samples.clear()
	_order.clear()
	frames = 0

static func enter(tag: String) -> void:
	if not active:
		return
	_open[tag] = Time.get_ticks_usec()

static func leave(tag: String) -> void:
	if not active:
		return
	if not _open.has(tag):
		return
	var spent: float = float(Time.get_ticks_usec() - int(_open[tag])) * 0.001
	_frame[tag] = float(_frame.get(tag, 0.0)) + spent
	_open.erase(tag)
	if not tag in _order:
		_order.append(tag)

# Called once per physics tick. Sections that did not run this tick record a
# zero rather than being left out: a pass that runs every fifteenth tick and
# costs 9 ms when it does has a small mean and a large p95, and leaving the
# quiet ticks out would hide exactly that shape.
static func end_frame() -> void:
	if not active:
		return
	frames += 1
	for tag in _order:
		if not _samples.has(tag):
			_samples[tag] = PackedFloat32Array()
		var series: PackedFloat32Array = _samples[tag]
		series.append(float(_frame.get(tag, 0.0)))
		_samples[tag] = series
	_frame.clear()
	_open.clear()

static func _percentile(series: PackedFloat32Array, fraction: float) -> float:
	if series.is_empty():
		return 0.0
	var sorted := series.duplicate()
	sorted.sort()
	var at: int = clampi(int(round(fraction * float(sorted.size() - 1))),
		0, sorted.size() - 1)
	return sorted[at]

static func _mean(series: PackedFloat32Array) -> float:
	if series.is_empty():
		return 0.0
	var total := 0.0
	for value in series:
		total += value
	return total / float(series.size())

# One line per section: mean, p95, worst, and how many ticks it did any work
# at all. The last column is what separates "slow every tick" from "a stall
# every so often", and they want completely different fixes.
static func report(title: String) -> String:
	var lines: Array[String] = []
	lines.append("FRAME_PROBE %s frames=%d" % [title, frames])
	lines.append("FRAME_PROBE %-26s %8s %8s %8s %8s" % [
		"section", "mean_ms", "p95_ms", "max_ms", "active"])
	for tag in _order:
		var series: PackedFloat32Array = _samples.get(tag, PackedFloat32Array())
		var busy := 0
		for value in series:
			if value > 0.0001:
				busy += 1
		lines.append("FRAME_PROBE %-26s %8.3f %8.3f %8.3f %8d" % [
			tag, _mean(series), _percentile(series, 0.95),
			_percentile(series, 1.0), busy])
	return "\n".join(lines)
