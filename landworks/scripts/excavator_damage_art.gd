# The KX080-3's impact damage, made visible: the KX080-3 Impact Damage pack
# (assets/engineered/damage, README_KX080_Impact.md there), three whole-
# machine variants with the same 216 named nodes as the game's model:
# 1 visible impact, 2 heavy collision, 3 extreme impact.
#
# The state comes from the excavator's machine_damage.gd stage (25/55/85 %).
# On a change every mesh the rig still draws from the original model is
# swapped for the same-named mesh of the variant; parts the rig has rebuilt
# (the reshaped engine cover, the creased counterweight, the tucked valve
# cover, the raised exhaust) and parts it draws itself (the track belts, the
# rams) are left alone, so no earlier fix is undone. The variants were
# imported without their textures (their .import discards them: they are
# the model's own 442 again), so each swapped surface keeps the material the
# part already wears, matched by material name. State 0 restores the lot.
#
# The pack's suggested handling - D2 slower travel, D3 no normal travel -
# is in sandbox_world (_update_damage), as a cap on travel power. A variant
# is loaded the first time its state is reached (measured in damage_smoke;
# a background load is not used, because mesh creation off the main thread
# is not safe on every renderer), and kept from then on.
extends Node

const BASE := "res://landworks/assets/engineered/kx080_3_machine.glb"
const VARIANTS := [
	"res://landworks/assets/engineered/damage/kx080_3_damage_01.glb",
	"res://landworks/assets/engineered/damage/kx080_3_damage_02.glb",
	"res://landworks/assets/engineered/damage/kx080_3_damage_03.glb",
]

var excavator: Node
var rig: Node
var state := 0
var wanted := 0
var _targets := {}
var _base_meshes := {}
var _variant_meshes := [{}, {}, {}]
var _original := {}

static func available() -> bool:
	return ResourceLoader.exists(VARIANTS[0])

func set_state(level: int) -> void:
	wanted = clampi(level, 0, 3)
	# Back to new needs nothing loaded: do it now. A variant waits, if it
	# has to, for the frame step.
	if wanted != state and (wanted == 0 or _variant_ready(wanted)):
		_apply(wanted)

func _process(_delta: float) -> void:
	if wanted == state:
		return
	if wanted > 0 and not _variant_ready(wanted):
		return
	_apply(wanted)

func _variant_ready(level: int) -> bool:
	if not _variant_meshes[level - 1].is_empty():
		return true
	var started := Time.get_ticks_usec()
	var packed := load(VARIANTS[level - 1]) as PackedScene
	if packed == null:
		return false
	_variant_meshes[level - 1] = _meshes_of(packed)
	last_load_ms = (Time.get_ticks_usec() - started) / 1000.0
	return true

# How long the last variant took to load, for the test's report.
var last_load_ms := 0.0

func _meshes_of(packed: PackedScene) -> Dictionary:
	var out := {}
	var scene := packed.instantiate()
	var pending: Array[Node] = [scene]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		pending.append_array(node.get_children())
		if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
			out[String(node.name)] = (node as MeshInstance3D).mesh
	scene.free()
	return out

# The parts the rig still draws from the model, by name: a part whose mesh is
# no longer the model's own has been rebuilt by the rig and is not touched.
func _gather() -> void:
	if not _base_meshes.is_empty():
		return
	var packed := load(BASE) as PackedScene
	if packed == null:
		return
	_base_meshes = _meshes_of(packed)
	for root in [excavator, rig]:
		if root == null:
			continue
		var pending: Array[Node] = [root]
		while not pending.is_empty():
			var node: Node = pending.pop_back()
			pending.append_array(node.get_children())
			if not (node is MeshInstance3D):
				continue
			var key := String(node.name)
			if _base_meshes.has(key) and (node as MeshInstance3D).mesh == _base_meshes[key] \
					and not _targets.has(key):
				_targets[key] = node

func _apply(level: int) -> void:
	_gather()
	for node in _original:
		if is_instance_valid(node):
			_restore(node)
	_original.clear()
	state = level
	if level == 0:
		return
	var meshes: Dictionary = _variant_meshes[level - 1]
	for key in _targets:
		var node: MeshInstance3D = _targets[key]
		if not is_instance_valid(node) or not meshes.has(key) or meshes[key] == node.mesh:
			continue
		var kept := []
		for s in node.get_surface_override_material_count():
			kept.append(node.get_surface_override_material(s))
		_original[node] = [node.mesh, kept]
		var old: Mesh = node.mesh
		var by_name := {}
		for s in old.get_surface_count():
			var m := node.get_active_material(s)
			var source := old.surface_get_material(s)
			if m != null and source != null:
				by_name[source.resource_name] = m
		var dented: Mesh = meshes[key]
		node.mesh = dented
		for s in dented.get_surface_count():
			var own := dented.surface_get_material(s)
			var wear: Material = null
			if own != null:
				# The pack bakes its scrapes into a copy of the paint named
				# "<paint> | impact N baked"; the scrape image is not imported,
				# so the part keeps its own paint, dents and all.
				var base_name := own.resource_name.get_slice(" | impact", 0)
				if by_name.has(base_name):
					wear = by_name[base_name]
			node.set_surface_override_material(s, wear)

func _restore(node: MeshInstance3D) -> void:
	var saved: Array = _original[node]
	node.mesh = saved[0]
	var kept: Array = saved[1]
	for s in node.get_surface_override_material_count():
		node.set_surface_override_material(s, kept[s] if s < kept.size() else null)
