extends RefCounted
## Only the current displayed footprint may supply art. No forward prediction.
const Dive = preload("res://view/hd/HdDive.gd")
var ROOT := HdAssets.root + "/baked/"
const GAP := 4   # steps between two pictures of one motion; offline it is always one
var samples: Dictionary = {}
var previous: Dictionary = {}
var keeper_ready := false
var dive_ready := false

# The first three frames in each heading are the stance and two high
# saves. The low saves are pairs in a separate part of the catalogue.
func _keeper_count(f: int) -> int:
	if f>=406 and f<430:
		return 29 if (f-406)%3==0 else 9
	if f>=470 and f<486:
		return 9
	return 1 if f>=538 and f<554 else 0

func _cover_count(f: int) -> int:
	if f==994 or f==997:
		return 1
	if f==995 or f==998:
		return 14
	if f==996 or f==999:
		return 5
	if f>=1000 and f<1012:
		return 14 if f%2==0 else 5
	return 0

func _cover_phase(f: int, last: Array, cursor: int, hold: int) -> int:
	var count := _cover_count(f)
	if count==1:
		return 0
	if last.is_empty() or last[1]!=f:
		if count==5:
			return clampi(90-hold,0,4) if last.is_empty() else 0
		# The same frame ID is used going down and coming back up.
		if not last.is_empty():
			return 7 if last[1]==f+1 else 0
		return 7 if cursor>=6 else 0
	var prior: int = last[6]
	return mini(prior+1,4 if count==5 else (6 if prior<7 else 13))

func _keeper_phase(f: int, last: Array, hold: int) -> int:
	var count := _keeper_count(f)
	if count==9:
		# Use elapsed steps on a mid-save camera switch. The displayed
		# frame can outlive the cursor, so never rewind on a hold reset.
		if last.is_empty():
			return clampi(32-hold,0,8) if hold>=0 else 8
		if last[1]!=f:
			return 0
		return mini(8,last[6]+1)
	if count!=29 or last.is_empty():
		return 0
	var prior: int = last[6]
	var before: int = last[1]
	if dive_ready:
		var rise := Dive.recovery(f,before,prior,samples[f].has(64))
		if rise>=0:
			return rise
	if before==f:
		if prior>=29:
			return prior+1 if prior!=32 and prior!=36 else 0
		return prior+1 if prior%7!=0 else 0
	if _keeper_count(before)==29 and samples[f].has(29):
		# Reverse from the angle actually reached on a one-step twitch.
		var change := ((f-before)/3+8)%8
		if change==1 or change==7:
			var first := 29 if change==1 else 33
			if prior>=29 and (prior<33)!=(first<33):
				var offset := 4-(prior-29)%4
				return first+offset if offset<4 else 0
			return first
	var low := 470+2*((f-406)/3)
	var side := [f+1,f+2,low,low+1].find(before)
	if side<0:
		return 0
	# Recover only from the actual extension if a save was interrupted.
	var start := [6,5,4,2,0,0,0,0,0]
	return 1+side*7+int(start[clampi(prior,0,8)])


func load_bank(kits: Array, banks: Array, patches: Array) -> bool:
	if not _load_pages("motion", kits, banks, patches):
		return false
	# Release poses are optional and have their own checked generation.
	# An incomplete set falls back to the primary pose on the same tick.
	if FileAccess.file_exists(ROOT+"release.json"):
		var saved := samples.duplicate()
		if not _load_pages("release",kits,banks,patches):
			samples = saved
	# Replace the older 409/472 pair only after every phase has loaded.
	for bank in ["celebrate","keeper","cover","set_turn","dive","dive_return","dive_side"]:
		if not FileAccess.file_exists(ROOT+bank+".json"):
			continue
		var original := samples
		samples = {}
		if _load_pages(bank,kits,banks,patches):
			if bank in ["set_turn","dive","dive_return","dive_side"]:
				if keeper_ready and (bank not in ["dive_return","dive_side"] or dive_ready):
					for frame in samples:
						if original.has(frame):
							original[frame].merge(samples[frame])
						else:
							original[frame] = samples[frame]
					if bank=="dive":
						dive_ready = true
			else:
				original.merge(samples,true)
			if bank=="keeper":
				keeper_ready = true
		samples = original
	return true

func _load_pages(_bank: String, _kits: Array, _banks: Array, _patches: Array) -> bool:
	return false

func choose(e: Entity, team: int, step: int, carrying := false) -> Array:
	if team < 0 or team > 1:
		return []
	var f := e.frame
	var last: Array = previous.get(e.slot,[])
	if not last.is_empty() and last[0] == step and last[1] == f and last[2] == e.roster_idx and last[3] == e.anim and last[4] == e.anim_hold:
		return last[5]
	# An online match can correct the step it shows: go on from the picture before that.
	if not last.is_empty() and last[0] >= step:
		last = last[11]
	# It can also take a few steps between two pictures.
	var gap: int = step-last[0] if not last.is_empty() else 0
	var continuous: bool = gap >= 1 and gap <= GAP and last[2] == e.roster_idx and abs(e.xi-last[7])+abs(e.yi-last[8]) < 12*gap
	var tick := 0
	if f>=200 and f<216 and f%2 and e.anim==0x769:
		tick = clampi(absi(e.anim_hold-8)-3,0,5) if e.anim_pos==2 else 5
	elif f>=184 and f<216 and f%2==0 and e.anim in [0x731,0x769]:
		# The same low key starts and ends the salute. The cursor advances
		# one tick before the visible frame, so finish the rise on that tick.
		var duration := 8 if f>=200 else 12
		if e.anim_pos==0:
			# A restarted salute has hold -1 until its first duration is
			# loaded. Stay low there instead of flashing the raised pose.
			tick = 0 if e.anim_hold < 0 else clampi((duration-e.anim_hold)*6/duration,0,5)
		elif e.anim_pos==2:
			tick = 5
		else:
			tick = clampi(e.anim_hold*6/(8 if f>=200 else 5),0,5)
	elif f>=96 and f<144:
		# Follow the displayed cursor, including early releases that skip a key.
		# A possession change takes the exact contact immediately. Do not
		# continue a sweep across a mirror, roster or action change.
		if continuous and last[3]==e.anim and last[9]==carrying and last[10]==(e.flags4 & Entity.F4_MIRROR):
			var before: int = last[1]
			var jump := absi(before-f)
			if before==f:
				var prior: int = last[6]
				if prior in [1,2,3,4,7,8] and e.frame_wait>=2:
					tick = prior+2
			elif before>=96 and before<144 and (before-96)/6==(f-96)/6 and e.frame_wait==4:
				if jump==1 or jump==2:
					tick = (1 if before<f else 2) + (6 if jump==2 else 0)
	elif dive_ready and f>=430 and Dive.count(f)>0:
		if f>=974 and f<978 and e.line_slot!=0:
			return []
		var same_side: bool = continuous and last[10]==(e.flags4 & Entity.F4_MIRROR)
		tick = Dive.phase(e,last if same_side else [],samples[f].size())
	elif f>=994 and f<1012 and samples.has(f):
		tick = _cover_phase(f,last if continuous else [],e.anim_pos,e.anim_hold)
	elif keeper_ready and _keeper_count(f)>0:
		var matching: bool = continuous and last[10]==(e.flags4 & Entity.F4_MIRROR)
		tick = _keeper_phase(f,last if matching else [],e.anim_hold)
	elif f == 409:
		# Only recover from the matching save. A normal stance starts upright.
		tick = 5
		if continuous and last[1] == 472:
			tick = 0
		elif continuous and last[1] == 409:
			tick = mini(5,last[6]+gap)
	elif f == 472:
		tick = clampi(32-e.anim_hold,0,5) if e.anim_hold >= 0 else 5
	elif f in [91,92,93]:
		# The same footprint is held on the way out of a turn. When the
		# cursor has already switched to skating, keep the neutral edge
		# or the last compatible lean until the new footprint is legal.
		if e.anim in [Anim.SKATE,Anim.SKATE_CARRIER]:
			tick = last[6] if continuous and last[1] == f else 0
		else:
			tick = clampi(8-e.anim_hold,0,8) if e.anim_hold >= 0 else 0
			if continuous and last[1] == f:
				tick = mini(8,last[6]+gap)
	elif f >= 0 and f < 80 and f%5 != 0:
		if e.anim == (Anim.SKATE_CARRIER if f < 40 else Anim.SKATE) and e.anim_hold >= 0:
			tick = clampi(9-e.anim_hold,0,10) if e.anim_pos == (f%5-1)*2 else 10
		elif continuous and last[1] == f:
			tick = last[6]
	var result := lookup(f,tick,team)
	previous[e.slot] = [step,f,e.roster_idx,e.anim,e.anim_hold,result,tick,e.xi,e.yi,carrying,e.flags4 & Entity.F4_MIRROR,last.slice(0,11)]
	return result

func lookup(frame: int, tick: int, team: int) -> Array:
	if not samples.has(frame) or not samples[frame].has(0):
		return []
	var phases: Dictionary = samples[frame]
	# Only the reduced off-puck bank intentionally omits phases.
	if frame >= 40 and frame < 80 and (frame < 61 or frame > 64):
		tick = [0,0,2,2,4,4,7,7,7,9,9][tick]
	return phases.get(tick,phases[0])[team]
