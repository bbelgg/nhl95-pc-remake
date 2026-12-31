extends Node
# Run after Main has interpolated the players, while CanvasItem can still
# rebuild its draw commands. At frame_pre_draw a new print map would be
# applied to the previous pose for one frame when the atlas page changes.
var sync:Callable

static func install(game:Node,callback:Callable) -> Node:
    var hook=new()
    hook.sync=callback
    hook.process_priority=game.process_priority+100
    game.add_child(hook)
    return hook

func _process(_delta):
    # Nobody sees the ice below a screen of the front end.
    if get_parent().front_busy:return
    if sync.is_valid():sync.call()
