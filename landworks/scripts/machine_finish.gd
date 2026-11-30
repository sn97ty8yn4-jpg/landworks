# Surface finish for the machines: grain, and the dirt a working machine
# carries.
#
# The rigged models arrive with good PBR materials — Paint_Orange, Steel_Pin,
# Glass, Steel_Chrome, sensible metallic and roughness throughout — but every
# one of the 28 is a flat colour with NO texture at all. That is what makes
# the machine read as a toy: not the shading model, but that every panel is
# perfectly uniform, perfectly clean, and reflects light identically across
# its whole area.
#
# Two things are added here, both generated in code so nothing has to be
# downloaded or licensed:
#
#   grain  — a noise roughness map and a faint normal map, so light breaks up
#            across a panel the way it does on real painted steel.
#   dirt   — albedo pulled toward earth and roughness raised, by how low on
#            the machine the part sits. Tracks live in the soil; the cab roof
#            does not.
#
# The meshes are CAD output and carry no UVs, so both maps are TRIPLANAR.
# Mapped by UV they would land wherever the exporter happened to put the
# unwrap, which for most of these parts is nowhere at all.
extends RefCounted

# Materials that must stay as they are: glass, mirrors, lamp lenses and the
# printed decals. Grain on a window looks like a dirty window, and dirt on a
# decal eats the lettering.
const KEEP_CLEAN := ["Glass", "Mirror", "Lens_Red", "Decal_White",
	"Decal_Yellow", "Decal_Black", "Plastic_Black"]
# The mud colour in the concept art: a warm ochre clay, not grey grime.
const EARTH := Color(0.40, 0.29, 0.16)
# Cutting edges and teeth. Abrasion keeps these POLISHED on a working
# machine — the concept art has them as the brightest metal on the whole
# excavator, right where everything around them is filthiest. They take a
# third of the dirt and come out smoother, not rougher.
const POLISHED := ["08_-_Default", "Steel_Edge", "Steel_Chrome"]
const POLISH_DIRT := 0.33
# How much of the grain map reaches the roughness, and how deep the normal
# map pretends the surface is. Both are deliberately slight: this is meant to
# stop panels looking like plastic, not to make the machine look corroded.
const GRAIN_ROUGHNESS := 0.82
const GRAIN_DEPTH := 0.10
const GRAIN_SCALE := 7.0

static var _rough_map: NoiseTexture2D = null
static var _normal_map: NoiseTexture2D = null

static func _grain(as_normal: bool, frequency: float, seed_value: int) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = frequency
	noise.seed = seed_value
	noise.fractal_octaves = 4
	noise.fractal_gain = 0.55
	var texture := NoiseTexture2D.new()
	texture.noise = noise
	texture.width = 256
	texture.height = 256
	texture.seamless = true
	texture.as_normal_map = as_normal
	if as_normal:
		texture.bump_strength = 0.9
	return texture

static func _maps() -> void:
	if _rough_map == null:
		_rough_map = _grain(false, 0.090, 20261130)
	if _normal_map == null:
		_normal_map = _grain(true, 0.130, 7731)

# Applies the finish to every mesh under `part`. `dirt` runs 0 (showroom) to
# 1 (caked). `cache` is shared across calls so one material used on fifty
# parts at the same dirt level is duplicated once, not fifty times.
# `tint` and `strength` pull the part's own colour somewhere before the dirt
# goes on: the concept art is not one orange machine, it is a bright orange
# upper standing against a near-black undercarriage and a rust-stained
# bucket. A global grade cannot produce that separation; it has to be per
# part, which is what this is for.
static func apply(part: Node3D, dirt: float, cache: Dictionary,
		tint: Color = Color.BLACK, strength: float = 0.0) -> int:
	_maps()
	var touched := 0
	var stack: Array[Node] = [part]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is MeshInstance3D:
			var mesh_node := node as MeshInstance3D
			var mesh: Mesh = mesh_node.mesh
			if mesh != null:
				for surface in range(mesh.get_surface_count()):
					var source: Material = mesh_node.get_active_material(surface)
					if source == null or not (source is StandardMaterial3D):
						continue
					var original := source as StandardMaterial3D
					if original.resource_name in KEEP_CLEAN:
						continue
					var key: String = "%s|%.2f|%s|%.2f" % [
						original.resource_name, dirt, tint.to_html(false), strength]
					if not cache.has(key):
						cache[key] = _finished(original, dirt, tint, strength)
					mesh_node.set_surface_override_material(surface, cache[key])
					touched += 1
		for child in node.get_children():
			stack.append(child)
	return touched

static func _finished(original: StandardMaterial3D, dirt: float, tint: Color,
		strength: float) -> StandardMaterial3D:
	var made: StandardMaterial3D = original.duplicate()
	made.resource_name = "%s_finished" % original.resource_name
	var polished: bool = original.resource_name in POLISHED
	var base: Color = original.albedo_color
	if strength > 0.0 and not polished:
		base = base.lerp(tint, strength)
	var worked: float = dirt * (POLISH_DIRT if polished else 1.0)
	# Grain, mapped triplanar because these meshes have no UVs.
	made.uv1_triplanar = true
	made.uv1_scale = Vector3.ONE * GRAIN_SCALE
	made.roughness_texture = _rough_map
	made.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	# roughness_texture MULTIPLIES the value, so lift the base to keep the
	# material's authored look rather than darkening every surface's shine.
	made.roughness = clampf(original.roughness / maxf(GRAIN_ROUGHNESS, 0.01),
		0.04, 1.0)
	made.normal_enabled = true
	made.normal_texture = _normal_map
	made.normal_scale = GRAIN_DEPTH
	made.albedo_color = base
	if polished:
		# Rubbed bright by the ground it cuts, not dulled by it.
		made.roughness = clampf(made.roughness * 0.62, 0.04, 1.0)
		made.metallic = clampf(maxf(original.metallic, 0.55), 0.0, 1.0)
	if worked <= 0.001:
		return made
	# Dirt: toward earth, rougher, and less metallic — soil is neither shiny
	# nor conductive, and a caked track should not mirror the sky.
	made.albedo_color = base.lerp(EARTH, worked * 0.65)
	made.roughness = clampf(made.roughness + worked * 0.30, 0.04, 1.0)
	made.metallic = clampf(made.metallic * (1.0 - worked * 0.70), 0.0, 1.0)
	return made
