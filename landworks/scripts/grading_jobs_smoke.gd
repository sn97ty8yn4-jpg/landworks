# Grading jobs score the ground the way a surveyor would.
#
# Runs against the soil alone (legacy columns, so a height can be set as a
# fixture without a conserved mixture to keep in step - the score only ever
# reads heights). Checks the design surfaces, that a fresh job reports the
# work it really holds, that ground brought to design completes it with the
# right stars, that the stakes say C and F the right way round, and that the
# overlay covers every cell of the job.
extends SceneTree

const EARTH = preload("res://landworks/scripts/earthworks.gd")
const GRADING = preload("res://landworks/scripts/grading_jobs.gd")

var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var soil = EARTH.new()
	soil.position = Vector3(0, 0, -20)
	root.add_child(soil)
	soil.set_physics_process(false)
	var jobs = GRADING.new()
	root.add_child(jobs)
	jobs.set_process(false)
	jobs.setup(soil)
	var area: float = soil.CELL * soil.CELL

	# --- design surfaces ---
	var swale: Dictionary = GRADING.JOBS[1]
	var invert: float = GRADING.design_height(swale, Vector2(-4.0, -16.5))
	var batter: float = GRADING.design_height(swale, Vector2(-4.0, -16.5 + 0.45 + 0.4125))
	check(absf(invert - (-0.03 - 0.55)) < 0.001, "Swale invert is at %.3f" % invert)
	check(absf(batter - (-0.03 - 0.275)) < 0.01, "Swale batter half way up is at %.3f" % batter)
	check(is_nan(GRADING.design_height(swale, Vector2(-4.0, -12.0))),
		"The swale reaches ground it does not cover")

	# --- a fresh footing pad: all cut, nothing done ---
	var pad: Dictionary = GRADING.JOBS[0]
	var cells: int = jobs.cells.size()
	var expect_cells: float = (pad["size"].x / soil.CELL) * (pad["size"].y / soil.CELL)
	check(absf(float(cells) - expect_cells) <= expect_cells * 0.25,
		"Footing pad covers %d cells, expected about %.0f" % [cells, expect_cells])
	var depth: float = -0.03 - float(pad["level"])
	var expect_cut: float = float(cells) * area * (depth - GRADING.TOLERANCE_M)
	check(jobs.on_grade_fraction < 0.01, "A fresh pad reads %.0f%% on grade"
		% (jobs.on_grade_fraction * 100.0))
	check(absf(jobs.cut_left_m3 - expect_cut) < expect_cut * 0.05,
		"Cut left %.2f m3, expected %.2f" % [jobs.cut_left_m3, expect_cut])
	check(jobs.fill_left_m3 < 0.001, "A pad below grade asks for fill")
	var stake: String = jobs._stakes[0]["label"].text
	check(stake.begins_with("C 0.3"), "Stake beside an uncut pad reads '%s'" % stake)
	check(jobs._overlay.mesh != null and jobs._overlay.mesh.get_surface_count() == 1
		and jobs._overlay.mesh.surface_get_array_len(0) == cells * 6,
		"The overlay does not cover every cell of the job")
	print("GRADING_FRESH cells=", cells, " cut_left_m3=", jobs.cut_left_m3,
		" expect_m3=", expect_cut, " stake=", stake)

	# --- graded to within 20 mm everywhere: complete, three stars ---
	jobs.elapsed_s = 125.0
	for n in range(cells):
		var wobble := 0.02 if n % 2 == 0 else -0.015
		soil._set_height(jobs.cells[n], jobs.targets[n] + wobble)
	jobs.evaluate()
	check(jobs.completed, "A pad graded to 20 mm everywhere is not complete")
	check(jobs.stars == 3, "A pad graded to 20 mm earned %d stars" % jobs.stars)
	check(jobs.cut_left_m3 < 0.001 and jobs.fill_left_m3 < 0.001,
		"Graded pad still reports cut %.3f / fill %.3f" % [jobs.cut_left_m3, jobs.fill_left_m3])
	check(jobs._stakes[0]["label"].text == "ON GRADE",
		"A stake beside a graded pad reads '%s'" % jobs._stakes[0]["label"].text)
	check(jobs.hud_text().contains("COMPLETE in 02:05"),
		"The HUD does not report the finish: " + jobs.hud_text())
	print("GRADING_DONE stars=", jobs.stars, " fine=", jobs.fine_fraction,
		" hud=", jobs.hud_text().replace("\n", " / "))

	# --- overdug by 200 mm: the stakes say fill ---
	for n in range(cells):
		soil._set_height(jobs.cells[n], jobs.targets[n] - 0.20)
	jobs.start_job(0)
	check(jobs._stakes[0]["label"].text == "F 0.20",
		"A stake beside an overdug pad reads '%s'" % jobs._stakes[0]["label"].text)
	check(not jobs.completed, "An overdug pad counted as complete")
	check(absf(jobs.fill_left_m3 - float(cells) * area * 0.15) < 0.05,
		"Overdug pad reports %.2f m3 of fill" % jobs.fill_left_m3)

	# --- the bund is a fill job ---
	jobs.start_job(2)
	check(jobs.fill_left_m3 > 4.0 and jobs.cut_left_m3 < 0.001,
		"The bund should be all fill: cut %.2f fill %.2f" % [jobs.cut_left_m3, jobs.fill_left_m3])
	jobs.next_job()
	check(jobs.job_index == 0, "Next job does not cycle back to the first")

	for failure in failures: push_error(failure)
	print("GRADING_JOBS ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
