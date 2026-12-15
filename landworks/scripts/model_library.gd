# Supplied models for the countryside: cattle, trees, fences, gates.
#
# Drop a .glb (or .gltf) into res://landworks/assets/nature/ named after its
# slot, and the world uses it in place of the drawn stand-in:
#
#   angus.glb            Angus cattle (several: angus_1.glb, angus_2.glb ...)
#   hereford.glb         Hereford cattle (falls back to angus if absent)
#   kangaroo.glb         eastern grey kangaroos
#   gum.glb              eucalypts (gum_1.glb, gum_2.glb ... are mixed through
#                        the stands at random)
#   jacaranda.glb, shrub.glb, reeds.glb
#   fence_post.glb       weathered timber post, standing on its base
#   fence_rail.glb       one bay of post-and-rail between two posts, any
#                        length: it is stretched to the gap
#   fence_picket.glb     a steel star picket for the wire fences
#   gate.glb             a farm gate, hinge end at its origin side
#
# Files are read with the runtime glTF loader, so a model dropped in works
# without opening the editor to import it. Each is sized to its job from its
# own bounds - a cow to its length, a tree to the height of the tree it
# replaces, a post to the post height - so the units it was made in do not
# matter. glTF faces +Z forward, which is the way every animal here faces;
# a model made facing elsewhere is turned with yaw_deg in models.json:
#
#   {"angus": {"yaw_deg": 180, "length_m": 2.3,
#              "animations": {"walk": "Walk", "graze": "Eat", "idle": "Idle"}}}
#
# Without an animations map, clips are matched by name: walk/run/trot,
# graze/eat/feed, idle/stand.
extends RefCounted

const DIR := "res://landworks/assets/nature/"
const MANIFEST := DIR + "models.json"

const DEFAULTS := {
	"angus": {"length_m": 2.3, "yaw_deg": 0.0},
	"hereford": {"length_m": 2.3, "yaw_deg": 0.0},
	"kangaroo": {"height_m": 1.4, "yaw_deg": 0.0},
	"gum": {"yaw_deg": 0.0, "young_share": 0.3},
	"jacaranda": {"yaw_deg": 0.0, "near_m": 160.0},
	"shrub": {"yaw_deg": 0.0, "near_m": 120.0},
	"reeds": {"yaw_deg": 0.0, "near_m": 120.0},
	"fence_post": {"height_m": 1.35},
	"fence_rail": {},
	"fence_picket": {"height_m": 1.1},
	"gate": {"length_m": 3.6},
}

static var _manifest: Dictionary = {}
static var _manifest_read := false
static var _scenes: Dictionary = {}
static var _parts: Dictionary = {}

static func settings(slot: String) -> Dictionary:
	if not _manifest_read:
		_manifest_read = true
		if FileAccess.file_exists(MANIFEST):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
			if parsed is Dictionary:
				_manifest = parsed
	var out: Dictionary = DEFAULTS.get(slot, {}).duplicate()
	var given = _manifest.get(slot, {})
	if given is Dictionary:
		out.merge(given, true)
	return out

# The files that fill a slot: slot.glb and slot_<anything>.glb, in name
# order, plus any listed under "files" in models.json.
static func variants(slot: String) -> Array[String]:
	var found: Array[String] = []
	var dir := DirAccess.open(DIR)
	if dir != null:
		var names := dir.get_files()
		names.sort()
		for file in names:
			var ext := file.get_extension().to_lower()
			if ext != "glb" and ext != "gltf":
				continue
			var stem := file.get_basename()
			if stem == slot or stem.begins_with(slot + "_"):
				found.append(DIR + file)
	var listed = settings(slot).get("files", [])
	if listed is Array:
		for file in listed:
			var path := DIR + str(file)
			if FileAccess.file_exists(path) and not found.has(path):
				found.append(path)
	return found

static func has(slot: String) -> bool:
	return not variants(slot).is_empty()

# A fresh copy of the model's scene, or null if it will not load.
static func instance(path: String) -> Node3D:
	if not _scenes.has(path):
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		var error := doc.append_from_file(ProjectSettings.globalize_path(path), state)
		var scene: Node = null
		if error == OK:
			scene = doc.generate_scene(state)
		if scene == null:
			push_warning("Could not read model %s (error %d)" % [path, error])
			_scenes[path] = null
		else:
			var packed := PackedScene.new()
			_own(scene, scene)
			packed.pack(scene)
			scene.free()
			_scenes[path] = packed
	var packed: PackedScene = _scenes[path]
	return packed.instantiate() as Node3D if packed != null else null

static func _own(node: Node, owner: Node) -> void:
	for child in node.get_children():
		child.owner = owner
		_own(child, owner)

# Every mesh in a model, flattened: [mesh, transform from the model's root],
# with any per-instance materials baked onto a copy of the mesh so the part
# can go straight into a MultiMesh. Plus the bounds of the lot.
static func parts(path: String) -> Dictionary:
	if _parts.has(path):
		return _parts[path]
	var result := {"parts": [], "bounds": AABB()}
	var root := instance(path)
	if root != null:
		var first := true
		var stack: Array = [[root, Transform3D.IDENTITY]]
		while not stack.is_empty():
			var entry: Array = stack.pop_back()
			var node: Node = entry[0]
			var xform: Transform3D = entry[1]
			if node is Node3D and node != root:
				xform = xform * (node as Node3D).transform
			if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
				var mi := node as MeshInstance3D
				var mesh: Mesh = mi.mesh
				var overridden := mi.material_override != null
				for s in range(mesh.get_surface_count()):
					overridden = overridden or mi.get_surface_override_material(s) != null
				if overridden and mesh is ArrayMesh:
					mesh = mesh.duplicate()
					for s in range(mesh.get_surface_count()):
						var m: Material = mi.material_override
						if m == null:
							m = mi.get_surface_override_material(s)
						if m != null:
							(mesh as ArrayMesh).surface_set_material(s, m)
				mesh = _graded(mesh, path)
				result["parts"].append([mesh, xform])
				# A thicker canopy: the leaf surfaces again, turned about the
				# trunk and a little smaller, filling between the leaf cards.
				var canopy: Dictionary = _slot_settings_for(path).get("canopy", {})
				var leaves := _leaf_only(mesh) if not canopy.is_empty() else null
				if leaves != null:
					# The far model is thinner still, so it may take more copies.
					var copies := int(canopy.get("copies", 1))
					if path.get_file().begins_with("lod_"):
						copies = int(canopy.get("lod_copies", copies))
					for k in copies:
						var turn := deg_to_rad(float(canopy.get("turn_deg", 47.0)) * float(k + 1))
						var shrink := pow(float(canopy.get("scale", 0.9)), float(k + 1))
						var lift := float(canopy.get("lift_m", 0.0)) * float(k + 1)
						var extra := Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * shrink), Vector3(0, lift, 0))
						result["parts"].append([leaves, extra * xform])
				var box: AABB = xform * mesh.get_aabb()
				result["bounds"] = box if first else AABB(result["bounds"]).merge(box)
				first = false
			for child in node.get_children():
				stack.append([child, xform])
		root.free()
	_parts[path] = result
	return result

# A slot's colour grade (models.json "grade": {"material name part": "#rrggbb"}):
# every material whose name contains the key has its colour multiplied by
# that colour, so a supplied model can be brought to the painting's palette
# without touching the file. The slot is the file's stem, less any "lod_"
# and then less its last "_word" until a slot with settings is found.
static func _graded(mesh: Mesh, path: String) -> Mesh:
	var stem := path.get_file().get_basename().trim_prefix("lod_")
	var grade = settings(stem).get("grade", null)
	while grade == null and stem.contains("_"):
		stem = stem.substr(0, stem.rfind("_"))
		grade = settings(stem).get("grade", null)
	if not (grade is Dictionary) or not (mesh is ArrayMesh):
		return mesh
	var out := mesh.duplicate() as ArrayMesh
	for s in range(out.get_surface_count()):
		var m := out.surface_get_material(s) as StandardMaterial3D
		if m == null:
			continue
		for key in grade:
			if m.resource_name.to_lower().contains(str(key).to_lower()):
				var g := m.duplicate() as StandardMaterial3D
				g.albedo_color = g.albedo_color * Color(str(grade[key]))
				out.surface_set_material(s, g)
				break
	return out

# The settings of the slot a file belongs to, found as _graded finds it.
static func _slot_settings_for(path: String) -> Dictionary:
	var stem := path.get_file().get_basename().trim_prefix("lod_")
	var found := settings(stem)
	while found.is_empty() and stem.contains("_"):
		stem = stem.substr(0, stem.rfind("_"))
		found = settings(stem)
	return found

# Just the leaf surfaces of a mesh (material named with "leaf"), or null.
static func _leaf_only(mesh: Mesh) -> ArrayMesh:
	if not (mesh is ArrayMesh):
		return null
	var out := ArrayMesh.new()
	for s in range(mesh.get_surface_count()):
		var m := mesh.surface_get_material(s)
		if m == null or not m.resource_name.to_lower().contains("leaf"):
			continue
		out.add_surface_from_arrays(mesh.surface_get_primitive_type(s), mesh.surface_get_arrays(s))
		out.surface_set_material(out.get_surface_count() - 1, m)
	return out if out.get_surface_count() > 0 else null

# Stands a model on its base, centred, turned by yaw_deg, and scaled so the
# chosen dimension matches. `fit` is "height", "length" (along z) or
# "longest" (whichever horizontal side is longer).
static func fitted(path: String, slot: String, target_m: float, fit := "height") -> Transform3D:
	var bounds: AABB = parts(path)["bounds"]
	var size := bounds.size
	var spin := Basis(Vector3.UP, deg_to_rad(float(settings(slot).get("yaw_deg", 0.0))))
	var turned: AABB = Transform3D(spin, Vector3.ZERO) * bounds
	var measure: float = size.y
	if fit == "length":
		measure = turned.size.z
	elif fit == "longest":
		measure = maxf(turned.size.x, turned.size.z)
	var scale := target_m / maxf(measure, 0.001)
	var base := Vector3(turned.get_center().x, turned.position.y, turned.get_center().z)
	return Transform3D(Basis.from_scale(Vector3.ONE * scale), Vector3.ZERO) \
		* Transform3D(spin, -base)

# A model placed many times: one MultiMeshInstance per mesh in it, using
# the model's own materials. `placements` are world transforms, each applied
# on top of the model's fit.
static func multimesh(parent: Node3D, label: String, path: String, fit: Transform3D,
		placements: Array, shadows := true, visible_to_m := 0.0, visible_from_m := 0.0) -> int:
	var made := 0
	for part in parts(path)["parts"]:
		var mesh: Mesh = part[0]
		var local: Transform3D = fit * Transform3D(part[1])
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = placements.size()
		for i in range(placements.size()):
			mm.set_instance_transform(i, Transform3D(placements[i]) * local)
		var node := MultiMeshInstance3D.new()
		node.name = "%s_%d" % [label, made]
		node.multimesh = mm
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if visible_to_m > 0.0:
			node.visibility_range_end = visible_to_m
		if visible_from_m > 0.0:
			node.visibility_range_begin = visible_from_m
		parent.add_child(node)
		made += 1
	return made

# The animation clip in a model's player that matches a state, by the
# manifest's map or by name.
static func clip_for(player: AnimationPlayer, slot: String, state: String) -> String:
	if player == null:
		return ""
	var mapped = settings(slot).get("animations", {})
	if mapped is Dictionary and mapped.has(state) and player.has_animation(str(mapped[state])):
		return str(mapped[state])
	var words: Dictionary = {"walk": ["walk", "trot", "run"], "run": ["run", "gallop", "trot", "walk"],
		"graze": ["graze", "eat", "feed", "idle"], "idle": ["idle", "stand", "breath"],
		"alert": ["alert", "look", "idle"]}
	for word in words.get(state, [state]):
		for name in player.get_animation_list():
			if str(name).to_lower().contains(word):
				return str(name)
	return ""
