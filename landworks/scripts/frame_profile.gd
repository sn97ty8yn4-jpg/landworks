# Measures where a frame goes in the real renderer, under real work.
#
# This exists because the handover has carried "55 fps with a p95 of 31.9 ms,
# cause not identified" without anything ever measuring it, and the dig area
# and block count are about to grow by several times. Scaling first and
# measuring afterwards would mean never knowing which of the two made it
# worse.
#
# It drives the machine rather than watching an idle yard: an idle frame tells
# you nothing about a terrain rebuild, because nothing is dirty. The bucket is
# put into the bank and worked, so the cut, the slump and the mesh rebuild all
# run the way they do in play.
#
# Run with the GL Compatibility renderer under xvfb, as with the other
# rendered checks. Headless would measure a null renderer and report a frame
# time that does not exist.
extends SceneTree

const SCENE = preload("res://landworks/scenes/sandbox_world.tscn")
const PROBE = preload("res://landworks/scripts/frame_probe.gd")

var frame_ms := PackedFloat32Array()
var physics_ms := PackedFloat32Array()
var draw_calls := PackedFloat32Array()
var primitives := PackedFloat32Array()
var active_bodies := PackedFloat32Array()

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	var sandbox := SCENE.instantiate()
	root.add_child.call_deferred(sandbox)
	call_deferred("_measure", sandbox)

static func _percentile(series: PackedFloat32Array, fraction: float) -> float:
	if series.is_empty():
		return 0.0
	var sorted := series.duplicate()
	sorted.sort()
	return sorted[clampi(int(round(fraction * float(sorted.size() - 1))), 0,
		sorted.size() - 1)]

static func _mean(series: PackedFloat32Array) -> float:
	if series.is_empty():
		return 0.0
	var total := 0.0
	for value in series:
		total += value
	return total / float(series.size())

func _sample() -> void:
	frame_ms.append(float(Performance.get_monitor(Performance.TIME_PROCESS)
		+ Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0)
	physics_ms.append(float(Performance.get_monitor(
		Performance.TIME_PHYSICS_PROCESS)) * 1000.0)
	draw_calls.append(float(Performance.get_monitor(
		Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	primitives.append(float(Performance.get_monitor(
		Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
	active_bodies.append(float(Performance.get_monitor(
		Performance.PHYSICS_3D_ACTIVE_OBJECTS)))

func _band(title: String, series: PackedFloat32Array, unit: String) -> void:
	print("FRAME_TOTAL %-22s mean=%8.3f p95=%8.3f max=%8.3f %s" % [
		title, _mean(series), _percentile(series, 0.95),
		_percentile(series, 1.0), unit])

func _measure(sandbox: Node3D) -> void:
	await process_frame
	var seconds := 20.0
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--seconds="):
			seconds = float(argument.trim_prefix("--seconds="))

	# Settle before measuring: the first second is asset upload and the block
	# bay coming to rest, which is not what a frame looks like in play.
	for _warm in range(180):
		await physics_frame

	var digger = sandbox.digger
	PROBE.reset()
	PROBE.active = true
	var ticks := int(seconds * 120.0)
	for tick in range(ticks):
		# Work the machine. A cycle of about four seconds: drop the boom and
		# curl into the bank, lift out, swing, and back. The exact pose does
		# not matter; keeping the bucket in the soil does, because an idle
		# bucket dirties no terrain and rebuilds no mesh.
		var phase: float = fmod(float(tick) / 120.0, 4.0)
		if phase < 1.4:
			digger.target_angles["boom"] = -0.55
			digger.target_angles["arm"] = -1.90
			digger.target_angles["bucket"] = -1.30
		elif phase < 2.2:
			digger.target_angles["bucket"] = -0.30
			digger.target_angles["arm"] = -1.10
		elif phase < 3.2:
			digger.target_angles["boom"] = 0.45
			digger.slew_target_rad = 0.9
		else:
			digger.target_angles["bucket"] = -1.55
			digger.slew_target_rad = 0.0
		await physics_frame
		_sample()
	PROBE.active = false

	print("FRAME_PROFILE seconds=", seconds, " renderer=gl_compatibility")
	_band("frame (process+phys)", frame_ms, "ms")
	_band("physics", physics_ms, "ms")
	_band("draw calls", draw_calls, "")
	_band("primitives", primitives, "")
	_band("active bodies", active_bodies, "")
	var soil = sandbox.earth
	print("FRAME_SCALE heightfield=", soil.N, "x", soil.N,
		" cells=", soil.N * soil.N, " cell_m=", soil.CELL,
		" bedrock_m=", soil.BEDROCK_HEIGHT,
		" blocks=", sandbox.block_yard.blocks.size(),
		" props=", sandbox.props.size())
	print(PROBE.report("sandbox, machine working"))
	quit(0)
