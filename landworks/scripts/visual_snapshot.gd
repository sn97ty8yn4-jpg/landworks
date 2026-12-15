# Real Godot renderer screenshots — not concept art or generated image.
# Run with xvfb-run and GL Compatibility renderer (not headless null renderer).
extends SceneTree

const SCENE = preload("res://landworks/scenes/sandbox_world.tscn")

func _initialize() -> void:
    root.size = Vector2i(1366,768)
    var sandbox := SCENE.instantiate()
    root.add_child.call_deferred(sandbox)
    call_deferred("_capture",sandbox)

func _capture(sandbox: Node3D) -> void:
    await process_frame
    var output := "user://"
    var detail_only := false
    for arg in OS.get_cmdline_user_args():
        if arg.begins_with("--preview-dir="):
            output = arg.trim_prefix("--preview-dir=")
        elif arg == "--detail-only":
            detail_only = true
    if not output.begins_with("user://"):
        DirAccess.make_dir_recursive_absolute(output)
    for view_id in range(2 if detail_only else 0,4):
        var machine_id := view_id%2
        var detail := view_id >= 2
        sandbox._select_machine(machine_id)
        sandbox.inspection_view = detail
        sandbox.camera_zoom = (0.80 if machine_id == 0 else 1.12) if detail else 1.0
        if detail:
            sandbox.orbit_yaw = -2.30 if machine_id == 0 else -1.95
        for n in range(20):
            await process_frame
        # Let compatibility renderer finish the submitted 3D viewport.
        await RenderingServer.frame_post_draw
        var shot := root.get_texture().get_image()
        if shot == null or shot.get_width() < 1000:
            push_error("Invalid rendered screenshot — GL compatibility context missing")
            quit(2)
            return
        var filename := "landworks_tractor" if machine_id==0 else "landworks_excavator"
        filename += "_detail.png" if detail else ".png"
        var target := output.path_join(filename)
        var error := shot.save_png(target)
        if error != OK:
            push_error("Unable to write rendered preview: "+target)
            quit(3)
            return
        print("RENDERED_FRAME_OK ",target," ",shot.get_width(),"x",shot.get_height())
    sandbox._select_machine(1)
    # The operator station moved to the rigged model art when the excavator
    # stopped being dressed by the procedural visuals, and this script kept
    # calling the old owner. Ask whoever actually built a cab, and refuse to
    # continue if nobody did: skipping quietly would drop both cab frames
    # while the RENDERED_FRAME_OK gate above still reported success.
    var cab: Node3D = null
    for owner in [sandbox.rig_visuals, sandbox.machine_visuals]:
        if owner != null and owner.get("cab") != null:
            cab = owner.cab
            break
    if cab == null:
        push_error("No operator station to photograph — neither the rigged "
            + "model art nor the procedural visuals built a cab")
        quit(4)
        return
    cab.set_seated(true)
    for look_down in [false,true]:
        cab.pitch = -45.0 if look_down else -15.0
        cab.look(0,0)
        for frame in range(8): await process_frame
        await RenderingServer.frame_post_draw
        var name := "landworks_cab_controls.png" if look_down else "landworks_cab.png"
        root.get_texture().get_image().save_png(output.path_join(name))
        print("RENDERED_FRAME_OK ",output.path_join(name))
    cab.set_seated(false)
    # The tractor on its rear blade. Set up as a fixture: the trailer is
    # dropped and the tractor stood with its links at the blade's headstock,
    # and the blade couples itself on the next ticks, as it does in play.
    var blade: RigidBody3D = sandbox.rear_blade
    if blade != null:
        sandbox.hitch_coupler.release()
        # Let the pin go before moving the tractor, or it drags the trailer.
        for frame in range(10): await physics_frame
        var tractor: RigidBody3D = sandbox.tractor
        var at: Vector3 = blade.hitch_world() - sandbox.THREE_POINT_LOCAL
        tractor.global_transform = Transform3D(Basis(), Vector3(at.x, tractor.global_position.y, at.z))
        tractor.linear_velocity = Vector3.ZERO
        tractor.angular_velocity = Vector3.ZERO
        for frame in range(90): await physics_frame
        print("BLADE_SHOT tractor=", tractor.global_position, " target=", at, " gap=", blade.last_gap,
            " frozen=", tractor.freeze, " sleeping=", tractor.sleeping)
        blade.set_meta("scripted_lift", true)
        blade.lift_command = 1.0
        for frame in range(50): await physics_frame
        blade.lift_command = 0.0
        sandbox._select_machine(0)
        sandbox.inspection_view = true
        sandbox.camera_zoom = 1.25
        sandbox.orbit_yaw = 2.35
        for frame in range(30): await process_frame
        await RenderingServer.frame_post_draw
        var blade_shot := output.path_join("landworks_tractor_blade.png")
        root.get_texture().get_image().save_png(blade_shot)
        print("RENDERED_FRAME_OK ", blade_shot, " coupled=", blade.coupled)
        # The countryside: the shed behind the blade, the south paddocks, the
        # ranges to the north and the river valley to the east. A free camera: the sandbox stops
        # steering it for these.
        sandbox.set_process(false)
        for view in [["landworks_countryside_shed.png", Vector3(-8.5, 2.4, 4.5), Vector3(-17.0, 1.6, 19.0)],
                ["landworks_countryside_south.png", Vector3(4.0, 7.0, 30.0), Vector3(-6.0, 1.0, 95.0)],
                ["landworks_countryside_north.png", Vector3(12.0, 11.0, -40.0), Vector3(-45.0, 9.0, -125.0)],
                ["landworks_countryside_river.png", Vector3(66.0, 6.0, 8.0), Vector3(135.0, 2.0, -20.0)],
                ["landworks_creek.png", Vector3(44.0, 4.2, 2.0), Vector3(62.0, -0.4, 28.0)]]:
            sandbox.camera.global_position = view[1]
            sandbox.camera.look_at(view[2], Vector3.UP)
            for frame in range(20): await process_frame
            await RenderingServer.frame_post_draw
            var country_shot: String = output.path_join(view[0])
            root.get_texture().get_image().save_png(country_shot)
            print("RENDERED_FRAME_OK ", country_shot)
        # The same creek in a storm.
        sandbox.weather.set_state(sandbox.weather.STORM)
        for n in 90:
            sandbox.weather.step(1.0)
        sandbox.camera.global_position = Vector3(44.0, 4.2, 2.0)
        sandbox.camera.look_at(Vector3(62.0, -0.4, 28.0), Vector3.UP)
        for frame in range(40): await process_frame
        await RenderingServer.frame_post_draw
        var storm_shot: String = output.path_join("landworks_storm.png")
        root.get_texture().get_image().save_png(storm_shot)
        print("RENDERED_FRAME_OK ", storm_shot)
    quit(0)
