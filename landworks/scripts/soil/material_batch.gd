# Runtime homogeneous mixture. Profile values are unverified game tunings.
# Dry constituents and water are authoritative; density is derived.
class_name MaterialBatch
extends RefCounted

static var profiles: Dictionary = {}
var dry: Dictionary = {}
var water := 0.0
var free_water := 0.0
var void_ratio := 0.0
var damage := 0.0

static func setup() -> void:
    if profiles.is_empty():
        profiles = JSON.parse_string(FileAccess.get_file_as_string(
            "res://landworks/data/soil/material_profiles_v1_1.json"))["materials"]

static func bank(kind: String, volume: float) -> MaterialBatch:
    setup()
    var batch := MaterialBatch.new()
    var key := "moist_silty_clay" if kind == "clay" else "loose_gravel"
    var p: Dictionary = profiles[key]
    batch.void_ratio = p["void_ratio_bank"]
    batch.dry[key] = maxf(volume,0.0)/(1.0+batch.void_ratio)*float(p["grain_density"])
    batch.water = float(batch.dry[key])*float(p["gravimetric_water"])
    batch._partition_water()
    return batch

func solids() -> float:
    var result := 0.0
    for key in dry: result += float(dry[key])/float(profiles[key]["grain_density"])
    return result

func volume() -> float:
    return solids()*(1.0+void_ratio)

func dry_mass() -> float:
    var result := 0.0
    for value in dry.values(): result += float(value)
    return result

func mass() -> float:
    return dry_mass()+water+free_water

func weighted(key: String) -> float:
    var result := 0.0
    for kind in dry:
        result += float(dry[kind])/float(profiles[kind]["grain_density"])*float(profiles[kind][key])
    return result/maxf(solids(),1e-12)

func _partition_water() -> void:
    var excess := maxf(0.0,water-solids()*void_ratio*1000.0)
    water -= excess
    free_water += excess

func loosen() -> void:
    void_ratio = maxf(void_ratio,weighted("void_ratio_loose"))
    damage = maxf(damage,0.25)
    _partition_water()

func split(amount: float) -> MaterialBatch:
    var result := MaterialBatch.new()
    var fraction := clampf(amount/maxf(volume(),1e-12),0.0,1.0)
    for key in dry:
        result.dry[key] = float(dry[key])*fraction
        dry[key] = float(dry[key])-float(result.dry[key])
    result.water = water*fraction
    result.free_water = free_water*fraction
    water -= result.water
    free_water -= result.free_water
    result.void_ratio = void_ratio
    result.damage = damage
    return result

func absorb(other: MaterialBatch) -> void:
    # Consume the donor so a repeated merge cannot duplicate inventory.
    assert(other != self)
    var own_solid := solids()
    var other_solid := other.solids()
    var combined_volume := volume()+other.volume()
    damage = (damage*own_solid+other.damage*other_solid)/maxf(own_solid+other_solid,1e-12)
    for key in other.dry: dry[key] = float(dry.get(key,0.0))+float(other.dry[key])
    water += other.water
    free_water += other.free_water
    void_ratio = maxf(0.0,combined_volume/maxf(own_solid+other_solid,1e-12)-1.0)
    other.dry.clear()
    other.water = 0.0
    other.free_water = 0.0
    _partition_water()

func kind() -> String:
    return "clay" if float(dry.get("moist_silty_clay",0.0)) > float(dry.get("loose_gravel",0.0)) else "gravel"

# Reece's fundamental earthmoving equation,
#
#   F = w (gamma d^2 Ng + c d Nc + ca d Nca + q d Nq)
#
# with Ng, Nc and Nq from McKyes' two-dimensional wedge: a soil wedge fails
# ahead of a blade of rake angle alpha along a plane at beta to the
# horizontal, and beta is the one that fails most easily. The factors depend
# only on the presentation (alpha), the soil's internal friction (phi) and
# the soil-steel friction (delta), which the material profiles carry.
#
# The fixed 1.4 and 1.8 this replaces are exactly Ng and Nc for moist
# topsoil (phi 30, delta 17) at alpha = 45 degrees, so a tooth presented at
# 45 degrees cuts as it always did. What changes is everything else: a
# sharp, shallow tooth slices for less, a blunt one or a bucket dragged
# heel-first ploughs for much more, and frictional gravel climbs faster
# with the angle than cohesive clay.
#
# Past roughly vertical the wedge has no solution (the denominator below
# reaches zero: the blade is shoving rather than lifting soil). There the
# factors are held at the bluntest angle that still solves, which is a
# lower bound on a ploughing face, not an estimate of it.
const WEDGE_MIN_RAKE_DEG := 20.0
const WEDGE_MAX_RAKE_DEG := 110.0
const WEDGE_LEGACY_RAKE_RAD := PI / 4.0
static var _wedge_cache: Dictionary = {}

static func wedge_factors(rake_rad: float, phi_rad: float, delta_rad: float) -> Vector3:
    var key := Vector3i(int(round(rad_to_deg(rake_rad))), int(round(rad_to_deg(phi_rad) * 2.0)),
        int(round(rad_to_deg(delta_rad) * 2.0)))
    if _wedge_cache.has(key):
        return _wedge_cache[key]
    var alpha_deg: float = clampf(float(key.x), WEDGE_MIN_RAKE_DEG, WEDGE_MAX_RAKE_DEG)
    var best := Vector3.ZERO
    while alpha_deg >= WEDGE_MIN_RAKE_DEG:
        var alpha := deg_to_rad(alpha_deg)
        var lowest := INF
        for beta_deg in range(5, 81):
            var beta := deg_to_rad(float(beta_deg))
            var denominator: float = cos(alpha + delta_rad) + sin(alpha + delta_rad) / tan(beta + phi_rad)
            if denominator < 0.15 or beta + phi_rad >= PI * 0.5:
                continue
            var ng: float = (1.0 / tan(alpha) + 1.0 / tan(beta)) / (2.0 * denominator)
            var nc: float = (1.0 + 1.0 / tan(beta) / tan(beta + phi_rad)) / denominator
            if ng <= 0.0 or nc <= 0.0:
                continue
            if ng + nc < lowest:
                lowest = ng + nc
                best = Vector3(ng, nc, 2.0 * ng)
        if lowest < INF:
            break
        alpha_deg -= 1.0
    _wedge_cache[key] = best
    return best

func strength_angles() -> Vector2:
    var phi := lerpf(weighted("phi_peak_deg"), weighted("phi_residual_deg"), damage)
    return Vector2(deg_to_rad(phi), deg_to_rad(weighted("steel_friction_deg")))

# rake_rad < 0 keeps the calibrated 45 degree factors, for callers that have
# no tool orientation to give (the standalone fixtures). surcharge_pa is
# whatever soil already bears on the failure wedge - for a bucket, the load
# it is pushing the new slice in against.
func resistance(width: float, depth: float, rake_rad: float = -1.0,
        surcharge_pa: float = 0.0) -> float:
    if volume() <= 1e-12: return 0.0
    var cohesion := lerpf(weighted("effective_cohesion_peak_pa"),weighted("effective_cohesion_residual_pa"),damage)
    var ng := 1.4
    var nc := 1.8
    var nq := 2.8
    if rake_rad >= 0.0:
        var angles := strength_angles()
        var factors := wedge_factors(rake_rad, angles.x, angles.y)
        if factors.x > 0.0:
            ng = factors.x
            nc = factors.y
            nq = factors.z
    return width*(mass()/volume()*9.81*depth*depth*ng+cohesion*depth*nc
        +weighted("steel_adhesion_pa")*depth*0.5+maxf(0.0, surcharge_pa)*depth*nq)

func save() -> Dictionary:
    return {"dry":dry.duplicate(),"water":water,"free_water":free_water,"void_ratio":void_ratio,"damage":damage}

static func restore(data: Dictionary) -> MaterialBatch:
    setup()
    var batch := MaterialBatch.new()
    batch.dry = data["dry"].duplicate()
    batch.water = float(data["water"])
    batch.free_water = float(data["free_water"])
    batch.void_ratio = float(data["void_ratio"])
    batch.damage = float(data["damage"])
    return batch
