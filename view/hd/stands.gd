extends RefCounted
# Preserve the original ordering of overlapping fans. Only rebuild a block
# of drawing commands when one of the figures in that block changes pose.
var bowl
var mask
var original
var fans
var seats
var bench
var enabled=false
var blocks=[]
var affected=[]
var previous=PackedByteArray()
var owner_layer
var mood=PackedByteArray()      # while the house cheers: a pose per seat
var turns=PackedInt32Array()
var live                        # the live men on the benches (bench.gd), if there are any
var floors=PackedVector2Array() # where each of them has his feet, the home team first
const REST=13                   # steps between two poses
const Live=preload("res://view/hd/live.gd")
const FEET=Vector2(52.,4.)       # of a live man, from the lower left corner of his seat
const SEATED=1.16               # the men on the benches, next to those in the penalty boxes and on the ice

func _init(source):
    source.switch(false)
    bowl=source.bowl
    mask=source.mask
    original=source.original
    fans=source.fans
    seats=source.seats
    bench=source.bench
    switch(true)

func seat(men):
    live=men
    floors.resize(16)
    for page in [1,2]:
        for row in bowl._rows[page]:
            var rect:Rect2=row[1][0][0]
            floors[row[0]-135]=Vector2(rect.position.x+FEET.x,rect.end.y+FEET.y)

func build(layer):
    owner_layer=layer
    blocks.clear()
    affected.clear()
    previous=PackedByteArray()
    for i in bowl.poses.size():affected.append([])
    for start in range(0,seats.size(),32):
        var block=Node2D.new()
        block.show_behind_parent=true
        block.material=mask
        var end=mini(start+32,seats.size())
        block.draw.connect(draw_rows.bind(block,start,end))
        layer.add_child(block)
        blocks.append(block)
        for i in range(start,end):
            var slot=seats[i][0]
            if slot>=0 and not affected[slot].has(block):affected[slot].append(block)

func refresh():
    if not enabled or previous==bowl.poses:return
    var state=bowl.poses
    if previous.size()==state.size():
        for i in state.size():
            if state[i]!=previous[i]:
                for block in affected[i]:block.queue_redraw()
    else:
        for block in blocks:block.queue_redraw()
    previous=state.duplicate()

# A goal of the home team: nearly everybody is up, and nobody all the time.
# One block after another, so that no picture draws the whole house.
func cheer(level:float,clock:float):
    if level<=0.:
        if not mood.is_empty():
            mood.clear()
            turns.clear()
            for block in blocks:block.queue_redraw()
        return
    if mood.is_empty():
        mood.resize(seats.size())
        for i in seats.size():mood[i]=bowl.poses[seats[i][0]] if seats[i][0]>=0 else 0
        turns.resize(blocks.size())
        turns.fill(-1)
    for b in blocks.size():
        var turn=int(clock+b*5)/REST
        if turn==turns[b]:continue
        turns[b]=turn
        for i in range(b*32,mini(b*32+32,seats.size())):
            var own=fposmod(i*.61803,1.)
            var v=fposmod(own+turn*(.05+.07*fposmod(i*.414,1.)),1.)
            mood[i]=2 if v<.76*level else (1 if v<.94*level else 0)
        blocks[b].queue_redraw()

func draw_rows(layer,start,end):
    for i in range(start,end):
        var row=seats[i]
        var frame=row[1][mood[i] if i<mood.size() else (bowl.poses[row[0]] if row[0]>=0 else 0)]
        layer.draw_texture_rect_region(fans,frame[0],frame[1],row[3])

func switch(on:bool):
    if enabled==on:return
    var layer=bowl.layer
    if not is_instance_valid(layer):return
    if owner_layer!=layer:build(layer)
    enabled=on
    for block in blocks:block.visible=on
    layer.material=mask if enabled else original
    # The blocks inherit it. The glass has no smaller copies and stays as it is.
    layer.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if enabled else CanvasItem.TEXTURE_FILTER_LINEAR
    if enabled:
        layer.draw.disconnect(bowl._draw)
        layer.draw.connect(draw)
    else:
        layer.draw.disconnect(draw)
        layer.draw.connect(bowl._draw)
    layer.queue_redraw()

func draw():
    var layer=bowl.layer
    var picture=live.port.get_texture() if live!=null and live.fine>0 else null
    if picture!=null:mask.set_shader_parameter("live",Vector2(live.port.size))
    for page in [1,2]:
        for row in bowl._rows[page]:
            if picture!=null:
                var k=row[0]-135
                if live.vacant(k):continue
                layer.draw_texture_rect_region(picture,live.place_of(k,floors[k]),live.tile_of(k))
                continue
            if bench==null:continue
            var pose=bowl.poses[row[0]]
            var idx=(row[0]-135)%8
            var seat:Rect2=row[1][0][0]
            var variant=[1,0,1,1,0,0,1,0][(idx+page*3)%8]
            var heights=[0.,375.,719.,1086.]
            var src=Rect2([767.,1117.][variant],heights[pose],262.,heights[pose+1]-heights[pose])
            var h=[108.,96.,115.][pose]+((idx+page)*5)%7
            # From the floor up. Nobody knows who sits here: some are a little bigger than others.
            var size=Vector2(101.,h)*SEATED*(1.+Live.TALLER*(fposmod(idx*.618+page*.37,1.)-.5))
            # A little lower than the seats of the smaller men: the first one's helmet stays under the rail.
            var dst=Rect2(seat.position.x+46.5-size.x*.5,seat.end.y+12.-size.y,size.x,size.y)
            var tint=.87+.12*fposmod(idx*.717,1.)
            layer.draw_texture_rect_region(bench,dst,src,Color(tint,tint,tint))
    layer.draw_texture(bowl.far_glass,Vector2.ZERO)
