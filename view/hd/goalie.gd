extends RefCounted
# The live goalies. The match has one picture for each kind of save; here every kind has several looks,
# and between the saves he stands, shuffles, hugs his post, gets up and passes the time in more ways
# than one. After film of NHL 27 and of real matches. It only reads the match and only draws: when he
# saves, what he reaches and where he stands are the match's own, and each look puts his pads, glove or
# stick on the side where the match has the puck.
# His own coordinates are right, forward and up from his place on the ice. As in the original he
# catches with the left hand and has the blocker and the stick in the right one; live.gd mirrors a
# man who does it the other way round.
const Scene := preload("res://view/DrawnScene.gd")
const UP := Vector3(0, .854, .52)       # as in live.gd
const AWAY := Vector3(0, .52, -.854)
const FOOT := Vector3(.5, -.5, 0)
const STICK := 20.0                     # from the end of the shaft to the heel
const ARM := 9.6                        # shoulder to palm with a straight arm
const LOW := 2.7                        # the height of a skate that stands
enum {WAIT, PASS, GRAB, DIVE, COVER, POKE, HIGH_R, HIGH_L, WIDE_R, WIDE_L, LEG_R, LEG_L, SIDE_R, SIDE_L, DROP}
# The match's lists of frames, by what he does in them.
const LISTS := {1: WAIT, 0x99: WAIT, 0xd15: WAIT, 0x1f1: PASS, 0x1b9: GRAB, 0x181: DIVE, 0x1135: COVER, 0x1095: POKE,
	0xb1: HIGH_R, 0xc9: HIGH_L, 0x131: WIDE_R, 0x159: WIDE_L, 0x101: LEG_R, 0x119: LEG_L, 0x121d: SIDE_R, 0x11d5: SIDE_L, 0x119d: DROP}
enum {READY, DEEP, TALL, REST, PUSH_R, PUSH_L, CLOSE, STRIDE_R, STRIDE_L, POST_R, POST_L,
	FLY, CATCH, CATCH_FLY, HUG, HUG_FLY, WALL, WALL_FLY, KICK_R, KICK_L, SPLIT_R, SPLIT_L, STACK_R, STACK_L,
	LUNGE_R, LUNGE_L, PADDLE, PRONE, SMOTHER, CURL, JAB, JAB_KNEE, UP_R, UP_L, KNEEL, BOW, SIT, ONE_KNEE, BODIES}
# Hips; how far he leans forward, to his right, and turns to his left; skates, left and right; knees, where
# they are on the ice; palms of the glove and the blocker; where the stick points (along the ice if it has
# no height: then the blade lies on it) and how much of it is below the blocker; which way the shins face.
const SHAPES := {
	READY: {hip = Vector3(0, 0, 10.8), lean = .64, feet = [Vector3(-5.6, 1.0, LOW), Vector3(5.6, 1.0, LOW)], glove = Vector3(-7.8, 5.6, 11.6), block = Vector3(6.8, 5.6, 9.8), stick = Vector2(-.66, .75)},
	DEEP: {hip = Vector3(0, -.8, 9.2), lean = .84, feet = [Vector3(-7.2, 1.2, LOW), Vector3(7.2, 1.2, LOW)], glove = Vector3(-8.6, 5.8, 9.8), block = Vector3(7.4, 6.0, 8.6), stick = Vector2(-.74, .67)},
	TALL: {hip = Vector3(0, .2, 12.8), lean = .17, feet = [Vector3(-4.0, .8, LOW), Vector3(4.0, .8, LOW)], glove = Vector3(-6.0, 3.6, 11.4), block = Vector3(6.0, 4.0, 11.0), stick = Vector2(-.60, .80), hold = 11.2},
	REST: {hip = Vector3(0, -1.2, 11.0), lean = .98, nod = -.25, feet = [Vector3(-5.0, 1.0, LOW), Vector3(5.0, 1.0, LOW)], glove = Vector3(-4.4, 5.2, 9.4), block = Vector3(4.6, 5.4, 9.4), stick = Vector2(-.80, .60)},
	PUSH_R: {hip = Vector3(1.4, 0, 9.9), lean = .72, tilt = .10, feet = [Vector3(-9.4, -.8, LOW), Vector3(5.0, 1.8, LOW)], glove = Vector3(-7.0, 5.8, 10.8), block = Vector3(8.0, 5.8, 9.2), stick = Vector2(-.66, .75)},
	PUSH_L: {hip = Vector3(-1.4, 0, 9.9), lean = .72, tilt = -.10, feet = [Vector3(-5.0, 1.8, LOW), Vector3(9.4, -.8, LOW)], glove = Vector3(-8.8, 5.8, 10.8), block = Vector3(5.8, 5.8, 9.2), stick = Vector2(-.66, .75)},
	CLOSE: {hip = Vector3(0, 0, 10.4), lean = .70, feet = [Vector3(-3.7, 1.2, LOW), Vector3(3.7, 1.2, LOW)], glove = Vector3(-7.6, 5.7, 11.0), block = Vector3(6.8, 5.7, 9.4), stick = Vector2(-.66, .75)},
	STRIDE_R: {hip = Vector3(.3, 1.0, 11.2), lean = .78, twist = .16, feet = [Vector3(-4.6, -5.4, 3.6), Vector3(3.0, 3.0, LOW)], glove = Vector3(-6.4, 6.6, 11.0), block = Vector3(6.2, 5.0, 9.8), stick = Vector2(-.55, .84)},
	STRIDE_L: {hip = Vector3(-.3, 1.0, 11.2), lean = .78, twist = -.16, feet = [Vector3(-3.0, 3.0, LOW), Vector3(4.6, -5.4, 3.6)], glove = Vector3(-6.4, 5.0, 11.0), block = Vector3(6.0, 6.6, 9.8), stick = Vector2(-.55, .84)},
	POST_R: {hip = Vector3(1.6, -.8, 7.8), lean = .48, tilt = .22, feet = [Vector3(-5.8, 1.6, LOW), Vector3(9.4, -.6, 2.6)], knees = [null, Vector3(3.2, 2.2, 3.0)], glove = Vector3(-6.4, 5.8, 9.6), block = Vector3(8.4, 4.2, 7.6), stick = Vector2(-.55, .84), hold = 8.6},
	POST_L: {hip = Vector3(-1.6, -.8, 7.8), lean = .48, tilt = -.22, feet = [Vector3(-9.4, -.6, 2.6), Vector3(5.8, 1.6, LOW)], knees = [Vector3(-3.2, 2.2, 3.0), null], glove = Vector3(-8.8, 3.6, 8.4), block = Vector3(5.4, 5.8, 8.0), stick = Vector2(-.80, .60), hold = 8.8},
	FLY: {hip = Vector3(0, -.8, 6.8), lean = .42, feet = [Vector3(-9.0, .2, 2.6), Vector3(9.0, .2, 2.6)], knees = [Vector3(-2.3, 2.6, 3.0), Vector3(2.3, 2.6, 3.0)], glove = Vector3(-8.2, 4.8, 9.2), block = Vector3(6.8, 5.0, 7.2), stick = Vector2(-.80, .60), hold = 8.2},
	CATCH: {hip = Vector3(-.8, 0, 10.8), lean = .36, tilt = -.20, feet = [Vector3(-6.6, 1.0, LOW), Vector3(5.2, .6, LOW)], glove = Vector3(-11.0, 4.2, 17.2), block = Vector3(6.0, 5.4, 9.6), stick = Vector2(-.66, .75)},
	CATCH_FLY: {hip = Vector3(-.6, -.8, 7.0), lean = .30, tilt = -.16, feet = [Vector3(-9.2, .2, 2.6), Vector3(8.8, .2, 2.6)], knees = [Vector3(-2.7, 2.6, 3.0), Vector3(1.9, 2.6, 3.0)], glove = Vector3(-10.4, 4.6, 14.0), block = Vector3(6.4, 5.2, 7.0), stick = Vector2(-.80, .60), hold = 8.2},
	HUG: {hip = Vector3(0, 0, 10.4), lean = .60, nod = .35, feet = [Vector3(-4.8, 1.0, LOW), Vector3(4.8, 1.0, LOW)], glove = Vector3(-.8, 6.4, 13.2), block = Vector3(3.6, 7.4, 12.4), stick = Vector3(.10, .35, -.93)},
	HUG_FLY: {hip = Vector3(0, -.8, 6.8), lean = .58, nod = .40, feet = [Vector3(-8.8, .2, 2.6), Vector3(8.8, .2, 2.6)], knees = [Vector3(-2.3, 2.6, 3.0), Vector3(2.3, 2.6, 3.0)], glove = Vector3(-.8, 6.2, 8.4), block = Vector3(3.6, 7.0, 7.4), stick = Vector2(-.50, .86), hold = 8.4},
	WALL: {hip = Vector3(.8, 0, 10.8), lean = .36, tilt = .20, feet = [Vector3(-5.2, .6, LOW), Vector3(6.6, 1.0, LOW)], glove = Vector3(-6.8, 5.4, 10.8), block = Vector3(11.0, 4.6, 15.4), stick = Vector3(.26, .22, -.94)},
	WALL_FLY: {hip = Vector3(.6, -.8, 7.0), lean = .30, tilt = .16, feet = [Vector3(-8.8, .2, 2.6), Vector3(9.2, .2, 2.6)], knees = [Vector3(-1.9, 2.6, 3.0), Vector3(2.7, 2.6, 3.0)], glove = Vector3(-7.4, 5.0, 8.6), block = Vector3(10.6, 4.8, 12.6), stick = Vector3(.12, .30, -.94)},
	KICK_R: {hip = Vector3(.4, -.8, 7.4), lean = .52, tilt = .06, feet = [Vector3(-7.4, -2.4, 2.6), Vector3(11.4, 1.8, 2.6)], knees = [Vector3(-2.2, 2.6, 3.0), Vector3(5.2, 2.6, 4.4)], glove = Vector3(-7.4, 5.4, 9.6), block = Vector3(9.0, 5.0, 8.4), stick = Vector2(-.25, .97), hold = 9.0},
	KICK_L: {hip = Vector3(-.4, -.8, 7.4), lean = .52, tilt = -.06, feet = [Vector3(-11.4, 1.8, 2.6), Vector3(7.4, -2.4, 2.6)], knees = [Vector3(-5.2, 2.6, 4.4), Vector3(2.2, 2.6, 3.0)], glove = Vector3(-9.6, 5.2, 8.2), block = Vector3(5.8, 5.6, 7.8), stick = Vector2(-.90, .44), hold = 8.8},
	SPLIT_R: {hip = Vector3(.4, -.4, 4.6), lean = .52, tilt = .22, feet = [Vector3(-10.4, -2.8, 2.5), Vector3(12.9, 1.4, 2.5)], knees = [Vector3(-4.8, 1.6, 2.9), Vector3(6.4, 1.2, 3.4)], glove = Vector3(-6.8, 5.4, 9.0), block = Vector3(10.6, 4.8, 6.6), stick = Vector2(.35, .94), hold = 8.4},
	SPLIT_L: {hip = Vector3(-.4, -.4, 4.6), lean = .52, tilt = -.22, feet = [Vector3(-12.9, 1.4, 2.5), Vector3(10.4, -2.8, 2.5)], knees = [Vector3(-6.4, 1.2, 3.4), Vector3(4.8, 1.6, 2.9)], glove = Vector3(-11.2, 4.4, 6.8), block = Vector3(6.0, 5.6, 6.4), stick = Vector2(-.90, .44), hold = 8.2},
	STACK_R: {hip = Vector3(1.6, -.4, 3.6), lean = .10, tilt = -1.22, feet = [Vector3(13.4, 1.6, 2.7), Vector3(13.0, .6, 7.2)], knees = [Vector3(7.4, 1.2, 2.9), Vector3(7.0, .4, 7.0)], glove = Vector3(-12.0, 3.6, 2.2), block = Vector3(.4, 5.0, 8.6), stick = Vector2(-.94, .34), hold = 8.8},
	STACK_L: {hip = Vector3(-1.6, -.4, 3.6), lean = .10, tilt = 1.22, feet = [Vector3(-13.0, .6, 7.2), Vector3(-13.4, 1.6, 2.7)], knees = [Vector3(-7.0, .4, 7.0), Vector3(-7.4, 1.2, 2.9)], glove = Vector3(-.4, 5.0, 8.6), block = Vector3(12.0, 4.0, 2.2), stick = Vector2(.10, .99), hold = 9.0},
	LUNGE_R: {hip = Vector3(-.6, -1.6, 4.4), lean = .85, tilt = .85, feet = [Vector3(-11.4, -4.2, 2.5), Vector3(-6.2, 1.6, 2.6)], knees = [Vector3(-5.6, -1.2, 2.9), Vector3(.6, 1.4, 2.9)], glove = Vector3(2.4, 7.6, 2.4), block = Vector3(14.2, 5.4, 2.8), stick = Vector2(.93, .36), hold = 11.0},
	LUNGE_L: {hip = Vector3(.6, -1.6, 4.4), lean = .85, tilt = -.85, feet = [Vector3(6.2, 1.6, 2.6), Vector3(11.4, -4.2, 2.5)], knees = [Vector3(-.6, 1.4, 2.9), Vector3(5.6, -1.2, 2.9)], glove = Vector3(-14.6, 5.0, 4.0), block = Vector3(-2.0, 7.8, 2.4), stick = Vector2(-.80, .60), hold = 9.0},
	PADDLE: {hip = Vector3(.3, -1.0, 6.4), lean = .98, tilt = .14, feet = [Vector3(-7.6, 1.6, LOW), Vector3(8.6, -.8, 2.6)], knees = [null, Vector3(2.8, 2.4, 3.0)], glove = Vector3(-7.6, 6.6, 6.8), block = Vector3(6.6, 6.8, 2.3), stick = Vector2(-1.0, .06), hold = 9.6},
	PRONE: {hip = Vector3(0, -3.0, 2.9), lean = 1.44, nod = -.85, feet = [Vector3(-5.2, -14.6, 2.2), Vector3(5.2, -14.0, 2.2)], knees = [Vector3(-3.0, -8.0, 2.4), Vector3(3.0, -8.0, 2.4)], shins = [-1, -1], glove = Vector3(-4.8, 12.0, 2.3), block = Vector3(4.6, 12.6, 2.4), stick = Vector2(-.34, .94), hold = 14.0},
	SMOTHER: {hip = Vector3(0, -1.8, 6.2), lean = 1.16, nod = .15, feet = [Vector3(-8.4, -1.4, 2.6), Vector3(8.4, -1.4, 2.6)], knees = [Vector3(-2.8, 2.0, 3.0), Vector3(2.8, 2.0, 3.0)], glove = Vector3(-1.4, 8.6, 2.0), block = Vector3(4.6, 8.2, 3.4), stick = Vector2(-.80, .60), hold = 9.0},
	CURL: {hip = Vector3(0, -2.6, 5.0), lean = 1.42, nod = .45, feet = [Vector3(-4.8, -7.2, 2.3), Vector3(4.8, -7.2, 2.3)], knees = [Vector3(-3.0, .2, 2.9), Vector3(3.0, .2, 2.9)], shins = [-1, -1], glove = Vector3(-1.8, 6.6, 2.0), block = Vector3(5.6, 6.8, 2.4), stick = Vector2(-.30, .95), hold = 9.0},
	JAB: {hip = Vector3(0, 1.2, 8.8), lean = 1.02, twist = .30, feet = [Vector3(-5.6, -3.4, 2.9), Vector3(5.4, 2.8, LOW)], glove = Vector3(-7.4, 5.0, 10.4), block = Vector3(3.6, 12.6, 7.6), stick = Vector2(-.10, 1.0), hold = 16.0},
	JAB_KNEE: {hip = Vector3(0, 0, 6.6), lean = 1.0, twist = .24, feet = [Vector3(-7.6, -2.6, 2.6), Vector3(6.6, 2.4, LOW)], knees = [Vector3(-2.4, 2.4, 3.0), null], glove = Vector3(-7.4, 5.6, 7.4), block = Vector3(4.0, 12.0, 3.4), stick = Vector2(-.16, .99), hold = 16.0},
	UP_R: {hip = Vector3(.4, -.4, 8.6), lean = .64, feet = [Vector3(-8.2, -1.0, 2.6), Vector3(5.4, 1.8, LOW)], knees = [Vector3(-2.4, 2.4, 3.0), null], glove = Vector3(-7.8, 5.4, 9.8), block = Vector3(6.8, 5.6, 8.4), stick = Vector2(-.74, .67), hold = 9.4},
	UP_L: {hip = Vector3(-.4, -.4, 8.6), lean = .64, feet = [Vector3(-5.4, 1.8, LOW), Vector3(8.2, -1.0, 2.6)], knees = [null, Vector3(2.4, 2.4, 3.0)], glove = Vector3(-7.8, 5.4, 9.8), block = Vector3(6.8, 5.6, 8.4), stick = Vector2(-.74, .67), hold = 9.4},
	KNEEL: {hip = Vector3(0, -.4, 8.2), lean = .12, feet = [Vector3(-4.6, -5.6, 2.3), Vector3(4.6, -5.6, 2.3)], knees = [Vector3(-2.9, 1.2, 2.9), Vector3(2.9, 1.2, 2.9)], shins = [-1, -1], glove = Vector3(-5.6, 3.8, 6.6), block = Vector3(5.8, 4.2, 7.0), stick = Vector2(-.70, .70), hold = 8.4},
	BOW: {hip = Vector3(0, -3.2, 5.4), lean = 1.12, nod = .55, feet = [Vector3(-4.8, -7.0, 2.3), Vector3(4.8, -7.0, 2.3)], knees = [Vector3(-3.0, -.2, 2.9), Vector3(3.0, -.2, 2.9)], shins = [-1, -1], glove = Vector3(-4.6, 6.0, 2.4), block = Vector3(4.8, 6.0, 2.4), stick = Vector2(-.90, .44), hold = 9.0},
	SIT: {hip = Vector3(0, -2.2, 4.6), lean = .20, nod = .30, feet = [Vector3(-8.4, -1.0, 2.6), Vector3(8.4, -1.0, 2.6)], knees = [Vector3(-3.4, 2.4, 3.0), Vector3(3.4, 2.4, 3.0)], glove = Vector3(-4.6, 3.6, 6.4), block = Vector3(5.0, 3.8, 6.4), stick = Vector2(-.70, .70), hold = 8.0},
	ONE_KNEE: {hip = Vector3(0, -.8, 7.4), lean = .20, feet = [Vector3(-3.4, 3.8, LOW), Vector3(4.2, -5.4, 2.4)], knees = [null, Vector3(2.8, 1.2, 2.9)], shins = [1, -1], glove = Vector3(-3.4, 5.4, 9.8), block = Vector3(6.4, 3.6, 7.6), stick = Vector2(-.50, .86), hold = 8.8}}
# The looks of each move: what he goes through, each body with the step it begins at.
const LOOKS := {
	PASS: [[[TALL, 0]], [[CLOSE, 0]]],
	GRAB: [[[DEEP, 0]], [[UP_L, 0]], [[PADDLE, 2]]],
	DIVE: [[[SMOTHER, 0], [PRONE, 5]], [[LUNGE_R, 0]], [[PADDLE, 0], [PRONE, 14]]],
	COVER: [[[SMOTHER, 0]], [[SMOTHER, 0], [CURL, 12]], [[FLY, 0], [HUG_FLY, 9]]],
	POKE: [[[JAB, 0]], [[JAB_KNEE, 0]]],
	HIGH_R: [[[WALL, 0]], [[WALL_FLY, 0]], [[HUG, 0]], [[HUG_FLY, 0]]],
	HIGH_L: [[[CATCH, 0]], [[CATCH_FLY, 0]], [[HUG, 0]], [[HUG_FLY, 0]]],
	WIDE_R: [[[KICK_R, 0], [STACK_R, 4]], [[SPLIT_R, 0]], [[LUNGE_R, 2]]],
	WIDE_L: [[[KICK_L, 0], [STACK_L, 4]], [[SPLIT_L, 0]], [[LUNGE_L, 2]]],
	LEG_R: [[[KICK_R, 0]], [[SPLIT_R, 0]], [[FLY, 0]], [[PADDLE, 0]], [[FLY, 0], [KICK_R, 7]]],
	LEG_L: [[[KICK_L, 0]], [[SPLIT_L, 0]], [[FLY, 0]], [[PADDLE, 0]], [[FLY, 0], [KICK_L, 7]]],
	SIDE_R: [[[LUNGE_R, 0]], [[SPLIT_R, 0]], [[KICK_R, 0], [STACK_R, 4]]],
	SIDE_L: [[[LUNGE_L, 0]], [[SPLIT_L, 0]], [[KICK_L, 0], [STACK_L, 4]]],
	DROP: [[[FLY, 0]], [[HUG_FLY, 0]], [[PADDLE, 0]]]}
# Which of them do for a puck that comes straight at him, and for one far to the side.
const NEAR := {HIGH_R: [2, 3, 1], HIGH_L: [2, 3, 1], LEG_R: [2, 2, 3, 4], LEG_L: [2, 2, 3, 4]}
const FAR := {HIGH_R: [0, 0, 1], HIGH_L: [0, 0, 1], LEG_R: [0, 1, 0, 4], LEG_L: [0, 1, 0, 4]}
const DOWN := [FLY, CATCH_FLY, HUG_FLY, WALL_FLY, KICK_R, KICK_L, SPLIT_R, SPLIT_L, STACK_R, STACK_L, LUNGE_R, LUNGE_L, PADDLE, PRONE, SMOTHER, CURL, JAB_KNEE, KNEEL, BOW, SIT, ONE_KNEE]
const FLAT := [STACK_R, STACK_L, LUNGE_R, LUNGE_L, PRONE, CURL, BOW]      # he comes to his knees first
# What he does when nothing is asked of him: the body for it and how many steps it takes.
enum {NONE, POSTS, SCRAPE, KNEES, STRETCH, LEAN, MASK, NECK, TWIRL, PADS, POCKET, SWAY, KNEEL_DOWN, LOOK_ROUND,
	HEAD, BOWED, SEATED, ROOF, CHOP, SHRUG,         # a goal against
	ARMS, PUMP, STICK_UP, HOP, KNEE_PUMP,           # a goal for
	SHOW}                                           # he has caught it
const HABITS := {POSTS: [TALL, 96], SCRAPE: [READY, 132], KNEES: [ONE_KNEE, 170], STRETCH: [FLY, 150], LEAN: [REST, 160], MASK: [TALL, 96],
	NECK: [TALL, 90], TWIRL: [TALL, 80], PADS: [TALL, 64], POCKET: [TALL, 58], SWAY: [READY, 110], KNEEL_DOWN: [KNEEL, 150], LOOK_ROUND: [TALL, 84],
	HEAD: [TALL, 300], BOWED: [BOW, 230], SEATED: [SIT, 260], ROOF: [TALL, 200], CHOP: [TALL, 60], SHRUG: [REST, 240],
	ARMS: [TALL, 110], PUMP: [READY, 84], STICK_UP: [TALL, 110], HOP: [CLOSE, 84], KNEE_PUMP: [ONE_KNEE, 100], SHOW: [CATCH, 70]}
const WHISTLE := [POSTS, LEAN, SCRAPE, MASK, KNEES, PADS, NECK, STRETCH, TWIRL, POCKET, KNEEL_DOWN, LOOK_ROUND, SWAY]
const FAR_AWAY := [NONE, POCKET, NONE, SWAY, PADS, NONE, NECK, LEAN, NONE, TWIRL]   # the puck is in the other end
const BEATEN := [HEAD, BOWED, SEATED, ROOF, CHOP, SHRUG]
const GLAD := [ARMS, PUMP, STICK_UP, HOP, KNEE_PUMP]

class State:
	var kind := WAIT
	var look := 0
	var last := {}          # kind -> the look he had the last time
	var began := -1000.0
	var ended := -1000.0    # when the last save was over
	var time := -1.0
	var body := READY
	var was := READY        # the body he ended it in
	var rises := UP_R
	var closer := false     # the puck is near
	var way := 0.0          # where he faces: one of the match's eight ways...
	var more := 0.0         # ...and on towards the puck
	var ran := 0.0          # how far he has shuffled or skated
	var span := 3.5
	var habit := NONE
	var since := 0.0
	var part := 0.0         # how much of the habit shows
	var hand := Vector3.ZERO    # where the hand on the puck's side goes, from its shoulder...
	var hand_on := 0.0          # ...and how much
	var gap := 99.0
	var held := false
	var hands := [Basis(), Basis()]     # how his glove and his blocker were turned...
	var arms := [Vector3.ZERO, Vector3.ZERO]    # ...on which forearms...
	var hands_at := -1.0        # ...and when
	var hands_flip := false
	var held_at := [Vector3.ZERO, Vector3.ZERO]     # where his hands were, from their shoulders, as he is turned...
	var held_way := Vector3.DOWN    # ...and the way of the stick

var first := -1
var men := []
var map := {}           # frame -> [[kind, heading], ...]
var kept := []          # the looks of the last saves, for their replay
var forced := NONE      # for tests: he does this...
var forced_look := -1   # ...and this look of his save...
var forced_body := -1   # ...or he stays in this body

func extend(live) -> void:
	first = live.table.size() / 4
	live.lib.resize((first + BODIES) * live.PARTS * 16)
	for k in BODIES:
		live.table.append_array(PackedFloat32Array([.4, -1, 21, 406]))
		shape(live, first + k, SHAPES[k])
	for j in 12:
		men.append(State.new())
	for id in LISTS:
		for d in 8:
			var head := Tables.anim_word(id)
			var at: int = id + ((head & 0x7fff) if d == 0 else Tables.anim_word(id + d)) + 8
			for n in 40:
				var f := Tables.anim_sword(at + n * 2)
				# The end of most lists is standing again.
				if not (f >= 406 and f < 430 and (f - 406) % 3 == 0 and LISTS[id] != WAIT):
					if not map.has(f):
						map[f] = []
					if not [LISTS[id], d] in map[f]:
						map[f].append([LISTS[id], d])
				if Tables.anim_sword(at + n * 2 + 1) < 0:
					break

func has(p: int) -> bool:
	return p >= first and p < first + BODIES

# --- The bodies ---

static func spot(v: Vector3) -> Vector3:
	return Vector3(v.x, 0, 0) + AWAY * v.y + UP * v.z

func shape(live, which: int, s: Dictionary) -> void:
	var habits = live.habits
	var i: int = which * live.PARTS * 16
	var side := Vector3(1, 0, 0)
	var lean: float = s.lean
	var tilt: float = s.get("tilt", 0.0)
	var twist: float = s.get("twist", 0.0)
	var hips := spot(s.hip)
	var straight := UP * cos(lean) + AWAY * sin(lean)
	var back := (straight * cos(tilt) + side * sin(tilt)).normalized()
	var right := side.slide(back).normalized() if absf(back.x) < .7 else (-straight).slide(back).normalized() * signf(tilt)
	var chest := (-right).cross(back).normalized()
	var turned := chest * cos(twist) - right * sin(twist)
	var wide := right * cos(twist) + chest * sin(twist)
	var neck := hips + back * 7.1
	var nod: float = s.get("nod", 0.0)
	var face := AWAY * cos(nod - .16) - UP * sin(nod - .16)
	var nape := (back * .62 + UP * .38 + AWAY * .10).normalized()
	var head := neck + nape * 3.5
	var crown := (UP * .7 + back * .5).slide(face).normalized()
	var hip_up := (UP * .6 + back).slide((AWAY * .8 - UP * .3).normalized()).normalized()
	var hip_way := (AWAY + chest).slide(hip_up).normalized()
	habits.part(live, i, 0, hip_up.cross(hip_way) * .94, hip_up * .94, hip_way, hips)
	habits.part(live, i, 1, back.cross(turned) * .94, back * 7.1 / 5.9, turned, hips)
	habits.part(live, i, 2, nape.cross(face.slide(nape).normalized()) * .94, nape * 3.5 / 4.5, face.slide(nape).normalized(), neck)
	habits.part(live, i, 3, crown.cross(face), crown * .95, face, head)
	var hip_right := -hip_up.cross(hip_way)
	var knees: Array = s.get("knees", [null, null])
	var shins: Array = s.get("shins", [1, 1])
	var palms := [spot(s.glove), spot(s.block)]
	for q in 2:
		var out := -1.0 if q == 0 else 1.0
		var top := hips + hip_right * out * 2.0
		var foot := spot(s.feet[q])
		var knee: Vector3
		var front := (AWAY + side * out * .22).normalized()
		var toe := front
		var ankle := UP
		if knees[q] == null:
			var line := foot - top
			var far := minf(line.length(), 12.2)
			var along := (33.6 + far * far - 43.6) / (2 * far)      # thigh 5.8, shin 6.6
			var pole := (AWAY + side * out * .30).slide(line.normalized()).normalized()
			knee = top + line.normalized() * along + pole * sqrt(maxf(0, 33.6 - along * along))
			ankle = (UP + (knee - foot).normalized() * .5).normalized()
			toe = toe.slide(ankle).normalized()
		else:
			knee = spot(knees[q])
			front = AWAY + UP * .12 if shins[q] == 1 else -UP + AWAY * .1
			ankle = (knee - foot).normalized()
			toe = front.slide(ankle).normalized()
		habits.bone(live, i, 10 + q, top, knee, 5.14 if q == 0 else 5.38, front if shins[q] == 1 else AWAY - UP * .4)
		habits.bone(live, i, 12 + q, knee, foot, 8.6, front)
		habits.part(live, i, 14 + q, ankle.cross(toe) * .94, ankle * .94, toe, foot)
		var shoulder := neck - back * .9 + wide * out * 3.7
		var elbow: Vector3 = (shoulder + palms[q]) * .5 + (wide * out - UP * .5 - chest * .4) * 2.4
		habits.bone(live, i, 4 + q, shoulder, elbow, 4.7, turned)
		habits.bone(live, i, 6 + q, elbow, palms[q], 4.69, turned)
		habits.part(live, i, 8 + q, UP.cross(AWAY), UP, AWAY, palms[q])
	var hold: float = s.get("hold", 10.3)
	var way := Vector3.ZERO
	if s.stick is Vector2:
		var flat: Vector2 = s.stick.normalized()
		var drop := clampf(float(s.block.z) - .7, 0.0, hold * .985)
		var run := sqrt(hold * hold - drop * drop)
		way = spot(Vector3(flat.x * run, flat.y * run, -drop)).normalized()
	else:
		way = spot(s.stick).normalized()
	var end: Vector3 = palms[1] + way * hold
	var face_way := AWAY.slide(way).normalized()
	habits.part(live, i, 16, way.cross(face_way), way * STICK / 18.18, face_way, end - way * STICK)
	habits.part(live, i, 17, UP, -side, AWAY, end)

# --- What he does ---

static func toward(a: float, b: float, gone: float, lag: float) -> float:
	return b + (a - b) * exp(-gone / lag)

# The puck from his skates in his own coordinates, on the rink: to his right, ahead.
static func seen_from(scene: Scene, j: int, way: float, mirror: bool) -> Vector2:
	var e = scene.entities[j]
	var puck = scene.entities[14]
	var d := Vector2(puck.xi - e.xi, puck.yi - e.yi)
	if mirror:
		d.x = -d.x
	return Vector2(d.x * cos(way) - d.y * sin(way), d.x * sin(way) + d.y * cos(way))

# His body for this step.
func choose(game, live, scene: Scene, j: int, m, frame: int, p: int, mirror: bool, step: float) -> int:
	var g: State = men[j]
	var cases = map.get(frame)
	if cases == null:
		return p
	var gone := step - g.time
	var fresh: bool = m.time < 0 or gone < 0 or gone > 20
	g.time = step
	var e = scene.entities[j]
	var now: Array = cases[0]
	if cases.size() > 1:
		# Some pictures serve two headings: the one nearer to where he looked.
		var best := 9.0
		for one in cases:
			var off := absf(wrapf(one[1] * PI / 4 - g.way, -PI, PI)) + (0.0 if one[0] == g.kind else .1)
			if off < best:
				best = off
				now = one
	var kind: int = now[0]
	if fresh:
		g.kind = WAIT
		g.ended = -1000.0
		g.habit = NONE
		g.part = 0.0
		g.hand_on = 0.0
		g.more = 0.0
		gone = 0.0
	g.way = now[1] * PI / 4
	var disc := seen_from(scene, j, g.way, mirror)
	var taped: bool = live.habits.taped(game)
	if kind != g.kind or kind != WAIT and step - g.began > 130:
		if kind == WAIT:
			g.ended = step
			g.was = g.body
			g.rises = UP_L if live.habits.dice(e.xi, e.yi, int(step)) & 1 else UP_R
		else:
			g.began = step - (8.0 if fresh else 0.0)
			g.look = pick(live, j, g, kind, disc, e, taped)
			g.gap = 99.0
		g.kind = kind
	# He turns with the puck between the eight ways of the match, as far as a man does it standing.
	var want := 0.0
	if kind == WAIT and disc.length() > 7.0 and disc.y > 0:
		want = clampf(atan2(disc.x, disc.y), -.40, .40)
	if kind == WAIT or step - g.began < 2.0:
		g.more = want if fresh else toward(g.more, want, gone, 6.0)
	var habit := NONE if taped else wish(game, live, scene, j, g, m, kind, disc, step)
	if fresh:
		g.habit = habit
		g.since = step - 30
		g.part = 1.0 if habit != NONE else 0.0
	elif habit != g.habit and (g.part < .04 or g.habit == NONE):
		g.habit = habit
		g.since = step
		g.part = 0.0
	g.part = toward(g.part, 1.0 if habit != NONE and habit == g.habit else 0.0, gone, 5.0 if habit != NONE or live.habits.stopped >= 0 else 3.0)
	if g.part < .02 and habit == NONE:
		g.habit = NONE
		g.part = 0.0
	g.span = 3.5
	if kind == WAIT:
		g.body = stance(live, scene, j, g, m, disc, habit, gone, step)
	else:
		for one in LOOKS[kind][g.look]:
			if step - g.began >= one[1]:
				g.body = one[0]
	reach_for(live, scene, j, g, m, kind, disc, mirror, gone, step)
	if forced_body >= 0:
		g.body = forced_body
	m.facing = g.way
	m.track = g.more
	return first + g.body

# One of the looks of a save: by where the puck comes, never the same twice in a row. The replay shows
# the one that was.
func pick(live, j: int, g: State, kind: int, disc: Vector2, e, taped: bool) -> int:
	if forced_look >= 0:
		return forced_look % LOOKS[kind].size()
	var here := Vector2(e.xi, e.yi)
	if taped:
		var known := -1
		var best := 40.0
		for one in kept:
			if one[0] == j and one[1] == kind and here.distance_to(one[2]) < 7.0:
				var off: float = here.distance_to(one[2]) + minf(disc.distance_to(one[4]), 30.0)
				if off <= best:
					best = off
					known = one[3]
		if known >= 0:
			return known
	var some := range(LOOKS[kind].size())
	if kind == DIVE:
		some = [0, 0, 2] if disc.x < 5 else [0, 1, 1]
	elif absf(disc.x) < 6.0 and NEAR.has(kind):
		some = NEAR[kind]
	elif absf(disc.x) > 9.0 and FAR.has(kind):
		some = FAR[kind]
	var at: int = live.habits.dice(e.xi * 31 + j, e.yi * 17 + kind, int(disc.x) * 5 + int(disc.y)) % some.size()
	var look: int = some[at]
	for n in some.size():
		if look != g.last.get(kind, -1):
			break
		at = (at + 1) % some.size()
		look = some[at]
	if not taped:
		g.last[kind] = look
		kept.append([j, kind, here, look, disc])
		if kept.size() > 48:
			kept.pop_front()
	return look

# How he stands, moves and gets up while the match has him wait.
func stance(live, scene: Scene, j: int, g: State, m, disc: Vector2, habit: int, gone: float, step: float) -> int:
	var over := step - g.ended
	var e = scene.entities[j]
	var far := disc.length()
	var pace: Vector2 = m.pace if not is_nan(m.pace.x) else Vector2.ZERO
	var way := g.way + g.more
	var right := pace.x * cos(way) - pace.y * sin(way)
	var ahead := pace.x * sin(way) + pace.y * cos(way)
	var stopped: bool = live.habits.stopped >= 0
	var moves := pace.length() > .30
	if g.was in DOWN and over < 90 and not moves:
		# Down on the ice he stays there while the puck is loose before him, or with it when the
		# play is dead. Then up, one leg first.
		var stay := 5.0
		if stopped:
			stay = 34.0
		elif far < 42 and disc.y > -4 and scene.carrier != j:
			stay = 40.0
		if g.was in FLAT:
			stay = maxf(stay, 8.0)
		if over < stay and habit == NONE:
			g.span = 5.0
			if g.was in FLAT or g.was in [KICK_R, KICK_L, SPLIT_R, SPLIT_L]:
				return FLY if over > 6.0 or not g.was in FLAT else g.was
			return g.was if g.was != JAB_KNEE else FLY
		if over < stay + 12.0 and habit == NONE:
			g.span = 5.0
			return g.rises
		if habit == NONE:
			g.was = READY
	if habit != NONE and (not moves or stopped and habit in BEATEN + GLAD):
		g.span = 7.0
		return posture(g, habit, step)
	if pace.length() > .85 and ahead > .5:
		# He skates: to a puck behind the net, or to the bench.
		g.ran += pace.length() * gone
		return STRIDE_R if fmod(g.ran, 26.0) < 13.0 else STRIDE_L
	if absf(right) > .16:
		# Sideways he pushes with the far leg and draws it after him.
		g.ran += absf(right) * gone
		if fmod(g.ran, 11.0) < 6.5:
			return PUSH_R if right > 0 else PUSH_L
		return CLOSE
	g.span = 6.0
	# At the post, with the puck beside the net or behind it.
	if absi(e.xi) >= 11 and absi(e.yi) >= 217 and absf(disc.x) > 4 and not stopped:
		return POST_R if disc.x > 0 else POST_L
	g.closer = far < (100.0 if g.closer else 82.0) and not stopped
	if g.closer:
		return DEEP
	return READY if far < 190 and not stopped else TALL

# The body for a habit; some go through several.
func posture(g: State, habit: int, step: float) -> int:
	var t := step - g.since
	match habit:
		SCRAPE:
			# From side to side, to rough up the ice of his crease.
			return [PUSH_R, CLOSE, PUSH_L, CLOSE][int(t / 13.0) % 4]
		STRETCH:
			return FLY if t < 24 or t > 128 else (KICK_R if t < 72 else KICK_L) if t < 70 or t > 82 else FLY
		HOP:
			return CLOSE if fmod(t, 21.0) < 10.0 else TALL
		BOWED:
			return KNEEL if t < 16 or t > 200 else BOW
		SEATED:
			return KNEEL if t > 236 else SIT
	return HABITS[habit][0]

func wish(game, live, scene: Scene, j: int, g: State, m, kind: int, disc: Vector2, step: float) -> int:
	if forced != NONE:
		return forced if kind == WAIT else NONE
	var e = scene.entities[j]
	if kind != WAIT or not e is Entity or not e.on_ice():
		return NONE
	var state: int = e.state()
	if state in [Entity.State.ANTHEM, Entity.State.THREE_STARS, Entity.State.STANLEY_CUP, Entity.State.GET_CUP, Entity.State.LINEUP]:
		return NONE
	var habits = live.habits
	var sim = game.sim
	var luck: int = habits.dice(j, habits.goals + 1, sim.clock_seconds + sim.period * 1201)
	if habits.goal_at >= 0 and step - habits.goal_at < 420:
		var since: float = step - habits.goal_at
		var ahead: int = habits.scored(game, scene)
		if ahead < 0:
			return NONE
		if j / 6 != ahead:
			var how: int = BEATEN[luck % BEATEN.size()]
			if since < 22 or since > 22 + HABITS[how][1] or g.kind != WAIT:
				return HEAD if since > 90 and since < 330 and how == CHOP else NONE
			return how
		var glad: int = GLAD[luck % GLAD.size()]
		var late := 14.0 + luck % 30
		return glad if since > late and since < late + HABITS[glad][1] else NONE
	if habits.stopped >= 0:
		var calm: float = step - habits.stopped
		if habits.pending >= 0 and step - habits.pending > 125:
			return NONE         # the puck is about to drop
		if calm < 90 and scene.carrier == j and g.began > habits.stopped - 45 and g.was in [CATCH, CATCH_FLY]:
			return SHOW if calm < 70 else NONE
		if calm < 50 and g.was in DOWN:
			return NONE
		return turn_of(habits, WHISTLE, luck, calm, 36)
	if absf(disc.y) + absf(disc.x) > 285 and scene.carrier != j:
		return turn_of(habits, FAR_AWAY, habits.dice(j, int(step) / 800, 5), fmod(step, 800.0), 50)
	return NONE

static func turn_of(habits, list: Array, seed: int, since: float, rest: float) -> int:
	var t: float = since - float(habits.dice(seed, 1, 0) % 40)
	if t < 0:
		return NONE
	var start: int = habits.dice(seed, 2, 0) % list.size()
	for n in 12:
		var habit: int = list[(start + n * 5) % list.size()]
		var long := float(HABITS[habit][1]) if habit != NONE else 90.0
		if t < long:
			return habit
		t -= long + rest + habits.dice(seed, 3, n) % 30
		if t < 0:
			return NONE
	return NONE

# --- His hands ---

# In a save the hand on the puck's side goes to the puck itself, as it is seen, and stays where it met it.
func reach_for(live, scene: Scene, j: int, g: State, m, kind: int, disc: Vector2, mirror: bool, gone: float, step: float) -> void:
	var want := 0.0
	if kind in [HIGH_R, HIGH_L, WIDE_R, WIDE_L, LEG_R, LEG_L, SIDE_R, SIDE_L, DIVE, GRAB, COVER]:
		var puck = scene.entities[14]
		var far := disc.length()
		if far < g.gap + .5 and far < 30:
			g.gap = far
			var e = scene.entities[j]
			var on := Vector2(puck.xi - e.xi, puck.yi - e.yi)
			if mirror:
				on.x = -on.x
			on /= m.size
			g.hand = Vector3(on.x, 0, 0) + AWAY * clampf(on.y / .52, -20.0, 20.0) + UP * (puck.zi / .854 / m.size + 1.5)
		if g.gap < 30:
			want = 1.0
	g.hand_on = toward(g.hand_on, want, gone, 2.0 if want > 0 else 5.0)

# How far his head turns and nods.
func head(m, j: int, step: float) -> Vector2:
	var g: State = men[j]
	var t := step - g.since
	var by := Vector2.ZERO
	match g.habit:
		POSTS: by = Vector2(-.7 * bell(t, 8, 44) + .7 * bell(t, 48, 88), .15)
		SCRAPE: by = Vector2(0, .50)
		KNEES, KNEEL_DOWN: by = Vector2(.35 * sin(t * .05), .10)
		LEAN: by = Vector2(.45 * sin(t * .045), -.05)
		MASK: by = Vector2(0, -.35 * bell(t, 14, 86))
		NECK: by = Vector2(.60 * sin(t * .09), .32 * cos(t * .09))
		LOOK_ROUND: by = Vector2(.95 * bell(t, 6, 40) - .95 * bell(t, 44, 80), 0)
		TWIRL, PADS, POCKET: by = Vector2(0, .28)
		STRETCH: by = Vector2(.4 * sin(t * .06), .12)
		HEAD: by = Vector2(.18 * sin(t * .13) * bell(t, 60, 130), .52)
		CHOP: by = Vector2(0, .35)
		SHRUG: by = Vector2(.22 * sin(t * .12) * bell(t, 20, 110), .30)
		SEATED: by = Vector2(0, .25 - .55 * bell(t, 90, 190, 20))
		ROOF: by = Vector2(0, -.55)
		ARMS, STICK_UP, HOP: by = Vector2(0, -.16)
		SHOW: by = Vector2(-.5, -.05)
	return by * g.part

static func bell(t: float, from: float, to: float, soft := 8.0) -> float:
	return smoothstep(from, from + soft, t) * smoothstep(to, to - soft, t)

# Draws both arms, the stick and the blade: as in his body, with the hand on the puck and his habits.
func draw(live, scene: Scene, j: int, m, base: int, off: Vector3, step: float) -> void:
	var g: State = men[j]
	var way: float = m.yaw + m.veer
	var right := Vector3(cos(way), 0, 0) - AWAY * sin(way)
	var front := AWAY * cos(way) + Vector3(sin(way), 0, 0)
	var roots := [live.mix_origin(m, 4) + off, live.mix_origin(m, 5) + off]
	var palms := [live.mix_origin(m, 8) + off, live.mix_origin(m, 9) + off]
	var bends := [live.mix_origin(m, 6) + off, live.mix_origin(m, 7) + off]
	var heel: Vector3 = live.mix_origin(m, 17)
	var way_down: Vector3 = (heel - live.mix_origin(m, 16)).normalized()
	var hold := clampf((heel - live.mix_origin(m, 9)).dot(way_down), 6.0, 17.0)
	var open := 0.0         # the pocket of the glove to the sky
	var t := step - g.since
	var w := smoothstep(0.0, 1.0, g.part)
	var axis := way_down
	var skull: Vector3 = live.mix_origin(m, 3) + off
	var hips: Vector3 = live.mix_origin(m, 0)
	# A man who is ready is never quite still: the glove opens and closes, the blade taps the ice.
	var idle := (1.0 - w) if g.kind == WAIT else 0.0
	palms[0] += (UP * .35 * sin(step * .11 + j) + right * .25 * sin(step * .07)) * idle
	var a := palms.duplicate()
	var to := axis
	match g.habit if w > 0 else NONE:
		POSTS:
			# The blade on one post, the glove on the other.
			var one := bell(t, 10, 42)
			var two := bell(t, 50, 88)
			a[1] = a[1] + (right * 5.0 + UP * 1.0) * one
			to = (axis + (right * 1.5 - front * .7) * one * (1.0 + .16 * sin(t * .55))).normalized()
			a[0] = a[0] + (-right * (5.6 + .9 * sin(t * .55)) - front * 1.5 + UP * 1.0) * two
		SCRAPE:
			a[0] = a[0] - UP * 1.0
		KNEES, KNEEL_DOWN, STRETCH:
			a[0] = a[0] + UP * .4 * sin(t * .06)
		MASK:
			# Tips the mask up with the glove, and down again.
			a[0] = a[0].lerp(skull + front * (3.6 - 1.2 * bell(t, 18, 80)) + UP * (.4 + 2.6 * bell(t, 18, 80)) - right * 1.0, bell(t, 4, 92))
		TWIRL:
			# The stick goes round in his fingers; the blocker is strapped to his hand and does not.
			var spun := smoothstep(10.0, 56.0, t) * TAU * 2.0
			var level := bell(t, 4, 66)
			a[1] = a[1].lerp(roots[1] + front * 6.0 - UP * 3.4 + right * 2.4, level)
			to = axis.slerp((axis * cos(spun) + right * sin(spun)).normalized() if absf(sin(spun)) > .001 else axis, level).normalized()
		PADS:
			# Knocks the stick on one pad, then on the other.
			var beat := absf(sin(t * .20))
			var left := smoothstep(28.0, 38.0, t)
			a[1] = a[1] + (UP * 1.4 - right * 3.2 * left - front * 1.0) * bell(t, 2, 62)
			to = (axis + (right * lerpf(.35, -.30, left) - front * (.55 + .35 * beat)) * bell(t, 2, 62)).normalized()
		POCKET:
			# Punches the pocket of the glove with the blocker.
			var hit := pow(absf(sin(t * .17)), 2.0)
			var middle: Vector3 = (roots[0] + roots[1]) * .5 + front * 6.4 - UP * 4.2
			a[0] = middle - right * (1.7 + .4 * hit)
			a[1] = middle + right * (5.0 - 2.4 * hit) + front * .4
			to = (front * .45 - UP * .85 + right * .25).normalized()
		SWAY:
			for q in 2:
				a[q] = a[q] + right * 1.2 * sin(t * .13)
		HEAD:
			a[0] = roots[0] - UP * 8.6 + front * 2.0 - right * 1.6
			a[1] = roots[1] - UP * 8.0 + front * 2.4 + right * 1.4
		ROOF:
			a[0] = hips - right * 4.4 + UP * 2.2 + front * 1.6
		CHOP:
			var lift := smoothstep(4.0, 20.0, t) * (1.0 - smoothstep(22.0, 27.0, t))
			a[1] = a[1] + (UP * 9.0 - front * 1.0 + right * 1.6) * lift
			to = raised(axis, (UP * .55 + front * .50 + right * .55).normalized(), right, front, lift)
		ARMS:
			a[0] = roots[0] - right * 4.0 + front * 1.0 + UP * (8.2 + .6 * sin(t * .30))
			a[1] = roots[1] + right * 4.0 + front * 1.0 + UP * (8.0 + .6 * sin(t * .30))
			to = (right * .55 - UP * .80 + front * .1).normalized()
		PUMP, KNEE_PUMP:
			var down := pow(.5 + .5 * sin(t * .27 - 1.2), 1.6)
			a[0] = roots[0] - right * 1.0 + front * lerpf(5.8, 4.2, down) + UP * lerpf(4.6, -5.0, down)
		STICK_UP:
			a[1] = roots[1] + right * 2.4 + front * 1.4 + UP * (8.8 + .7 * sin(t * .26))
			to = (UP * .93 + right * .30 - front * .1).normalized()
		HOP:
			a[0] = roots[0] - right * 3.6 + front * 2.0 + UP * 7.4
			a[1] = roots[1] + right * 3.6 + front * 2.4 + UP * 6.6
			to = (right * .55 - UP * .80 + front * .1).normalized()
		SHOW:
			# Here it is: the glove up for everybody to see.
			a[0] = roots[0] - right * 4.4 + front * 2.6 + UP * (7.2 + .3 * sin(t * .2))
			open = w
	for q in 2:
		palms[q] = palms[q].lerp(roots[q] + (a[q] - roots[q]).limit_length(ARM), w)
	if to.dot(axis) < -.95:
		to = (to + right * .1).normalized()
	# The way the blocker has the shaft. The stick may go round or up in his fingers, the blocker does not.
	var strapped := axis
	if g.habit in [CHOP, STICK_UP]:
		strapped = axis.slerp((right * .55 - UP * .80 + front * .1).normalized(), w * smoothstep(-.6, .2, to.dot(UP)))
	axis = raised(axis, to, right, front, w) if to.dot(UP) > .3 else axis.slerp(to, w).normalized()
	var twirls := g.habit in [TWIRL, CHOP, STICK_UP] and w > 0
	if g.hand_on > .01 and g.kind != WAIT or g.hand_on > .05:
		save(g, live, roots, palms, right, front, step)
	if g.kind == PASS:
		# Clears it: the glove comes to the shaft, back and through.
		var c := step - g.began
		var turned := lerpf(0.0, .95, smoothstep(0.0, 14.0, c)) - 1.75 * smoothstep(17.0, 25.0, c) + .8 * smoothstep(36.0, 50.0, c)
		axis = axis.rotated(UP, -turned)
		if c > 25:
			axis = (axis + UP * .55 * bell(c, 20, 44)).normalized()
		palms[1] += (front * 1.6 - right * 1.4) * bell(c, 0, 48)
		palms[0] = palms[0].lerp(palms[1] - axis * 5.4, bell(c, 0, 46, 7))
	for q in 2:
		palms[q] = roots[q] + (palms[q] - roots[q]).limit_length(ARM)
	axis = travel(g, roots, palms, axis, Basis(right, UP, right.cross(UP)), m.mirror, step)
	heel = palms[1] + axis * hold
	# Not under the ice.
	var under := .3 - (heel - FOOT).dot(UP)
	if under > 0:
		heel += UP * under
		axis = (heel - palms[1]).normalized()
		heel = palms[1] + axis * hold
	var outs := [-right, right]
	var arms := [Vector3.ZERO, Vector3.ZERO]
	for q in 2:
		arms[q] = (palms[q] - limbs(live, base, q, roots[q], bends[q], palms[q], outs[q], front)).normalized()
	# The glove: its pocket to the shooter, fingers up and out; the blocker: its board to the shooter.
	# Both are strapped to his hands. The fingers of the glove point up with a raised arm, out beside him with
	# one that hangs, never through each other: there the glove would turn right round.
	var arm: Vector3 = arms[0]
	var face := (front * (1.0 - .5 * open) + UP * (.18 + .6 * open)).normalized()
	var up := UP * (1.2 + .8 * arm.dot(UP)) + front * .8 * arm.dot(front) \
			- right * (.25 + .8 * maxf(-arm.dot(right), 0.0) + .3 * smoothstep(-.4, -.9, arm.dot(UP)))
	up = up.slide(face).normalized()
	var worn := [Basis(up.cross(face), up, face), Basis()]
	if not twirls:
		strapped = axis
	var board := (front + right * .22).slide(strapped)
	board = board.normalized() if board.length() > .2 else right.slide(strapped).normalized()
	worn[1] = Basis((-strapped).cross(board), -strapped, board)
	steady(g, worn, arms, Basis(right, UP, right.cross(UP)), m.mirror, step)
	live.put(base + 4 * 16, worn[0].x * .96, worn[0].y * .98, worn[0].z, palms[0], Vector3.ZERO, false)
	live.put(base + 5 * 16, worn[1].x * 1.02, worn[1].y * 1.02, worn[1].z, palms[1], Vector3.ZERO, false)
	var flat := front.slide(axis)
	flat = flat.normalized() if flat.length() > .25 else UP.slide(axis).normalized()
	live.put(base + 6 * 16, axis.cross(flat), axis * STICK / 18.18, flat, heel - axis * STICK, Vector3.ZERO, false)
	# On the ice the blade lies across before him; in the air it keeps its angle to the shaft.
	var lies := smoothstep(4.0, 1.4, (heel - FOOT).dot(UP))
	var along := (-right).slide(UP).normalized()
	if absf(axis.dot(along)) > .8:
		along = (along + front * .35 * signf(axis.dot(front) + .01)).normalized()
	var free := ((-right).slide(axis).normalized() * .82 + axis * .57).normalized()
	var toe := free.lerp(along, lies).normalized()
	var rise: Vector3 = live.rise_of(toe, axis)
	live.put(base + 7 * 16, rise, toe, rise.cross(toe), heel, Vector3.ZERO, false)

# The stick on its way up, out to his right: straight up before him it would turn the blocker over.
static func raised(from: Vector3, to: Vector3, right: Vector3, front: Vector3, w: float) -> Vector3:
	var side := (right * .9 + front * .3).normalized()
	return from.slerp(side, w).slerp(side.slerp(to, w), w).normalized()

# A hand has a way to go from one place to the next, a quick one in a save. It slows down before it is there.
const QUICK := 2.7              # rink units a step in a save...
const EASY := 1.3               # ...and otherwise
static func travel(g: State, roots: Array, palms: Array, axis: Vector3, body: Basis, flip: bool, step: float) -> Vector3:
	var own := body.inverse()
	var gone := step - g.hands_at
	var way := (own * axis).normalized()
	var known := g.hands_at >= 0 and gone >= 0 and gone <= 20 and flip == g.hands_flip
	# Fast right after the save, too: he goes on from it.
	var hurry := 1.0 if g.kind != WAIT else smoothstep(14.0, 2.0, step - g.ended)
	for q in 2:
		var to: Vector3 = own * (palms[q] - roots[q])
		if known:
			var off: Vector3 = to - g.held_at[q]
			var far := off.length()
			var most := lerpf(EASY, QUICK, hurry) * gone
			var go := minf(far * (1.0 - exp(-gone / lerpf(1.6, .9, hurry))), most)
			if far > .001:
				to = g.held_at[q] + off * (go / far)
				# Round before him, not through the shoulder.
				if to.length() < 3.6:
					to = (to + own * UP.cross(body.x) * -.01).normalized() * 3.6
			palms[q] = roots[q] + body * to
		g.held_at[q] = to
	if known:
		var angle: float = g.held_way.angle_to(way)
		var most := lerpf(.14, .34, hurry) * gone
		if g.habit in [TWIRL, CHOP, STICK_UP] and g.part > 0:
			most = .6 * gone
		if angle > most and angle < 3.1:
			way = g.held_way.slerp(way, most / angle).normalized()
	g.held_way = way
	return (body * way).normalized()

# A glove goes where its forearm takes it, and turns on it no faster than a wrist does.
static func steady(g: State, worn: Array, arms: Array, body: Basis, flip: bool, step: float) -> void:
	# As he himself is turned, so that he may turn as fast as he likes.
	var own := body.inverse()
	arms = [(own * arms[0]).normalized(), (own * arms[1]).normalized()]
	var gone := step - g.hands_at
	if g.hands_at >= 0 and gone >= 0 and gone <= 20 and flip == g.hands_flip:
		var most := (.16 if g.kind == WAIT else .5) * gone
		for q in 2:
			var was: Quaternion = Quaternion(g.arms[q], arms[q]) * (g.hands[q] as Basis).get_rotation_quaternion()
			var now: Quaternion = (own * worn[q]).orthonormalized().get_rotation_quaternion()
			var far := was.angle_to(now)
			if far > most:
				worn[q] = body * Basis(was.slerp(now, most / far).normalized())
	for q in 2:
		g.hands[q] = (own * worn[q]).orthonormalized()
		g.arms[q] = arms[q]
	g.hands_at = step
	g.hands_flip = flip

# The hand on the side of the puck goes there; from the front of him, not through him.
func save(g: State, live, roots: Array, palms: Array, right: Vector3, front: Vector3, step: float) -> void:
	var q := 1 if g.kind in [HIGH_R, WIDE_R, LEG_R, SIDE_R] else 0
	if g.kind == DIVE and g.body == LUNGE_R:
		q = 1
	var much: float = {HIGH_R: .85, HIGH_L: .95, LEG_R: .30, LEG_L: .45, WIDE_R: .25, WIDE_L: .30, SIDE_R: .4, SIDE_L: .7,
		DIVE: .4, GRAB: .75, COVER: .8}.get(g.kind, 0.0)
	if g.body in [HUG, HUG_FLY, STACK_R, STACK_L]:
		much *= .35
	if much <= 0:
		return
	var t := step - g.began
	var aim: Vector3 = g.hand + FOOT
	# At least an arm's thickness before his chest.
	var chest: Vector3 = (roots[0] + roots[1]) * .5
	var ahead := (aim - chest).dot(front)
	aim += front * maxf(0.0, 4.4 - ahead)
	var there: Vector3 = roots[q] + (aim - roots[q]).limit_length(ARM)
	var w := much * g.hand_on * smoothstep(0.0, 5.0, t)
	if g.kind == HIGH_L and t > 17 and g.body in [CATCH, CATCH_FLY]:
		# He has it: a flourish with the glove, or in to the chest with it.
		var after := smoothstep(17.0, 27.0, t)
		var show: Vector3 = roots[0] - right * 5.4 + front * 3.4 + UP * 6.4 if (g.look + int(g.began)) & 1 else chest + front * 6.0 - UP * 3.4 - right * 1.0
		there = there.lerp(show, after)
		w = lerpf(w, .9, after)
	palms[q] = palms[q].lerp(there, w)

func limbs(live, base: int, q: int, shoulder: Vector3, bend: Vector3, palm: Vector3, out: Vector3, front: Vector3) -> Vector3:
	var line := palm - shoulder
	var far := maxf(line.length(), .5)
	var long := maxf(4.9, far * .505)
	var dir := line / far
	var pole := (bend - shoulder) + (out - UP * .4 - front * .3) * .8
	pole -= dir * dir.dot(pole)
	if pole.length() < .2:
		pole = (out - UP * .5).slide(dir)
	var elbow := shoulder + line * .5 + pole.normalized() * sqrt(maxf(0.0, long * long - far * far * .25))
	var face := out + front * .5
	live.limb(base + q * 16, shoulder, elbow, 4.7 if q == 0 else 4.52, face)
	live.limb(base + (2 + q) * 16, elbow, palm, 4.69 if q == 0 else 4.52, face)
	return elbow
