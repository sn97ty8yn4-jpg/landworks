# Check the 109-block starting yard survives settling and its clear/restore path.
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const STARTING_BLOCKS := 109
var failures: Array[String] = []

func check(value: bool, message: String) -> void:
	if not value:
		failures.append(message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var world: Node3D = WORLD.instantiate()
	root.add_child(world)
	await process_frame
	var yard: Node = world.block_yard
	check(yard.blocks.size() == STARTING_BLOCKS,
		"Startup has %d blocks, expected %d" % [yard.blocks.size(), STARTING_BLOCKS])
	var hidden := 0
	for block in yard.blocks:
		if not is_instance_valid(block) or not block.is_visible_in_tree():
			hidden += 1
	check(hidden == 0, "%d startup blocks are missing or hidden" % hidden)
	for _tick in range(240):
		await physics_frame
	var alive := 0
	for block in yard.blocks:
		if is_instance_valid(block) and block.is_visible_in_tree():
			alive += 1
	check(alive == STARTING_BLOCKS,
		"Only %d of %d blocks remained visible after settling" % [alive, STARTING_BLOCKS])
	world._clear_blocks()
	await process_frame
	await physics_frame
	var restored := 0
	for block in yard.blocks:
		if is_instance_valid(block) and block.is_visible_in_tree():
			restored += 1
	check(restored == STARTING_BLOCKS,
		"Clear/restore left %d visible blocks, expected %d" % [restored, STARTING_BLOCKS])
	print("BLOCK_STOCK startup=", STARTING_BLOCKS, " settled=", alive,
		" restored=", restored)
	for failure in failures:
		push_error(failure)
	print("BLOCK_STOCK ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
