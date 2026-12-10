# Real Jolt ray tests: nothing may stand over excavated soil.
#
# Since 918e017 the mutable soil IS the ground, edge to edge: there is no
# yard floor beneath it and no pad seam to step over. What this still has
# to prove is that a trench is open all the way down (no collider hidden
# under the soil), that the ground runs flat to the edge of the world, that
# the cut is conserved, and that digging stops at bedrock.
extends SceneTree

const WORLD = preload("res://landworks/scripts/sandbox_world.gd")
const EARTH = preload("res://landworks/scripts/earthworks.gd")

func _initialize() -> void:
    call_deferred("_run")

func _trench(soil: Node3D, floor_y: float) -> float:
    var removed := 0.0
    var depth: float = soil.surface_height(Vector3(-6,0,-18))
    while depth > floor_y:
        depth = maxf(floor_y, depth - 0.3)
        for step in range(40):
            var cut: Dictionary = soil.cut_sweep(Vector3(-6.3,depth,-18),
                Vector3(-5.7,depth,-18),0.76,10.0)
            removed += float(cut["volume_m3"])
    return removed

func _run() -> void:
    # The production colliders - the scenery the world builds and the soil
    # with material mechanics on, exactly as the sandbox places it - without
    # machines masking the ray or moving the ground.
    var world := Node3D.new()
    root.add_child(world)
    var builder = WORLD.new()
    builder._build_scenery()
    for child in builder.get_children():
        builder.remove_child(child)
        world.add_child(child)
    builder.free()
    var soil: Node3D = EARTH.new()
    soil.material_mechanics = true
    soil.position = Vector3(0, 0, -20)
    world.add_child(soil)
    soil.set_physics_process(false)
    var initial: float = soil.ground_volume_m3()
    # Down in passes a bucket could take. A single sweep 1.5 m under the
    # surface leaves the brow standing as an overhang (UNDERCUT_MIN_M),
    # which is the soil behaving, not a hidden floor.
    var removed := _trench(soil, -1.55)
    soil._rebuild_terrain(10000)
    await physics_frame
    await physics_frame
    var ok := true
    var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
    var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(
        Vector3(-6,3,-18),Vector3(-6,-4,-18),1))
    if hit.is_empty() or float(hit.position.y) > -1.45:
        ok = false
        push_error("Below-grade ray found a hidden floor or missing trench: " + str(hit))
    # The grid runs x -70.2..70.2 and (with the soil at z -20) z -70..70.4.
    # A flat apron rings it so nothing drives off a bank at the world edge:
    # a ray just inside each edge must find soil at base height.
    var edge_worst := 0.0
    for point in [Vector2(-70.0,-14),Vector2(70.0,-14),
            Vector2(0,-69.8),Vector2(0,70.2)]:
        var edge: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(
            Vector3(point.x,3,point.y),Vector3(point.x,-4,point.y),1))
        var off: float = INF if edge.is_empty() \
            else absf(float(edge.position.y) - soil.BASE_HEIGHT)
        edge_worst = maxf(edge_worst, off)
        if off > 0.04:
            ok = false
            push_error("World-edge apron is not flat ground at " + str(point)
                + ": " + str(edge))
    var error_m3: float = absf(soil.ground_volume_m3() + removed - initial)
    var drift_m3: float = absf(soil.measure_ground_volume_m3() - soil.ground_volume_m3())
    ok = ok and removed > 0.1 and error_m3 < 0.001 and drift_m3 < 0.001
    _trench(soil, -12.0)
    var lowest := INF
    for height in soil.height_values:
        lowest = minf(lowest, height)
    ok = ok and lowest >= soil.BEDROCK_HEIGHT - 0.00001
    print("BELOW_GRADE ", "PASS" if ok else "FAIL", " cut_m3=",removed,
        " balance_error_m3=",error_m3," drift_m3=",drift_m3,
        " edge_worst_m=",edge_worst," lowest_m=",lowest,
        " hit=",hit.get("position",Vector3.ZERO))
    quit(0 if ok else 1)
