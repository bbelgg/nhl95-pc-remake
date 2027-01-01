extends RefCounted
# The goal: a red light behind the net, the home crowd on its feet, boards in the
# team's colors, a wipe across the picture, a closer camera on the scorer and a card
# with his name in place of the arena's pixel screen. Reads the match and the
# finished picture, never writes to the match. The clock is the one of ice.gd, so a
# pause holds everything.
const HdScore := preload("res://view/hd/HdScore.gd")
const Faces := preload("res://view/hd/faces.gd")
const PORTRAIT := Vector2(480,528)     # the scorer's photo: CARD in tools/faces/faces.swift
const PORTRAIT_TALL := 300.
const LIGHT := 380.0        # steps the light turns for the home team
const LIGHT_AWAY := 170.0
const WIPE := 40.0          # when the wipe starts
const IN := 13.0            # it covers the picture
const HOLD := 40.0
const OUT := 15.0
const ZOOM := 1.7
const PUSH := .22           # the slow push in
const PUSH_STEPS := 420.0
const HOME_AGAIN := 46.0    # steps back to the match's own camera
# Where the lights stand, in rink pixels: behind the far and the near end.
const LAMPS := [Vector2(192,37),Vector2(192,581)]
# The original's own lamp, a small picture in the slot of the puck's shadow. The match
# turns it on and off, on tape too.
const OLD_LAMP := [554,567]

# Block letters, one high. The pieces overlap; the lines around them are smooth.
const T := .27
const U := .24
const W := .80
const LETTERS := {
    "G":[W,[[[.15,0],[W-.15,0],[W,.15],[W,.36],[W-T,.36],[W-T,U],[T,U],[T,1-U],[W-T,1-U],[W-T,.66],[.45,.66],[.45,.45],[W,.45],[W,.85],[W-.15,1],[.15,1],[0,.85],[0,.15]]],
        [[[.15,0],[W-.15,0],[W,.15],[W,.36],[W-T,.36],[W-T,U],[T,U],[T,1-U],[W-T,1-U],[W-T,.66],[.45,.66],[.45,.45],[W,.45],[W,.85],[W-.15,1],[.15,1],[0,.85],[0,.15]]]],
    "O":[W,[[[.15,0],[W*.5+.01,0],[W*.5+.01,U],[T,U],[T,1-U],[W*.5+.01,1-U],[W*.5+.01,1],[.15,1],[0,.85],[0,.15]],
            [[W*.5,0],[W-.15,0],[W,.15],[W,.85],[W-.15,1],[W*.5,1],[W*.5,1-U],[W-T,1-U],[W-T,U],[W*.5,U]]],
        [[[.15,0],[W-.15,0],[W,.15],[W,.85],[W-.15,1],[.15,1],[0,.85],[0,.15]],[[T,U],[W-T,U],[W-T,1-U],[T,1-U]]]],
    "A":[W,[[[.15,0],[W-.15,0],[W,.15],[W,.25],[0,.25],[0,.15]],[[0,.24],[T,.24],[T,1],[0,1]],[[W-T,.24],[W,.24],[W,1],[W-T,1]],[[T-.01,.49],[W-T+.01,.49],[W-T+.01,.73],[T-.01,.73]]],
        [[[.15,0],[W-.15,0],[W,.15],[W,1],[W-T,1],[W-T,.73],[T,.73],[T,1],[0,1],[0,.15]],[[T,.25],[W-T,.25],[W-T,.49],[T,.49]]]],
    "L":[.72,[[[0,0],[T,0],[T,1-U],[.72,1-U],[.72,1],[0,1]]],[[[0,0],[T,0],[T,1-U],[.72,1-U],[.72,1],[0,1]]]],
}
const GAP := .10
static var glyphs := {}

var game
var stage
var card := Node2D.new()        # over the picture, under the scoreboard
var glow := Sprite2D.new()      # the light on the ice
var lamps := []
var sign := Node2D.new()        # the word on the far boards
var bold := FontVariation.new()
var heavy := FontVariation.new()

var end := -1                   # the net with the puck, 0 the far one
var team := -1
var since := 1e6                # steps since the goal, as shown
var born := -1e6
var recorded := false           # a goal on tape: light and crowd only
var kept := []
var warm := 8                   # first pictures: the letters and the shader get ready unseen
var show := 0.0                 # how much of the house's show is on
var clock := 0.0

var weight := 0.0               # of the goal camera
var closing := -1.0             # when it started back
var focus := Vector2.ZERO
var seen := -1.0
var push := 0.0
var last_base := Vector2.ZERO
var slide := 0.0                # the card
var hold := []                  # what the card says while it leaves
var lit := false
var dyes := [null,null]         # the colors of both teams
var named := true               # the names are on the ice

func _init(host,adapter):
    game=host
    stage=adapter
    for font in [bold,heavy]:font.base_font=ThemeDB.fallback_font
    bold.variation_embolden=.45
    heavy.variation_embolden=.95
    heavy.variation_transform=Transform2D(Vector2(1,.18),Vector2(0,1),Vector2.ZERO)
    card.name="GoalCard"
    card.z_index=95
    card.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
    card.draw.connect(paint)
    game.panel_view.get_parent().add_child(card)
    glow.name="GoalLight"
    glow.texture=ImageTexture.create_from_image(Image.create_from_data(1,1,false,Image.FORMAT_RGB8,PackedByteArray([255,255,255])))
    glow.centered=false
    glow.scale=Vector2(384,592)
    glow.z_index=-405
    glow.material=ShaderMaterial.new()
    glow.material.shader=preload("res://view/hd/beacon.gdshader")
    glow.visible=false
    game.world.add_child(glow)
    sign.name="GoalBoards"
    sign.z_index=-999
    sign.visible=false
    sign.draw.connect(boards)
    game.world.add_child(sign)
    for i in 2:
        var lamp=Node2D.new()
        lamp.name="GoalLamp%d"%i
        lamp.position=LAMPS[i]
        lamp.z_index=4001 if i else -997
        lamp.draw.connect(bulb.bind(lamp,i))
        game.world.add_child(lamp)
        lamps.append(lamp)

func release():
    if game!=null and is_instance_valid(game):
        game.picture.close_up=1.0
        if is_instance_valid(game.panel_view):game.panel_view.covered=false
    for node in [card,glow,sign]+lamps:
        if is_instance_valid(node):node.queue_free()
    lamps.clear()
    game=null
    stage=null

static func burning(old)->bool:
    return old.frame>=OLD_LAMP[0] and old.frame<=OLD_LAMP[1]

# A goal: the puck rests in a net and the lamp is on (ice.gd). The far net is 0.
func scored(net:int,at:float,tape:bool):
    end=net
    born=at
    recorded=tape
    team=int(net==1)^int(game.sim.ends_switched)

# The match stops for a replay and goes on with the celebration after it.
func keep():
    kept=[end,team,since] if not recorded and born>-1e5 else []

func resume(at:float):
    if kept.is_empty():return
    end=kept[0]
    team=kept[1]
    born=at-kept[2]
    recorded=false
    kept=[]

func forget():
    born=-1e6
    since=1e6
    end=-1
    weight=0.
    house(0.)

func off():
    forget()
    weight=0.
    closing=-1.
    slide=0.
    game.picture.close_up=1.0
    game.panel_view.covered=false
    card.visible=false
    if not named:game.overlay.visible=true
    named=true
    for lamp in lamps:lamp.visible=false

func sync(now:float):
    clock=now
    var sim=game.sim
    since=now-born
    var old=game.picture.entities[Entity.Slot.SHADOW]
    var burns=burning(old)
    # A guess of the online match that did not hold (the lamp is off again), or the next faceoff.
    if not recorded and born>-1e5 and since>4. and (not sim.play_stopped or since<60. and not burns):forget()
    var home=team==0
    var until=LIGHT if home else LIGHT_AWAY
    if burns:
        game.sprites[Entity.Slot.SHADOW].visible=false
        end=int(old.yi<0)
    for lamp in lamps:lamp.visible=true
    if burns or lit:
        for lamp in lamps:lamp.queue_redraw()
    lit=burns
    var on=burns and since>=0. and since<until
    glow.visible=on
    if on:
        glow.material.set_shader_parameter("lamp",LAMPS[end])
        glow.material.set_shader_parameter("turn",since*.15)
        glow.material.set_shader_parameter("power",smoothstep(0.,5.,since)*(1.-smoothstep(until-50.,until,since)))
    # The house plays along for its own team only.
    var party=0.
    if home and since>=0.:
        party=smoothstep(6.,34.,since)*(1.-smoothstep(560.,680.,since))
    house(party)
    var panel=announced()
    # Until it has closed: its last steps are no goal any more.
    game.panel_view.covered=panel or (game.panel_view.covered and game.sim.panel>=InfoPanel.HELD)
    if panel:hold=words()
    slide=clampf(slide+(1. if panel else -1.6)*maxf(now-seen,0.)/22.,0.,1.) if seen>=0. else 0.
    if game.picture.kind==game.picture.REPLAY:slide=0.
    seen=now
    card.visible=game.panel_view.visible and (slide>0. or wiping()>=0.)
    if card.visible:card.queue_redraw()
    if warm>0:
        warm-=1
        card.visible=true
        card.queue_redraw()
        if not on:
            glow.material.set_shader_parameter("power",0.)
            glow.visible=true
    # No names, and no arrows to those the closer camera leaves out.
    if game.picture.close_up>1.02:
        game.overlay.visible=false
        for m in 3:
            if game.marker_on[m]<0:game.markers[m].visible=false
        named=false
    elif not named:
        game.overlay.visible=true
        named=true

func wiping()->float:
    var u=since-WIPE
    return u if not recorded and u>=0. and u<IN+HOLD+OUT else -1.

# The screen over the ice tells of a goal: the card does it instead.
func announced()->bool:
    var sim=game.sim
    return sim.panel>=0 and sim.panel<InfoPanel.CLOSING and sim.play_stopped and sim.ref_infraction==Rules.INF_GOAL and sim.event_rec[0]==1

# --- the house ------------------------------------------------------------------------

func house(level:float):
    if level==0. and show==0.:return
    show=level
    var colors=paints(maxi(team,0))
    var gloss=stage.gloss
    gloss.set_shader_parameter("show",show)
    gloss.set_shader_parameter("paint",colors[0])
    var stands=stage.baseline.crowd
    stands.mask.set_shader_parameter("cheer",show)
    stands.mask.set_shader_parameter("beat",fposmod(clock,4096.))
    stands.mask.set_shader_parameter("beam",light(colors[0] if colors[0].v>.25 else colors[1]))
    stands.cheer(show,clock)
    sign.visible=show>0.
    if sign.visible:sign.queue_redraw()

# A color as light: bright, whatever the cloth.
static func light(c:Color)->Color:
    if c.v<.25 or c.s<.15:return Color(.95,.97,1.)
    return Color.from_hsv(c.h,c.s*.8,1.)

# The color of the team and one that goes with it.
func paints(t:int)->Array:
    var hd=stage.pack
    var key=[str(hd.identities[t]),int(hd.jerseys[t])] if t<hd.identities.size() else []
    if dyes[t]!=null and dyes[t][0]==key:return dyes[t][1]
    var main=Color("1b2740")
    var trim=HdScore.WHITE
    if t<hd.identities.size():
        var name=str(hd.identities[t]).strip_edges().to_upper()
        var away=hd.jerseys[t]==1
        HdScore.Kit.prepare(HdAssets.root)
        var row=HdScore.Kit.recipes.find(name,away)
        var colors=HdScore.Kit.styles.KITS[name][int(away)] if row.is_empty() and HdScore.Kit.styles.KITS.has(name) else (row[3] if not row.is_empty() else [])
        var strong=[]
        for value in colors:
            var c=Color(value)
            if c.s>.45 and c.v>.2 and strong.all(func(o):return apart(o,c)>.25):strong.append(c)
        if strong.is_empty():
            for value in colors:
                if Color(value).v<.25:main=Color("15181f")
            trim=Color("b9c2ce")
        else:
            main=strong[0]
            # A yellow wall blinds, and white letters do not show on it.
            if main.get_luminance()>.5 and strong.size()>1:
                main=strong[1]
                trim=strong[0]
            elif main.get_luminance()>.5:
                # Black and gold.
                main=Color("15181f")
                trim=strong[0]
            elif strong.size()>1:trim=strong[1]
    dyes[t]=[key,[main,trim]]
    return dyes[t][1]

static func apart(a:Color,b:Color)->float:
    return absf(a.r-b.r)+absf(a.g-b.g)+absf(a.b-b.b)

func bulb(lamp,i):
    var on=lit and i==end
    var c=lamp
    var red=Color("ff2a1c") if on else Color("7a1a1c")
    if on:
        var beat=.65+.35*cos(clock*.30)
        var fade=.35+.65*(1.-smoothstep(LIGHT-50.,LIGHT,since))
        for k in 7:c.draw_circle(Vector2(0,-.6),15.-k*1.9,Color(1.,.10,.06,.075*beat*fade))
    # A glass dome on a dark foot; the mirror inside goes round.
    var ink=Color("160a12")
    c.draw_circle(Vector2(0,-1.6),3.5,ink,true,-1.,true)
    c.draw_rect(Rect2(-3.5,-1.6,7.,2.6),ink)
    c.draw_circle(Vector2(0,-1.6),2.9,red,true,-1.,true)
    c.draw_rect(Rect2(-2.9,-1.6,5.8,2.),red)
    if on:
        var round=cos(clock*.15)
        if sin(clock*.15)>-.2:c.draw_circle(Vector2(round*1.7,-1.5),1.25,Color(1.,.93,.80),true,-1.,true)
    else:c.draw_circle(Vector2(-1.,-2.6),.75,Color(1.,.85,.8,.4),true,-1.,true)
    c.draw_rect(Rect2(-4.,.6,8.,2.),Color("2b3750"))
    c.draw_rect(Rect2(-4.,.6,8.,.5),Color("6d7f9f"))

# "GOAL" rolls along the straight part of the far boards.
func boards():
    var colors=paints(maxi(team,0))
    var ink=Color.WHITE
    var tall=5.8
    var step=52.
    var x=-fposmod(clock*.55,step)
    while x<216.:
        var at=x
        for mark in "GOAL":
            var w=LETTERS[mark][0]*tall
            var a=smoothstep(0.,10.,at)*(1.-smoothstep(182.-w,192.-w,at))
            if a>.01:letter(sign,mark,Transform2D(Vector2(tall,0),Vector2(-tall*.14,tall),Vector2(96+at,45.1)),Color(ink,a*show),.12)
            at+=w+GAP*tall
        var gap=smoothstep(0.,10.,at+5.)*(1.-smoothstep(176.,186.,at+5.))
        if gap>.01:sign.draw_rect(Rect2(96+at+4.,47.2,8.,1.6),Color(light(colors[1]),gap*show))
        x+=step

# --- the camera -----------------------------------------------------------------------

# Who scored, while he and his men celebrate.
func hero()->int:
    var sim=game.sim
    if team<0 or not sim.play_stopped or sim.intermission_camera or sim.period_over!=0:return -1
    if sim.ref_infraction!=Rules.INF_GOAL and since>60.:return -1
    var first=-1
    var who=sim.teams[team].carrier_history[0]&0xff
    for j in range(team*6,team*6+6):
        var e=sim.entities[j]
        if e.state()!=Entity.State.CELEBRATE or not e.on_ice():continue
        if e.roster_idx==who:return j
        if first<0 or j==sim.last_shooter:first=j
    return first

# Main asks before it places the world: the view's origin, and game.picture.close_up.
func look(base:Vector2)->Vector2:
    var jump=base.distance_to(last_base)>40.
    last_base=base
    var j=-1
    if game.picture.kind==game.picture.LIVE:
        if stage.active and not recorded and born>-1e5 and since>=WIPE+IN:j=hero()
    elif weight>0.:
        weight=0.
    var steps=clampf(clock-push,0.,8.)
    push=clock
    if j>=0:
        var at=place(j)
        if weight<=0.:focus=at
        else:focus=focus.lerp(at,1.-exp(-steps*.055))
        weight=1.
        closing=-1.
    elif weight>0.:
        if closing<0.:closing=clock
        weight=1.-smoothstep(0.,HOME_AGAIN,clock-closing)
        if jump:weight=0.
    if weight<=0.:
        game.picture.close_up=1.0
        return base
    var zoom=ZOOM+PUSH*smoothstep(0.,PUSH_STEPS,since-WIPE-IN)
    game.picture.close_up=pow(zoom,weight)
    # The middle of the picture goes, not its corner.
    var full=game.picture.room
    var room=full/game.picture.close_up
    # His skates stand above the card.
    var want=focus-Vector2(.5,.55)*full/zoom
    want=(want+.5*full/zoom).lerp(base+.5*full,1.-weight)-.5*room
    return want.clamp(Vector2.ZERO,Vector2(game.RINK_W,game.RINK_H)-room)

# The scorer, and a little of those who come to him.
func place(j:int)->Vector2:
    var ents=game.sim.entities
    var own=spot(j)
    var sum=Vector2.ZERO
    var n=0
    for k in range(team*6,team*6+6):
        if k!=j and ents[k].state()==Entity.State.CELEBRATE and spot(k).distance_to(own)<75.:
            sum+=spot(k)
            n+=1
    return own if n==0 else own.lerp(sum/n,.35)

func spot(j:int)->Vector2:
    var g=game.picture.glide.entity(j)
    return Vector2(g.x+game.WORLD_X,game.WORLD_Y-g.y)

# --- the wipe and the card ------------------------------------------------------------

static func letter(c:CanvasItem,mark:String,at:Transform2D,color:Color,line:float):
    if not glyphs.has(mark):
        var parts=[]
        for kind in [1,2]:
            var list=[]
            for points in LETTERS[mark][kind]:
                var out=PackedVector2Array()
                for p in points:out.append(Vector2(p[0],p[1]))
                if kind==2:out.append(out[0])
                list.append(out)
            parts.append(list)
        glyphs[mark]=parts
    for shape in glyphs[mark][0]:c.draw_colored_polygon(at*shape,color)
    if color.a>.99:
        for shape in glyphs[mark][1]:c.draw_polyline(at*shape,color,line,true)

static func word(c:CanvasItem,text:String,at:Vector2,tall:float,lean:float,color:Color,line:=2.):
    var x=at.x
    for mark in text:
        letter(c,mark,Transform2D(Vector2(tall,0),Vector2(-tall*lean,tall),Vector2(x+tall*lean,at.y)),color,line)
        x+=(LETTERS[mark][0]+GAP)*tall

static func width_of(text:String,tall:float)->float:
    var w=-GAP
    for mark in text:w+=LETTERS[mark][0]+GAP
    return w*tall

# A slanted plate with smooth sides.
static func plate(c:CanvasItem,x0:float,x1:float,y0:float,y1:float,lean:float,color:Color):
    var d=(y1-y0)*lean
    var p=PackedVector2Array([Vector2(x0+d,y0),Vector2(x1+d,y0),Vector2(x1,y1),Vector2(x0,y1)])
    c.draw_colored_polygon(p,color)
    if color.a>.99:
        c.draw_line(p[0],p[3],color,2.,true)
        c.draw_line(p[1],p[2],color,2.,true)

# What the arena's screen would say, from the same record.
func words()->Array:
    var sim=game.sim
    var r=sim.event_rec
    var t=int(r[1])&1
    var men=sim.teams[t]
    var p=int(r[2])
    var kind="GOAL"
    if r[5]&2:kind="SHORT-HANDED GOAL"
    elif r[5]&4:kind="POWER PLAY GOAL"
    if r[5]&8:kind="EMPTY NET GOAL"
    var helpers=[]
    for i in [3,4]:
        if r[i]!=0xff and r[i]<men.last_names.size():helpers.append(("%s. %s"%[str(men.first_names[r[i]]).left(1),men.last_names[r[i]]]).to_upper())
    var when="%s %d:%02d"%[["1ST","1ST","2ND","3RD"][r[6]] if r[6]<4 else "OT",r[7],r[8]]
    var tally=men.stat(p,Team.ST_GOALS) if p<0x19 else 1
    if sim.no_stats:tally=1
    if tally==3:kind="HAT TRICK"
    elif tally>1:kind+="  ·  %s OF THE NIGHT"%["","","2ND","3RD","4TH","5TH","6TH"][tally] if tally<7 else ""
    return [t,str(men.first_names[p]).to_upper()+" " if p<28 else "",str(men.last_names[p]).to_upper() if p<28 else "",
        str(men.numbers[p]) if p<28 else "",kind,when,"ASSISTS  "+", ".join(helpers) if not helpers.is_empty() else "UNASSISTED",
        Faces.photo("%s %s"%[men.first_names[p],men.last_names[p]],men.info) if p<28 else null]

static func soft(x:float)->float:
    x=clampf(x,0.,1.)
    return 1.-pow(1.-x,3.)

func say(font:Font,x:float,y:float,text:String,size:int,color:Color,align:=HORIZONTAL_ALIGNMENT_LEFT,width:=-1.):
    card.draw_string(font,Vector2(x,y),text,align,width,size,color)

func paint():
    if game==null:return
    if warm>0:
        var signs="ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-', "
        card.draw_set_transform(Vector2(-5000,-5000),0,HdPack.UNIT)
        for row in [[heavy,84],[bold,54],[bold,34],[bold,32]]:say(row[0],0.,0.,signs,row[1],Color.WHITE)
    var view=game.picture.room*game.picture.fit
    var k=view.x/1920.
    var h=view.y/k
    var frame=Transform2D(Vector2(k,0),Vector2(0,k),game.picture.corner)
    card.draw_set_transform_matrix(frame)
    if slide>0. and not hold.is_empty():tell(h)
    var u=wiping()
    if u>=0.:sweep(u,h)
    card.draw_set_transform_matrix(Transform2D.IDENTITY)

func tell(h:float):
    var t:int=hold[0]
    var colors=paints(t)
    var open=soft(slide*1.5)
    var text=smoothstep(.45,.9,slide)
    var x=150.
    var y1=h-46.
    var y0=y1-206.
    var lean=.16
    # The plate rolls out from the crest.
    var last=heavy.get_string_size(hold[2],HORIZONTAL_ALIGNMENT_LEFT,-1,84).x+bold.get_string_size(hold[1],HORIZONTAL_ALIGNMENT_LEFT,-1,54).x
    var row=bold.get_string_size(hold[6],HORIZONTAL_ALIGNMENT_LEFT,-1,34).x
    var long=maxf(maxf(last+210.,row+60.),760.)
    var x1=x+250.+long*open
    plate(card,x+16.,x1+16.,y0+10.,y1+10.,lean,Color(0.,.02,.06,.28*open))
    plate(card,x+200.,x1,y0,y1,lean,Color("101828"))
    plate(card,x+200.,x1,y0,y0+48.,lean,colors[0])
    plate(card,x1-14.,x1,y0,y1,lean,colors[1])
    # His photo, taller than the card, or the crest on white ice blue.
    var shut=soft(slide*2.4)
    var photo:Texture2D=hold[7]
    var top=y0-12. if photo==null else y1+8.-PORTRAIT_TALL
    plate(card,x+250.*(1.-shut),x+250.,top,y1+8.,lean,Color("e9eef7") if photo==null else colors[0])
    if photo!=null:portrait(photo,x,x+250.*(1.-shut),x+238.,top,y1+8.,lean)
    if photo!=null:plate(card,x+250.*(1.-shut)-5.,x+250.*(1.-shut),top,y1+8.,lean,colors[1])
    plate(card,x+238.,x+250.,top,y1+8.,lean,colors[0] if photo==null else colors[1])
    if photo==null and shut>.6:
        var crest=Vector2(214,166)*shut
        card.draw_texture_rect(stage.pack.crests[t],Rect2(Vector2(x+136.,(y0+y1)*.5-2.)-crest*.5,crest),false,Color(1,1,1,smoothstep(.6,1.,shut)))
    if text<=0.:return
    var left=x+292.
    var ink=Color(1,1,1,text)
    say(bold,left+14.,y0+36.,hold[4],32,ink)
    say(bold,left,y0+36.,hold[5],32,ink,HORIZONTAL_ALIGNMENT_RIGHT,x1-left-30.)
    var push=(1.-text)*40.
    var trim=light(colors[1]) if colors[1].s>.2 else Color("b9c6dd")
    trim.a=text
    say(heavy,left-6.-push,y0+133.,hold[3],84,trim)
    var n=heavy.get_string_size(hold[3],HORIZONTAL_ALIGNMENT_LEFT,-1,84).x
    say(bold,left+n+22.-push,y0+133.,hold[1],54,Color(.86,.90,.96,text))
    n+=bold.get_string_size(hold[1],HORIZONTAL_ALIGNMENT_LEFT,-1,54).x
    say(heavy,left+n+22.-push,y0+133.,hold[2],84,ink)
    say(bold,left-14.,y0+187.,hold[6],34,Color(.74,.80,.90,text))

# The part of the photo from a to b that is out already. It stands upright behind the slant.
func portrait(photo:Texture2D,x:float,a:float,b:float,y0:float,y1:float,lean:float):
    if b-a<2.:return
    var d=(y1-y0)*lean
    var tall=y1-y0
    var wide=maxf(b-x+d,tall*PORTRAIT.x/PORTRAIT.y)
    var shown=Vector2(wide,wide*PORTRAIT.y/PORTRAIT.x)
    var from=Vector2((x+b+d-wide)*.5,y0-(shown.y-tall)*.4)
    var p=PackedVector2Array([Vector2(a+d,y0),Vector2(b+d,y0),Vector2(b,y1),Vector2(a,y1)])
    var uv=PackedVector2Array()
    for q in p:uv.append((q-from)/shown)
    card.draw_colored_polygon(p,Color.WHITE,uv,photo)

func sweep(u:float,h:float):
    var colors=paints(team)
    var main:Color=colors[0]
    var trim:Color=colors[1]
    var lean=.32
    var slant=h*lean
    var full=1920.+slant+260.
    # It comes from the left and leaves to the right.
    var head=-slant-200.+full*soft(u/IN)
    var tail=-slant-200.+(full+260.)*pow(clampf((u-IN-HOLD)/OUT,0.,1.),1.7) if u>IN+HOLD else -slant-400.
    plate(card,tail-70.,head+150.,0.,h,lean,Color("0b1220"))
    plate(card,tail-34.,head+104.,0.,h,lean,trim)
    plate(card,tail,head+60.,0.,h,lean,main.darkened(.30))
    # Broad beams and fine lines, like the crowd's ink.
    for i in 9:
        var x=float(i)*300.-420.+u*2.4
        var a=maxf(x,tail)
        var b=minf(x+130.,head+60.)
        if b>a:plate(card,a,b,0.,h,lean,Color(main.lightened(.05 if main.v>.3 else .16),.55))
    for i in 40:
        var x=float(i)*62.-420.-u*1.1
        if x>tail and x+7.<head+60.:plate(card,x,x+7.,0.,h,lean,Color(0.,.01,.05,.16))
    var come=soft((u-5.)/13.)
    if come<=0.:return
    var gone=pow(clampf((u-IN-HOLD+3.)/OUT,0.,1.),2.)
    var drift=u*.9-60.+gone*2300.-(1.-come)*760.
    var tall=minf(h*.38,370.)
    var w=width_of("GOAL",tall)
    var crest=Vector2(1.29,1.)*tall*1.12
    var x=(1920.-w-crest.x-70.)*.5+drift
    var y=(h-tall)*.5-14.
    # A white disc keeps every crest clear of the color.
    var middle=Vector2(x+crest.x*.5,y+tall*.5)
    card.draw_circle(middle,tall*.66,Color("0b1220"))
    card.draw_circle(middle,tall*.62,Color("eef2f9"))
    card.draw_arc(middle,tall*.62,0.,TAU,72,trim,10.,true)
    crest*=.80
    card.draw_texture_rect(stage.pack.crests[team],Rect2(middle-crest*.5,crest),false)
    x+=crest.x/.80+70.
    word(card,"GOAL",Vector2(x+16.,y+16.),tall,.20,Color("0b1220"),3.)
    word(card,"GOAL",Vector2(x,y),tall,.20,Color.WHITE,3.)
    var city=str(game.sim.teams[team].title_name).to_upper()
    say(heavy,x-10.,y+tall+102.,city,84,Color.WHITE)
