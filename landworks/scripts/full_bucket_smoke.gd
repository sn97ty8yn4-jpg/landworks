# A full bucket driven through a bank must still meet the bank.
#
# Before this, a bucket with no room left stopped cutting altogether, and
# the only thing between it and the soil was the uncut-contact spring, whose
# sideways drag is capped at 18% of its vertical push - so a full bucket
# could be curled through solid ground for next to nothing and the ground
# never knew. Now it cuts against the full heap's surcharge and what it cuts
# spills over the lip ahead of it.
#
# Runs playable_dig_regression's keyboard dig with the bucket loaded to
# capacity first, and checks that it stays within capacity, spills what it
# cuts, works against real resistance while doing so, and loses no soil.
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")

var world: Node3D
var failures: Array[String] = []
var peak_held := 0.0
var peak_full_force := 0.0

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func key(code: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)

func exercise(codes: Array, frames: int) -> void:
	for code in codes: key(code, true)
	for _frame in range(frames):
		await physics_frame
		var earth = world.earth
		peak_held = maxf(peak_held, earth.bucket_inventory.volume())
		if earth.MAX_BUCKET_M3 - earth.bucket_inventory.volume() < world.BUCKET_SPILL_ROOM_M3:
			peak_full_force = maxf(peak_full_force, earth.last_cut_force_n)
	for code in codes: key(code, false)

func _run() -> void:
	MEMORY.forget()
	world = WORLD.instantiate()
	root.add_child(world)
	world._select_machine(1)
	await exercise([], 120)
	var earth = world.earth
	await exercise([KEY_I], 180)
	await exercise([KEY_W], 840)
	await exercise([KEY_K], 480)
	# Brim it with bank clay at the foot of the bank - loaded any earlier it
	# pours out while the boom is raised - and count that as the start.
	var room: float = earth.MAX_BUCKET_M3 - earth.bucket_inventory.volume()
	if room > 0.0:
		earth.bucket_inventory.absorb(MaterialBatch.bank("clay", room))
	earth.initial_mass = earth.mass_totals()
	peak_held = earth.bucket_inventory.volume()
	var spilled_before: float = world.bucket_spilled_m3
	await exercise([KEY_L, KEY_P], 240)
	var spilled: float = world.bucket_spilled_m3 - spilled_before
	var error_kg: float = earth.mass_error_kg()
	print("FULL_BUCKET held_m3=%.3f max_m3=%.2f spilled_m3=%.3f full_force_n=%.0f mass_error_kg=%.4f"
		% [peak_held, earth.MAX_BUCKET_M3, spilled, peak_full_force, error_kg])
	check(peak_held <= earth.MAX_BUCKET_M3 + 0.001,
		"The full bucket took in more than it holds: %.3f m3" % peak_held)
	# How much spills varies run to run (5 to 26 litres measured), since the
	# keyboard is sampled per frame and a full bucket barely advances into
	# the bank. The line that matters is above zero: before, a full bucket
	# cut nothing at all and spilled exactly nothing.
	check(spilled > 0.001,
		"A full bucket curled through the bank spilled nothing: %.3f m3" % spilled)
	check(peak_full_force > 2000.0,
		"The full bucket met no cutting resistance: %.0f N" % peak_full_force)
	check(error_kg < 0.5, "Soil was lost or made: %.3f kg" % error_kg)
	for failure in failures: push_error(failure)
	print("FULL_BUCKET ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
