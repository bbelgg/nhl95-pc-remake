class_name Injury
extends RefCounted
## The league's persistent multi-game injuries: the injury reason list, the
## game-duration distribution, the per-fixture recovery distribution and the
## display helpers. Pure and headless-testable: every function is static and
## deterministic given a RandomNumberGenerator (the league store and the
## fixture finalisation live in sim/League.gd, which owns the lifecycle).
##
## This is deliberately separate from the real-time match injury (PuckLogic's
## knock_down / injure_player): that models an injury inside one game (out for
## the rest of the period or the game). After the final whistle the league
## assesses every such announcement separately, using the announced severity:
## a period injury usually has no multi-game effect while a game injury often
## does (see PERIOD_ASSESS / GAME_ASSESS).

## anatomically plausible reasons, with the side where it applies. Chosen
## independently of the duration, so a concussion and a bruised rib share the
## same duration distribution.
const REASONS := [
	"left ankle sprain", "right ankle sprain", "left knee sprain", "right knee sprain",
	"left groin strain", "right groin strain", "charley horse",
	"left shoulder separation", "right shoulder separation", "sore shoulder",
	"left wrist sprain", "right wrist sprain", "broken finger",
	"bruised ribs", "sore back", "neck strain", "hip pointer",
	"concussion", "mild concussion", "cut above the eye", "broken nose",
]

## the post-game assessment of an in-game injury, conditional on the severity
## actually announced on the ice (PuckLogic.injure_player / InfoPanel):
##
##   out for the period: 90% no multi-game absence, 9% 1-3 games, 1% 4-8
##   out for the game:   30% none, 30% 1-3, 30% 4-8, 5% 9-15, 4% 16-30,
##                       1% 31-100
##
## Weights are per-mille and must sum to 1000; `lo == 0` means no active
## multi-game injury (the player is available for the next game). A selected
## bucket is uniform over [lo, hi]. These replace the old unconditional
## duration distribution: the announcement severity now decides the odds.
const PERIOD_ASSESS := [
	{"p": 900, "lo": 0, "hi": 0},
	{"p": 90, "lo": 1, "hi": 3},
	{"p": 10, "lo": 4, "hi": 8},
]
const GAME_ASSESS := [
	{"p": 300, "lo": 0, "hi": 0},
	{"p": 300, "lo": 1, "hi": 3},
	{"p": 300, "lo": 4, "hi": 8},
	{"p": 50, "lo": 9, "hi": 15},
	{"p": 40, "lo": 16, "hi": 30},
	{"p": 10, "lo": 31, "hi": 100},
]
const DURATION_MIN := 1
const DURATION_MAX := 100

## the recovery distribution weights (per-mille) for a remaining estimate n >= 5:
## 80% -1, 10% a pair of { -2, 0 }, 10% a pair of { -3, +1 }. The paired
## outcomes are an even coin flip, so P(-2)=P(0)=5% and P(-3)=P(+1)=5%.
const RECOVER_STABLE := 800
const RECOVER_PAIR_A := 100     # { -2, 0 }
const RECOVER_PAIR_B := 100     # { -3, +1 }
## below this the recovery clamps at a minimum of 1 until the injury resolves
const RECOVER_CLAMP_BELOW := 5

## a uniform draw in [0, n) from `rng`, or the global RNG (randi) when null
static func _r(rng: RandomNumberGenerator, n: int) -> int:
	if n <= 0:
		return 0
	if rng != null:
		return rng.randi_range(0, n - 1)
	return randi() % n

## an anatomically plausible injury reason
static func pick_reason(rng: RandomNumberGenerator = null) -> String:
	return str(REASONS[_r(rng, REASONS.size())])

## the stored duration for a 0..999 assessment roll and a 0..99 inner roll:
## 0 means no active multi-game injury, otherwise a uniform integer in the
## selected bucket. Pure: every probability boundary is exactly testable.
static func duration_for_roll(for_game: bool, roll: int, inner: int = 0) -> int:
	var buckets: Array = GAME_ASSESS if for_game else PERIOD_ASSESS
	var r := clampi(roll, 0, 999)
	var acc := 0
	for b: Dictionary in buckets:
		acc += int(b["p"])
		if r < acc:
			var lo := int(b["lo"])
			var hi := int(b["hi"])
			if hi <= 0 or lo <= 0:
				return 0
			return clampi(lo + (absi(inner) % (hi - lo + 1)), DURATION_MIN, DURATION_MAX)
	return 0

## the post-game assessment of an injury announced with `for_game` on the ice.
## Returns the stored duration (0 = no multi-game injury). Deterministic given
## `rng`; the two draws are the bucket roll and the uniform draw in the bucket.
static func assess(for_game: bool, rng: RandomNumberGenerator = null) -> int:
	return duration_for_roll(for_game, _r(rng, 1000), _r(rng, 100))

## the delta of one recovery step for n >= RECOVER_CLAMP_BELOW
static func _recovery_delta(rng: RandomNumberGenerator) -> int:
	var roll := _r(rng, 1000)
	if roll < RECOVER_STABLE:
		return -1
	if roll < RECOVER_STABLE + RECOVER_PAIR_A:
		return -2 if _r(rng, 2) == 0 else 0
	return -3 if _r(rng, 2) == 0 else 1

## one fixture's recovery step for a remaining estimate. For n >= 5 the
## requested distribution applies and the estimate never resolves in one step
## (2..6). At n == 1 the injury resolves (0). For 2..4 the estimate clamps at a
## minimum of 1 (it may sit at 1 and resolve on the next fixture), so it never
## goes negative and never heals past zero. Returns the new remaining estimate.
static func recovery_step(remaining: int, rng: RandomNumberGenerator = null) -> int:
	if remaining <= 0:
		return 0
	if remaining == 1:
		return 0
	var d := _recovery_delta(rng)
	if remaining >= RECOVER_CLAMP_BELOW:
		return remaining + d
	return maxi(1, remaining + d)

## the displayed recovery range of a remaining estimate: +/- two games around
## the estimate, clamped to at least one (7 -> [5, 9], 14 -> [12, 16],
## 1 -> [1, 3]).
static func recovery_range(remaining: int) -> Array:
	return [maxi(1, remaining - 2), remaining + 2]

## the displayed estimate range of an injury, selected from its INITIAL stored
## duration (never from the changing remaining counter): 1 -> 1-3, 2 -> 1-4,
## 3 -> 1-5, 4-8 -> 4-8, 9-15 -> 9-15, 16-30 -> 16-30, 31-100 -> 31-100.
## The initial value is the persistent classification; the recovery tick only
## moves `remaining`, so the wording stays stable for the whole absence.
static func display_range(initial: int) -> Array:
	var n := maxi(1, initial)
	if n <= 1:
		return [1, 3]
	if n == 2:
		return [1, 4]
	if n == 3:
		return [1, 5]
	if n <= 8:
		return [4, 8]
	if n <= 15:
		return [9, 15]
	if n <= 30:
		return [16, 30]
	return [31, 100]

## the faithful injury-proneness threshold for a real-time trigger value (the
## contact strength of a knocked-down carrier, or the puck-hit constant 0x15):
## the roll `random(n) <= threshold` injures. Level 3 is the unchanged Original
## baseline (`threshold == value`); level 2 is exactly half of it (Very Low);
## levels 1/4/5 are the old quarter/double/extreme levels, retained for legacy
## decoding and pure tests but no longer exposed by the settings UI. Level 0
## (disabled) returns -1 (the caller skips the roll).
static func proneness_threshold(level: int, value: int, n: int) -> int:
	match level:
		0:
			return -1
		1:
			return value / 4
		2:
			return value / 2
		4:
			return mini(value * 2, n * 3 / 4 - 1)
		5:
			return n * 3 / 4
	return value

## Historical diagnostic override, deliberately OFF for production: it forced
## game-ending severity on the old Extreme level. The seven-mode redesign no
## longer exposes an Extreme level, so normal play only uses the established
## severity roll in PuckLogic.injure_player. The constants remain isolated for
## the old deterministic test (which skips when the flag is false); never turn
## this on in a shipped build.
const DEBUG_GAME_INJURY_EXTREME := false
const DEBUG_GAME_INJURY_PERCENT := 60

## The varied modes' event probability: 5/10/20/75% at full hit strength, about
## 50% of that for a soft hit, with a bounded linear step between. `strength`
## is the existing injury trigger (`victim.speed` for a body check, 0x14 for a
## puck hit), clamped to 0..0x40. 0x18 and below is soft, 0x30 and above is
## strong; the result is a whole percentage in 0..100 and never excludes a soft
## knock-down (it only lowers the chance).
const VARIED_SOFT := 0x18
const VARIED_STRONG := 0x30
static func varied_percent(mode: int, strength: int) -> int:
	var base := 0
	match mode:
		3:
			base = 5
		4:
			base = 10
		5:
			base = 20
		6:
			base = 75
		_:
			return 0
	var s := clampi(strength, 0, 0x40)
	if s <= VARIED_SOFT:
		return maxi(1, base / 2)
	if s >= VARIED_STRONG:
		return base
	return maxi(1, base / 2 + base * (s - VARIED_SOFT) / (2 * (VARIED_STRONG - VARIED_SOFT)))

## the deferred-injury timing draw: 10% of events let the player visibly start
## to get up before the lying animation takes over (roll 0..9), 90% replace
## the get-up transition before its first frame (roll 10..99). The early branch
## resolves at the last lying frame, so the get-up frame is never drawn.
static func injury_timing_late(roll: int) -> bool:
	return roll >= 0 and roll < 10

## the temporary override's pure mapping: a 0..99 roll is game-ending when it
## is below the configured percentage, and only at Extreme (level >= 5).
static func debug_game_injury(level: int, roll: int) -> bool:
	return DEBUG_GAME_INJURY_EXTREME and level >= 5 and roll >= 0 \
		and roll < DEBUG_GAME_INJURY_PERCENT
