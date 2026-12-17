# Free-chassis excavator working test: physically linked 8.17t machine, powered
# steel arm joints, a real 250/500/1000kg suspended load, slewing, and tracked
# travel-force proxy. All outcomes come from solver state, not visual animation.
extends "res://landworks/scripts/physical_excavator_lab.gd"

const HYD = preload("res://landworks/scripts/hydraulic_model.gd")
const SOIL = preload("res://landworks/scripts/ground_response.gd")

const LOADS := {"lift_250": 250.0, "lift_500": 500.0, "lift_1000": 1000.0,
    "lift_pivot_500": 500.0, "drag_1000": 1000.0,
    "push_1500": 1500.0, "roll_1000": 1000.0,
    "push_clay_1500": 1500.0, "drag_clay_1000": 1000.0}
const GROUND_HANDLING_CASES := [
    "drag_1000", "push_1500", "roll_1000", "push_clay_1500", "drag_clay_1000"]
# Track traction is a contact-force proxy, NOT individual rubber belt dynamics.
# 8170 kg includes chassis, carriage, boom, arm and bucket, excluding payload.
const APPROX_DRY_GRASS_TRACK_MU := 0.56
# Running gear and swing geometry measured from the rigged KX080-3 model.
const TRACK_GAUGE_HALF := 0.875
const SWING_BEARING_HEIGHT := 0.80
# King post (boom offset) and dozer blade pivots, in the machine's own frame.
const KING_POST_PIN := Vector3(0.10, 1.10, -1.00)
const BLADE_PIN := Vector3(0.0, 0.30, -0.62)
const BLADE_TORQUE_LIMIT_NM := 42000.0
const OFFSET_TORQUE_LIMIT_NM := 30000.0
const TRACK_MACHINE_MASS_KG := 8170.0
# Raised from 24000. At full command that gain produced only about 6.9 kN per
# contact patch, 28 kN across the machine, while 45 kN of grip sat unused
# underneath: the speed controller was the limit on traction, not the ground,
# and drawbar pull measured 30 kN where a machine of this weight should manage
# 60 or more. 60000 was tried first and went too far — it makes a very stiff
# spring about zero, and the boom then never reached full lift inside the 3 s
# the feel regression allows, taking 7.5. At 36000 the boom is back to 2.7 s
# and the machine still pulls hard against 30 kN.
const TRACK_SPEED_FEEDBACK_N_PER_MPS := 36000.0
const TRACK_LATERAL_SKID_N_PER_MPS := 1900.0
# Travel-motor parking brake: what the brake itself can hold at one contact
# patch, 80 kN across the four. It is deliberately ABOVE the grip budget on
# every surface, so the ground is what limits a braked track and not this
# number — which is the physical answer, because a brake holds the track
# still and the machine then slides on the ground at mu*N.
#
# It was first set to 7000, a third of the machine's weight, on the reasoning
# that a bounded force would keep load out of the arm pins. That was wrong
# twice over: the pin gap turned out to be solver work rather than brake
# force (lowering the brake made the gap WORSE), and the cap also made a
# braked track weaker at speed than the dashpot it replaced, which could
# reach the full mu*N. A tractor driving into the machine then shoved it
# 18.93 m where it had managed 7.85, and span it 140 degrees instead of 37.
const TRACK_BRAKE_N := 20000.0
# Stiffness of a braked patch's hold on the ground: 12 mm of give at a
# typical patch's full grip. Damped by the brake's own dashpot (about 1.4 of
# critical on a quarter of the undercarriage).
const BRAKE_ANCHOR_N_PER_M := 1.0e6
# How much of a contact patch's grip resists sideways slip. A rubber track
# holds better along its length than across it, which is what lets the
# machine pivot on the spot; at 1.0 it could not neutral-turn at all.
#
# DO NOT RAISE THIS TO FIX BEING PUSHED BY THE TRACTOR. It was tried at 0.55
# on exactly that reasoning — 0.18 leaves only 11.25 kN of sideways grip,
# 0.137 of the machine's own weight — and a tractor driving into the machine
# then bulldozed it 9.0 to 13.1 m instead of 7.9 to 8.0 m. Three times the
# grip, measurably worse, because a larger sideways demand takes the whole
# friction circle and crowds out the drive that was resisting. Steady pushes
# did not change at all (10 kN still moves it 43 mm either way), since they
# never approach the budget. What a tractor leaning on the machine actually
# needed was the travel brake below, not a bigger sideways budget.
const LATERAL_GRIP_FRACTION := 0.18
# Engineering assumption, NOT an OEM value.
#
# LOWERED TO 62000 AND PUT BACK, with no effect on the playable machine's
# self-lift - but NOT for the reason first recorded here. This constant does
# reach the solver (PARAM_MOTOR_MAX_IMPULSE is torque / tick rate, and Jolt
# turns it back into a torque cap). It never reached the PLAYABLE machine,
# because sandbox_excavator replaces it with torque_limit_overrides["boom"]
# = 100000. The "500 N.m still held the arm" and "motor disabled still held
# it" readings were taken through that override, and _drive_hydraulics
# rewrites the impulse every tick, so a value poked in between ticks never
# reaches a step. Measured through the override instead, a symmetric 75 kN.m
# stalls boom_plant_smoke's planted bucket with no rise; 80 kN.m stands the
# machine up 1.0 m. The playable fix is the rod-side "boom_down" cap in
# _drive_hydraulics. This lab value stays as calibrated for the trials.
const BOOM_TORQUE_LIMIT_NM := 75000.0
# Both were tried higher — 60000 and 28000 — on the theory that the arm and
# bucket were short of torque. Neither changed any measurement: the travel
# they looked to be missing came from the hinge limit being applied
# symmetrically. They stay where they were.
const STICK_TORQUE_LIMIT_NM := 45000.0
const BUCKET_TORQUE_LIMIT_NM := 35000.0
const SLEW_TORQUE_LIMIT_NM := 25000.0
# See _drive_hydraulics: a boom-down request below this is holding, not
# pressing, and the margin keeps a lowered load braked rather than dropped.
const BOOM_DOWN_REQUEST_RADS := 0.02
const BOOM_LOWERING_MARGIN := 1.15
# How far out from a stop a service starts easing off, in radians.
# A service asked for less than this is not being worked hard enough to judge
# whether it is stalling. Above it, a joint following at less than this
# fraction of its command is treated as blocked, in proportion.
const STALL_DETECT_RADS := 0.05
const STALL_FOLLOW_FRACTION := 0.5
const CUSHION_RAD := 0.22
# The speed a joint is always allowed toward its own stop, so sitting on the
# stop is possible at all. Slow enough that it cannot slam into one.
const HOLD_SPEED_RADS := 0.06
# How close to its own stop a joint stops being driven and is simply braked.
# Narrow enough that the operator cannot see the travel it gives up, wide
# enough that gravity cannot sag the joint back out of it.
const STOP_BRAKE_RAD := 0.025
# How far a lever's target may lead the angle the joint has actually reached.
const LEAD_RAD := 0.35
# What fraction of its torque a fully stalled service holds, standing in for
# the relief valve lifting rather than the pin being torn out.
const RELIEF_TORQUE_FRACTION := 0.30
# How fast the slew may change the speed it asks for. Stepped, 4.7 tonnes of
# upper reached full slew speed inside a tenth of a second with nothing to
# accelerate. The arm services were ramped the same way and it cost too much:
# full boom lift went from 2.3 s to 3.04, past the gate that exists because
# those controls had already been reported as unresponsive once. The arm is
# not where the weightlessness shows, so it stays direct.
const SLEW_ACCEL_RADS2 := 0.35
# How far the slew target may run ahead of the house it is steering.
#
# This exists because the ring is continuous now. The target advances at
# 0.50 rad/s while _control_slew caps the motor at 0.45, so a held lever
# gains on the house by 0.05 rad/s. That did not matter while the target was
# CLAMPED at half a turn - it hit the stop and the house caught up - but a
# wrapped target never stops, so on a long slew it laps the house, the error
# through wrapf flips sign, and the house stutters back and forth instead of
# coming round. Measured before this leash: 52 degrees of travel in 30
# seconds of held lever, with 887 ticks of the 3600 making no progress at
# all. Leashed, the target cannot get further than this in front, so the
# lever always asks for a turn the machine is actually able to make.
const SLEW_MAX_LEAD := 0.35
const TEST_END_S := 32.0

# Bands in _joint_angle terms, and the pose each limb is built in. Engineering
# choices for a machine of this class, not figures the model carries: the boom
# sweeps 123 degrees, the arm 105, the bucket 133.
const BOOM_BAND := Vector2(-1.047, 1.100)
# The arm's extend end was 0.0, which puts the stick COLLINEAR with the boom:
# the elbow goes over-centre and the arm reads as inverted, which is not a
# pose any excavator of this layout can reach. Rendering the sweep across the
# old band shows it plainly at the top end - boom and stick in one straight
# line, bucket 6.66 m out - while every concept render keeps a clear elbow.
#
# The extend end stops 0.52 rad short of straight now, which is about 30
# degrees of included angle at the elbow. The CURL end is untouched at -2.36:
# it is the end the trials dig on and it was never the problem, so moving it
# would have put calibrated cases at risk for nothing. That trades 135
# degrees of arm sweep for 105 and about 0.3 m of reach at full stretch.
const ARM_BAND := Vector2(-2.360, -0.520)
const BUCKET_BAND := Vector2(-1.600, 0.720)
const BOOM_REST := 0.24
# The arm sits in the MIDDLE of its band, derived rather than written down
# again so the two cannot drift apart. Built at -0.72 it sat near the extend
# end, leaving 94 degrees of crowd against 41 of extend: from the seat the
# lever felt lopsided the same way the bucket's did before it was mirrored.
# Moving the band instead would have overrun the modelled ram, which already
# strokes its full 1.793 to 2.529 m across these limits, so the pose is what
# changed. It parks the arm more folded than a real machine usually stands.
# NOT the band midpoint any more, and written out on purpose.
#
# Deriving it from the band coupled the pose every field trial trusts to a
# limit that had to move. Narrowing the extend end to stop the arm inverting
# dragged this 0.26 rad further folded, which pulls the suspended load in
# toward the machine and lengthens nothing but the leverage: lift_1000, a
# REFERENCE STALL case whose whole purpose is that 1000 kg cannot be
# lifted, started lifting it, and drag_clay_1000 lost the penalty clay is
# supposed to impose. Neither gate was wrong; the arm was simply no longer
# being posed where they were grounded.
#
# Holding it at the value the trials were calibrated against keeps every
# case on its original geometry. The cost is that the lever is no longer
# centred in its travel - 68 degrees of crowd against 38 of extend - which
# is still far from the 94 against 41 that made it feel lopsided from the
# seat in the first place.
const ARM_REST := -1.180
const BUCKET_REST := -0.24
# The pose each limb is BUILT at. The lab rigs use the constants above,
# which their field trials were measured at; the playable machine sets its
# own before _build_machine, since a shorter boom at the same angle puts
# the bucket into the ground.
var boom_rest := BOOM_REST
var arm_rest := ARM_REST
var bucket_rest := BUCKET_REST
# Effective ram area times lever per service, m3 (N.m per Pa). Empty keeps
# the hydraulic model's assumed values, which the lab trials were run on.
var cylinder_moments := {}

# The machine as built. The lab keeps the masses and pins its trials were
# measured with; sandbox_excavator sets the rigged model's before building.
var king_post_pin := KING_POST_PIN
var blade_pin := BLADE_PIN
var lower_mass := 2200.0
var upper_mass := 4710.0
var boom_mass := 650.0
var stick_mass := 400.0
var bucket_mass := 300.0
# Where the upper's mass actually sits, in its own frame. INF leaves it to
# the collision shape, which is the middle of one box.
var upper_centre_of_mass := Vector3.INF
# Each crawler's contact box: size, and the height of its centre.
var track_box := Vector3(0.45, 0.71, 2.85)
var track_box_height := 0.355
# A wedge on each end of each track, reaching this far past the box and
# rising track_end_rise_m from its bottom edge: a crawler's ends ride round
# the idler and sprocket, so a lip meets a slope and the machine climbs it,
# where the square box end met it face on and stalled. The box itself is
# untouched - a convex hull in its place, even an all but square one, sat
# the machine differently and cost the calibrated dig a fifth of its
# bucketful - and the wedges clear flat ground. 0 (the lab rigs) adds none.
var track_end_ramp_m := 0.0
var track_end_rise_m := 0.30
# The upper's collision box, and the dozer blade's reach from its pin.
var upper_box := Vector3(2.00, 0.94, 2.45)
var upper_box_centre := Vector3(0, 1.27, 0.20)
var blade_reach := 0.90
var blade_width := 2.20

var case_name := "lift_500"
var output_dir := ""
var batch := false
var upper: RigidBody3D
# Present only when fit_blade_and_offset is set; the measurement lab runs the
# bare machine so its recorded trials stay comparable.
var king_post: RigidBody3D
var dozer_blade: RigidBody3D
var fit_blade_and_offset := false
# The ground-handling cases bolt a toe onto the bucket and widen its collision
# mask so it can shove a crate about. Widening the mask also lets the bucket
# hit the machine's own limbs, which are on that layer: in the sandbox, which
# inherited the push case, the bucket jammed against the arm at +0.72 rad and
# the cylinder then ground against it, pulling the bucket pin 113 mm out of
# line with the tooth 1.1 m clear of the ground. The measurement lab still
# wants it; the sandbox does not, and keeps layer 1 so it can still push the
# loose props and the soil.
var fit_ground_handling_toe := true
var slew_joint: HingeJoint3D
# The slew speed actually being asked for, ramped toward what the controller
# wants so the house has to be spun up rather than snapping to speed.
var slew_command_rads := 0.0
var data_file: FileAccess
var sample_elapsed := 0.0
var peak_tilt_deg := 0.0
var peak_load_lift_m := 0.0
var peak_load_drop_m := 0.0
var max_travel_m := 0.0
var start_base_z := 0.0
var object_start_position := Vector3.ZERO
var object_position_captured := false
var object_displacement_m := 0.0
var object_roll_deg := 0.0
var hold_height := 0.0
var hold_drift_m := 0.0
var settled_height := 0.0
var max_slew_deg := 0.0
var ground_contact_count := 0
# How far the most lifted track patch stands above the least lifted one, in
# metres: the machine rocking up off one end or side. The playable boom-down
# governor in _drive_hydraulics reads it.
var track_lift_m := 0.0
# Over this much lift a boom pressing down eases to holding its own weight,
# fully by BOOM_LIFT_FULL_M.
const BOOM_LIFT_START_M := 0.05
const BOOM_LIFT_FULL_M := 0.12
var tip_detected := false
var completed := false
var sample_at_10 := false
var initial_payload_mass := 500.0
var payload_override_kg := 0.0
var max_base_yaw_deg := 0.0
var last_track_left_force_n := 0.0
var last_track_right_force_n := 0.0
var last_track_lateral_force_n := 0.0
var last_track_slip_mps := Vector2.ZERO
var last_track_command_mps := Vector2.ZERO
var ground_model: Node = null
var soil_contact_count := 0
# The world-space sum of every patch force applied this tick. Needed to do a
# force balance against the machine’s momentum change: the sideways and
# longitudinal totals alone cannot be compared with dp/dt.
var last_track_force_world := Vector3.ZERO
# True while a hydraulic service is being worked. The travel brake releases
# then: a brake that stays on while the arm drags removes the creep the
# clay-versus-hardpack field cases measure. Read from the TARGETS moving,
# never from the servo output — reading the servo let the machine defeat its
# own brake, because being shoved swings the arm and the servos answer.
var working_hydraulics := false
# The playable machine keeps its travel brakes on while the house is being
# slewed, whatever the arm is doing. See the braked test in _drive_tracks.
var slew_holds_brakes := false
# The playable machine's braked tracks hold like friction, anchored where
# they stopped. See brake_anchor in _drive_tracks.
var brake_anchors := false
# Per braked patch: [world point it is held to, physics frame last used].
var brake_anchor := {}
var last_service_targets: Dictionary = {}
var start_base_xz := Vector2.ZERO
var max_base_planar_displacement_m := 0.0
var surface_profile: Dictionary = {}
var last_soil_drag_n := 0.0
var peak_soil_drag_n := 0.0
var hydraulic_state: Dictionary = {}
var minimum_flow_scale := 1.0
var peak_hydraulic_pressure_mpa := 0.0
var peak_hydraulic_power_kw := 0.0
# Playable-machine override for the simulated pressure relief behaviour. The
# lab scenarios retain RELIEF_TORQUE_FRACTION so their existing measurements
# stay comparable.
var stalled_torque_fraction_override := -1.0
var torque_limit_overrides: Dictionary = {}

func _ready() -> void:
    # Allow the yard to launch a specific physically simulated work case.
    # Command-line test cases take precedence for the automated CI runner.
    if get_tree().has_meta("landworks_work_scenario"):
        var selected_case := str(get_tree().get_meta("landworks_work_scenario"))
        if LOADS.has(selected_case):
            case_name = selected_case
    for arg in OS.get_cmdline_user_args():
        if arg.begins_with("--scenario="):
            case_name = arg.trim_prefix("--scenario=")
        elif arg.begins_with("--output-dir="):
            output_dir = arg.trim_prefix("--output-dir=")
        elif arg == "--batch":
            batch = true
        elif arg.begins_with("--payload-kg="):
            payload_override_kg = float(arg.trim_prefix("--payload-kg="))
    if not LOADS.has(case_name):
        push_error("Unknown excavator scenario: " + case_name)
        get_tree().quit(3)
        return
    initial_payload_mass = float(LOADS[case_name])
    # Sweeping the payload on a scenario that is otherwise unchanged, so the
    # mass at which this machine stops being able to lift can be MEASURED
    # rather than asserted. Without the flag nothing about any gated case
    # differs by a single byte.
    if payload_override_kg > 0.0:
        initial_payload_mass = payload_override_kg
    surface_profile = SOIL.profile("soft_clay" if case_name.ends_with("_clay_1000") or
        case_name == "push_clay_1500" else "hardpack")
    if output_dir != "":
        DirAccess.make_dir_recursive_absolute(output_dir)
    super._ready()
    start_base_z = undercarriage.global_position.z
    start_base_xz = Vector2(undercarriage.global_position.x, undercarriage.global_position.z)
    settled_height = test_mass.global_position.y
    data_file = FileAccess.open(_out("excavator_" + case_name + "_samples.csv"), FileAccess.WRITE)
    if data_file == null:
        push_error("Cannot create excavator work-test CSV")
        get_tree().quit(4)
        return
    data_file.store_csv_line(PackedStringArray(["time_s", "case", "phase", "payload_kg",
        "payload_y_m", "load_lift_m", "base_z_m", "base_speed_kmh", "chassis_tilt_deg",
        "slew_deg", "boom_deg", "stick_deg", "bucket_deg", "ground_contacts", "base_yaw_deg", "left_track_force_n",
        "right_track_force_n", "base_planar_displacement_m",
        "object_displacement_m", "object_roll_deg",
        "soil_drag_n", "hydraulic_flow_lpm", "hydraulic_pressure_mpa", "hydraulic_flow_scale"]))

func _out(filename: String) -> String:
    return "user://" + filename if output_dir == "" else output_dir.path_join(filename)

func _motor_impulse(max_torque_nm: float) -> float:
    return max_torque_nm / float(Engine.physics_ticks_per_second)

func _make_ground_tracks() -> void:
    undercarriage = RigidBody3D.new()
    undercarriage.name = "KX080_Lower_%dkg_Unfrozen" % int(lower_mass)
    undercarriage.mass = lower_mass
    undercarriage.can_sleep = false
    undercarriage.continuous_cd = true
    undercarriage.linear_damp = 0.05
    undercarriage.angular_damp = 0.20
    undercarriage.collision_layer = 2
    undercarriage.collision_mask = 1
    add_child(undercarriage)
    var mat := PhysicsMaterial.new()
    # These are passive box-track proxies, not powered linked tracks. A high
    # static friction coefficient arrests the rigid body before contact drive
    # forces can act; drive traction is separately force-limited per side.
    mat.friction = 0.015
    mat.rough = false
    undercarriage.physics_material_override = mat
    # Wide, real rigid-body track contact area rather than a frozen chassis.
    # Measured from the rigged model: 450 mm shoes on a 1.75 m gauge, 2.85 m
    # crawler length, belt riding 355 mm about the roller centre line.
    for x in [-TRACK_GAUGE_HALF, TRACK_GAUGE_HALF]:
        var shape := BoxShape3D.new()
        shape.size = track_box
        if track_end_ramp_m > 0.0:
            var hx := track_box.x * 0.5
            var hy := track_box.y * 0.5
            var hz := track_box.z * 0.5
            for end in [-1.0, 1.0]:
                var wedge := ConvexPolygonShape3D.new()
                var points := PackedVector3Array()
                for sx in [-hx, hx]:
                    # Starts 15 mm up the box's end so it never takes the
                    # machine's weight on the flat.
                    points.append(Vector3(sx, -hy + 0.015, end * (hz - 0.05)))
                    points.append(Vector3(sx, -hy + track_end_rise_m, end * (hz + track_end_ramp_m)))
                    points.append(Vector3(sx, -hy + track_end_rise_m, end * (hz - 0.05)))
                wedge.points = points
                var w := CollisionShape3D.new()
                w.shape = wedge
                w.position = Vector3(x, track_box_height, 0.0)
                undercarriage.add_child(w)
        var c := CollisionShape3D.new()
        c.shape = shape
        c.position = Vector3(x, track_box_height, 0.0)
        undercarriage.add_child(c)
        M.block(undercarriage, shape.size, c.position, Color("#222a2c"))
    M.block(undercarriage, Vector3(1.50, 0.28, 2.09), Vector3(0, 0.60, 0.03), Color("#43484b"))

func _boom_base_pin() -> Vector3:
    # The laboratory retains its original measured test geometry. The
    # playable sandbox can provide a model-specific pin position.
    return Vector3(0.48,2.12,-0.66)

func _build_machine() -> void:
    _make_ground_tracks()
    upper = RigidBody3D.new()
    upper.name = "KX080_UpperCounterweight_%dkg" % int(upper_mass)
    upper.mass = upper_mass
    if upper_centre_of_mass != Vector3.INF:
        upper.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
        upper.center_of_mass = upper_centre_of_mass
    upper.can_sleep = false
    upper.continuous_cd = true
    upper.linear_damp = 0.07
    upper.angular_damp = 0.12
    upper.collision_layer = 2
    upper.collision_mask = 1
    add_child(upper)
    var c := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    # Sized to the modelled upper structure and dropped onto the measured
    # 0.80 m swing bearing (the old proxy sat on a 0.97 m plane).
    shape.size = upper_box
    c.shape = shape
    c.position = upper_box_centre
    upper.add_child(c)
    M.block(upper, shape.size, c.position, Color("#e77c17"))
    M.block(upper, Vector3(0.90, 1.20, 1.0), Vector3(-0.43, 2.05, -0.28), Color("#333d40"))
    M.block(upper, Vector3(1.69, 0.38, 0.73), Vector3(0, 1.35, 1.11), Color("#bf6816"))
    _make_hinge("slew", undercarriage, upper, Vector3(0, SWING_BEARING_HEIGHT, 0),
        Vector3.UP, -PI, PI, _motor_impulse(SLEW_TORQUE_LIMIT_NM))
    slew_joint = hinges["slew"]["joint"]
    slew_joint.set_flag(HingeJoint3D.FLAG_USE_LIMIT, false)
    var boom_pin := _boom_base_pin()
    # The rigged machine carries the boom on a king post and a dozer blade on
    # the car body. The measurement lab leaves both off so the thirteen field
    # trials keep comparing the same mass and the same ground contact.
    var boom_parent: RigidBody3D = upper
    if fit_blade_and_offset:
        king_post = _make_box("KingPost_180kg", 180.0, king_post_pin, 0.0,
            0.34, 0.76, 0.52, Color("#d9700f"))
        _make_hinge("offset", upper, king_post, king_post_pin, Vector3.UP,
            -1.047, 1.222, _motor_impulse(OFFSET_TORQUE_LIMIT_NM))
        boom_parent = king_post
        dozer_blade = _make_box("DozerBlade_320kg", 320.0, blade_pin, 0.0,
            blade_reach, 0.46, blade_width, Color("#e77717"))
        dozer_blade.collision_mask = 3
        _make_hinge("blade", undercarriage, dozer_blade, blade_pin, Vector3.RIGHT,
            -0.314, 0.314, _motor_impulse(BLADE_TORQUE_LIMIT_NM))
    # Each limb is built at its own rest angle, and those are cumulative: a
    # body's rotation is its parent's plus its own joint angle.
    boom = _make_box("Boom_%dkg" % int(boom_mass), boom_mass, boom_pin, boom_rest,
        boom_length, 0.46, 0.46, Color("#f08820"))
    var stick_pin: Vector3 = boom.to_global(Vector3(0, 0, -boom_length))
    stick = _make_box("Stick_%dkg" % int(stick_mass), stick_mass, stick_pin,
        boom_rest + arm_rest, stick_length, 0.34, 0.34, Color("#e97a17"))
    var bucket_pin: Vector3 = stick.to_global(Vector3(0, 0, -stick_length))
    bucket = _make_box("Bucket_%dkg" % int(bucket_mass), bucket_mass, bucket_pin,
        boom_rest + arm_rest + bucket_rest,
        bucket_length, 0.44, bucket_width, Color("#42494a"))
    # A quick hitch between the arm and the tool puts the tool further out:
    # the bucket body (the tool, hitch and all) is built so that its pin -
    # bucket_hinge_local in its own frame - sits on the arm's end, and the
    # hinge goes there. Zero for the lab rigs, which have no hitch.
    bucket.global_position = bucket_pin - bucket.global_basis * bucket_hinge_local
    _make_hinge("boom", boom_parent, boom, boom_pin, Vector3.RIGHT,
        BOOM_BAND.x, BOOM_BAND.y, _motor_impulse(BOOM_TORQUE_LIMIT_NM))
    _make_hinge("stick", boom, stick, stick_pin, Vector3.RIGHT,
        ARM_BAND.x, ARM_BAND.y, _motor_impulse(STICK_TORQUE_LIMIT_NM))
    # Curl is the NEGATIVE direction here, measured at the bucket pin: from
    # rest the angle between the tooth and the arm closes from 132 to 83
    # degrees going down, and opens going up. The band was the wrong way
    # round about rest, giving 125 degrees of dump and 55 of curl, which is
    # the reverse of any bucket. Mirrored, so curl has the long half. The
    # modelled ram is no help in sizing this one: its two pins ride the same
    # bound part, so its length never changes across the whole band.
    # The curl stop is where the cylinder can actually hold it, not where the
    # geometry would allow: asked for -2.43 it stalled at -1.50 and the motor
    # ground against the 0.93 rad it could not reach, dragging the pin 104 mm
    # out of line. At -1.60 it settles around -1.10, closing the bucket from
    # 135 degrees between tooth and arm to 60, and the pin stays in line.
    _make_hinge("bucket", stick, bucket, bucket_pin, Vector3.RIGHT,
        BUCKET_BAND.x, BUCKET_BAND.y, _motor_impulse(BUCKET_TORQUE_LIMIT_NM))
    # Hold each service where it was built, so nothing moves before the
    # operator asks. The parent class's defaults describe its own lab geometry.
    target_angles["boom"] = boom_rest
    target_angles["stick"] = arm_rest
    target_angles["bucket"] = bucket_rest
    var hook: Vector3 = bucket.to_global(bucket_tip)
    var is_free_object := fit_ground_handling_toe and (
        case_name.begins_with("push_") or case_name.begins_with("roll_"))
    if is_free_object:
        # Real collision toe attached to the rigid bucket; contacts originate
        # in Jolt and the load never receives scripted movement.
        bucket.collision_mask = 3
        var toe := CollisionShape3D.new()
        toe.name = "GroundHandlingToe"
        var toe_shape := BoxShape3D.new()
        toe_shape.size = Vector3(1.20, 0.94, 0.40)
        toe.shape = toe_shape
        toe.position = bucket.to_local(Vector3(0.48, 0.66, -6.18))
        bucket.add_child(toe)
        M.block(bucket, toe_shape.size, toe.position, Color("#444a4d"))
    test_mass = RigidBody3D.new()
    test_mass.name = "Suspended_Test_Load"
    test_mass.mass = initial_payload_mass
    test_mass.can_sleep = false
    test_mass.continuous_cd = true
    test_mass.collision_layer = 2
    test_mass.collision_mask = 1
    add_child(test_mass)
    test_mass.global_position = hook + Vector3.DOWN * 0.52
    var load_col := CollisionShape3D.new()
    test_mass.add_child(load_col)
    if case_name == "roll_1000":
        # Free 1000 kg cylindrical drum oriented across the machine.
        var drum := CylinderShape3D.new()
        drum.radius = 0.62
        drum.height = 1.25
        load_col.shape = drum
        load_col.rotation.z = PI * 0.5
        test_mass.global_position = Vector3(0.48, 0.63, -7.10)
        var drum_mesh := CylinderMesh.new()
        drum_mesh.top_radius = 0.62
        drum_mesh.bottom_radius = 0.62
        drum_mesh.height = 1.25
        var visible_drum := MeshInstance3D.new()
        visible_drum.mesh = drum_mesh
        visible_drum.rotation.z = PI * 0.5
        var drum_mat := StandardMaterial3D.new()
        drum_mat.albedo_color = Color("#626f74")
        visible_drum.material_override = drum_mat
        test_mass.add_child(visible_drum)
    elif case_name.begins_with("push_"):
        var crate := BoxShape3D.new()
        crate.size = Vector3(1.18, 1.26, 1.0)
        load_col.shape = crate
        test_mass.global_position = Vector3(0.48, 0.64, -7.10)
        M.block(test_mass, crate.size, Vector3.ZERO, Color("#a58e71"))
    else:
        var load_shape := BoxShape3D.new()
        load_shape.size = Vector3(0.78, 0.56, 0.78)
        load_col.shape = load_shape
        M.block(test_mass, load_shape.size, Vector3.ZERO, Color("#b0a892"))
    if case_name in GROUND_HANDLING_CASES:
        var surface := PhysicsMaterial.new()
        surface.friction = 0.75 if case_name == "roll_1000" else float(surface_profile["object_mu"])
        surface.rough = false
        test_mass.physics_material_override = surface
        test_mass.linear_damp = 0.03
        test_mass.angular_damp = 0.08 if case_name == "roll_1000" else 0.18
    if is_free_object:
        # Free object collides with the bucket toe and ground, no hidden motor.
        test_mass.collision_mask = 3
    else:
        var load_pin := PinJoint3D.new()
        load_pin.name = "PhysicallyAttachedLoad"
        add_child(load_pin)
        load_pin.global_position = hook
        load_pin.node_a = load_pin.get_path_to(bucket)
        load_pin.node_b = load_pin.get_path_to(test_mass)
        load_pin.exclude_nodes_from_collision = true

func _relative_slew_rad() -> float:
    var rel: Basis = undercarriage.global_transform.basis.inverse() * upper.global_transform.basis
    return atan2(rel.z.x, rel.z.z)

func _control_slew(target_rad: float) -> void:
    var error := wrapf(target_rad - _relative_slew_rad(), -PI, PI)
    var rel_ang_vel: float = (upper.angular_velocity - undercarriage.angular_velocity).dot(Vector3.UP)
    # The Jolt hinge-motor sign is opposite to the measured yaw sign here.
    # Without this inversion the carriage spins uncommanded toward 180 degrees.
    # Ramped like the arm services: 4.7 tonnes of upper was reaching full slew
    # speed in under a tenth of a second, which is what slewing too easily was.
    var wanted := -clampf(2.0 * error - 0.65 * rel_ang_vel, -0.45, 0.45)
    var step := SLEW_ACCEL_RADS2 / float(Engine.physics_ticks_per_second)
    slew_command_rads += clampf(wanted - slew_command_rads, -step, step)
    slew_joint.set_param(HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY, slew_command_rads)

func _drive_tracks(target_left: float, target_right: float) -> void:
    # Track contact-force approximation: two longitudinal contact patches per
    # side, with independent tangential (drive) and lateral (skid) response.
    # The collision shapes retain obstacle contact but must NOT carry strong
    # isotropic friction: that would lock neutral turns and double-count grip.
    var basis: Basis = undercarriage.global_transform.basis
    var forward: Vector3 = -basis.z.normalized()
    var right: Vector3 = basis.x.normalized()
    ground_contact_count = 0
    var patch_low := INF
    var patch_high := -INF
    last_track_left_force_n = 0.0
    last_track_right_force_n = 0.0
    last_track_lateral_force_n = 0.0
    last_track_slip_mps = Vector2.ZERO
    last_track_command_mps = Vector2(target_left, target_right)
    soil_contact_count = 0
    last_track_force_world = Vector3.ZERO
    var track_speed_commands := [target_left, target_right]
    for index in range(2):
        var side := -1.0 if index == 0 else 1.0
        var requested: float = track_speed_commands[index]
        # Each patch keeps what it is standing on, so the force it applies can
        # be answered on whatever that is — Newton's third law, which a
        # ray-cast contact does not get for free.
        var contact_positions: Array[Vector3] = []
        var contact_supports: Array = []
        var contact_points: Array[Vector3] = []
        for z in [-1.08, 1.08]:
            var local := Vector3(0.86 * side, 0.23, z)
            var ray_origin: Vector3 = undercarriage.to_global(local)
            var query := PhysicsRayQueryParameters3D.create(
                ray_origin, ray_origin + Vector3.DOWN * 0.60)
            query.exclude = [undercarriage.get_rid()]
            var hit := get_world_3d().direct_space_state.intersect_ray(query)
            # Measured to the ground only: a ray that lands on a moving body
            # (the dozer blade, the bucket, a block) says nothing about the
            # machine rocking, and counting one read 0.18 m of "lift" on a
            # machine standing still.
            if hit.is_empty() or not (hit["collider"] is RigidBody3D):
                var drop := 0.60 if hit.is_empty() else ray_origin.y - float(Vector3(hit["position"]).y)
                patch_low = minf(patch_low, drop)
                patch_high = maxf(patch_high, drop)
            if not hit.is_empty():
                contact_positions.append(local)
                contact_supports.append(hit["collider"])
                contact_points.append(Vector3(hit["position"]))
                if ground_model != null and is_instance_valid(ground_model):
                    var soil_collider := ground_model.get_node_or_null("MutableSoilCollider")
                    if hit["collider"] == soil_collider:
                        soil_contact_count += 1
        var contacts := contact_positions.size()
        ground_contact_count += contacts
        # Called after each side; after the second it has all four patches.
        _patch_lift_done(patch_low, patch_high)
        if contacts == 0:
            continue
        # Normal-load estimate is split over the side's two test contacts.
        # No suspension compliance yet: limits are intentionally approximate.
        # A grounded load contributes resistance but not track normal force.
        # Only a load that has actually cleared the ground transfers its
        # approximate weight into the crawler contact budget.
        #
        # SHARING THIS BY WHERE THE WEIGHT ACTUALLY SITS WAS TRIED AND
        # REVERTED. The tractor takes its normal force from what its
        # suspension is carrying, and doing the same here — summing the
        # bodies' real centres of mass and sharing the weight over the four
        # patches by the standard bilinear distribution — does work: swinging
        # the house 90 degrees moved the load to 64/36 across the tracks,
        # which a flat quarter can never show. It also broke the same two
        # field gates that every other change to this budget has broken.
        # lift_pivot_500 walked 1.72 m against its 0.9 m limit, because a
        # lifted load shifts the centre of mass and one side loses grip, and
        # drag_clay_1000 lost its contrast with hardpack. Holding the total
        # to the calibrated 8170 kg rather than the measured 8760 recovered
        # the clay case (ratio 0.81) but not the pivot. Sharing against the
        # real tipping footprint, 1.10 x 1.425, rather than the patch
        # spacing, made clay worse again at 1.26 and left the pivot at
        # 1.61 m. The distribution is right in principle; these gates are
        # calibrated around a flat quarter and will not accept it. Do not
        # weaken them to get it in — re-ground the pivot and clay cases
        # first, then this can land.
        #
        # Worth knowing before retrying: the boom's pose barely moves the
        # centre of mass at all, about 1 percent, because the 4710 kg house
        # dominates. It is slew, slope and a lifted track that matter.
        var carried_mass_kg := 0.0
        if not (case_name in GROUND_HANDLING_CASES) and peak_load_lift_m > 0.50:
            carried_mass_kg = initial_payload_mass
        var side_normal_n := (TRACK_MACHINE_MASS_KG + carried_mass_kg) * 9.81 * 0.5
        for patch in range(contact_positions.size()):
            var local: Vector3 = contact_positions[patch]
            var patch_mu := float(surface_profile["track_mu"])
            if ground_model != null and is_instance_valid(ground_model) \
                    and ground_model.has_method("track_grip_factor") \
                    and contact_supports[patch] == ground_model.get_node_or_null("MutableSoilCollider"):
                patch_mu *= float(ground_model.call("track_grip_factor",
                    contact_points[patch]))
            # The side's weight is shared by the patches actually touching.
            # With the front lifted on the boom the rear patch carries all
            # of it, and halving its grip anyway left the machine balanced on
            # two patches with a quarter of its traction.
            var per_patch_mu_n := patch_mu * side_normal_n / float(contacts)
            var arm: Vector3 = basis * local
            var point_velocity: Vector3 = undercarriage.linear_velocity + undercarriage.angular_velocity.cross(arm)
            var longitudinal_mps := point_velocity.dot(forward)
            var lateral_mps := point_velocity.dot(right)
            # ALONG the track this is a dashpot, not friction: it resists a
            # fast slide and almost nothing slow, so any steady force at all
            # slides the machine at a steady speed. 10 kN leaning on it moves
            # it 0.538 m in five seconds where the same force SIDEWAYS moves
            # it 0.044 m, because only the sideways direction was given the
            # standing-friction treatment — the gate that proved that fix
            # pushed along basis.x alone, so the direction a tractor actually
            # shoves from was never measured.
            #
            # A dashpot is still what a DRIVEN track gets, which is right: a
            # track under power develops tractive force along its slip curve.
            # What was missing is the brake below, for a track that is not
            # being driven. Replacing this gain outright with a one-tick
            # arrest was tried four ways first, and every one of them broke a
            # field-trial gate that was green and that encodes real physics —
            # recorded so they are not tried again:
            #
            #  - whole-machine mass share: 980 kN per m/s against a 2200 kg
            #    undercarriage, 3.7x what cancels its velocity in a tick, so
            #    it overshot and the machine juddered — commanded to drive it
            #    managed 0.47 m in five seconds.
            #  - undercarriage mass share: holds to 0.142 m, but the saturated
            #    demand takes the patch's whole friction circle and the rescale
            #    below leaves nothing for the sideways scrub that stops a
            #    neutral turn translating. lift_pivot_500 drifted past 0.9 m.
            #  - only when the track is not commanded: pivot recovered, but on
            #    clay the small grip budget was then used in full from the
            #    first tick where the slip curve had used part of it, so the
            #    machine stopped creeping while dragging and the load went
            #    3.375 m on clay against 3.060 m on hardpack — further on the
            #    worse surface, because creep shortens the stroke. Clay was
            #    1.980 m. Adding a 0.10 m/s breakaway did not help: the creep
            #    that the contrast depends on is below it.
            #  - only when no service is being worked: the push holds at
            #    0.145 m and every field trial passes, but playable_dig_regression
            #    fails with 49.6 mm of pin gap at the curl against a 40 mm
            #    limit — holding the chassis firm puts the load the chassis
            #    used to give way under through the stick and bucket pins
            #    instead. That is the attempt below, with the force CAPPED at
            #    a brake figure rather than demanding a full arrest, so the
            #    pins see a bounded load.
            #
            # The clay/hardpack contrast in drag_clay_1000 comes from the
            # machine creeping, so a brake that is on while the arm is working
            # removes the contrast. This one releases while a service is
            # worked, which is why the clay cases survive.
            #
            # What this models: a tracked machine's travel motors are
            # spring-applied and hydraulically released. Parked, the tracks
            # are BRAKED — that is why a parked excavator is not shoved about,
            # and why the reaction of a swinging house turns the house and not
            # the chassis. There was no brake here at all, only "commanded
            # zero speed" through a soft dashpot, which is why 10 kN slid it
            # 0.55 m and a 70 degree swing span the chassis 14 degrees.
            var patch_mass: float = undercarriage.mass / float(contacts * 2)
            var slip: float = requested - longitudinal_mps
            # A runaway arrest was added here and taken back out. The idea was
            # that motion well past the commanded speed should be stopped by
            # the ground whatever the levers are doing, since grip does not
            # switch off because a cylinder is moving. Measured, it changes
            # nothing: a 9 kN.s shove peaks at 1.77 m/s, and the slip-curve
            # dashpot below already demands 36 kN per m/s - far past the grip
            # budget - so a fast slide is arrested by the drive term with or
            # without it. The machine slid 0.15 m either way, and sideways
            # 0.02 m either way. track_runaway_smoke holds those numbers.
            #
            # The weakness this model really has is at LOW slip, where the
            # dashpot is soft on purpose: that is the creep the clay/hardpack
            # contrast is measured from. A threshold above it cannot reach it,
            # and one below it would destroy the contrast. Do not add one.
            # Up on its rear patches (front lifted on the boom), the travel
            # brakes hold whatever the arm is doing. Releasing them while a
            # service moved is what the clay creep gates are calibrated on,
            # and it is right on four patches; on one patch a side it let a
            # slew spin the whole machine about the bucket - measured 170
            # degrees and 7.5 m at 3.8 m/s with the front up.
            var standing_on_rear: bool = contacts < 2
            # The "stop it in one tick" demands below are sized on the whole
            # machine's mass. Pivoting on two patches about a planted bucket,
            # far less mass sits behind each patch, so a one-tick arrest
            # overshoots every tick and rings up into a spin - the slide
            # "like on ice". Arrested over a few ticks instead.
            var rear_gain: float = 0.3 if standing_on_rear else 1.0
            # A slew's reaction lands on the undercarriage, and with the bucket
            # bearing on the ground the house cannot turn in the world, so the
            # whole 25 kN.m goes into turning the tracks. Released, their soft
            # slip curve let it: 22 degrees of track yaw from a slew with the
            # boom held down. Real travel brakes are not released by the slew,
            # so the playable machine holds them while it turns. The field
            # trials keep the calibrated release.
            var slewing: bool = slew_holds_brakes and absf(slew_command_rads) > 0.01
            var braked: bool = absf(requested) < 0.02 and (not working_hydraulics or standing_on_rear or slewing)
            # A brake is not a dashpot. Asked only for the force that cancels
            # this tick's slip, a locked track gave way at a steady crawl under
            # any steady load: a slew's 25 kN.m, reacted by a bucket on the
            # ground, turned it 7-10 degrees though four locked patches can
            # hold some 40 kN.m. Standing friction holds with no slip at all
            # until the grip is used up, so each braked patch is held to the
            # spot where it stopped, and only slides (dragging that spot
            # along) once the hold would need more than its grip.
            var anchor_key := Vector2i(index, int(signf(local.z)))
            var anchor_f := 0.0
            var anchor_r := 0.0
            var here: Vector3 = undercarriage.to_global(local)
            var frame := Engine.get_physics_frames()
            if braked and brake_anchors:
                var held: Array = brake_anchor.get(anchor_key, [here, frame])
                if int(held[1]) < frame - 1:
                    held = [here, frame]
                var off: Vector3 = here - Vector3(held[0])
                anchor_f = -off.dot(forward) * BRAKE_ANCHOR_N_PER_M * rear_gain
                anchor_r = -off.dot(right) * BRAKE_ANCHOR_N_PER_M * rear_gain
                brake_anchor[anchor_key] = [held[0], frame]
            else:
                brake_anchor.erase(anchor_key)
            var drive_n: float
            if braked:
                # A locked track standing alone holds to its grip, not to the
                # brake figure: on the rear patches the 20 kN cap saturated on
                # both sides while a slew yawed the machine at 1.7 rad/s.
                var brake_cap: float = per_patch_mu_n if standing_on_rear else TRACK_BRAKE_N
                drive_n = clampf(slip * patch_mass * float(
                    Engine.physics_ticks_per_second) * rear_gain + anchor_f,
                    -maxf(brake_cap, TRACK_BRAKE_N), maxf(brake_cap, TRACK_BRAKE_N))
                drive_n = clampf(drive_n, -per_patch_mu_n, per_patch_mu_n)
            else:
                drive_n = clampf(
                    slip * TRACK_SPEED_FEEDBACK_N_PER_MPS / float(contacts),
                    -per_patch_mu_n, per_patch_mu_n)
            # Sideways sliding of a rubber track is resisted, but not welded
            # to the ground. The front/rear patch arms create realistic
            # turning scrub and help damp yaw oscillations.
            #
            # This used to be purely viscous — 1900 N per m/s — which resists
            # a fast slide and almost nothing slow. A tractor leaning on the
            # machine at walking pace therefore pushed 8.8 tonnes around at
            # will. Ask instead for the force that would arrest the slip
            # inside one tick, the way standing friction does, and let the
            # grip budget below be what limits it.
            # Capped at a fraction of the patch's grip, because a track grips
            # less sideways than along its length — which is exactly how a
            # tracked machine pivots on the spot. Demanding a full arrest took
            # the whole friction circle sideways and left nothing to drive
            # with, and the machine could no longer neutral-turn at all.
            var arrest_n: float = lateral_mps * (TRACK_MACHINE_MASS_KG
                / float(contacts * 2)) * float(Engine.physics_ticks_per_second) * rear_gain
            # A braked track standing alone is not pivoting, so the whole of
            # its grip resists sliding sideways. The reduced fraction is
            # what lets a machine on four patches neutral-turn.
            var lateral_budget := per_patch_mu_n * (1.0 if (braked and standing_on_rear) else LATERAL_GRIP_FRACTION)
            var lateral_n := clampf(-maxf(absf(arrest_n),
                absf(lateral_mps) * TRACK_LATERAL_SKID_N_PER_MPS) * signf(lateral_mps)
                + anchor_r, -lateral_budget, lateral_budget)
            var combined := Vector2(drive_n, lateral_n)
            if combined.length() > per_patch_mu_n:
                combined *= per_patch_mu_n / combined.length()
            # Past its grip the patch slides: its anchor is dragged to where
            # the hold it can give no longer pulls it further.
            if brake_anchor.has(anchor_key):
                var long_cap: float = minf(maxf(per_patch_mu_n if standing_on_rear else TRACK_BRAKE_N,
                    TRACK_BRAKE_N), per_patch_mu_n)
                var stiff: float = BRAKE_ANCHOR_N_PER_M * rear_gain
                var held_at: Vector3 = brake_anchor[anchor_key][0]
                var off: Vector3 = here - held_at
                var off_f := clampf(off.dot(forward), -long_cap / stiff, long_cap / stiff)
                var off_r := clampf(off.dot(right), -lateral_budget / stiff, lateral_budget / stiff)
                brake_anchor[anchor_key] = [here - forward * off_f - right * off_r, frame]
            var patch_force: Vector3 = forward * combined.x + right * combined.y
            undercarriage.apply_force(patch_force, arm)
            last_track_force_world += patch_force
            # Whatever the track is gripping against is pushed back. Static
            # ground does not care; a machine or trailer under the track does.
            var support = contact_supports[patch]
            if support is RigidBody3D:
                var body: RigidBody3D = support
                # A sleeping body ignores applied force, so a track standing
                # on one would take grip from it and give nothing back - the
                # reaction would simply vanish. Blocks sleep once they settle,
                # and a wall is mostly asleep.
                if body.sleeping and patch_force.length() > 200.0:
                    body.sleeping = false
                body.apply_force(-patch_force,
                    contact_points[patch] - body.global_position)
            # Sideways grip and the slip it is answering, totalled over every
            # patch. Reported because the longitudinal figures alone cannot
            # tell you whether a machine being shoved off line is short of
            # grip or short of contact, and that was guessed at twice.
            last_track_lateral_force_n += combined.y
            last_track_slip_mps = Vector2(
                last_track_slip_mps.x + longitudinal_mps / float(contacts * 2),
                last_track_slip_mps.y + lateral_mps / float(contacts * 2))
            if index == 0:
                last_track_left_force_n += combined.x
            else:
                last_track_right_force_n += combined.x

# The bucket pin in the world: the bucket body's origin, unless a quick hitch
# puts the tool further out than the pin.
func bucket_pin_world() -> Vector3:
    return bucket.to_global(bucket_hinge_local)

func _desired_joint_velocity(id: String) -> float:
    var h: Dictionary = hinges[id]
    var a: RigidBody3D = h["a"]
    var b: RigidBody3D = h["b"]
    var axis_world: Vector3 = a.global_transform.basis * Vector3.RIGHT
    var measured := _joint_angle(id)
    var error := wrapf(float(target_angles[id]) - measured, -PI, PI)
    # Damp on the rate of change of the SAME angle the error is measured in.
    # Taking it from the bodies' angular velocity about the pin axis gave a
    # term whose sign did not follow this angle's convention, so it added to
    # the error instead of opposing it: the boom both hunted at rest and
    # stalled short of its target with the motor commanding the wrong way.
    # Smoothed over about four ticks. A single tick's difference at 120 Hz
    # multiplies solver noise by 120, and once the arm cylinders were given
    # enough torque to hold their band the damping term rode that noise: the
    # boom buzzed at rest, reversing direction on all but one of 600 samples
    # instead of settling. The lag this adds is small enough that full lift
    # still arrives inside the 3 s the feel regression allows.
    var raw_rate := (measured - float(h.get("last_angle", measured))) * float(
        Engine.physics_ticks_per_second)
    var rate: float = lerpf(float(h.get("rate", raw_rate)), raw_rate, 0.25)
    h["rate"] = rate
    h["last_angle"] = measured
    # Hold still once the link is there. A velocity-mode motor commanded to
    # zero brakes the joint, which is what holding a boom out needs; without
    # the deadband the longer, heavier arm hunts about its target and the
    # boom visibly bounces with no operator input.
    if absf(error) < 0.006 and absf(rate) < 0.10:
        return 0.0
    var wanted := clampf(3.4 * error - 1.10 * rate,
        -float(h["max_speed"]), float(h["max_speed"]))
    # Cushion the last of the stroke, the way a real cylinder does. A
    # velocity-mode motor otherwise reaches a hard stop at full speed, and that
    # impact is what pulled the pins apart once the bands were widened and the
    # damping term smoothed: 136 mm at the bucket against a 40 mm limit.
    var band := joint_limits(id)
    var head_room: float = (band.y - measured) if wanted > 0.0 else (measured - band.x)
    # Cushion the last of the stroke by CAPPING the speed toward the stop,
    # not by scaling the whole command down.
    #
    # Scaling it drove the command to zero at the band edge, so the joint sagged
    # out of the stop under gravity, the cushion reopened, the motor drove it
    # back in and it zeroed again: held up, the boom chattered +/-0.035 rad at
    # about 2 Hz for as long as the lever was held, and never settled. That is
    # what "the boom up lift is unpredictable" was. The floor is what makes it
    # work: a joint already at its stop must still be allowed the small
    # velocity that holds it there, after which the deadband above brakes it.
    # Sitting on the stop, BRAKE rather than keep driving into it. A velocity
    # motor commanded to zero holds the joint, which is what a cylinder on its
    # end stop does; the speed floor alone only made the sag-and-re-drive
    # cycle smaller (+/-0.035 rad became +/-0.006, still 2 Hz), because the
    # error at the stop never falls inside the settling deadband above.
    if head_room < STOP_BRAKE_RAD:
        return 0.0
    var speed_cap: float = maxf(
        float(h["max_speed"]) * clampf(head_room / CUSHION_RAD, 0.0, 1.0),
        HOLD_SPEED_RADS)
    return minf(wanted, speed_cap) if wanted > 0.0 else maxf(wanted, -speed_cap)

# Static gravity moment about a pin, taken from the bodies' real masses and
# their actual horizontal lever arms. This replaced three constants tuned to
# the pre-remap arm, which under-feed the longer boom and make the hydraulic
# allocator cut flow against a load it has underestimated.
func _gravity_moment_nm(pin: Vector3, bodies: Array) -> float:
    var total := 0.0
    for body in bodies:
        if not is_instance_valid(body):
            continue
        var centre: Vector3 = body.global_position
        var state := PhysicsServer3D.body_get_direct_state(body.get_rid())
        if state != null:
            centre = state.center_of_mass
        total += body.mass * 9.81 * Vector2(centre.x - pin.x, centre.z - pin.z).length()
    return total

func _patch_lift_done(low: float, high: float) -> void:
    track_lift_m = maxf(0.0, high - low) if low < INF else 0.0

func _drive_hydraulics(_delta: float) -> void:
    var speed_requests := {}
    var limit_nm := {"boom": float(torque_limit_overrides.get("boom", BOOM_TORQUE_LIMIT_NM)),
        "stick": float(torque_limit_overrides.get("stick", STICK_TORQUE_LIMIT_NM)),
        "bucket": float(torque_limit_overrides.get("bucket", BUCKET_TORQUE_LIMIT_NM))}
    for id in ["boom", "stick", "bucket"]:
        speed_requests[id] = _desired_joint_velocity(id)
    var commanded := false
    for id in ["boom", "stick", "bucket"]:
        var wanted: float = float(target_angles.get(id, 0.0))
        if absf(wanted - float(last_service_targets.get(id, wanted))) > 1e-5:
            commanded = true
        last_service_targets[id] = wanted
    working_hydraulics = commanded
    # Gravity moments estimated at each actuator; the rigid-body engine
    # independently resolves REAL mass, load and stall through its hinge motors.
    var hook: Vector3 = test_mass.global_position
    var boom_pin: Vector3 = boom.global_position
    var projected_reach := Vector2(hook.x - boom_pin.x, hook.z - boom_pin.z).length()
    # Grounded loads are supported by the ground. They are NOT equivalent
    # to a suspended dead weight acting through the boom. Actual push/drag
    # reaction forces remain in the Jolt joint solver; force transducer /
    # cylinder-pressure feedback is a future calibration step.
    var suspended_kg := 0.0 if case_name in GROUND_HANDLING_CASES else initial_payload_mass
    var payload_nm := suspended_kg * 9.81 * projected_reach
    var estimated := {
        "boom": _gravity_moment_nm(boom.global_position, [boom, stick, bucket]) + payload_nm,
        "stick": _gravity_moment_nm(stick.global_position, [stick, bucket])
            + suspended_kg * 9.81 * 1.1,
        "bucket": _gravity_moment_nm(bucket_pin_world(), [bucket])
            + suspended_kg * 9.81 * 0.3
    }
    # A boom cylinder pushes the boom DOWN on its rod side, whose annulus is
    # well short of the head side that lifts it, so at the same relief
    # pressure a boom presses down with much less torque than it lifts with.
    # The Jolt hinge motor has one symmetric cap, so while the lever asks for
    # boom-down the cap is taken from the rod side - but never below what it
    # takes to keep the arm's own weight (and any soil in the bucket) from
    # falling faster than commanded, since lowering a load is braked on the
    # head side. Only the playable machine sets "boom_down"; the lab rigs and
    # the thirteen field trials keep the one symmetric cap they were measured
    # with.
    #
    # This, not the soil contact, is what stood the machine up on its bucket.
    # The sandbox raises the boom cap to 100 kN.m (torque_limit_overrides), so
    # lowering BOOM_TORQUE_LIMIT_NM never reached the solver there. Measured
    # with boom_plant_smoke's manoeuvre: a symmetric cap of 75 kN.m or below
    # stalls on the planted bucket with no rise at all; 80 kN.m or above tips
    # the machine 1.0 m and 46 degrees, all the way to the boom's stop.
    if torque_limit_overrides.has("boom_down") \
            and float(speed_requests["boom"]) < -BOOM_DOWN_REQUEST_RADS:
        limit_nm["boom"] = minf(limit_nm["boom"], maxf(
            float(torque_limit_overrides["boom_down"]),
            float(estimated["boom"]) * BOOM_LOWERING_MARGIN))
        # And once that press has started rocking the machine up off its
        # tracks, it eases off to no more than holds the boom up, so the
        # bucket can be leant on but the machine does not stand on it
        # (2026-12-17, asked for: "reduce the ability for the excavator to
        # lift the front"). Measured before, at four reaches: 0.87-1.05 m of
        # rise and 43-51 degrees, close in the worst.
        var ease := clampf((track_lift_m - BOOM_LIFT_START_M)
            / (BOOM_LIFT_FULL_M - BOOM_LIFT_START_M), 0.0, 1.0)
        if ease > 0.0:
            limit_nm["boom"] = lerpf(float(limit_nm["boom"]),
                minf(float(limit_nm["boom"]), float(estimated["boom"])), ease)
    # A cylinder that is asked to move and does not is sitting on its relief
    # valve, and the gauge has to say so. The estimate above is gravity and
    # payload only, so a boom pressing down on a planted bucket — or trying
    # to lift the machine's own front off the ground, which at full reach it
    # cannot — read 4.2 MPa, all but idle, while it was in fact torque-limited
    # and motionless. The gauge is the only instrument the operator has for
    # telling "heavy" from "stuck", and it was reporting the opposite.
    #
    # The reaction itself lives in the Jolt motor and is not exposed, so it is
    # inferred from the joint failing to follow its own command. Fully stalled,
    # the load is the torque cap, which puts the circuit on relief.
    for id in ["boom", "stick", "bucket"]:
        var asked: float = absf(float(speed_requests[id]))
        if asked < STALL_DETECT_RADS or not hinges.has(id):
            continue
        var moving: float = absf(float(hinges[id].get("rate", 0.0)))
        var stalled: float = clampf(
            1.0 - moving / maxf(asked * STALL_FOLLOW_FRACTION, 0.00001), 0.0, 1.0)
        estimated[id] = maxf(float(estimated[id]), stalled * float(limit_nm[id]))
    hydraulic_state = HYD.allocate(speed_requests, limit_nm, estimated, 1.0, cylinder_moments)
    minimum_flow_scale = minf(minimum_flow_scale, float(hydraulic_state["flow_scale"]))
    peak_hydraulic_pressure_mpa = maxf(peak_hydraulic_pressure_mpa,
        float(hydraulic_state["pressure_mpa"]))
    peak_hydraulic_power_kw = maxf(peak_hydraulic_power_kw,
        float(hydraulic_state["hydraulic_power_kw"]))
    for id in ["boom", "stick", "bucket"]:
        var joint: HingeJoint3D = hinges[id]["joint"]
        joint.set_param(HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY,
            -float(hydraulic_state["speeds"][id]))
        joint.set_param(HingeJoint3D.PARAM_MOTOR_MAX_IMPULSE,
            float(hydraulic_state["torque_caps"][id]) * _relief_fraction(id)
                / float(Engine.physics_ticks_per_second))

# A service that is commanded but not moving is against something it cannot
# shift. On a real machine the relief valve lifts and holds the pressure
# there; here the motor instead leant on a limb jammed in the ground at full
# torque every tick, and the pin visibly came out of line - 221 mm at the
# bucket across a full sweep. Easing the torque while it is stalled is what
# the valve does, and it recovers as soon as the limb moves again.
func _relief_fraction(id: String) -> float:
    var h: Dictionary = hinges[id]
    var error := absf(wrapf(float(target_angles[id]) - _joint_angle(id), -PI, PI))
    var stalled: bool = error > 0.05 and absf(float(h.get("rate", 0.0))) < 0.06
    var held: float = clampf(float(h.get("stall", 0.0))
        + (0.03 if stalled else -0.10), 0.0, 1.0)
    h["stall"] = held
    var stalled_fraction := RELIEF_TORQUE_FRACTION
    if stalled_torque_fraction_override >= 0.0:
        stalled_fraction = clampf(stalled_torque_fraction_override, 0.0, 1.0)
    return lerpf(1.0, stalled_fraction, held)

func _test_phase() -> String:
    if elapsed < 2.0:
        return "SETTLE"
    if elapsed < 10.0:
        return "RAISE"
    if elapsed < 13.0:
        return "HOLD"
    if elapsed < 19.0:
        return "SLEW"
    if elapsed < 26.0:
        return "TRAVEL_WITH_LOAD"
    return "STOP_AND_HOLD"

func _physics_process(delta: float) -> void:
    if completed or data_file == null:
        return
    elapsed += delta
    var phase := _test_phase()
    # Handling keeps the bucket at its low initial pose; bodies can still
    # push, drag or roll along the ground without being lifted clear.
    var handling := case_name in GROUND_HANDLING_CASES
    var lift_frac := 0.0 if handling else smoothstep(2.0, 10.0, elapsed)
    target_angles["boom"] = BOOM_REST + 0.48 * lift_frac
    target_angles["stick"] = ARM_REST + 0.10 * lift_frac
    target_angles["bucket"] = BUCKET_REST - 0.12 * lift_frac
    _drive_hydraulics(delta)
    # Explicit ground handling does NOT depend on lifting capability.
    # The separate failed-lift test remains stationary by test design.
    var carry_authorised := peak_load_lift_m > 0.50
    var requested_slew := 0.0 if handling else 1.20 * smoothstep(13.0, 19.0, elapsed)
    _control_slew(requested_slew if carry_authorised else 0.0)
    if elapsed >= 19.0 and elapsed < 26.0 and (handling or carry_authorised):
        if case_name == "lift_pivot_500":
            _drive_tracks(-0.55, 0.55)
        else:
            _drive_tracks(0.66, 0.66)
    else:
        _drive_tracks(0.0, 0.0)
    var up: Vector3 = undercarriage.global_transform.basis.y.normalized()
    var tip_angle := rad_to_deg(acos(clampf(up.dot(Vector3.UP), -1.0, 1.0)))
    peak_tilt_deg = maxf(peak_tilt_deg, tip_angle)
    tip_detected = tip_detected or tip_angle > 20.0
    last_soil_drag_n = 0.0
    if handling:
        last_soil_drag_n = SOIL.apply_ground_resistance(test_mass, surface_profile)
        peak_soil_drag_n = maxf(peak_soil_drag_n, last_soil_drag_n)
    if elapsed >= 18.9 and not object_position_captured:
        object_start_position = test_mass.global_position
        object_position_captured = true
    if object_position_captured:
        var xy_now := Vector2(test_mass.global_position.x, test_mass.global_position.z)
        var xy_start := Vector2(object_start_position.x, object_start_position.z)
        object_displacement_m = maxf(object_displacement_m, xy_now.distance_to(xy_start))
    if case_name == "roll_1000" and elapsed >= 19.0 and elapsed < 26.0:
        object_roll_deg += rad_to_deg(absf(test_mass.angular_velocity.dot(Vector3.RIGHT))) * delta
    var height_change := test_mass.global_position.y - settled_height
    peak_load_lift_m = maxf(peak_load_lift_m, height_change)
    peak_load_drop_m = minf(peak_load_drop_m, height_change)
    max_travel_m = maxf(max_travel_m, absf(undercarriage.global_position.z - start_base_z))
    var planar: Vector2 = Vector2(undercarriage.global_position.x, undercarriage.global_position.z)
    max_base_planar_displacement_m = maxf(max_base_planar_displacement_m, planar.distance_to(start_base_xz))
    var slew_deg := rad_to_deg(_relative_slew_rad())
    max_slew_deg = maxf(max_slew_deg, absf(slew_deg))
    var under_basis := undercarriage.global_transform.basis
    var base_yaw_deg := rad_to_deg(atan2(under_basis.z.x, under_basis.z.z))
    max_base_yaw_deg = maxf(max_base_yaw_deg, absf(base_yaw_deg))
    if elapsed >= 11.0 and not sample_at_10:
        hold_height = test_mass.global_position.y
        sample_at_10 = true
    if elapsed >= 11.0 and elapsed < 13.0:
        hold_drift_m = maxf(hold_drift_m, absf(test_mass.global_position.y - hold_height))
    sample_elapsed += delta
    if sample_elapsed >= 0.10:
        sample_elapsed -= 0.10
        data_file.store_csv_line(PackedStringArray([
            "%.3f" % elapsed, case_name, phase, "%.0f" % initial_payload_mass,
            "%.3f" % test_mass.global_position.y, "%.3f" % height_change,
            "%.3f" % undercarriage.global_position.z,
            "%.3f" % (Vector2(undercarriage.linear_velocity.x, undercarriage.linear_velocity.z).length() * 3.6),
            "%.3f" % tip_angle, "%.3f" % slew_deg,
            "%.3f" % rad_to_deg(_joint_angle("boom")),
            "%.3f" % rad_to_deg(_joint_angle("stick")),
            "%.3f" % rad_to_deg(_joint_angle("bucket")), str(ground_contact_count),
            "%.3f" % base_yaw_deg, "%.1f" % last_track_left_force_n,
            "%.1f" % last_track_right_force_n, "%.3f" % max_base_planar_displacement_m,
            "%.3f" % object_displacement_m, "%.3f" % object_roll_deg,
            "%.1f" % last_soil_drag_n, "%.2f" % float(hydraulic_state.get("flow_lpm", 0.0)),
            "%.3f" % float(hydraulic_state.get("pressure_mpa", 0.0)),
            "%.3f" % float(hydraulic_state.get("flow_scale", 1.0))
        ]))
    labels.text = "LANDWORKS | FREE-CHASSIS EXCAVATOR FIELD TEST\n"
    labels.text += "%s | %s | %.0f kg load | lift %+.2f m | slew %.1f°\n" % [case_name, phase, initial_payload_mass, height_change, slew_deg]
    labels.text += "Base tilt %.1f° | travel %.2f m | track contacts %d/4\n" % [tip_angle, max_travel_m, ground_contact_count]
    if not carry_authorised and not handling and elapsed > 10.0:
        labels.text += "FAILED LIFT TEST — NO AUTOMATIC TRAVEL\n"
    if handling:
        labels.text += "GROUND HANDLING: object movement %.2f m | drum spin %.1f deg\n" % [
            object_displacement_m, object_roll_deg]
    labels.text += "HYDRAULICS %.1f MPa | %.1f L/min | flow %.0f%% | ground %s" % [
        float(hydraulic_state.get("pressure_mpa", 0.0)),
        float(hydraulic_state.get("flow_lpm", 0.0)),
        100.0 * float(hydraulic_state.get("flow_scale", 1.0)),
        str(surface_profile["name"])]
    if elapsed >= TEST_END_S:
        _finish()

func _finish() -> void:
    completed = true
    data_file.close()
    var path := _out("excavator_" + case_name + "_summary.csv")
    var f := FileAccess.open(path, FileAccess.WRITE)
    if f != null:
        f.store_csv_line(PackedStringArray(["scenario", "payload_kg", "peak_lift_m", "peak_drop_m", "hold_drift_m",
            "base_travel_m", "max_slew_deg", "max_chassis_tilt_deg", "tipping_detected",
            "max_base_yaw_deg", "base_planar_displacement_m",
            "object_displacement_m", "object_roll_deg", "peak_soil_drag_n",
            "minimum_flow_scale", "peak_hydraulic_pressure_mpa", "peak_hydraulic_power_kw"]))
        f.store_csv_line(PackedStringArray([case_name, "%.0f" % initial_payload_mass,
            "%.3f" % peak_load_lift_m, "%.3f" % peak_load_drop_m, "%.3f" % hold_drift_m,
            "%.3f" % max_travel_m, "%.3f" % max_slew_deg, "%.3f" % peak_tilt_deg,
            str(int(tip_detected)), "%.3f" % max_base_yaw_deg,
            "%.3f" % max_base_planar_displacement_m,
            "%.3f" % object_displacement_m, "%.3f" % object_roll_deg,
            "%.2f" % peak_soil_drag_n, "%.3f" % minimum_flow_scale,
            "%.3f" % peak_hydraulic_pressure_mpa, "%.3f" % peak_hydraulic_power_kw]))
        f.close()
    print("LANDWORKS_LIFT payload_kg=", "%.0f" % initial_payload_mass,
        " peak_lift_m=", "%.3f" % peak_load_lift_m,
        " tipped=", int(tip_detected),
        " tilt_deg=", "%.2f" % peak_tilt_deg)
    print("LANDWORKS_EXCAVATOR_TEST_COMPLETE ", case_name, " ", path)
    if batch:
        get_tree().quit(0)
