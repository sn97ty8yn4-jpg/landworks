# Playable physics-first farm sandbox: B7100HST with dynamic trailer,
# genuine powered-joint KX080 rig, and pushable/rollable rigid bodies.
# Material areas are flat-zone approximations, NOT deformable voxel terrain.
extends Node3D

const M = preload("res://landworks/scripts/mesh_factory.gd")
const CI = preload("res://landworks/scripts/machine_input.gd")
const T = preload("res://landworks/scripts/tractor.gd")
const E = preload("res://landworks/scripts/sandbox_excavator.gd")
const TRAILER = preload("res://landworks/scripts/work_trailer.gd")
const SOIL = preload("res://landworks/scripts/ground_response.gd")
const EARTH = preload("res://landworks/scripts/earthworks.gd")
const ART = preload("res://landworks/scripts/art_scene.gd")
const MACHINE_ART = preload("res://landworks/scripts/engineered_machine_art.gd")
const RIGGED_ART = preload("res://landworks/scripts/rigged_machine_art.gd")
const COUPLER = preload("res://landworks/scripts/coupler.gd")
const MEMORY = preload("res://landworks/scripts/site_memory.gd")
const BLOCK_YARD = preload("res://landworks/scripts/block_yard.gd")
const BLOCK_KIT = preload("res://landworks/scripts/block_kit.gd")
const PROBE = preload("res://landworks/scripts/frame_probe.gd")
const PAD = preload("res://landworks/scripts/pad_bindings.gd")
const PAD_SETUP = preload("res://landworks/scripts/pad_setup_screen.gd")
const FILL_GAUGES = preload("res://landworks/scripts/fill_gauges.gd")
const MINIMAP = preload("res://landworks/scripts/minimap.gd")
const GUM = preload("res://landworks/scripts/gum_tree.gd")
# The paddock gum job (gum_tree.gd), in the open dirt east of the excavator.
const GUM_AT := Vector2(30.0, -2.0)
const BUILD = preload("res://landworks/scripts/build_info.gd")
const GRADING = preload("res://landworks/scripts/grading_jobs.gd")
const DUST = preload("res://landworks/scripts/dust_fx.gd")
const VOICE = preload("res://landworks/scripts/machine_audio.gd")
const SOUND = preload("res://landworks/scripts/machine_sound_pack.gd")
const REAR_BLADE = preload("res://landworks/scripts/rear_blade.gd")
const THREE_POINT_ART = preload("res://landworks/scripts/three_point_art.gd")
const COUNTRYSIDE = preload("res://landworks/scripts/countryside.gd")
const WATER = preload("res://landworks/scripts/water.gd")
const MODELS = preload("res://landworks/scripts/model_library.gd")
const WORK_DIR := "res://landworks/assets/working/"
const AUGER = preload("res://landworks/scripts/auger_tool.gd")
const GRAB = preload("res://landworks/scripts/grab_tool.gd")
const QUICK_HITCH = preload("res://landworks/scripts/quick_hitch.gd")
var auger: Node3D
var auger_key_down := false
# The auger's motor: one button turns it on, the same button off. It used to
# take the bucket curl, which left the head with no curl at all.
var auger_running := false
var auger_run_key_down := false
# Where the auger is kept while the bucket is on: hung plumb in a steel
# stand in the yard, east of the excavator and out of its reach, so it can be
# found. M takes it onto the arm (the stand is left empty) and back.
const AUGER_STAND := Vector3(10.0, 0.0, 3.0)
var auger_parked: Node3D
# The soil gauges (fill_gauges.gd): one for each carrier, floating by it on
# screen while it holds soil and gone when it is empty.
var fill_gauges: Control
var floating_gauges: Dictionary = {}
# The round map, top right (minimap.gd).
var minimap: Control
# The HUD says little by default (2026-12-18, "greatly reduce the amount of
# text"): the machine, its one number that matters, and only what needs
# acting on. F12 shows everything it used to say.
var hud_details := false
var gum: Node3D
var hud_panel: ColorRect
var job_panel: ColorRect
# The pad's site menu (R-click): what the keyboard has on F-keys and letters
# that is done now and then. Up/down on the D-pad picks, A does it, B or
# R-click again closes it. While it is up the machines read nothing from the
# pad (pad.menu_open).
const SITE_MENU := [["Jobs: pick one", "jobs"], ["Cut/fill overlay on or off", "overlay"],
    ["Change the weather", "weather"], ["Swap bucket / auger", "auger"],
    ["Put out a site block", "block"],
    ["Clear the block bay", "clear_blocks"], ["Inspection view", "inspect"],
    ["Excavator pattern ISO / SAE", "pattern"], ["Save the site", "save"],
    ["Controls help", "help"], ["Pad setup", "pad_setup"], ["Close", "close"]]
var site_menu_panel: ColorRect
var site_menu_label: Label
var site_menu_at := 0
var pad_inspect_request := false
var auger_swap_request := false
# The rotating grab (grab_tool.gd), third of the arm's tools.
var grab: Node3D
# The quick hitch on the dipper, there for every tool.
var quick_hitch: Node3D
# What the grab is squeezing at the moment, and where its head was when it
# took hold of a standing piece of the old shed.
var _grab_hold := {}
# Squeezed in the grab, a car or tractor takes this much damage a second at
# the full clamp.
const GRAB_CRUSH_PCT_S := 6.0
# A standing piece gripped and pulled takes this much break impulse a second
# (N*s) once the head has been drawn GRAB_PULL_M from where it took hold: the
# clamp's 30 kN, through the tines' friction.
const GRAB_PULL_NS := 30000.0
const GRAB_PULL_M := 0.04
var _pad_was := {}
const WEATHER = preload("res://landworks/scripts/weather.gd")
const ANIMALS = preload("res://landworks/scripts/animals.gd")
const DEMOLITION = preload("res://landworks/scripts/demolition_shed.gd")
# The old shed to pull down, north of the hay shed on the flattest clear
# ground in the drivable country (6 cm across its footprint).
const DEMOLITION_AT := Vector2(34.0, 82.0)
# What a blow from the excavator's boom, arm or bucket carries: the push of
# its hydraulics, not the whole machine's mass.
const EXCAVATOR_TOOL_KG := 2500.0
# The mowing job: long grass in the south paddock, the mid-mount deck that
# cuts it, and the tractor's own controls moving with the driver.
const LONG_GRASS = preload("res://landworks/scripts/long_grass.gd")
const MOWER_DECK = preload("res://landworks/scripts/mower_deck.gd")
const MOWING_JOB = preload("res://landworks/scripts/mowing_job.gd")
const B7100_CONTROLS = preload("res://landworks/scripts/b7100_controls.gd")
var long_grass: Node3D
var mower: Node3D
var mowing: Node
var tractor_controls: Node
var mower_pto_down := false
var mower_cut_down := false
var graze_clock := 0.0
# The tractor's seat view (V on the tractor). The model's manifest puts the
# driver's eye at 1.12 m, which is under the steering wheel's rim; this is
# a seated adult's, over the seat and above the wheel.
var tractor_seat := false
const TRACTOR_EYE_LOCAL := Vector3(0.0, 1.50 - 0.5083, 0.66)
# The site menu's job list is up instead of the menu itself.
var site_menu_jobs := false
const CAR = preload("res://landworks/scripts/car.gd")
const DAMAGE = preload("res://landworks/scripts/machine_damage.gd")
const TRACTOR_DAMAGE_ART = preload("res://landworks/scripts/tractor_damage_art.gd")
const EXCAVATOR_DAMAGE_ART = preload("res://landworks/scripts/excavator_damage_art.gd")
# The KX080 pack's suggested handling by state: D2 slower travel, D3 no
# normal travel (kept to a crawl, so it can still be got to a shed).
const EXCAVATOR_STATE_TRAVEL := [1.0, 1.0, 0.8, 0.6]
var excavator_damage_art: Node
# Vehicle against vehicle: every body of each main vehicle, by damage index,
# and each vehicle's whole mass; the pairs touching last tick; every body's
# velocity last tick (the speed it struck at, before the blow changed it).
var _vehicle_of := {}
var _vehicle_mass: Array = [0.0, 0.0, 0.0]
var _touching := {}
var _velocity_before := {}
# A damaged machine still makes this share of its normal top speed: enough
# to limp to the nearest shed, slow enough to be felt.
const LIMP_SHARE := 0.6
const FLOOD_RATE_PCT := 5.0
# A fence gives way to anything faster than a walk, and the vehicle takes
# this share of its speed as the blow.
const FENCE_GIVES_MPS := 1.6
const FENCE_BLOW_SHARE := 0.33
const WORKSHOP_LOOP := "res://landworks/assets/audio/workshop/workshop_loop.wav"
var fence_hits := 0
var beasts_hit := 0
var service_fx: Node3D
var service_sparks: GPUParticles3D
var service_light: OmniLight3D
var service_arc: OmniLight3D
var service_noise: AudioStreamPlayer3D
var service_bar: ProgressBar
var service_bar_label: Label
var _service_clock := 0.0
# Impact damage on each main vehicle (machine_damage.gd), by active_machine
# index: 0 tractor, 1 excavator, 2 car. Serviced in any shed bay.
var damages: Array = []
var tractor_damage_art: Node
var car_voice: Node3D
# Damage repaired per second while a vehicle stands in a shed bay.
const SERVICE_RATE_PCT := 20.0
var service_message := ""
# Where the XC90 is parked: on the access track south of the yard, nose
# south, with the track's length in front of it.
const CAR_PARK := Vector3(2.0, 0.0, 24.0)
var car: RigidBody3D
# The three-point linkage's lower-link ball ends, at lift zero, in the
# tractor's frame: just behind and below the drawbar, between the rear tyres.
const THREE_POINT_LOCAL := Vector3(0, -0.40, 1.12)
# Where the rear blade is parked: its hitch point, facing the way the tractor
# starts, so the tractor reverses straight back onto it.
const REAR_BLADE_PARK := Vector3(-16.5, 0.0, 13.0)
const TRACTOR_HITCH_LOCAL := Vector3(0, -0.20, 1.30)
# The block bay: where the started wall stands, and where loose stock and
# anything spawned is put down. Both on the excavator's own side of the yard
# and clear of the north-to-south crawler run.
# Moved clear when the dig pad grew to 54 m: the old bay at z 5.6 is inside
# the hole now, and a wall built on ground that can be excavated from under
# it is a different feature from the one that was asked for.
# The registered tray volume: 1.24 x 0.42 x 2.08 m.
const TRAILER_TRAY_CAPACITY_M3 := 1.083
# How long holding the dump lever takes to empty a FULL bucket. A real
# machine tips one in a second or two; this is deliberately slower than
# that so the stream reads as soil pouring rather than a load
# teleporting, and it is a TIME so that it keeps meaning the same thing
# whatever the bucket holds.
const BUCKET_EMPTY_S := 1.6
# How fast a fully tipped bucket pours on its own. It was 0.115 m3/s, set
# for a 0.5 m3 bucket: a full 1.15 m3 load took ten seconds to dribble out.
# A loaded bucket rolled over a truck empties in a second or two, and
# sticky clay hangs on longer through the adhesion term in flow.
const DUMP_RATE_M3S := 1.15 / BUCKET_EMPTY_S
# Friction of a bucket bearing on the ground without cutting (see
# _apply_uncut_bucket_contact).
const BUCKET_GROUND_MU := 0.75
# The z span of the guard contact profile, -0.68 to -0.32 in bucket local
# metres: the bottom arc that actually bears on the ground, and so the
# length of shell a downward press displaces soil under.
const BUCKET_ARC_LENGTH_M := 0.36
# How deep a shell still displaces the soil it is pressing into. Past
# this it is buried rather than pressing, and the cut solver owns it.
const SHELL_PRESS_LIMIT_M := 0.60
# Most the bucket's back, heel and mouth edge carry on the ground together
# (see _guard_bucket_shell).
const OUTLINE_BEARING_N := 60000.0
# Middle row of the shell's bottom arc in bucket-local metres (the guard's
# profile), so the floor runs from here out to the cutting edge.
const BUCKET_FLOOR_LOCAL := Vector3(0.0, -0.37, -0.50)
# Height of the bucket mouth the load heaps up to, matching the shell box.
const BUCKET_MOUTH_M := 0.55
# Below this much room the bucket is treated as full: it still cuts, against
# the full heap, and the slice spills ahead rather than entering.
const BUCKET_SPILL_ROOM_M3 := 0.02
var bucket_ground_press_m3 := 0.0
const BLOCK_BAY := Vector3(7.0, 0.0, 13.0)
const BLOCK_DROP := Vector3(3.6, 0.0, 13.0)
# The starting yard is 20 blocks: the 5-block wall, one loose block of each
# of the 4 kinds, and these 11 (cut from 100 on 2026-12-18 at the user's
# word). They fill the first group; the others are kept for more stock.
const EXTRA_BLOCK_COUNTS := {"Block_Full":4, "Block_Half":4,
    "Block_Low":2, "Block_Cube":1}
const EXTRA_BLOCK_GROUPS := [Vector2(-36.0, -42.0), Vector2(36.0, -42.0),
    Vector2(-36.0, 20.0), Vector2(36.0, 20.0), Vector2(0.0, 44.0)]
const SMOKE_DURATION_S := 21.0
const CLAY_START_X := 18.0

var tractor: RigidBody3D
var trailer: RigidBody3D
var hitch_coupler: Node3D
var hitch: PinJoint3D:
    get: return hitch_coupler.joint if hitch_coupler != null else null
var digger: Node3D
var props: Array[RigidBody3D] = []
var prop_surfaces: Dictionary = {}
# Loose props and blocks far from both machines are let sleep.
#
# Props are built never to sleep, because Jolt does not wake a sleeping body
# when the terrain under it is cut, so a prop asleep over a fresh hole would
# hang in the air. But the ground only changes where a bucket, blade or track
# works it, so that only matters near a machine. Beyond FAR_SLEEP_M from both
# a prop may sleep and is put to sleep once it is still; back inside
# NEAR_WAKE_M it is woken and kept awake again, exactly as before. The gap
# keeps a body near the boundary from flipping. Each sleeping body is one the
# solver steps over and the per-tick loops below skip.
const FAR_SLEEP_M := 30.0
const NEAR_WAKE_M := 22.0
const FAR_SLEEP_EVERY := 15
const FAR_SLEEP_SPEED := 0.05
var far_sleep_tick := 0
var far_sleeping := 0
var block_yard: Node3D
# Remembering the site, and the deliberate way to forget it.
#
# F10 held down, not tapped. Wiping a day's digging is not something anyone
# should be able to do with a stray keypress, so it takes a steady two
# seconds with the HUD counting down, and letting go at any point cancels it.
const SITE_FORGET_HOLD_S := 2.0
var site_forget_held := 0.0
var site_saved_clock := 0.0
var site_status := ""
var block_spawn_down := false
var block_clear_down := false
var camera: Camera3D
var status: Label
# The grading job in hand, and its panel at the foot of the screen.
var grading: Node3D
var job_label: Label
# Dust and sound, both driven from the physics. See dust_fx.gd and
# machine_audio.gd.
var lip_dust: GPUParticles3D
var dump_dust: GPUParticles3D
var track_dust: GPUParticles3D
var wheel_dust: GPUParticles3D
var digger_voice: Node3D
var tractor_voice: Node3D
var _fx_cut_m3 := 0.0
var _fx_dump_m3 := 0.0
var _digger_quiet_s := 0.0
# Edge detectors for the sound pack's one-shots (see _update_pack_voices).
var _snd := {}
# What the bucket's shell is bearing on the ground this tick, from
# _guard_bucket_shell: the sound of the bucket meeting the ground.
var bucket_ground_force_n := 0.0
var rear_blade: RigidBody3D
var tractor_worked_ms := -100000
var three_point: Node3D
var blade_dust: GPUParticles3D
var countryside: Node3D
var water: Node3D
var weather: Node3D
var animals: Node3D
var demolition: Node3D
# Every destructible structure: the old shed (the demolition job), the
# farm's timber sheds and the Rural Reuse pack's structures.
var structures: Array = []
var sun_light: DirectionalLight3D
var world_env: Environment
var build_label: Label
var active_machine := 1
var toggle_down := false
var hook_down := false
var drop_down := false
var hook_status := "Chain parked - press G when the hook is near a load"
var orbit_yaw := 0.72
# The heading the camera sits behind. It used to be fixed to the world, so
# driving away turned the machine out of frame instead of the view following it
# round, and orbit_yaw is now an offset from this rather than an absolute
# bearing. Both machines spawn facing yaw 0, so every angle tuned against the
# old behaviour still frames what it used to.
var camera_heading := 0.0
var show_help := false
var help_down := false
var help_panel: ColorRect
var pad_panel: ColorRect
var pad_readout: Label
var show_pad := false
var pad_monitor_down := false
var save_button: Button
var quit_button: Button
var quit_asked := false
var save_key_down := false
var quit_key_down := false
var quit_asked_for := 0.0
var smoke := false
var smoke_time := 0.0
var smoke_log_elapsed := 0.0
var smoke_file: FileAccess
var smoke_out := ""
var tractor_start := Vector3.ZERO
var excavator_start := Vector3.ZERO
var prop_start := Vector3.ZERO
var max_tractor_travel := 0.0
var max_crawler_travel := 0.0
var max_prop_travel := 0.0
var max_boom_change := 0.0
# Boom movement restricted to the window in which the programme actually
# commands the boom. The unrestricted figure above counts any movement at all,
# and a run whose boom never responded to a command still reported 4.2 deg of
# it, earned entirely by the chassis being shoved while crawling after the
# commands had stopped. That passed a gate meant to prove the boom actuates.
# BOOM_COMMAND_WINDOW_S must stay in step with sandbox_excavator's programme.
const BOOM_COMMAND_WINDOW_S := 10.5
var max_boom_change_commanded := 0.0
var max_hitch_error := 0.0
var max_tilt := 0.0
var peak_pressure := 0.0
var initial_boom := 0.0
var earth: Node3D
var soil_bucket_m3 := 0.0
var soil_bucket_material := "gravel"
var previous_bucket_lip := Vector3.ZERO
var previous_bucket_lip_valid := false
var previous_bucket_shell := Vector3.ZERO
var previous_bucket_shell_valid := false
# The rest of the bucket's outline for _guard_bucket_shell, read once from the
# fitted bucket mesh: [Vector2 (z, y) bucket-local, Vector2 outward normal].
var bucket_outline: Array = []
var bucket_outline_read := false
# No soil is cut while the arm chain is still settling after a restore.
# Dropping the cutting-edge history for ONE tick was enough while the solver
# did 8 position steps; with more of them it keeps pulling the chain together
# well after the teleport, and that motion was committed as an excavation the
# player never asked for. The ground is left as dug either way — this only
# stops the jump home being read as a cut.
#
# Measured at 32/16: the tooth moves 3-7 mm a tick for the first five ticks,
# PEAKS at 12 mm on tick 10, and only calms to under 2 mm by tick 23, by
# which time 16 litres had been booked. A fixed count is the wrong instrument
# — it would have to be tuned per solver setting — so the suppression ends
# when the tooth is actually calm, with a tick cap as a backstop.
#
# It has to STAY calm, not merely be calm once. The chain's motion is not
# monotonic: it begins slow, accelerates as the solver takes up the slack,
# and only then dies away. Ending the suppression on the first quiet tick
# released it immediately — the counter went 47 then 0 — and the next nine
# ticks booked the 2.25 litres this was written to stop.
const SOIL_RESTORE_CALM_M := 0.002
const SOIL_RESTORE_CALM_TICKS := 6
const SOIL_RESTORE_TICK_CAP := 48
var soil_settle_ticks := 0
var soil_restore_calm := 0
var restore_lip := Vector3.ZERO
var restore_lip_valid := false
var maximum_excavated_m3 := 0.0
var maximum_dumped_m3 := 0.0
# Cut by a full bucket and spilled over its lip ahead (see spill_ahead).
var bucket_spilled_m3 := 0.0
var tip_previous_m3 := 0.0
# Default false. The physics test sets this like holding R; independent of
# the bucket's automatic curl-angle spill condition.
var spoil_dump_request := false
var soil_mass_error_m3 := 0.0
var earthwork_start_m3 := 0.0
var machine_visuals: Node3D
var rig_visuals: Node3D
const BLADE_WIDTH_M := 2.20
var previous_blade_edge := Vector3.ZERO
var previous_blade_edge_valid := false
var blade_pushed_m3 := 0.0
var trailer_bin := -1
var start_state: Dictionary = {}
var start_targets: Dictionary = {}
var start_tip := 0.0
var reset_count := 0
var reset_down := false
var pattern_down := false
var pad_setup_down := false
var pad_setup_screen: CanvasLayer
# Where every gamepad control is bound. Built once here and handed to
# the machines, so nothing reads a raw joypad index of its own.
var pad = PAD.new()
var settle_tick := 0
var start_settled := false
var tray_discharged_m3 := 0.0
var camera_zoom := 1.0
var inspection_view := false
var inspection_down := false
var pending_soil_contact: Dictionary = {}
var bucket_empty_mass := 0.0
var bucket_empty_center := Vector3.ZERO
var material_diagnostic_clock := 0.0
var previous_track_transform := Transform3D.IDENTITY
var previous_track_transform_valid := false

func _ready() -> void:
    for arg in OS.get_cmdline_user_args():
        if arg == "--sandbox-smoke":
            smoke = true
        elif arg.begins_with("--output-dir="):
            smoke_out = arg.trim_prefix("--output-dir=")
    if smoke_out != "":
        DirAccess.make_dir_recursive_absolute(smoke_out)
    _build_painted_world()
    _build_machines()
    _build_earthworks()
    _build_car()
    _build_rear_blade()
    _build_loose_objects()
    _build_block_bay()
    _build_environment()
    _build_ui()
    _build_grading()
    _build_fx()
    # Last, after every machine and prop: scenery, so it changes nothing
    # about how they are made. The water, the weather and the animals add no
    # bodies to the physics at all.
    _build_countryside()
    _build_water()
    _build_damage()
    quick_hitch = QUICK_HITCH.new()
    quick_hitch.fit(digger)
    if AUGER.available():
        auger = AUGER.new()
        auger.name = "Auger"
        auger.digger = digger
        auger.earth = earth
        add_child(auger)
        _build_auger_stand()
    if GRAB.available():
        grab = GRAB.new()
        grab.name = "Grab"
        grab.digger = digger
        grab.earth = earth
        grab.hitch = quick_hitch
        add_child(grab)
    _build_animals()
    _build_demolition()
    _build_structures()
    _build_mowing()
    _select_machine(0 if smoke else 1)
    tractor_start = tractor.global_position
    excavator_start = digger.undercarriage.global_position
    prop_start = digger.test_mass.global_position
    initial_boom = digger._joint_angle("boom")
    # Snapshot for the F8 global reset, taken once everything is placed.
    _capture_start_state()
    # Put back whatever was left here last time, before the start state is
    # used for anything. A refused or missing save just leaves the fresh site.
    if not smoke:
        var restored: int = MEMORY.load_into(earth, block_yard)
        if restored >= 0:
            for block in block_yard.blocks:
                if not block in props:
                    props.append(block)
            site_status = "Site restored: %d blocks" % restored
            print("SITE_MEMORY restored blocks=", restored)
        else:
            site_status = "Fresh site"
    _capture_start_state()
    if smoke:
        tractor.set("benchmark_enabled", true)
        digger.scripted_test = true
        smoke_file = FileAccess.open(_out("sandbox_samples.csv"), FileAccess.WRITE)
        if smoke_file == null:
            push_error("Cannot write sandbox simulation telemetry")
            get_tree().quit(4)
            return
        smoke_file.store_csv_line(PackedStringArray(["time_s", "tractor_move_m",
            "crawler_move_m", "crate_move_m", "boom_delta_deg", "hitch_error_m",
            "chassis_tilt_deg", "hydraulic_pressure_mpa", "track_contacts"]))
    print("LANDWORKS_SANDBOX_READY tractors=1 excavators=1 trailer=1 props=", props.size()+1)
    if block_yard != null:
        print(block_yard.report())
    # Print the tuning the machine is actually running with. Asked once whether
    # the game was opening an older copy, there was no way to tell from the
    # game itself; now the first lines of the log say which build it is.
    # The title bar carries it too, so the build is readable from the taskbar
    # without the game having focus — and from a screenshot of the window.
    if not smoke and DisplayServer.get_name() != "headless":
        get_window().title = "%s  —  %s" % [
            ProjectSettings.get_setting("application/config/name", "Landworks"),
            BUILD.describe()]
    print("LANDWORKS_VERSION ", BUILD.describe(), " (read from ",
        BUILD.source(), ")")
    print("LANDWORKS_RUNTIME path=", ProjectSettings.globalize_path("res://"),
        " grid=", earth.N, "x", earth.N, " cell_m=", earth.CELL,
        " bucket_capacity_l=", earth.MAX_BUCKET_M3 * 1000.0,
        " topsoil_hardness=", earth.CUT_HARDNESS["topsoil"],
        " clay_hardness=", earth.CUT_HARDNESS["clay"], " dig_ease=", earth.DIG_EASE,
        " shell_guard=enabled")
    print("LANDWORKS_BUILD boom=", digger.joint_limits("boom"),
        " arm=", digger.joint_limits("stick"),
        " bucket=", digger.joint_limits("bucket"),
        " lateral_grip=", digger.LATERAL_GRIP_FRACTION,
        " control=", "ISO" if not digger.sae_pattern else "SAE")

func _out(filename: String) -> String:
    return "user://" + filename if smoke_out == "" else smoke_out.path_join(filename)

func _build_painted_world() -> void:
    var decor: Node3D = ART.new()
    decor.name = "PaintedCountryside_VisualOnly"
    add_child(decor)

func _build_scenery() -> void:
    # A few fixed obstacles and guide markers; keep critical working space open.
    M.block(self, Vector3(8, 4.0, 7), Vector3(-37, 2.0, -27), Color("#9faaa4"))
    M.block(self, Vector3(8.6, 0.40, 7.7), Vector3(-37, 4.15, -27), Color("#494e52"))
    # Low raised ramp for future loaded hill-start validation.
    var ramp := StaticBody3D.new()
    ramp.name = "SixDegree_Ramp"
    add_child(ramp)
    var block := BoxShape3D.new()
    block.size = Vector3(7.0, 0.35, 8.0)
    var c := CollisionShape3D.new()
    c.shape = block
    ramp.add_child(c)
    ramp.rotation.x = deg_to_rad(6.0)
    ramp.position = Vector3(-25.0, 0.60, 20.0)
    M.block(ramp, block.size, Vector3.ZERO, Color("#8c8371"))
func _build_machines() -> void:
    tractor = T.new()
    tractor.name = "B7100_HST"
    tractor.position = Vector3(-10.0, 0.78, 9.0)
    tractor.work_speed_limit_kmh = 15.0
    add_child(tractor)
    var hitch_world: Vector3 = tractor.to_global(TRACTOR_HITCH_LOCAL)
    trailer = TRAILER.new()
    # Keep the trailer's empty mass and geometry unchanged. Cargo bodies add
    # their own real mass when loaded; the rating is enough for one full block.
    trailer.payload_kg = 0.0
    trailer.payload_capacity_kg = 1000.0
    add_child(trailer)
    trailer.global_position = hitch_world - trailer.global_transform.basis * trailer.HITCH_POINT
    # The tipping tray is a sibling rigid body on a real rear pin.
    trailer.build_tray(self)
    # The farm machines must be able to SEE the excavator, which lives on
    # layer 2. They were never given layers at all, so they kept Godot's
    # default mask of 1 and could not detect it, while the excavator's own
    # mask of 1 could detect them. The contact was one-way: the excavator
    # answered the tractor and the tractor felt nothing back. Measured at the
    # contact, a tractor driving into the parked machine put 12 kN into it and
    # took 0.9 kN itself, never slowed from 12 km/h, and shoved 8.6 tonnes
    # around the yard — and raising the track friction made it WORSE, because
    # a firmer grip on a one-way contact only drags harder. The loose props
    # were always built with mask 3 and behave correctly: a 450 kg crate
    # thrown at the same speed moves the machine 0.00 m.
    for body in [tractor, trailer, trailer.tray, trailer.tailgate]:
        if is_instance_valid(body):
            body.collision_layer = 1
            body.collision_mask = 3
    # The drawbar is no longer welded on. Reverse the ball under the ring and
    # it couples itself; H drops it again. Starts coupled because the trailer
    # is placed on the ball, so the first tick captures.
    hitch_coupler = COUPLER.new()
    hitch_coupler.name = "Live_Tractor_Trailer_Hitch"
    hitch_coupler.capture_radius = 0.45
    hitch_coupler.capture_speed = 1.6
    # Pin on the tow ball itself. Splitting the difference baked a permanent
    # quarter-metre offset into the constraint, so the drawbar hung off the
    # ball and dragged the tractor back: it felt like the tractor was stuck.
    hitch_coupler.engage_mix = 0.0
    add_child(hitch_coupler)
    _update_hitch()
    digger = E.new()
    digger.name = "Excavator"
    add_child(digger)
    machine_visuals = MACHINE_ART.new()
    machine_visuals.name = "CustomEngineeredMachineVisuals"
    # The tractor keeps the segmented engineered art; the excavator and the
    # trailer are now driven from their own rigged models.
    machine_visuals.dress_excavator = false
    add_child(machine_visuals)
    machine_visuals.attach_to(tractor,digger)
    rig_visuals = RIGGED_ART.new()
    rig_visuals.name = "RiggedModelMachineVisuals"
    add_child(rig_visuals)
    rig_visuals.attach_excavator(digger)
    rig_visuals.attach_trailer(trailer)
    rig_visuals.finish_farm_machines(tractor, trailer)
    digger.pad_bindings = pad
    tractor.pad_bindings = pad
    print(rig_visuals.report())

# The Volvo XC90 (car.gd). Built once the ground exists, so it is parked on
# it and its tyres can read it.
func _build_car() -> void:
    car = CAR.new()
    car.name = "XC90"
    car.earth = earth
    car.pad_bindings = pad
    var ground_y: float = earth.surface_height(CAR_PARK) if earth.has_position(CAR_PARK) else 0.0
    car.transform = Transform3D(Basis(Vector3.UP, PI), Vector3(CAR_PARK.x, ground_y + 0.05, CAR_PARK.z))
    add_child(car)

func _build_earthworks() -> void:
    earth = EARTH.new()
    earth.material_mechanics = true
    for argument in OS.get_cmdline_user_args():
        if argument == "--legacy-soil": earth.material_mechanics = false
    earth.name = "FullWorldMutableSoil"
    earth.position = Vector3(0, 0, -20)
    add_child(earth)
    if earth.material_mechanics:
        # Mutable soil has its own force/work contact solver. A hard contact
        # against the same heightfield arrests the toe before it can cut.
        # Keep normal bucket collisions with yard, bedrock and loose objects.
        digger.bucket.add_collision_exception_with(earth.get_node("MutableSoilCollider"))
    earthwork_start_m3 = earth.ground_volume_m3()
    bucket_empty_mass = digger.bucket.mass
    digger.ground_model = earth
    previous_track_transform = digger.undercarriage.global_transform
    previous_track_transform_valid = true
    # The tray catches what the bucket dumps into it instead of the ground.
    if is_instance_valid(trailer.tray):
        # Sits inside the open tray, above its floor and within its sides.
        trailer_bin = earth.register_container(trailer.tray,
            Vector3(1.24,0.42,2.08),Vector3(0,0.25,-1.093))
        # The tray has always counted what lands in it and never drawn it, so
        # tipping a bucket into the trailer put the number up and left the
        # tray looking empty.
        if rig_visuals != null:
            rig_visuals.attach_tray_load(trailer.tray)
        # The tray and the tractor are one coupled unit; letting the tray
        # grind on the tractor's rear is another way the pair locks up.
        trailer.tray.add_collision_exception_with(tractor)
        trailer.tray.add_collision_exception_with(trailer)
        # The tailgate hangs off the back of the tray and would otherwise
        # grind on the drawbar and the tractor in the same way.
        if is_instance_valid(trailer.tailgate):
            trailer.tailgate.add_collision_exception_with(tractor)
            trailer.tailgate.add_collision_exception_with(trailer)

# The supplied working props (assets/working; the Durham Park Working Props
# pack): gum logs, river rocks and socketed concrete culverts lying on the
# creek's west bank upstream, loose and liftable like any other prop, and
# the rollover tipper parked beside the shed. Collision as the pack gives
# it: a capsule for a log, a ball for a rock, and for a culvert sixteen
# wedges round its bore, so the pipe is open - laid in the creek it carries
# the water through (water.gd lets anything that thin by).
# The rollover tipper is a working trailer: hitch it as the farm trailer is
# (reverse the ball under its ring), and N/B roll its bin.
const ROLLOVER = preload("res://landworks/scripts/rollover_trailer.gd")
var tipper
var tipper_bin := -1

func _build_work_props() -> void:
    if not FileAccess.file_exists(WORK_DIR + "gum_log.glb"):
        return
    var bank := func(world_z: float, back: float) -> Vector3:
        var local_z: float = world_z - earth.global_position.z
        var x: float = earth.global_position.x + earth.creek_centre_x(local_z) \
            - earth.creek_half_width(local_z) - back
        return Vector3(x, 0.0, world_z)
    var log_shape := CapsuleShape3D.new()
    log_shape.radius = 0.215
    log_shape.height = 2.29
    for k in 3:
        # Side by side and parallel, 0.65 m apart: turned to different
        # yaws 1.1 m apart they crossed, and the solver pushed the one
        # spawned inside its neighbour down through the ground.
        _make_model_prop("Gum_Log_%d" % k, 130.0, bank.call(-42.0 + k * 0.65, 3.5 + k * 0.15),
            0.12, "gum_log", [[log_shape, Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(0, 0.229, 0))]])
    var rock_shape := SphereShape3D.new()
    rock_shape.radius = 0.29
    for k in 4:
        _make_model_prop("River_Rock_%d" % k, 230.0, bank.call(-26.0 + k * 1.6, 2.6 + float(k % 2) * 0.9),
            k * 1.3, "river_rock", [[rock_shape, Transform3D(Basis(), Vector3(0, 0.292, 0))]])
    # The culvert's wall: 16 sectors between the bore (r 0.277) and the
    # barrel (r 0.372), about its axis along x, 0.382 m up.
    var wedges: Array = []
    for k in 16:
        var a0 := TAU * float(k) / 16.0
        var a1 := TAU * float(k + 1) / 16.0
        var points := PackedVector3Array()
        for x in [-0.63, 0.58]:
            for r in [0.277, 0.372]:
                for a in [a0, a1]:
                    points.append(Vector3(x, 0.382 + cos(a) * r, sin(a) * r))
        var wedge := ConvexPolygonShape3D.new()
        wedge.points = points
        wedges.append([wedge, Transform3D()])
    for k in 2:
        _make_model_prop("Culvert_%d" % k, 420.0, bank.call(-34.0 + k * 1.9, 3.2), 0.1 - 0.15 * k, "culvert", wedges)
    _build_tipper()

# The rollover tipper, parked beside the shed on its jockey stand.
func _build_tipper() -> void:
    if not ROLLOVER.available():
        return
    var at := Vector3(-27.5, 0.0, 12.5)
    tipper = ROLLOVER.new()
    tipper.hitched = false
    add_child(tipper)
    var ground: float = earth.surface_height(at) if earth.has_position(at) else 0.0
    tipper.global_transform = Transform3D(Basis(Vector3.UP, 0.35), Vector3(at.x, ground + 0.08, at.z))
    tipper.build_tray(self)
    for body in [tipper, tipper.tray]:
        body.collision_layer = 1
        body.collision_mask = 3
    tipper.tray.add_collision_exception_with(tractor)
    tipper_bin = earth.register_container(tipper.tray, tipper.catch_size(), tipper.catch_centre())

func _make_model_prop(name: String, kg: float, location: Vector3, yaw: float,
        model: String, shapes: Array) -> void:
    if earth != null and earth.has_position(location):
        location.y = earth.surface_height(location) + 0.05
    var body := RigidBody3D.new()
    body.name = name
    body.mass = kg
    body.continuous_cd = true
    body.collision_layer = 1
    body.collision_mask = 3
    body.linear_damp = 0.035
    body.angular_damp = 0.10
    add_child(body)
    body.global_position = location
    body.rotation.y = yaw
    var visual: Node3D = MODELS.instance(WORK_DIR + model + ".glb")
    if visual != null:
        body.add_child(visual)
    for pair in shapes:
        var c := CollisionShape3D.new()
        c.shape = pair[0]
        c.transform = pair[1]
        body.add_child(c)
    props.append(body)

func _far_sleep() -> void:
    far_sleep_tick += 1
    if far_sleep_tick % FAR_SLEEP_EVERY != 0:
        return
    var machines: Array[Vector3] = []
    if is_instance_valid(digger):
        machines.append(digger.undercarriage.global_position)
    if is_instance_valid(tractor):
        machines.append(tractor.global_position)
    if is_instance_valid(car):
        machines.append(car.global_position)
    var count := 0
    for item in props:
        if not is_instance_valid(item) or item == digger.attached_load:
            continue
        if not item.has_meta("lw_can_sleep"):
            item.set_meta("lw_can_sleep", item.can_sleep)
        var nearest := INF
        for at in machines:
            nearest = minf(nearest, Vector2(item.global_position.x - at.x,
                item.global_position.z - at.z).length())
        if nearest > FAR_SLEEP_M:
            item.can_sleep = true
            if not item.sleeping and item.linear_velocity.length() < FAR_SLEEP_SPEED \
                    and item.angular_velocity.length() < FAR_SLEEP_SPEED:
                item.sleeping = true
        elif nearest < NEAR_WAKE_M and not bool(item.get_meta("lw_can_sleep")) \
                and item.can_sleep:
            item.can_sleep = false
            item.sleeping = false
        if item.sleeping:
            count += 1
    far_sleeping = count

func _build_loose_objects() -> void:
    # The plain test shapes that stood about the yard - a box "rock", a
    # crate, a clay block and a timber cylinder, drawn as bare primitives -
    # are gone; the modelled work props and the block yard are the loads.
    # The excavator's own 1.5 t test crate is part of the lab rig it is built
    # on, which reads it every tick, so it stays but is put out of the world:
    # hidden, frozen and colliding with nothing, and not a load.
    var crate: RigidBody3D = digger.test_mass
    crate.freeze = true
    crate.visible = false
    crate.collision_layer = 0
    crate.collision_mask = 0
    crate.global_position = digger.undercarriage.global_position + Vector3.DOWN * 20.0
    _build_work_props()

# A pad control's press, once: true the frame it goes down.
func _pad_edge(id: String, in_menu := false) -> bool:
    var down: bool = (pad.menu_value(id) if in_menu else pad.value(id)) > 0.5
    var was: bool = _pad_was.get(id + ("@menu" if in_menu else ""), false)
    _pad_was[id + ("@menu" if in_menu else "")] = down
    return down and not was

# The face buttons and stick clicks that are not read where their job is.
func _pad_buttons() -> void:
    if pad_setup_screen != null:
        return
    var menu_key := _pad_edge("site_menu", true)
    if pad.menu_open:
        var up := _pad_edge("blade_up", true)
        var down := _pad_edge("blade_down", true)
        var go := _pad_edge("couple", true)
        var back := _pad_edge("dump_spoil", true)
        var items := _menu_items()
        if up:
            site_menu_at = (site_menu_at + items.size() - 1) % items.size()
        if down:
            site_menu_at = (site_menu_at + 1) % items.size()
        if (back or menu_key) and site_menu_jobs:
            site_menu_jobs = false
            site_menu_at = 0
        elif back or menu_key:
            _close_site_menu()
        elif go:
            _site_menu_do(str(items[site_menu_at][1]))
        _draw_site_menu()
        return
    if menu_key:
        pad.menu_open = true
        site_menu_panel.visible = true
        # What was held as it opened does not fire on the first frame.
        for id in ["blade_up", "blade_down", "couple", "dump_spoil"]:
            _pad_was[id + "@menu"] = pad.menu_value(id) > 0.5
        _draw_site_menu()
        return
    var cab: Node3D = rig_visuals.cab
    var view_edge := _pad_edge("view")
    if view_edge and active_machine == 1:
        cab.set_seated(not cab.seated)
        if not cab.seated:
            camera.current = true
    elif view_edge and active_machine == 0:
        tractor_seat = not tractor_seat
    if _pad_edge("look_reset"):
        cab.reset_look()

func _close_site_menu() -> void:
    site_menu_jobs = false
    pad.menu_open = false
    site_menu_panel.visible = false

func _draw_site_menu() -> void:
    var text := "%s   (D-pad picks, %s does it, %s %s)" % [
        "JOBS" if site_menu_jobs else "SITE MENU",
        pad.human_for("couple"), pad.human_for("dump_spoil"),
        "goes back" if site_menu_jobs else "closes"]
    var items := _menu_items()
    for k in items.size():
        text += "\n%s %s" % [">" if k == site_menu_at else "  ", items[k][0]]
    site_menu_label.text = text
    site_menu_panel.size = Vector2(maxf(360.0, site_menu_label.get_minimum_size().x + 28.0),
        site_menu_label.get_minimum_size().y + 20.0)

func _site_menu_do(what: String) -> void:
    if what.begins_with("job:"):
        _pick_job(int(what.trim_prefix("job:")))
    match what:
        "jobs":
            site_menu_jobs = true
            site_menu_at = _current_job()
            _draw_site_menu()
            return
        "back":
            site_menu_jobs = false
            site_menu_at = 0
            _draw_site_menu()
            return
        "overlay":
            if grading != null:
                grading.toggle_overlay()
        "weather":
            if weather != null:
                weather.cycle()
        "block":
            var said := _spawn_block()
            if said != "":
                hook_status = said
        "clear_blocks":
            var said := _clear_blocks()
            if said != "":
                hook_status = said
        "inspect":
            pad_inspect_request = true
        "auger":
            auger_swap_request = true
        "pattern":
            digger.sae_pattern = not digger.sae_pattern
            hook_status = ("Controls: SAE — left lever boom, right lever arm"
                if digger.sae_pattern
                else "Controls: ISO — left lever arm, right lever boom")
        "save":
            _save_site_now()
        "help":
            show_help = not show_help
            help_panel.visible = show_help
        "pad_setup":
            _close_site_menu()
            if pad_setup_screen == null:
                pad_setup_screen = PAD_SETUP.new(pad)
                pad_setup_screen.closed.connect(func(): pad_setup_screen = null)
                add_child(pad_setup_screen)
            return
    _close_site_menu()

# What each soil carrier holds, as a share of what it is rated for.
func _update_fill_gauges() -> void:
    if fill_gauges == null:
        return
    var list: Array = [["Bucket", soil_bucket_m3 / maxf(float(earth.MAX_BUCKET_M3), 0.01), active_machine == 1]]
    if trailer_bin >= 0:
        list.append(["Trailer", float(earth.container_volume_m3(trailer_bin)) / TRAILER_TRAY_CAPACITY_M3,
            active_machine == 0 and _towed() == trailer])
    if tipper_bin >= 0:
        list.append(["Tipper", float(tipper.load_m3) / maxf(float(tipper.CAPACITY_M3), 0.01),
            active_machine == 0 and _towed() == tipper])
    fill_gauges.set_gauges(list)
    # Kept for anything that reads it, but not drawn: each gauge floats by
    # its own carrier instead.
    fill_gauges.visible = false
    var cam := get_viewport().get_camera_3d()
    var screen := get_viewport().get_visible_rect().size
    for g in list:
        var label: String = g[0]
        var gauge: Control = floating_gauges.get(label)
        if gauge == null:
            gauge = FILL_GAUGES.new()
            gauge.name = "Floating" + label
            gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
            fill_gauges.get_parent().add_child(gauge)
            floating_gauges[label] = gauge
        var anchor := _fill_anchor(label)
        var show: bool = float(g[1]) > 0.005 and cam != null and anchor != Vector3.INF \
            and not cam.is_position_behind(anchor) and cam.global_position.distance_to(anchor) < 60.0
        if show:
            gauge.set_gauges([g])
            var at := cam.unproject_position(anchor)
            show = Rect2(Vector2.ZERO, screen).grow(-20.0).has_point(at)
            gauge.position = at - Vector2(gauge.size.x * 0.5, gauge.size.y)
        gauge.visible = show

# Where a carrier's floating gauge hangs: a little over the soil in it.
func _fill_anchor(label: String) -> Vector3:
    match label:
        "Bucket":
            if digger != null and is_instance_valid(digger.bucket):
                return digger.bucket.global_position + Vector3.UP * 1.1
        "Trailer":
            if is_instance_valid(trailer) and is_instance_valid(trailer.tray):
                return trailer.tray.global_position + Vector3.UP * 1.6
        "Tipper":
            if tipper != null and is_instance_valid(tipper.tray):
                return tipper.tray.global_position + Vector3.UP * 1.6
    return Vector3.INF

# The body of the machine in hand, and of all three, for the map.
func machine_body() -> Node3D:
    var bodies := machine_bodies()
    return bodies[active_machine] if active_machine < bodies.size() else null

func machine_bodies() -> Array:
    return [tractor, digger.undercarriage if digger != null else null, car]

func _build_auger_stand() -> void:
    var at := Vector3(AUGER_STAND.x, earth.surface_height(AUGER_STAND), AUGER_STAND.z)
    var stand := StaticBody3D.new()
    stand.name = "AugerStand"
    add_child(stand)
    stand.global_position = at
    var top: float = float(AUGER.LENGTH_M) + 0.35
    var steel := StandardMaterial3D.new()
    steel.albedo_color = Color("#4f5558")
    steel.metallic = 0.4
    steel.roughness = 0.6
    var paint := StandardMaterial3D.new()
    paint.albedo_color = Color("#c8652a")
    paint.roughness = 0.7
    var bar := func(a: Vector3, b: Vector3, thick: float, mat: Material) -> void:
        var piece := MeshInstance3D.new()
        var box := BoxMesh.new()
        box.size = Vector3(thick, thick, a.distance_to(b))
        piece.mesh = box
        piece.material_override = mat
        var up := Vector3.UP if absf((b - a).normalized().y) < 0.95 else Vector3.RIGHT
        piece.transform = Transform3D(Basis.looking_at(b - a, up), (a + b) * 0.5)
        stand.add_child(piece)
    # Two A-frame ends on skids, a beam across the top the auger hangs from.
    for side: float in [-1.0, 1.0]:
        var x := side * 0.75
        bar.call(Vector3(x, 0.05, -0.55), Vector3(x, 0.05, 0.55), 0.1, steel)
        bar.call(Vector3(x, 0.05, -0.5), Vector3(x, top, 0.0), 0.08, paint)
        bar.call(Vector3(x, 0.05, 0.5), Vector3(x, top, 0.0), 0.08, paint)
        bar.call(Vector3(x, 0.9, -0.3), Vector3(x, 0.9, 0.3), 0.05, steel)
    bar.call(Vector3(-0.85, top + 0.05, 0.0), Vector3(0.85, top + 0.05, 0.0), 0.12, paint)
    var shape := CollisionShape3D.new()
    var hull := BoxShape3D.new()
    hull.size = Vector3(1.7, top + 0.15, 1.15)
    shape.shape = hull
    shape.position = Vector3(0.0, (top + 0.15) * 0.5, 0.0)
    stand.add_child(shape)
    # The auger itself, hung from the beam as it hangs from the pin.
    auger_parked = Node3D.new()
    auger_parked.name = "ParkedAuger"
    stand.add_child(auger_parked)
    auger_parked.position = Vector3(0.0, top, 0.0)
    for part in ["auger_drive.glb", "auger_rotor.glb"]:
        var model: Node3D = MODELS.instance(str(AUGER.DIR) + part)
        if model != null:
            auger_parked.add_child(model)

# Interlocking site blocks: a part-built wall to show what they do, and loose
# stock beside it to build with.
#
# The blocks go into `props`, which is the list the lifting strap searches and
# the list the surface friction and reset passes walk. That is the whole of the
# integration: a block is a loose load like the log and the crate, and
# everything that already works on those works on these without a special
# case anywhere.
func _build_block_bay() -> void:
    block_yard = BLOCK_YARD.new()
    block_yard.name = "InterlockingBlockYard"
    add_child(block_yard)
    _stock_block_bay()

# The starting layout, used both at startup and when the bay is cleared.
func _stock_block_bay() -> void:
    var full: Vector3 = BLOCK_KIT.size_of("Block_Full")
    # Two courses in a running bond, so the cross-link is there to see: the
    # upper blocks each bridge two below them.
    #
    # Stocked from the ground that is THERE rather than from y = 0, which is
    # 30 mm above the untouched soil and anything up to metres off a dug bay.
    # The 20 mm clearance is deliberate: a box made inside the heightfield's
    # contact margin is kicked sideways by several kilonewtons on its first
    # step (measured 6.8 to 7.2 kN at 4 mm, against 1.9 kN landing from
    # 20 mm), and the yard only interlocks a block once it has landed.
    var base: float = _ground_under(BLOCK_BAY, Vector2(full.x * 1.5, full.z * 0.5))
    for offset in [-full.x, 0.0, full.x]:
        block_yard.add_block("Block_Full",
            Vector3(BLOCK_BAY.x + offset, base + full.y * 0.5 + 0.02, BLOCK_BAY.z))
    for offset in [-full.x * 0.5, full.x * 0.5]:
        block_yard.add_block("Block_Full",
            Vector3(BLOCK_BAY.x + offset, base + full.y * 1.5 + 0.03, BLOCK_BAY.z))
    # Loose stock, one of each, a couple of metres clear of the wall.
    var along := 0.0
    for kind in BLOCK_KIT.SERIES:
        var size: Vector3 = BLOCK_KIT.size_of(kind)
        block_yard.add_block(kind,
            BLOCK_DROP + Vector3(0.0, size.y * 0.5 + 0.02, along))
        along -= size.z + 0.55
    _stock_extra_blocks()
    for block in block_yard.blocks:
        if not block in props:
            props.append(block)

# The highest the drawn ground stands anywhere under a footprint, so a block
# stood on it touches down without falling.
func _ground_under(centre: Vector3, half: Vector2) -> float:
    if earth == null or not earth.has_position(centre):
        return centre.y
    var top := -INF
    for ix in range(-4, 5):
        for iz in range(-2, 3):
            top = maxf(top, earth.surface_height_mesh(centre
                + Vector3(half.x * ix / 4.0, 0.0, half.y * iz / 2.0)))
    return top

func _stock_extra_blocks() -> void:
    # A fixed seed makes the yard reproducible on startup and after U resets it.
    # Five groups of twenty leave the machine and trailer approach lanes open.
    var rng := RandomNumberGenerator.new()
    rng.seed = 8042026
    var kinds: Array[String] = []
    for kind in BLOCK_KIT.SERIES:
        for _n in range(int(EXTRA_BLOCK_COUNTS[kind])):
            kinds.append(kind)
    kinds.shuffle()
    var slot := 0
    for centre in EXTRA_BLOCK_GROUPS:
        for within_group in range(20):
            if slot >= kinds.size():
                return
            var column := within_group % 4
            var row := int(within_group / 4)
            var kind: String = kinds[slot]
            var size: Vector3 = BLOCK_KIT.size_of(kind)
            var at := Vector3(
                centre.x + (float(column) - 1.5) * 2.0 + rng.randf_range(-0.10, 0.10),
                size.y * 0.5 + 0.03,
                centre.y + (float(row) - 2.0) * 2.0 + rng.randf_range(-0.10, 0.10))
            var yaw := float(rng.randi_range(0, 3)) * PI * 0.5
            block_yard.add_block(kind, at, yaw)
            slot += 1

# Keeping the site, and the one deliberate way to throw it away.
#
# Saving is automatic and quiet - every half minute and again on the way out,
# because a sandbox that asks you to remember to save is a sandbox that loses
# your afternoon. Forgetting is the opposite: F10 HELD for two seconds with
# the HUD counting down, and letting go cancels it. There is no tap-once path
# to wiping a dug site, on purpose.
# Save on the way out as well as on the clock, so closing the window does
# not cost whatever was done in the last half minute.
func _notification(what: int) -> void:
    # The window closing, and nothing else.
    #
    # This also listened for PREDELETE, which fires while the node is being
    # torn down - the blocks have already left the tree by then, so reading
    # their transforms logs an error for every one of them. Any test that
    # frees a world hit it too.
    if what != NOTIFICATION_WM_CLOSE_REQUEST:
        return
    if not smoke and _playing() and earth != null and is_instance_valid(earth)             and is_inside_tree():
        MEMORY.save_site(earth, block_yard, _damage_record(), _shed_record())

# A headless run never writes the player's site.
#
# The autosave fired during the headless gates, so one test's world wrote a
# save and a later test's world loaded it - props placed for flat ground
# arrived over a trench somebody else had dug and fell the full ten metres to
# bedrock. Tests that genuinely want the memory call site_memory.gd directly.
static func _playing() -> bool:
    return DisplayServer.get_name() != "headless"

func _update_site_memory(delta: float) -> void:
    if not _playing():
        return
    site_saved_clock += delta
    if site_saved_clock >= 30.0:
        site_saved_clock = 0.0
        if MEMORY.save_site(earth, block_yard, _damage_record(), _shed_record()):
            site_status = "Site saved"
    if Input.is_key_pressed(KEY_F10):
        site_forget_held += delta
        if site_forget_held >= SITE_FORGET_HOLD_S:
            site_forget_held = 0.0
            _forget_site()
        else:
            site_status = "Hold F10 to wipe the site: %.1fs" % (
                SITE_FORGET_HOLD_S - site_forget_held)
    elif site_forget_held > 0.0:
        site_forget_held = 0.0
        site_status = "Wipe cancelled"

# Throws the remembered site away and rebuilds the ground as it ships.
func _forget_site() -> void:
    MEMORY.forget()
    if digger.strap != null:
        digger.strap.release()
    if block_yard != null:
        block_yard.release_all()
        for block in block_yard.blocks.duplicate():
            if is_instance_valid(block):
                props.erase(block)
                start_state.erase(block)
        block_yard.clear_all()
        block_yard.series_index = 0
    earth.reset_ground()
    if block_yard != null:
        _stock_block_bay()
        for block in block_yard.blocks:
            if is_instance_valid(block):
                start_state[block] = block.global_transform
    site_status = "Site wiped back to new"
    print("SITE_MEMORY wiped")

func _spawn_block() -> String:
    if block_yard == null:
        return ""
    var made: RigidBody3D = block_yard.spawn_next(
        BLOCK_DROP + Vector3(0.0, 1.60, 2.2))
    if made == null:
        return "Block bay full at %d — clear some with U" % block_yard.MAX_BLOCKS
    props.append(made)
    return "Dropped a %s (%.0f kg) on the block bay" % [
        made.get_meta("block_kind", "block").replace("Block_", ""), made.mass]

# Takes every block away and puts the starting wall and stock back. The strap
# is released first: a block cut loose while still pinned to the bucket leaves
# the machine holding a constraint to a freed body.
func _clear_blocks() -> String:
    if block_yard == null:
        return ""
    if digger.strap != null and digger.strap.is_coupled() \
            and block_yard.is_block(digger.strap.partner):
        digger.strap.release()
    block_yard.release_all()
    var gone := 0
    for block in block_yard.blocks.duplicate():
        if is_instance_valid(block):
            props.erase(block)
            prop_surfaces.erase(block.get_instance_id())
            start_state.erase(block)
            block.queue_free()
            gone += 1
    block_yard.blocks.clear()
    block_yard.series_index = 0
    _stock_block_bay()
    # The restored bay joins the F8 snapshot where the cleared one left it.
    # Without this, clearing the bay quietly took the blocks out of the global
    # reset for the rest of the session: F8 would put every machine back and
    # leave the new wall wherever it had been knocked to.
    for block in block_yard.blocks:
        if is_instance_valid(block):
            start_state[block] = block.global_transform
    return "Cleared %d blocks and reset the bay" % gone

func _build_environment() -> void:
    var sun := DirectionalLight3D.new()
    sun.name = "WarmAfternoonKeyLight"
    sun.rotation_degrees = Vector3(-31, -38, 0)
    # Golden, and soft-edged. Shadows from a low late sun have a
    # penumbra; a hard-edged shadow map reads as a render, not a painting.
    sun.light_color = Color("#ffd49a")
    sun.light_energy = 1.22
    sun.shadow_enabled = true
    sun.shadow_blur = 1.1
    # Two splits out to 70 m instead of the default four to 100 m. Every
    # split is another pass over everything that casts, and past 70 m a
    # fence's or a tree's shadow is a few pixels the painting does not need;
    # the machines and the dig are always well inside it.
    sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
    sun.directional_shadow_max_distance = 70.0
    add_child(sun)
    sun_light = sun
    var world := WorldEnvironment.new()
    var env := Environment.new()
    env.background_mode = Environment.BG_SKY
    env.sky = ART.BACKDROP.make_sky()
    # The shadow side is COOL. Painted landscapes put blue-violet in the
    # shade and gold in the light, and that temperature split carries far
    # more of the look than any texture. Part sky, part a fixed soft blue.
    env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    env.ambient_light_color = Color("#8ea4d8")
    env.ambient_light_sky_contribution = 0.55
    env.ambient_light_energy = 0.42
    # Air between the camera and the far side of the yard. The painted
    # backdrop already carries its own distance and is fog_disabled, so this
    # only softens the near world into it.
    env.fog_enabled = true
    env.fog_light_color = Color("#b9cbe0")
    # Light: in the painting the timber stays dark green across the middle
    # distance and only the far ranges go blue, which the backdrop draws.
    env.fog_density = 0.0005
    env.fog_aerial_perspective = 0.35
    env.fog_sky_affect = 0.0
    # A gentle bloom on sunlit highlights and the sky: the slight glow that
    # makes a painted afternoon look warm rather than clinical.
    env.glow_enabled = true
    env.glow_intensity = 0.35
    env.glow_strength = 1.0
    env.glow_bloom = 0.03
    env.glow_hdr_threshold = 1.0
    # Screen, not soft light: soft light also deepens the darks, which
    # turned the dug ground to mud.
    env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
    # Filmic rather than linear, and graded. Against the concept art the
    # machine rendered as pale salmon where the painting has a deep saturated
    # orange-red, and the whole image sat in a narrow band of middle values
    # with no real darks. A linear tone map is most of that: it clips the
    # highlights flat and leaves nothing for the shadow end, so a saturated
    # albedo under a bright sky washes out. Filmic rolls the highlights off
    # and gives the darks somewhere to go; the exposure comes down slightly
    # to stop the sky blowing out, and saturation and contrast come up to
    # meet the painting.
    env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    env.tonemap_exposure = 0.88
    env.tonemap_white = 2.6
    env.adjustment_enabled = true
    env.adjustment_brightness = 1.0
    env.adjustment_saturation = 1.02
    env.adjustment_contrast = 1.06
    world.environment = env
    add_child(world)
    world_env = env
    camera = Camera3D.new()
    camera.name = "PaintedFollowCamera"
    add_child(camera)
    camera.current = true
    camera.fov = 65.0
    camera.far = 2800.0
    camera.position = tractor.position + Vector3(7, 5, 8)

# Rolling paddocks, walls, trees and farm buildings past the yard. It reads
# the ground, so it is built once the earthworks are. See countryside.gd.
func _build_countryside() -> void:
    countryside = COUNTRYSIDE.new()
    countryside.name = "Countryside"
    countryside.earth = earth
    add_child(countryside)

# The rear grader blade, parked on its leg and plate. See rear_blade.gd.
# The water on the ground (water.gd) and the weather that feeds it
# (weather.gd). The machines are told to it so they wade, float and throw
# spray; the bucket and the blade splash going in and drip coming out.
func _build_water() -> void:
    water = WATER.new()
    water.name = "Water"
    water.earth = earth
    earth.add_child(water)
    earth.water = water
    water.add_body(digger.undercarriage, 0.55, 1.6)
    water.add_body(tractor, 0.20, 1.0)
    if car != null:
        water.add_body(car, 0.25, 1.2)
    water.add_body(trailer, 0.35, 1.0)
    if rear_blade != null:
        water.add_body(rear_blade, 0.15, 0.8)
    # What the water banks up against: the loose props and blocks (read
    # from the list as it grows), and the buildings, tanks and trunks that
    # stand in the world.
    water.loose = props
    if countryside != null:
        for body in countryside.solid.get_children():
            if body is StaticBody3D:
                water.add_obstacle(body)
    weather = WEATHER.new()
    weather.name = "Weather"
    weather.env = world_env
    weather.sun = sun_light
    weather.sky_material = world_env.sky.sky_material as ShaderMaterial
    weather.soil_material = earth.terrain_mesh.material_override as ShaderMaterial
    weather.water = water
    weather.countryside = countryside
    weather.camera = camera
    weather.earth = earth
    # Tests get the weather they ask for, and nothing by surprise.
    weather.auto = not smoke and DisplayServer.get_name() != "headless"
    add_child(weather)

func _build_animals() -> void:
    animals = ANIMALS.new()
    animals.name = "Animals"
    animals.earth = earth
    animals.water = water
    animals.countryside = countryside
    animals.watch = [digger.undercarriage, tractor, trailer]
    if car != null:
        animals.watch.append(car)
    if tipper != null:
        animals.watch.append(tipper)
    animals.weather = weather
    add_child(animals)
    # A beast run into knocks the vehicle about (see _on_beast_hit).
    animals.beast_hit.connect(_on_beast_hit)
    # The same machines open the countryside's gates as they come up.
    if countryside != null:
        countryside.machines = animals.watch

# ------------------------------------------------------------------ mowing

func _build_mowing() -> void:
    long_grass = LONG_GRASS.new()
    long_grass.name = "SouthPaddockLongGrass"
    add_child(long_grass)
    long_grass.setup(MOWING_JOB.PADDOCK, _ground_y)
    mower = MOWER_DECK.new()
    mower.name = "MowerDeck"
    add_child(mower)
    if not mower.build(tractor, long_grass, _ground_y):
        mower.queue_free()
        mower = null
    else:
        var at := MOWING_JOB.DECK_START
        mower.park(Vector3(at.x, 0.0, at.y), MOWING_JOB.START_YAW)
    mowing = MOWING_JOB.new()
    mowing.name = "MowingJob"
    mowing.grass = long_grass
    mowing.deck = mower
    add_child(mowing)
    tractor_controls = B7100_CONTROLS.new()
    tractor_controls.name = "B7100Controls"
    add_child(tractor_controls)
    var moving: int = tractor_controls.attach(tractor)
    print("LANDWORKS_MOWING paddock_cells=", long_grass.cols * long_grass.rows,
        " deck=", mower != null, " tractor_controls=", moving)

func _ground_y(x: float, z: float) -> float:
    if earth != null and earth.has_position(Vector3(x, 0.0, z)):
        return earth.surface_height_mesh(Vector3(x, 0.0, z))
    if countryside != null:
        return countryside.ground(x, z)
    return 0.0

# Every job there is, grading ones first, as [name, kind, index].
func _all_jobs() -> Array:
    var out: Array = []
    for k in GRADING.JOBS.size():
        out.append([str(GRADING.JOBS[k]["name"]), "grading", k])
    if mowing != null:
        out.append([MOWING_JOB.NAME, "mowing", 0])
    return out

func _current_job() -> int:
    if mowing != null and mowing.active:
        return GRADING.JOBS.size()
    return grading.job_index if grading != null else 0

func _menu_items() -> Array:
    if not site_menu_jobs:
        return SITE_MENU
    var items: Array = []
    var jobs := _all_jobs()
    for k in jobs.size():
        items.append(["%s%s" % [jobs[k][0], "   (now)" if k == _current_job() else ""], "job:%d" % k])
    items.append(["Back", "back"])
    return items

func _pick_job(which: int) -> void:
    var jobs := _all_jobs()
    if jobs.is_empty():
        return
    var job: Array = jobs[posmod(which, jobs.size())]
    if job[1] == "grading":
        if mowing != null:
            mowing.stop()
        if grading != null:
            grading.start_job(int(job[2]))
        hook_status = "Job: %s" % job[0]
    else:
        _start_mowing()

func _next_job() -> void:
    _pick_job(_current_job() + 1)

# The mowing job: long grass again, the deck on the ground at the gate, and
# the tractor in the yard facing it with nothing on behind.
func _start_mowing() -> void:
    if grading != null:
        grading.stand_down()
    mowing.start()
    if hitch_coupler != null and hitch_coupler.is_coupled():
        hitch_coupler.release()
    if rear_blade != null and rear_blade.coupled:
        rear_blade.release()
    var at := MOWING_JOB.TRACTOR_START
    var ground := _ground_y(at.x, at.y)
    tractor.global_transform = Transform3D(Basis(Vector3.UP, MOWING_JOB.START_YAW), Vector3(at.x, ground + 0.78, at.y))
    tractor.linear_velocity = Vector3.ZERO
    tractor.angular_velocity = Vector3.ZERO
    tractor.force_update_transform()
    if mower != null:
        var deck_at := MOWING_JOB.DECK_START
        mower.clear_for_teleport()
        mower.park(Vector3(deck_at.x, 0.0, deck_at.y), MOWING_JOB.START_YAW)
        mower.armed = true
    if rear_blade != null:
        rear_blade.lift = 0.0
    _select_machine(0)
    hook_status = "Mowing: drive over the deck to pick it up, %s or Space starts the blades" % pad.human_for("auger_run")

func _deck_on() -> bool:
    return mower != null and mower.mounted

# Anything that could be under the deck: cattle and hens, where they stand.
func _mower_beasts() -> Array:
    var out: Array = []
    if animals == null or mower == null or not mower.mounted:
        return out
    var here := Vector2(tractor.global_position.x, tractor.global_position.z)
    for beast in animals.herd:
        var at: Vector2 = beast["pos"]
        if at.distance_to(here) < 3.0:
            out.append([at, "cow" if beast["kind"] == "cattle" else str(beast["kind"])])
    if animals.poultry != null:
        for bird in animals.poultry.birds:
            var at: Vector2 = bird["pos"]
            if at.distance_to(here) < 3.0:
                out.append([at, "hen"])
    return out

func _update_mowing(delta: float) -> void:
    if mower == null:
        return
    if rear_blade != null:
        mower.lift_m = rear_blade.lift
    if weather != null:
        mower.dryness = clampf(0.45 - float(weather.wet) * 0.8, 0.0, 1.0)
    mower.step(delta, _mower_beasts())
    if not mower.mounted and mower.try_pickup(false):
        hook_status = "Deck on - %s or Space starts the blades, Q/E or D-pad lifts it" % pad.human_for("auger_run")
    if tractor_controls != null:
        tractor_controls.pto = mower.mounted and mower.pto_on
    # Cattle grazing the long grass take the tops off it, slowly.
    graze_clock += delta
    if graze_clock >= 1.0 and animals != null and long_grass != null:
        graze_clock = 0.0
        for beast in animals.herd:
            if beast["kind"] == "cattle" and beast["state"] == "graze" and long_grass.contains(beast["pos"]):
                var head: Vector2 = Vector2(beast["pos"]) + Vector2(sin(float(beast["heading"])), cos(float(beast["heading"]))) * 0.9
                long_grass.graze(head, 0.4, 0.015)

func _build_rear_blade() -> void:
    rear_blade = REAR_BLADE.new()
    rear_blade.name = "RearGraderBlade"
    add_child(rear_blade)
    var ground := _ground_under(REAR_BLADE_PARK + Vector3(0, 0, 0.6), Vector2(0.8, 0.6))
    rear_blade.global_position = Vector3(REAR_BLADE_PARK.x,
        ground - REAR_BLADE.PLATE_BOTTOM + 0.02, REAR_BLADE_PARK.z)
    three_point = THREE_POINT_ART.new()
    three_point.name = "ThreePointLinkage"
    tractor.add_child(three_point)
    _pose_three_point()

func _pose_three_point() -> void:
    if three_point == null:
        return
    if rear_blade != null and rear_blade.coupled:
        three_point.pose(tractor.to_local(rear_blade.hitch_world()),
            tractor.to_local(rear_blade.to_global(THREE_POINT_ART.TOP_CLEVIS)))
    else:
        var lift: float = rear_blade.lift if rear_blade != null else 0.0
        var ends := THREE_POINT_LOCAL + Vector3(0, lift, 0)
        # Nothing on: the top link swings down and hangs in its keeper.
        three_point.pose(ends, three_point.TOP_PIVOT + Vector3(0, -0.30, 0.30))

func _update_rear_blade(delta: float) -> void:
    if rear_blade == null:
        return
    var trailer_on: bool = hitch_coupler != null and hitch_coupler.is_coupled()
    var lifting := 0.0
    if active_machine == 0 and not smoke:
        lifting = float(Input.is_key_pressed(KEY_Q)) - float(Input.is_key_pressed(KEY_E))
        # Up/down on the D-pad work the linkage while the blade or the
        # mower deck is on it.
        if rear_blade.coupled or _deck_on():
            lifting = clampf(lifting + pad.value("blade_up") - pad.value("blade_down"), -1.0, 1.0)
    if lifting != 0.0 or not rear_blade.get_meta("scripted_lift", false):
        rear_blade.lift_command = lifting
    if tractor_controls != null:
        tractor_controls.lift_command = lifting
    rear_blade.step(tractor, THREE_POINT_LOCAL, trailer_on, delta)
    # The lift arms raise the mid-mount deck through its lift links whether
    # or not anything is on the three-point.
    if not rear_blade.coupled and _deck_on():
        rear_blade.lift = clampf(rear_blade.lift + rear_blade.lift_command * rear_blade.LIFT_RATE_MPS * delta,
            rear_blade.LIFT_MIN, rear_blade.LIFT_MAX)
    rear_blade.cut(earth, tractor.last_hst_power_limit_n, soil_settle_ticks > 0)
    _pose_three_point()

func _build_fx() -> void:
    lip_dust = DUST.make("BucketLipDust", 0.7)
    dump_dust = DUST.make("DischargeDust", 0.9)
    track_dust = DUST.make("TrackDust", 0.8)
    wheel_dust = DUST.make("WheelDust", 0.6)
    blade_dust = DUST.make("RearBladeDust", 0.8)
    for plume in [lip_dust, dump_dust, track_dust, wheel_dust, blade_dust]:
        add_child(plume)
    # The Durham Park Machine Audio pack when it is there; the synthesiser
    # (machine_audio.gd) otherwise.
    if ResourceLoader.exists(SOUND.PACK_DIR + "excavator_engine_idle_loop.ogg"):
        digger_voice = SOUND.new()
        digger_voice.name = "ExcavatorVoice"
        digger_voice.machine = "excavator"
        digger.upper.add_child(digger_voice)
        digger_voice.anchors = {"track_": digger.undercarriage, "bucket_": digger.bucket,
            "auger_": digger.stick, "hydraulic_aux": digger.stick,
            "dozer_": digger.get("dozer_blade") if digger.get("dozer_blade") != null else digger.undercarriage}
        tractor_voice = SOUND.new()
        tractor_voice.name = "TractorVoice"
        tractor_voice.machine = "tractor"
        tractor.add_child(tractor_voice)
        var trailer_anchor: Node3D = tipper if tipper != null else trailer
        if trailer_anchor != null:
            tractor_voice.anchors = {"trailer_": trailer_anchor}
        if car != null:
            car_voice = SOUND.new()
            if car_voice.has_clip("car_engine_idle_loop"):
                car_voice.name = "CarVoice"
                car_voice.machine = "car"
                car.add_child(car_voice)
            else:
                car_voice.free()
                car_voice = null
        print("MACHINE_SOUND pack=Durham Park Machine Audio v1")
        return
    digger_voice = VOICE.new()
    digger_voice.name = "ExcavatorVoice"
    digger_voice.cylinders = 4
    digger.upper.add_child(digger_voice)
    tractor_voice = VOICE.new()
    tractor_voice.name = "TractorVoice"
    # A three-cylinder Kubota, no service hydraulics worth hearing, wheels.
    tractor_voice.cylinders = 3
    tractor_voice.has_hydraulics = false
    tractor_voice.has_tracks = false
    tractor.add_child(tractor_voice)

# What the ground at a point gives up as dust: its kind, and how bare it is.
# Grass holds the soil down.
func _ground_dust(at: Vector3) -> Array:
    if not earth.has_position(at):
        return ["topsoil", 0.0]
    var cell: Vector2i = earth._index_from_world(at)
    var id: int = earth._idx(cell.x, cell.y)
    var cover: float = earth._grass_cover(cell.x, cell.y, id, earth._cell_normal(cell.x, cell.y))
    return [earth._surface_kind(id), 1.0 - cover]

func _dust_tint(kind: String) -> Color:
    return earth.SOIL_TYPES[kind]["tint"] if earth.SOIL_TYPES.has(kind) else Color("#b39a78")

func _update_fx(delta: float) -> void:
    if lip_dust == null or delta <= 0.0:
        return
    # Cut at the lip, in m3/s. A bucketful a minute is about 0.02.
    var lip: Vector3 = digger.bucket.to_global(_cutting_edge_local())
    var cut_rate := maxf(0.0, maximum_excavated_m3 - _fx_cut_m3) / delta
    _fx_cut_m3 = maximum_excavated_m3
    var cut_kind: String = soil_bucket_material if soil_bucket_material != "" else "topsoil"
    lip_dust.global_position = lip + Vector3.UP * 0.15
    lip_dust.raise(cut_rate / 0.03, cut_kind, _dust_tint(cut_kind))
    # Discharge raises its dust where it lands, not at the lip.
    var dump_rate := maxf(0.0, maximum_dumped_m3 - _fx_dump_m3) / delta
    _fx_dump_m3 = maximum_dumped_m3
    if earth.has_position(lip):
        dump_dust.global_position = Vector3(lip.x, earth.surface_height(lip) + 0.2, lip.z)
    dump_dust.raise(dump_rate / 0.05, cut_kind, _dust_tint(cut_kind))
    # Tracks over bare ground. Behind the machine, where the plates lift off.
    var under: RigidBody3D = digger.undercarriage
    # Ground speed: settling onto the ground, or bouncing on it, is not travel.
    var speed: float = Vector2(under.linear_velocity.x, under.linear_velocity.z).length()
    var rear: Vector3 = under.global_position - under.global_basis.z * 1.5
    var ground := _ground_dust(rear)
    track_dust.global_position = rear + Vector3.UP * 0.1
    track_dust.raise(speed / 1.4 * float(ground[1]), str(ground[0]), _dust_tint(str(ground[0])))
    var wheel_speed: float = Vector2(tractor.linear_velocity.x, tractor.linear_velocity.z).length()
    var behind: Vector3 = tractor.global_position - tractor.global_basis.z * 1.0
    var under_wheels := _ground_dust(behind)
    wheel_dust.global_position = Vector3(behind.x, behind.y - 0.5, behind.z)
    wheel_dust.raise(wheel_speed / 4.0 * float(under_wheels[1]),
        str(under_wheels[0]), _dust_tint(str(under_wheels[0])))
    if rear_blade != null:
        var blade_edge: Vector3 = rear_blade.edge_world()
        blade_dust.global_position = blade_edge + Vector3.UP * 0.2
        var blade_kind: String = str(_ground_dust(blade_edge)[0])
        blade_dust.raise(rear_blade.last_cut_force_n / 1500.0, blade_kind, _dust_tint(blade_kind))
    _update_voices(delta)

func _update_voices(delta: float) -> void:
    if digger_voice == null:
        return
    if digger_voice is SOUND:
        _update_pack_voices(delta)
        return
    # Kubota auto-idle: on any lever or track the engine goes to work speed,
    # and after a few seconds of nothing it drops back to idle.
    var busy := false
    for key in ["boom", "stick", "bucket", "slew", "left_track", "right_track"]:
        if absf(float(digger.cab_commands.get(key, 0.0))) > 0.05:
            busy = true
    _digger_quiet_s = 0.0 if busy else _digger_quiet_s + delta
    var state: Dictionary = digger.hydraulic_state
    var power_kw: float = float(state.get("hydraulic_power_kw", 0.0))
    var digger_load := clampf(power_kw / 55.0, 0.0, 1.0)
    var work_rpm := 2000.0 if _digger_quiet_s < 3.0 else 1150.0
    digger_voice.rpm = work_rpm - 220.0 * digger_load
    digger_voice.load = digger_load
    digger_voice.pressure_mpa = float(state.get("pressure_mpa", 2.0))
    digger_voice.flow_lpm = float(state.get("flow_lpm", 0.0))
    digger_voice.travel_mps = digger.undercarriage.linear_velocity.length()
    digger_voice.volume_db = -3.0 if active_machine == 1 else -14.0
    var tractor_rpm: float = float(tractor.engine_rpm)
    var tractor_load := clampf(absf(float(tractor.throttle_request)), 0.0, 1.0)
    if rear_blade != null:
        tractor_load = maxf(tractor_load, clampf(rear_blade.last_cut_force_n / T.DRIVE_FORCE, 0.0, 1.0))
    tractor_voice.rpm = lerpf(950.0, tractor_rpm, 0.35 + 0.65 * tractor_load)
    tractor_voice.load = tractor_load * 0.8
    tractor_voice.volume_db = -3.0 if active_machine == 0 else -14.0

# Rising edge: true the tick a condition first holds, and remembered.
func _snd_edge(key: String, now: bool) -> bool:
    var was: bool = bool(_snd.get(key, false))
    _snd[key] = now
    return now and not was

# An event sound: fires when the condition starts, and re-arms only once it
# has been clear for REARM_S, so a rate flickering about its threshold (a
# pour, a scrape, a bucket bouncing on its contact) is one sound, not six.
const SND_REARM_S := 0.5
func _snd_event(key: String, now: bool) -> bool:
    var clock: float = float(_snd.get("clock", 0.0))
    if now:
        _snd[key + "_seen"] = clock
        if bool(_snd.get(key, false)):
            return false
        _snd[key] = true
        return true
    if clock - float(_snd.get(key + "_seen", -INF)) > SND_REARM_S:
        _snd[key] = false
    return false

func _snd_rate(key: String, total: float, delta: float) -> float:
    var rate := maxf(0.0, total - float(_snd.get(key, total))) / maxf(delta, 1e-6)
    _snd[key] = total
    return rate

# The ground under a point as one of the pack's three surfaces, with how
# much of it is grass: grass where it is grassed, gravel on gravel, rock and
# dry hardpack, mud on clay and on anything once it is wet.
func _snd_surface(at: Vector3) -> Array:
    var ground := _ground_dust(at)
    var kind: String = str(ground[0])
    var bare: float = float(ground[1])
    var wet: float = float(earth.get("wetness")) if earth.get("wetness") != null else 0.0
    var hard := "mud" if kind == "clay" or wet > 0.4 else "gravel"
    return [hard, bare]

# Every layer of the Durham Park Machine Audio pack, set from what each
# machine is doing this tick (machine_sound_pack.gd smooths and plays it).
func _update_pack_voices(delta: float) -> void:
    var focus_db := 0.0
    var away_db := -11.0
    # --- excavator ---
    var dv = digger_voice
    dv.volume_db = focus_db if active_machine == 1 else away_db
    var commands: Dictionary = digger.cab_commands
    var busy := false
    for key in ["boom", "stick", "bucket", "slew", "left_track", "right_track"]:
        if absf(float(commands.get(key, 0.0))) > 0.05:
            busy = true
    _digger_quiet_s = 0.0 if busy else _digger_quiet_s + delta
    var state: Dictionary = digger.hydraulic_state
    var power_kw: float = float(state.get("hydraulic_power_kw", 0.0))
    var digger_load := clampf(power_kw / 55.0, 0.0, 1.0)
    var working := _digger_quiet_s < 3.0
    var work_rpm := 2000.0 if working else 1150.0
    # Engine start on the first tick: key, crank, catch - the loops come in
    # under its tail.
    var since: float = float(_snd.get("clock", 0.0)) + delta
    _snd["clock"] = since
    if _snd_edge("started", true):
        dv.fire("key_switch", 0.8)
        dv.fire("engine_start", 1.0)
        tractor_voice.fire("key_switch", 0.5)
        tractor_voice.fire("engine_start", 0.7)
    var running := clampf((since - 2.4) / 1.0, 0.0, 1.0)
    # Kubota auto-idle stepping the revs up and back: the throttle sound.
    if _snd_edge("work_rpm", working) and since > 4.0:
        dv.fire("throttle_up", 0.7)
    if _snd_edge("idle_rpm", not working) and since > 4.0:
        dv.fire("throttle_down", 0.7)
    dv.set_engine((work_rpm - 220.0 * digger_load) * lerpf(0.75, 1.0, running), digger_load * running)
    if running < 1.0:
        for band in ["idle", "low", "mid", "high", "load"]:
            var id: String = dv.clip("engine_%s_loop" % band)
            if dv.targets.has(id):
                dv.targets[id] = float(dv.targets[id]) * running
    # Hydraulic services: each its own layer while its control is worked,
    # as loud as the lever and the pressure behind it.
    var pressure: float = float(state.get("pressure_mpa", 2.0))
    var push := 0.55 + 0.45 * clampf(pressure / 29.4, 0.0, 1.0)
    var service := {"boom": ["hydraulic_boom_raise_loop", "hydraulic_boom_lower_loop"],
        "stick": ["hydraulic_stick_out_loop", "hydraulic_stick_in_loop"],
        "bucket": ["hydraulic_bucket_curl_loop", "hydraulic_bucket_dump_loop"]}
    for key in service:
        var command: float = float(commands.get(key, 0.0))
        dv.set_layer(service[key][0], maxf(command, 0.0) * push)
        dv.set_layer(service[key][1], maxf(-command, 0.0) * push)
    dv.set_layer("hydraulic_slew_loop", absf(float(commands.get("slew", 0.0))) * push)
    for pair in [["blade", "hydraulic_dozer_blade_loop"], ["offset", "hydraulic_boom_swing_loop"]]:
        var angle: float = float(digger.target_angles.get(pair[0], 0.0))
        var moving: float = absf(angle - float(_snd.get("t_" + pair[0], angle))) / maxf(delta, 1e-6)
        _snd["t_" + pair[0]] = angle
        dv.set_layer(pair[1], clampf(moving / 0.25, 0.0, 1.0) * push)
    # Relief: only while a worked service is held at the stop. Its end is
    # the valve letting go.
    var relieving := busy and pressure > 0.93 * 29.4
    dv.set_layer("hydraulic_relief_loop", 1.0 if relieving else 0.0)
    if _snd_edge("relief_end", not relieving) and _snd.has("relieved"):
        dv.fire("hydraulic_release", 0.6)
    if relieving:
        _snd["relieved"] = true
    # Tracks: the running gear, a pivot's scrub, and one ground surface.
    var under: RigidBody3D = digger.undercarriage
    var ground_speed: float = Vector2(under.linear_velocity.x, under.linear_velocity.z).length()
    var forward_speed: float = under.linear_velocity.dot(-under.global_basis.z)
    var travel := clampf(ground_speed / 1.4, 0.0, 1.0)
    var left: float = float(commands.get("left_track", 0.0))
    var right: float = float(commands.get("right_track", 0.0))
    var turning := clampf(absf(left - right) * 0.5, 0.0, 1.0)
    dv.set_layer("track_travel_loop", travel, 0.85 + 0.3 * travel)
    dv.set_layer("track_turn_loop", turning * clampf(travel * 2.0 + absf(float(under.angular_velocity.y)), 0.0, 1.0))
    var surface := _snd_surface(under.global_position)
    var moving_ground := clampf(travel * 1.5, 0.0, 1.0)
    dv.set_layer("track_grass_loop", moving_ground * (1.0 - float(surface[1])))
    dv.set_layer("track_%s_loop" % surface[0], moving_ground * float(surface[1]))
    if _snd_event("tracking", ground_speed > 0.12 and (absf(left) + absf(right)) > 0.05):
        dv.fire("track_clunk", 0.7)
    dv.set_layer("common_reverse_beep_loop", 1.0 if forward_speed < -0.12 and (left + right) < -0.1 else 0.0)
    # The bucket: teeth in the ground, the bucket meeting it, the load going.
    var lip: Vector3 = digger.bucket.to_global(_cutting_edge_local())
    var lip_kind: String = str(_ground_dust(lip)[0])
    var cut_rate := _snd_rate("cut", maximum_excavated_m3, delta)
    var scraping := clampf(cut_rate / 0.03, 0.0, 1.0)
    var rock := lip_kind == "rock" or float(earth.get("last_cut_force_n")) > 60000.0
    dv.set_layer("bucket_scrape_rock_loop", scraping if rock else 0.0)
    dv.set_layer("bucket_scrape_soil_loop", 0.0 if rock else scraping)
    var bearing := bucket_ground_force_n
    if _snd_event("bucket_down", bearing > 2500.0) and since > 1.0:
        dv.fire("bucket_rock_hit" if rock else "bucket_ground_contact",
            clampf(0.4 + bearing / 40000.0, 0.4, 1.2), lip)
    var dump_rate := _snd_rate("dumped", maximum_dumped_m3, delta)
    if _snd_event("dumping", dump_rate > 0.02):
        var dump_kind := "bucket_gravel_dump" if soil_bucket_material == "gravel" else (
            "bucket_mud_release" if soil_bucket_material == "clay" else "bucket_soil_dump")
        dv.fire(dump_kind, clampf(0.5 + soil_bucket_m3, 0.5, 1.3), lip)
    var at_dump_stop: bool = float(commands.get("bucket", 0.0)) < -0.5 and \
        float(digger._joint_angle("bucket")) > 0.66 and soil_bucket_m3 < 0.01
    if _snd_event("empty_shake", at_dump_stop):
        dv.fire("bucket_empty_dump", 0.8, lip)
    # The auger: its motor while it turns, the boring while it is in soil,
    # the spoil coming off, and the hitch locking it on or off.
    if auger != null:
        var spin: float = absf(float(auger.rpm)) / float(auger.MAX_RPM)
        var boring := _snd_rate("bored", float(auger.bored_m3), delta) > 0.0005 or float(auger.push_n) > 0.0
        dv.set_layer("hydraulic_aux_auger_loop", clampf(spin, 0.0, 1.0) if auger.mounted else 0.0)
        dv.set_layer("auger_boring_loop", clampf(spin, 0.3, 1.0) if auger.mounted and boring else 0.0)
        if _snd_event("auger_spoil", _snd_rate("spoiled", float(auger.spoiled_m3), delta) > 0.002):
            dv.fire("auger_soil_release", 0.8, auger.tip())
        if _snd.has("auger_on") and bool(_snd["auger_on"]) != bool(auger.mounted):
            dv.fire("quick_hitch_lock", 0.9)
        _snd["auger_on"] = bool(auger.mounted)
    # The grab: its jaws on the bucket circuit's whine (the lever's own
    # layers, above), the rotator's motor on the aux circuit, the relief valve
    # blowing off while the clamp is held hard, and steel meeting what it
    # bites on.
    if grab != null:
        if grab.mounted:
            dv.set_layer("hydraulic_aux_auger_loop", clampf(float(grab.rotate_rate) / float(grab.ROTATE_RADS), 0.0, 1.0))
            if float(grab.squeeze) > 0.85 and absf(float(digger.grab_cmd)) > 0.1:
                dv.set_layer("hydraulic_relief_loop", 1.0)
            if grab.bit:
                dv.fire("bucket_rock_hit", 0.7, grab.throat())
        if _snd.has("grab_on") and bool(_snd["grab_on"]) != bool(grab.mounted):
            dv.fire("quick_hitch_lock", 0.9)
        _snd["grab_on"] = bool(grab.mounted)
    dv.step(delta)

    # --- tractor ---
    var tv = tractor_voice
    tv.volume_db = focus_db if active_machine == 0 else away_db
    var tractor_rpm: float = float(tractor.engine_rpm)
    var throttle: float = float(tractor.throttle_request)
    var tractor_load := clampf(absf(throttle), 0.0, 1.0)
    if rear_blade != null:
        tractor_load = maxf(tractor_load, clampf(rear_blade.last_cut_force_n / T.DRIVE_FORCE, 0.0, 1.0))
    tv.set_engine(lerpf(950.0, tractor_rpm, 0.35 + 0.65 * tractor_load) * lerpf(0.75, 1.0, running),
        tractor_load * 0.8 * running)
    if running < 1.0:
        for band in ["idle", "low", "mid", "high", "load"]:
            var id: String = tv.clip("engine_%s_loop" % band)
            if tv.targets.has(id):
                tv.targets[id] = float(tv.targets[id]) * running
    var kmh: float = float(tractor.speed_kmh)
    var roll := clampf(absf(kmh) / 14.5, 0.0, 1.0)
    # HST: forward and reverse never together. The selector clunks when the
    # pedal changes direction.
    var direction := signf(throttle) if absf(throttle) > 0.05 else float(_snd.get("hst_dir", 1.0))
    if absf(throttle) > 0.05 and direction != float(_snd.get("hst_dir", direction)):
        tv.fire("gear_selector", 0.7)
    _snd["hst_dir"] = direction
    var drive := clampf(0.25 * absf(throttle) + roll, 0.0, 1.0) if (absf(throttle) > 0.05 or roll > 0.03) else 0.0
    tv.set_layer("hst_forward_loop", drive if direction > 0.0 else 0.0, 0.9 + 0.2 * roll)
    tv.set_layer("hst_reverse_loop", drive if direction < 0.0 else 0.0, 0.9 + 0.2 * roll)
    tv.set_layer("tyre_roll_loop", roll, 0.9 + 0.2 * roll)
    var wheels := _snd_surface(tractor.global_position)
    var rolling := clampf(roll * 2.0, 0.0, 1.0)
    tv.set_layer("tyre_grass_loop", rolling * (1.0 - float(wheels[1])))
    tv.set_layer("tyre_%s_loop" % wheels[0], rolling * float(wheels[1]))
    # Hitched gear: the trailer rattling behind (less once there is a load
    # in it), the pin going in or out, the bin tipping and its load sliding.
    var towing := false
    var towed_load := 0.0
    if hitch_coupler != null and hitch_coupler.is_coupled():
        towing = true
    if tipper != null and bool(tipper.hitched):
        towing = true
        towed_load = float(tipper.load_m3) / maxf(0.1, float(tipper.CAPACITY_M3))
    tv.set_layer("trailer_rattle_loop", rolling * (1.0 - 0.6 * clampf(towed_load, 0.0, 1.0)) if towing else 0.0)
    var hitch_events := 0
    if hitch_coupler != null:
        hitch_events += int(hitch_coupler.attach_count) + int(hitch_coupler.release_count)
    if rear_blade != null:
        hitch_events += int(rear_blade.attach_count) + int(rear_blade.release_count)
    if tipper != null:
        hitch_events += 1 if bool(tipper.hitched) else 0
    if _snd.has("hitch_events") and hitch_events != int(_snd["hitch_events"]):
        tv.fire("hitch_pin", 0.9)
    _snd["hitch_events"] = hitch_events
    if tipper != null:
        var tip_angle: float = float(tipper.tip_angle_rad())
        var tip_goal: float = float(tipper.tip_target)
        var tip_motion := tip_goal - float(_snd.get("tip_goal", tip_goal))
        _snd["tip_goal"] = tip_goal
        tv.set_layer("hydraulic_lift_loop", 1.0 if tip_motion > 0.0 else 0.0)
        tv.set_layer("hydraulic_lower_loop", 1.0 if tip_motion < 0.0 else 0.0)
        if _snd_edge("tipping", tip_angle > 0.05):
            tv.fire("trailer_tip_start", 0.9, tipper.global_position)
        if _snd_edge("tip_home", tip_angle < 0.03) and _snd.has("tipped_once"):
            tv.fire("trailer_tip_end", 0.9, tipper.global_position)
        if tip_angle > 0.05:
            _snd["tipped_once"] = true
        if _snd_event("tipper_pour", _snd_rate("tipper_load", -float(tipper.load_m3), delta) > 0.02):
            tv.fire("trailer_soil_dump", 1.0, tipper.global_position)
    if rear_blade != null and rear_blade.coupled:
        var lift_cmd: float = float(rear_blade.lift_command)
        if absf(lift_cmd) > 0.05:
            tv.set_layer("hydraulic_lift_loop" if lift_cmd > 0.0 else "hydraulic_lower_loop", absf(lift_cmd))
        if absf(lift_cmd) > 0.05:
            _snd["rear_lifted"] = true
        elif _snd.get("rear_lifted", false):
            tv.fire("hydraulic_release", 0.5)
            _snd["rear_lifted"] = false
        if _snd_event("blade_ground", float(rear_blade.last_cut_force_n) > 300.0):
            tv.fire("implement_ground_contact", 0.9, rear_blade.global_position)
    tv.step(delta)
    _update_car_voice(delta, focus_db, away_db)

# The XC90: its four-cylinder through the synthesised bands, road roar by
# speed, the dirt under it through the pack's tyre loops, squeal when a tyre
# slides on anything hard. Silent when parked and not being driven.
func _update_car_voice(delta: float, focus_db: float, away_db: float) -> void:
    if car_voice == null or car == null:
        return
    var cv = car_voice
    cv.volume_db = focus_db if active_machine == 2 else away_db
    var kmh: float = absf(float(car.speed_kmh))
    var running := active_machine == 2 or kmh > 2.0
    if running:
        cv.set_engine(float(car.engine_rpm), clampf(float(car.throttle), 0.0, 1.0))
        var grounded: float = float(car.wheels_on_ground) / 4.0
        var roll := clampf(kmh / 70.0, 0.0, 1.0) * grounded
        var slide := 0.0
        var dirt := 0.0
        var grass := 0.0
        for wheel in car.wheel_data:
            if not bool(wheel.get("grounded", false)):
                continue
            var kind := str(wheel.get("surface", "sealed"))
            if kind == "grass":
                grass += 0.25
            elif kind != "sealed" and kind != "body":
                dirt += 0.25
                continue
            slide = maxf(slide, float(wheel.get("slide", 0.0)))
        cv.set_layer("tyre_roll_loop", roll * (1.0 - 0.5 * (dirt + grass)),
            lerpf(0.75, 1.6, clampf(kmh / 120.0, 0.0, 1.0)))
        cv.set_layer("tractor_tyre_gravel_loop", roll * dirt, lerpf(0.9, 1.5, clampf(kmh / 80.0, 0.0, 1.0)))
        cv.set_layer("tractor_tyre_grass_loop", roll * grass, lerpf(0.9, 1.4, clampf(kmh / 80.0, 0.0, 1.0)))
        cv.set_layer("tyre_squeal_loop", clampf((slide - 1.2) / 5.0, 0.0, 1.0),
            clampf(0.92 + slide * 0.02, 0.9, 1.15))
    cv.step(delta)

# Impact damage on all three vehicles, and the tractor's damage art.
# Every way a vehicle takes harm - knocks, roll-overs, flooding, the grab -
# is scaled by DAMAGE_RATE. Halved again on 2026-12-18 at the user's word:
# damage built too fast across all the machines. Thresholds are unchanged,
# so what does no harm still does none; what does harm does half as much.
const DAMAGE_RATE := 0.5
func _build_damage() -> void:
    # Softer than at first, by half: it takes real abuse to wreck one.
    var tractor_damage = DAMAGE.new()
    add_child(tractor_damage)
    tractor_damage.setup(tractor, "Tractor", 1.6, 7.0 * DAMAGE_RATE, Vector3(0.0, 0.62, -0.55))
    tractor_damage.roll_percent = 18.0 * DAMAGE_RATE
    tractor_damage.min_knock_percent *= DAMAGE_RATE
    tractor_damage.intake_height = 0.7
    var digger_damage = DAMAGE.new()
    add_child(digger_damage)
    # Read from the undercarriage; the smoke comes off the engine hood at
    # the back of the house, which slews.
    digger_damage.setup(digger.undercarriage, "Excavator", 1.0, 9.0 * DAMAGE_RATE, Vector3(0.35, 1.35, 1.05))
    digger_damage.smoke_frame = digger.upper
    digger_damage.roll_percent = 22.0 * DAMAGE_RATE
    digger_damage.min_knock_percent *= DAMAGE_RATE
    digger_damage.intake_height = 1.1
    damages = [tractor_damage, digger_damage]
    if car != null:
        var car_damage = DAMAGE.new()
        add_child(car_damage)
        car_damage.setup(car, "Car", 2.6, 4.5 * DAMAGE_RATE, Vector3(0.0, 1.0, -1.65))
        car_damage.roll_percent = 15.0 * DAMAGE_RATE
        car_damage.min_knock_percent *= DAMAGE_RATE
        car_damage.intake_height = 0.55
        damages.append(car_damage)
    for d in damages:
        d.knocked.connect(_on_knocked.bind(d))
    var bodies_by_vehicle: Array = [[tractor], [], [car] if car != null else []]
    var pending: Array[Node] = [digger]
    while not pending.is_empty():
        var node: Node = pending.pop_back()
        pending.append_array(node.get_children())
        if node is RigidBody3D:
            bodies_by_vehicle[1].append(node)
    for k in damages.size():
        for body in bodies_by_vehicle[k]:
            var rb := body as RigidBody3D
            rb.contact_monitor = true
            rb.max_contacts_reported = maxi(rb.max_contacts_reported, 6)
            _vehicle_of[rb] = k
            _vehicle_mass[k] += rb.mass
    if EXCAVATOR_DAMAGE_ART.available():
        excavator_damage_art = EXCAVATOR_DAMAGE_ART.new()
        excavator_damage_art.name = "ExcavatorDamageArt"
        excavator_damage_art.excavator = digger
        excavator_damage_art.rig = rig_visuals
        add_child(excavator_damage_art)
    if TRACTOR_DAMAGE_ART.available():
        tractor_damage_art = TRACTOR_DAMAGE_ART.new()
        tractor_damage_art.name = "TractorDamageArt"
        tractor_damage_art.tractor = tractor
        add_child(tractor_damage_art)
    _build_service_fx()
    # The vehicles come back as battered as they were left.
    if not smoke:
        var saved: Array = MEMORY.load_damage()
        for k in mini(saved.size(), damages.size()):
            if saved[k] is Dictionary:
                damages[k].restore(saved[k])

# The old shed and its salvage bay (demolition_shed.gd): its pieces are
# loose loads like any other once down, so the chain takes them.
func _build_demolition() -> void:
    if countryside == null or not ResourceLoader.exists(DEMOLITION.MODEL):
        return
    demolition = DEMOLITION.new()
    demolition.name = "OldShed"
    var low := INF
    for dx in range(-6, 7, 2):
        for dz in range(-4, 5, 2):
            low = minf(low, countryside.ground(DEMOLITION_AT.x + dx, DEMOLITION_AT.y + dz))
    add_child(demolition)
    demolition.global_position = Vector3(DEMOLITION_AT.x, low, DEMOLITION_AT.y)
    demolition.build(Callable(countryside, "ground"))
    _register_structure(demolition)
    if not smoke:
        var saved: Dictionary = MEMORY.load_shed()
        if not saved.is_empty():
            demolition.restore(saved)

# The old shed's record, as it always was, and beside it under "structures"
# every other structure that has lost or been hurt in a piece.
func _shed_record() -> Dictionary:
    var out: Dictionary = demolition.record() if demolition != null else {}
    var others := {}
    for owner in structures:
        if owner == demolition or not is_instance_valid(owner):
            continue
        var r: Dictionary = owner.record()
        if not (r["down"] as Dictionary).is_empty() or not (r["damage"] as Dictionary).is_empty():
            others[str(owner.name)] = r
    if not others.is_empty():
        out["structures"] = others
    if gum != null and (gum.uprooted or not gum.severed.is_empty()):
        out["gum"] = gum.record()
    return out

# --- the farm's timber sheds and the Rural Reuse structures ---
#
# Every working shed on the farm is the derelict timber shed, stood on the
# level pad countryside made for it (2026-12-18, asked for: "use the
# destructible shed as the service centre"). Its front - the long side,
# local -z - is opened right up, the iron and rails across it left out, so
# all four bays can be driven into; the loose timber the pack leaves on the
# floor is left out too. It services vehicles while half its roof stands.
#
# Then the Rural Reuse pack (assets/reuse), from its manifests: a lean-to by
# the yard shed, a windbreak and a stockyard with its loading ramp in the
# south paddock, and a bridge over the creek where it swings furthest west.
# The lean-to, windbreak and stockyard are each a small salvage job with
# their own bay; the ramp and bridge are destructible but not jobs.
const REUSE_DIR := "res://landworks/assets/reuse/"
const SERVICE_ROOF_SHARE := 0.5
const BRIDGE_Z: float = COUNTRYSIDE.BRIDGE_Z
const STOCKYARD_AT := Vector2(-55.0, 61.0)
const STOCKYARD_YAW := -PI * 0.5
# id, x, z, yaw, salvage bay offset (structure frame), bay size, bearers, goal
const REUSE_JOBS := [
    ["lean_to", -30.0, 30.0, 0.0, Vector3(0.0, 0.0, 7.5), Vector3(6.0, 3.0, 4.0), [-2.0, 0.0, 2.0], 15],
    ["windbreak", 5.0, 62.5, 0.0, Vector3(0.0, 0.0, -5.0), Vector3(6.0, 3.0, 4.0), [-2.0, 0.0, 2.0], 6],
    ["stockyard", STOCKYARD_AT.x, STOCKYARD_AT.y, STOCKYARD_YAW, Vector3(0.0, 0.0, 8.0), Vector3(6.0, 3.0, 4.0), [-2.0, 0.0, 2.0], 14],
]

func _build_structures() -> void:
    if countryside == null or not ResourceLoader.exists(DEMOLITION.MODEL):
        return
    var front := _shed_front_ids()
    for site in countryside.timber_sheds:
        var shed = DEMOLITION.new()
        shed.name = "TimberShed_" + str(site.name)
        shed.title = _shed_name(str(site.name)).to_upper()
        shed.with_bay = false
        shed.job = false
        shed.loose_start = false
        shed.omit = front
        add_child(shed)
        # On the pad: its top is 60 mm over the site's origin.
        shed.global_transform = (site as Node3D).global_transform * Transform3D(Basis(), Vector3(0.0, 0.06, 0.0))
        shed.build(Callable(countryside, "ground"))
        _register_structure(shed)
        for bay in countryside.service_bays:
            if str(bay[2]) == str(site.name) and bay.size() == 3:
                bay.append(shed)
    for spec in REUSE_JOBS:
        var owner = _reuse(str(spec[0]), Vector2(spec[1], spec[2]), float(spec[3]))
        if owner == null:
            continue
        owner.job = true
        owner.stack_goal = int(spec[7])
    _build_loading_ramp()
    _build_bridge()
    if not smoke:
        var saved: Dictionary = MEMORY.load_shed().get("structures", {})
        for owner in structures:
            if owner != demolition and saved.has(str(owner.name)):
                owner.restore(saved[str(owner.name)])
    for owner in structures:
        for id in owner.down:
            _piece_down(owner, id)
    _build_gum(smoke)

# Dig its roots out, push it over, break the trunk up: gum_tree.gd.
func _build_gum(smoke: bool) -> void:
    if not ResourceLoader.exists(GUM.MODEL):
        return
    gum = GUM.new()
    gum.name = "PaddockGum"
    add_child(gum)
    gum.global_position = Vector3(GUM_AT.x, _ground_at(GUM_AT.x, GUM_AT.y), GUM_AT.y)
    gum.build(Callable(self, "_ground_at"), earth)
    gum.felled.connect(_gum_loose)
    gum.part_detached.connect(func(_id): _gum_loose())
    if not smoke:
        gum.restore(MEMORY.load_shed().get("gum", {}))
    _gum_loose()

# Pieces of the tree that move join the loose loads the tick looks after;
# the standing tree (frozen) stays out of them.
func _gum_loose() -> void:
    for body in gum.bodies:
        if is_instance_valid(body) and not body.freeze and not body in props:
            props.append(body)

# What machines put into the tree this tick, read from their contacts.
func _gum_contacts(delta: float) -> void:
    if gum == null:
        return
    var touching: Array = _vehicle_of.keys()
    if grab != null and grab.mounted:
        for b in grab.bodies():
            if not b in touching:
                touching.append(b)
    # Where the excavator touches the tree this tick: one point per tree body.
    var worked := {}
    for rb in touching:
        if not is_instance_valid(rb) or not (rb as RigidBody3D).contact_monitor:
            continue
        var state := PhysicsServer3D.body_get_direct_state((rb as RigidBody3D).get_rid())
        if state == null:
            continue
        for i in state.get_contact_count():
            var other = state.get_contact_collider_object(i)
            if other is RigidBody3D and (other as Node).has_meta("tree_owner"):
                var at := state.get_contact_collider_position(i)
                gum.contact(other, -state.get_contact_impulse(i), at)
                if int(_vehicle_of.get(rb, 1)) == 1 and not worked.has(other):
                    worked[other] = at
    if not worked.is_empty():
        var effort := _excavator_effort_n()
        var from: Vector3 = digger.undercarriage.global_position
        for body in worked:
            var at: Vector3 = worked[body]
            gum.work(body, at, at - from, effort * delta)
    gum.refresh(delta)

# How hard the excavator is pushing on what it touches, N: the hydraulics'
# share of a full press (pressure over what moving freely takes, up to the
# relief), worth the stick's force at the bucket, and the tracks' own drive.
const GUM_FREE_MPA := 14.0
const GUM_RELIEF_MPA := 29.0
const GUM_PRESS_N := 20000.0
func _excavator_effort_n() -> float:
    var mpa := float(digger.hydraulic_state.get("pressure_mpa", 0.0))
    var press := clampf((mpa - GUM_FREE_MPA) / (GUM_RELIEF_MPA - GUM_FREE_MPA), 0.0, 1.0)
    var tracks := absf(float(digger.last_track_left_force_n)) + absf(float(digger.last_track_right_force_n))
    return press * GUM_PRESS_N + tracks
    _gum_loose()

# The front of the derelict shed (its long side at local z -4): the wall
# iron and rails across it, and the loose timber on its floor.
func _shed_front_ids() -> Array:
    var out: Array = []
    var file := FileAccess.open(DEMOLITION.MANIFEST, FileAccess.READ)
    if file == null:
        return out
    var data = JSON.parse_string(file.get_as_text())
    if not (data is Dictionary):
        return out
    for part in data.get("parts", []):
        var kind := str(part["kind"])
        if bool(part["initially_loose"]) or (kind in ["wall_sheet", "wall_rail"] and float(part["center_m"][2]) < -3.5):
            out.append(str(part["id"]))
    return out

# One of the pack's structures, stood on the ground at (x, z): its footings'
# feet on the highest ground under any of them. `bay` false for no job.
func _reuse(id: String, at: Vector2, yaw: float, with_bay := true, decks: Array = [], y := NAN) -> Node3D:
    var model := REUSE_DIR + id + "/" + id + ".glb"
    if not ResourceLoader.exists(model):
        return null
    var owner = DEMOLITION.new()
    owner.name = "Reuse_" + id
    owner.model_path = model
    owner.manifest_path = REUSE_DIR + id + "/manifest.json"
    owner.title = id.replace("_", " ").to_upper()
    owner.with_bay = with_bay
    owner.job = with_bay
    owner.loose_start = false
    owner.deck_prefixes = decks
    for spec in REUSE_JOBS:
        if spec[0] == id:
            owner.bay_offset = spec[4]
            owner.bay_size = spec[5]
            owner.bearers = spec[6]
    var basis := Basis(Vector3.UP, yaw)
    var box := _footprint(owner.manifest_path)
    var low := INF
    var high := -INF
    for u in range(5):
        for v in range(5):
            var p: Vector3 = basis * Vector3(lerpf(box.position.x, box.end.x, u / 4.0), 0.0,
                lerpf(box.position.y, box.end.y, v / 4.0))
            var g := _ground_at(at.x + p.x, at.y + p.z)
            low = minf(low, g)
            high = maxf(high, g)
    add_child(owner)
    if is_nan(y):
        # A levelled gravel pad, its top 60 mm over the highest ground under
        # the footings and battered down to the lowest: footings all bear,
        # none hangs over a dip.
        var pad := Node3D.new()
        pad.name = "Pad"
        owner.add_child(pad)
        var middle: Vector3 = basis * Vector3(box.get_center().x, 0.0, box.get_center().y)
        pad.global_transform = Transform3D(basis, Vector3(at.x + middle.x, high, at.y + middle.z))
        countryside._slab(pad, box.size * 0.5 + Vector2(0.4, 0.4), high - low + 0.3, Color("#8d826f"))
        high += 0.06
    else:
        high = y
    owner.global_transform = Transform3D(basis, Vector3(at.x, high, at.y))
    owner.build(Callable(self, "_ground_at"))
    _register_structure(owner)
    # The stock walk round it, not through it.
    countryside.keep_clear.append([at, 5.5])
    return owner

# A standing piece is not a loose load: the tick's loops over `props`
# (sleep, ground drag, the speeds before contact, the chain's search) cost
# 5 ms a tick with all 1150 pieces of ten structures in them. A piece joins
# them when it comes down; the chain sees standing pieces only of the
# structures within its reach (_strap_candidates).
# The ground as it is: the dug soil inside the yard, the landform outside.
func _ground_at(x: float, z: float) -> float:
    var p := Vector3(x, 0.0, z)
    if earth != null and earth.has_position(p):
        return float(earth.surface_height_mesh(p))
    return countryside.ground(x, z)

# The footings' spread, x by z in the structure's frame, half a metre round.
func _footprint(manifest: String) -> Rect2:
    var box := Rect2()
    var file := FileAccess.open(manifest, FileAccess.READ)
    var data = JSON.parse_string(file.get_as_text()) if file != null else null
    if data is Dictionary:
        var first := true
        for part in data.get("parts", []):
            if str(part["kind"]) != "footing":
                continue
            var c := Vector2(float(part["center_m"][0]), float(part["center_m"][2]))
            if first:
                box = Rect2(c, Vector2.ZERO)
                first = false
            box = box.expand(c)
    return box.grow(0.5)

func _register_structure(owner: Node3D) -> void:
    owner.machines = _vehicle_of.keys()
    owner.piece_down.connect(func(id: String) -> void: _piece_down(owner, id))
    structures.append(owner)

func _piece_down(owner: Node3D, id: String) -> void:
    var body = owner.bodies.get(id)
    if body is RigidBody3D and not body in props:
        props.append(body)

const STRAP_REACH_M := 20.0
func _strap_candidates() -> Array:
    var near: Array = []
    var hook: Vector3 = digger.hook_point()
    for owner in structures:
        if not is_instance_valid(owner) or owner.global_position.distance_to(hook) > STRAP_REACH_M:
            continue
        for id in owner.bodies:
            if not owner.down.has(id) and owner.bodies[id] is RigidBody3D:
                near.append(owner.bodies[id])
    if near.is_empty():
        return props
    return props + near

# The ramp stands at the stockyard's gate, low end against it, its raised
# end out to where a truck would back up.
func _build_loading_ramp() -> void:
    var yard_basis := Basis(Vector3.UP, STOCKYARD_YAW)
    var gate_out: Vector3 = yard_basis * Vector3(-1.63, 0.0, -3.65 - 0.45 - 1.69)
    _reuse("loading_ramp", STOCKYARD_AT + Vector2(gate_out.x, gate_out.z),
        STOCKYARD_YAW + PI * 0.5, false, ["deck_", "stringer_"])

# The bridge spans the creek square across it (the creek runs along z
# here), its footings on the two banks; earth approaches lead up from the
# floodplain to its deck at each end.
func _build_bridge() -> void:
    var cx: float = EARTH.creek_centre_x(BRIDGE_Z - countryside.origin.z) + countryside.origin.x
    var ground := 0.0
    for side in [-1.0, 1.0]:
        ground += _ground_at(cx + side * 3.72, BRIDGE_Z)
    ground *= 0.5
    var bridge := _reuse("timber_bridge", Vector2(cx, BRIDGE_Z), 0.0, false, ["deck_", "stringer_"], ground)
    if bridge == null:
        return
    for side in [-1.0, 1.0]:
        _bridge_approach(bridge, side)
    countryside.keep_clear.append([Vector2(cx, BRIDGE_Z), 9.0])
    # The gravel road to each approach's foot; none on the boards. It is
    # drawn on the soil as the world starts: dug out later, it stays put.
    var height := Callable(self, "_ground_at")
    countryside.gravel_strip(COUNTRYSIDE.BRIDGE_ROAD_FROM_X, cx - APPROACH_OUTER + 0.3, BRIDGE_Z, height)
    countryside.gravel_strip(cx + APPROACH_OUTER - 0.3, countryside.grid_max().x + 1.0, BRIDGE_Z, height)

# The deck planks' tops (the pack's bounds), and the approach butting up to
# the end planks (their outer faces at 3.88 m) over the stringers' ends: a
# 4 cm step and a 17 cm gap there jolted a car crossing at walking pace.
const BRIDGE_DECK_TOP := 0.70
const APPROACH_INNER := 3.89
const APPROACH_OUTER := 8.5
const APPROACH_HALF_WIDTH := 1.6
func _bridge_approach(bridge: Node3D, side: float) -> void:
    var root := bridge.global_position
    var inner_g: float = _ground_at(root.x + side * APPROACH_INNER, root.z) - root.y
    var outer_g: float = _ground_at(root.x + side * APPROACH_OUTER, root.z) - root.y
    var foot := minf(inner_g, outer_g) - 0.4
    var top_in := BRIDGE_DECK_TOP
    var top_out := maxf(outer_g + 0.03, 0.0)
    var points: Array[Vector3] = []
    for y_pair in [[top_in, top_out], [foot, foot]]:
        for z in [-APPROACH_HALF_WIDTH, APPROACH_HALF_WIDTH]:
            points.append(Vector3(side * APPROACH_INNER, y_pair[0], z))
            points.append(Vector3(side * APPROACH_OUTER, y_pair[1], z))
    var body := StaticBody3D.new()
    body.name = "BridgeApproach_%s" % ("E" if side > 0.0 else "W")
    body.collision_layer = 1
    body.collision_mask = 0
    var hull := ConvexPolygonShape3D.new()
    hull.points = PackedVector3Array(points)
    var shape := CollisionShape3D.new()
    shape.shape = hull
    body.add_child(shape)
    # Drawn as the hull itself: a wedge of packed gravel.
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    # points: 0 in-top-z0 1 out-top-z0 2 in-top-z1 3 out-top-z1, 4..7 the same at the foot.
    for quad in [[0, 1, 3, 2], [4, 6, 7, 5], [0, 2, 6, 4], [1, 5, 7, 3], [0, 4, 5, 1], [2, 3, 7, 6]]:
        for tri in [[quad[0], quad[1], quad[2]], [quad[0], quad[2], quad[3]]]:
            for k in tri:
                st.add_vertex(points[k])
    st.generate_normals()
    var mesh := MeshInstance3D.new()
    mesh.mesh = st.commit()
    var gravel := StandardMaterial3D.new()
    gravel.albedo_color = Color("#8d826f")
    gravel.roughness = 0.95
    gravel.cull_mode = BaseMaterial3D.CULL_DISABLED
    mesh.material_override = gravel
    body.add_child(mesh)
    bridge.add_child(body)

# Each vehicle's damage, for the site save.
func _damage_record() -> Array:
    var out: Array = []
    for d in damages:
        out.append(d.record())
    return out

func _on_knocked(amount: float, at: Vector3, d: Node) -> void:
    var voice: Node3D = [tractor_voice, digger_voice, car_voice][damages.find(d)] if damages.find(d) < 3 else null
    if voice != null and voice.has_method("fire"):
        voice.fire("car_impact", clampf(0.4 + amount / 30.0, 0.4, 1.4), at)
    hook_status = "%s knocked: +%d%% damage (now %d%%)" % [d.label, roundi(amount), roundi(d.damage)]

# A beast run into: the vehicle takes the blow of a dead hit on its weight
# (a 600 kg steer is no fence post). Never the excavator - it is the hammer.
func _on_beast_hit(body: RigidBody3D, speed: float, kg: float) -> void:
    if not _vehicle_of.has(body):
        return
    var k: int = _vehicle_of[body]
    if k == 1:
        return
    var m: float = _vehicle_mass[k]
    damages[k].struck(speed * kg / maxf(m + kg, 1.0), body.global_position)
    beasts_hit += 1

# Every tick: the damage takes effect on each machine, water floods engines,
# and a vehicle standing still in the machinery shed is serviced.
func _update_damage(delta: float) -> void:
    if damages.is_empty():
        return
    _vehicle_contacts()
    var bodies: Array = [tractor, digger.undercarriage, car]
    var servicing: Node = null
    var serviced_body: RigidBody3D = null
    for k in damages.size():
        var d = damages[k]
        var body: RigidBody3D = bodies[k]
        if k == 0:
            if tractor_damage_art != null:
                tractor_damage_art.set_state(int(d.stage))
            else:
                tractor.power_factor = maxf(d.power_factor(), LIMP_SHARE)
            if mower != null and bool(mower.get("pto_on")) and not bool(tractor.pto_available):
                hook_status = mower.toggle_pto()
        elif k == 1:
            digger.power_factor = maxf(minf(d.power_factor(), EXCAVATOR_STATE_TRAVEL[int(d.stage)]), LIMP_SHARE)
            if excavator_damage_art != null:
                excavator_damage_art.set_state(int(d.stage))
        else:
            car.power_factor = d.power_factor()
            if car.has_method("set_damage_state"):
                car.set_damage_state(int(d.stage))
        # Water over the air intake: the engine floods, 5 % a second.
        var wading := water_depth_at(body.global_position)
        if wading > float(d.intake_height):
            d.soak(FLOOD_RATE_PCT * DAMAGE_RATE * delta, "flooding")
        elif d.hazard == "flooding":
            d.hazard = ""
        var voice: Node = [tractor_voice, digger_voice, car_voice][k]
        if voice != null and "rough" in voice:
            voice.rough = clampf((float(d.damage) - 30.0) / 60.0, 0.0, 1.0)
        var bay := _bay_at(body.global_position)
        if bay != "" and body.linear_velocity.length() < 0.5 and d.damage > 0.0:
            if d.service_progress == 0.0:
                d.set_meta("service_from", d.damage)
            d.repair(SERVICE_RATE_PCT * delta)
            var from: float = float(d.get_meta("service_from", 1.0))
            d.service_progress = clampf(1.0 - d.damage / maxf(from, 0.01), 0.001, 1.0)
            servicing = d
            serviced_body = body
            if d.damage <= 0.0:
                d.services += 1
                d.service_progress = 0.0
                service_message = "%s serviced in the %s: good as new" % [d.label, bay]
                hook_status = service_message
        else:
            d.service_progress = 0.0
    _show_service(servicing, serviced_body, delta)

# A new touch between two vehicles damages them by the change of speed a
# dead (plastic) blow at their closing speed would give each: the closing
# speed times the other's share of the two masses. So the excavator's bucket
# coming down on the car at 3 m/s gives the car ~2.4 m/s, and a parked
# vehicle that is driven into is damaged as well as the one that hit it.
# The excavator is the hammer here, not the nail: its boom, arm, bucket and
# blade are built to hit things and take nothing from it, and its house and
# tracks only when something is driven into them faster than they moved.
#
# The same goes for a loose block or crate (its own mass, standing still
# unless it was moving), and for a fence or gate: one hit at walking pace or
# more gives way - its posts and wire or rails go down and it stops being
# solid - and the vehicle carries on with most of its speed, taking a third
# of it as the blow.
func _vehicle_contacts() -> void:
    var now := {}
    for body in _vehicle_of:
        var rb := body as RigidBody3D
        if not is_instance_valid(rb):
            continue
        var mine: int = _vehicle_of[rb]
        for other in rb.get_colliding_bodies():
            var vehicle: bool = _vehicle_of.has(other)
            if vehicle and int(_vehicle_of[other]) == mine:
                continue
            var key := [rb.get_instance_id(), other.get_instance_id()]
            key.sort()
            if now.has(key):
                continue
            now[key] = true
            if _touching.has(key):
                continue
            var v_mine: Vector3 = _velocity_before.get(rb, rb.linear_velocity)
            var m_mine: float = _vehicle_mass[mine]
            var at: Vector3 = (rb.global_position + (other as Node3D).global_position) * 0.5
            if vehicle:
                var theirs: int = _vehicle_of[other]
                var v_theirs: Vector3 = _velocity_before.get(other, (other as RigidBody3D).linear_velocity)
                var closing := (v_mine - v_theirs).length()
                var m_theirs: float = _vehicle_mass[theirs]
                if _hurts(rb, v_mine, v_theirs):
                    damages[mine].struck(closing * m_theirs / maxf(m_mine + m_theirs, 1.0), at)
                if _hurts(other, v_theirs, v_mine):
                    damages[theirs].struck(closing * m_mine / maxf(m_mine + m_theirs, 1.0), at)
            elif (other as Node).has_meta("shed_owner") and is_instance_valid(other.get_meta("shed_owner")) \
                    and (not (other is RigidBody3D) or (other as RigidBody3D).freeze):
                _shed_blow(rb, mine, other, v_mine, at)
            elif other is RigidBody3D and props.has(other):
                var prop := other as RigidBody3D
                var v_prop: Vector3 = _velocity_before.get(prop, Vector3.ZERO)
                var closing_prop := (v_mine - v_prop).length()
                if _hurts(rb, v_mine, v_prop):
                    damages[mine].struck(closing_prop * prop.mass / maxf(m_mine + prop.mass, 1.0), at)
            elif other is StaticBody3D and (other as Node).has_meta("fence") and countryside != null:
                var speed := v_mine.length()
                if speed < FENCE_GIVES_MPS:
                    continue
                if countryside.break_fence(other, rb.global_position + v_mine.normalized() * 1.5, v_mine):
                    fence_hits += 1
                    if _hurts(rb, v_mine, Vector3.ZERO):
                        damages[mine].struck(speed * FENCE_BLOW_SHARE, at)
                    # It went through: most of the speed is still there.
                    if mine != 1:
                        rb.linear_velocity = v_mine * 0.75
    _touching = now
    for body in _vehicle_of:
        if is_instance_valid(body):
            _velocity_before[body] = (body as RigidBody3D).linear_velocity
    for prop in props:
        if is_instance_valid(prop) and not prop.freeze and not prop.sleeping:
            _velocity_before[prop] = prop.linear_velocity

# A machine runs into a piece of the old shed that is still frozen: a
# standing one takes the blow (and comes down if it is enough - then a car
# or tractor carries on through with most of its speed); one lying still is
# just woken to move.
func _shed_blow(rb: RigidBody3D, mine: int, piece: Node, v_mine: Vector3, at: Vector3) -> void:
    var owner = piece.get_meta("shed_owner")
    if not owner.down.has(str(piece.get_meta("shed_piece_id", ""))):
        var speed := v_mine.length()
        # A bridge or ramp deck is driven on: only coming down onto it hits.
        if piece.has_meta("deck"):
            speed = maxf(-v_mine.y, 0.0)
        if speed < owner.BLOW_FROM_MPS:
            return
        var kg: float = _vehicle_mass[mine]
        if mine == 1 and rb != digger.undercarriage and rb != digger.upper:
            kg = EXCAVATOR_TOOL_KG
        if owner.hit(piece, speed * kg) and mine != 1:
            rb.linear_velocity = v_mine * 0.75
            if _hurts(rb, v_mine, Vector3.ZERO):
                damages[mine].struck(speed * FENCE_BLOW_SHARE, at)
    else:
        owner.free_piece(piece)

# --- the excavator's tools ---

func tool_name() -> String:
    if grab != null and grab.mounted:
        return "grab"
    if auger != null and auger.mounted:
        return "auger"
    return "bucket"

func _next_tool() -> String:
    var order: Array[String] = ["bucket"]
    if auger != null:
        order.append("auger")
    if grab != null:
        order.append("grab")
    return order[(order.find(tool_name()) + 1) % order.size()]

# M: bucket, auger, grab, and round again. Returns what to tell the player.
func cycle_tool() -> String:
    var next := _next_tool()
    # The hitch's latch runs back to let the tool go and out to lock the next.
    if quick_hitch != null:
        quick_hitch.cycle_latch()
    if auger != null and auger.mounted:
        auger.mount(false)
        auger_running = false
    if grab != null and grab.mounted:
        _unregister_grab()
        grab.mount(false)
        # The bucket picks its soil handling up again from where it is.
        previous_bucket_lip_valid = false
        digger.target_angles["bucket"] = digger._joint_angle("bucket")
    match next:
        "auger":
            auger.mount(true)
            return "Auger on - %s or Space starts and stops it" % pad.human_for("auger_run")
        "grab":
            if digger.strap != null:
                digger.strap.release()
            grab.mount(true)
            _register_grab()
            return "Grab on, folded - dump to bring it down; bucket lever tilts it; hold Shift or %s for the jaws (curl closes); %s / %s or [ ] turn it" % [
                pad.human_for("auger_run"), pad.human_for("offset_left"), pad.human_for("offset_right")]
    return "Bucket back on"

# The grab's bodies count as the excavator's in the damage contacts, like the
# bucket: what they hit is struck, and they are never hurt themselves.
func _register_grab() -> void:
    for body in grab.bodies():
        _vehicle_of[body] = 1

func _unregister_grab() -> void:
    for body in grab.bodies():
        _vehicle_of.erase(body)
        _velocity_before.erase(body)

func _update_grab(delta: float) -> void:
    grab.step(delta, digger.grab_cmd, digger.grab_rotate_cmd)
    if grab.bit and not smoke:
        var pad_id: int = PAD.pad_id()
        if pad_id >= 0:
            Input.start_joy_vibration(pad_id, 0.35, 0.7, 0.18)
    if grab.squeeze <= 0.3:
        _grab_hold.clear()
        return
    # A car or tractor in the jaws is crushed, as hard as it is squeezed.
    var crushed := {}
    for body in grab.touching():
        if _vehicle_of.has(body) and int(_vehicle_of[body]) != 1:
            crushed[int(_vehicle_of[body])] = true
    for k in crushed:
        damages[k].soak(GRAB_CRUSH_PCT_S * DAMAGE_RATE * grab.squeeze * delta, "crushed in the grab")
    # A standing piece of the old shed, held and pulled, comes away once the
    # pull has done the work its joints take to break.
    if structures.is_empty():
        return
    var holding := {}
    for body in grab.gripped():
        if not (body as Node).has_meta("shed_owner"):
            continue
        var owner = body.get_meta("shed_owner")
        var id := str(body.get_meta("shed_piece_id", ""))
        if id == "" or not is_instance_valid(owner) or owner.down.has(id):
            continue
        holding[body] = _grab_hold.get(body, grab.head.global_position)
        var strain := clampf(grab.head.global_position.distance_to(holding[body]) / GRAB_PULL_M, 0.0, 1.0)
        if strain > 0.0:
            owner.hit(body, GRAB_PULL_NS * strain * grab.squeeze * delta)
    _grab_hold = holding

func _hurts(body: Node, v_self: Vector3, v_other: Vector3) -> bool:
    if int(_vehicle_of[body]) != 1:
        return true
    if body != digger.undercarriage and body != digger.upper:
        return false
    return v_other.length() > v_self.length()

# How deep the water stands over the ground at a point: the dug-earth grid's
# own water, or out in the country the river's surface over the land.
func water_depth_at(at: Vector3) -> float:
    if water == null:
        return 0.0
    var inner: float = water.depth_at(at)
    if inner > 0.0:
        return inner
    var top: float = water.surface_at(at)
    if top == -INF or countryside == null:
        return 0.0
    return maxf(top - float(countryside.outer_height(at.x, at.z)), 0.0)

# Every shed on the site services: the one whose bays a point is in, named
# for the player ("machinery shed", "hay shed"), or "" anywhere else.
func _bay_at(at: Vector3) -> String:
    if countryside == null:
        return ""
    for bay in countryside.service_bays:
        if not _bay_works(bay):
            continue
        var local: Vector3 = (bay[0] as Transform3D).affine_inverse() * at
        var half: Vector3 = bay[1]
        if absf(local.x) <= half.x and absf(local.z) <= half.z and local.y > -1.0 and local.y < 3.5:
            return _shed_name(str(bay[2]))
    return ""

# A timber shed services while half its roof stands.
func _bay_works(bay: Array) -> bool:
    return bay.size() < 4 or not is_instance_valid(bay[3]) \
        or float(bay[3].roof_share()) >= SERVICE_ROOF_SHARE

static func _shed_name(label: String) -> String:
    return label.capitalize().replace("Farm Shed", "yard shed").to_lower()

# The nearest shed bay to a point, as [centre, name], or [] with none.
func nearest_shed(from: Vector3) -> Array:
    if countryside == null:
        return []
    var best: Array = []
    var best_d := INF
    for bay in countryside.service_bays:
        if not _bay_works(bay):
            continue
        var at: Vector3 = (bay[0] as Transform3D).origin
        var d := Vector2(at.x - from.x, at.z - from.z).length()
        if d < best_d:
            best_d = d
            best = [at, _shed_name(str(bay[2]))]
    return best

# --- the workshop at work: sparks, a work light, the noise, a bar ---

func _build_service_fx() -> void:
    service_fx = Node3D.new()
    service_fx.name = "ServiceBayFx"
    service_fx.visible = false
    add_child(service_fx)
    service_sparks = GPUParticles3D.new()
    service_sparks.name = "WeldingSparks"
    service_sparks.amount = 160
    service_sparks.lifetime = 0.6
    service_sparks.explosiveness = 0.15
    service_sparks.local_coords = false
    service_sparks.emitting = false
    service_sparks.visibility_aabb = AABB(Vector3(-3, -2, -3), Vector3(6, 5, 6))
    var motion := ParticleProcessMaterial.new()
    motion.direction = Vector3.UP
    motion.spread = 75.0
    motion.initial_velocity_min = 1.8
    motion.initial_velocity_max = 4.2
    motion.gravity = Vector3(0, -9.8, 0)
    motion.scale_min = 0.6
    motion.scale_max = 1.2
    var ramp := Gradient.new()
    ramp.set_color(0, Color(1.0, 0.95, 0.7, 1.0))
    ramp.set_color(1, Color(1.0, 0.35, 0.05, 0.0))
    var ramp_texture := GradientTexture1D.new()
    ramp_texture.gradient = ramp
    motion.color_ramp = ramp_texture
    service_sparks.process_material = motion
    var spark := QuadMesh.new()
    spark.size = Vector2(0.06, 0.06)
    var hot := StandardMaterial3D.new()
    hot.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    hot.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
    hot.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    hot.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
    hot.vertex_color_use_as_albedo = true
    var glow := GradientTexture2D.new()
    glow.fill = GradientTexture2D.FILL_RADIAL
    glow.fill_from = Vector2(0.5, 0.5)
    glow.fill_to = Vector2(0.5, 0.0)
    glow.width = 32
    glow.height = 32
    var falloff := Gradient.new()
    falloff.set_color(0, Color(1, 1, 1, 1))
    falloff.set_color(1, Color(1, 1, 1, 0))
    glow.gradient = falloff
    hot.albedo_texture = glow
    spark.material = hot
    service_sparks.draw_pass_1 = spark
    service_fx.add_child(service_sparks)
    service_light = OmniLight3D.new()
    service_light.name = "WorkLight"
    service_light.light_color = Color(1.0, 0.93, 0.8)
    service_light.light_energy = 2.2
    service_light.omni_range = 9.0
    service_fx.add_child(service_light)
    service_arc = OmniLight3D.new()
    service_arc.name = "WeldArc"
    service_arc.light_color = Color(0.7, 0.85, 1.0)
    service_arc.omni_range = 4.0
    service_fx.add_child(service_arc)
    service_noise = AudioStreamPlayer3D.new()
    service_noise.name = "WorkshopNoise"
    var clip = load(WORKSHOP_LOOP) if ResourceLoader.exists(WORKSHOP_LOOP) else null
    if clip is AudioStreamWAV:
        clip = clip.duplicate()
        clip.loop_mode = AudioStreamWAV.LOOP_FORWARD
        clip.loop_begin = 0
        clip.loop_end = int(clip.get_length() * float(clip.mix_rate))
    service_noise.stream = clip
    service_noise.unit_size = 10.0
    service_fx.add_child(service_noise)
    var canvas := CanvasLayer.new()
    canvas.name = "ServiceBarLayer"
    add_child(canvas)
    service_bar = ProgressBar.new()
    service_bar.name = "ServiceBar"
    service_bar.min_value = 0.0
    service_bar.max_value = 100.0
    service_bar.show_percentage = false
    service_bar.custom_minimum_size = Vector2(440, 26)
    service_bar.anchor_left = 0.5
    service_bar.anchor_right = 0.5
    service_bar.anchor_top = 0.72
    service_bar.anchor_bottom = 0.72
    service_bar.offset_left = -220
    service_bar.offset_right = 220
    service_bar.visible = false
    var fill := StyleBoxFlat.new()
    fill.bg_color = Color(0.93, 0.55, 0.12)
    fill.set_corner_radius_all(4)
    var back := StyleBoxFlat.new()
    back.bg_color = Color(0.06, 0.07, 0.08, 0.78)
    back.set_corner_radius_all(4)
    service_bar.add_theme_stylebox_override("fill", fill)
    service_bar.add_theme_stylebox_override("background", back)
    canvas.add_child(service_bar)
    service_bar_label = Label.new()
    service_bar_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    service_bar_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    service_bar_label.set_anchors_preset(Control.PRESET_FULL_RECT)
    service_bar_label.add_theme_font_size_override("font_size", 15)
    service_bar.add_child(service_bar_label)

func _show_service(d: Node, body: RigidBody3D, delta: float) -> void:
    if service_fx == null:
        return
    var on := d != null and body != null
    service_fx.visible = on
    service_sparks.emitting = on
    if on:
        _service_clock += delta
        var side: Vector3 = body.global_transform.basis.x.normalized()
        var flank := body.global_position + side * (1.1 if fmod(_service_clock, 9.0) < 4.5 else -1.1) + Vector3.UP * 0.55
        service_sparks.global_position = flank
        service_arc.global_position = flank
        # The arc flickers as a welder's does.
        service_arc.light_energy = 1.4 + 1.2 * absf(sin(_service_clock * 31.0) * sin(_service_clock * 13.0))
        service_light.global_position = body.global_position + Vector3.UP * 3.2
        service_noise.global_position = body.global_position + Vector3.UP * 1.0
        if not service_noise.playing and service_noise.stream != null:
            service_noise.play(randf() * 10.0)
    elif service_noise.playing:
        service_noise.stop()
    var shown: bool = on and active_machine < damages.size() and damages[active_machine] == d
    service_bar.visible = shown
    if shown:
        service_bar.value = float(d.service_progress) * 100.0
        service_bar_label.text = "Servicing %s - %d%%" % [str(d.label).to_lower(), roundi(float(d.service_progress) * 100.0)]

# The site's running score of knocks, across every vehicle.
func damage_score() -> Dictionary:
    var out := {"knocks": 0, "taken": 0.0, "worst": 0.0, "services": 0}
    for d in damages:
        out["knocks"] += int(d.knocks)
        out["taken"] += float(d.total_taken)
        out["worst"] = maxf(float(out["worst"]), float(d.worst))
        out["services"] += int(d.services)
    return out

# The nearest salvage job within 60 m: the old shed, or one of the pack's.
func _demolition_hud() -> String:
    if structures.is_empty() or active_machine > 2:
        return ""
    var body: Node3D = [tractor, digger.undercarriage, car][active_machine]
    if body == null:
        return ""
    var near = null
    var best := 60.0
    for owner in structures:
        if not is_instance_valid(owner) or not owner.job:
            continue
        var at: Vector3 = owner.global_position
        var d := Vector2(body.global_position.x - at.x, body.global_position.z - at.z).length()
        if d < best:
            best = d
            near = owner
    if near == null:
        return ""
    var hint := ""
    if active_machine == 1 and grab != null and not grab.mounted and not near.completed:
        hint = "  (M until the grab is on: it pulls %s apart and stacks it)" % ("the shed" if near == demolition else "it")
    return "\n" + near.hud_text() + hint

func _damage_hud() -> String:
    if damages.is_empty() or active_machine >= damages.size():
        return ""
    var d = damages[[0, 1, 2][active_machine]]
    var score := damage_score()
    var line: String = d.status_text()
    var body: Node3D = [tractor, digger.undercarriage, car][active_machine]
    var shed := nearest_shed(body.global_position)
    if d.damage >= 1.0 and d.service_progress == 0.0 and not shed.is_empty():
        var to: Vector3 = shed[0] - body.global_position
        var compass := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        # -Z is north on this site.
        var heading := fposmod(atan2(to.x, -to.z), TAU)
        line += " - nearest the %s, %d m %s" % [shed[1], roundi(Vector2(to.x, to.z).length()), compass[int(round(heading / (TAU / 8.0))) % 8]]
    return "\n%s  |  site: %d knocks, %d%% taken, %d serviced" % [line,
        int(score["knocks"]), roundi(float(score["taken"])), int(score["services"])]

# Something to dig FOR. See grading_jobs.gd.
func _build_grading() -> void:
    grading = GRADING.new()
    grading.name = "GradingJobs"
    add_child(grading)
    grading.setup(earth)

func _build_ui() -> void:
    var canvas := CanvasLayer.new()
    canvas.name = "GameHUD"
    add_child(canvas)
    var bg := ColorRect.new()
    hud_panel = bg
    bg.name = "CompactGlassHUD"
    bg.color = Color(0.045,0.085,0.084,0.76)
    bg.size = Vector2(565,111)
    bg.position = Vector2(14,14)
    canvas.add_child(bg)
    status = Label.new()
    status.name = "CompactMachineTelemetry"
    status.position = Vector2(25,23)
    status.add_theme_font_size_override("font_size",17)
    status.add_theme_color_override("font_color",Color("#fff3dc"))
    canvas.add_child(status)
    fill_gauges = FILL_GAUGES.new()
    fill_gauges.name = "FillGauges"
    canvas.add_child(fill_gauges)
    minimap = MINIMAP.new()
    minimap.name = "Minimap"
    canvas.add_child(minimap)
    minimap.setup(self)
    minimap.set_anchors_preset(Control.PRESET_TOP_RIGHT)
    minimap.offset_left = -minimap.size.x - 10.0
    minimap.offset_right = -10.0
    minimap.offset_top = 80.0
    minimap.offset_bottom = 80.0 + minimap.size.y
    site_menu_panel = ColorRect.new()
    site_menu_panel.name = "SiteMenu"
    site_menu_panel.color = Color(0.045,0.085,0.084,0.88)
    site_menu_panel.position = Vector2(14,140)
    site_menu_panel.size = Vector2(360, 34 + 24 * SITE_MENU.size())
    site_menu_panel.visible = false
    canvas.add_child(site_menu_panel)
    site_menu_label = Label.new()
    site_menu_label.position = Vector2(14,10)
    site_menu_label.add_theme_font_size_override("font_size",17)
    site_menu_label.add_theme_color_override("font_color",Color("#fff3dc"))
    site_menu_panel.add_child(site_menu_label)
    # The job panel: bottom-left, out of the way of the machine.
    var job_bg := ColorRect.new()
    job_panel = job_bg
    job_bg.name = "GradingJobPanel"
    job_bg.color = Color(0.045,0.085,0.084,0.70)
    job_bg.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
    job_bg.offset_left = 14
    job_bg.offset_right = 860
    job_bg.offset_top = -98
    job_bg.offset_bottom = -14
    canvas.add_child(job_bg)
    job_label = Label.new()
    job_label.name = "GradingJobStatus"
    job_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
    job_label.offset_left = 25
    job_label.offset_right = 850
    job_label.offset_top = -92
    job_label.offset_bottom = -18
    job_label.add_theme_font_size_override("font_size",16)
    job_label.add_theme_color_override("font_color",Color("#fff3dc"))
    canvas.add_child(job_label)
    # Which build this is, in the top-right corner where it is always on
    # screen. Anchored rather than placed, so it stays in the corner at any
    # window size, and outlined rather than panelled, so it reads over sky,
    # soil or machine without another slab of glass in the way.
    build_label = Label.new()
    build_label.name = "BuildVersion"
    build_label.text = BUILD.describe()
    build_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
    build_label.offset_left = -430
    build_label.offset_right = -18
    build_label.offset_top = 14
    build_label.offset_bottom = 38
    build_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    build_label.add_theme_font_size_override("font_size",14)
    build_label.add_theme_color_override("font_color",Color("#e8f0ea"))
    build_label.add_theme_color_override("font_outline_color",Color(0,0,0,0.85))
    build_label.add_theme_constant_override("outline_size",5)
    canvas.add_child(build_label)
    # Somewhere to press to save, and somewhere to press to leave.
    #
    # The site has autosaved every thirty seconds and on closing the window
    # for a while now, and it wiped on a held F10 - but none of that is
    # visible, and there was no way out of the game at all except the window
    # chrome. A sandbox you cannot deliberately save and cannot close is one
    # you do not trust, whatever it does underneath.
    var buttons := HBoxContainer.new()
    buttons.name = "SessionButtons"
    buttons.set_anchors_preset(Control.PRESET_TOP_RIGHT)
    buttons.offset_left = -214
    buttons.offset_right = -14
    buttons.offset_top = 44
    buttons.offset_bottom = 76
    buttons.alignment = BoxContainer.ALIGNMENT_END
    buttons.add_theme_constant_override("separation", 8)
    canvas.add_child(buttons)
    save_button = Button.new()
    save_button.text = "Save site  (F5)"
    save_button.focus_mode = Control.FOCUS_NONE
    save_button.pressed.connect(_save_site_now)
    buttons.add_child(save_button)
    quit_button = Button.new()
    quit_button.text = "Quit  (Esc)"
    quit_button.focus_mode = Control.FOCUS_NONE
    quit_button.pressed.connect(_ask_to_quit)
    buttons.add_child(quit_button)
    # What the pad is ACTUALLY reporting, on F9.
    #
    # The layout has been corrected several times from a description of what
    # was wrong, and corrected wrongly, because nothing in the game could say
    # which control the pad was sending. This panel ends that: every action,
    # the control it is bound to, and its live value. If a control does the
    # wrong thing, this says what the pad called it.
    pad_panel = ColorRect.new()
    pad_panel.name = "PadMonitor"
    pad_panel.color = Color(0.035, 0.075, 0.074, 0.91)
    pad_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
    pad_panel.offset_left = -430
    pad_panel.offset_right = -14
    pad_panel.offset_top = 44
    pad_panel.offset_bottom = 520
    pad_panel.visible = false
    canvas.add_child(pad_panel)
    pad_readout = Label.new()
    pad_readout.position = Vector2(12, 10)
    pad_readout.add_theme_font_size_override("font_size", 13)
    pad_readout.add_theme_color_override("font_color", Color("#f9ecd5"))
    pad_panel.add_child(pad_readout)
    help_panel = ColorRect.new()
    help_panel.name = "ControlsHelp"
    help_panel.color = Color(0.035,0.075,0.074,0.91)
    help_panel.position = Vector2(14,138)
    # Height is set from the text once it is built, further down. It was a
    # fixed 212 px against a list that had long outgrown it, so most of the
    # controls were printed over open sky with no panel behind them, and the
    # block keys added to the bottom would have landed in the worst of it.
    # Measuring the label instead means the next line added to the list
    # cannot put it back.
    help_panel.size = Vector2(650,212)
    help_panel.visible = false
    canvas.add_child(help_panel)
    var instructions := Label.new()
    instructions.position = Vector2(14,12)
    instructions.add_theme_font_size_override("font_size",15)
    instructions.add_theme_color_override("font_color",Color("#f9ecd5"))
    instructions.text = "LANDWORKS  •  CONTROLS"
    instructions.text += "\nTab - change machine     Z/C - orbit camera"
    instructions.text += "\nTractor: W/S travel, A/D steer"
    instructions.text += "\nXC90: W go, S brake (hold at a stop for reverse), A/D steer, Space handbrake"
    instructions.text += "\nExcavator, ISO pattern (F6 swaps to SAE):"
    instructions.text += "\n   W/X arm      8/2 or I/K boom      keypad/row 4/6 or P/; bucket"
    instructions.text += "\n   A/D slew      keypad 7/9 boom offset      S stop tracks"
    instructions.text += "\n   arrows: left/right track (Shift reverses), up/down blade"
    instructions.text += "\n   O/L arm works in either pattern; Tab goes on to the car"
    instructions.text += "\nG - arm the lifting chain near a load; press G again to drop it"
    instructions.text += "\nM - change tool: bucket, auger, grab. With the grab on:"
    instructions.text += "\n   bucket lever tilts it; Shift+4/6 (pad: hold X with the bucket stick)"
    instructions.text += "\n   close and open the jaws, which hold where left"
    instructions.text += "\n   keypad 7/9 or [ ] (pad: D-pad left/right) turn the grab round"
    instructions.text += "\nJ — put out another site block      U — clear the block bay"
    instructions.text += "\n   blocks interlock when set down roughly square; lifting one"
    instructions.text += "\n   out breaks its interlock, and a wall pushed over comes apart"
    instructions.text += "\nR — dump soil      N/B — tip the trailer; the tailgate drops itself"
    instructions.text += "\n   The rollover tipper by the shed hitches the same way; N/B roll its bin"
    instructions.text += "\nM — swap the bucket for the post-hole auger (on its stand east of the excavator); Space starts and stops it"
    instructions.text += "\nF5 - save the site now      Esc - save and quit"
    instructions.text += "\nF12 - the full readout (the HUD is kept short); the map, top right, turns with the view"
    instructions.text += "\nF8 — reset all machines to start (the ground stays as dug)"
    instructions.text += "\nH — drop the hitch; reverse the ball under the ring to re-couple"
    instructions.text += "\nV — cab/follow   Arrows / right-drag — look   Home — centre"
    # The pad section is generated from the bindings, not typed out.
    #
    # Written by hand it drifted every time the layout moved. It was still
    # promising a PlayStation pad; after the reset button was moved it spent a
    # release telling the player that Plus changed machines; and it named the
    # face buttons by Godot's Xbox-shaped position names, so "A" meant the
    # button with B moulded into it. A control list that lies is worse than
    # none, so this one cannot: it prints whatever is bound, under the name
    # printed on this pad.
    instructions.text += "\nController - %s:" % ("as you set it up (F7)"
        if pad.saved else "shipped layout, F7 to change it")
    for row in [
            ["Arm out/in", "arm"], ["Slew", "swing"],
            ["Boom (pull back raises)", "boom"], ["Bucket curl", "bucket"],
            ["Left track forward", "track_left_fwd"],
            ["Left track reverse", "track_left_rev"],
            ["Right track forward", "track_right_fwd"],
            ["Right track reverse", "track_right_rev"],
            ["Blade up / down", "blade_up"],
            ["Boom offset left / right", "offset_left"],
            ["Tractor forward / reverse", "drive_forward"],
            ["Tractor steering", "steer"],
            ["Strap and hitch", "couple"],
            ["Empty the bucket", "dump_spoil"],
            ["Auger / mower blades / car handbrake", "auger_run"],
            ["Cab or follow view", "view"],
            ["Centre the cab view", "look_reset"],
            ["Site menu (jobs, weather, blocks, save)", "site_menu"],
            ["Reset the machines", "reset_machines"],
            ["Change machine", "swap_machine"]]:
        instructions.text += "\n   %s: %s" % [row[0], pad.human_for(row[1])]
    instructions.text += "\n   the sticks do not drive the tracks - the four track controls do"
    instructions.text += "\n   Tractor: D-pad up/down raises the rear blade, or tips the trailer;"
    instructions.text += "\n   right stick turns the camera"
    instructions.text += "\n   F7 bind the pad      F9 show what the pad is reporting"
    instructions.text += "\n   Soil tips out when you turn the bucket over - there is no dump button"
    instructions.text += "\n   Rear blade: drop the trailer (H), reverse the links onto the blade; Q/E lift, H drops it"
    instructions.text += "\n   F3 next grading job      F4 cut/fill overlay on or off"
    instructions.text += "\n   F11 weather: fine, rain, storm - rain fills what you dig; the creek is past the east gate"
    instructions.text += "\nMouse wheel — zoom   F2 — inspection view   F1 — close help"
    help_panel.add_child(instructions)
    # The panel is only a background; the label grows to its own text. Fit one
    # to the other here rather than keeping a number in step by hand.
    help_panel.size.y = instructions.position.y * 2.0 \
        + instructions.get_minimum_size().y

func _select_machine(which: int) -> void:
    if rig_visuals != null and rig_visuals.cab != null:
        rig_visuals.cab.set_seated(false)
        camera.current = true
    active_machine = which
    # Switch to the left-front quarter when operating the excavator: it
    # shows its boom silhouette, side cab glazing and seated driver,
    # instead of an almost opaque rear counterweight.
    orbit_yaw = 0.72 if which == 0 else (0.30 if which == 2 else -0.94)
    # Snap the followed heading to the machine being taken over, so switching
    # machines does not swing the camera round from wherever the other one was.
    var taken: Node3D = tractor if which == 0 else (car if which == 2 else digger.upper)
    var facing := Vector2(taken.global_transform.basis.z.x,
        taken.global_transform.basis.z.z)
    if facing.length() > 0.05:
        camera_heading = atan2(facing.x, facing.y)
    tractor.controlled = which == 0 and not smoke
    digger.operated = which == 1 and not smoke
    if car != null:
        car.controlled = which == 2 and not smoke
    camera_zoom = 1.0

func _unhandled_input(event: InputEvent) -> void:
    var cab: Node3D = rig_visuals.cab
    if event is InputEventKey and event.pressed and not event.echo:
        if event.keycode == KEY_V and active_machine == 1:
            cab.set_seated(not cab.seated)
            if not cab.seated: camera.current = true
        elif event.keycode == KEY_V and active_machine == 0:
            tractor_seat = not tractor_seat
        if event.keycode == KEY_HOME: cab.reset_look()
        if event.keycode == KEY_F3 and grading != null: _next_job()
        if event.keycode == KEY_F4 and grading != null: grading.toggle_overlay()
        if event.keycode == KEY_F11 and weather != null: weather.cycle()
        if event.keycode == KEY_F12: hud_details = not hud_details
    if cab.seated:
        if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
            cab.look(-event.relative.x*0.12,-event.relative.y*0.12)
        return
    if event is InputEventMouseButton and event.pressed:
        if event.button_index == MOUSE_BUTTON_WHEEL_UP:
            camera_zoom = clampf(camera_zoom*0.88,0.48,1.65)
        elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
            camera_zoom = clampf(camera_zoom/0.88,0.48,1.65)

func _current_surface(x: float) -> Dictionary:
    return SOIL.profile("soft_clay" if x > CLAY_START_X else "hardpack")

func _update_track_ground() -> void:
    if digger == null or earth == null:
        return
    var current: Transform3D = digger.undercarriage.global_transform
    if not previous_track_transform_valid:
        previous_track_transform = current
        previous_track_transform_valid = true
        return
    var travel: float = current.origin.distance_to(previous_track_transform.origin)
    var turn: float = current.basis.z.angle_to(previous_track_transform.basis.z)
    # A reset or a test teleport is not a tread pass across every cell between
    # the two positions.
    if travel > 0.75 or turn > 0.35:
        previous_track_transform = current
        return
    if earth.material_mechanics and digger.soil_contact_count >= 2:
        var machine_mass := 0.0
        for part in [digger.undercarriage, digger.upper, digger.boom,
                digger.stick, digger.bucket]:
            if is_instance_valid(part):
                machine_mass += part.mass
        var lifted_load: RigidBody3D = digger.attached_load
        if is_instance_valid(lifted_load) and earth.has_position(lifted_load.global_position):
            if lifted_load.global_position.y > earth.surface_height(lifted_load.global_position) + 0.18:
                machine_mass += lifted_load.mass
        var footprint_m2 := 2.0 * 2.85 * 0.45
        var pressure_kpa := machine_mass * 9.81 / footprint_m2 / 1000.0
        var commands: Vector2 = digger.last_track_command_mps
        var speeds: Vector2 = digger.last_track_slip_mps
        var left_slip := absf(commands.x - speeds.x) / maxf(absf(commands.x), 0.35)
        var right_slip := absf(commands.y - speeds.x) / maxf(absf(commands.y), 0.35)
        var slip_ratio := maxf(left_slip, right_slip)
        earth.deform_track_sweep(previous_track_transform, current,
            0.45, 2.85, pressure_kpa, slip_ratio)
    previous_track_transform = current

# How far under the field a loose body has to be before it is put back.
#
# This has to clear everything that is legitimately below the local surface,
# and more is than you would think: measured, seven yard blocks and the
# suspended test load sit between 0.2 and 1.0 m under it in an ordinary run,
# because spoil heaps over them and because a block settles into the ground
# it is standing on. Lifting those was wrong - it teleported a load that was
# hanging off a chain.
#
# A body that has gone THROUGH the collider is not ambiguous: it falls to
# bedrock at -10 m and sits there, about ten metres under. Digging lowers the
# surface with the body, so a machine working at the bottom of a deep trench
# never reads as sunken either. Three metres sits in the gap with room on
# both sides.
const SUNKEN_M := 3.00
# Looking at every loose body every tick is wasted work; a body that has
# fallen through is gone for good, so finding it a fifth of a second
# later costs nothing.
const SUNKEN_SWEEP_TICKS := 24
var sunken_clock := 0
var sunken_recovered := 0

# Put back anything loose that has ended up under the field.
func _lift_sunken_bodies() -> void:
    var loose: Array = []
    loose.append_array(props)
    if block_yard != null:
        loose.append_array(block_yard.blocks)
    for body in loose:
        if not is_instance_valid(body) or not body.is_inside_tree():
            continue
        if body is not RigidBody3D or body.freeze:
            continue
        var at: Vector3 = body.global_position
        if not earth.has_position(at):
            continue
        var ground: float = earth.surface_height(at)
        if at.y > ground - SUNKEN_M:
            continue
        # Back on the surface, standing still. Its own collision shape
        # settles it from there; dropping it in at a guessed height is
        # what the resting pass is for.
        body.linear_velocity = Vector3.ZERO
        body.angular_velocity = Vector3.ZERO
        var back: Transform3D = body.global_transform
        back.origin.y = ground + 0.45
        body.global_transform = back
        sunken_recovered += 1
        print("LIFTED_FROM_UNDER_FIELD body=", body.name,
            " was_y=", at.y, " ground_y=", ground)

func _physics_process(delta: float) -> void:
    # The probe's frame is closed HERE, at the top, which closes the tick
    # before this one. Godot ticks a parent before its children, so the soil
    # node's own _physics_process runs after this function returns: closing
    # the frame at the bottom would file every soil measurement one tick late
    # and split each spike away from the frame it actually lengthened.
    PROBE.end_frame()
    # A loose body that has gone through the soil collider is lost for
    # good unless something puts it back, and they do go through. Change the
    # ground and the whole collider is replaced; reset_smoke, which cuts and
    # releases soil, loses six to eight loose bodies every run - measured on
    # an unmodified tree as well as a changed one, while a boot that leaves
    # the ground alone loses none. They end up at rest on
    # bedrock at -10 m, where nothing can reach them - a heightfield has
    # no underside - so a block simply disappears out of the yard.
    #
    # It read as a flaky test rather than a bug because reset_smoke only
    # watches for drift over the last second of its run, so whether it
    # noticed depended on when in the boot a body happened to drop.
    sunken_clock += 1
    if sunken_clock >= SUNKEN_SWEEP_TICKS:
        sunken_clock = 0
        _lift_sunken_bodies()
    # Machine and loose-body contact forces all run in the same Jolt world.
    if soil_settle_ticks > 0:
        soil_settle_ticks -= 1
        var lip: Vector3 = digger.bucket.to_global(digger.bucket_tip)
        if restore_lip_valid and lip.distance_to(restore_lip) < SOIL_RESTORE_CALM_M:
            soil_restore_calm += 1
            if soil_restore_calm >= SOIL_RESTORE_CALM_TICKS:
                soil_settle_ticks = 0
        else:
            soil_restore_calm = 0
        restore_lip = lip
        restore_lip_valid = true
    else:
        restore_lip_valid = false
        soil_restore_calm = 0
    tractor.ground_mu_override = 0.53 if tractor.global_position.x > CLAY_START_X else T.GROUND_MU
    PROBE.enter("world physics")
    _update_hitch()
    _update_rear_blade(delta)
    _update_mowing(delta)
    PROBE.enter("  strap search")
    if grab == null or not grab.mounted:
        digger.update_strap(_strap_candidates())
    # The chain has a piece of the old shed: it is taken - out of the
    # structure if it was standing, or woken where it lay.
    var on_chain: RigidBody3D = digger.attached_load
    if on_chain != null and on_chain.has_meta("shed_owner") and on_chain.freeze:
        on_chain.get_meta("shed_owner").free_piece(on_chain)
    PROBE.leave("  strap search")
    # Placement and interlock run after the solver has stepped, so what the
    # yard reads is where the blocks actually ended up this tick. It is handed
    # whatever is on the strap, because a block being lifted has to be cut free
    # of the wall it came out of.
    if block_yard != null:
        PROBE.enter("  block yard")
        block_yard.step(delta, digger.attached_load)
        PROBE.leave("  block yard")
    PROBE.enter("  track soil")
    _update_track_ground()
    PROBE.leave("  track soil")
    digger.arrows_look = rig_visuals != null and rig_visuals.cab != null and rig_visuals.cab.seated
    if settle_tick >= 0:
        settle_tick += 1
        if settle_tick >= 180:
            _resettle_start_state()
            settle_tick = -1
    digger.surface_profile = _current_surface(digger.undercarriage.global_position.x)
    # Trailer tipping: real hinge torque, not a scripted tray transform.
    if not smoke and is_instance_valid(trailer):
        # The D-pad tips the tray while the tractor is the machine in hand.
        # On the excavator those same buttons work the blade and the offset,
        # so there is nothing to share between them.
        var tray_pad := 0.0
        if active_machine == 0 and not (rear_blade != null and rear_blade.coupled) and not _deck_on():
            tray_pad = pad.value("blade_up") - pad.value("blade_down")
        _towed().command_tip(float(Input.is_key_pressed(KEY_N))
            - float(Input.is_key_pressed(KEY_B)) + tray_pad, delta)
    PROBE.enter("  prop ground drag")
    for item in props:
        if not is_instance_valid(item):
            continue
        # Asleep is at rest: no drag to apply, and the ground under it has
        # not changed since it was last given that ground's friction.
        if item.sleeping:
            continue
        var p: Dictionary = _current_surface(item.global_position.x)
        # A block keeps the friction it was cast with.
        #
        # This loop gives every loose prop the friction of the ground it is
        # standing on, which is right for a log or a crate lying on soil. A
        # concrete block is not that: it mostly sits on another block, and
        # what matters is concrete on concrete. Handing it the ground's
        # object_mu dropped it from the 0.74 it is built with to 0.43 on
        # hardpack - so a wall crept, and a machine that drove onto a block
        # found itself on something far more slippery than the track model
        # thought it was standing on.
        var is_block: bool = block_yard != null and block_yard.is_block(item)
        if not is_block                 and prop_surfaces.get(item.get_instance_id(), "") != str(p["name"]):
            var phys := PhysicsMaterial.new()
            phys.friction = float(p["object_mu"])
            item.physics_material_override = phys
            prop_surfaces[item.get_instance_id()] = str(p["name"])
        if item != digger.test_mass or item.global_position.x > CLAY_START_X:
            SOIL.apply_ground_resistance(item, p)
    PROBE.leave("  prop ground drag")
    PROBE.enter("  far sleep")
    _far_sleep()
    PROBE.leave("  far sleep")
    PROBE.enter("  cut and discharge")
    # Tell the ground where the machines are, so it can leave the far field
    # alone: distant chunk meshes wait their turn and the background
    # stability sweep does not walk ground nobody is near.
    var watching: Array[Vector3] = []
    if is_instance_valid(digger) and is_instance_valid(digger.undercarriage):
        watching.append(digger.undercarriage.global_position)
    if is_instance_valid(tractor):
        watching.append(tractor.global_position)
    earth.set_focus(watching)
    # And which of them are working ground, for the 0.15 m detail: the
    # excavator always, the tractor while its blade is cutting or a tray it
    # pulls is tipping - and for a few seconds after, so a pause between
    # passes does not drop the ground back to coarse.
    var now_ms := Time.get_ticks_msec()
    if rear_blade != null and rear_blade.last_cut_force_n > 1.0:
        tractor_worked_ms = now_ms
    if now_ms - earth.last_discharge_ms < 3000:
        tractor_worked_ms = maxi(tractor_worked_ms, earth.last_discharge_ms)
    var working: Array[Vector3] = []
    if is_instance_valid(digger) and is_instance_valid(digger.undercarriage):
        working.append(digger.undercarriage.global_position)
    if is_instance_valid(tractor) and now_ms - tractor_worked_ms < 3000:
        working.append(tractor.global_position)
    earth.set_fine_focus(working)
    _update_earthworks(delta)
    if auger != null and auger.mounted:
        auger.step(delta, 1.0 if auger_running else 0.0)
    if grab != null and grab.mounted:
        _update_grab(delta)
    if water != null:
        water.watch_point("bucket", digger.bucket.to_global(_cutting_edge_local()))
        if rear_blade != null:
            water.watch_point("blade", rear_blade.global_position)
    _update_fx(delta)
    PROBE.leave("  cut and discharge")
    PROBE.leave("world physics")
    if not smoke:
        return
    smoke_time += delta
    tractor.benchmark_throttle = 0.70 if smoke_time > 2.0 and smoke_time < 13.0 else 0.0
    tractor.benchmark_brake = 0.8 if smoke_time >= 13.0 else 0.0
    var delta_tractor: Vector3 = tractor.global_position - tractor_start
    var delta_excavator: Vector3 = digger.undercarriage.global_position - excavator_start
    var delta_crate: Vector3 = digger.test_mass.global_position - prop_start
    max_tractor_travel = maxf(max_tractor_travel, Vector2(delta_tractor.x, delta_tractor.z).length())
    max_crawler_travel = maxf(max_crawler_travel, Vector2(delta_excavator.x, delta_excavator.z).length())
    max_prop_travel = maxf(max_prop_travel, Vector2(delta_crate.x, delta_crate.z).length())
    var boom_change: float = absf(rad_to_deg(digger._joint_angle("boom") - initial_boom))
    max_boom_change = maxf(max_boom_change, boom_change)
    if smoke_time <= BOOM_COMMAND_WINDOW_S:
        max_boom_change_commanded = maxf(max_boom_change_commanded, boom_change)
    var hitch_gap := tractor.to_global(TRACTOR_HITCH_LOCAL).distance_to(
        trailer.to_global(trailer.HITCH_POINT))
    # Only a coupled hitch has an error to report; an uncoupled trailer is
    # simply parked, not a joint that has pulled apart.
    if hitch_coupler != null and hitch_coupler.is_coupled():
        max_hitch_error = maxf(max_hitch_error, hitch_gap)
    var up: Vector3 = digger.undercarriage.global_transform.basis.y.normalized()
    max_tilt = maxf(max_tilt, rad_to_deg(acos(clampf(up.dot(Vector3.UP), -1.0, 1.0))))
    peak_pressure = maxf(peak_pressure, float(digger.hydraulic_state.get("pressure_mpa", 0.0)))
    smoke_log_elapsed += delta
    if smoke_file != null and smoke_log_elapsed >= 0.25:
        smoke_log_elapsed -= 0.25
        smoke_file.store_csv_line(PackedStringArray([
            "%.3f" % smoke_time, "%.3f" % max_tractor_travel,
            "%.3f" % max_crawler_travel, "%.3f" % max_prop_travel,
            "%.3f" % max_boom_change, "%.3f" % max_hitch_error,
            "%.3f" % max_tilt, "%.3f" % peak_pressure,
            str(digger.ground_contact_count)
        ]))
    if smoke_time >= SMOKE_DURATION_S:
        _finish_smoke()

func _update_earthworks(delta: float) -> void:
    _update_damage(delta)
    _gum_contacts(delta)
    # With the grab on, the bucket is its carrier: no shell, no soil.
    if grab != null and grab.mounted:
        if earth.material_mechanics:
            _update_blade_push()
            _update_tray_discharge(delta)
        return
    if earth.material_mechanics:
        _update_material_mechanics(delta)
        _update_blade_push()
        _update_tray_discharge(delta)
        return
    # Engine-driven physical lip path: no soil is excavated by an animation or
    # player pressing a magical remove-soil button. The bucket must reach an
    # actual bank and move through it while below the soil surface.
    var lip: Vector3 = digger.bucket.to_global(_cutting_edge_local())
    if not previous_bucket_lip_valid or soil_settle_ticks > 0:
        previous_bucket_lip = lip
        previous_bucket_lip_valid = true
        return
    var lip_motion := lip - previous_bucket_lip
    var free_volume := maxf(0.0, earth.MAX_BUCKET_M3 - soil_bucket_m3)
    if free_volume > 0.0001 and earth.has_position(lip):
        var result: Dictionary = {"volume_m3":0.0,"force_n":0.0}
        if _bucket_cut_intent() and _bucket_cut_pose_valid(lip_motion):
            result = earth.cut_sweep(previous_bucket_lip, lip, 0.76, free_volume)
        var cut_volume: float = result["volume_m3"]
        if cut_volume > 0.0:
            soil_bucket_m3 += cut_volume
            maximum_excavated_m3 += cut_volume
            # Choose material from the actual excavated cells, not just
            # a guessed world-X dividing line.
            soil_bucket_material = earth.bucket_display_kind()
            var reaction_n: float = result["force_n"]
            # Push back on the REAL Jolt bucket at the tooth edge; this force
            # can oppose the cylinder motor, react through arm pins and tip
            # the chassis rather than being a cosmetic cutting effect.
            if lip_motion.length() > 0.002:
                digger.bucket.apply_force(
                    -lip_motion.normalized() * reaction_n,
                    lip - digger.bucket.global_position)
        elif earth.has_position(lip):
            _apply_uncut_bucket_contact(lip,
                lip - digger.bucket.global_position,
                lip_motion / maxf(delta, 0.0001))
    previous_bucket_lip = lip
    var player_dump := spoil_dump_request or (not smoke and active_machine == 1 and (Input.is_key_pressed(KEY_R) or pad.pressed("dump_spoil")))
    # Soil leaves the bucket because of how the bucket is being HELD, not
    # because of one joint's angle. The old test read _joint_angle("bucket")
    # against a fixed 0.32, which ignores the boom and arm entirely: at the
    # same bucket angle the shell sits 34 degrees differently in the world
    # depending on where the boom is holding it. Measured across the band and
    # four arm poses, the bucket's own +Y comes nearest to world up exactly at
    # the dumping pose, so that is what decides it, and the soil runs out
    # faster the further over it goes rather than all at once.
    var shell_up: float = digger.bucket.global_transform.basis.y.normalized().dot(Vector3.UP)
    var tipped_out: float = smoothstep(0.80, 0.95, shell_up)
    if soil_bucket_m3 > 0.0001 and (player_dump or tipped_out > 0.0):
        # How fast it pours, set by how long a FULL bucket should take
        # rather than by a fixed volume per second. A flat 0.115 m3/s was
        # tuned against a 0.50 m3 bucket; at 1.15 m3 the same number is
        # ten seconds of holding the lever to empty one load, and what
        # the player sees meanwhile is 0.1 m3 spread over a tray 2.3 m2
        # in area - 50 mm of dirt inside 340 mm boards, which reads as an
        # empty trailer. Tied to the capacity so resizing the bucket
        # cannot put the two out of step again.
        var rate: float = earth.MAX_BUCKET_M3 / BUCKET_EMPTY_S
        if not player_dump:
            rate *= tipped_out
        var release_volume := minf(soil_bucket_m3, delta * rate)
        var released: float = earth.release_soil(
            lip + Vector3.UP * 0.14, digger.bucket.linear_velocity,
            release_volume, soil_bucket_material)
        soil_bucket_m3 -= released
        maximum_dumped_m3 += released
    soil_mass_error_m3 = earth.ground_volume_m3() + soil_bucket_m3 +         earth.mobile_volume_m3() + earth.offsite_m3 - earthwork_start_m3

func _cut_budget(lip: Vector3, direction: Vector3, delta: float) -> Dictionary:
    var force := INF
    var power := 0.0
    var active := false
    for key in ["boom","stick","bucket"]:
        var speed := absf(float(digger.hydraulic_state.get("speeds",{}).get(key,0.0)))
        if speed < 0.005: continue
        active = true
        var body: Node3D = digger.get(key)
        var axis: Vector3 = body.global_basis.x.normalized()
        var lever := absf((lip-body.global_position).cross(direction).dot(axis))
        var torque := float(digger.hydraulic_state.get("torque_caps",{}).get(key,0.0))
        force = minf(force,torque/maxf(lever,0.15))
        power += torque*speed
    power = minf(power,float(digger.hydraulic_state.get("hydraulic_power_kw",0.0))*1000.0)
    return {"force":force if active else 0.0,"work":power*delta}

func _bucket_cut_pose_valid(movement: Vector3) -> bool:
    if movement.length() < 0.0005 or digger == null or digger.bucket == null:
        return false
    var tooth_axis: Vector3 = digger.bucket.global_basis * _cutting_edge_local().normalized()
    tooth_axis = tooth_axis.normalized()
    # A broad working range is allowed, but the teeth must be aimed into the
    # bank. A nearly horizontal or upward-facing edge can scrape, not excavate.
    if tooth_axis.dot(Vector3.DOWN) < 0.12:
        return false
    var motion := movement.normalized()
    # A nearly vertical lift is extraction, not a cutting pass. Downward entry
    # and ordinary inward/curling passes remain valid.
    if motion.y > 0.70:
        return false
    var tooth_plan := Vector3(tooth_axis.x, 0.0, tooth_axis.z)
    var motion_plan := Vector3(movement.x, 0.0, movement.z)
    if tooth_plan.length_squared() > 0.04 and motion_plan.length_squared() > 0.0001:
        if motion_plan.normalized().dot(tooth_plan.normalized()) < -0.86:
            return false
    return true

func _apply_uncut_bucket_contact(point: Vector3, arm: Vector3,
        velocity: Vector3) -> void:
    # The mutable terrain is excluded from Jolt contacts. This spring-damper
    # reaction gives the non-cutting shell and a badly presented tooth a firm
    # stop instead of letting the rigid bucket bury itself without excavation.
    var penetration: float = float(earth.surface_height_mesh(point)) - point.y
    if penetration <= 0.0:
        return
    # Use a true spring-damper: downward motion increases resistance, while
    # upward motion removes it. The old one-sided term kept pushing upward
    # as the bucket rebounded, making hard ground feel like a trampoline.
    var normal_force := clampf(penetration * 90000.0 - velocity.y * 16000.0,
        0.0, 28000.0)
    var planar := Vector3(velocity.x, 0.0, velocity.z)
    var drag := Vector3.ZERO
    if planar.length() > 0.01:
        # Teeth and a heel pressed into soil grip it. At 0.18 of the contact
        # force (5 kN at most) a bucket the machine was standing on skated,
        # and with the front lifted on the boom the whole machine pivoted
        # and slid about it "like on ice" - measured 170 degrees and 7.5 m.
        #
        # Only while the machine is LEANING on the bucket - tracks off the
        # ground at the front. Applied always, it held the bucket back in
        # the soil through a curl and buried the shell 205 mm, against
        # playable_dig_regression's 60.
        var leaning: bool = digger.ground_contact_count < 4
        if leaning:
            drag = -planar.normalized() * minf(normal_force * BUCKET_GROUND_MU,
                planar.length() * 60000.0)
        else:
            drag = -planar.normalized() * minf(normal_force * 0.18, planar.length() * 6500.0)
    digger.bucket.apply_force(Vector3.UP * normal_force + drag, arm)

func _smooth_bucket_shell() -> void:
    var shell_local := _cutting_edge_local() + Vector3(0.0, 0.12, 0.10)
    var shell: Vector3 = digger.bucket.to_global(shell_local)
    if not previous_bucket_shell_valid or soil_settle_ticks > 0 or not _bucket_cut_intent():
        previous_bucket_shell = shell
        previous_bucket_shell_valid = true
        return
    var shell_start := previous_bucket_shell
    var movement: Vector3 = shell - shell_start
    previous_bucket_shell = shell
    if movement.length() < 0.002 or not earth.has_position(shell):
        return
    var gap: float = float(earth.surface_height_mesh(shell)) - shell.y
    # Going DOWN into soil, before the sweep's own depth window, because the
    # sweep gives up entirely past 130 mm and that is exactly where a plunge
    # ends up. The shell displaces the soil it arrives in, at the rate it
    # arrives: its own width by its bearing arc by how far it came down this
    # tick. Self-limiting, since a shell that has stopped descending sweeps
    # no volume, and volume-conserving - the soil goes to a berm around the
    # tool, not into the bucket.
    #
    # Took playable_dig_regression's plunge phase from 205 mm of shell
    # penetration to 45 mm. The gate's peak then moved to the CURL phase, at
    # 76-93 mm against its 60 mm limit. Those curl peaks turned out to be the
    # stepped nearest-column ground (see earth.surface_height_mesh); against
    # the drawn surface the curl reads 45-52 mm.
    #
    # DO NOT drive this from the guard's per-contact descent to catch the
    # curl as well. Tried: the arc's own points carry the bucket's
    # rotational velocity, so removing soil at that rate digs a hole the
    # bucket then falls into faster, which removes more - it ran away to
    # 816 mm of penetration at 13.3 m/s. The curl needs the shell's swept
    # VOLUME cleared along its arc, not a descent rate at a point.
    #
    # Nor is it worth BATCHING to spare the collider rebuilds: owing the
    # volume and spending it in 4 litre lumps left the shell buried
    # between flushes and took the curl from 76 mm to 97 mm.
    var descent: float = maxf(0.0, -movement.y)
    if descent > 0.0 and gap > 0.0 and gap < SHELL_PRESS_LIMIT_M:
        bucket_ground_press_m3 += earth.press_surface(shell,
            digger.bucket_width,
            descent * digger.bucket_width * BUCKET_ARC_LENGTH_M)
    if gap < -0.04 or gap > 0.13:
        return
    # What the shell GEOMETRICALLY sweeps, rather than a tuned fraction of
    # how far it travelled. The flat 0.035 m stood in for penetration and
    # a flat 0.0015 m3 ceiling was tuned against a 0.65 m bucket; neither
    # follows the tool. At 77 mm deep and 1.05 m wide the shell displaces
    # twice what the old limit allowed, so the surface could not keep out
    # of its way and the arc stayed visibly buried - 77 mm against the
    # 60 mm playable_dig_regression allows, measured in the curl phase.
    # Using the penetration itself needs no ceiling: a shell that is
    # barely in the ground sweeps barely any volume.
    var swept: float = movement.length() * digger.bucket_width \
        * clampf(gap, 0.0, BUCKET_ARC_LENGTH_M)
    earth.displace_surface_sweep(shell_start, shell, digger.bucket_width, swept)

# WHY THE MACHINE STOOD ITSELF UP ON ITS OWN BUCKET, and what fixed it.
# Reported as "the excavator seems to lift too easily when pushing boom
# down"; reproduced by boom_plant_smoke, which reaches out, plants the bucket
# and drives the boom down for five seconds. It lifted the whole
# undercarriage 1.02 m and pitched it 46 degrees.
#
# - The machine's own tipping load is sound. A steady upward force at the
#   bucket, 6.23 m out, with nothing else touching it, moves the machine 5
#   degrees at 27.4 kN and 18 degrees at 29.8 kN.
#
# - The cause was the boom's torque cap after all. The playable machine runs
#   the boom at torque_limit_overrides["boom"] = 100 kN.m, not the lab's
#   BOOM_TORQUE_LIMIT_NM, so an earlier round that lowered that constant (and
#   concluded the cap "does not bound the arm") never touched this machine.
#   Measured through the override at boom_plant_smoke's pose: a symmetric
#   cap of 75 kN.m or less stalls on the planted bucket with NO rise; 80 kN.m
#   or more tips the machine all the way to the boom stop (1.0 m, 46 deg) -
#   once it starts, the restoring moment falls as it pitches. A real boom
#   presses down on the rod side of its cylinder, about three quarters of the
#   head side that lifts, so excavator_work_lab._drive_hydraulics now caps
#   boom-down at torque_limit_overrides["boom_down"] = 74 kN.m. Lifting and
#   holding keep the full 100. Tucked in close the shorter lever still lets
#   the operator lift the machine on purpose (0.89 m with the stick at -1.8).
#
# - The STICK still takes hard Jolt contact with MutableSoilCollider if the
#   bucket sinks far enough, because only digger.bucket is excluded from that
#   collider. Not the cause of the self-lift, but still true.
#
# TRIED AND REVERTED earlier, in this function and _apply_uncut_bucket_contact:
# one shared reaction budget per tick, ceilinged by bearing capacity (150 kPa
# over a penetration-derived footprint), with the excess spent failing the
# ground into a berm. It got the lift from 1.02 m only to 0.91 m, and the
# yield rate it needed excavated 4.07 m3 from under the bucket in five
# seconds, taking playable_dig_regression's shell penetration from 89 mm to
# 398 mm. Soil reaction was never what lifted the machine.
func _guard_bucket_shell() -> void:
    # The soil heightfield is excluded from Jolt bucket contacts so the tooth
    # can use the force-before-cut solver. The old four points were placed
    # 120-220 mm above the nominal tooth tip; that left the real shell floor
    # below every guard sample, which is why the visible bucket could pass
    # through while the log still claimed the guard was enabled.
    # Contact the outer bottom arc behind the teeth, at both side plates and
    # the centre. The tooth line itself stays free to enter and cut soil.
    var profile := [Vector2(-0.68, -0.48), Vector2(-0.50, -0.37),
        Vector2(-0.32, -0.25)] # z, y in bucket-local metres
    var side_x: float = digger.bucket_width * 0.43
    var contacts: Array[Dictionary] = []
    var total_force := 0.0
    for row in profile:
        for x in [-side_x, 0.0, side_x]:
            var point: Vector3 = digger.bucket.to_global(Vector3(x, row.y, row.x))
            if not earth.has_position(point):
                continue
            var penetration := float(earth.surface_height_mesh(point)) - point.y
            if penetration <= 0.004:
                continue
            var arm: Vector3 = point - digger.bucket.global_position
            var velocity: Vector3 = digger.bucket.linear_velocity + \
                digger.bucket.angular_velocity.cross(arm)
            var normal_force := clampf(penetration * 500000.0 +
                maxf(0.0, -velocity.y) * 24000.0, 0.0, 100000.0)
            if normal_force <= 0.0:
                continue
            contacts.append({"point": point, "force": normal_force})
            total_force += normal_force
    # The REST of the shell: back plate, heel, the top edge of the mouth and
    # the side plates' outline. With only the bottom arc guarded, a curled
    # bucket pressed down on the boom went 442 mm into untouched ground at
    # the top corner of its mouth, and dragged back on the stick 650 mm,
    # without moving a gram of soil. These points bear only while their own
    # face points DOWN into the ground, so the open mouth and the teeth stay
    # free to take soil, and a face trailing up out of a cut is never held.
    #
    # Only the DEEPEST outline point at each of the three stations across
    # the bucket bears, so the whole outline is as stiff as one more row of
    # the arc. Every point in the ground pushing at once (up to 75 of them)
    # was far stiffer than one 120 Hz step can integrate: with the bucket
    # tucked under the machine and the front settling onto it, the burst
    # flung the bucket at 13 m/s and threw the machine 1.7 m up.
    #
    # And all three together carry at most OUTLINE_BEARING_N: about the
    # front of the machine stood on a curled bucket. Past that the ground
    # gives instead. Uncapped, a bucket pulled under the front on the stick
    # stop was squeezed between the dozer blade and a ground answering with
    # 300 kN, and Jolt resolved the squeeze by throwing the machine.
    if not bucket_outline_read:
        _read_bucket_outline()
    var bucket_basis: Basis = digger.bucket.global_basis
    var outline_contacts: Array[Dictionary] = []
    var outline_force := 0.0
    for x in [-side_x, 0.0, side_x]:
        var deepest := 0.004
        var deepest_point := Vector3.ZERO
        for entry in bucket_outline:
            var at: Vector2 = entry[0]
            var facing: Vector3 = bucket_basis * Vector3(0.0, entry[1].y, entry[1].x)
            if facing.normalized().y > -0.25:
                continue
            var point: Vector3 = digger.bucket.to_global(Vector3(x, at.y, at.x))
            if not earth.has_position(point):
                continue
            var penetration := float(earth.surface_height_mesh(point)) - point.y
            if penetration > deepest:
                deepest = penetration
                deepest_point = point
        if deepest <= 0.004:
            continue
        var arm: Vector3 = deepest_point - digger.bucket.global_position
        var velocity: Vector3 = digger.bucket.linear_velocity + \
            digger.bucket.angular_velocity.cross(arm)
        var normal_force := clampf(deepest * 500000.0 +
            maxf(0.0, -velocity.y) * 24000.0, 0.0, 100000.0)
        outline_contacts.append({"point": deepest_point, "force": normal_force})
        outline_force += normal_force
    var outline_scale := minf(1.0, OUTLINE_BEARING_N / maxf(outline_force, 1.0))
    for contact in outline_contacts:
        contact["force"] = float(contact["force"]) * outline_scale
        contacts.append(contact)
        total_force += float(contact["force"])
    # Several distributed forces hold the shell arc level. The smaller spring
    # previously let a commanded joint drive the shell 150 mm through soil.
    # Keep a high resistance ceiling, while damping only downward impact so an
    # escaping bucket is never pulled back into the ground.
    # A flat resistance ceiling; see the note above this function.
    var scale := minf(1.0, 300000.0 / maxf(total_force, 1.0))
    bucket_ground_force_n = total_force * scale
    for contact in contacts:
        var point: Vector3 = contact["point"]
        digger.bucket.apply_force(Vector3.UP * float(contact["force"]) * scale,
            point - digger.bucket.global_position)

# The bucket's side profile, from the visible bucket mesh: the convex hull of
# its vertices in the (z, y) plane, walked at 0.12 m spacing. Left out: the
# teeth (within 0.18 m of the cutting edge, which must enter soil to cut),
# the mouth (the hull edge from the teeth up to the top of the opening,
# where soil comes in), and anything the old bottom-arc points already hold.
func _read_bucket_outline() -> void:
    bucket_outline_read = true
    bucket_outline.clear()
    if digger == null or digger.bucket == null:
        return
    var inverse: Transform3D = digger.bucket.global_transform.affine_inverse()
    var cloud: Array[Vector2] = []
    var seen := {}
    for node in digger.bucket.find_children("*", "MeshInstance3D", true, false):
        var visual := node as MeshInstance3D
        if not visual.is_visible_in_tree() or visual.mesh == null:
            continue
        var to_bucket: Transform3D = inverse * visual.global_transform
        for surface in visual.mesh.get_surface_count():
            var arrays: Array = visual.mesh.surface_get_arrays(surface)
            if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null:
                continue
            for vertex in arrays[Mesh.ARRAY_VERTEX]:
                var local: Vector3 = to_bucket * vertex
                var flat := Vector2(local.z, local.y)
                var key := Vector2i((flat / 0.02).round())
                if not seen.has(key):
                    seen[key] = true
                    cloud.append(flat)
    if cloud.size() < 3:
        return
    var hull: Array[Vector2] = _hull_2d(cloud)
    var tooth3: Vector3 = _cutting_edge_local()
    var tooth := Vector2(tooth3.z, tooth3.y)
    var old_arc := [Vector2(-0.68, -0.48), Vector2(-0.50, -0.37), Vector2(-0.32, -0.25)]
    # The hull vertex at the teeth, and of its two neighbours the higher
    # one: the edge between them spans the mouth.
    var tooth_i := 0
    for i in hull.size():
        if hull[i].distance_to(tooth) < hull[tooth_i].distance_to(tooth):
            tooth_i = i
    var before: int = (tooth_i - 1 + hull.size()) % hull.size()
    var after: int = (tooth_i + 1) % hull.size()
    var mouth_a: int = tooth_i
    var mouth_b: int = before if hull[before].y > hull[after].y else after
    # Hull winding decides which side is outward.
    var area := 0.0
    for i in hull.size():
        area += hull[i].cross(hull[(i + 1) % hull.size()])
    for i in hull.size():
        var j: int = (i + 1) % hull.size()
        if (i == mouth_a and j == mouth_b) or (i == mouth_b and j == mouth_a):
            continue
        var a: Vector2 = hull[i]
        var b: Vector2 = hull[j]
        var edge: Vector2 = b - a
        if edge.length() < 0.001:
            continue
        var outward := Vector2(edge.y, -edge.x).normalized()
        if area < 0.0:
            outward = -outward
        var steps: int = maxi(1, int(ceil(edge.length() / 0.12)))
        for k in steps:
            var at: Vector2 = a.lerp(b, float(k) / float(steps))
            if at.distance_to(tooth) < 0.18:
                continue
            var held := false
            for arc_point in old_arc:
                if at.distance_to(arc_point) < 0.13:
                    held = true
            if not held:
                bucket_outline.append([at, outward])
    print("BUCKET_GUARD outline_points=", bucket_outline.size(), " hull=", hull.size())

static func _hull_2d(points: Array[Vector2]) -> Array[Vector2]:
    var sorted := points.duplicate()
    sorted.sort_custom(func(p: Vector2, q: Vector2) -> bool:
        return p.x < q.x or (p.x == q.x and p.y < q.y))
    var lower: Array[Vector2] = []
    for p in sorted:
        while lower.size() >= 2 and (lower[-1] - lower[-2]).cross(p - lower[-2]) <= 0.0:
            lower.pop_back()
        lower.append(p)
    var upper: Array[Vector2] = []
    for idx in range(sorted.size() - 1, -1, -1):
        var p: Vector2 = sorted[idx]
        while upper.size() >= 2 and (upper[-1] - upper[-2]).cross(p - upper[-2]) <= 0.0:
            upper.pop_back()
        upper.append(p)
    lower.pop_back()
    upper.pop_back()
    lower.append_array(upper)
    return lower

func _cutting_edge_local() -> Vector3:
    # The steel that actually meets the soil. The rigged model carries a
    # Bucket_Tip socket on the tooth line, 500 mm below and 800 mm ahead of
    # the bucket pin, so the edge is no longer a radial point on -Z.
    if rig_visuals != null:
        var tip: Vector3 = rig_visuals.bucket_tip_local()
        if tip.length_squared() > 0.0001:
            return tip
    var toe := digger.bucket.get_node_or_null("GroundHandlingToe") as CollisionShape3D
    if toe != null and toe.shape is BoxShape3D:
        var size: Vector3 = (toe.shape as BoxShape3D).size
        return toe.position + Vector3(0.0, -0.5*size.y, -0.5*size.z)
    return digger.bucket_tip

# The angle between the bucket floor, where it runs out to the teeth, and the
# direction the teeth are travelling: the rake angle of soil-cutting theory.
# Near zero the floor slices along its own line; 90 degrees is a flat plate
# shoved square into the bank; past that the bucket is going heel-first.
# MaterialBatch.resistance turns it into the wedge factors.
func _tooth_rake(motion: Vector3) -> float:
    if motion.length_squared() < 1e-12:
        return -1.0
    var tip := _cutting_edge_local()
    var face: Vector3 = digger.bucket.global_basis * (Vector3(0.0, tip.y, tip.z) - BUCKET_FLOOR_LOCAL)
    if face.length_squared() < 1e-6:
        return -1.0
    return acos(clampf(face.normalized().dot(motion.normalized()), -1.0, 1.0))

# What the load already in the bucket bears on the slice coming in under it.
# A new slice has to shoulder its way in against everything cut before it,
# which is why a bucket gets harder to fill the fuller it is and why a full
# one stops filling and starts pushing. Taken as the loaded soil's own
# weight over a heap that rises with the fill to the height of the mouth.
func _bucket_surcharge_pa() -> float:
    var held: float = earth.bucket_inventory.volume()
    if held <= 1e-6:
        return 0.0
    var fill: float = clampf(held / earth.MAX_BUCKET_M3, 0.0, 1.0)
    return earth.bucket_inventory.mass() / held * 9.81 * fill * BUCKET_MOUTH_M

func _bucket_cut_intent() -> bool:
    if not digger.operated and not digger.scripted_test:
        return false
    var commands: Dictionary = digger.cab_commands
    for key in ["boom", "stick", "bucket", "left_track", "right_track"]:
        if absf(float(commands.get(key, 0.0))) > 0.035:
            return true
    return false

func _update_material_mechanics(delta: float) -> void:
    var lip: Vector3 = digger.bucket.to_global(_cutting_edge_local())
    if not previous_bucket_lip_valid or soil_settle_ticks > 0:
        var state := PhysicsServer3D.body_get_direct_state(digger.bucket.get_rid())
        if state != null: bucket_empty_center = state.center_of_mass_local
        previous_bucket_lip = lip
        previous_bucket_lip_valid = true
        previous_bucket_shell_valid = false
        return
    var movement := lip-previous_bucket_lip
    var room := maxf(0.0,earth.MAX_BUCKET_M3-earth.bucket_inventory.volume())
    # A full bucket still has to get through the bank. It used to stop
    # cutting altogether and meet only the uncut-contact spring, whose
    # sideways drag is capped at 18% of a vertical push - so a full bucket
    # could be shoved through solid ground for next to nothing. Now it keeps
    # cutting against the full heap's surcharge, and what it cuts spills over
    # the lip ahead of it (earth.spill_ahead) instead of entering.
    var overflowing := room < BUCKET_SPILL_ROOM_M3
    var cut_room := maxf(room, BUCKET_SPILL_ROOM_M3)
    # Previous tick applied resistance. Commit only the measured solved path,
    # never the predicted path, and never backward/unpowered/stalled motion.
    if not pending_soil_contact.is_empty() and movement.length()>0.00001 \
            and _bucket_cut_intent():
        var direction: Vector3 = pending_soil_contact["direction"]
        if movement.normalized().dot(direction)>0.5 and _bucket_cut_pose_valid(movement):
            var proposal: Dictionary = earth.propose_cut(previous_bucket_lip,lip,digger.bucket_width,cut_room,
                _tooth_rake(movement),_bucket_surcharge_pa())
            var spill: MaterialBatch = MaterialBatch.new() if overflowing else null
            var result: Dictionary = earth.commit_cut(proposal,
                float(pending_soil_contact["force"]),float(pending_soil_contact["work"]),
                0, spill)
            maximum_excavated_m3 += float(result["volume_m3"])
            if spill != null:
                bucket_spilled_m3 += earth.spill_ahead(spill, lip,
                    movement / maxf(delta, 0.0001))
    # Predict only to establish the next contact reaction; nothing is removed.
    var arm: Vector3 = lip-digger.bucket.global_position
    var velocity: Vector3 = digger.bucket.linear_velocity+digger.bucket.angular_velocity.cross(arm)
    pending_soil_contact.clear()
    if _bucket_cut_intent() and velocity.length()>0.001 and earth.has_position(lip) \
            and _bucket_cut_pose_valid(velocity*delta):
        var direction := velocity.normalized()
        var proposal: Dictionary = earth.propose_cut(lip,lip+velocity*delta,digger.bucket_width,cut_room,
            _tooth_rake(velocity),_bucket_surcharge_pa())
        var resistance := float(proposal.get("force_n",0.0))
        if resistance>0.0:
            pending_soil_contact = _cut_budget(lip,direction,delta)
            pending_soil_contact["direction"] = direction
            # With the arm powered, the soil can only push back with the force
            # the thinner slice it actually takes mobilises (commit_cut scales
            # the slice to the same budget). Unpowered pushing (tracks only)
            # still meets the full bank resistance, so the bucket cannot
            # ghost through a bank without cutting.
            var budget_force := float(pending_soil_contact["force"])
            var reaction := resistance if budget_force <= 0.0 else minf(resistance,budget_force)
            digger.bucket.apply_force(-direction*reaction,arm)
    elif earth.has_position(lip):
        _apply_uncut_bucket_contact(lip, arm, velocity)
    previous_bucket_lip = lip
    _smooth_bucket_shell()
    _guard_bucket_shell()
    # Which layer it actually came out of, not the nearer of the two the
    # conserved mixture banks as. Dig through topsoil into clay and the load
    # in the bucket changes colour with it.
    soil_bucket_material = earth.bucket_display_kind()
    var manual_dump := spoil_dump_request or (not smoke and active_machine==1 and (Input.is_key_pressed(KEY_R) or pad.pressed("dump_spoil")))
    var opening: Vector3 = -digger.bucket.global_basis.y.normalized()
    var gravity_release := maxf(0.0,opening.dot(Vector3.DOWN)-0.12)
    var adhesion: float = earth.bucket_inventory.weighted("steel_adhesion_pa")
    # Provisional contact area. Wet cohesive material discharges more slowly;
    # R remains an explicit debugging override for sticky carryback.
    var retained_force := adhesion*0.035
    var weight: float = earth.bucket_inventory.mass()*9.81
    var flow := 1.0 if manual_dump else gravity_release*clampf((weight-retained_force)/maxf(weight,1.0),0.0,1.0)
    # Barely tipped - as it is through the start of a curl, with fresh soil
    # coming in - a bucket only dribbles; rolled right over it empties in a
    # second or two. One fast rate for both poured each new bite straight
    # back out under the shell and buried it 170 mm in
    # playable_dig_regression (60 allowed).
    var rolled := smoothstep(0.70, 0.95, opening.dot(Vector3.DOWN))
    var pour_rate: float = DUMP_RATE_M3S if manual_dump else lerpf(0.115, DUMP_RATE_M3S, rolled)
    if flow>0.0:
        var released: float = earth.release_soil(lip+Vector3.UP*0.14,
            velocity,minf(earth.bucket_inventory.volume(),delta*pour_rate*flow),soil_bucket_material)
        maximum_dumped_m3 += released
    soil_bucket_m3 = earth.bucket_inventory.volume()
    # Soil mass loads the real rigid body, preserving its instantaneous velocity.
    # Detailed shell dimensions supply an approximate local contents centre.
    var payload: float = earth.bucket_inventory.mass()
    var new_mass := bucket_empty_mass+payload
    var old_mass: float = digger.bucket.mass
    if new_mass > old_mass:
        # Captured bank soil starts at rest: conserve linear momentum when
        # attaching it. Discharged parcels inherit the bucket's velocity.
        digger.bucket.linear_velocity *= old_mass/new_mass
    digger.bucket.mass = new_mass
    if payload < 1e-6:
        digger.bucket.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_AUTO
    else:
        digger.bucket.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
        digger.bucket.center_of_mass = (bucket_empty_center*bucket_empty_mass+Vector3(0,0.20,-0.40)*payload)/new_mass
    # mass_error_kg() walked every column's constituent dictionary - 32,761
    # of them on this pad - and cost 143 ms in the tick it ran, twice a
    # second, which made it far and away the largest stall in the game. It
    # was a compatibility diagnostic that overwrote the volume balance
    # computed above with the same answer by a slower route, and the tests
    # that care call it directly. Gone from the frame.

func _finish_smoke() -> void:
    smoke_file.close()
    var f := FileAccess.open(_out("sandbox_summary.csv"), FileAccess.WRITE)
    if f == null:
        push_error("Failed to write sandbox physical test summary")
        get_tree().quit(5)
        return
    f.store_csv_line(PackedStringArray(["tractor_travel_m", "excavator_travel_m",
        "crate_travel_m", "boom_change_deg", "boom_commanded_deg",
        "max_hitch_error_m",
        "max_chassis_tilt_deg", "peak_hydraulic_pressure_mpa", "test_duration_s"]))
    f.store_csv_line(PackedStringArray([
        "%.3f" % max_tractor_travel, "%.3f" % max_crawler_travel,
        "%.3f" % max_prop_travel, "%.3f" % max_boom_change,
        "%.3f" % max_boom_change_commanded,
        "%.3f" % max_hitch_error, "%.3f" % max_tilt,
        "%.3f" % peak_pressure, "%.3f" % smoke_time
    ]))
    f.close()
    print("LANDWORKS_SANDBOX_TEST_COMPLETE ", _out("sandbox_summary.csv"))
    get_tree().quit(0)

func _process(delta: float) -> void:
    if rig_visuals.cab.seated:
        rig_visuals.cab.look(
            (float(Input.is_key_pressed(KEY_LEFT))-float(Input.is_key_pressed(KEY_RIGHT)))*delta*65.0,
            (float(Input.is_key_pressed(KEY_UP))-float(Input.is_key_pressed(KEY_DOWN)))*delta*50.0)
    if not smoke:
        var help_pressed := Input.is_key_pressed(KEY_F1)
        if help_pressed and not help_down:
            show_help = not show_help
            help_panel.visible = show_help
        help_down = help_pressed
        var pad_pressed := Input.is_key_pressed(KEY_F9)
        if pad_pressed and not pad_monitor_down:
            show_pad = not show_pad
            pad_panel.visible = show_pad
        pad_monitor_down = pad_pressed
        if Input.is_key_pressed(KEY_F5) and not save_key_down:
            _save_site_now()
        save_key_down = Input.is_key_pressed(KEY_F5)
        # Escape leaves, but not while the pad setup screen is up - Escape is
        # how that screen is closed.
        var leave := Input.is_key_pressed(KEY_ESCAPE) and pad_setup_screen == null
        if leave and not quit_key_down:
            _ask_to_quit()
        quit_key_down = leave
        if quit_asked:
            quit_asked_for += delta
            if quit_asked_for > 4.0:
                quit_asked = false
                quit_asked_for = 0.0
                quit_button.text = "Quit  (Esc)"
                site_status = "Quit cancelled"
        if show_pad:
            _refresh_pad_monitor()
        # Tab on the keyboard, and whatever "swap_machine" is bound to on the
        # pad. CI.switch_machine() also reads a raw joypad button, so it is
        # asked only for the key.
        var toggle := Input.is_key_pressed(KEY_TAB) or pad.pressed("swap_machine")
        if toggle and not toggle_down:
            # Tractor, excavator, car, and round again.
            _select_machine((active_machine + 1) % (3 if car != null else 2))
        toggle_down = toggle
        # M cycles the excavator's tools: bucket, auger, grab.
        var swap := Input.is_key_pressed(KEY_M) or auger_swap_request
        auger_swap_request = false
        if swap and not auger_key_down:
            site_status = cycle_tool()
        # The same button runs the mower deck's PTO on the tractor.
        var pto := active_machine == 0 and _deck_on() and bool(tractor.pto_available) and (
            Input.is_key_pressed(KEY_SPACE) or pad.pressed("auger_run"))
        if pto and not mower_pto_down:
            hook_status = mower.toggle_pto()
        mower_pto_down = pto
        var run := active_machine == 1 and (Input.is_key_pressed(KEY_SPACE) or pad.pressed("auger_run"))
        if run and not auger_run_key_down and auger != null and auger.mounted:
            auger_running = not auger_running
        auger_run_key_down = run
        # Two cutting heights: [ or the left offset button low, ] or the
        # right one high.
        if active_machine == 0 and _deck_on():
            var low := Input.is_key_pressed(KEY_BRACKETLEFT) or pad.pressed("offset_left")
            var high := Input.is_key_pressed(KEY_BRACKETRIGHT) or pad.pressed("offset_right")
            if (low or high) and not mower_cut_down:
                mower.set_cut(0 if low else 1)
                hook_status = "Cutting height %d mm" % int(round(mower.cut_height() * 1000.0))
            mower_cut_down = low or high
        auger_key_down = swap
        var reset_pressed := Input.is_key_pressed(KEY_F8) or pad.pressed("reset_machines")
        if reset_pressed and not reset_down:
            hook_status = reset_machines()
        reset_down = reset_pressed
        # Swap the excavator's control pattern, as the valve on a real machine
        # does. Nothing about the hydraulics changes, only which lever works
        # the boom and which works the arm.
        _pad_buttons()
        var setup_pressed := Input.is_key_pressed(KEY_F7)
        if setup_pressed and not pad_setup_down and pad_setup_screen == null:
            pad_setup_screen = PAD_SETUP.new(pad)
            pad_setup_screen.closed.connect(func(): pad_setup_screen = null)
            add_child(pad_setup_screen)
        pad_setup_down = setup_pressed
        var pattern_pressed := Input.is_key_pressed(KEY_F6)
        if pattern_pressed and not pattern_down:
            digger.sae_pattern = not digger.sae_pattern
            hook_status = ("Controls: SAE — left lever boom, right lever arm"
                if digger.sae_pattern
                else "Controls: ISO — left lever arm, right lever boom")
        pattern_down = pattern_pressed
        var joy := CI.joy_id()
        # One coupling button on the pad for both machines: it works the
        # strap on the excavator and the hitch on the tractor, so there is
        # nothing to remember when swapping between them.
        var couple_pad := pad.pressed("couple")
        # Only the keyboard and the bound control. A second raw joypad button
        # read here meant one more pad control doing something nobody had
        # bound it to, which is the same fault that had L and R slewing the
        # house while they drove the tracks.
        var hook_pressed := active_machine == 1 and (
            Input.is_key_pressed(KEY_G) or couple_pad)
        if hook_pressed and not hook_down:
            hook_status = (digger.toggle_hook(_strap_candidates()) if grab == null or not grab.mounted
                else "The chain is off while the grab is on (M changes tool)")
        hook_down = hook_pressed
        var drop_pressed := Input.is_key_pressed(KEY_H) or (
            active_machine == 0 and couple_pad)
        if drop_pressed and not drop_down and rear_blade != null and rear_blade.coupled:
            rear_blade.release()
            hook_status = "Blade dropped: drive clear, then reverse back onto it"
        elif drop_pressed and not drop_down and hitch_coupler != null and hitch_coupler.is_coupled():
            hitch_coupler.release()
            hook_status = "Hitch dropped: drive clear, then reverse back on"
        elif drop_pressed and not drop_down and _deck_on():
            hook_status = mower.drop()
        elif drop_pressed and not drop_down and mower != null and mower.near_parked():
            if mower.try_pickup(true):
                hook_status = "Deck on - %s or Space starts the blades" % pad.human_for("auger_run")
            else:
                hook_status = "Line the tractor up over the deck, then try again"
        elif drop_pressed and not drop_down and hitch_coupler != null:
            hook_status = "Hitch open: reverse the ball under the ring"
        drop_down = drop_pressed
        # J puts another block out, walking the catalogue so you get a varied
        # set rather than a pile of one size. U clears the bay back to its
        # starting wall and stock.
        var block_pressed := Input.is_key_pressed(KEY_J)
        if block_pressed and not block_spawn_down:
            var spawn_said := _spawn_block()
            if spawn_said != "":
                hook_status = spawn_said
        block_spawn_down = block_pressed
        _update_site_memory(delta)
        var clear_pressed := Input.is_key_pressed(KEY_U)
        if clear_pressed and not block_clear_down:
            var clear_said := _clear_blocks()
            if clear_said != "":
                hook_status = clear_said
        block_clear_down = clear_pressed
        if active_machine != 1:
            orbit_yaw -= CI.axis(joy, JOY_AXIS_RIGHT_X) * delta * 1.4
        orbit_yaw += (float(Input.is_key_pressed(KEY_C)) -
            float(Input.is_key_pressed(KEY_Z))) * delta * 1.2
    var target: Node3D = tractor if active_machine == 0 else digger.undercarriage
    if active_machine == 2:
        target = car
    # Follow the machine's own heading, smoothed, and ignore it while the body
    # is pitched far enough that its flattened forward is unreliable.
    # The view follows the BOOM's axis on the excavator, which is the house's
    # heading, not the undercarriage's: slewing turns what the operator is
    # looking at, while the tracks may be pointing anywhere. The camera still
    # sits over the undercarriage, so the machine does not swing about frame.
    var facing_body: Node3D = tractor if active_machine == 0 else digger.upper
    if active_machine == 2:
        facing_body = car
    var flat := Vector2(facing_body.global_transform.basis.z.x,
        facing_body.global_transform.basis.z.z)
    if flat.length() > 0.05:
        camera_heading = lerp_angle(camera_heading, atan2(flat.x, flat.y),
            clampf(delta * 3.0, 0.0, 1.0))
    var offset: Vector3 = (Vector3(0,0.65,-0.20) if active_machine == 0
        else Vector3(0,1.30,-1.45))
    if active_machine == 2:
        offset = Vector3(0, 1.05, -0.60)
    if inspection_view and active_machine == 1:
        offset.z -= 0.75
    # The look-at point rides in the machine's frame, so it stays ahead of the
    # machine rather than drifting to one side as it turns.
    var focus: Vector3 = target.global_position + Basis(Vector3.UP, camera_heading) * offset
    var inspect_pressed := Input.is_key_pressed(KEY_F2) or pad_inspect_request
    pad_inspect_request = false
    if inspect_pressed and not inspection_down:
        inspection_view = not inspection_view
        orbit_yaw = (-2.30 if active_machine == 0 else -1.95) if inspection_view else (0.72 if active_machine == 0 else -0.94)
    inspection_down = inspect_pressed
    var dist := (4.9 if active_machine == 0 else 7.9)*camera_zoom
    var height := (1.65 if active_machine == 0 else 2.6)*camera_zoom
    if active_machine == 2:
        dist = 7.2 * camera_zoom
        height = 2.1 * camera_zoom
    if inspection_view:
        height = 0.65*camera_zoom
        camera.fov = 46.0
    else:
        camera.fov = 58.0
    var yaw := camera_heading + orbit_yaw
    var wanted := focus + Vector3(sin(yaw) * dist, height, cos(yaw) * dist)
    camera.global_position = camera.global_position.lerp(wanted, clampf(delta * 4.5, 0.0, 1.0))
    camera.look_at(focus, Vector3.UP)
    if tractor_seat and active_machine == 0:
        # From the seat, looking where the model's driver looks: ahead and a
        # little down over the bonnet. The right stick still looks about.
        var eye: Vector3 = tractor.to_global(TRACTOR_EYE_LOCAL)
        var ahead: Vector3 = tractor.global_basis * Vector3(0.0, -0.34, -0.94).rotated(Vector3.UP, orbit_yaw - 0.72)
        camera.global_position = eye
        camera.fov = 70.0
        camera.look_at(eye + ahead, Vector3.UP)
    rig_visuals.update_bucket_fill(soil_bucket_m3,soil_bucket_material,earth.MAX_BUCKET_M3)
    if trailer_bin >= 0:
        # Drawn from the container's own ledger, so what is shown in the tray
        # is the same number the soil model is conserving.
        rig_visuals.update_tray_fill(earth.container_volume_m3(trailer_bin),
            TRAILER_TRAY_CAPACITY_M3, earth.container_display_kind(trailer_bin))
        # And tell the trailer what it is carrying, so the HUD can say.
        trailer.load_m3 = earth.container_volume_m3(trailer_bin)
        trailer.load_kg = earth.container_mass_kg(trailer_bin)
        trailer.load_kind = earth.container_kind(trailer_bin)
        trailer.load_blocks = _blocks_in_tray()
    if tipper_bin >= 0:
        tipper.update_fill(earth.container_volume_m3(tipper_bin))
        tipper.load_m3 = earth.container_volume_m3(tipper_bin)
        tipper.load_kg = earth.container_mass_kg(tipper_bin)
        tipper.load_kind = earth.container_kind(tipper_bin)
    _update_fill_gauges()
    var speed: float = tractor.linear_velocity.length() * 3.6
    var ground_label: String = str(_current_surface(target.global_position.x)["name"])
    if active_machine == 2:
        status.text = "VOLVO XC90  •  ROAD CAR\n"
        status.text += "Speed %.0f km/h   |   %s %.0f rpm   |   %s\n" % [
            absf(car.speed_kmh), ("R" if car.gear < 0 else "D%d" % car.gear),
            car.engine_rpm, car.surface_name]
        status.text += "W go  |  S brake / reverse  |  Space handbrake  |  Tab switch  |  F1 controls"
    elif active_machine == 0:
        status.text = "KUBOTA B7100 HST  •  FARM WORKS\n"
        status.text += "Speed %.1f km/h   |   HST %.1f kW   |   %s\n" % [
            speed, tractor.last_hst_power_kw,ground_label]
        var coupled: bool = hitch_coupler != null and hitch_coupler.is_coupled()
        var hitch_text: String = "Hitched" if coupled else (
            "READY — hold still to couple" if hitch_coupler != null and hitch_coupler.in_zone()
            else "Unhitched (H)")
        status.text += "%s  |  %s  |  Tab switch  |  F1 controls" % [
            (tipper.load_text(tipper.CAPACITY_M3).replace("Trailer", "Rollover tipper")
                if _towed() == tipper else trailer.load_text(TRAILER_TRAY_CAPACITY_M3)), hitch_text]
        if rear_blade != null:
            status.text += "\n%s" % rear_blade.status()
    else:
        status.text = "KUBOTA KX080-3  •  EARTHMOVING\n"
        status.text += "Hyd %.1f MPa  |  %.1f L/min  |  Ground %d/4\n" % [
            float(digger.hydraulic_state.get("pressure_mpa",0.0)),
            float(digger.hydraulic_state.get("flow_lpm",0.0)),
            digger.ground_contact_count]
        var chain_text := "G arms" if not digger.strap.armed else (
            "ready %.2fm" % digger.strap.capture_radius)
        if digger.strap.is_coupled():
            chain_text = "%.0f kg (G drop)" % digger.strap.partner.mass
        status.text += "Bucket %.0f L  |  Dug %.0f L  |  Chain %s  |  M %s  |  F1" % [
            soil_bucket_m3*1000.0,maximum_excavated_m3*1000.0,chain_text, _next_tool()]
        status.text += "\nV: cab/follow  |  Soil %.0f kg" % earth.bucket_inventory.mass()
        if block_yard != null:
            status.text += "  |  Blocks %s" % block_yard.status()
    if auger_parked != null:
        auger_parked.visible = not auger.mounted
    if auger != null and auger.mounted:
        status.text += "\n" + auger.status()
    status.text += _damage_hud()
    status.text += _demolition_hud()
    if gum != null and machine_body() != null and machine_body().global_position.distance_to(gum.global_position) < 60.0:
        status.text += "\n" + gum.hud_text()
    if weather != null:
        status.text += "\nWeather %s  |  F11" % weather.describe()
        var wading: float = water.depth_at(target.global_position) if water != null else 0.0
        if wading > 0.05:
            status.text += "  |  In water %.2f m" % wading
    if mowing != null and mowing.active and job_label != null:
        job_label.text = mowing.hud_text()
    elif grading != null and job_label != null:
        job_label.text = grading.hud_text()
    if active_machine == 0 and mower != null:
        status.text += "\n%s  |  Space PTO  |  [ ] height  |  H drop" % mower.status()
    if not hud_details:
        status.text = _compact_hud(speed)
        if job_label != null:
            job_label.text = _compact_job(job_label.text)
    _fit_hud_panels()
    if minimap != null:
        minimap.refresh(get_process_delta_time())

# The few words the HUD shows by default: the machine and its one number,
# then only what wants doing - damage, a fire, a coupling ready, deep water,
# a salvage job close by. Everything else is on F12 (and F1 for controls).
func _compact_hud(speed: float) -> String:
    var head := ""
    if active_machine == 2:
        head = "XC90   %.0f km/h  %s" % [absf(car.speed_kmh), ("R" if car.gear < 0 else "D%d" % car.gear)]
    elif active_machine == 0:
        head = "B7100   %.1f km/h" % speed
        if hitch_coupler != null and hitch_coupler.is_coupled():
            head += "   towing"
        elif hitch_coupler != null and hitch_coupler.in_zone():
            head += "   hold still to couple"
    else:
        head = "KX080   bucket %.0f L" % (soil_bucket_m3 * 1000.0)
        if grab != null and grab.mounted:
            head = "KX080   grab"
        elif auger != null and auger.mounted:
            head = "KX080   auger %s" % ("on" if absf(auger.rpm) > 1.0 else "off")
        if digger.strap.is_coupled():
            head += "   chain %.0f kg" % digger.strap.partner.mass
    head += "      F1 keys  F12 info"
    var notes: Array = []
    if not damages.is_empty() and active_machine < damages.size():
        var d = damages[active_machine]
        if d.burning():
            notes.append("ENGINE ON FIRE")
        elif d.hazard == "flooding":
            notes.append("ENGINE FLOODING")
        if d.service_progress > 0.0:
            notes.append("servicing %d%%" % roundi(d.service_progress * 100.0))
        elif d.damage >= 1.0:
            var line := "damage %d%%" % roundi(d.damage)
            var shed := nearest_shed(machine_body().global_position)
            if not shed.is_empty():
                var to: Vector3 = shed[0] - machine_body().global_position
                var points := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
                line += ", shed %d m %s" % [roundi(Vector2(to.x, to.z).length()),
                    points[int(round(fposmod(atan2(to.x, -to.z), TAU) / (TAU / 8.0))) % 8]]
            notes.append(line)
    if gum != null and machine_body().global_position.distance_to(gum.global_position) < 40.0:
        notes.append(gum.short_text())
    var job = _near_job()
    if job != null:
        notes.append("%s %d/%d stacked" % [str(job.title).capitalize(), job.salvaged, job.stack_goal]
            if not job.completed else "%s done" % str(job.title).capitalize())
    if water != null:
        var wading: float = water.depth_at(machine_body().global_position)
        if wading > 0.3:
            notes.append("in water %.1f m" % wading)
    if notes.is_empty():
        return head
    return head + "\n" + "   ·   ".join(notes)

# A salvage job within 40 m of the machine in hand, or null.
func _near_job():
    var body := machine_body()
    if body == null:
        return null
    var near = null
    var best := 40.0
    for owner in structures:
        if not is_instance_valid(owner) or not owner.job:
            continue
        var d := Vector2(body.global_position.x - owner.global_position.x,
            body.global_position.z - owner.global_position.z).length()
        if d < best:
            best = d
            near = owner
    return near

# The job panel, short: its name and how it is going. The brief and the
# keys are on F12.
static func _compact_job(text: String) -> String:
    var lines := text.split("\n")
    if lines.is_empty() or str(lines[0]).strip_edges() == "":
        return text
    var out: String = str(lines[0]).split("  -  ")[0].strip_edges()
    for k in range(1, lines.size()):
        var line := str(lines[k])
        if line.begins_with("F3") or not "%" in line:
            continue
        # The first figures only: what is left, not every number.
        var parts := line.split("   ")
        out += "   " + "   ".join(parts.slice(0, mini(parts.size(), 2)))
        break
    return out

# Each panel sized to what is written on it.
func _fit_hud_panels() -> void:
    if hud_panel != null and status != null:
        var want := status.get_combined_minimum_size()
        hud_panel.size = Vector2(maxf(want.x + 24.0, 240.0), want.y + 18.0)
    if job_panel != null and job_label != null:
        job_panel.visible = job_label.text.strip_edges() != ""
        var lines := job_label.text.count("\n") + 1
        job_panel.offset_top = -24.0 - 24.0 * lines
        job_label.offset_top = job_panel.offset_top + 6.0
        job_panel.offset_right = 14.0 + maxf(job_label.get_combined_minimum_size().x + 24.0, 200.0)

func _update_blade_push() -> void:
    # The dozer blade cuts below grade and pushes the spoil ahead of itself.
    # The force available is whatever the tracks actually developed this tick,
    # so a blade load the machine cannot push simply stalls.
    if not is_instance_valid(digger.dozer_blade):
        return
    var edge: Vector3 = digger.dozer_blade.to_global(digger.blade_edge_local)
    if not previous_blade_edge_valid or soil_settle_ticks > 0:
        previous_blade_edge = edge
        previous_blade_edge_valid = true
        return
    var start := previous_blade_edge
    previous_blade_edge = edge
    var movement := edge-start
    if movement.length() < 0.0005 or not earth.has_position(edge):
        return
    var direction := movement.normalized()
    var forward: Vector3 = -digger.undercarriage.global_basis.z.normalized()
    if direction.dot(forward) < 0.3:
        return
    # Only a machine being driven pushes its blade. With the tracks braked
    # their force is the brakes holding against the arm's reaction, and the
    # rocking that reaction causes is not ploughing; once blade cuts were
    # made cheaper (BLADE_EASE) that jitter shaved the ground in front of a
    # dig and the bucket came up short.
    if Vector2(digger.last_track_command_mps).length() < 0.05:
        return
    var force := absf(digger.last_track_left_force_n)+absf(digger.last_track_right_force_n)
    if force <= 1.0:
        return
    var result: Dictionary = earth.blade_push(start,edge,BLADE_WIDTH_M,
        force,force*movement.length(),edge+direction*0.55,direction)
    blade_pushed_m3 += float(result["volume_m3"])

func _update_tray_discharge(delta: float) -> void:
    # Spoil leaves the tray over the tailgate once it is tipped far enough.
    # Nothing is teleported: the load becomes loose material at the rear sill
    # and falls under the same particle solver as every other dump.
    _discharge_from(trailer, trailer_bin, delta)
    if tipper != null:
        _discharge_from(tipper, tipper_bin, delta)

# Each trailer says where its load leaves and how fast at its present tip.
func _discharge_from(unit: Node, bin: int, delta: float) -> void:
    if bin < 0 or not is_instance_valid(unit) or not is_instance_valid(unit.tray):
        return
    var held: float = earth.container_volume_m3(bin)
    if held <= 0.000001:
        return
    var rate: float = unit.discharge_rate()
    if rate <= 0.0:
        return
    tray_discharged_m3 += earth.discharge_container(bin, unit.discharge_point(),
        unit.discharge_direction(), minf(held, rate * delta))

func _update_hitch() -> void:
    # The tow ball looks for the trailer's ring every tick. Capture is wide
    # enough to forgive a rough reverse and still refuses a load you are
    # driving past, because the pair must be near rest relative to each other.
    if hitch_coupler == null or not is_instance_valid(trailer):
        return
    # The lower links and a blade on them are in the way of the drawbar.
    if rear_blade != null and rear_blade.coupled:
        _set_hitched()
        return
    var rings := [{"body":trailer,"point":trailer.to_global(trailer.HITCH_POINT)}]
    if tipper != null:
        rings.append({"body":tipper,"point":tipper.to_global(tipper.hitch_point)})
    hitch_coupler.update_capture(tractor.to_global(TRACTOR_HITCH_LOCAL), tractor, rings)
    _set_hitched()

func _set_hitched() -> void:
    var on: Node = hitch_coupler.partner if hitch_coupler.is_coupled() else null
    trailer.hitched = on == trailer
    if tipper != null:
        tipper.hitched = on == tipper

# The trailer N/B work and the HUD reports: the one on the ball, or the farm
# trailer when neither is.
func _towed() -> Node:
    if tipper != null and hitch_coupler != null and hitch_coupler.is_coupled() \
            and hitch_coupler.partner == tipper:
        return tipper
    return trailer

func _resettable_bodies() -> Array[RigidBody3D]:
    var bodies: Array[RigidBody3D] = []
    for body in [tractor, car, trailer, trailer.tray, trailer.tailgate, rear_blade,
            tipper, tipper.tray if tipper != null else null,
            digger.undercarriage,
            digger.upper, digger.king_post, digger.boom, digger.stick,
            digger.bucket, digger.dozer_blade]:
        if is_instance_valid(body):
            bodies.append(body)
    # The old shed stays as it was left, like the machines' damage.
    for item in props:
        if is_instance_valid(item) and not item.has_meta("shed_owner"):
            bodies.append(item)
    return bodies

func _capture_start_state() -> void:
    start_state.clear()
    for body in _resettable_bodies():
        start_state[body] = body.global_transform
    start_targets = digger.target_angles.duplicate()
    start_tip = trailer.tip_target

func reset_machines() -> String:
    # A deliberate restore, not a physics path: every machine body is placed
    # back where it started and its velocities cleared. Two things make that
    # safe rather than a cheat. Anything the machines were carrying is first
    # released as loose material where it actually stood, so the reset cannot
    # create or destroy soil; and the solver's cutting-edge history is dropped,
    # so the jump home is never mistaken for an enormous cut on the next tick.
    # The ground itself is left exactly as dug.
    if digger.strap != null:
        digger.strap.release()
    if hitch_coupler != null:
        hitch_coupler.release()
    if rear_blade != null:
        rear_blade.release()
    # Every interlock goes before anything is placed back. The restore only
    # knows about bodies that existed at startup, so a wall built since then is
    # part restored and part left where it stands — and a block teleported home
    # while still constrained to one that is not drags it along or tears the
    # solver apart. The yard re-forms the joints on its own within a few ticks
    # of the blocks settling, by the same rule that made them.
    if block_yard != null:
        block_yard.release_all()
    if earth != null:
        var carried: float = earth.bucket_inventory.volume()
        if carried > 0.0:
            earth.release_soil(digger.hook_point(), Vector3.DOWN, carried)
        if trailer_bin >= 0 and is_instance_valid(trailer.tray):
            var held: float = earth.container_volume_m3(trailer_bin)
            if held > 0.0:
                earth.discharge_container(trailer_bin,
                    trailer.tray.to_global(Vector3(0, 0.45, -1.0)), Vector3.DOWN, held)
        if tipper_bin >= 0:
            var in_bin: float = earth.container_volume_m3(tipper_bin)
            if in_bin > 0.0:
                earth.discharge_container(tipper_bin,
                    tipper.to_global(Vector3(1.8, 0.4, 0.0)), Vector3.DOWN, in_bin)
    for body in start_state:
        if not is_instance_valid(body):
            continue
        body.global_transform = start_state[body]
        body.linear_velocity = Vector3.ZERO
        body.angular_velocity = Vector3.ZERO
        body.force_update_transform()
    if car != null:
        car.reset_state()
    digger.target_angles = start_targets.duplicate()
    # The grab is rebuilt on the arm where the arm now is.
    if grab != null and grab.mounted:
        _unregister_grab()
        grab.mount(false)
        grab.mount(true)
        _register_grab()
    digger.forget_motion_history()
    digger.slew_target_rad = 0.0
    trailer.tip_target = start_tip
    if tipper != null:
        tipper.tip_target = 0.0
    previous_bucket_lip_valid = false
    soil_settle_ticks = SOIL_RESTORE_TICK_CAP
    previous_blade_edge_valid = false
    previous_blade_edge = Vector3.ZERO
    pending_soil_contact.clear()
    # Releasing leaves the coupling disarmed until the pair separates, which
    # is right for a dropped trailer but wrong here: the restore puts the ring
    # straight back on the ball, so without re-arming it could never couple.
    if hitch_coupler != null:
        hitch_coupler.armed = true
    _update_hitch()
    reset_count += 1
    return "Machines reset to start condition (the ground stays as you dug it)"

func _resettle_start_state() -> void:
    # Machines and loads settle in the first moments: the crate drops onto the
    # ground, the tray takes up on its hinge. Fold that into the snapshot so
    # F8 restores the scene as it looks when you take the controls, rather
    # than a pre-settle pose that immediately sags again. A body that has
    # already moved more than a metre was moved by the player, so its spawn
    # pose stays the thing to restore.
    for body in start_state:
        if not is_instance_valid(body):
            continue
        if body.global_position.distance_to(Vector3(start_state[body].origin)) <= 1.0:
            start_state[body] = body.global_transform
    start_settled = true


# Live pad readout. Only built while the panel is open.
func _refresh_pad_monitor() -> void:
    var pad_id: int = pad.pad_id()
    var text := ""
    if pad_id < 0:
        text = "No controller found."
    else:
        text = "%s\n" % Input.get_joy_name(pad_id)
        text += ("Profile: your own (F7 to redo)\n" if pad.saved
            else "Profile: shipped layout\n")
        if pad.discarded_profile:
            text += "A saved profile from an older layout was discarded.\n"
        text += "\n"
        for action in pad.ACTIONS:
            var id := String(action["id"])
            var live: float = pad.value(id)
            var bar := ""
            if absf(live) > 0.02:
                bar = "  <%+.2f>" % live
            text += "%-18s %s%s\n" % [id, pad.human_for(id), bar]
        # The raw truth underneath, so a control bound to nothing can
        # still be identified by pressing it. Asked of the pad file,
        # which is the only place allowed to read the joypad directly.
        text += "\nPad is sending:%s" % pad.raw_report(pad_id)
    pad_readout.text = text

# Save now, because asked to.
func _save_site_now() -> void:
    if earth == null or not _playing():
        return
    site_saved_clock = 0.0
    if MEMORY.save_site(earth, block_yard, _damage_record(), _shed_record()):
        site_status = "Site saved"
        print("SITE_MEMORY saved on request")
    else:
        site_status = "Could not save the site"

# Leaving. The first press asks, the second goes - and it saves on the way
# out, so quitting is never how a day's work is lost. Any other key cancels,
# which is handled by the status line being rewritten the next time anything
# else happens.
func _ask_to_quit() -> void:
    if not quit_asked:
        quit_asked = true
        quit_asked_for = 0.0
        site_status = "Press Quit again (or Escape) to save and leave"
        if quit_button != null:
            quit_button.text = "Really quit?"
        return
    _save_site_now()
    get_tree().quit(0)

# How many blocks are sitting in the trailer tray.
#
# Counted by where they are rather than by anything tracked on the way in: a
# block set down in the tray, dropped in from the chain or shoved in by the
# bucket all count the same, and one that falls out stops counting.
func _blocks_in_tray() -> int:
    if block_yard == null or not is_instance_valid(trailer.tray):
        return 0
    var inside := 0
    var half := Vector3(0.70, 0.60, 1.14)
    for block in block_yard.blocks:
        if not is_instance_valid(block) or not block.is_inside_tree():
            continue
        var at_local: Vector3 = trailer.tray.to_local(block.global_position) \
            - Vector3(0.0, 0.25, -1.093)
        if absf(at_local.x) < half.x and absf(at_local.y) < half.y \
                and absf(at_local.z) < half.z:
            inside += 1
    return inside