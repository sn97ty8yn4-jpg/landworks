# Fine ground: 0.15 m near a working machine, 0.45 m everywhere else.
#
# What has to hold:
#   - chunks near the machine go fine, and only those;
#   - a cut narrower than a cell leaves an edge INSIDE the cell, which the
#     0.45 m grid alone cannot show, and does not go below the tooth;
#   - the nine offsets in a cell always sum to zero, so the shape carries no
#     volume and the mass ledger does not move by a gram;
#   - what the machine collides with is what is drawn;
#   - ten seconds after the machine leaves the chunk is coarse again, its
#     coarse collision back where it was, and the shape it had comes back
#     when the machine does - and survives a save.
extends SceneTree

const EARTH = preload("res://landworks/scripts/earthworks.gd")

var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func _bank(height: float):
	var soil = EARTH.new()
	soil.material_mechanics = true
	root.add_child(soil)
	soil.set_physics_process(false)
	soil.set_process(false)
	for id in range(soil.N * soil.N):
		soil.material_ids[id] = 1
		soil.loose_depth[id] = 0.0
		soil.columns[id] = MaterialBatch.bank("clay",
			(height - soil.BEDROCK_HEIGHT) * soil.CELL * soil.CELL)
		soil._sync_column(id)
	soil.initial_mass = soil.mass_totals()
	soil._ground_m3 = soil.measure_ground_volume_m3()
	return soil

# The fine bookkeeping, then the regular terrain pass that uploads the
# coarse collider and retires chunks that have been let go.
func _settle(soil, seconds: float) -> void:
	for n in range(int(seconds / 0.1)):
		soil._fine_update(0.1)
	soil._process(0.0)
	soil._rebuild_terrain(soil._chunks_across * soil._chunks_across)

func _run() -> void:
	var soil = _bank(1.0)
	var mid: int = int((soil.N - 1) / 2)
	var id: int = soil._idx(mid, mid)
	var here: Vector2 = soil._grid_local(mid, mid)
	var machine := Vector3(here.x, 1.0, here.y)

	# 1. Nothing is fine until a machine is working there.
	_settle(soil, 1.0)
	check(soil.fine_chunk_count() == 0, "fine ground with no machine")
	var t0 := Time.get_ticks_usec()
	soil.set_fine_focus([machine] as Array[Vector3])
	_settle(soil, 3.0)
	var bring_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var count: int = soil.fine_chunk_count()
	check(count >= 4 and count <= 16, "fine chunks around one machine: %d" % count)
	check(soil.is_fine_at(machine), "the machine's own ground is not fine")
	check(not soil.is_fine_at(machine + Vector3(30.0, 0.0, 0.0)), "ground 30 m away went fine")
	var coarse_collision: float = soil._collision_map[id] * soil.CELL
	check(coarse_collision < 1.0 - soil.FINE_SINK_M + 0.01,
		"coarse collider under fine ground not moved aside: %.2f" % coarse_collision)

	# 2. A narrow cut along the far side of the middle cell. Its centre is
	# inside the tool's reach and its near row is not.
	var mass_before: float = soil.mass_error_kg()
	var tooth := 0.70
	var line_z: float = here.y + soil.FINE_CELL
	var t1 := Time.get_ticks_usec()
	for pass_number in range(40):
		for step in range(40):
			var a := Vector3(here.x - 2.0 + step * 0.1, tooth, line_z)
			var b := a + Vector3(0.1, 0.0, 0.0)
			var proposal: Dictionary = soil.propose_cut(a, b, 0.3, 1.0)
			soil.commit_cut(proposal, INF, INF)
	var cut_ms := float(Time.get_ticks_usec() - t1) / 1000.0
	soil._fine_slump()
	soil._process(0.0)
	var k: int = 3 * mid
	var l: int = 3 * mid
	var on_line: float = soil._fine_vertex_height(k, l + 1)
	var near_row: float = soil._fine_vertex_height(k, l - 1)
	print("FINE cut: cell mean %.3f, on the line %.3f, near row %.3f, tooth %.2f" % [
		soil.height_values[id], on_line, near_row, tooth])
	check(soil.height_values[id] < 0.97, "the cut took nothing: %.3f" % soil.height_values[id])
	check(near_row - on_line > 0.10,
		"no edge inside the cell: line %.3f, near row %.3f" % [on_line, near_row])
	check(on_line > tooth - 0.03, "cut below the tooth: %.3f" % on_line)
	var drawn_line: float = soil.surface_height_mesh(Vector3(here.x, 0.0, line_z))
	var drawn_near: float = soil.surface_height_mesh(Vector3(here.x, 0.0, here.y - soil.FINE_CELL))
	check(drawn_near - drawn_line > 0.10, "contact height does not see the edge")

	# 3. The shape holds no volume of its own: on this flat bank each cell's
	# nine points still average to the cell's own height in the ledger.
	# And cutting only ever lowers: nothing anywhere stands above the bank
	# it started as, which is what a heaving rim would do.
	var worst := 0.0
	var highest := -INF
	for cell in soil._fine_worked:
		var ci: int = int(cell) % soil.N
		var cj: int = int(cell) / soil.N
		var total := 0.0
		for s in range(9):
			var fine_h: float = soil._fine_vertex_height(3 * ci - 1 + s % 3, 3 * cj - 1 + s / 3)
			total += fine_h
			highest = maxf(highest, fine_h)
		worst = maxf(worst, absf(total / 9.0 - soil.height_values[int(cell)]))
	check(worst < 0.002, "fine ground does not average to the ledger: %.4f m" % worst)
	check(highest < 1.0 + 0.003, "the rim heaved: %.3f m on a 1.0 m bank" % highest)
	var mass_error: float = soil.mass_error_kg()
	check(absf(mass_error - mass_before) < 0.5, "mass moved: %.3f kg" % (mass_error - mass_before))

	# 4. What is collided with is what is drawn.
	var slot: int = (mid / soil.CHUNK) + (mid / soil.CHUNK) * soil._chunks_across
	var rec: Dictionary = soil.fine_chunks.get(slot, {})
	check(not rec.is_empty(), "middle chunk not fine")
	if not rec.is_empty():
		var kk: int = k - 3 * int(rec["i0"])
		var ll: int = l + 1 - 3 * int(rec["j0"])
		var collided: float = rec["map"][ll * int(rec["w"]) + kk] * soil.FINE_CELL
		check(absf(collided - on_line) < 0.002,
			"collider %.3f is not the drawn ground %.3f" % [collided, on_line])

	# 5. The machine leaves: coarse again after the linger, shape kept.
	soil.set_fine_focus([] as Array[Vector3])
	_settle(soil, 5.0)
	check(soil.fine_chunk_count() == count, "let go before the linger was up")
	_settle(soil, 7.0)
	check(soil.fine_chunk_count() == 0, "still fine after the machine left: %d" % soil.fine_chunk_count())
	check(absf(soil._collision_map[id] * soil.CELL - soil.height_values[id]) < 0.001,
		"coarse collider not put back")
	check(absf(soil.surface_height_mesh(Vector3(here.x, 0.0, line_z))
		- soil.surface_height_mesh(Vector3(here.x, 0.0, here.y - soil.FINE_CELL))) < 0.10,
		"coarse ground still showing the fine edge")
	soil.set_fine_focus([machine] as Array[Vector3])
	_settle(soil, 3.0)
	var back: float = soil._fine_vertex_height(k, l + 1)
	check(absf(back - on_line) < 0.001, "shape not restored: %.3f vs %.3f" % [back, on_line])

	# 6. And it is saved.
	var snapshot: Dictionary = soil.fine_snapshot()
	soil._fine_clear()
	check(soil._fine_vertex_height(k, l + 1) > on_line + 0.05, "clear left the shape")
	soil.restore_fine(snapshot)
	soil.set_fine_focus([machine] as Array[Vector3])
	_settle(soil, 3.0)
	var saved: float = soil._fine_vertex_height(k, l + 1)
	check(absf(saved - on_line) < soil.FINE_SAVE_STEP_M,
		"saved shape off by %.3f" % (saved - on_line))

	print("FINE chunks=%d bring_in_ms=%.1f cut_1600_ms=%.1f worked_cells=%d" % [
		count, bring_ms, cut_ms, soil._fine_worked.size()])
	if failures.is_empty():
		print("FINE_GROUND PASS")
		quit(0)
	else:
		for reason in failures:
			print("FINE_GROUND FAIL: ", reason)
		quit(1)
