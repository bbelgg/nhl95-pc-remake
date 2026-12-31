extends RefCounted
## What the picture being drawn shows: whose places, which clip, which moment, and how the rink lies
## on the screen. Main.take_picture fills it once for each drawn picture; Main's own drawing and the
## HD graphics (view/hd) read it, so they all show the same moment. View only.

enum {LIVE, REPLAY, HIGHLIGHT}        # the match (also while it is paused), its tape, a goal of a game played before

var kind := LIVE
var entities: Array = []              # of the match, or of the tape's frame (ReplayFrame)
var user1 := -1                       # the slots of the two players' men...
var user2 := -1
var carrier := -1                     # ...of the man with the puck, and whom the tape's camera follows
var follow := -1
var blocked := false                  # nobody steers now
var box: Array = [0, 0]               # men in the penalty boxes

var step := 0                         # of the clip: the match's clock stands still in the other two
var glide: Glide = null               # null: things stand where the last step put them
var fraction := 0.0                   # with Glide, how far the moment is from the step before to the last one

var far := false                      # the camera setting, and what it makes of a rink pixel
var fit := 1.0
var close_up := 1.0                   # how much closer the goal camera is; view/hd/goal.gd sets it
var room := Vector2.ZERO              # the ice view: its size in rink pixels, before the goal camera...
var corner := Vector2.ZERO            # ...and its upper left corner on the 384x216 screen
var fine := 1.0                       # screen pixels per pixel of the 384x216 screen

## screen (384x216) pixels per rink pixel
func scale() -> float:
	return fit * close_up

## a place in the rink on whole pixels of the real screen
func on_pixel(p: Vector2) -> Vector2:
	var k := scale() * fine
	return (p * k).round() / k

## the team in whose colours a slot is drawn: 0 home, 1 away, -1 neither
static func team_of(slot: int) -> int:
	if slot < 6:
		return 0
	if slot < 12:
		return 1
	return -1

## the roster index of the man drawn as `e`, -1 nobody. A tape knows no more of him than his number and
## his place in the line
static func roster_of(e, team: Team) -> int:
	if e is Entity and e.roster_idx >= 0 and e.roster_idx < team.numbers.size() and team.numbers[e.roster_idx] == e.number:
		return e.roster_idx
	return team.wearing(e.number, e.line_slot)
