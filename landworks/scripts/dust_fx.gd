# Dust, raised by the work and only by the work.
#
# A plume is a soft billboard particle stream whose rate is set every tick
# from what the soil model says just happened: litres cut at the lip,
# litres leaving the bucket, metres per second of track over bare ground.
# Nothing here emits on a timer or a key - a bucket that is not cutting
# raises no dust, and clay, which holds together, raises a third of what
# dry topsoil does.
#
# Painted rather than simulated: each puff is a round, soft-edged dab of the
# soil's own colour, lightened, that swells and fades as it drifts off on
# the breeze. GPUParticles3D, because its amount_ratio sets the rate without
# restarting the stream (CPUParticles3D has no such control), and it runs on
# the Compatibility renderer this project ships on.
extends GPUParticles3D

const BREEZE := Vector3(0.35, 0.06, 0.12)

# How much dust each kind of ground gives up, against dry topsoil.
const DUSTINESS := {"topsoil": 1.0, "gravel": 0.75, "clay": 0.30, "rock": 0.5}

var rate := 0.0
var process: ParticleProcessMaterial

static func make(plume_name: String, size_m: float) -> GPUParticles3D:
	var plume = load("res://landworks/scripts/dust_fx.gd").new()
	plume.name = plume_name
	plume.amount = 48
	plume.lifetime = 2.4
	plume.explosiveness = 0.0
	plume.randomness = 0.6
	plume.local_coords = false
	plume.emitting = false
	plume.amount_ratio = 0.0
	plume.visibility_aabb = AABB(Vector3(-6, -2, -6), Vector3(12, 8, 12))
	var motion := ParticleProcessMaterial.new()
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	motion.emission_sphere_radius = size_m * 0.35
	motion.direction = Vector3.UP
	motion.spread = 70.0
	motion.initial_velocity_min = 0.25
	motion.initial_velocity_max = 0.9
	motion.gravity = BREEZE
	motion.damping_min = 0.4
	motion.damping_max = 0.9
	motion.angle_min = 0.0
	motion.angle_max = 360.0
	motion.scale_min = size_m * 0.7
	motion.scale_max = size_m * 1.3
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.35))
	grow.add_point(Vector2(0.5, 0.85))
	grow.add_point(Vector2(1.0, 1.0))
	var grow_texture := CurveTexture.new()
	grow_texture.curve = grow
	motion.scale_curve = grow_texture
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.0))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	fade.add_point(0.15, Color(1, 1, 1, 0.42))
	fade.add_point(0.6, Color(1, 1, 1, 0.22))
	var fade_texture := GradientTexture1D.new()
	fade_texture.gradient = fade
	motion.color_ramp = fade_texture
	plume.process_material = motion
	plume.process = motion
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 1.4
	var dab := GradientTexture2D.new()
	dab.width = 64
	dab.height = 64
	dab.fill = GradientTexture2D.FILL_RADIAL
	dab.fill_from = Vector2(0.5, 0.5)
	dab.fill_to = Vector2(1.0, 0.5)
	var soft := Gradient.new()
	soft.set_color(0, Color(1, 1, 1, 1))
	soft.set_color(1, Color(1, 1, 1, 0))
	soft.add_point(0.55, Color(1, 1, 1, 0.55))
	dab.gradient = soft
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	paint.vertex_color_use_as_albedo = true
	paint.albedo_texture = dab
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	quad.material = paint
	plume.draw_pass_1 = quad
	plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return plume

# Sets the plume going at `strength` (0 to 1) in the colour of `kind`.
func raise(strength: float, kind: String, tint: Color) -> void:
	rate = clampf(strength * float(DUSTINESS.get(kind, 0.6)), 0.0, 1.0)
	amount_ratio = rate
	emitting = rate > 0.02
	if process != null:
		process.color = tint.lightened(0.28)
