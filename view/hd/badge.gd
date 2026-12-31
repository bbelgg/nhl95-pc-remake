extends "res://view/hd/JerseyBadge.gd"
# Keep the host's apply(), contacts, and badge placement. Collapse its stacks
# of translucent circles into two reusable alpha profiles at startup.
static var contact:Texture2D
static var pool:Texture2D

static func profile(n:int,start:float,step:float,tint:Color)->Texture2D:
    var image=Image.create_empty(128,128,false,Image.FORMAT_RGBA8)
    for y in 128:
        for x in 128:
            var r=Vector2(x-63.5,y-63.5).length()*start/64.
            var layers=clampi(ceili((start-r)/step),0,n)
            var pixel=tint
            pixel.a=1.-pow(1.-tint.a,layers)
            image.set_pixel(x,y,pixel)
    return ImageTexture.create_from_image(image)

func _ready():
    if not contact:
        contact=profile(8,1.18,.12,Color(.06,.17,.32,.021))
        pool=profile(12,1.15,.075,Color(.06,.17,.32,.018))
    texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR

func _draw():
    if contacts.is_empty():
        draw_texture_rect(pool,Rect2(-1.15,-1.15,2.3,2.3),false)
        return
    for mark in contacts:
        var radius=Vector2(mark[2],8)*1.18
        draw_texture_rect(contact,Rect2(Vector2(mark[0],mark[1])-radius,2.*radius),false)
