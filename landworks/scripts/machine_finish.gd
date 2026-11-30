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
#   mottle — a noise map multiplied into the ALBEDO, so a panel's colour
#            varies across its area the way weathered paint does.
#   dirt   — albedo pulled toward earth and roughness raised, by how low on
#            the machine the part sits. Tracks live in the soil; the cab roof
#            does not.
#
# This started out as a roughness map plus a faint normal map, and it was
# INVISIBLE. Measured: a close-up rendered with the maps on and off differed
# by a mean of 13.41/255 - and the same config rendered twice differed by
# 13.49/255, so the whole "difference" was run-to-run framing variance.
#
# The reason is the renderer, not the numbers. A roughness map modulates how
# a surface answers its surroundings, and GL Compatibility has no reflection
# probes, no screen-space reflection and no SSAO: with one sun and a plain
# sky there is almost nothing for roughness to modulate, and the paint is
# metallic 0.0 so its specular lobe is weak to begin with. The dirt, in the
# same pass, reads clearly - because dirt is albedo.
#
# So the variation is albedo now. The roughness map is gone (it bought
# nothing), and the normal map stays but at the mottle's broad scale and a
# real depth, where it reads as panel oilcanning rather than the fine grain
# that single-sun shading cannot resolve.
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
# How dark the mottle gets at its deepest, and how many times the map repeats
# per metre. The scale is deliberately BROAD - patches you can see across a
# counterweight, not a speckle that vanishes at any sane viewing distance.
const MOTTLE_DEPTH := 0.26
const MOTTLE_SCALE := 2.2
# How deep the normal map pretends the surface is. Readable now that the
# features are broad; at the old fine scale any value looked like stucco or
# like nothing.
const NORMAL_DEPTH := 0.38

static var _mottle_map: NoiseTexture2D = null
static var _normal_map: NoiseTexture2D = null

# `floor_value` is the darkest the map goes; it ramps from there to white, so
# multiplying it into an albedo darkens the surface in patches and leaves it
# alone elsewhere. A raw noise texture runs the full 0..1 and would turn every
# panel into camouflage.
static func _noise(frequency: float, seed_value: int, octaves: int,
		floor_value: float, as_normal: bool) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = frequency
	noise.seed = seed_value
	noise.fractal_octaves = octaves
	noise.fractal_gain = 0.55
	var texture := NoiseTexture2D.new()
	texture.noise = noise
	texture.width = 512
	texture.height = 512
	texture.seamless = true
	texture.as_normal_map = as_normal
	if as_normal:
		texture.bump_strength = 1.6
	else:
		var ramp := Gradient.new()
		ramp.set_color(0, Color(floor_value, floor_value, floor_value))
		ramp.set_color(1, Color.WHITE)
		texture.color_ramp = ramp
	return texture

static func _maps() -> void:
	if _mottle_map == null:
		_mottle_map = _noise(0.055, 20261130, 5, 1.0 - MOTTLE_DEPTH, false)
	if _normal_map == null:
		_normal_map = _noise(0.070, 7731, 4, 0.0, true)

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
	# Mapped triplanar because these meshes are CAD output with no UVs.
	made.uv1_triplanar = true
	made.uv1_scale = Vector3.ONE * MOTTLE_SCALE
	made.normal_enabled = true
	made.normal_texture = _normal_map
	made.normal_scale = NORMAL_DEPTH
	# The mottle MULTIPLIES the albedo and averages below 1, so lift the
	# colour to keep the part reading at its authored brightness instead of
	# quietly darkening the whole machine. Only on materials that brought no
	# texture of their own - all 28 of these are flat colours, but a future
	# model's painted-on livery must not be overwritten.
	if original.albedo_texture == null:
		made.albedo_texture = _mottle_map
		base = Color(
			minf(base.r / (1.0 - MOTTLE_DEPTH * 0.5), 1.0),
			minf(base.g / (1.0 - MOTTLE_DEPTH * 0.5), 1.0),
			minf(base.b / (1.0 - MOTTLE_DEPTH * 0.5), 1.0),
			base.a)
	made.roughness = original.roughness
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
