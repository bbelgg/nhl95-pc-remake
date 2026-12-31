class_name SpeechClock
extends RefCounted
## The announcer's busy time in an online match. Offline, the sound layer (view/Announcer.gd)
## sets Sim.speech_busy while a sentence plays, which holds stoppages; that depends on the
## sound device and the machine's timing, so online every machine counts it in steps instead,
## with the timing of speech_timer: each clip but the last overlaps the next by TRIM ticks
## (100 Hz), and the announcer stays busy TRIM ticks after the last one. The sentences go on
## to the sound layer in `heard`.

const TRIM := 0x1a

var clip_ticks: Callable           # clip name -> length in 1/100 s, or -1 when the bank lacks it
var left := 0                      # steps the announcer stays busy
var heard: Array = []              # sentences for the sound layer (it takes them)

func _init(ticks: Callable) -> void:
	clip_ticks = ticks

## after a match step: a new sentence interrupts the running one (speech_reset)
func step(sim: Sim) -> void:
	if not sim.announcer_queue.is_empty():
		var sentence: PackedStringArray = sim.announcer_queue[sim.announcer_queue.size() - 1]
		sim.announcer_queue.clear()
		heard.append(sentence)
		var total := TRIM
		for name in sentence:
			var t: int = clip_ticks.call(name)
			if t >= 0:
				total += maxi(t - TRIM, 1)
		left = (total * 60 + 99) / 100
	elif left > 0:
		left -= 1
	sim.speech_busy = left > 0
