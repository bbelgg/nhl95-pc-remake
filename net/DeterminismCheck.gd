class_name DeterminismCheck
## A scripted match for checking that the simulation is a pure function of its inputs: two
## scripted players (a new direction and buttons every few steps, from fixed seeds) play
## from the start of a match, and the state's digest is taken every CHECK_EVERY steps.
## Online play needs the same digests on every machine: tests/suites/NetTests.gd compares
## runs in one process, and a web build opened with ?selftest prints them (docs/WEB.md)
## to compare with a desktop run (NHL_SELFTEST=1). rebounds() (?selftest=rebounds,
## NHL_SELFTEST=rebounds) does the same with the dangerous goalie rebounds, which aim with
## floating point numbers.

const CHECK_EVERY := 60

class Pad:
	var rng := RandomNumberGenerator.new()
	var c := 8
	var hold := 0
	var prev := 0
	func _init(seed_value: int) -> void:
		rng.seed = seed_value
	## [control byte, newly pressed buttons]
	func next() -> Array:
		if hold <= 0:
			hold = rng.randi_range(4, 30)
			c = rng.randi_range(0, 8)
			if rng.randf() < 0.25:
				c |= [0x10, 0x20, 0x40][rng.randi_range(0, 2)]
		hold -= 1
		var buttons := c & 0xF0
		var pressed := buttons & ~prev
		prev = buttons
		return [c, pressed]

## the digests after every CHECK_EVERY steps; flip_at changes player 1's direction once
static func run(steps: int, flip_at: int = -1, period_seconds: int = 0, dump_at: int = -1, with_sim: Sim = null) -> PackedInt64Array:
	var sim := with_sim if with_sim != null else Sim.new()
	if period_seconds > 0:
		sim.set_period_length(period_seconds)
	var pads := [Pad.new(11), Pad.new(22)]
	var out := PackedInt64Array()
	for i in steps:
		var a: Array = pads[0].next()
		var b: Array = pads[1].next()
		if i == flip_at:
			a = [(a[0] & 0xF0) | ((a[0] & 0x0F) + 1) % 9, a[1]]
		sim.step(a[0], b[0], a[1], b[1])
		if i + 1 == dump_at:
			print("selftest dump after step %d:\n%s" % [dump_at, "\n".join(SimDigest.dump(sim))])
		if (i + 1) % CHECK_EVERY == 0:
			out.append(SimDigest.of(sim))
	return out

## the settings of the rebounds check, as a room's choices: a dangerous rebound on nearly every
## save, half to the corners and half into the rink (the two that aim with an angle)
const REBOUND_CHOICE := {"goalie_rebounds": 1, "rebound_pcts": [100, 100, 100, 100, 100, 0, 50, 50],
	"goalie_envelope": 32, "goalie_envelope_depth": 8, "speed": 2, "shot_power": 2, "pass_speed": 1}
const REBOUND_STEPS := 36000           # ten minutes of play

## counts the dangerous rebounds of the match it is
class CountingSim extends Sim:
	var _protected := PackedInt32Array()      # per entity: its rebound_protect_timer a step ago
	func step(c1: int, c2: int, p1: int, p2: int) -> void:
		super(c1, c2, p1, p2)
		_protected.resize(entities.size())
		for i in entities.size():
			var now: int = entities[i].rebound_protect_timer
			if now > _protected[i]:
				DeterminismCheck.dangerous += 1
			_protected[i] = now

static var dangerous := 0              # the dangerous rebounds CountingSims have played

## the lines of the rebounds check: a scripted match with REBOUND_CHOICE, and the directions
## of many rebounds computed on their own. The MatchSettings of before are put back
static func rebounds(steps: int = REBOUND_STEPS) -> PackedStringArray:
	var saved := OnlineMatch.save_statics()
	var cfg := OnlineMatch.config(REBOUND_CHOICE)
	MatchSettings.goalie_rebounds = cfg.goalie_rebounds
	MatchSettings.speed = cfg.speed
	MatchSettings.shot_power = cfg.shot_power
	MatchSettings.pass_speed = cfg.pass_speed
	OnlineMatch.apply_statics(cfg)
	var sim := CountingSim.new()
	sim.goalie_envelope_lateral = cfg.goalie_envelope
	sim.goalie_envelope_depth = cfg.goalie_envelope_depth
	var rng := PuckLogic.rng
	PuckLogic.rng = RandomNumberGenerator.new()
	PuckLogic.rng.seed = 95
	dangerous = 0
	var digests := run(steps, -1, 0, -1, sim)
	PuckLogic.rng = rng
	OnlineMatch.restore_statics(saved)
	return PackedStringArray(["selftest rebounds: %d dangerous rebounds, %s" % [dangerous, summary(digests)],
		"selftest rebound directions: %s" % directions()])

## a digest of the exact directions (all 64 bits) of rebounds from everywhere on the ice
static func directions() -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1995
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var n := 0
	for dx in range(-352, 353, 16):
		for dy in range(-512, 513, 16):
			for i in 4:
				var offset := -45.0 + rng.randf() * 90.0
				ctx.update(PuckLogic.rotated_direction(dx, dy, offset).to_byte_array())
				n += 1
	return "%d, digest %s" % [n, ctx.finish().hex_encode().substr(0, 16)]

## one line for logs: the step count and a digest of all the digests
static func summary(digests: PackedInt64Array) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(digests.to_byte_array())
	var all := ctx.finish().hex_encode().substr(0, 16)
	var last := PackedInt64Array([digests[-1]]).to_byte_array().hex_encode() if digests.size() > 0 else ""
	return "selftest %d steps: last %s all %s" % [digests.size() * CHECK_EVERY, last, all]

## the digests as one hex string (compare two machines' lines to find the first difference)
static func hex(digests: PackedInt64Array) -> String:
	return digests.to_byte_array().hex_encode()
