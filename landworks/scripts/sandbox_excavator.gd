# Physically articulated KX080-3-inspired excavator integrated into the farm
# sandbox. Reuses the same Jolt rigid-body links, contact-track solver, motor
# constraints and hydraulic allocator as the 13 measured field trials.
extends "res://landworks/scripts/excavator_work_lab.gd"

const INPUTS = preload("res://landworks/scripts/machine_input.gd")
const TRAM_MPS := 1.25
const TRAM_MAX_MPS := 1.39
const BUCKET_LIFT_EYE := Vector3(0.0, 0.22, -0.30)

const QUICK_HITCH = preload("res://landworks/scripts/quick_hitch.gd")
# The hitch's top link pin, where the bucket ram's rod ends, in the bucket
# body's frame.
var bucket_link_local := Vector3.ZERO
var operated := false
# Whether the slew lever was held last tick; see the release in _physics_process.
var _slew_was_held := false
# Which international control pattern the levers follow. ISO, the default,
# puts the arm on the left lever and the boom on the right; SAE is the other
# way round. Real machines carry a valve to swap them, so this is a setting
# rather than a rewrite, and F6 flips it in the sandbox.
var sae_pattern := false
var scripted_test := false
var access_test := false
var test_clock := 0.0
var slew_target_rad := 0.0
var total_slew_command_deg := 0.0
const COUPLER = preload("res://landworks/scripts/coupler.gd")

var strap: Node3D
# Read-through views of the strap's real constraint, so callers and tests see
# the live joint rather than a cached copy that could disagree with it.
var load_hook_joint: PinJoint3D:
    get: return strap.joint if strap != null else null
var attached_load: RigidBody3D:
    get: return strap.partner if strap != null else null
var cab_commands: Dictionary = {}
var hydraulics_enabled := true
var blade_cutting_edge_y := 0.0
# Set by the sandbox: true while the operator is seated, so the arrow keys
# steer the head in the cab instead of driving the tracks and blade.
var arrows_look := false
# The auger on the arm in the bucket's place (auger_tool.gd): the bucket
# service then spins it rather than curling the bucket.
var auger_mode := false
var auger_cmd := 0.0
# The rotating grab on the bucket knuckle (grab_tool.gd). The bucket lever
# still tilts it. Held with Shift, or with the pad's auger button, the bucket
# controls work its jaws instead (grab_cmd, +1 closes); the boom-offset
# controls turn it (grab_rotate_cmd) and the boom offset stays where it is.
var grab_mode := false
var grab_cmd := 0.0
var grab_rotate_cmd := 0.0
# What impact damage leaves of the travel drive (machine_damage.gd), 0.35..1.
var power_factor := 1.0
# The dozer blade's cutting edge in the blade body's frame.
var blade_edge_local := Vector3(0, -0.23, -0.90)

# The V17N KX080-3 (assets/engineered/kx080_3_machine.glb), measured from its
# rig manifest and meshes, in the machine's own frame (forward -Z):
#   king post pin (0.14, 0.946, -0.655), boom foot (0.14, 1.296, -0.925) -
#   0.14 m and 0.18 m further forward than V15D - boom 2.337 m and stick
#   1.614 m pin to pin, tooth (0, -0.416, -0.837) in the bucket's frame (its
#   own 0.574 m bucket is not used), blade pin (0, 0.236, -0.62) with its
#   edge 1.34 m ahead and 0.22 m below it, crawler rollers 0.335 m up on a
#   0.256 m radius, upper 2.30 m wide from 0.80 m ahead of the slew to
#   1.45 m behind it (V15D: 1.59) and 2.12 m tall over the engine.
#
# Masses: the shorter boom and stick weigh less (scaled by their pin
# spacing), and the 250 kg they shed went into the counterweight, so the
# machine still weighs what it did. The bucket stays the 1.05 m, 300 kg one.
# The upper's centre of mass sits 0.76 m behind the slew, where a
# conventional-tail counterweight puts it: built from one box it was 0.20 m
# back, and with the old 3.6 m boom out front the whole machine's centre sat
# about 0.6 m ahead of the slew - nose-heavy. V17N's boom foot is 0.18 m
# further forward and its tail 0.14 m shorter than V15D's, which at the
# V15D figure of 0.62 put the whole machine's centre 9 cm ahead of the
# slew; at 0.76 it is back within a few centimetres.
# The machine's own parts do not collide with each other through Jolt,
# EXCEPT the bucket and stick against the dozer blade. Each part is one body
# of one articulated machine, so a contact between two of them should net to
# nothing - but the arm, boom, upper and undercarriage brushing each other
# leaked a net push into the chassis through the solver's position
# correction. Measured parked, nothing on the tracks: after a boom-down drag
# of the bucket along the ground, 0.2 m more slide AFTER every lever was
# released, at up to 0.7 m/s; excluded, 0.05 m.
# The bucket-on-blade contact was excluded too at first and replaced by a
# scripted force pair, which could not push the machine as a whole but did
# twist the upper against the undercarriage about the slew: curled hard
# onto the blade, the parked machine slid 0.20 m and turned 9 degrees.
# Real contact there measured 0.05 m and 0.02 degrees, so the blade keeps
# its steel-on-steel contact with the bucket and stick.
func _exclude_self_contact() -> void:
    var parts: Array[RigidBody3D] = []
    for body in [undercarriage, upper, king_post, dozer_blade, boom, stick, bucket]:
        if body != null:
            parts.append(body)
    for i in parts.size():
        for j in range(i + 1, parts.size()):
            var pair := [parts[i], parts[j]]
            if pair.has(dozer_blade) and (pair.has(stick) or pair.has(bucket)):
                continue
            parts[i].add_collision_exception_with(parts[j])

func _fit_v17n_geometry() -> void:
    boom_length = 2.336623
    stick_length = 1.613730
    # The bucket stays the 1.05 m fitted GP bucket (chosen over the model's
    # 0.574 m one, 2026-12-16), so bucket_tip, bucket_length and
    # bucket_width keep their lab values and the bucket its 300 kg.
    king_post_pin = Vector3(0.14, 0.945918, -0.654898)
    blade_pin = Vector3(0.0, 0.236160, -0.62)
    blade_reach = 1.36
    blade_width = 2.24
    blade_edge_local = Vector3(0.0, -0.22, -1.344)
    # Built at the lab's 0.24 rad the shorter boom put the bucket shell
    # 8 cm into the ground before anything moved, and 0.24 m in once it
    # settled. At 0.30 it is built 10 cm clear of the track base. The quick
    # hitch then put every tool a hitch's depth further out, and at 0.30 the
    # bucket shell sat 0.24 m into the ground before anything moved; 0.40
    # clears it again.
    boom_rest = 0.40
    boom_mass = 430.0
    stick_mass = 370.0
    bucket_mass = 300.0
    upper_mass = 4960.0
    upper_centre_of_mass = Vector3(0.0, 1.20, 0.76)
    upper_box = Vector3(2.30, 1.28, 2.25)
    upper_box_centre = Vector3(0.0, 1.48, 0.325)
    track_box = Vector3(0.48, 0.67, 2.80)
    track_box_height = 0.335
    # Wedges reaching 0.22 m past each end and 0.30 m up, the idler's curve
    # (2026-12-17, asked for: tracks stalled on uneven ground).
    track_end_ramp_m = 0.22
    track_end_rise_m = 0.30

func _drive_hydraulics(delta: float) -> void:
    if hydraulics_enabled:
        super._drive_hydraulics(delta)
        return
    hydraulic_state = {"speeds":{},"torque_caps":{},"hydraulic_power_kw":0.0}
    for key in ["boom","stick","bucket"]:
        var joint: HingeJoint3D = hinges[key]["joint"]
        joint.set_param(HingeJoint3D.PARAM_MOTOR_MAX_IMPULSE,0.0)
        joint.set_param(HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY,0.0)

func _boom_base_pin() -> Vector3:
    # The V17N boom foot: 1.30 m up, 0.925 m ahead of the swing centre and
    # 140 mm right of it, on the king post.
    return Vector3(0.14, 1.295918, -0.924898)

func _joint_angle(id: String) -> float:
    # The base measurement resolves rotation about the pitch axis only. The
    # king post turns on a vertical pin, so it needs the yaw component.
    if hinges.has(id) and Vector3(hinges[id]["axis"]) == Vector3.UP:
        var a: PhysicsBody3D = hinges[id]["a"]
        var b: PhysicsBody3D = hinges[id]["b"]
        var relative: Basis = a.global_transform.basis.inverse()*b.global_transform.basis
        return atan2(relative.z.x,relative.z.z)
    return super._joint_angle(id)

# Moves a service's target by `step`, held inside the band its own joint
# enforces, so a lever can never ask for an angle the machine does not have.
# Reads one bound pad control. The sandbox hands the machine its bindings; a
# machine running without a pad, as every test does, simply reads zero.
var pad_bindings = null

func pad_value(action: String) -> float:
    return 0.0 if pad_bindings == null else pad_bindings.value(action)


# How close to a stop the lever starts easing off, and how much is left of
# the command right at the stop. A real spool is closed by the operator before
# the cylinder reaches its end; a game lever is held hard against it, and the
# whole machine took the bang - the arm hit the stop at full flow and the
# 8-tonne chassis jolted and bounced off it.
#
# 7 degrees of run-out, down to a tenth of the commanded rate at the stop.
# This is not a softer limit: the joint's own band is unchanged and nothing
# travels further than it did. It is the last few degrees being approached at
# a tenth of the speed, which is what a cushioned cylinder does.
const STOP_EASE_RAD := 0.12
const STOP_EASE_FLOOR := 0.10

# Which arm levers were held last tick; see _release_service.
var _service_held := {}

# Let go, a spool closes and the cylinder stops where it is. A target is held
# within LEAD_RAD of its joint while the lever moves it, but a joint stalled
# against the ground or in a cut keeps that lead, and after release the motor
# went on driving toward it:
#  - boom-down held with the bucket on the ground left the target 0.37 rad
#    below the boom, and once the lever was let go the boom drove down to it
#    and lifted the front, turning the machine on its rear patches;
#  - a curl or crowd stalled in a cut finished its stroke on its own once it
#    worked free, up to 0.3 rad after the lever was let go.
# Taken once, on letting go of the LEVER, so a standing target is never
# dragged by a sagging joint (see _advance_target), and scripted callers of
# _advance_target are untouched.
func _release_service(id: String, command: float) -> void:
    var held := absf(command) > 0.0
    if bool(_service_held.get(id, false)) and not held:
        var band := joint_limits(id)
        target_angles[id] = clampf(_joint_angle(id), band.x, band.y)
    _service_held[id] = held

func _advance_target(id: String, step: float) -> void:
    var band := joint_limits(id)
    if absf(step) > 0.0:
        var at: float = float(target_angles.get(id, 0.0))
        var room: float = (band.y - at) if step > 0.0 else (at - band.x)
        if room < STOP_EASE_RAD:
            var ease: float = clampf(room / STOP_EASE_RAD, 0.0, 1.0)
            step *= lerpf(STOP_EASE_FLOOR, 1.0, ease)
    var wanted: float = clampf(float(target_angles.get(id, 0.0)) + step,
        band.x, band.y)
    # A lever commands flow, not a position: a spool cannot bank up error
    # while the cylinder lags behind it. Letting the target run away from
    # where the joint actually is left the motor leaning at full torque on an
    # angle it could not reach, which is what dragged the pins out of line -
    # 43 mm at the bucket after two seconds of holding full curl. Keeping the
    # target within reach of the joint costs nothing when it can follow.
    # Only a NEW command is held back. Applying this to a standing target as
    # well let the target be dragged along by a sagging joint, and the two
    # then ratcheted each other downwards: the bucket crept 168 mm away from
    # where a reset had just put it, with nothing touching the controls.
    if absf(step) > 0.0 and hinges.has(id):
        var measured: float = _joint_angle(id)
        wanted = clampf(wanted, measured - LEAD_RAD, measured + LEAD_RAD)
        # ...and never backwards past where the lever had already got to.
        var current: float = float(target_angles.get(id, wanted))
        wanted = maxf(wanted, current) if step > 0.0 else minf(wanted, current)
    target_angles[id] = wanted

func _control_aux(_delta: float) -> void:
    # Dozer blade and boom offset run on their own motors rather than through
    # the hydraulic allocator, which stays tuned to the three measured arm
    # services. Angles still come from the solver, never from a set transform.
    # The Jolt hinge-motor sign is opposite to the measured angle sign here,
    # the same inversion the slew drive already carries.
    for id in ["blade","offset"]:
        if not hinges.has(id):
            continue
        var joint: HingeJoint3D = hinges[id]["joint"]
        var error: float = float(target_angles.get(id,0.0)) - _joint_angle(id)
        if absf(error) < 0.004:
            joint.set_param(HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY, 0.0)
            continue
        joint.set_param(HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY,
            -clampf(2.4*error, -0.70, 0.70))
    blade_cutting_edge_y = (dozer_blade.to_global(blade_edge_local).y
        if is_instance_valid(dozer_blade) else 0.0)

func hook_point() -> Vector3:
    # Lift from a reinforced eye on the bucket heel, not from the cutting
    # teeth. Keeping the load inside the bucket pivot's leverage also makes a
    # suspended block behave like a real lifted load rather than a long pry bar.
    return bucket.to_global(BUCKET_LIFT_EYE)

# Called every tick with the loose loads. The chain catches when the heel eye
# is in the capture zone and nearly at rest against a load.
func update_strap(candidates: Array) -> void:
    if strap == null:
        return
    var targets: Array = []
    # Only loads that could be the nearest are looked at closely. A pickup
    # point sits within a metre and a half of its body's centre, so nothing
    # whose centre is three metres further than the nearest centre can hold
    # the nearest point - and transforming every block's points every tick
    # was most of this function's cost.
    var hook := hook_point()
    var nearest := INF
    if not strap.is_coupled():
        for body in candidates:
            if is_instance_valid(body) and body != undercarriage and body != upper:
                nearest = minf(nearest, hook.distance_to(body.global_position))
    for body in candidates:
        if not is_instance_valid(body) or body == undercarriage or body == upper:
            continue
        if strap.is_coupled() or hook.distance_to(body.global_position) > nearest + 3.0:
            continue
        var pickup_points: Array = body.get_meta("coupler_points", [])
        if pickup_points.is_empty():
            targets.append({"body":body,"point":body.global_position,
                "local":Vector3.ZERO})
        else:
            for local_point in pickup_points:
                var local: Vector3 = Vector3(local_point)
                targets.append({"body":body,
                    "point":body.to_global(local),"local":local})
    strap.update_capture(hook_point(),bucket,targets)

func toggle_hook(candidates: Array[RigidBody3D]) -> String:
    # Actual Jolt pin constraint, not a scripted lift or teleport. A heavy
    # object may remain grounded while the machine pushes/pulls against it.
    # The button is primarily the release; pressed with nothing held it
    # re-arms and tries immediately, so an operator can insist rather than
    # wait for the automatic capture.
    if strap.is_coupled():
        return "Strap released: %s" % strap.release()
    strap.armed = true
    update_strap(candidates)
    if strap.is_coupled():
        return "Hooked %s: lifting torque still limits movement" % strap.partner.name
    return "No loose load within %.2f m of the bucket" % strap.capture_radius


func _ready() -> void:
    # Deliberately do NOT call the timed laboratory _ready(). It creates CSV
    # files and auto-quits; this remains a continuous player-operated machine.
    slew_holds_brakes = true
    brake_anchors = true
    # The free 1500 kg crate is a genuine collided, movable test object.
    case_name = "push_1500"
    initial_payload_mass = 1500.0
    surface_profile = SOIL.profile("hardpack")
    # The playable machine carries the modelled king post and dozer blade.
    fit_blade_and_offset = true
    _fit_v17n_geometry()
    # The quick hitch (quick_hitch.gd) on the dipper: every tool hangs from
    # it, so the tool's own pins are a hitch's depth out from the arm's.
    bucket_hinge_local = QUICK_HITCH.hinge_local()
    bucket_link_local = QUICK_HITCH.link_local()
    _build_machine()
    _exclude_self_contact()
    # The playable machine has the full hydraulic supply available to its
    # single-axis controls. The lab defaults made the boom and stick take
    # longer to respond than the rigged machine needs; shared flow still
    # slows them when several services are worked together.
    hinges["boom"]["max_speed"] = 1.00
    hinges["stick"]["max_speed"] = 1.25
    # The shared lab rig reduces motor torque while a service is stalled, to
    # protect its measured test linkage. In the player machine this made a
    # planted, loaded bucket unable to break free. Keep the same soil forces,
    # but let the sandbox use the hydraulic relief ceiling much more fully.
    stalled_torque_fraction_override = 0.82
    # Front torques from the V17N rams (2026-12-16), reduced from the
    # 100 / 58 / 74 kN.m the machine had, which were set without ram
    # geometry. Each is relief pressure (29.4 MPa) times the ram's area times
    # its lever about its pin, the levers measured from the model's own pins
    # at the neutral pose: boom 0.286 m, arm 0.194 m, bucket 0.158 m through
    # its four-bar (solved by virtual work; 0.05 to 0.26 m over the curl).
    # Bores are typical for an 8 t machine and are ASSUMPTIONS, not OEM
    # figures: boom 115 mm with a 75 mm rod, arm 100 mm, bucket 85 mm.
    # Levers are held at their neutral values; they are not yet varied with
    # the ram's stroke.
    #   boom up    0.002971 m3 -> 87.3 kN.m   (was 100)
    #   boom down  0.001707 m3 -> 50.2 kN.m   (rod side; was 74)
    #   arm        0.001524 m3 -> 44.8 kN.m   (was 58)
    #   bucket     0.000897 m3 -> 26.4 kN.m   (was 27.9)
    # The same moments go to the hydraulic model, so a stalled service still
    # reads relief on the gauge. Earlier boom-down measurements, on V15D:
    # above 77 kN.m stood the machine up at boom_plant_smoke's planted
    # reach; 74 and 68 both stalled, 68 with more curl penetration in
    # playable_dig_regression (91 -> 100 mm). See _drive_hydraulics.
    # On V17N the boom foot is 180 mm further forward and the CoG further
    # back, so less boom-down lifts the front: measured at boom_plant_smoke's
    # pose, 67.4 and 59.4 kN.m both ran to the boom stop (0.53 m, 22 deg);
    # 52 held flat. The threshold is knife-edge: 55.5 held flat in one run
    # and 55.0 ran to the stop in the next. The 55 mm rod first assumed gave
    # 67.4; a 75 mm rod (an ordinary ratio for a 115 mm bore) gives 50.2,
    # which holds flat with margin (rise 0.000 m, 0.7 deg).
    cylinder_moments = {"boom": 0.002971, "stick": 0.001524, "bucket": 0.000897}
    torque_limit_overrides = {"boom": 87300.0, "stick": 44800.0,
        "bucket": 26400.0, "boom_down": 50000.0}
    # Steel digging edges do not rebound off compacted ground. Keep the
    # physical bucket contact overdamped so soil reaction controls response.
    var bucket_contact := PhysicsMaterial.new()
    bucket_contact.friction = 0.82
    bucket_contact.rough = true
    bucket_contact.bounce = 0.0
    bucket.physics_material_override = bucket_contact
    target_angles["blade"] = 0.0
    target_angles["offset"] = 0.0
    # Lifting strap: forgiving to line up with, released on command.
    strap = COUPLER.new()
    strap.name = "BucketLiftingStrap"
    strap.capture_radius = 0.95
    strap.capture_speed = 2.2
    strap.draw_strap = true
    # The sandbox spawns a test crate within reach of the parked bucket, and
    # an armed strap hooked it on the first tick. Nothing then moved: the pin
    # tied the bucket to a load sitting on the ground, so the boom held still
    # under full flow and full torque. The hook must be brought to a load, so
    # it stays disarmed until the bucket has been clear of one. The strap key
    # still arms it on demand for an operator who wants to insist.
    strap.start_disarmed = true
    add_child(strap)
    # The chain hooks at the reinforced heel eye, above the shell and close to
    # the bucket pivot. The cutting edge remains clear for digging.
    var hook_eye := TorusMesh.new()
    hook_eye.inner_radius = 0.030
    hook_eye.outer_radius = 0.048
    hook_eye.rings = 16
    hook_eye.ring_segments = 8
    var hook_visual := MeshInstance3D.new()
    hook_visual.name = "Bucket_Heel_Lift_Eye"
    hook_visual.mesh = hook_eye
    hook_visual.position = BUCKET_LIFT_EYE
    var hook_material := StandardMaterial3D.new()
    hook_material.resource_name = "Bucket_Hook_Steel"
    hook_material.albedo_color = Color("#747a78")
    hook_material.metallic = 0.66
    hook_material.roughness = 0.42
    hook_visual.material_override = hook_material
    bucket.add_child(hook_visual)
    # The older laboratory proxy reached down from a roof-height boom pin.
    # With the real sandbox pin lower, keep ground contact at the visible
    # bucket lip instead of retaining a hidden 1.2m-wide pushing block.
    # The generic limb proxy lays a box straight down -Z from the pin, which
    # for this bucket puts its mass well outside the real shell and loads the
    # bucket pin with a longer lever than the steel actually has. Re-centre
    # the shell on the pin-to-tooth line it is really built around.
    for child in bucket.get_children():
        if child is CollisionShape3D and child.name != "GroundHandlingToe":
            var shell := BoxShape3D.new()
            # The shell grew BACKWARDS from the cutting edge.
            #
            # It used to span exactly pin to tooth, centred on half the
            # pin-to-tooth vector. Making it deeper about that same centre
            # put 75 mm of collision box past the teeth on both axes, so the
            # bucket rode on the box and the tooth never reached the soil:
            # the dig gate went from cutting 0.45 m3 to cutting nothing.
            # Growing it towards the pin instead leaves the cutting faces
            # exactly where they were.
            # The shell grows UPWARDS and nowhere else.
            #
            # It used to span exactly pin to tooth, centred on half the
            # pin-to-tooth vector, so growing it about that centre put
            # collision box past the teeth and the bucket rode on the box
            # instead of cutting - the dig gate went from 0.45 m3 to nothing.
            # Growing it BACKWARDS instead keeps the cutting faces, but the
            # bucket is carried pitched, and a box that reaches further back
            # at the same height has its rear-bottom corner swing DOWN when
            # pitched: the shell then stood 162 mm inside the ground against
            # a 60 mm limit, holding the whole machine up on its own
            # collision box.
            #
            # Upwards looked like the one direction with nothing in it: the
            # bottom plane stays where it is, so a pitched shell's lowest
            # corner should be unchanged. It is not. At FULL curl the box is
            # pitched past ninety degrees, and then what was its top edge is
            # what reaches down and forward - so a taller box reaches
            # further however its centre is offset. Measured: worst
            # penetration into the bank 76 mm against the 60 mm limit, where
            # 0.55 m of height gives 43 mm.
            #
            # So the box keeps its height, in every direction. The bucket is
            # still bigger where it counts: it cuts 1.05 m wide instead of
            # 0.65 and holds 1.15 m3 instead of 0.50, and neither of those
            # comes from this box, which only exists so the steel can hit
            # things.
            shell.size = Vector3(bucket_width,0.55,0.80)
            (child as CollisionShape3D).shape = shell
            (child as CollisionShape3D).position = bucket_tip*0.5
            break
    var toe := bucket.get_node_or_null("GroundHandlingToe") as CollisionShape3D
    if toe != null:
        var lip_shape := BoxShape3D.new()
        lip_shape.size = Vector3(bucket_width,0.22,0.22)
        toe.shape = lip_shape
        # Sit the contact lip just behind the modelled tooth tip, which is
        # 500 mm below and 800 mm ahead of the bucket pin, not radial on -Z.
        toe.position = bucket_tip - bucket_tip.normalized()*0.11
    name = "KX080_Physical_Excavator"

func _physics_process(delta: float) -> void:
    var travel := 0.0
    var turn := 0.0
    var boom_cmd := 0.0
    var stick_cmd := 0.0
    var bucket_cmd := 0.0
    var slew_cmd := 0.0
    var blade_cmd := 0.0
    var offset_cmd := 0.0
    if scripted_test and access_test:
        test_clock += delta
        travel = 0.82
    elif scripted_test:
        test_clock += delta
        # Lift/return to prove real boom actuation, then push with the toe
        # at its original contact height. The previous smoke program left
        # the bucket raised and only moved the grounded crate by 17 mm.
        # These commands move motors, never rigid-body transforms.
        if test_clock > 2.0 and test_clock < 5.0:
            boom_cmd = 0.23
        elif test_clock >= 5.0 and test_clock < 10.0:
            boom_cmd = -0.138
        if test_clock >= 12.0 and test_clock < 20.0:
            travel = 0.68
    elif operated:
        # Every axis is sampled independently each tick and every target is
        # integrated independently, so any number of movements run at once.
        # The hydraulic allocator shares pump flow between them, which is why
        # three services together move slower than one, but none is blocked.
        #
        # Right keypad:  8/2 boom, 4/6 bucket curl/dump, 7/9 boom offset.
        # Left cluster:  W/X arm out/in, A/D slew, S stop tracks.
        # Arrows:        left/right track levers, up/down dozer blade.
        # The original I/K, O/L, P/; and Q/E keys still work alongside these.
        var joy := INPUTS.joy_id()
        # The two lever clusters are read first and assigned to services after,
        # because which service a lever works is the whole difference between
        # the two control patterns. Both put swing on the left lever sideways
        # and the bucket on the right lever sideways; they disagree only about
        # boom and arm, and swapping those two is the entire change.
        #
        #   ISO (default):  left lever = arm,   right lever = boom
        #   SAE:            left lever = boom,  right lever = arm
        #
        # Real machines carry a valve to swap them, which is why this is a
        # setting and not a rewrite.
        # The pad's two sticks sit alongside the keys rather than replacing
        # them. Its bindings carry their own direction, captured from the way
        # the stick was pushed when it was set up, so nothing is inverted here.
        var left_hand := clampf(
            float(Input.is_key_pressed(KEY_W)) - float(Input.is_key_pressed(KEY_X))
            + pad_value("arm"), -1.0, 1.0)
        var right_hand := clampf(
            float(Input.is_key_pressed(KEY_KP_8) or Input.is_key_pressed(KEY_8))
            - float(Input.is_key_pressed(KEY_KP_2) or Input.is_key_pressed(KEY_2))
            + pad_value("boom"), -1.0, 1.0)
        # The older single-purpose keys stay bound to their own service, so they
        # mean the same thing whichever pattern is selected.
        var legacy_boom := float(Input.is_key_pressed(KEY_I)) - float(
            Input.is_key_pressed(KEY_K))
        var legacy_stick := float(Input.is_key_pressed(KEY_O)) - float(
            Input.is_key_pressed(KEY_L))
        boom_cmd = clampf((left_hand if sae_pattern else right_hand)
            + legacy_boom, -1.0, 1.0)
        stick_cmd = clampf((right_hand if sae_pattern else left_hand)
            + legacy_stick, -1.0, 1.0)
        bucket_cmd = clampf(
            float(Input.is_key_pressed(KEY_KP_4) or Input.is_key_pressed(KEY_4)
                or Input.is_key_pressed(KEY_P)) -
            float(Input.is_key_pressed(KEY_KP_6) or Input.is_key_pressed(KEY_6)
                or Input.is_key_pressed(KEY_SEMICOLON))
            + pad_value("bucket"), -1.0, 1.0)
        slew_cmd = clampf(
            float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A)) +
            INPUTS.slew() + pad_value("swing"), -1.0, 1.0)
        offset_cmd = clampf(
            float(Input.is_key_pressed(KEY_KP_7) or Input.is_key_pressed(KEY_BRACKETLEFT)) -
            float(Input.is_key_pressed(KEY_KP_9) or Input.is_key_pressed(KEY_BRACKETRIGHT))
            + pad_value("offset_left") - pad_value("offset_right"),
            -1.0, 1.0)
        blade_cmd = clampf(
            float(Input.is_key_pressed(KEY_T)) - float(Input.is_key_pressed(KEY_Y))
            + pad_value("blade_up") - pad_value("blade_down"), -1.0, 1.0)
        # The grab: the jaws on the bucket controls while the aux button is
        # held (Shift, or the pad's auger button), and the offset controls on
        # its rotator.
        if grab_mode:
            var jaws_held := Input.is_key_pressed(KEY_SHIFT) or pad_value("auger_run") > 0.5
            grab_cmd = bucket_cmd if jaws_held else 0.0
            if jaws_held:
                bucket_cmd = 0.0
            grab_rotate_cmd = offset_cmd
            offset_cmd = 0.0
        # Arrows drive the machine unless the operator is seated in the cab,
        # where they still steer the head.
        if not arrows_look:
            blade_cmd = clampf(blade_cmd
                + float(Input.is_key_pressed(KEY_UP))
                - float(Input.is_key_pressed(KEY_DOWN)), -1.0, 1.0)
            # Two travel levers, one per track, as on the real machine.
            # Hold Shift for reverse on either.
            var reverse := -1.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0
            var left_lever := float(Input.is_key_pressed(KEY_LEFT)) * reverse
            var right_lever := float(Input.is_key_pressed(KEY_RIGHT)) * reverse
            if Input.is_key_pressed(KEY_S):
                left_lever = 0.0
                right_lever = 0.0
            # One pad control per track per direction: ZL and ZR drive each
            # track forward, L and R reverse that same track. Added to the
            # arrow levers so either works, and so both tracks can run at
            # once.
            left_lever += pad_value("track_left_fwd") - pad_value("track_left_rev")
            right_lever += pad_value("track_right_fwd") - pad_value("track_right_rev")
            left_lever = clampf(left_lever, -1.0, 1.0)
            right_lever = clampf(right_lever, -1.0, 1.0)
            # The tracks come from the two levers and NOTHING ELSE.
            #
            # These two lines used to add the left stick's raw axes on top:
            # stick_y drove both tracks and stick_x turned them. That same
            # stick is bound to the arm and to the swing, so one stick was
            # working three services at once - and INPUTS.stick_y has a flat
            # 0.12 deadzone and no rescale, so a stick resting anywhere past
            # it drives the machine permanently. The track brake only engages
            # once the commanded speed is near zero, so a machine set off this
            # way cannot be stopped: it slides until the stick is centred,
            # which it never quite is.
            travel = (left_lever + right_lever) * 0.5
            turn = (right_lever - left_lever) * 0.5
        travel = clampf(travel, -1.0, 1.0)
        turn = clampf(turn, -1.0, 1.0)
    # Ranges are the rigged model's own rig limits. The command rates are
    # scaled to those wider ranges: at the old rates a full boom sweep took
    # 5.7 s and a full bucket curl 4.4 s, which is what felt unresponsive.
    # These give roughly 3.5 s, 3.0 s and 2.5 s end to end.
    # Clamp against the band the joint itself enforces. These used to be typed
    # out again here, and because the stops were being set in a different frame
    # the levers could ask for angles that did not physically exist.
    # Move the lever targets ahead quickly enough to use the playable motor
    # speed limits. The lead cap and hydraulic flow sharing remain in force.
    _release_service("boom", boom_cmd)
    _release_service("stick", stick_cmd)
    _advance_target("boom", boom_cmd * delta * 1.20)
    _advance_target("stick", stick_cmd * delta * 1.40)
    # Negated: curl is the NEGATIVE direction at this joint, while every
    # control that works it — keypad 4, P, and the pad stick pushed left — is
    # labelled as curling. Without this the bucket dumped when asked to curl,
    # which is the other half of the bucket reading as inverted in play.
    # The auger's spin is its own switch (sandbox_world, auger_running), so
    # the bucket controls keep curling the head while it is on.
    _release_service("bucket", bucket_cmd)
    _advance_target("bucket", -bucket_cmd * delta * 1.00)
    _advance_target("blade", blade_cmd * delta * 0.30)
    _advance_target("offset", offset_cmd * delta * 0.35)
    _drive_hydraulics(delta)
    _control_aux(delta)
    # Negated. A positive yaw about +Y swings the house toward the operator's
    # LEFT, so D, the right shoulder and the stick pushed right were all
    # slewing the wrong way. The field trials drive _control_slew directly and
    # are unaffected.
    # WRAPPED, not clamped. Clamping the target to the turn either side of
    # dead ahead gave the house one revolution of travel and then a wall,
    # which no excavator has - the slew ring is continuous and the hinge
    # itself has had FLAG_USE_LIMIT off all along, so the stop was this line
    # and nothing else. Wrapping keeps the target bounded while letting it
    # run round for ever; _control_slew already takes its error through
    # wrapf, so the crossing at +/-PI costs nothing and the house does not
    # unwind the long way when it passes the back.
    slew_target_rad = wrapf(slew_target_rad - slew_cmd * delta * 0.50, -PI, PI)
    # Keep the target within reach of the house. See SLEW_MAX_LEAD.
    var lead := wrapf(slew_target_rad - _relative_slew_rad(), -PI, PI)
    if absf(lead) > SLEW_MAX_LEAD:
        slew_target_rad = wrapf(
            _relative_slew_rad() + signf(lead) * SLEW_MAX_LEAD, -PI, PI)
    # Let go, the house stops where it can, rather than chasing a target the
    # held lever had run up to SLEW_MAX_LEAD (20 degrees) ahead of it. With
    # the bucket planted the house cannot move, so that chase turned the
    # tracks instead: 37 degrees of track yaw where 22 had been commanded.
    # Set once, on letting go, to the point the slew ramp can stop at.
    var slew_held := absf(slew_cmd) > 0.05
    # The motor's speed command is cut to what the house is really doing,
    # too. Stalled against a planted bucket it was still asking 0.45 rad/s,
    # and ramping that down took over a second of full slew torque, all of it
    # into the tracks. (The motor turns the house the opposite way to its
    # command's sign, as in _control_slew.)
    if _slew_was_held and not slew_held:
        var rate: float = absf((upper.angular_velocity - undercarriage.angular_velocity).dot(Vector3.UP))
        slew_command_rads = signf(slew_command_rads) * minf(absf(slew_command_rads), rate)
        slew_target_rad = wrapf(_relative_slew_rad()
            - signf(slew_command_rads) * rate * rate / (2.0 * SLEW_ACCEL_RADS2), -PI, PI)
    _slew_was_held = slew_held
    total_slew_command_deg = rad_to_deg(slew_target_rad)
    _control_slew(slew_target_rad)
    # Tramming. Full lever was 0.70 m/s (2.5 km/h), slower than the real
    # machine's low range; it now runs at TRAM_MPS, 4.5 km/h, near the
    # KX080's 5 km/h high range, capped at TRAM_MAX_MPS.
    var left_speed := clampf((travel - turn) * TRAM_MPS, -TRAM_MAX_MPS, TRAM_MAX_MPS) * power_factor
    var right_speed := clampf((travel + turn) * TRAM_MPS, -TRAM_MAX_MPS, TRAM_MAX_MPS) * power_factor
    _drive_tracks(left_speed, right_speed)
    cab_commands = {"boom":boom_cmd,"stick":stick_cmd,"bucket":clampf(bucket_cmd + grab_cmd, -1.0, 1.0),
        "slew":slew_cmd,"left_track":left_speed/TRAM_MAX_MPS,"right_track":right_speed/TRAM_MAX_MPS}
