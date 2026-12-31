extends RefCounted
# Life on the ice: snow from the skates, their marks, faint reflections, a net
# that gives on a goal and boards that shake in a hit. Reads the match and the
# finished picture. Effects start when the match goes forward and run on a clock
# of its steps, so a pause holds them. A piece is written once and the
# shaders move it.
const Goal := preload("res://view/hd/goal.gd")
const FLAKES := 1024
const CUTS := 2048
const FADE := 480.0     # steps until a mark is gone
const HOP := 4.0        # rink pixels a step: faster is a cut or a correction, not skating
const STRETCH := 4.0    # length of one piece of a mark
const SCRAPE := 14.0    # and of a stop
const SHAKE := 15.0
const RIPPLE := 34.0

# A bounded ring of pieces. The oldest go first. One plain mesh of as many squares, each of which
# finds its place and its look in a table: thousands of instances cost Apple's OpenGL 5 ms a picture.
class Ring:
    const WIDE := 32        # pieces in a row of the table, four texels each, as in the shaders
    var node=MeshInstance2D.new()
    var table=PackedFloat32Array()  # a piece: both axes; place; custom; look
    var picture:ImageTexture
    var changed=false
    var born=PackedFloat64Array()
    var head=0
    var tail=0
    var life:float
    var warm=8      # pictures drawn empty at first, so that the shader is ready before play

    func _init(world,shader,count,z,steps):
        life=steps
        born.resize(count)
        table.resize(count*16)
        for i in count:table[i*16+8]=-1.
        picture=ImageTexture.create_from_image(image())
        var corners=PackedVector2Array()
        var order=PackedInt32Array()
        for i in count:
            corners.append_array([Vector2(-.5,-.5),Vector2(.5,-.5),Vector2(.5,.5),Vector2(-.5,.5)])
            order.append_array([i*4,i*4+1,i*4+2,i*4,i*4+2,i*4+3])
        var parts=[]
        parts.resize(Mesh.ARRAY_MAX)
        parts[Mesh.ARRAY_VERTEX]=corners
        parts[Mesh.ARRAY_INDEX]=order
        var mesh=ArrayMesh.new()
        mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,parts)
        # The whole rink, wherever the table puts them.
        mesh.custom_aabb=AABB(Vector3(-50,-50,-1),Vector3(484,740,2))
        node.mesh=mesh
        node.material=ShaderMaterial.new()
        node.material.shader=shader
        node.material.set_shader_parameter("pieces",picture)
        node.z_index=z
        world.add_child(node)

    func image()->Image:
        return Image.create_from_data(WIDE*4,born.size()/WIDE,false,Image.FORMAT_RGBAF,table.to_byte_array())

    func add(time:float,where:Transform2D,custom:Color,look:Color)->int:
        var i=head
        head=(head+1)%born.size()
        if head==tail:tail=(tail+1)%born.size()
        born[i]=time
        var k=i*16+8
        table[k]=custom.r;table[k+1]=custom.g;table[k+2]=custom.b;table[k+3]=custom.a
        change(i,where,look)
        return i

    func change(i:int,where:Transform2D,look:Color):
        var k=i*16
        table[k]=where.x.x;table[k+1]=where.x.y;table[k+2]=where.y.x;table[k+3]=where.y.y
        table[k+4]=where.origin.x;table[k+5]=where.origin.y
        table[k+12]=look.r;table[k+13]=look.g;table[k+14]=look.b;table[k+15]=look.a
        changed=true

    # The clock in the shader wraps, so what is over must go before it comes round.
    func tidy(time:float):
        while tail!=head and time-born[tail]>life:drop()
        warm=maxi(warm-1,0)
        node.visible=tail!=head or warm>0
        if changed and node.visible:
            changed=false
            picture.update(image())

    func drop():
        table[tail*16+8]=-1.
        changed=true
        tail=(tail+1)%born.size()

    func clear():
        while tail!=head:drop()
        node.visible=warm>0

# What was seen of a player in the last picture.
class Track:
    var real:=Vector2.ZERO
    var speed:=Vector2.ZERO     # rink pixels a step, y down like the picture
    var boots:=[Vector2.ZERO,Vector2.ZERO]
    var feet:=Vector2.ZERO      # his boots from the pivot, evened out
    var frame:=-1
    var hot:=0                  # steps left of a hard turn
    var fresh:=true
    var piece:=-1               # the mark that still grows
    var look:=Color()
    var from:=Vector2.ZERO
    var pen:=Vector2.ZERO       # trails his boots, for a round line
    var scrape:=false
    var since:=0.0

var game
var stage
var dice=RandomNumberGenerator.new()
var snow:Ring
var marks:Ring
var mirrors=[]
var tracks=[]
var time=0.0            # steps of the match seen so far, never back
var shown=0.0           # the moment of the picture, up to a step behind
var last=-1
var kind=-1
var period=-1
var live=false
var puck=Vector2.ZERO
var netted=true
var untold=false        # it came to rest in a net and the lamp has not burned since
var ripple=[-1.0,-1.0]  # when the puck hit each net
var shake=-1.0
var shook=null          # the layer that shakes, where it belongs and the way of the hit
var rest=Vector2.ZERO
var shove=Vector2.ZERO

func _init(host,adapter):
    game=host
    stage=adapter
    dice.seed=95
    marks=Ring.new(game.world,preload("res://view/hd/marks.gdshader"),CUTS,-999,FADE)
    marks.node.material.set_shader_parameter("life",FADE)
    # Over the shadows, under the puck and the players.
    snow=Ring.new(game.world,preload("res://view/hd/spray.gdshader"),FLAKES,-402,40.0)
    var image=Image.create_empty(32,64,false,Image.FORMAT_RGBA8)
    for y in 64:
        for x in 32:
            var d=(x-15.5)/16.
            var v=y/63.
            image.set_pixel(x,y,Color(1,1,1,pow(1.-d*d,2.)*smoothstep(0.,.12,v)*pow(1.-v,1.6)))
    var smear=ImageTexture.create_from_image(image)
    for j in 12:
        var s=Sprite2D.new()
        s.texture=smear
        s.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
        s.centered=false
        s.offset=Vector2(-16,0)
        s.z_index=-999
        s.visible=false
        game.world.add_child(s)
        mirrors.append(s)
    for j in 13:tracks.append(Track.new())

func release():
    if is_instance_valid(snow.node):forget()
    for node in [snow.node,marks.node]+mirrors:
        if is_instance_valid(node):node.queue_free()
    mirrors.clear()
    live=false
    game=null
    stage=null

func forget():
    snow.clear()
    marks.clear()
    for t in tracks:
        t.fresh=true
        t.piece=-1
        t.hot=0
    for i in 2:settle(i)
    still()
    netted=true
    untold=false
    if stage.goal!=null:stage.goal.forget()

func sync():
    if game==null:return
    if not stage.active:
        if live:
            forget()
            for s in mirrors:s.visible=false
            live=false
            last=-1
        return
    live=true
    var scene=game.picture
    var now=scene.step
    var mode=scene.kind
    var n=now-last
    # Another clip, a new period on clean ice, a rewound tape or a jump.
    if mode!=kind or period!=game.sim.period or n>30 or n<(0 if mode==1 else -30):
        var party=stage.goal
        if party!=null and kind==0 and mode==1:party.keep()
        forget()
        if party!=null and kind==1 and mode==0:party.resume(time)
        n=0
        last=now
        kind=mode
        period=game.sim.period
        shown=time
    if n>0:
        time+=n
        last=now
    # With smooth motion the picture lies between the last two steps.
    if scene.glide!=null:shown=clampf(time-1.+scene.fraction,shown,time)
    else:shown=time
    var ents=scene.entities
    if n>=0:
        for j in 13:follow(j,ents[j if j<12 else Entity.Slot.REFEREE],mini(n,4),n)
        goal(ents[Entity.Slot.PUCK],n,Goal.burning(ents[Entity.Slot.SHADOW]))
    reflect()
    snow.tidy(shown)
    marks.tidy(shown)
    snow.node.material.set_shader_parameter("now",fposmod(shown,256.))
    marks.node.material.set_shader_parameter("now",fposmod(shown,2048.))
    rattle()

func spot(e)->Vector2:
    return Vector2(e.x,-e.y)/65536. if e is Entity else Vector2(e.xi,-e.yi)

func follow(j,e,n,steps):
    var t=tracks[j]
    var src=game.sprites[j if j<12 else Entity.Slot.REFEREE]
    if not src.visible:
        t.fresh=true
        t.piece=-1
        return
    var f=int(e.frame)
    var real=spot(e)
    var pools=stage.baseline.pools[j]
    var at=src.position+stage.lead(j if j<12 else Entity.Slot.REFEREE)
    var both=pools[1].visible and pools[2].visible
    var left=pools[1].position if both else at
    var right=pools[2].position if both else at
    if t.fresh or real.distance_to(t.real)>HOP*maxi(steps,1):
        t.fresh=false
        t.piece=-1
        t.hot=0
        t.speed=Vector2.ZERO
        t.feet=(left+right)*.5-at
        t.pen=at+t.feet
    elif steps>0:
        t.speed=t.speed.lerp((real-t.real)/steps,.5)
        t.feet=t.feet.lerp((left+right)*.5-at,.2)
        if j<12 and e.line_slot!=0:
            if f<160:spray(t,f,left,right,n)
            elif f!=t.frame and landed(f) and not landed(t.frame):board(real)
        t.pen=t.pen.lerp(at+t.feet,1.-pow(.68,n))
        mark(t,f,t.pen)
    elif steps==0:return
    t.real=real
    t.frame=f
    t.boots[0]=left
    t.boots[1]=right

func landed(f)->bool:
    return (f>=272 and f<344) or f==947 or f==910

func spray(t,f,left,right,n):
    var v=t.speed.length()
    if f>=144:
        # The whole edge scrapes: a fan the way he was going.
        if v<.22:return
        for k in n:
            var part=(k+1.)/n
            var by=shown-(n-1-k)
            for i in 2:
                var boot=t.boots[i].lerp(left if i==0 else right,part)
                for c in int(v*6.+dice.randf()):flake(boot,t.speed*1.25,v,1.0,by,dice.randf_range(16,27))
                if dice.randf()<v*.8:puff(boot,t.speed*.9,dice.randf_range(6.,10.)*minf(1.,.5+v*.5),by)
        return
    if f>=80 and f<=95:
        if f!=t.frame:t.hot=9
        if v<1.05 or t.hot<=0:return
        for k in n:
            var part=(k+1.)/n
            var by=shown-(n-1-k)
            for i in 2:
                var boot=t.boots[i].lerp(left if i==0 else right,part)
                for c in int(v*1.3+dice.randf()):flake(boot,t.speed*.8,v,.7,by,dice.randf_range(14,23))
                if dice.randf()<.22:puff(boot,t.speed*.6,dice.randf_range(4.5,7.),by)
        t.hot-=n
        return
    # One skate pushes on every other picture of the stride.
    if f<80 and f!=t.frame and (f%5==1 or f%5==3) and v>.95:
        var boot=left if f%5==1 else right
        for c in 4:flake(boot,-t.speed*.45,v*.7,.9,shown,dice.randf_range(12,19))
        puff(boot,-t.speed*.2,4.2,shown)

func flake(boot,way,v,fan,by,life):
    var off=dice.randf_range(-1,1)
    var out=way.rotated(off*fan)*dice.randf_range(.35,1.35)*(1.15-.35*absf(off))
    # Seen from above at a slant: what flies up or down the screen looks shorter.
    out.y*=.8
    var from=boot+Vector2(dice.randf_range(-2.2,2.2),dice.randf_range(-.9,.6))
    var size=dice.randf_range(.8,1.4) if dice.randf()<.65 else dice.randf_range(1.5,2.4)
    snow.add(by,Transform2D(0,from),Color(fposmod(by,256.),out.x,out.y,dice.randf_range(.12,.5)*minf(1.,.45+v*.5)),
        Color(dice.randf(),life,size,0))

func puff(boot,way,size,by):
    way=way.rotated(dice.randf_range(-.6,.6))
    snow.add(by,Transform2D(0,boot+Vector2(dice.randf_range(-1.5,1.5),-.6)),Color(fposmod(by,256.),way.x,way.y*.8,.12),
        Color(dice.randf(),dice.randf_range(15,24),size,1))

# A piece of the mark grows with him until it is long enough for the next one.
func mark(t,f,feet):
    var v=t.speed.length()
    var scrape=f>=144 and f<160
    if landed(f) or v<.08:
        t.piece=-1
        return
    if t.piece<0 or t.scrape!=scrape or time-t.since>120:
        # Joined to the last piece while he keeps skating.
        t.from=feet
        t.piece=-1
    var way=feet-t.from
    var length=way.length()
    if length<1.2:
        if t.piece<0:
            t.scrape=scrape
            t.since=time
            t.piece=CUTS
        return
    var wide=8.6 if scrape else 4.8
    # A little over both ends, so that a bend leaves no gap.
    var place=Transform2D(way*(1.+.3/length),way.orthogonal()/length*wide,t.from+way*.5)
    if t.piece==CUTS:
        # Weight goes from one skate to the other with each push.
        var push=f%5 if f<80 else 0
        var one=1. if push==1 or push==2 else (.15 if push else .7)
        var other=1. if push>2 else (.15 if push else .7)
        t.look=Color(dice.randf(),length,wide,clampf(v*1.3,.35,1.))
        t.piece=marks.add(shown,place,Color(fposmod(shown,2048.),float(scrape),one,other),t.look)
    else:
        t.look.g=length
        marks.change(t.piece,place,t.look)
    if length>=(SCRAPE if scrape else STRETCH):
        t.from=feet
        t.since=time
        t.piece=CUTS

func reflect():
    for j in 12:
        var s=mirrors[j]
        var child=stage.painted[j]
        var src=game.sprites[j]
        s.visible=child.visible and src.visible
        if not s.visible:continue
        var pools=stage.baseline.pools[j]
        var wide=.62
        var feet=src.position+stage.lead(j)
        if pools[1].visible and pools[2].visible:
            wide=clampf(absf(pools[1].position.x-pools[2].position.x)*.045+.42,.5,1.)
            feet=(pools[1].position+pools[2].position)*.5
        var live=stage.illustrated.live if stage.illustrated!=null else null
        if live!=null and live.laid.has(j):
            s.visible=false     # nothing of a man who lies hangs below him
            continue
        s.position=feet+Vector2(0,-3)
        s.scale=Vector2(wide,.44)
        var shirt=child.material.get_shader_parameter("body_color")
        if shirt==null:shirt=Color(.4,.5,.6)
        # A white shirt darkens white ice a little too.
        shirt=shirt.lerp(Color(.22,.36,.56),.35)
        shirt.a=.26
        s.modulate=shirt

# The puck lies on this spot in the net after a goal, in a recorded picture too. The match
# puts it there as well when the goal does not count: after the whistle, for an offside, on a
# delayed penalty (Rules.score_goal). The net gives either way; only the lamp tells of a goal.
func goal(e,steps,lamp):
    var at=Vector2(e.xi,e.yi)
    var inside=absi(e.xi)==6 and absi(e.yi)==240
    var i=int(e.yi<0)
    if inside and not netted and steps>0 and e.zi<=12:
        ripple[i]=time
        untold=true
        stage.baseline.nets[i].set_shader_parameter("dent",Vector2((121. if i else 124.5)+clampf(puck.x if absf(puck.x)<18. else at.x,-15.,15.)*5.,96. if i else 84.))
    elif not inside and netted:
        for k in 2:settle(k)
    if not inside:untold=false
    if untold and lamp:
        untold=false
        if stage.goal!=null:stage.goal.scored(i,time,kind!=0)
    netted=inside
    puck=at

func settle(i):
    if ripple[i]<0.:return
    ripple[i]=-1.
    stage.baseline.nets[i].set_shader_parameter("bulge",0.)

# A hit that ends on the boards. The bowl holds the glass of three sides, the near end has its own.
func board(real):
    var side=absf(real.x)>132.
    if not side and absf(real.y)<244.:return
    still()
    var near=real.y>244. and not side
    var layer=game.hd_glass if near else stage.pack.bowl.layer
    if not is_instance_valid(layer):return
    shook=layer
    rest=layer.position
    shake=time
    shove=Vector2(signf(real.x),0) if side else Vector2(0,signf(real.y))

func still():
    if shook!=null and is_instance_valid(shook):shook.position=rest
    shook=null

func rattle():
    for i in 2:
        if ripple[i]<0.:continue
        var t=shown-ripple[i]
        if t>RIPPLE:
            settle(i)
            continue
        var mat=stage.baseline.nets[i]
        t=maxf(t,0.)
        mat.set_shader_parameter("bulge",26.*exp(-t*.055)*(1.-t/RIPPLE)*smoothstep(0.,2.,t))
        mat.set_shader_parameter("beat",t)
    if shook==null:return
    var t=maxf(shown-shake,0.)
    if t>=SHAKE or not is_instance_valid(shook):
        still()
        return
    # Two pixels of the screen, whatever its size.
    var pixel=1./maxf(.01,game.picture.scale()*game.picture.fine)
    shook.position=rest+shove*2.*pixel*cos(t*1.35)*(1.-t/SHAKE)
