extends RefCounted
## Draw in 5x artwork coordinates, using the existing clock, penalty queue and line prompts.
## The score and the clock come first. Lines and penalties sit at the outer ends.
const GOLD := Color("ffdb43")
const WHITE := Color("f4f7fc")
const BLACK := Color("0d121c")
const DIM := Color("9fb0ca")
const RED := Color("f33a32")
const LABELS := ["1", "2", "3", "4", "PP1", "PP2", "PK1", "PK2"]
const NAMES := ["LINE 1", "LINE 2", "LINE 3", "LINE 4", "POWER PLAY 1", "POWER PLAY 2", "PENALTY KILL 1", "PENALTY KILL 2"]
const PERIODS := ["1ST PERIOD", "2ND PERIOD", "3RD PERIOD"]

const Kit := preload("res://view/hd/kit.gd")
static var page: Texture2D         # the rounded shapes
static var accents := {}           # kit name and jersey -> color
static var warm := false

static func caption(c: Node2D, x: float, y: float, width: float, text: String, size: int, color := WHITE, align := HORIZONTAL_ALIGNMENT_CENTER, bold := 0) -> void:
	if bold > 0:
		c.draw_string_outline(ThemeDB.fallback_font, Vector2(x, y), text, align, width, size, bold, color)
	c.draw_string(ThemeDB.fallback_font, Vector2(x, y), text, align, width, size, color)

## Two round shapes on one small page: a corner of a panel with its edge, and a white
## disc to tint. Both are larger than on the screen, with the soft rim built in,
## because the scoreboard is drawn without filtering.
const ROUND := 40

static func shapes() -> void:
	var image := Image.create_empty(ROUND * 4, ROUND * 2, false, Image.FORMAT_RGBA8)
	for y in ROUND * 2:
		for x in ROUND * 2:
			var r := Vector2(x + .5 - ROUND, y + .5 - ROUND).length()
			var color := Color("3b4d70").lerp(Color("1b2740"), clampf(ROUND - 5 - r, 0, 1))
			color.a = clampf((ROUND - r) / 1.5, 0, 1)
			image.set_pixel(x, y, color)
			image.set_pixel(x + ROUND * 2, y, Color(1, 1, 1, clampf((ROUND - r) / 6.0, 0, 1)))
	page = ImageTexture.create_from_image(image)

static func panel(c: Node2D, rect: Rect2) -> void:
	if page == null:
		shapes()
	const R := 20.0
	var at := rect.position
	var to := rect.end
	var w := rect.size.x - 2 * R
	var h := rect.size.y - 2 * R
	# The four corners, then the edges from the middle lines of the shape.
	c.draw_texture_rect_region(page, Rect2(at.x, at.y, R, R), Rect2(0, 0, ROUND, ROUND))
	c.draw_texture_rect_region(page, Rect2(to.x - R, at.y, R, R), Rect2(ROUND, 0, ROUND, ROUND))
	c.draw_texture_rect_region(page, Rect2(at.x, to.y - R, R, R), Rect2(0, ROUND, ROUND, ROUND))
	c.draw_texture_rect_region(page, Rect2(to.x - R, to.y - R, R, R), Rect2(ROUND, ROUND, ROUND, ROUND))
	c.draw_texture_rect_region(page, Rect2(at.x + R, at.y, w, R), Rect2(ROUND, 0, .5, ROUND))
	c.draw_texture_rect_region(page, Rect2(at.x + R, to.y - R, w, R), Rect2(ROUND, ROUND, .5, ROUND))
	c.draw_texture_rect_region(page, Rect2(at.x, at.y + R, R, h), Rect2(0, ROUND, ROUND, .5))
	c.draw_texture_rect_region(page, Rect2(to.x - R, at.y + R, R, h), Rect2(ROUND, ROUND, ROUND, .5))
	c.draw_texture_rect_region(page, Rect2(at.x + R, at.y + R, w, h), Rect2(ROUND, ROUND, .5, .5))

static func bar(c: Node2D, rect: Rect2, color: Color) -> void:
	var r := rect.size.y * .5
	var y := rect.position.y
	c.draw_texture_rect_region(page, Rect2(rect.position.x, y, r, r * 2), Rect2(ROUND * 2, 0, ROUND, ROUND * 2), color)
	c.draw_texture_rect_region(page, Rect2(rect.position.x + r, y, rect.size.x - r * 2, r * 2), Rect2(ROUND * 3, 0, .5, ROUND * 2), color)
	c.draw_texture_rect_region(page, Rect2(rect.end.x - r, y, r, r * 2), Rect2(ROUND * 3, 0, ROUND, ROUND * 2), color)

static func gauge(c: Node2D, rect: Rect2, part: float, color: Color) -> void:
	bar(c, rect, BLACK)
	if part > 0:
		bar(c, Rect2(rect.position, Vector2(maxf(rect.size.x * part, rect.size.y), rect.size.y)), color)

## Heavy digits, centered on cx, `height` tall, that never shift when they change.
static func digits(c: Node2D, text: String, cx: float, bottom: float, height: float, color: Color) -> void:
	var size := int(height * 1.4)
	var step := height * .81
	var narrow := height * .42
	var x := cx - step * text.length() * .5
	for mark in text:
		if mark == ":" or mark == ".":
			x += (step - narrow) * .5
	for mark in text:
		var w := narrow if mark == ":" or mark == "." else step
		caption(c, x - step, bottom, w + step * 2, mark, size, color, HORIZONTAL_ALIGNMENT_CENTER, int(height * .09))
		x += w

## The first real color of the team's jersey: not white, silver or black.
static func accent(hd: HdPack, t: int) -> Color:
	if t >= hd.identities.size():
		return GOLD
	var name: String = str(hd.identities[t]).strip_edges().to_upper()
	var away: bool = hd.jerseys[t] == 1
	var key := name + ("-" if away else "+")
	if not accents.has(key):
		Kit.prepare(HdAssets.root)
		var row: Array = Kit.recipes.find(name, away)
		var colors: Array = Kit.styles.KITS[name][int(away)] if row.is_empty() and Kit.styles.KITS.has(name) else (row[3] if not row.is_empty() else [])
		var best := WHITE
		for value in colors:
			var color := Color(value)
			if color.s > .45 and color.v > .2:
				best = color
				break
		# A navy team needs a lighter one to show on the board.
		best.v = maxf(best.v, .8)
		accents[key] = best
	return accents[key]

static func clock_text(sim: Sim) -> String:
	var m := maxi(sim.hud_clock[0], 0)
	var s := posmod(sim.hud_clock[1], 60)
	return "%d:%02d" % [m, s] if m > 0 else "%d.%02d" % [s, posmod(sim.hud_clock[2], 100)]

static func clock(c: Node2D, sim: Sim, rect: Rect2) -> void:
	panel(c, rect)
	var cx := rect.get_center().x
	digits(c, clock_text(sim), cx, rect.position.y + 104, 86.0 if rect.size.x > 365 else 80.0, GOLD)
	caption(c, rect.position.x, rect.end.y - 15, rect.size.x, clock_label(sim), 27, WHITE, HORIZONTAL_ALIGNMENT_CENTER, 1)

static func clock_label(sim: Sim) -> String:
	if sim.period >= 4:
		return "FINAL / OT" if Scoreboard.shown_period(sim) >= 3 else "FINAL"
	if sim.penalty_shot or sim.penalty_shot_phase != 0:
		return "PENALTY SHOT"
	if sim.period < 0 or sim.period >= 3:
		return "OVERTIME"
	return PERIODS[sim.period]

## The crest and the goals. In the strip the crest is outside and the goals are beside the clock.
static func score(c: Node2D, sim: Sim, hd: HdPack, t: int, rect: Rect2, crest_first: bool) -> void:
	panel(c, rect)
	var tall := minf(rect.size.y - 24, 132)
	var crest := Vector2(tall * 1.29, tall)
	var x := rect.position.x + 16 if crest_first else rect.end.x - 16 - crest.x
	c.draw_texture_rect(hd.crests[t], Rect2(Vector2(x, rect.position.y + (rect.size.y - tall) * .5 - 3), crest), false)
	if hd.codes[t] != "":
		caption(c, x, rect.get_center().y + 16, crest.x, hd.codes[t], 50)
	var left := rect.position.x + (crest.x + 16 if crest_first else 0.0)
	var goals := str(sim.teams[t].goals)
	var high := 94.0 if goals.length() > 1 and rect.size.x < 400 else 106.0
	digits(c, goals, left + (rect.size.x - crest.x - 16) * .5, rect.get_center().y + high * .5 - 3, high, WHITE)
	bar(c, Rect2(rect.position.x + 20, rect.end.y - 11, rect.size.x - 40, 7), accent(hd, t))

## The line on the ice and its energy, then every line's energy or the penalties.
static func lines(c: Node2D, sim: Sim, t: int, rect: Rect2, shown: int) -> void:
	panel(c, rect)
	var team := sim.teams[t]
	var x := rect.position.x + 18
	var y := rect.position.y
	var w := rect.size.x - 36
	var line := team.current_line
	var picking := team.line_change_ui
	var title: String = "PICK A LINE" if picking and not sim.hud_penalties[t] else (NAMES[line] if line >= 0 and line < NAMES.size() else "")
	var narrow := w < 240
	if narrow and sim.hud_penalties[t] and line >= 4 and line < LABELS.size():
		title = LABELS[line]
	caption(c, x, y + 31, w, title, 23, GOLD if picking else WHITE, HORIZONTAL_ALIGNMENT_LEFT, 1)
	var energy := clampf(Lines.team_avg_energy_value(sim, team) / 4000.0, 0, 1)
	gauge(c, Rect2(x, y + 41, w, 7), energy, GOLD)
	var top := y + 55
	var tall := rect.size.y - 65
	if sim.hud_penalties[t]:
		var p: Array = sim.penalty_lists[t]
		caption(c, x, y + 31, w, "PEN", 20, GOLD, HORIZONTAL_ALIGNMENT_RIGHT, 1)
		for i in 4:
			var j := i * 4
			if p[j] < 0:
				continue
			var at := Vector2(x + (i % 2) * w * .54, top + tall * (.5 * (i / 2) + .25) + 10)
			caption(c, at.x, at.y, w * .2, "#%d" % p[j], 19 if narrow else 21, DIM, HORIZONTAL_ALIGNMENT_LEFT)
			caption(c, at.x + w * .17, at.y, w * .29, "%d:%02d" % [p[j+1], p[j+2]], 26 if narrow else 29, GOLD, HORIZONTAL_ALIGNMENT_RIGHT, 1)
		return
	var first := 0 if shown < 4 else (4 if shown < 6 else 6)
	var rows := 4 if first == 0 else 2
	var high := tall / rows
	var label := 24.0 if first == 0 else 54.0
	for row in rows:
		var n := row + first
		var mid := top + high * (row + .5)
		var color := RED if n == team.current_line else WHITE
		var text := DIM
		if n == shown and picking:
			bar(c, Rect2(x - 9, mid - 11, w + 18, 22), Color("44506b"))
			text = GOLD
		if n == shown and sim.lc_show[t]:
			color = GOLD
		elif n == team.current_line:
			text = WHITE
		caption(c, x, mid + 7, label, LABELS[n], 20, text, HORIZONTAL_ALIGNMENT_LEFT, 1)
		gauge(c, Rect2(x + label, mid - 5, w - label, 10), clampf(Lines.line_avg_energy(sim, team, n) / 4000.0, 0, 1), color)

static func draw(c: Node2D, sim: Sim, hd: HdPack, offset: Vector2, far: bool, shown: Array) -> void:
	if far:
		c.draw_set_transform(Vector2(307, 0), 0, HdPack.UNIT)
		c.draw_rect(Rect2(0,0,385,1080), BLACK)
		clock(c, sim, Rect2(6,8,372,154))
		for t in 2:
			# One above the other, so both read the same way; a team's two boxes stay together.
			var top := 178 + 454*t
			score(c, sim, hd, t, Rect2(6,top,372,204), true)
			lines(c, sim, t, Rect2(6,top+208,372,230), shown[t])
	else:
		c.draw_set_transform(offset + Vector2(0,168), 0, HdPack.UNIT)
		# The strip is the whole screen wide, except below the narrow Original view.
		var wide: bool = c.get("camera_mode") != MatchSettings.CAM_ORIG
		var edge := 154 if wide else 0
		var side := 300 if wide else 264
		var team := 410 if wide else 346
		var gap := 8
		var x := -edge
		lines(c, sim, 0, Rect2(x,3,side,154), shown[0])
		lines(c, sim, 1, Rect2(1600-x-side,3,side,154), shown[1])
		x += side + gap
		score(c, sim, hd, 0, Rect2(x,3,team,154), true)
		score(c, sim, hd, 1, Rect2(1600-x-team,3,team,154), false)
		x += team + gap
		clock(c, sim, Rect2(x,3,1600-2*x,154))
	if not warm:
		# A new digit must not cost a frame in the middle of play.
		warm = true
		for high in [106.0, 94.0, 86.0, 80.0]:
			digits(c, "0123456789:.", -9000, 0, high, WHITE)
	c.draw_set_transform(offset)
