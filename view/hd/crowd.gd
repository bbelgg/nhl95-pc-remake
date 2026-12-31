extends RefCounted
# Reuse every seating record and the three original crowd states. Only swap
# the rectangles drawn for spectators. Both benches and the glass stay native.
const CX=[[153,395,646,896,1144,1389],[152,402,646,895,1141,1394],[142,399,646,902,1152,1401]]
const Y=[[4,359,655,1019],[13,352,668,1015],[8,342,675,1024]]
var bowl
var fans:Texture2D
var seats=[]
var enabled=false
var bench:Texture2D
var mask=ShaderMaterial.new()
var original:Material

func _init(pack,base,shader):
    bowl=pack
    # Keep spectators on one page so a row can be submitted as a batch.
    var page_image=Image.create_empty(1536,3072,false,Image.FORMAT_RGBA8)
    for k in 3:
        var file=base+"/art/fans-"+["front","side","back"][k]+".png"
        page_image.blit_rect(HdAssets.image(file),Rect2i(0,0,1536,1024),Vector2i(0,1024*k))
    fans=sheet(page_image)
    if not HdAssets.slim:bench=sheet(HdAssets.image(base+"/art/bench.png"))
    mask.shader=shader
    original=bowl.layer.material
    var recent=[]
    for i in bowl._rows[0].size():
        var row=bowl._rows[0][i]
        var rect:Rect2=row[1][0][0]
        var center=rect.get_center()
        var x=center.x
        var y=center.y
        var horizontal=maxf(absf(x-960.)-478.,0.)
        var vertical=maxf(absf(y-1550.)-984.,0.)
        var page=1 if horizontal>vertical*1.04 else (0 if y<1550. else 2)
        # Distribute the six jacket styles across neighbouring seats without
        # ever drawing a random number from the game.
        var score=-1.
        var col=0
        for candidate in 6:
            var gap=55000.
            for seat in recent:
                if seat[1]==page and seat[2]==candidate:
                    gap=minf(gap,center.distance_squared_to(seat[0]))
            var value=gap*(.75+.5*fposmod(i*.717+candidate*.638,1.))
            if value>score:
                col=candidate
                score=value
        recent.append([center,page,col])
        if recent.size()>66:recent.pop_front()
        var flip=x>960. if page==1 else (i*37%11<5)
        var tone=[Color("eaefff"),Color("bbbfd2"),Color("dcd5d3"),Color("fcf6ef"),Color("bacfe4")][(i*7+col*13)%5]
        var brightness=.81+.16*fposmod(i*.281,1.)
        var color=Color(tone.r*brightness,tone.g*brightness,tone.b*brightness,1.)
        var frames=[]
        var base_y=rect.end.y
        # Allow extra breathing room for the raised arms, retaining the native
        # board cutoff and the original bottom edge of each seat.
        # Those who never move in the original can cheer a goal too.
        for j in 3:
            var current:Rect2=row[1][mini(j,row[1].size()-1)][0]
            var width=238 if page==0 else 240
            var tile=Rect2(CX[page][col]-width*.5,Y[page][j],width,Y[page][j+1]-Y[page][j])
            var height=98.+(i*7%11-5)
            if j==1:height*=.91
            if j==2:height*=1.13
            var size=Vector2(76. if page else 79.,height)
            var foot=base_y+5.
            var mid=x
            if rect.position.y<1.:foot=rect.end.y
            if rect.end.y>=2959.:foot=rect.position.y+height
            if rect.position.x<1.:mid=rect.end.x-31.
            if rect.end.x>=1919.:mid=rect.position.x+31.
            var box=Rect2(mid-size.x*.5,foot-height,size.x,height)
            var clip=box.intersection(Rect2(current.position.x-2,0,current.size.x+4,current.end.y+1))
            var origin=clip.position-box.position
            if flip:origin.x=size.x-origin.x-clip.size.x
            var src=Rect2(tile.position+tile.size*origin/size,tile.size*clip.size/size)
            src.position.y+=page*1024.
            if flip:clip.size.x=-clip.size.x
            frames.append([clip,src])
        seats.append([row[0],frames,page,color])

# The shader blurs with the smaller copies, so clear pixels must not add a color.
static func sheet(image:Image)->Texture2D:
    image.convert(Image.FORMAT_RGBA8)
    image.premultiply_alpha()
    image.generate_mipmaps()
    return ImageTexture.create_from_image(image)

func switch(on:bool):
    if enabled==on:return
    var layer=bowl.layer
    if not is_instance_valid(layer):return
    enabled=on
    layer.material=mask if enabled else original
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
    for row in seats:
        var frame=row[1][bowl.poses[row[0]] if row[0]>=0 else 0]
        layer.draw_texture_rect_region(fans,frame[0],frame[1],row[3])
    for page in [1,2] if bench!=null else []:
        for row in bowl._rows[page]:
            var pose=bowl.poses[row[0]]
            var idx=(row[0]-135)%8
            var seat:Rect2=row[1][0][0]
            var variant=[1,0,1,1,0,0,1,0][(idx+page*3)%8]
            var heights=[0.,375.,719.,1086.]
            var src=Rect2([767.,1117.][variant],heights[pose],262.,heights[pose+1]-heights[pose])
            var h=[108.,96.,115.][pose]+((idx+page)*5)%7
            var dst=Rect2(seat.position.x-4.,seat.end.y-h,101.,h)
            var tint=.87+.12*fposmod(idx*.717,1.)
            layer.draw_texture_rect_region(bench,dst,src,Color(tint,tint,tint))
    layer.draw_texture(bowl.far_glass,Vector2.ZERO)
