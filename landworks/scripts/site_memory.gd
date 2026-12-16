# The site remembers what you did to it.
#
# Until now every launch rebuilt the same untouched ground. A day's digging,
# a wall you stacked, a ramp you cut to get down to the gravel - all of it
# gone the moment the game closed. This keeps the SHAPE of the site: the
# ground as you left it and the blocks where you put them.
#
# WHAT IT DOES NOT KEEP, and why. The soil model carries a MaterialBatch per
# column - ninety-eight thousand of them, each with its own constituent
# dictionary, water content and void ratio. Writing those out is a far bigger
# file and a far bigger restore, and it is the one part of the model that is
# conservation-critical, so a half-correct reload would be worse than none.
# The columns are re-banked from the restored heights instead, exactly the
# way a fresh site builds them, and the mass ledger is re-based at load. So
# the ground you return to is the ground you left; the bookkeeping starts
# again from it rather than carrying on.
#
# A save from a different grid is refused outright. The field has been 18 m,
# 54 m and 140 m across three different cell sizes, and pouring one of those
# into another would not be a restored site, it would be noise.
extends RefCounted

const PATH := "user://site_memory.dat"
# 3: the 0.15 m shape of worked ground is kept with it. Older saves are not
# loaded; the site starts fresh.
const FORMAT := 3

static func exists() -> bool:
	return FileAccess.file_exists(PATH)

static func forget() -> void:
	if exists():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))

# What grid this save belongs to. Any difference and it is not ours.
static func _shape(earth) -> Dictionary:
	return {
		"n": int(earth.N),
		"cell": float(earth.CELL),
		"origin_x": float(earth.GRID_MIN.x),
		"origin_z": float(earth.GRID_MIN.y),
		"bedrock": float(earth.BEDROCK_HEIGHT),
		# The rolling paddocks: a save from the flat-edged world is not this site.
		"landform": int(earth.LANDFORM),
	}

static func save_site(earth, yard) -> bool:
	if earth == null:
		return false
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	if file == null:
		return false
	var blocks: Array = []
	if yard != null:
		for block in yard.blocks:
			# A block that has left the tree has no transform to read, and asking
			# for one logs an error per block.
			if is_instance_valid(block) and block.is_inside_tree():
				blocks.append({
					"kind": String(block.get_meta("block_kind", "Block_Full")),
					"at": block.global_position,
					"basis": block.global_transform.basis.get_rotation_quaternion(),
				})
	file.store_var({
		"format": FORMAT,
		"shape": _shape(earth),
		"heights": earth.height_values,
		"materials": earth.material_ids,
		"loose": earth.loose_depth,
		# Overhangs. A site with an undercut in it is not the same site
		# without one, and the floor heights alone cannot describe a brow.
		"shelf_base": earth.shelf_base,
		"shelf_top": earth.shelf_top,
		"blocks": blocks,
		"fine": earth.fine_snapshot(),
	}, true)
	file.close()
	return true

# Returns how many blocks were restored, or -1 when there was nothing usable
# to restore.
static func load_into(earth, yard) -> int:
	if earth == null or not exists():
		return -1
	var file := FileAccess.open(PATH, FileAccess.READ)
	if file == null:
		return -1
	var stored = file.get_var(true)
	file.close()
	if not (stored is Dictionary):
		return -1
	if int(stored.get("format", 0)) != FORMAT:
		return -1
	if stored.get("shape", {}) != _shape(earth):
		return -1
	var heights = stored.get("heights", null)
	var materials = stored.get("materials", null)
	var loose = stored.get("loose", null)
	if not (heights is PackedFloat32Array) or heights.size() != earth.N * earth.N:
		return -1
	if not (materials is PackedByteArray) or materials.size() != earth.N * earth.N:
		return -1
	if not (loose is PackedFloat32Array) or loose.size() != earth.N * earth.N:
		return -1

	var base = stored.get("shelf_base", null)
	var top = stored.get("shelf_top", null)
	if not (base is PackedFloat32Array) or base.size() != earth.N * earth.N:
		return -1
	if not (top is PackedFloat32Array) or top.size() != earth.N * earth.N:
		return -1

	earth.restore_ground(heights, materials, loose, base, top)
	var fine = stored.get("fine", null)
	if fine is Dictionary:
		earth.restore_fine(fine)

	var restored := 0
	if yard != null:
		yard.clear_all()
		for entry in stored.get("blocks", []):
			if not (entry is Dictionary):
				continue
			var kind := String(entry.get("kind", ""))
			if not kind in yard.KIT.CATALOGUE:
				continue
			var block = yard.add_block(kind, entry.get("at", Vector3.ZERO))
			if block == null:
				continue
			var turn = entry.get("basis", Quaternion.IDENTITY)
			if turn is Quaternion:
				block.global_transform = Transform3D(Basis(turn),
					block.global_position)
			restored += 1
	return restored
