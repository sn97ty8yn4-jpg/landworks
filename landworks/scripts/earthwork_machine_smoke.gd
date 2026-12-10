# Test genuine powered excavator articulation against the hybrid earthworks.
# The bucket is NEVER teleported, and nothing is moved under it either.
# Headless test checks material removed through the real Jolt joint movement.
#
# This used to set the arm's target angles with the machine neither operated
# nor scripted, and slid the whole soil node so a bank sat under the lip.
# Both stopped meaning anything: the soil is the 140 m world the machine is
# standing on, and the sandbox only cuts while an operator lever is actually
# commanded (_bucket_cut_intent), so a bucket servoed into a bank by target
# angle alone met the ground and removed nothing. It is dug the way a player
# digs now - the levers, through the keyboard - into the ground in front of
# the machine where it starts.
extends SceneTree

const SANDBOX = preload("res://landworks/scenes/sandbox_world.tscn")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")

var sandbox: Node3D

func _initialize() -> void:
    call_deferred("_exercise")

func key(code: int, pressed: bool) -> void:
    var event := InputEventKey.new()
    event.keycode = code
    event.pressed = pressed
    Input.parse_input_event(event)

func levers(codes: Array, frames: int) -> void:
    for code in codes: key(code, true)
    for _frame in range(frames):
        await physics_frame
    for code in codes: key(code, false)

func _exercise() -> void:
    # A saved site would put somebody else's ground under the bucket.
    MEMORY.forget()
    sandbox = SANDBOX.instantiate()
    root.add_child(sandbox)
    sandbox._select_machine(1)
    await levers([], 120)
    var digger = sandbox.digger
    var earth = sandbox.earth
    var lip_at_start: Vector3 = digger.bucket.to_global(digger.BUCKET_TIP)
    var initial_m3: float = earth.ground_volume_m3()
    # Boom up, arm out, boom down into the ground, then crowd and curl.
    await levers([KEY_I], 180)
    await levers([KEY_W], 840)
    await levers([KEY_K], 480)
    await levers([KEY_L, KEY_P], 240)
    var lip_after: Vector3 = digger.bucket.to_global(digger.BUCKET_TIP)
    var cut_m3: float = sandbox.maximum_excavated_m3
    var force_n: float = earth.peak_cut_force_n
    var cut_events: int = earth.cut_events
    var balance_m3: float = earth.ground_volume_m3() + sandbox.soil_bucket_m3 \
        + earth.mobile_volume_m3() + earth.offsite_m3 - initial_m3
    var mass_error: float = earth.mass_error_kg() if earth.material_mechanics else 0.0
    print("PHYSICAL_DIG_TEST lip_start=", lip_at_start,
        " lip_end=", lip_after, " cut_m3=", cut_m3,
        " cut_events=", cut_events, " peak_force_n=", force_n,
        " bucket_m3=", sandbox.soil_bucket_m3,
        " bulk_swell_m3=", balance_m3," constituent_error_kg=",mass_error)
    var conserved: bool = mass_error < 0.001 if earth.material_mechanics else absf(balance_m3) < 0.006
    if cut_m3 <= 0.005 or cut_events < 2 or force_n < 100.0 or not conserved:
        push_error("PHYSICAL_DIG_FAIL powered bucket did not remove conserved bank material")
        quit(1)
        return
    # Raise it clear and open the bucket to release the actual captured
    # volume as moving particles. The R key's manual discharge is asked for
    # too, as a player would hold it.
    await levers([KEY_I], 240)
    sandbox.spoil_dump_request = true
    await levers([KEY_SEMICOLON], 500)
    sandbox.spoil_dump_request = false
    print("PHYSICAL_DIG_DUMP soil_m3=", sandbox.soil_bucket_m3,
        " released_m3=", sandbox.maximum_dumped_m3,
        " mobile=", earth.mobile.size(),
        " deposited_m3=", earth.deposited_total_m3)
    var good: bool = sandbox.maximum_dumped_m3 > 0.002
    good = good and absf(sandbox.soil_mass_error_m3) < 0.006
    if earth.material_mechanics:
        good = good and earth.mass_error_kg() < 0.001
        good = good and absf(digger.bucket.mass-sandbox.bucket_empty_mass-earth.bucket_inventory.mass()) < 0.01
    print("PHYSICAL_DIG ", "PASS" if good else "FAIL")
    quit(0 if good else 2)
