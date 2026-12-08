# Controller abstraction: PlayStation controller through Godot joypad API + keyboard fallback.
extends RefCounted

static func joy_id() -> int:
    var found := Input.get_connected_joypads()
    return int(found[0]) if found.size() > 0 else -1

static func axis(id: int, which: int, deadzone: float = 0.12) -> float:
    if id < 0:
        return 0.0
    var v := Input.get_joy_axis(id, which)
    if absf(v) < deadzone:
        return 0.0
    return clampf(v, -1.0, 1.0)

static func trigger(id: int, which: int) -> float:
    if id < 0:
        return 0.0
    # Godot typically normalizes triggers to 0...1 on mapped controllers.
    return clampf(Input.get_joy_axis(id, which), 0.0, 1.0)

# Keyboard only, the pair of them, and for the same reason as slew() below.
#
# These read the trigger axes and the left stick straight from the joypad.
# Both are controls the player has assigned elsewhere: ZL and ZR run the
# excavator's tracks and the left stick is its arm and its swing. So a raw
# read here moved whichever machine happened to be listening at the same time
# as the one being driven, and no amount of rebinding could stop it, because
# a raw read does not go through the bindings at all.
#
# The sandbox's tractor has its own "drive_forward", "drive_reverse" and
# "steer" bindings and uses those. What is left here serves the keyboard-only
# test labs.
static func throttle() -> float:
    return clampf(float(Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP))
        - float(Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)), -1.0, 1.0)

static func steering() -> float:
    return clampf(float(Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT))
        - float(Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)), -1.0, 1.0)

static func stick_y(left: bool) -> float:
    var axis_id := JOY_AXIS_LEFT_Y if left else JOY_AXIS_RIGHT_Y
    return axis(joy_id(), axis_id)

static func stick_x(left: bool) -> float:
    var axis_id := JOY_AXIS_LEFT_X if left else JOY_AXIS_RIGHT_X
    return axis(joy_id(), axis_id)

# Keyboard only, deliberately.
#
# This used to read the L and R shoulder buttons directly, behind the pad
# bindings' back - and those are two of the four controls that drive the
# tracks. Pressing L to run the left track also slewed the house left, and
# pressing R did the same to the right, so travelling and slewing fought each
# other on every press. The pad's swing comes through the "swing" binding on
# the left stick like every other pad control; nothing in the game should read
# a raw joypad button except the bindings themselves.
static func slew() -> float:
    return float(Input.is_key_pressed(KEY_E)) - float(Input.is_key_pressed(KEY_Q))

# Keyboard only. The pad's machine change is whatever "swap_machine" is bound
# to - the minus button by default. This used to also read a raw face button,
# so a face button nobody had been told about changed machine mid-dig.
static func switch_machine() -> bool:
    return Input.is_key_pressed(KEY_TAB)
