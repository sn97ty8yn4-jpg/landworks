# Volvo XC90 (SPA, 2015 on), a road car in the sandbox.
#
# Built the way the B7100 is (tractor.gd): one rigid body on four ray-cast
# tyres, every force applied at the contact patch, the reaction handed to
# whatever the tyre is standing on. What differs is everything a road car
# has and a compact tractor does not:
#
#   - a petrol engine's torque curve through a torque converter and an
#     eight-speed automatic, with a 180 km/h governor (Volvo's own cap);
#   - a slip-angle tyre with a load-sensitive cornering stiffness and one
#     friction ellipse shared by drive, brake and cornering;
#   - ABS braking at the friction limit, and a handbrake that locks the rears;
#   - progressive springs, separate bump and rebound damping, anti-roll bars
#     and a bump stop, tuned for 120 Hz, so it rolls, pitches, leaves the
#     ground and lands without bouncing off into space;
#   - grip, rolling drag, dust and ruts taken from the earthworks ground it
#     is actually on (earthworks.gd), and skid marks where a tyre slides.
#
# Figures are the B5 AWD petrol (184 kW, 350 Nm, 2,100 kg kerb with driver)
# where published, and reasonable estimates where not. Not OEM calibration.
extends RigidBody3D

const DUST = preload("res://landworks/scripts/dust_fx.gd")
const MODEL_PATH := "res://landworks/assets/vehicles/xc90/XC90_V3C_GAME.glb"
# The XC90 Crash R3 pack (vehicles/xc90/crash, its README there): the same
# car in three crash states - D1 and D2 frontal offset impacts of growing
# severity, D3 a severe compound impact - and crash_gameplay.json, the
# pack's handling figures for each. set_damage_state() shows one.
const CRASH_DIR := "res://landworks/assets/vehicles/xc90/crash/"

# --- body ---
const VEHICLE_MASS := 2100.0
# 54/46 front/rear, centre of gravity 0.62 m above the ground.
const CENTRE_OF_MASS := Vector3(0.0, 0.62, -0.17)
# Pitch, yaw, roll. A 4.95 x 1.92 x 1.78 m box of this mass, roll reduced
# because the mass sits low between the sills.
const BODY_INERTIA := Vector3(4100.0, 4500.0, 850.0)
const DRAG_AREA := 0.554      # 0.5 * rho * Cd(0.33) * A(2.8 m2)

# --- wheels (from the model's own pivots) ---
const WHEEL_RADIUS := 0.378
const TYRE_WIDTH := 0.275
const HALF_TRACK := 0.833
const FRONT_Z := -1.54
const REAR_Z := 1.444
const WHEELBASE := 2.984

# --- suspension, per corner ---
# Wheel travel from full droop to the bump stop. The mount is the top of the
# travel; at rest the wheel sits 0.123 m up it, on the model's own pivot.
const TRAVEL := 0.24
const REST_COMPRESSION := 0.123
const SPRING_FRONT := 45000.0  # 5.56 kN corner load / 0.123 m: about 1.4 Hz
const SPRING_REAR := 38500.0   # 4.74 kN / 0.123 m
const DAMP_BUMP := 3300.0
const DAMP_REBOUND := 4800.0
const BUMP_STOP_M := 0.035
const BUMP_STOP_RATE := 360000.0
const ANTI_ROLL_FRONT := 28000.0
const ANTI_ROLL_REAR := 15000.0
# The ray starts this far above the mount, so a tyre pressed past full bump
# still finds the ground instead of starting inside it and missing it.
const RAY_LEAD := 0.30

# --- tyre ---
const CORNERING_STIFFNESS := 82000.0   # N/rad at nominal load
const LOW_SPEED_SLIP := 2.5            # m/s floor under the slip angle
const SLIDING_FRACTION := 0.80         # locked-wheel friction against peak
# Peak friction by surface. Sealed is anything that is not the earthworks
# soil: concrete pads, ramps, slabs. The soil kinds are earthworks.gd's own.
const MU := {"sealed": 0.97, "topsoil": 0.66, "gravel": 0.62, "clay": 0.50,
    "rock": 0.82, "grass": 0.55, "body": 0.75}
const ROLLING := {"sealed": 0.012, "topsoil": 0.040, "gravel": 0.032,
    "clay": 0.060, "rock": 0.020, "grass": 0.035, "body": 0.02}

# --- engine and gearbox ---
const IDLE_RPM := 800.0
const REDLINE_RPM := 6200.0
const PEAK_TORQUE_NM := 350.0
const PEAK_POWER_W := 184000.0
const GEARS := [5.25, 3.03, 1.95, 1.46, 1.22, 1.00, 0.81, 0.67]
const REVERSE_RATIO := 4.40
const FINAL_DRIVE := 3.08
const DRIVELINE_EFFICIENCY := 0.88
const CONVERTER_STALL_RPM := 2300.0
const CONVERTER_MAX_MULTIPLY := 1.75
const SHIFT_TIME_S := 0.28
const GOVERNOR_KMH := 180.0
# Damaged, it still reaches this share of the governed top speed (108 km/h),
# with at least this share of its power to get there: a limp home, not a
# crawl. The crash states' own lower caps and torque cuts give way to it.
const LIMP_SHARE := 0.6
const LIMP_POWER := 0.45
# The pack's wrecks also drag their tyres at up to 9 times the rolling
# resistance, which no limp-home power gets past: it is held to D1's 2.
const LIMP_ROLLING := 2.0
# Front share of drive. The SPA AWD is front-biased until it slips.
const FRONT_DRIVE_SHARE := 0.55
# Brake capacity is above what any tyre can take, so the stop is always at
# the friction limit, held there by ABS.
const BRAKE_CAPACITY_N := 2.0 * VEHICLE_MASS * 9.81
const FRONT_BRAKE_SHARE := 0.64

# --- steering ---
const MAX_STEER := 0.50          # rad at the road wheel, parking speed
const STEER_FADE_MPS := 15.0     # speed at which lock has halved

# --- ground effects ---
const MAX_MARKS := 1400
const MARK_LIFE_S := 45.0
const MARK_MIN_SLIDE := 1.1      # m/s of tyre slide before rubber is laid down
const MARK_STEP_M := 0.30

var controlled := false
var pad_bindings = null
var earth: Node3D = null

# Scripted input for tests, as on the tractor.
var benchmark_enabled := false
var benchmark_throttle := 0.0   # -1..1, the same as the W/S axis
var benchmark_brake := 0.0
var benchmark_steer := 0.0
var benchmark_handbrake := 0.0

# State and diagnostics, read by the HUD and the tests.
var speed_kmh := 0.0
# What impact damage leaves of the engine (machine_damage.gd), 0.35..1.
var power_factor := 1.0
# The crash state's handling (set_damage_state): a speed ceiling, as a
# governor on the engine, never a clamp on the body; how much of the wheel's
# lock reaches the road; and a multiplier on rolling drag.
var damage_state := 0
var damage_speed_cap_kmh := INF
var damage_steer := 1.0
var damage_rolling := 1.0
var _crash_states: Array = []
var _body_meshes := {}
var engine_rpm := IDLE_RPM
var gear := 1                    # 1..8 forward, -1 reverse
var drive_direction := 1
var throttle := 0.0
var brake := 0.0
var handbrake := 0.0
var steer_request := 0.0
var steer_angle := 0.0
var wheels_on_ground := 0
var airborne_time := 0.0
var longest_airborne_s := 0.0
var max_slide_mps := 0.0
var tyre_grip_utilisation := 0.0
var last_drive_force_n := 0.0
var surface_name := "sealed"
var marks_laid := 0
var rut_m3 := 0.0

var wheel_data: Array[Dictionary] = []
var body_visual: Node3D
var brake_light_material: StandardMaterial3D
var _shift_timer := 0.0
var _boost := 0.0
var _marks: MultiMeshInstance3D
var _mark_shader_material: ShaderMaterial
var _mark_next := 0
var _clock := 0.0
var _dust_left: GPUParticles3D
var _dust_right: GPUParticles3D
var _rut_tick := 0
var _rut_previous := {}

func _ready() -> void:
    mass = VEHICLE_MASS
    center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
    center_of_mass = CENTRE_OF_MASS
    inertia = BODY_INERTIA
    # The car's own drag and rolling losses are modelled at the tyres and in
    # the air; the project's default damping would be a second, made-up drag.
    linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
    linear_damp = 0.0
    angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
    angular_damp = 0.12
    continuous_cd = true
    can_sleep = false
    collision_layer = 1
    collision_mask = 3
    var grip := PhysicsMaterial.new()
    grip.friction = 0.45
    grip.bounce = 0.0
    physics_material_override = grip
    _build_body()
    _build_marks()
    _dust_left = DUST.make("CarDustLeft", 0.75)
    _dust_right = DUST.make("CarDustRight", 0.75)
    add_child(_dust_left)
    add_child(_dust_right)

func _build_body() -> void:
    # Collision is two boxes, never the render mesh: the lower body from just
    # above the sills, and the glasshouse. Ground clearance at rest 0.24 m;
    # the tyres hold the body off the ground and the boxes only meet it when
    # the suspension has run out, on a landing or a roll.
    var lower := CollisionShape3D.new()
    var lower_box := BoxShape3D.new()
    lower_box.size = Vector3(1.90, 0.78, 4.86)
    lower.shape = lower_box
    lower.position = Vector3(0, 0.66, 0.0)
    lower.name = "LowerBody"
    add_child(lower)
    var upper := CollisionShape3D.new()
    var upper_box := BoxShape3D.new()
    upper_box.size = Vector3(1.66, 0.70, 3.05)
    upper.shape = upper_box
    upper.position = Vector3(0, 1.40, 0.25)
    upper.name = "Glasshouse"
    add_child(upper)
    body_visual = Node3D.new()
    body_visual.name = "XC90Visual"
    add_child(body_visual)
    var model: Node3D = null
    if ResourceLoader.exists(MODEL_PATH):
        var packed = load(MODEL_PATH)
        if packed is PackedScene:
            model = packed.instantiate() as Node3D
    for corner in [["FL", -1.0, FRONT_Z], ["FR", 1.0, FRONT_Z],
            ["RL", -1.0, REAR_Z], ["RR", 1.0, REAR_Z]]:
        _wheel(str(corner[0]), Vector3(float(corner[1]) * HALF_TRACK,
            WHEEL_RADIUS + TRAVEL - REST_COMPRESSION, float(corner[2])))
    if model == null:
        push_warning("Landworks: XC90 model missing, using a placeholder box")
        var box := MeshInstance3D.new()
        var shape := BoxMesh.new()
        shape.size = Vector3(1.9, 1.4, 4.9)
        box.mesh = shape
        box.position.y = 0.95
        body_visual.add_child(box)
        return
    _merge_model(model)
    model.free()

# The handover mesh is 164 separate pieces, one draw call each, with every
# vertex already in the car's own frame. Merged here into one mesh per
# material for the body, and one per wheel and brake re-centred on its pivot
# so it can spin and steer. SurfaceTool.append_from does the copying in the
# engine, so this costs a few milliseconds once.
func _merge_model(model: Node3D) -> void:
    var groups := {"body": {}}
    for corner in ["FL", "FR", "RL", "RR"]:
        groups["Wheel_" + corner] = {}
        groups["Brake_" + corner] = {}
    var pending: Array[Node] = [model]
    while not pending.is_empty():
        var node: Node = pending.pop_back()
        for child in node.get_children():
            pending.append(child)
        if not (node is MeshInstance3D) or (node as MeshInstance3D).mesh == null:
            continue
        var piece := node as MeshInstance3D
        var group := "body"
        var walk: Node = piece
        while walk != null and walk != model:
            if groups.has(String(walk.name)):
                group = String(walk.name)
                break
            walk = walk.get_parent()
        var frame := Transform3D.IDENTITY
        walk = piece
        while walk != null and walk != model:
            frame = (walk as Node3D).transform * frame
            walk = walk.get_parent()
        for surface in range(piece.mesh.get_surface_count()):
            var material: Material = _finish(piece.get_active_material(surface))
            var by_material: Dictionary = groups[group]
            if not by_material.has(material):
                by_material[material] = []
            by_material[material].append([piece.mesh, surface, frame])
    var body_mesh := _commit_group(groups["body"], Vector3.ZERO)
    var body := MeshInstance3D.new()
    body.name = "Body"
    body.mesh = body_mesh
    body_visual.add_child(body)
    _brake_lights(body_mesh)
    _body_meshes[0] = body_mesh
    for wheel in wheel_data:
        var corner: String = wheel["corner"]
        var pivot := Vector3(wheel["mount"].x, WHEEL_RADIUS, wheel["mount"].z)
        var tyre := MeshInstance3D.new()
        tyre.name = "Wheel_" + corner
        tyre.mesh = _commit_group(groups["Wheel_" + corner], pivot)
        (wheel["visual"] as Node3D).add_child(tyre)
        var caliper := MeshInstance3D.new()
        caliper.name = "Brake_" + corner
        caliper.mesh = _commit_group(groups["Brake_" + corner], pivot)
        (wheel["root"] as Node3D).add_child(caliper)

# The handover's colours were picked as screen colours and written into the
# glTF's linear colour slot, so the importer brightened them a second time:
# Denim Blue came out a pale grey-blue, the charcoal trim mid grey, the
# amber leather tan. Each material is put back to the colour it was picked
# as, once, and shared. The paint also loses most of its metal: with no
# reflection probe a metallic finish reflects only the grey ambient, which
# is what washed the body out. Real paint is a dielectric under clearcoat.
var _finished := {}
func _finish(material: Material) -> Material:
    if not (material is StandardMaterial3D):
        return material
    if _finished.has(material):
        return _finished[material]
    var out := (material as StandardMaterial3D).duplicate() as StandardMaterial3D
    var picked := out.albedo_color
    out.albedo_color = Color(picked.srgb_to_linear(), picked.a)
    if "Denim_Blue" in out.resource_name:
        # Denim Blue 723 is a deep, greyed blue; the handover's "approx" is
        # far too light for it, and in full sun the body read as pale grey.
        out.albedo_color = Color(0.15, 0.23, 0.34)
        out.metallic = 0.05
        out.roughness = 0.32
        out.metallic_specular = 0.45
    elif "Badge_blue" in out.resource_name:
        out.metallic = 0.08
        out.roughness = 0.24
    _finished[material] = out
    return out

# Brake lights: the LED material gets its own copy that glows on the pedal,
# shared by every body the car can wear.
func _brake_lights(body_mesh: ArrayMesh) -> void:
    for surface in range(body_mesh.get_surface_count()):
        var material := body_mesh.surface_get_material(surface) as StandardMaterial3D
        if material == null or material.resource_name != "Tail_LED":
            continue
        if brake_light_material == null:
            brake_light_material = material.duplicate() as StandardMaterial3D
            brake_light_material.emission_enabled = true
            brake_light_material.emission = Color(1.0, 0.08, 0.06)
            brake_light_material.emission_energy_multiplier = 0.0
        body_mesh.surface_set_material(surface, brake_light_material)

# One crash model's body, merged as the healthy one is. Its wheels and brakes
# are not used: the car keeps its own, and the bent one is posed instead.
func _crash_body(path: String) -> ArrayMesh:
    var packed = load(path) if ResourceLoader.exists(path) else null
    if not (packed is PackedScene):
        return null
    var model := (packed as PackedScene).instantiate() as Node3D
    var by_material := {}
    var pending: Array[Node] = [model]
    while not pending.is_empty():
        var node: Node = pending.pop_back()
        if String(node.name).begins_with("Wheel_") or String(node.name).begins_with("Brake_"):
            continue
        for child in node.get_children():
            pending.append(child)
        if not (node is MeshInstance3D) or (node as MeshInstance3D).mesh == null:
            continue
        var piece := node as MeshInstance3D
        var frame := Transform3D.IDENTITY
        var walk: Node = piece
        while walk != null and walk != model:
            frame = (walk as Node3D).transform * frame
            walk = walk.get_parent()
        for surface in range(piece.mesh.get_surface_count()):
            var material: Material = _finish(_shared_material(piece.get_active_material(surface)))
            if not by_material.has(material):
                by_material[material] = []
            by_material[material].append([piece.mesh, surface, frame])
    model.free()
    var mesh := _commit_group(by_material, Vector3.ZERO)
    _brake_lights(mesh)
    return mesh

# A crash model's material that the healthy car also has, by name, is the
# healthy car's own: one paint, one finish, one set of draw states.
func _shared_material(material: Material) -> Material:
    if material == null:
        return material
    for known in _finished:
        if (known as Material).resource_name == material.resource_name:
            return known
    return material

func _load_crash_states() -> void:
    if not _crash_states.is_empty():
        return
    var text := FileAccess.get_file_as_string(CRASH_DIR + "crash_gameplay.json")
    var data = JSON.parse_string(text) if text != "" else null
    if data is Dictionary and data.get("states") is Array:
        _crash_states = data["states"]

static func crash_available() -> bool:
    return ResourceLoader.exists(CRASH_DIR + "XC90_CRASH_D1_R3.glb")

# The crash state the car shows and drives with, 0 (healthy) to 3. The
# pack's D3 is immobilised outright - no drive, no steering - which would
# leave a player no way to reach a shed for the service that repairs it.
# Every state here limps home instead: never under 60% of the top speed
# (LIMP_SHARE), 45% of the power (enough to hold 108 km/h on topsoil),
# or over twice the rolling drag, and D3
# keeps a third of the steering.
func set_damage_state(level: int) -> void:
    level = clampi(level, 0, 3)
    if level == damage_state:
        return
    _load_crash_states()
    var state: Dictionary = {}
    for entry in _crash_states:
        if int(entry.get("id", -1)) == level:
            state = entry
    damage_state = level
    var body := body_visual.get_node_or_null("Body") as MeshInstance3D
    if body != null:
        if not _body_meshes.has(level) and state.has("model"):
            _body_meshes[level] = _crash_body(CRASH_DIR + str(state["model"]))
        var mesh = _body_meshes.get(level)
        if mesh != null:
            body.mesh = mesh
    var drive := float(state.get("drive_torque_multiplier", 1.0))
    var cap = state.get("speed_cap_kmh", null)
    damage_steer = float(state.get("steering_authority", 1.0))
    damage_rolling = minf(float(state.get("rolling_resistance_multiplier", 1.0)), LIMP_ROLLING)
    damage_speed_cap_kmh = INF if cap == null else maxf(float(cap), LIMP_SHARE * GOVERNOR_KMH)
    if level == 3:
        drive = maxf(drive, 0.12)
        damage_steer = maxf(damage_steer, 0.33)
    damage_drive = drive
    # The struck right front: knocked back, up and in, toed and cambered.
    var offset: Array = state.get("right_front_offset_xyz_m", [0, 0, 0])
    var turn: Array = state.get("right_front_rotation_yz_deg", [0, 0])
    for wheel in wheel_data:
        if str(wheel["corner"]) == "FR":
            (wheel["carrier"] as Node3D).transform = Transform3D(
                Basis.from_euler(Vector3(0.0, deg_to_rad(float(turn[0])), deg_to_rad(float(turn[1])))),
                Vector3(float(offset[0]), float(offset[1]), float(offset[2])))

# The crash state's share of the engine's drive (crash_gameplay.json), on
# top of what the damage itself has taken (power_factor).
var damage_drive := 1.0

func _commit_group(by_material: Dictionary, pivot: Vector3) -> ArrayMesh:
    var out := ArrayMesh.new()
    for material in by_material:
        var tool := SurfaceTool.new()
        tool.begin(Mesh.PRIMITIVE_TRIANGLES)
        for entry in by_material[material]:
            var shifted: Transform3D = entry[2]
            shifted.origin -= pivot
            tool.append_from(entry[0], int(entry[1]), shifted)
        tool.set_material(material)
        tool.commit(out)
    return out

func _wheel(corner: String, mount: Vector3) -> void:
    var front := mount.z < 0.0
    # root steers and rides the suspension; visual spins inside it.
    var root := Node3D.new()
    root.name = "Corner_" + corner
    add_child(root)
    root.position = Vector3(mount.x, WHEEL_RADIUS, mount.z)
    # A bent suspension sits between the steering and the spin (crash
    # states), so the wheel turns about its own bent axle.
    var carrier := Node3D.new()
    carrier.name = "Carrier"
    root.add_child(carrier)
    var spin := Node3D.new()
    spin.name = "Spin"
    carrier.add_child(spin)
    wheel_data.append({"corner": corner, "mount": mount, "front": front,
        "left": mount.x < 0.0, "spring": SPRING_FRONT if front else SPRING_REAR,
        "root": root, "visual": spin, "carrier": carrier, "compression": REST_COMPRESSION,
        "grounded": false, "slide": 0.0, "mark_from": null,
        "surface": "sealed", "mu": MU["sealed"], "rolling": ROLLING["sealed"],
        "bare": 0.0, "surface_at": Vector3.INF})

func _physics_process(delta: float) -> void:
    _clock += delta
    _read_controls(delta)
    var basis_now := global_transform.basis
    var up := basis_now.y
    var forward := -basis_now.z
    var velocity_forward := linear_velocity.dot(forward)
    speed_kmh = velocity_forward * 3.6
    var drive_total := _drivetrain(delta, velocity_forward)
    last_drive_force_n = drive_total
    # Steering: lock falls away with speed, as speed-sensitive steering and
    # a sensible driver both do; Ackermann on the two fronts.
    var lock := MAX_STEER / (1.0 + pow(absf(velocity_forward) / STEER_FADE_MPS, 2.0))
    steer_angle = -steer_request * lock * damage_steer
    var inner := 0.0
    var outer := 0.0
    if absf(steer_angle) > 0.0005:
        var radius := WHEELBASE / tan(absf(steer_angle))
        inner = atan(WHEELBASE / maxf(radius - HALF_TRACK, 0.5)) * signf(steer_angle)
        outer = atan(WHEELBASE / (radius + HALF_TRACK)) * signf(steer_angle)
    # Suspension first, all four, so the anti-roll bars can see both sides.
    var space := get_world_3d().direct_space_state
    var contacts: Array = []
    wheels_on_ground = 0
    for wheel in wheel_data:
        var mount: Vector3 = wheel["mount"]
        var origin := to_global(mount)
        var query := PhysicsRayQueryParameters3D.create(origin + up * RAY_LEAD,
            origin - up * (TRAVEL + WHEEL_RADIUS + 0.04))
        query.exclude = [get_rid()]
        var hit := space.intersect_ray(query)
        if hit.is_empty():
            wheel["compression"] = move_toward(float(wheel["compression"]), 0.0, delta * 2.5)
            wheel["grounded"] = false
            contacts.append({})
            continue
        var reach: float = (origin + up * RAY_LEAD).distance_to(hit["position"]) - RAY_LEAD
        var compression: float = TRAVEL - (reach - WHEEL_RADIUS)
        wheel["compression"] = clampf(compression, 0.0, TRAVEL)
        wheel["grounded"] = true
        wheels_on_ground += 1
        hit["raw_compression"] = compression
        contacts.append(hit)
    # Anti-roll bars: a force pair from the difference in compression across
    # each axle (FL/FR are 0/1, RL/RR 2/3).
    var roll_front := (float(wheel_data[0]["compression"]) - float(wheel_data[1]["compression"])) * ANTI_ROLL_FRONT
    var roll_rear := (float(wheel_data[2]["compression"]) - float(wheel_data[3]["compression"])) * ANTI_ROLL_REAR
    if contacts[0].is_empty() or contacts[1].is_empty():
        roll_front = 0.0
    if contacts[2].is_empty() or contacts[3].is_empty():
        roll_rear = 0.0
    tyre_grip_utilisation = 0.0
    var surface_vote := {}
    for i in range(4):
        var wheel: Dictionary = wheel_data[i]
        var front: bool = wheel["front"]
        var root: Node3D = wheel["root"]
        var spin: Node3D = wheel["visual"]
        var wheel_steer := 0.0
        if front:
            # The inside wheel is the one on the side the car turns to.
            var turning_right := steer_angle < 0.0
            var is_inside: bool = (not bool(wheel["left"])) == turning_right
            wheel_steer = inner if is_inside else outer
        root.rotation.y = wheel_steer
        var hit: Dictionary = contacts[i]
        if hit.is_empty():
            wheel["slide"] = 0.0
            wheel["mark_from"] = null
            root.position.y = float(wheel["mount"].y) - TRAVEL + float(wheel["compression"])
            # A free wheel keeps spinning down slowly in the air.
            spin.rotation.x -= float(wheel.get("spin_rate", 0.0)) * delta
            wheel["spin_rate"] = float(wheel.get("spin_rate", 0.0)) * (1.0 - delta * 0.6)
            continue
        var at: Vector3 = hit["position"]
        var normal: Vector3 = hit["normal"]
        _surface_for(wheel, at, hit.get("collider"))
        surface_vote[wheel["surface"]] = int(surface_vote.get(wheel["surface"], 0)) + 1
        var relative := at - global_position
        var point_velocity := linear_velocity + angular_velocity.cross(relative)
        var support = hit.get("collider")
        if support is RigidBody3D:
            var body := support as RigidBody3D
            point_velocity -= body.linear_velocity + body.angular_velocity.cross(at - body.global_position)
        var compression: float = wheel["compression"]
        var raw: float = hit["raw_compression"]
        var spring: float = wheel["spring"]
        var compression_rate := -point_velocity.dot(up)
        var damping := (DAMP_BUMP if compression_rate > 0.0 else DAMP_REBOUND) * compression_rate
        var normal_force := spring * compression + damping
        # Bump stop over the last few centimetres, and past full travel the
        # tyre itself, stiffly: this is what catches a landing.
        var into_stop := raw - (TRAVEL - BUMP_STOP_M)
        if into_stop > 0.0:
            normal_force += BUMP_STOP_RATE * into_stop + DAMP_BUMP * 2.0 * maxf(compression_rate, 0.0)
        var bar := roll_front if front else roll_rear
        normal_force += bar if bool(wheel["left"]) else -bar
        normal_force = clampf(normal_force, 0.0, VEHICLE_MASS * 9.81 * 2.5)
        # Tyre frame on the ground plane.
        var heading := forward.rotated(up, wheel_steer)
        var wheel_forward := (heading - normal * heading.dot(normal)).normalized()
        var wheel_right := wheel_forward.cross(normal).normalized()
        var v_long := point_velocity.dot(wheel_forward)
        var v_lat := point_velocity.dot(wheel_right)
        var mu: float = wheel["mu"]
        var limit := maxf(normal_force * mu, 1.0)
        var nominal := VEHICLE_MASS * 9.81 * 0.25
        var corner_mass := VEHICLE_MASS * 0.25
        # Longitudinal demand: drive, brakes, rolling drag.
        var share := FRONT_DRIVE_SHARE if front else 1.0 - FRONT_DRIVE_SHARE
        var long_force := drive_total * share * 0.5
        var brake_force := brake * BRAKE_CAPACITY_N * (FRONT_BRAKE_SHARE if front else 1.0 - FRONT_BRAKE_SHARE) * 0.5
        var locked := not front and handbrake > 0.5
        if brake_force > 0.0:
            # Never more than stops this corner in one tick: brakes hold,
            # they do not push backwards.
            long_force -= signf(v_long) * minf(brake_force, absf(v_long) * corner_mass / delta)
        long_force -= float(wheel["rolling"]) * damage_rolling * normal_force * clampf(v_long / 0.4, -1.0, 1.0)
        # Lateral: slip angle against a load-sensitive cornering stiffness.
        var slip_angle := atan2(v_lat, maxf(absf(v_long), LOW_SPEED_SLIP))
        var load_factor := clampf(normal_force / nominal, 0.0, 1.8)
        var lat_force := -CORNERING_STIFFNESS * load_factor * slip_angle
        # At a standstill the stiffness is a damper; keep it inside what one
        # tick can stop, so it settles instead of chattering.
        lat_force = clampf(lat_force, -absf(v_lat) * corner_mass / delta, absf(v_lat) * corner_mass / delta)
        var slide := 0.0
        var force2 := Vector2(long_force, lat_force)
        if locked:
            # A locked tyre slides: friction opposes the slide, at the
            # sliding level, whichever way it is going.
            var slip2 := Vector2(v_long, v_lat)
            slide = slip2.length()
            force2 = -slip2.normalized() * limit * SLIDING_FRACTION if slide > 0.05 else -slip2 * corner_mass / delta
            tyre_grip_utilisation = maxf(tyre_grip_utilisation, 1.0)
        else:
            var demand := force2.length()
            tyre_grip_utilisation = maxf(tyre_grip_utilisation, demand / limit)
            if demand > limit:
                var over := demand / limit
                force2 *= limit / demand
                # How hard it is sliding: sideways when the slip angle has
                # gone past the peak, along when wheelspin or ABS is working.
                var lateral_slide := absf(v_lat) if absf(lat_force) > limit * 0.75 else 0.0
                var long_slide := 0.0
                if brake_force > 0.0:
                    long_slide = absf(v_long) * 0.055  # ABS keeps it near peak slip
                elif absf(drive_total) > 1.0:
                    long_slide = minf((over - 1.0) * 6.0, 9.0)
                slide = maxf(lateral_slide, long_slide)
        wheel["slide"] = slide
        max_slide_mps = maxf(max_slide_mps, slide)
        var tyre_force := up * normal_force + wheel_forward * force2.x + wheel_right * force2.y
        apply_force(tyre_force, relative)
        if support is RigidBody3D:
            (support as RigidBody3D).apply_force(-tyre_force, at - (support as RigidBody3D).global_position)
        # Visuals: the wheel rides the suspension and turns at road speed,
        # faster when it spins up, not at all when locked.
        root.position.y = float(wheel["mount"].y) - TRAVEL + compression
        var rate := v_long / WHEEL_RADIUS
        if locked:
            rate = 0.0
        elif absf(drive_total) > 1.0 and slide > 0.0:
            rate += signf(drive_total) * slide / WHEEL_RADIUS
        wheel["spin_rate"] = rate
        spin.rotation.x -= rate * delta
        _lay_mark(wheel, at, normal, wheel_forward, slide)
    # Air.
    var air := linear_velocity
    apply_central_force(-air * air.length() * DRAG_AREA)
    if wheels_on_ground == 0:
        airborne_time += delta
        longest_airborne_s = maxf(longest_airborne_s, airborne_time)
    else:
        airborne_time = 0.0
    var best := 0
    for kind in surface_vote:
        if int(surface_vote[kind]) > best:
            best = int(surface_vote[kind])
            surface_name = str(kind)
    _ground_effects(delta)
    if brake_light_material != null:
        brake_light_material.emission_energy_multiplier = 3.0 if brake > 0.05 else 0.0

func _read_controls(delta: float) -> void:
    var axis := 0.0
    var steer := 0.0
    var hand := 0.0
    if benchmark_enabled:
        axis = benchmark_throttle
        steer = benchmark_steer
        hand = benchmark_handbrake
    elif controlled:
        var keys := float(Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)) \
            - float(Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN))
        var key_steer := float(Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)) \
            - float(Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT))
        if pad_bindings != null:
            keys += pad_bindings.value("drive_forward") - pad_bindings.value("drive_reverse")
            key_steer += pad_bindings.value("steer")
        axis = clampf(keys, -1.0, 1.0)
        steer = clampf(key_steer, -1.0, 1.0)
        hand = float(Input.is_key_pressed(KEY_SPACE))
        # The pad's "Space" button: auger on the excavator, PTO on the
        # tractor, handbrake here.
        if pad_bindings != null:
            hand = maxf(hand, pad_bindings.value("auger_run"))
    # One pedal axis, as on an automatic: forward means go in D and stop in
    # R. Holding brake at a standstill selects reverse, and the other way.
    var mps := linear_velocity.dot(-global_transform.basis.z)
    if drive_direction > 0:
        if axis < -0.1 and mps < 0.4:
            drive_direction = -1
    else:
        if axis > 0.1 and mps > -0.4:
            drive_direction = 1
    var wanted_throttle := maxf(axis * float(drive_direction), 0.0)
    var wanted_brake := maxf(-axis * float(drive_direction), 0.0)
    if benchmark_enabled:
        wanted_brake = maxf(wanted_brake, benchmark_brake)
    # Hold the car on the brakes at rest with no pedal, as auto-hold does.
    if wanted_throttle < 0.02 and absf(mps) < 0.3 and wanted_brake < 0.25:
        wanted_brake = 0.25
    throttle = move_toward(throttle, wanted_throttle, delta * 4.0)
    brake = move_toward(brake, wanted_brake, delta * 6.0)
    handbrake = hand
    # Steering rate: quick at parking speed, slower at speed, and it centres
    # faster than it winds on.
    var rate := 2.4 / (1.0 + absf(mps) / 25.0)
    if absf(steer) < absf(steer_request) or signf(steer) != signf(steer_request):
        rate *= 1.6
    steer_request = move_toward(steer_request, steer, delta * rate)
    if drive_direction < 0:
        gear = -1
    elif gear < 1:
        gear = 1

func _torque_at(rpm: float) -> float:
    # Turbo four: builds to peak torque by 1,500, flat to 4,800, then held to
    # peak power, falling off to the limiter.
    var t := 0.0
    if rpm < 1500.0:
        t = lerpf(200.0, PEAK_TORQUE_NM, clampf((rpm - IDLE_RPM) / 700.0, 0.0, 1.0))
    else:
        t = minf(PEAK_TORQUE_NM, PEAK_POWER_W / (rpm * TAU / 60.0))
    if rpm > 5600.0:
        t *= clampf(1.0 - (rpm - 5600.0) / 900.0, 0.0, 1.0)
    if damage_speed_cap_kmh < INF:
        # Governed: torque fades over the last 4 km/h to the ceiling.
        t *= clampf((damage_speed_cap_kmh - absf(speed_kmh)) / 4.0, 0.0, 1.0)
    return t * maxf(power_factor * damage_drive, LIMP_POWER)

func _drivetrain(delta: float, mps: float) -> float:
    var ratio: float = (REVERSE_RATIO if gear < 0 else float(GEARS[gear - 1])) * FINAL_DRIVE
    var coupled_rpm := absf(mps) / WHEEL_RADIUS * ratio * 60.0 / TAU
    # Gear selection, from the rpm the wheels are asking for.
    _shift_timer = maxf(_shift_timer - delta, 0.0)
    if gear > 0 and _shift_timer <= 0.0:
        var up_rpm := lerpf(2200.0, 5900.0, throttle)
        var down_rpm := lerpf(1150.0, 3200.0, throttle)
        if coupled_rpm > up_rpm and gear < GEARS.size():
            gear += 1
            _shift_timer = SHIFT_TIME_S
        elif gear > 1 and coupled_rpm < down_rpm:
            var lower_rpm: float = coupled_rpm * float(GEARS[gear - 2]) / float(GEARS[gear - 1])
            if lower_rpm < 5400.0:
                gear -= 1
                _shift_timer = SHIFT_TIME_S * 0.7
    ratio = (REVERSE_RATIO if gear < 0 else float(GEARS[gear - 1])) * FINAL_DRIVE
    coupled_rpm = absf(mps) / WHEEL_RADIUS * ratio * 60.0 / TAU
    # The torque converter lets the engine run up towards stall speed while
    # the car is slow, multiplying torque as it slips.
    var slip_rpm := lerpf(IDLE_RPM, CONVERTER_STALL_RPM, throttle)
    var multiply := 1.0
    if coupled_rpm < slip_rpm:
        multiply = lerpf(CONVERTER_MAX_MULTIPLY, 1.0, coupled_rpm / slip_rpm)
    var target_rpm := clampf(maxf(coupled_rpm, slip_rpm), IDLE_RPM, REDLINE_RPM)
    engine_rpm = lerpf(engine_rpm, target_rpm, clampf(delta * 10.0, 0.0, 1.0))
    # Boost builds with load and takes a moment to arrive.
    _boost = move_toward(_boost, throttle * clampf((engine_rpm - 1100.0) / 900.0, 0.0, 1.0),
        delta / 0.45)
    var torque := _torque_at(engine_rpm) * throttle * (0.55 + 0.45 * _boost)
    if engine_rpm >= REDLINE_RPM - 20.0:
        torque = 0.0
    var force := torque * multiply * ratio * DRIVELINE_EFFICIENCY / WHEEL_RADIUS
    if _shift_timer > 0.0:
        force *= 0.35
    # The governor.
    var kmh := absf(mps) * 3.6
    force *= clampf((GOVERNOR_KMH + 1.0 - kmh) / 3.0, 0.0, 1.0)
    # Engine braking off the throttle, once the converter has locked up.
    if throttle < 0.05 and coupled_rpm > 1200.0:
        force -= 45.0 * ratio / WHEEL_RADIUS
    return force * float(drive_direction)

# Grip, rolling drag and dustiness of whatever the tyre is on, refreshed
# only when it has moved, because the soil lookups are not free.
func _surface_for(wheel: Dictionary, at: Vector3, collider) -> void:
    var last: Vector3 = wheel["surface_at"]
    var due := (Engine.get_physics_frames() + int(wheel["corner"].hash())) % 12 == 0
    if last != Vector3.INF and last.distance_squared_to(at) < 0.09 and not due:
        return
    wheel["surface_at"] = at
    var kind := "sealed"
    var bare := 0.0
    var grass := 0.0
    var factor := 1.0
    if collider is RigidBody3D:
        kind = "body"
    elif earth != null and collider is Node and earth.is_ancestor_of(collider) and earth.has_position(at):
        var cell: Vector2i = earth._index_from_world(at)
        var id: int = earth._idx(cell.x, cell.y)
        kind = str(earth._surface_kind(id))
        grass = float(earth._grass_cover(cell.x, cell.y, id, earth._cell_normal(cell.x, cell.y)))
        factor = float(earth.track_grip_factor(at))
        bare = 1.0 - grass
    var mu: float = float(MU.get(kind, 0.6))
    var rolling: float = float(ROLLING.get(kind, 0.03))
    if grass > 0.0:
        mu = lerpf(mu, MU["grass"], grass)
        rolling = lerpf(rolling, ROLLING["grass"], grass)
    wheel["surface"] = "grass" if grass > 0.5 else kind
    wheel["mu"] = mu * factor
    wheel["rolling"] = rolling
    wheel["bare"] = bare

func _build_marks() -> void:
    var shader := Shader.new()
    shader.code = """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform float now = 0.0;
uniform float life = 45.0;
varying float fade;
void vertex() {
    float age = now - INSTANCE_CUSTOM.x;
    fade = INSTANCE_CUSTOM.y * clamp(1.0 - age / life, 0.0, 1.0);
    // The drawn ground is not the collision ground: between grid points it
    // can sit a few centimetres above where the tyre touched, and a strip
    // laid on the contact disappears into it in patches. Pull the strip a
    // little towards the eye instead of lifting it off the ground.
    vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
    view.xyz -= normalize(view.xyz) * 0.10;
    POSITION = PROJECTION_MATRIX * view;
}
void fragment() {
    float edge = 1.0 - smoothstep(0.30, 0.5, abs(UV.x - 0.5));
    ALBEDO = vec3(0.045, 0.043, 0.042);
    ROUGHNESS = 0.95;
    ALPHA = fade * edge * 0.85;
}
"""
    _mark_shader_material = ShaderMaterial.new()
    _mark_shader_material.shader = shader
    _mark_shader_material.set_shader_parameter("life", MARK_LIFE_S)
    var strip := PlaneMesh.new()
    strip.size = Vector2(1.0, 1.0)
    strip.material = _mark_shader_material
    var multi := MultiMesh.new()
    multi.transform_format = MultiMesh.TRANSFORM_3D
    multi.use_custom_data = true
    multi.mesh = strip
    multi.instance_count = MAX_MARKS
    multi.visible_instance_count = 0
    _marks = MultiMeshInstance3D.new()
    _marks.name = "SkidMarks"
    _marks.multimesh = multi
    _marks.top_level = true
    _marks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _marks.custom_aabb = AABB(Vector3(-4000, -200, -4000), Vector3(8000, 400, 8000))
    add_child(_marks)
    _marks.global_transform = Transform3D.IDENTITY

func _lay_mark(wheel: Dictionary, at: Vector3, normal: Vector3, along: Vector3, slide: float) -> void:
    if slide < MARK_MIN_SLIDE:
        wheel["mark_from"] = null
        return
    var from = wheel["mark_from"]
    if from == null:
        wheel["mark_from"] = at
        return
    var start: Vector3 = from
    var step := at - start
    if step.length() < MARK_STEP_M:
        return
    if step.length() > 2.5:
        wheel["mark_from"] = at
        return
    var direction := step.normalized()
    var side := direction.cross(normal).normalized()
    var lift := normal * 0.025
    var frame := Basis(side * TYRE_WIDTH * 0.85, normal, direction * (step.length() + 0.04))
    var multi := _marks.multimesh
    var slot := _mark_next
    _mark_next = (_mark_next + 1) % MAX_MARKS
    multi.set_instance_transform(slot, Transform3D(frame, (start + at) * 0.5 + lift))
    # Darker on bare soil? No: rubber shows on sealed ground; on soil the
    # tyre scuffs instead, a lighter, shorter-lived mark.
    var strength := clampf((slide - MARK_MIN_SLIDE) / 4.0 + 0.35, 0.35, 1.0)
    if str(wheel["surface"]) != "sealed" and str(wheel["surface"]) != "body":
        strength *= 0.7
    multi.set_instance_custom_data(slot, Color(_clock, strength, 0.0, 0.0))
    multi.visible_instance_count = maxi(multi.visible_instance_count, slot + 1)
    marks_laid += 1
    wheel["mark_from"] = at

func mark_count() -> int:
    return mini(marks_laid, MAX_MARKS)

# Dust off the rear tyres on loose, bare ground, and ruts pressed into soft
# soil. Both read the earthworks; on sealed ground there are neither.
func _ground_effects(delta: float) -> void:
    if _mark_shader_material != null:
        _mark_shader_material.set_shader_parameter("now", _clock)
    var ground_speed := Vector2(linear_velocity.x, linear_velocity.z).length()
    for pair in [[_dust_left, wheel_data[2]], [_dust_right, wheel_data[3]]]:
        var plume: GPUParticles3D = pair[0]
        var wheel: Dictionary = pair[1]
        var kind: String = wheel["surface"]
        var strength := 0.0
        if bool(wheel["grounded"]) and kind != "sealed" and kind != "body":
            strength = clampf(ground_speed / 14.0, 0.0, 1.0) * float(wheel["bare"]) \
                + float(wheel["slide"]) / 5.0
            if kind == "grass":
                strength *= 0.35
        var mount: Vector3 = wheel["mount"]
        plume.position = Vector3(mount.x * 1.1, 0.15, mount.z + 0.45)
        var tint := Color("#8a7a5c")
        if earth != null and earth.SOIL_TYPES.has(kind):
            tint = earth.SOIL_TYPES[kind]["tint"]
        elif kind == "grass":
            tint = Color("#6b6a45")
        plume.raise(strength, kind, tint)
    _rut(delta)

func _rut(_delta: float) -> void:
    if earth == null or not bool(earth.get("material_mechanics")):
        return
    _rut_tick += 1
    if _rut_tick % 4 != 0:
        return
    for axle in [["front", FRONT_Z, 0, 1], ["rear", REAR_Z, 2, 3]]:
        var a: Dictionary = wheel_data[int(axle[2])]
        var b: Dictionary = wheel_data[int(axle[3])]
        var key: String = axle[0]
        if not (bool(a["grounded"]) and bool(b["grounded"])):
            _rut_previous.erase(key)
            continue
        # Only soft, bare soil takes a print from a car; grass and sealed
        # ground do not, and gravel only under wheelspin.
        var soft := 0
        for w in [a, b]:
            var kind: String = w["surface"]
            if kind == "topsoil" or kind == "clay" or (kind == "gravel" and float(w["slide"]) > 2.0):
                soft += 1
        if soft == 0:
            _rut_previous.erase(key)
            continue
        # earthworks.deform_track_sweep presses two prints 0.86 m either side
        # of a frame 0.23 m below its points: the car's own half-track, so a
        # frame under the axle puts them under the tyres.
        var centre := to_global(Vector3(0.0, 0.0, float(axle[1])))
        var frame := Transform3D(global_transform.basis.orthonormalized(),
            centre - global_transform.basis.y * 0.10)
        if _rut_previous.has(key):
            var slip := maxf(float(a["slide"]), float(b["slide"])) / 4.0
            rut_m3 += float(earth.deform_track_sweep(_rut_previous[key], frame,
                TYRE_WIDTH, 0.30, 34.0, slip))
        _rut_previous[key] = frame

func reset_state() -> void:
    gear = 1
    drive_direction = 1
    throttle = 0.0
    brake = 0.0
    steer_request = 0.0
    engine_rpm = IDLE_RPM
    _rut_previous.clear()
    for wheel in wheel_data:
        wheel["mark_from"] = null
        wheel["spin_rate"] = 0.0
