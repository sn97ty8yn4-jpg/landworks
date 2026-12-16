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
	"Decal_Yellow", "Decal_Black", "Plastic_Black", "Mirror_Glass",
	"Amber_Beacon_Lens"]
# The mud colour in the concept art: a warm ochre clay, not grey grime.
# EARTH is the WET colour, used for the flat grime that darkens a part
# overall. DRIED_CLAY is what the spatter is made of, and it is deliberately
# LIGHTER than EARTH - lighter, in fact, than the orange paint it lands on.
#
# That is what the concept actually shows, and getting it wrong is why the
# spatter stayed invisible on the bodywork long after it was provably being
# applied: every part carried its map at the right strength, but dark brown
# at half opacity over orange is a slight darkening and nothing more, while
# the same map read clearly on the black tracks. Dried clay on a warm
# machine is pale, and pale is what separates it from the paint.
const EARTH := Color(0.40, 0.29, 0.16)
const DRIED_CLAY := Color(0.70, 0.59, 0.40)
# Cutting edges and teeth. Abrasion keeps these POLISHED on a working
# machine — the concept art has them as the brightest metal on the whole
# excavator, right where everything around them is filthiest. They take a
# third of the dirt and come out smoother, not rougher.
const POLISHED := ["08_-_Default", "Steel_Edge", "Steel_Chrome"]
const POLISH_DIRT := 0.33
# Rubbed steel, and how far a polished material is pulled toward it.
#
# This used to be done with metallic, which was backwards FOR THIS RENDERER.
# A metal is dark except where it reflects something, and GL Compatibility
# has no reflection probes and no screen-space reflection: the only thing a
# metal here can reflect is the sky ambient. So raising metallic on the rams
# and cutting edges made them DARKER, when the concept has them as the
# brightest things on the machine. Bright worn steel is a high albedo and a
# low roughness here, with metallic kept down.
const WORN_STEEL := Color(0.86, 0.87, 0.90)
const POLISH_LIFT := 0.58
const POLISH_METALLIC := 0.30
const POLISH_ROUGHNESS := 0.45
# How dark the mottle gets at its deepest, and how many times the map repeats
# per metre. The scale is deliberately BROAD - patches you can see across a
# counterweight, not a speckle that vanishes at any sane viewing distance.
const MOTTLE_DEPTH := 0.26
const MOTTLE_SCALE := 2.2
# How deep the normal map pretends the surface is. Readable now that the
# features are broad; at the old fine scale any value looked like stucco or
# like nothing.
const NORMAL_DEPTH := 0.38
# Mud spatter. The concept's dirt is not an evenly browner machine - it is
# discrete ochre flecks and smears with clean paint showing between them,
# heaviest down by the tracks. A uniform lerp toward earth cannot produce
# that at any strength: it just desaturates the whole panel.
#
# This is a DETAIL texture in MIX mode, whose alpha blends the material
# toward EARTH per pixel. That matters because albedo_texture only ever
# MULTIPLIES, and no multiplier turns orange into ochre - mud is bluer than
# orange in the green and blue channels, so a multiply can only drive it to
# a dark red. A detail mix is a true per-pixel lerp to an arbitrary colour.
#
# SPATTER_CLEAN is the noise value below which the mud never reaches, and
# SPATTER_FULL the value at which it is fully caked. These are cut against
# the noise's ACTUAL distribution, not picked as fractions of a surface.
# Fractal simplex clusters hard around 0.5 and almost never approaches 1, so
# the first attempt - clear until 0.56, full only at 1.0 - put measurable
# mud on 0.8 per cent of the machine, with a peak alpha of 0.76 where 0.95
# was asked for. It was not that the mud was invisible; there was next to
# none of it. Measured coverage is the gate on these two numbers now.
const SPATTER_CLEAN := 0.60
const SPATTER_FULL := 0.74
const SPATTER_PEAK := 0.62
# How far the mud is lifted from the colour it lies on, toward dry clay.
const MUD_LIFT := 0.62
# Feature size, and it has to be reasoned about in METRES on the machine,
# not picked as a noise number. The map repeats MOTTLE_SCALE times per
# metre across 512 pixels, and a FastNoiseLite feature is about 1/frequency
# pixels across, so a clump measures (1 / MOTTLE_SCALE) * (1 / frequency /
# 512) metres. At 0.145 that is 6 mm, which rendered as salt-and-pepper
# static rather than mud - correct coverage, meaningless at any real
# viewing distance. 0.012 puts a clump at about 75 mm, which is a thrown
# lump of clay.
const SPATTER_SCALE := 0.025
# How much flat grime remains on top of the spatter. Was 0.65 when the
# uniform lerp WAS the dirt; the spatter carries it now, and leaving it high
# washed the orange out before the flecks ever showed.
const GRIME := 0.30

static var _mottle_map: NoiseTexture2D = null
static var _normal_map: NoiseTexture2D = null
static var _spatter_maps: Dictionary = {}
static var _mud_passes: Dictionary = {}
static var _paint_outline: ShaderMaterial = null

static func _outline() -> ShaderMaterial:
	if _paint_outline != null:
		return _paint_outline
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque;
uniform vec4 outline_colour : source_color = vec4(0.13, 0.075, 0.035, 1.0);
uniform float line_width = 0.0045;
void vertex() {
	VERTEX += NORMAL * line_width;
}
void fragment() {
	ALBEDO = outline_colour.rgb;
}
"""
	_paint_outline = ShaderMaterial.new()
	_paint_outline.shader = shader
	return _paint_outline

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

# The mud, as a SECOND PASS over the finished material.
#
# The obvious route was detail_albedo in MIX mode, and it does not work on
# these meshes. StandardMaterial3D's detail sampler reads the mesh's real UV
# even when uv1_triplanar is on, and CAD output carries no UVs, so every
# fragment fetches the same texel: all 375 surfaces held the map and not one
# of them showed it. Moving it to UV2 with uv2_triplanar changed nothing.
#
# A next_pass is an ordinary StandardMaterial3D drawn over the first, and
# its albedo_texture DOES honour triplanar - that is how the mottle works.
# So the mud is an alpha-blended ochre layer whose coverage is the noise,
# which is a true per-pixel composite over whatever colour is underneath.
# It costs one extra draw per surface, which is the price of having mud at
# all on geometry with no texture coordinates.
static func _mud_pass(worked: float, under: Color,
		toon_style: bool) -> StandardMaterial3D:
	var step: float = roundf(clampf(worked, 0.0, 1.0) * 20.0) / 20.0
	if step <= 0.001:
		return null
	# The style is part of the key: a mud pass carries the contour behind it
	# on the excavator and must not carry one on the farm machines, and the
	# same step and underlying colour otherwise shares one material between
	# them.
	var key: String = "%.2f|%s|%s" % [step, under.to_html(false), toon_style]
	if _mud_passes.has(key):
		return _mud_passes[key]
	var mud := StandardMaterial3D.new()
	mud.resource_name = "Mud_%.2f" % step
	# The mud takes the colour of what it is lying on, lightened toward dry
	# clay - it is NOT a fixed pale smear everywhere.
	#
	# A single pale clay was the first version and it painted the machine in
	# camouflage. Pale ochre at four fifths opacity over a near-black track
	# does not read as mud on a track, it reads as DPM: the contrast against
	# the base is the whole problem, and on the dark undercarriage it was
	# enormous while on the orange bodywork it was mild. Tying the mud to
	# the surface under it fixes both ends at once - dark grey-brown on the
	# tracks, pale ochre on the paint - and it is closer to the truth, since
	# a thin film of dried soil never fully hides what it is on.
	mud.albedo_color = under.lerp(DRIED_CLAY, MUD_LIFT)
	mud.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mud.albedo_texture = _spatter(step)
	mud.uv1_triplanar = true
	mud.uv1_scale = Vector3.ONE * MOTTLE_SCALE
	# Wet-looking mud is a lie on a machine that has been standing; this is
	# dried clay, so it is rough and not at all metallic.
	mud.roughness = 0.94
	mud.metallic = 0.0
	_mud_passes[key] = mud
	return mud

# One map per dirt level, quantised so the tracks and the cab roof do not
# each build their own 512x512. Generated by the engine from the gradient,
# not pixel by pixel in GDScript, which at this size would cost seconds.
static func _spatter(worked: float) -> NoiseTexture2D:
	var step: float = roundf(clampf(worked, 0.0, 1.0) * 20.0) / 20.0
	if _spatter_maps.has(step):
		return _spatter_maps[step]
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = SPATTER_SCALE
	noise.seed = 4471
	noise.fractal_octaves = 5
	noise.fractal_gain = 0.62
	var clear := Color(DRIED_CLAY.r, DRIED_CLAY.g, DRIED_CLAY.b, 0.0)
	var caked := Color(DRIED_CLAY.r, DRIED_CLAY.g, DRIED_CLAY.b,
		minf(step * 1.10, SPATTER_PEAK))
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, SPATTER_CLEAN, SPATTER_FULL, 1.0])
	ramp.colors = PackedColorArray([clear, clear, caked, caked])
	var texture := NoiseTexture2D.new()
	texture.noise = noise
	texture.width = 512
	texture.height = 512
	texture.seamless = true
	texture.color_ramp = ramp
	_spatter_maps[step] = texture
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
		tint: Color = Color.BLACK, strength: float = 0.0,
		toon_style: bool = false) -> int:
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
					if _keeps_clean(original):
						continue
					var key: String = "%s|%.2f|%s|%.2f|%s" % [
						original.resource_name, dirt, tint.to_html(false), strength, toon_style]
					if not cache.has(key):
						cache[key] = _finished(original, dirt, tint, strength, toon_style)
					mesh_node.set_surface_override_material(surface, cache[key])
					touched += 1
		for child in node.get_children():
			stack.append(child)
	return touched

# The names above are the old models'. The V17N model names its glazing per
# pane ("L Cab_C2_Front_2_Glass / C2 glass"), so an exact match let every
# window take the opaque mud pass and outline, and the cab read as a dark
# spattered box. Anything see-through, or named as glass, a lens or
# glazing, is left as the model made it.
static func _keeps_clean(material: StandardMaterial3D) -> bool:
	if material.resource_name in KEEP_CLEAN:
		return true
	if material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		return true
	var lower := material.resource_name.to_lower()
	return "glass" in lower or "glazing" in lower or "lens" in lower

static func _finished(original: StandardMaterial3D, dirt: float, tint: Color,
		strength: float, toon_style: bool) -> StandardMaterial3D:
	var made: StandardMaterial3D = original.duplicate()
	made.resource_name = "%s_finished" % original.resource_name
	var painted: bool = original.resource_name == "Paint_Orange"
	var outline: ShaderMaterial = _outline() if toon_style else null
	var polished: bool = original.resource_name in POLISHED
	var base: Color = original.albedo_color
	if strength > 0.0 and not polished:
		base = base.lerp(tint, strength)
	if polished:
		base = base.lerp(WORN_STEEL, POLISH_LIFT)
	var worked: float = dirt * (POLISH_DIRT if polished else 1.0)
	# Mapped triplanar because these meshes are CAD output with no UVs. A
	# material that brings its own UV-mapped maps (the V15D excavator's
	# painted atlases) keeps them: forcing triplanar on it scrambles them.
	var own_maps: bool = original.albedo_texture != null
	if not own_maps:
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
	if toon_style:
		# Cel shading turns the imported shell into the painted game-art style.
		made.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
		made.specular_mode = BaseMaterial3D.SPECULAR_TOON
	if painted and toon_style:
		# A restrained warm rim helps the broad enamel panels read as rounded
		# painted steel beneath the separate contour pass.
		made.rim_enabled = true
		made.rim = 0.08
		made.rim_tint = 0.82
		made.clearcoat_enabled = true
		made.clearcoat = 0.14
		made.clearcoat_roughness = 0.42
	if polished:
		# Rubbed bright by the ground it cuts, not dulled by it - and bright
		# HERE means albedo, not metallic. See WORN_STEEL.
		made.roughness = clampf(original.roughness * POLISH_ROUGHNESS, 0.04, 1.0)
		made.metallic = clampf(minf(original.metallic, POLISH_METALLIC), 0.0, 1.0)
	if worked <= 0.001:
		made.next_pass = outline
		return made
	# Flat grime first: toward earth, rougher, and less metallic — soil is
	# neither shiny nor conductive, and a caked track should not mirror the
	# sky. Deliberately light, because the spatter below is the visible dirt.
	made.albedo_color = base.lerp(EARTH, worked * GRIME)
	made.roughness = clampf(made.roughness + worked * 0.30, 0.04, 1.0)
	made.metallic = clampf(made.metallic * (1.0 - worked * 0.70), 0.0, 1.0)
	# Then the spatter, which is what actually reads as mud, and the contour
	# behind it.
	#
	# Two traps here, both guarded. _mud_pass returns NULL once `worked`
	# quantises to zero - anything under 0.025 does - so a part dirty enough
	# to get past the test above can still have no mud pass to hang the
	# outline on. And the mud passes are a SHARED static cache: writing the
	# outline straight onto one hands it to every other material using the
	# same step and underlying colour, including the tractor and trailer,
	# which are dressed without the toon style and would quietly strip the
	# excavator's contour back off again. The cache key carries the style.
	var mud := _mud_pass(worked, made.albedo_color, toon_style)
	if mud != null:
		mud.next_pass = outline
		made.next_pass = mud
	else:
		made.next_pass = outline
	return made
