# The mowing job: the long grass in the south paddock, through the yard's
# south gate between the homestead and the hay shed, cut with the B7100's
# mid-mount deck.
#
# Judged as the grading jobs are, by what is left: the share of the paddock
# mown down (to either cutting height), and how much of it was scalped to
# the dirt on the way. Complete at COMPLETE_FRACTION mown; the stars are for
# leaving no strips and not scalping it:
#
#   ***  nearly every cell mown, almost none scalped
#   **   most of it, a little scalped
#   *    done
#
# The grass itself is long_grass.gd and the deck mower_deck.gd; this keeps
# the clock and the score and says how it is going.
extends Node

const NAME := "Mow the south paddock"
const BRIEF := "Mow the long grass in the south paddock with the mid-mount deck."
# World xz: x from the homestead's garden to the hay shed, z from just
# inside the paddock line to short of the boundary fence.
const PADDOCK := Rect2(-18.0, 55.0, 34.0, 13.5)
# The south gate in the paddock line, and where the tractor and the deck
# are put when the job is picked: at the paddock's west end, by the
# homestead, facing east along it, the deck on the grass a few metres in
# front. (Not in the yard at the gate: a stack of spare blocks stands there.)
const GATE := Vector2(0.0, 52.5)
const TRACTOR_START := Vector2(-16.5, 58.0)
const DECK_START := Vector2(-12.5, 58.0)
# Facing +x (east): the tractor's forward is its -z.
const START_YAW := -PI * 0.5
const COMPLETE_FRACTION := 0.90
const THREE_STAR_MOWN := 0.98
const THREE_STAR_SCALP := 0.01
const TWO_STAR_MOWN := 0.95
const TWO_STAR_SCALP := 0.03

var grass: Node3D
var deck: Node3D
var active := false
var elapsed_s := 0.0
var completed := false
var completed_s := 0.0
var stars := 0

func start() -> void:
	active = true
	elapsed_s = 0.0
	completed = false
	completed_s = 0.0
	stars = 0
	if grass != null:
		grass.reset()

func stop() -> void:
	active = false

func _process(delta: float) -> void:
	if not active or grass == null:
		return
	if not completed:
		elapsed_s += delta
	var mown: float = grass.mown_fraction()
	var scalped: float = grass.scalped_fraction()
	if not completed and mown >= COMPLETE_FRACTION:
		completed = true
		completed_s = elapsed_s
	if completed:
		var now := 1
		if mown >= THREE_STAR_MOWN and scalped <= THREE_STAR_SCALP:
			now = 3
		elif mown >= TWO_STAR_MOWN and scalped <= TWO_STAR_SCALP:
			now = 2
		stars = maxi(stars, now)

func hud_text() -> String:
	if grass == null:
		return ""
	var mown: float = grass.mown_fraction()
	var line := "JOB: %s   %s" % [NAME, _clock(elapsed_s)]
	line += "\n%s" % BRIEF
	line += "\nMown %d%% (%d%% to finish)   Scalped %.1f%%" % [
		int(floor(mown * 100.0)), int(COMPLETE_FRACTION * 100.0), grass.scalped_fraction() * 100.0]
	if deck != null:
		line += "   " + str(deck.status())
	if completed:
		line += "\nDONE in %s   %s" % [_clock(completed_s), "*".repeat(stars) + "-".repeat(3 - stars)]
	return line

static func _clock(seconds: float) -> String:
	var s := int(seconds)
	return "%d:%02d" % [s / 60, s % 60]
