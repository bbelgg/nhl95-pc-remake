extends RefCounted

# A test may finish between mixer callbacks. Stop streams before removing
# their owners, then wait for the mixer to drop its own references.
static func release(tree:SceneTree,scene:Node)->bool:
    var pending=[]
    for player in scene.find_children("*","AudioStreamPlayer",true,false):
        if player.has_stream_playback():
            pending.append(weakref(player.get_stream_playback()))
        player.stop()
    scene.queue_free()
    var deadline=Time.get_ticks_msec()+2000
    await tree.process_frame
    while not pending.is_empty():
        for i in range(pending.size()-1,-1,-1):
            if pending[i].get_ref()==null:pending.remove_at(i)
        if Time.get_ticks_msec()>deadline and not pending.is_empty():
            push_error("Mixer retained %d playbacks after scene teardown"%pending.size())
            return false
        await tree.process_frame
    await tree.process_frame
    return true
