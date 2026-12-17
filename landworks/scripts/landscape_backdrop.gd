# Original November 11 artwork: immutable source textures, runtime seam blending.
# Three world-anchored cylindrical belts provide positional parallax without
# collisions. The sky is infinitely distant and always behind real geometry.
extends Node3D

const ASSETS := "res://landworks/assets/landscape/assets/"
const SEGMENTS := 192
# [art, radius, top, bottom, haze, fill]. Lifted so the valley's sides rise
# round the country - the far ranges to about 6 degrees over the yard's
# horizon, the pastures to 4, the near treelines to 3 - instead of a strip
# under the drawn hills. Below the painting's own lower edge (`fill`, in the
# art's height) each belt carries on down in its lower colours to
# BELT_FOOT, so a lifted belt never shows a gap under it.
const LAYERS := [
    ["03_parallax_far_wooded_hills.png", 1400.0, 345.0, -125.0, 0.16, 0.70],
    ["02_parallax_middle_pastures.png", 850.0, 145.0, -90.0, 0.09, 0.80],
    ["01_parallax_near_farms_treelines.png", 450.0, 62.0, -58.0, 0.03, 0.76]
]
const BELT_FOOT := -320.0
# How far the painted colours are taken toward grey, to sit with the
# modelled country's.
const MUTE := 0.22

static func make_sky() -> Sky:
    var shader := Shader.new()
    shader.code = """
shader_type sky;
uniform sampler2D panorama : source_color, filter_linear_mipmap, repeat_disable;
// The weather (weather.gd): a low grey ceiling over the painted sky, and
// the flash of lightning in it.
uniform float overcast = 0.0;
uniform float flash = 0.0;
float hash21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
    vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash21(i), hash21(i + vec2(1, 0)), f.x),
        mix(hash21(i + vec2(0, 1)), hash21(i + vec2(1, 1)), f.x), f.y);
}
void sky() {
    vec2 uv = SKY_COORDS;
    uv.y *= 0.88;
    float edge = min(uv.x, 1.0-uv.x);
    float blend = 0.5*(1.0-smoothstep(0.0,0.035,edge));
    vec3 original = texture(panorama,uv).rgb;
    vec3 opposite = texture(panorama,vec2(1.0-uv.x,uv.y)).rgb;
    vec3 painted = mix(original,opposite,blend);
    // These concept images are not polar projections. Fade the last few
    // degrees to a uniform colour to prevent a pinwheel at either pole.
    vec3 zenith = texture(panorama,vec2(0.5,0.02)).rgb;
    painted = mix(zenith,painted,smoothstep(0.0,0.08,uv.y));
    COLOR = mix(painted,vec3(0.24,0.27,0.13),smoothstep(0.90,1.0,uv.y));
    if (overcast > 0.001) {
        vec2 q = EYEDIR.xz / max(EYEDIR.y + 0.12, 0.06) * 1.4 + vec2(TIME * 0.010, TIME * 0.004);
        float cl = vnoise(q) * 0.55 + vnoise(q * 2.3 + 4.1) * 0.30 + vnoise(q * 5.1) * 0.15;
        vec3 grey = mix(vec3(0.46, 0.49, 0.53), vec3(0.72, 0.74, 0.76), cl);
        grey = mix(grey, vec3(0.70, 0.72, 0.73), smoothstep(0.25, -0.05, EYEDIR.y));
        COLOR = mix(COLOR, grey, clamp(overcast, 0.0, 1.0) * 0.92);
        COLOR += flash * vec3(0.55, 0.57, 0.65) * smoothstep(-0.1, 0.5, EYEDIR.y) * (0.5 + cl);
    }
}
"""
    var material := ShaderMaterial.new()
    material.shader = shader
    material.set_shader_parameter("panorama", load(ASSETS + "00_far_sky_panorama_2to1.png"))
    var result := Sky.new()
    result.sky_material = material
    return result

func _ready() -> void:
    for settings in LAYERS:
        _add_belt(settings)
    _add_transition()
    print("LANDSCAPE_READY original_assets=4 parallax_layers=3 colliders=0")

func _add_belt(settings: Array) -> void:
    var radius: float = settings[1]
    var top: float = settings[2]
    var bottom: float = settings[3]
    # The belt runs on below the art to BELT_FOOT: v past 1 there.
    var foot_v := (top - BELT_FOOT) / (top - bottom)
    var mesh_builder := SurfaceTool.new()
    mesh_builder.begin(Mesh.PRIMITIVE_TRIANGLES)
    for segment in range(SEGMENTS):
        var u0 := float(segment)/SEGMENTS
        var u1 := float(segment+1)/SEGMENTS
        for band in [Vector2(0.0, 1.0), Vector2(1.0, foot_v)]:
            for point in [Vector2(u0,band.x),Vector2(u0,band.y),Vector2(u1,band.y),
                    Vector2(u0,band.x),Vector2(u1,band.y),Vector2(u1,band.x)]:
                var angle: float = point.x*TAU
                mesh_builder.set_uv(point)
                mesh_builder.add_vertex(Vector3(sin(angle)*radius,
                    lerpf(top,bottom,point.y),-cos(angle)*radius))
    var belt := MeshInstance3D.new()
    belt.name = str(settings[0]).get_basename()
    belt.mesh = mesh_builder.commit()
    belt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var shader := Shader.new()
    shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
uniform sampler2D artwork : source_color, filter_linear_mipmap, repeat_disable;
uniform float haze = 0.0;
uniform float fill = 0.75;
uniform float mute = 0.0;
void fragment() {
    // The supplied strips are 3:1 concept art, not full spherical maps.
    // Six curved sectors retain plausible tree/building proportions. This
    // repeats motifs, a documented limitation of the existing prototype art.
    vec2 uv = vec2(fract(UV.x*6.0+haze),UV.y);
    vec4 a = texture(artwork,uv);
    vec4 b = texture(artwork,vec2(1.0-uv.x,uv.y));
    float weight = 0.5*(1.0-smoothstep(0.0,0.035,min(uv.x,1.0-uv.x)));
    // Alpha-weighted blend avoids dark RGB fringes in transparent texels.
    float alpha = mix(a.a,b.a,weight);
    vec3 colour = mix(a.rgb*a.a,b.rgb*b.a,weight)/max(alpha,0.0001);
    // Under the art's lower edge: its lower colours, softly, all the way
    // down, so the belt is solid ground below its painted crest.
    vec4 low = textureLod(artwork, vec2(uv.x, fill - 0.05), 6.0);
    vec3 under = low.rgb / max(low.a, 0.0001) * 0.92;
    float below = smoothstep(fill - 0.06, fill + 0.02, UV.y);
    colour = mix(colour, under, below * (1.0 - alpha));
    alpha = max(alpha, below);
    float grey = dot(colour, vec3(0.299, 0.587, 0.114));
    colour = mix(colour, vec3(grey), mute) * (1.0 - 0.06 * mute);
    ALBEDO = mix(colour,vec3(0.64,0.69,0.64),haze);
    ALPHA = alpha;
    ALPHA_SCISSOR_THRESHOLD = 0.12;
}
"""
    var material := ShaderMaterial.new()
    material.shader = shader
    material.set_shader_parameter("artwork",load(ASSETS + str(settings[0])))
    material.set_shader_parameter("haze",float(settings[4]))
    material.set_shader_parameter("fill",float(settings[5]))
    material.set_shader_parameter("mute",MUTE)
    belt.material_override = material
    add_child(belt)

func _add_transition() -> void:
    # A visual skirt starts outside the existing yard. It cannot cover the
    # diggable pad and is not an expansion of the playable collision terrain.
    var builder := SurfaceTool.new()
    builder.begin(Mesh.PRIMITIVE_TRIANGLES)
    var corners := [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]
    for side in range(4):
        var a: Vector2 = corners[side]
        var b: Vector2 = corners[(side+1)%4]
        # Starts well below the ground: at -0.01 it stood 2 cm proud of the
        # world's edge where that is flat, a dark strip along the seam, and
        # at -0.6 it showed as a flat sheet over the creek where the creek's
        # bed (1.2 m down) crosses the edge.
        var points := [Vector3(a.x*70,-2.5,a.y*70),
            Vector3(b.x*70,-2.5,b.y*70),
            Vector3(b.x*1800,-100,b.y*1800),
            Vector3(a.x*1800,-100,a.y*1800)]
        for index in [0,1,2,0,2,3]:
            builder.add_vertex(points[index])
    var skirt := MeshInstance3D.new()
    skirt.name = "VisualTerrainTransition_NoCollision"
    skirt.mesh = builder.commit()
    skirt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var mat := ShaderMaterial.new()
    var shader := Shader.new()
    shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled;
varying vec3 world_point;
void vertex() { world_point = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz; }
void fragment() {
    vec2 p = world_point.xz;
    float wash = sin(p.x*0.027+cos(p.y*0.019))*cos(p.y*0.031);
    float fields = 0.5+0.5*sin(p.x*0.017+sin(p.y*0.022))*sin(p.y*0.013);
    vec3 pasture = mix(vec3(0.29,0.35,0.12),vec3(0.38,0.40,0.18),fields);
    ALBEDO = pasture*(0.92+wash*0.07);
}
"""
    mat.shader = shader
    skirt.material_override = mat
    add_child(skirt)
