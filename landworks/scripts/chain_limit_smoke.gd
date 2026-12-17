# The lift chain has a length, and a block on the end of it cannot pay it out.
#
# Nine links at a kilogram each carrying a 973 kg block is a mass ratio of
# about 970 to 1, which is the case a chain of pin joints is worst at: the
# links are far too light to resist the load, so the chain stretches like
# elastic and the block sinks away from the tooth. Adding links or stiffening
# the pins does not fix a mass ratio.
#
# So the links are only what you see, and the length is held by a distance
# constraint solved straight between the machine and the load, mass-weighted,
# which is why the ratio stops mattering. This measures that: hang the
# heaviest block in the catalogue on it and ask how far past its own length
# the chain ever got.
extends SceneTree

const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
const KIT = preload("res://landworks/scripts/block_kit.gd")

# A chain is steel. A few centimetres of give across the whole run is the
# solver settling; a quarter of a metre is a bungee.
const ALLOWED_STRETCH_M := 0.08

var failures: Array[String] = []

func check(value: bool, reason: String) -> void:
	if not value: failures.append(reason)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var world = WORLD.instantiate()
	root.add_child(world)
	world._select_machine(1)
	for _boot in range(300):
		await physics_frame

	var digger = world.digger
	var strap = digger.strap
	check(strap != null, "The excavator has no lifting strap")

	# The heaviest block there is, hung on the tooth.
	var heaviest: String = "Block_Full"
	var block: RigidBody3D = world.block_yard.add_block(heaviest,
		digger.hook_point())
	check(block != null, "Could not make a block to hang on the chain")
	world.props.append(block)
	# Hung from the eye by its coupler, not made with its middle on the eye:
	# the eye is on the bucket's heel, and a block made there sits inside
	# the bucket and is thrown out of it, which snatched the chain 94 mm
	# before the boom had moved (once the quick hitch carried the bucket
	# further out). What this measures is the swing.
	var coupler: Vector3 = block.to_global(block.get_meta("coupler_point", Vector3.ZERO))
	block.global_position += digger.hook_point() + Vector3.DOWN * 0.05 - coupler
	block.linear_velocity = Vector3.ZERO
	strap.armed = true
	digger.update_strap(world.props)
	check(strap.is_coupled(), "The chain would not take hold of the block")
	check(strap.chain_length > 0.0, "The chain reports no length")

	# Hold it, then work the boom so the load swings and snatches.
	for tick in range(900):
		var phase: float = fmod(float(tick) / 120.0, 3.0)
		digger.target_angles["boom"] = 0.85 if phase < 1.5 else 0.10
		digger.target_angles["arm"] = -1.10
		await physics_frame
		world.block_yard.step(1.0 / 120.0, digger.attached_load)

	var hook: Vector3 = digger.hook_point()
	var load_point: Vector3 = block.to_global(
		block.get_meta("coupler_point", Vector3.ZERO))
	var span: float = hook.distance_to(load_point)
	var mass: float = KIT.mass_of(heaviest)

	print("CHAIN_LIMIT block_kg=%.0f length_m=%.3f span_m=%.3f peak_stretch_m=%.3f"
		% [mass, strap.chain_length, span, strap.peak_stretch_m])

	check(strap.is_coupled(), "The chain let go of the block while lifting")
	check(strap.peak_stretch_m < ALLOWED_STRETCH_M,
		"The chain paid out %.3f m past its %.3f m length under %.0f kg"
			% [strap.peak_stretch_m, strap.chain_length, mass])
	check(span < strap.chain_length + ALLOWED_STRETCH_M,
		"The block is hanging %.3f m from the tooth on a %.3f m chain"
			% [span, strap.chain_length])
	# It must still be a chain, not a welded bar: some give, and it hangs.
	check(strap.chain_links.size() > 0,
		"The chain has no links to draw")

	for failure in failures: push_error(failure)
	print("CHAIN_LIMIT ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
