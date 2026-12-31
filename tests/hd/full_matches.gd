extends SceneTree
# Drive the original match loop without waiting on the display or the wall clock.
var base = OS.get_cmdline_user_args()[0]

func _initialize():
    run.call_deferred()

func snapshot(sim):
    var row = [sim.step_count, sim.period, sim.clock_seconds, sim.clock_sub,
        sim.teams[0].goals, sim.teams[1].goals, sim.seed, sim.puck_carrier,
        sim.period_over, sim.game_over, sim.finished]
    for e in sim.entities:
        row.append_array([e.x,e.y,e.z,e.vx,e.vy,e.vz,e.frame,e.flags,e.flags2,e.state_sp,e.state_stack])
    return var_to_bytes(row)

# `pair` is home, away and, for teams of other roster sets, the set of each.
func play(pair, modern):
    seed(9503)
    var game = load("res://view/Main.tscn").instantiate()
    game.config = {"home":pair[0],"away":pair[1],"user1":0,"user2":0,"anthem":false,"camera":1,"period_length":300}
    if pair.size()==4:
        game.config.merge({"set_home":pair[2],"set_away":pair[3],"db_home":RosterSets.exhibition_database(pair[2]),"db_away":RosterSets.exhibition_database(pair[3])})
    game.hd_enabled = modern
    root.add_child(game)
    current_scene = game
    game.set_physics_process(false)
    # The announcer holds stoppages. Advance it on game time, not host wall time.
    game.announcer.set_process(false)
    var stage = game.hd_stage if modern else null
    var has_hd = game.hd != null and game.hd.bowl != null
    if has_hd != modern or (modern and (stage == null or not stage.ready)):
        push_error("Missing HD presentation")
        return {}
    var sim = game.sim
    var names = [sim.teams[0].abbrev(),sim.teams[1].abbrev()]
    var digest = HashingContext.new()
    digest.start(HashingContext.HASH_SHA256)
    var periods = []
    var custom = 0
    var stock = 0
    var ticks = 0
    var horn = 0
    while not sim.finished and ticks < 240000:
        if sim.period == periods.size() and sim.period < 4:
            periods.append([sim.period+1,ticks,sim.clock_seconds])
            print(names," HD=",modern," period ",periods[-1])
        game._physics_process(1.0/Engine.physics_ticks_per_second)
        game.announcer._process(1.0/Engine.physics_ticks_per_second)
        if stage:
            stage.sync()
            custom += stage.ink_count
            stock += stage.fallback_count
        ticks += 1
        if sim.game_over and not horn:
            horn = ticks
        digest.update(snapshot(sim))
        if ticks % 300 == 0:
            await process_frame
    var result = {"teams":names,"period_starts":periods,"ticks":ticks,"game_over_tick":horn,
        "score":[sim.teams[0].goals,sim.teams[1].goals],"trajectory_sha256":digest.finish().hex_encode()}
    print("MATCH ",result," custom ",custom," stock ",stock)
    if not sim.finished or not horn or periods.size()<3 or (modern and not custom):
        push_error("Incomplete match")
        return {}
    if not modern:
        result["original_presentation"] = "HD" if has_hd else "classic"
    if modern:
        result["hd_actor_ticks"] = {"custom":custom,"stock":stock}
    stage = null
    current_scene = null
    if not await load("res://tests/hd/shutdown.gd").release(self,game):
        return {}
    return result

func run():
    var version = OS.get_cmdline_user_args()[1]
    var results = []
    for pair in [[3,14],[9,23],[12,4,1,4]]:
        var result = await play(pair,version=="hd")
        if result.is_empty():
            quit(1)
            return
        result["team_ids"] = pair
        results.append(result)
    var report = FileAccess.open(base+"/tmp/full-games-"+version+".json",FileAccess.WRITE)
    report.store_line(JSON.stringify(results,"  "))
    report.close()
    print("MATCHES FINISHED")
    quit()
