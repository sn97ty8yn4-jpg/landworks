# Exercise the shipped pad using player keyboard input, without moving terrain.
extends SceneTree
const WORLD = preload("res://landworks/scenes/sandbox_world.tscn")
var world: Node3D
var maximum_gap := 0.0
var maximum_speed := 0.0
var maximum_shell_penetration := 0.0
var maximum_stepped_penetration := 0.0

# How far the shell is visibly buried: measured against the ground as it is
# DRAWN (earth.surface_height_mesh, the same triangles the terrain mesh is
# built from). It used to be measured against the nearest 0.45 m column, a
# staircase that is not on screen, and both of this gate's recorded peaks
# (93 and 83 mm) were single-tick crossings of one of its 55 mm risers. The
# 60 mm limit is unchanged. The stepped figure is still printed beside it.
func shell_penetration() -> float:
    var peak := 0.0
    var width: float = world.digger.bucket_width * 0.43
    for row in [Vector2(-0.68,-0.48),Vector2(-0.50,-0.37),Vector2(-0.32,-0.25)]:
        for x in [-width,0.0,width]:
            var point: Vector3 = world.digger.bucket.to_global(Vector3(x,row.y,row.x))
            if world.earth.has_position(point):
                peak=maxf(peak,float(world.earth.surface_height_mesh(point))-point.y)
                maximum_stepped_penetration = maxf(maximum_stepped_penetration,
                    float(world.earth.surface_height(point))-point.y)
    return peak
func _initialize() -> void: call_deferred("_run")
func key(code: int, pressed: bool) -> void:
    var event := InputEventKey.new()
    event.keycode = code
    event.pressed = pressed
    Input.parse_input_event(event)
func exercise(codes: Array, frames: int, label: String) -> void:
    for code in codes: key(code,true)
    for frame in range(frames):
        await physics_frame
        var e = world.digger
        maximum_shell_penetration=maxf(maximum_shell_penetration,shell_penetration())
        var gap: float = e.stick.to_global(Vector3(0,0,-e.stick_length)).distance_to(e.bucket.global_position)
        maximum_gap = maxf(maximum_gap,gap)
        maximum_speed = maxf(maximum_speed,e.bucket.linear_velocity.length())
    for code in codes: key(code,false)
    if DisplayServer.get_name() != "headless":
        for frame in range(4): await process_frame
        await RenderingServer.frame_post_draw
        DirAccess.make_dir_recursive_absolute("res://validation/playable-dig")
        root.get_texture().get_image().save_png("res://validation/playable-dig/"+label+".png")
    var e = world.digger
    var lip: Vector3 = e.bucket.to_global(e.bucket_tip)
    print("PLAYER_DIG ",label," lip=",lip," ground=",world.earth.surface_height(lip),
        " cut=",world.maximum_excavated_m3," carried=",world.soil_bucket_m3,
        " shell_pen_m=",maximum_shell_penetration,
        " stepped_pen_m=",maximum_stepped_penetration," gap=",maximum_gap," speed=",maximum_speed,
        " targets=",e.target_angles)
func _run() -> void:
    world = WORLD.instantiate()
    root.add_child(world)
    world._select_machine(1)
    world.inspection_view = true
    world.orbit_yaw = -1.95
    await exercise([],120,"settle")
    await exercise([KEY_I],180,"raise")
    await exercise([KEY_W],840,"approach")
    await exercise([KEY_K],480,"lower")
    # Changed with the V15D geometry (2026-12-16), by design: on the 2.34 m
    # boom and 1.61 m arm a 240-tick crowd drew the bucket back onto the
    # dozer blade (jammed there on relief), and a 180-tick lift raised the
    # arm too little to clear the cut. An operator crowds less and lifts
    # longer on the shorter front; the gates below are unchanged.
    await exercise([KEY_L,KEY_P],150,"curl")
    # Changed 2026-12-17, by design: letting go of a lever now stops its
    # cylinder where it is (sandbox_excavator._release_service). The bucket,
    # stalled half-curled in the cut when the curl is let go, used to finish
    # its curl on its own during the lift; now the operator curls while
    # lifting, as a real one does. The gates below are unchanged.
    await exercise([KEY_I,KEY_P],360,"lift")
    var good: bool = world.maximum_excavated_m3 > 0.01 and maximum_gap < 0.04 \
        and maximum_shell_penetration < 0.06 \
        and world.soil_bucket_m3 > 0.15 \
        and world.soil_bucket_m3 <= world.earth.MAX_BUCKET_M3 + 0.001
    print("PLAYABLE_DIG ","PASS" if good else "FAIL")
    quit(0 if good else 1)
