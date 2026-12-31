extends RefCounted
## Pure display cursor for goalie animations. No input, prediction or simulation writes.

static func count(f: int) -> int:
	if f>=406 and f<430 and (f-406)%3==0:
		return 27
	if f>=430 and f<446:
		return 13 if f%2==0 else 7
	if (f>=446 and f<470) or (f>=1012 and f<1028):
		return 8 if f%2==0 else 4
	if f>=518 and f<534:
		return 18 if f%2==0 else 4
	if (f>=1028 and f<1072) or (f>=974 and f<978):
		# The final two blocker-side runs wrap from 1071 back to 974.
		var index := f+98 if f<978 else f
		return 4 if (index-1028)%3==2 else 5
	return 0


static func shared(f: int) -> bool:
	return f in [448,449,454,455,460,461,466,467]


static func valid(f: int, tick: int, key: int) -> bool:
	var start := 37 if f<430 else 0
	if tick<start or tick>=start+count(f):
		return false
	return key==(f if tick==0 else 60000+80*f+tick)


static func complete(samples: Dictionary) -> bool:
	for f in range(406,1072):
		if samples.get(f,{}).size()!=count(f):
			return false
	return true


static func recovery(f: int, before: int, prior: int, with_stick: bool) -> int:
	if prior>=89 and before==f:
		return prior+1 if prior<92 else 0
	if prior==73 and ((before==421 and f==424) or (before==424 and f==421)):
		return 89
	if f==before or (before>=406 and before<430 and (before-406)%3==0 and prior>=37):
		if prior>=64:
			var route := (prior-64)/5
			if (prior-64)%5<4:
				return prior+1
			# The remaining four poses are shared once the stick is back.
			return 42+9*(route if route<3 else route-3)
		if prior<37:
			return -1
		return prior+1 if (prior-37)%9<8 else 0
	var d := (f-406)/3
	var diagonal: int = [0,1,1,2,3,4,4,5][d]
	var right := 1054+3*d
	if right>=1072:
		right-=98
	if before==right or before==447+2*diagonal:
		return (64 if before==right else 79) if with_stick else 37
	if before==1030+3*d or before==459+2*diagonal:
		return (69 if before==1030+3*d else 84) if with_stick else 46
	if before==1013+2*d:
		return 74 if with_stick else 55
	return -1


static func phase(e: Entity, last: Array, steps: int) -> int:
	var f := e.frame
	var prior := int(last[6]) if last else 0
	var before := int(last[1]) if last else -1
	if shared(f) and steps==2*count(f):
		var length := count(f)
		var heading := (e.heading>>16)&7
		if e.flags4 & Entity.F4_MIRROR:
			heading = (8-heading)&7
		# Latch the entry angle while the save is held.
		if before==f:
			return mini(prior+1,length-1 if prior<length else steps-1)
		var side := prior>=8 if before==f-1 and f%2 else heading in [2,6]
		var start := length if side else 0
		if before<0 and e.anim_hold>=0:
			start+=clampi((32 if f%2 else 8)-e.anim_hold,0,length-1)
		return start
	var repeat_at := 0
	if f%2==0:
		if f>=430 and f<446:
			repeat_at = 6
		elif f>=518 and f<534:
			repeat_at = 9
	if repeat_at:
		# Entry and return share one sprite. The direction is known only
		# after the middle frame has actually been displayed.
		if before==f:
			return mini(prior+1,repeat_at-1 if prior<repeat_at else steps-1)
		if before==f+1 or (before<0 and e.anim_pos>=4):
			return repeat_at
		return 0
	if before==f:
		return mini(prior+1,count(f)-1)
	if before<0 and e.anim_hold>=0:
		# Rejoin a held save when switching graphics or cameras.
		var duration := 4
		if f<446:
			duration = 8
		elif f<470:
			duration = 8 if f%2==0 else 32
		elif f<534:
			duration = 48
		elif f>=1012 and f<1028:
			duration = 8 if f%2==0 else 20
		elif count(f)==4:
			duration = 20
		return clampi(duration-e.anim_hold,0,count(f)-1)
	return 0
