class_name PerfLog
extends Node
## Prints frame timing every 5 s: frames per second and the average and worst milliseconds
## spent in _process and _physics_process (Godot's own monitors). On in web builds opened
## with ?perf in the address, or with NHL_PERF_LOG=1, for measuring how the port keeps up.

const WINDOW_MS := 5000

var _start := 0
var _frames := 0
var _proc_sum := 0.0
var _proc_max := 0.0
var _phys_sum := 0.0
var _phys_max := 0.0

static func wanted() -> bool:
	return switch_on("NHL_PERF_LOG", "perf")

## a developer switch: the environment variable set to 1, or on the web the word in the
## address's query (?perf, ?selftest)
static func switch_on(env: String, query_word: String) -> bool:
	if OS.get_environment(env) == "1":
		return true
	if OS.has_feature("web"):
		var location = JavaScriptBridge.get_interface("location")   # no eval: the site's CSP forbids it
		return location != null and query_word in str(location.search).trim_prefix("?").split("&")
	return false

func _ready() -> void:
	process_priority = 1000      # after the match and the music: the monitors hold this frame's times
	_start = Time.get_ticks_msec()

func _process(_delta: float) -> void:
	var proc := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var phys := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	_frames += 1
	_proc_sum += proc
	_proc_max = maxf(_proc_max, proc)
	_phys_sum += phys
	_phys_max = maxf(_phys_max, phys)
	var now := Time.get_ticks_msec()
	if now - _start >= WINDOW_MS:
		var secs := (now - _start) / 1000.0
		print("PERF fps=%.1f process avg=%.2f max=%.2f ms physics avg=%.2f max=%.2f ms music %.1f %% of the time" % [
			_frames / secs, _proc_sum / _frames, _proc_max, _phys_sum / _frames, _phys_max, MusicPlayer.render_usec / 10.0 / (now - _start)])
		MusicPlayer.render_usec = 0
		_start = now
		_frames = 0
		_proc_sum = 0.0
		_proc_max = 0.0
		_phys_sum = 0.0
		_phys_max = 0.0
