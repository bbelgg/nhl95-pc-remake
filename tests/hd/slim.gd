extends SceneTree
# The pack that players download (tools/web/pack-hd.py) has no pixels for the painted men that the live
# 3D ones cover. Plays with that pack and looks for one who is seen all the same, and has none.
#   -- <pack> frames            every frame on a skater, a goalie and the referee
#   -- <pack> <home> <away>     a match between two computers, with its replays
const TICKS := 14000
var bad := {}
var seen := {}
var game
var stage

func _initialize() -> void:
	run.call_deferred()

func empty(sprite: Sprite2D) -> bool:
	var tex := sprite.texture
	if tex is AtlasTexture:
		return tex.atlas == null or tex.atlas is PlaceholderTexture2D or tex.region.end.x > tex.atlas.get_width() or tex.region.end.y > tex.atlas.get_height()
	return tex is PlaceholderTexture2D or (sprite.region_enabled and sprite.region_rect.end.x > tex.get_width())

func shows(sprite: CanvasItem) -> bool:
	return sprite.is_visible_in_tree() and sprite.self_modulate.a > 0.0 and sprite.modulate.a > 0.0

func look(what: String) -> void:
	stage.sync()
	if not stage.active:
		return
	var scene = game.picture
	var men := {}
	for j in 12:
		men["man"] = men.get("man", []) + [[stage.painted[j], scene.entities[j].frame], [game.sprites[j], scene.entities[j].frame]]
	men["referee"] = [[stage.baseline.official, scene.entities[16].frame], [game.sprites[16], scene.entities[16].frame]]
	men["thing"] = range(12, game.sprites.size()).filter(func(j): return j != 16).map(func(j): return [game.sprites[j], scene.entities[j].frame if j < scene.entities.size() else -1])
	men["boxes"] = game.box_sprites.map(func(b): return [b, 382])
	for kind in men:
		for pair in men[kind]:
			var s: Sprite2D = pair[0]
			# The view culls nobody, and a man out of the picture is not drawn live.
			if s.texture == null or not shows(s) or not root.get_visible_rect().grow(30).has_point(s.get_global_transform_with_canvas().origin):
				continue
			if s in game.sprites and s.material is ShaderMaterial and s.material.shader == stage.hidden:
				continue
			if empty(s):
				bad.get_or_add("%s (%s)" % [kind, what], {})[int(pair[1])] = true
			else:
				seen.get_or_add(kind, {})[int(pair[1])] = true
	for j in stage.illustrated.live.men.size():
		if stage.illustrated.live.men[j][0].visible:
			seen["live"] = seen.get("live", 0) + 1

func run() -> void:
	var args := OS.get_cmdline_user_args()
	HdAssets.root = args[0]
	HdAssets.logos = args[0] + "/logos"
	seed(int(args[1]) + 40)
	var forced := args[1] == "frames"
	game = load("res://view/Main.tscn").instantiate()
	game.config = {"home": 3 if forced else int(args[1]), "away": 14 if forced else int(args[2]), "user1": 0, "user2": 0,
		"anthem": false, "camera": 1, "period_length": 300}
	game.hd_enabled = true
	root.add_child(game)
	game.set_physics_process(false)
	game.announcer.set_process(false)
	stage = game.hd_stage
	if stage == null or not stage.ready or not HdAssets.slim:
		push_error("The slim pack does not open")
		quit(1)
		return
	if forced:
		frames()
	else:
		await play()
	for kind in seen:
		print("SEEN ", kind, " ", seen[kind] if seen[kind] is int else seen[kind].size())
	for what in bad:
		print("NO PIXELS ", what, " ", bad[what].keys())
	print("SLIM PACK ", "PASS" if bad.is_empty() and seen.get("live", 0) > 1000 else "FAIL")
	var ok: bool = bad.is_empty() and seen.get("live", 0) > 1000
	var there := await preload("res://tests/hd/shutdown.gd").release(self, game)
	quit(0 if ok and there else 1)

func play() -> void:
	var taped := 0
	for t in TICKS:
		if game.sim.finished:
			break
		game._physics_process(1.0 / 60)
		game.announcer._process(1.0 / 60)
		if t % 2 == 0:
			look("match" if game.mode == game.Mode.MATCH else "tape")
		# A replay of its own every now and then.
		if t % 3000 == 2999 and game.mode == game.Mode.MATCH and game.sim.replay.frame_count() > 0:
			game._start_replay(false)
			game.sim.replay.press(Replay.B_PLAY, 1)
			for k in 120:
				game._replay_step(2)
				look("replay")
			game._end_replay()
			taped += 1
		if t % 300 == 0:
			await process_frame
	print("PLAYED ", game.sim.step_count, " steps, period ", game.sim.period + 1, ", replays ", taped)

func frames() -> void:
	for i in 900:
		game._physics_process(1.0 / 60)
	var e: Array = game.sim.entities
	for flip in 2:
		for f in 1140:
			for j in [0, 1, 2, 6, 7, 8]:
				e[j].frame = f
				e[j].x = game.sim.puck.x
				e[j].y = game.sim.puck.y
				if flip:
					e[j].flags4 |= Entity.F4_MIRROR
				else:
					e[j].flags4 &= ~Entity.F4_MIRROR
			e[16].frame = f
			e[16].x = game.sim.puck.x
			e[16].y = game.sim.puck.y
			game.sim.step_count += 1
			game._update_view()
			look("forced")
