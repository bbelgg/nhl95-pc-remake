shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, ambient_light_disabled, fog_disabled, skip_vertex_transform;
// The live skater (live.gd): one model of rigid parts for every man, posed here.
// Colors are painted in the four flat steps of the illustrated players, straight on
// the model. Every man has his own tile of one picture.
#define PAINT
#define TINT
#include "kit.gdshaderinc"
uniform sampler2D poses : filter_nearest, repeat_disable;  // 18 parts x 4 texels a pose
uniform sampler2D now : filter_nearest, repeat_disable;    // one row a man: see live.gd
uniform int slot;
uniform vec4 tile;      // center of his tile and its half size, in clip space
uniform vec2 span;      // half the size of a tile in rink units
uniform vec2 pivot;     // his place on the ice, from the center of the tile
uniform bool keeper=false; // the goalie's model
uniform bool official=false; // the referee: no stick, his own clothes
uniform bool suit=false; // the man who brings the Cup: an official's body, in a suit and shoes
uniform float build=1.;      // how thick his body and limbs are
uniform bool visor=true;     // some play without: see live.gd
uniform float density;  // pixels a rink unit
uniform bool own_face=false; // his own face, hair and skin, from a photo: see faces.gd
uniform sampler2D face : filter_linear_mipmap, repeat_disable;
uniform vec3 skin_color=vec3(.975,.745,.585);
uniform vec3 hair_color=vec3(.26,.155,.09);
uniform vec3 brow_color=vec3(.05,.05,.09);
uniform vec3 iris_color=vec3(.05,.05,.09);
uniform vec4 look=vec4(0.);   // how he differs from the usual, -2 to 2: wide face, jaw, long chin, wide eyes
uniform vec4 gaze=vec4(0.);   // open eyes, how much higher the brows are, how they slope outwards, dark brows
uniform float locks=0.;       // hair below the helmet: 0 short, 1 to the shoulders
uniform bool own_mask=false; // a goalie's own mask, from a photo: see masks.gd
uniform sampler2D mask_page : filter_linear_mipmap, repeat_disable;
uniform bool birdcage=false; // no mask: a helmet with a cage
uniform vec4 shell_color=vec4(0.);   // of the mask where no photo shows it, or of the helmet. Without one (alpha 0) the team's
uniform vec4 cage_color=vec4(.80,.85,.92,1.);
// The picture of a mask (tools/masks.gd has the same numbers): the middle looks ahead and up, as far as AROUND from there at its edge.
const vec3 MASK_SIZE=vec3(2.8,3.35,3.2);
const float AHEAD=.5;
const float AROUND=2.;
const float LIFT=.26;         // a skater's chin up when he faces the stands, who look down on him
const vec3 BLACK=vec3(.105,.115,.15);   // the referee's trousers and stripes, as in his still signals
const float OVER=2.6;   // how far, in rink units towards the ice
const float BELT=1.25;   // of the referee, above his hips
const int COLS = 28;    // poses in a row of the texture

const int TORSO=0,SLEEVE=1,CUFF=2,SOCK=3,PANTS=4,HELMET=5,SKIN=6,HAIR=7,INK=8,GLOVE=9,PALM=10,BOOT=11,STEEL=12,WOOD=13,TAPE=14,VISOR=15,LACE=16,PAD=17,MASK=18,MITT=19;
const vec3 NAVY=vec3(.015,.031,.102);

varying flat int role;
varying flat int part_id;
varying flat float hull;
varying vec3 at;        // in the part's own rest coordinates
varying vec3 shape;     // normal, toward the camera is +z
varying vec2 inside;    // place in the tile, -1..1
varying flat float tall;     // how much of him stands up straight
varying flat float facing;  // how far the sleeve number moves round the arm to be seen

mat4 bone(int pose, int part) {
    ivec2 base = ivec2((pose%COLS)*72 + part*4, pose/COLS);
    return mat4(texelFetch(poses,base,0),texelFetch(poses,base+ivec2(1,0),0),
                texelFetch(poses,base+ivec2(2,0),0),texelFetch(poses,base+ivec2(3,0),0));
}

const vec3 UP = vec3(0.,.854,.52);
const vec3 FOOT = vec3(.5,-.5,0.);  // as in live.gd
// Turned about the upright through his place, clockwise as seen from above.
vec3 spun(vec3 v, vec2 by) { return v*by.x-cross(UP,v)*by.y+UP*dot(UP,v)*(1.-by.x); }
vec3 leant(vec3 v, vec4 q) { return v+2.*cross(q.xyz,cross(q.xyz,v)+q.w*v); }

mat4 posed(int part) {
    mat4 m = mat4(0.);
    vec3 size = vec3(0.);
    for (int g=0;g<2;g++) {
      vec4 which = texelFetch(now,ivec2(g*39,slot),0);
      vec4 share = texelFetch(now,ivec2(g==0?1:39,slot),0);
      if (g==1) share = vec4(which.zw,0.,0.);
      if (dot(share,vec4(1.)) < .002) break;
      for (int i=0;i<(g==0?4:2);i++) {
        if (share[i] < .002) continue;
        mat4 b = bone(int(which[i]+.5),part);
        vec4 pair = texelFetch(now,ivec2(g==0?36+i/2:40,slot),0);
        vec2 by = (i&1)==0 ? pair.xy : pair.zw;
        for (int k=0;k<3;k++) b[k].xyz=spun(b[k].xyz,by);
        b[3].xyz=spun(b[3].xyz,by);
        vec3 o=spun(vec3(b[0].w,b[1].w,b[2].w)-FOOT,by);
        b[0].w=o.x; b[1].w=o.y; b[2].w=o.z;
        m += b*share[i];
        size += share[i]*vec3(length(b[0].xyz),length(b[1].xyz),length(b[2].xyz));
      }
    }
    // Between two poses the average of two turned parts is a little thin.
    m[0].xyz *= size.x/max(length(m[0].xyz),.001);
    m[2].xyz *= size.z/max(length(m[2].xyz),.001);
    vec4 lean = texelFetch(now,ivec2(38,slot),0);
    for (int k=0;k<4;k++) m[k].xyz=leant(m[k].xyz,lean);
    vec3 root=leant(vec3(m[0].w,m[1].w,m[2].w),lean)+FOOT;
    m[0].w=root.x; m[1].w=root.y; m[2].w=root.z;
    return m;
}

// The spine is no stick. It leaves the hips the way they are tilted and bends as much again up to the
// collar, his back round; and what the shoulders are turned from the hips goes all the way along it.
vec3 trunk(vec3 v, mat4 m, vec3 sway, inout vec3 a, inout vec3 b, inout vec3 c) {
    mat4 low=posed(0);
    float bone_long=keeper?5.9:5.64;
    vec3 neck=vec3(m[0].w,m[1].w,m[2].w)+b*bone_long;
    vec3 hips=vec3(m[0].w,m[1].w,m[2].w)-sway;
    vec3 along=neck-hips;
    float far=max(length(along),.01);
    along/=far;
    vec3 from=low[1].xyz/max(length(low[1].xyz),.001);
    float angle=acos(clamp(dot(from,along),-1.,1.));
    // Old poses have hips that point anywhere: no spine bends more than this.
    from=normalize(mix(along,from,min(1.,.50/max(angle,.001))*(1.-smoothstep(1.6,2.4,angle))));
    vec3 to=normalize(2.*dot(from,along)*along-from);
    float s=v.y/bone_long, t=clamp(s,0.,1.), u=1.-t;
    vec3 one=hips+from*far/3., two=neck-to*far/3.;
    vec3 p=hips*u*u*u+one*3.*u*u*t+two*3.*u*t*t+neck*t*t*t;
    vec3 way=normalize((one-hips)*u*u+(two-one)*2.*u*t+(neck-two)*t*t);
    vec3 wide=low[0].xyz/max(length(low[0].xyz),.001), over=a/max(length(a),.001);
    wide=dot(wide,over)>.2 ? mix(wide,over,smoothstep(0.,.85,t)) : over;
    wide=normalize(wide-way*dot(wide,way));
    vec3 ahead=cross(wide,way);
    if (dot(ahead,c)<0.) ahead=-ahead;
    a=wide*length(a); b=way*length(b); c=ahead*length(c);
    // The hem hangs, whatever way the hips are tilted.
    vec3 hangs=normalize(mix(from,UP,.55*smoothstep(.2,.7,dot(from,UP))));
    return p+a*v.x+c*v.z+(s<0. ? hangs : way)*(s-t)*far;
}

void vertex() {
    part_id = int(UV2.x+.5);
    role = int(COLOR.r*255.+.5);
    hull = COLOR.g;
    tall = texelFetch(now,ivec2(41,slot),0).x;
    vec4 state = texelFetch(now,ivec2(2,slot),0);   // mirrored, live arms, head turn, head nod
    vec4 sway = texelFetch(now,ivec2(3,slot),0);    // upper body, and how far he breathes in
    int arm = part_id>=4 && part_id<10 ? part_id-4 : (part_id>=16 ? part_id-10 : -1);
    // At full grip the hands, arms and stick already have their final transforms.
    // Skip blending up to six unused poses for every vertex of those parts.
    mat4 m = mat4(0.);
    if (arm<0 || state.y<1.) m = posed(part_id);
    if (arm>=0) {
        if (state.y>0.) {
            int x = 4+arm*4;
            mat4 l = mat4(texelFetch(now,ivec2(x,slot),0),texelFetch(now,ivec2(x+1,slot),0),
                          texelFetch(now,ivec2(x+2,slot),0),texelFetch(now,ivec2(x+3,slot),0));
            m = m*(1.-state.y)+l*state.y;
        }
    } else if (part_id>=1 && part_id<=3) {
        m[0].w += sway.x; m[1].w += sway.y; m[2].w += sway.z;
    }
    vec3 v = VERTEX;
    vec3 n = NORMAL;
    at = v;
    if (part_id==3) {
        if (role==SKIN) {
            // His own proportions. The picture is laid on by the rest place and goes with them.
            float low=smoothstep(-.9,-2.7,v.y);
            v.x*=1.+.035*look.x+.055*look.y*low;
            v.y-=.11*look.z*low;
        } else if (role==HAIR && locks>0.) {
            float down=clamp((-1.1-v.y)/2.6,0.,1.);
            v.x*=1.+locks*(.95*down*(1.-.35*down)+.05*sin(v.y*5.)*down);
            v.y-=locks*2.0*down*down;
        }
        if (birdcage && role==MASK) {
            // A helmet ends above the ears: the jaw and the neck below it are slimmer.
            float low=smoothstep(-.5,-2.4,v.y);
            v.x*=1.-.20*low;
            v.z*=v.z<0. ? 1.-.38*low : 1.-.05*low;
        }
        float c=cos(state.z), s=sin(state.z);
        v=vec3(v.x*c+v.z*s,v.y,v.z*c-v.x*s); n=vec3(n.x*c+n.z*s,n.y,n.z*c-n.x*s);
        // A head of a grown man; the older pictures had it a fifth larger.
        if (suit && role==HELMET) v*=vec3(.86,.86,.84);    // his hair
        v=v*(keeper?.86:.88)-vec3(0.,.42,0.);
        // Less when he looks up already, nothing when he shows his back or lies on the ice.
        vec3 ahead=normalize(m[2].xyz);
        float nod=state.w;
        if (!keeper && !official) nod-=LIFT*smoothstep(.05,.6,ahead.z)*(1.-smoothstep(.05,.40,dot(ahead,UP)))*smoothstep(.2,.7,dot(normalize(m[1].xyz),UP));
        c=cos(nod); s=sin(nod);
        v=vec3(v.x,v.y*c-v.z*s,v.z*c+v.y*s); n=vec3(n.x,n.y*c-n.z*s,n.z*c+n.y*s);
    }
    if (part_id==1) v.xz *= 1.+sway.w;
    // An official has his shirt tucked in: below the belt it is out of sight in the trousers.
    if (official && !suit && part_id==1) v.xz *= mix(.58,1.,smoothstep(BELT-2.3,BELT+.1,v.y));
    if (part_id<=1 || part_id>=4 && part_id<=7 || part_id>=10 && part_id<=13) v.xz *= build;
    if (!keeper && !official && (part_id==8 || part_id==9)) v *= .70;
    if (official && (part_id==8 || part_id==9)) {
        v *= .54;   // bare hands, not gloves: a fist, open, or pointing (hands.gd)
        int hand=int(COLOR.b*255.+.5);
        if (hand>0 && hand!=int(m[3].w+.5)+1) v=vec3(0.);
    }
    if (official && (part_id==6 || part_id==7) && (role==GLOVE || role==PALM)) v=vec3(0.,3.,0.);    // and no cuffs
    vec3 a=m[0].xyz,b=m[1].xyz,c=m[2].xyz;
    float ahead_of=c.z;
    vec3 p = a*v.x+b*v.y+c*v.z+vec3(m[0].w,m[1].w,m[2].w)+m[3].xyz*UV2.y;
    if (part_id==1) p=trunk(v,m,sway.xyz,a,b,c);
    float turn=atan(a.z,c.z);
    facing=turn*min(1.,(3.1416-abs(turn))/(2.14*max(abs(turn),.001)));
    // Normals of a stretched part.
    n = cross(b,c)*n.x+cross(c,a)*n.y+cross(a,b)*n.z;
    n *= sign(dot(a,cross(b,c)))/max(length(n),1e-5);
    if (state.x>.5) { p.x=1.-p.x; n.x=-n.x; }
    shape=n;
    // A sweater hangs over the trousers: the tops of the thighs give way to it, however he bends.
    if (!official && role==PANTS) p.z-=OVER*(part_id==0 ? 1. : 1.-smoothstep(1.,3.6,v.y));
    // And the trousers over the socks.
    if (!official && !keeper && role==SOCK && part_id<12) p.z-=1.1*(1.-smoothstep(4.6,5.4,v.y));
    // The end of the sleeve is behind the catching glove or in its cuff, never in the pocket.
    if (keeper && part_id==6) p.z-=3.*smoothstep(1.6,3.6,v.y);
    // Long hair lies on the shoulders and the back of the sweater, not inside it.
    if (part_id==3 && role==HAIR && !suit) p.z+=locks*smoothstep(-1.3,-2.6,VERTEX.y)*(ahead_of<0. ? 4.5 : 3.2*smoothstep(1.0,1.7,abs(VERTEX.x)));
    if (hull>0.) {
        // The keyline: the same model a little fatter and behind itself.
        vec2 d=n.xy/max(length(n.xy),.25);
        p.xy+=d*hull*.5;
        p.z-=.55;
    }
    inside=(p.xy-pivot)/span;
    vec2 screen=tile.xy+inside*tile.zw;
    POSITION=vec4(screen.x,-screen.y,clamp(p.z/90.,-.99,.99),1.);
}

// A face has no flat steps: its light is soft and its shadows are warm.
vec3 flesh(vec3 dye,float light){
    dye=mix(vec3(dot(dye,vec3(.30,.59,.11))),dye,.86);
    return dye*mix(vec3(.42,.31,.30),vec3(1.10,1.08,1.06),smoothstep(.04,.76,light));
}

// Where the photo shows what is at this place of the head. His eyes are a fifth larger than life and the brows a little farther above them:
// a face is 20 pixels wide from the stands, and they would run together.
vec2 seen_at(vec2 to){
    vec2 e=vec2(abs(to.x)-.80,to.y+.62);
    float near=1.-smoothstep(.35,1.,length(e/vec2(.75,.52)));
    e/=1.+.28*near;
    e.y-=.09*smoothstep(.12,.34,e.y)*(1.-smoothstep(.7,1.,e.y));
    return vec2((e.x+.80)*sign(to.x),e.y-.62);
}

// Eyes, brows, nose and mouth in their natural size. A photo has them already: there the eyes and brows are only made clearer, as
// some are lost behind a visor or in the shadow of a helmet.
vec3 features(vec3 dye,vec2 to){
    if (own_face) {
        // SIDE and MIDDLE of tools/faces/faces.swift: 4.8 units each way, the top at .9.
        vec2 seen=seen_at(to);
        vec4 own=textureLod(face,vec2((mirrored ? -seen.x : seen.x)/4.8+.5,(.9-seen.y)/4.8),max(log2(26.7/max(density,1.))-1.,0.));
        dye=mix(dye,own.rgb,own.a);
    }
    float dot_size=.35/max(density,1.);
    float s=abs(to.x);
    vec2 e=vec2(s-.80,to.y+.62);
    vec3 hairs=own_face ? brow_color*.85 : hair_color*.72;
    if (!own_face) {
        // The shape of a face: the sockets of the eyes, the nose, the folds beside the mouth, the chin.
        float deep=.26*(1.-smoothstep(.3,1.15,length((vec2(s,to.y)-vec2(.74,-.46))/vec2(.62,.40))));
        deep+=.20*(1.-smoothstep(.0,.17,abs(s-.31-.10*smoothstep(-1.,-1.6,to.y))))*smoothstep(-.35,-.8,to.y)*smoothstep(-1.75,-1.55,to.y);
        deep+=.44*(1.-smoothstep(.35,1.15,length(vec2(to.x/.42,(to.y+1.80)/.13))));
        deep+=.12*(1.-smoothstep(.0,.13,abs(s-.66-.22*(-1.7-to.y))))*smoothstep(-1.65,-1.8,to.y)*smoothstep(-2.5,-2.25,to.y);
        deep+=.14*(1.-smoothstep(.2,1.1,length(vec2(to.x/.48,(to.y+2.66)/.12))));
        dye*=1.-deep*vec3(.85,1.,1.);
        dye=mix(dye,dye*vec3(1.03,.90,.88),.6*(1.-smoothstep(.2,1.,length((vec2(s,to.y)-vec2(1.15,-1.45))/vec2(.55,.45)))));
        dye=mix(dye,mix(dye,hair_color,.5),.26*smoothstep(-1.75,-2.3,to.y-.25*s*s));      // shaved this morning
        dye=mix(dye,vec3(.66,.33,.31)*(.55+.45*skin_color.r),.62*(1.-smoothstep(.75,1.1,length(vec2(to.x/.52,(to.y+2.33)/.15)))));
        dye=mix(dye,vec3(.27,.11,.10),.72*(1.-smoothstep(.03,.03+dot_size*1.5,abs(to.y+2.32+.05*s*s)))*(1.-smoothstep(.42,.58,s)));
    }
    float wide=.45+.03*look.w, high=.20+.025*gaze.x;
    float lid=high*(1.-e.x*e.x/(wide*wide));                 // the edge of the upper lid, and a flatter one below
    float open=smoothstep(-dot_size,dot_size,lid-e.y)*smoothstep(-dot_size,dot_size,e.y+lid*.8)*(1.-smoothstep(wide*.85,wide*1.05,abs(e.x)));
    float much=own_face ? .85 : .95;
    dye=mix(dye,vec3(.97,.96,.95)*(.35+.65*skin_color.r),open*much);
    float ring=length(vec2(e.x,e.y-.01));
    dye=mix(dye,own_face ? iris_color*.18 : vec3(.10,.075,.065),(1.-smoothstep(.13,.13+dot_size*1.3,ring))*max(open,.35)*.95);
    float lash=(1.-smoothstep(.035,.035+dot_size*1.1,abs(e.y-lid-.04)))*(1.-smoothstep(wide*.9,wide*1.15,abs(e.x)));
    dye=mix(dye,hairs*.45,lash*(own_face ? .80 : .85));
    // The middle of a brow is where the photo has it, thinner at its outer end.
    vec2 b=vec2(s-.84,to.y+.01-.10*s-gaze.y-(gaze.z-.05)*(s-.84));
    if (!own_face) b.y+=.20;
    b.y+=.10*b.x*b.x;
    float brow=1.-smoothstep(.55,1.25,length(b/vec2(.55,(.085+.02*gaze.w)*(1.-.35*smoothstep(0.,.5,b.x))+dot_size*.4)));
    return mix(dye,hairs,brow*(own_face ? .78 : .90));
}

// Red, blue and white of the approved paint; any other dye gets steps of its own color.
vec3 brush(vec3 dye,float light){
    vec3 own=cel(dye,light);
    float dark=smoothstep(.115,.23,light),mid=smoothstep(.32,.44,light),bright=smoothstep(.56,.68,light),glint=smoothstep(.80,.95,light);
    vec3 frost=mix(vec3(.035,.058,.145),vec3(.30,.40,.60),dark);
    frost=mix(frost,vec3(.62,.72,.87),mid);
    frost=mix(frost,vec3(.885,.93,.995),bright);
    frost=mix(frost,vec3(1.,.996,.985),glint);
    vec3 red=mix(vec3(.29,.016,.046),vec3(.60,.05,.09),dark);
    red=mix(red,vec3(.80,.075,.115),mid);
    red=mix(red,vec3(.95,.10,.14),bright);
    red=mix(red,vec3(1.,.27,.25),glint);
    vec3 blue=mix(vec3(.035,.058,.145),vec3(.059,.133,.378),dark);
    blue=mix(blue,vec3(.043,.205,.58),mid);
    blue=mix(blue,vec3(.09,.32,.77),bright);
    blue=mix(blue,vec3(.237,.534,.994),glint);
    own=mix(own,frost,white_cloth(dye));
    own=mix(own,red,red_cloth(dye));
    return mix(own,blue,blue_cloth(dye));
}

// The catching glove (catcher() in tools/live/model.py): a tan palm, the laced web between thumb and
// fingers with its T, a bound edge, and on the back the fingers side by side. p.x says how far from the
// middle of the pocket over the rim to the back; the rest goes by the place.
vec3 catcher(vec2 p, inout float light) {
    vec3 rail=distance(trim_color.rgb,pad_color.rgb)<.47 ? body_color.rgb : trim_color.rgb;
    float soft=max(fwidth(at.x)+fwidth(at.y),.02);
    float x=at.x+.15, y=at.y;
    vec3 dye=pad_color.rgb;
    light=.12+light*.92;
    if (p.x>2.5) {
        if (p.x<3.5) {
            // The cuff: a band in the color of the stripes and the bound end.
            dye=mix(dye,rail,smoothstep(-soft,soft,.34-abs(y+3.05)));
            return mix(dye,rail*.5,smoothstep(-soft,soft,-4.12-y));
        }
        // The back of the hand and its strap.
        dye=mix(glove_color.rgb,rail,smoothstep(-soft,soft,.30-abs(y+.6)));
        return dye;
    }
    bool pocket=p.x<1.;
    // Between thumb and fingers, wider to the top.
    float wide=mix(.12,1.32,smoothstep(-1.0,2.4,y));
    float web=smoothstep(soft,-soft,abs(x)-wide)*smoothstep(-1.0,-.8,y)*smoothstep(-soft,soft,2.72-y);
    float bar=smoothstep(soft,-soft,abs(x)-wide-.12)*smoothstep(-soft,soft,y-2.72)*step(p.x,1.3);
    float stem=smoothstep(-soft,soft,.24-abs(x))*smoothstep(-soft,soft,y-.35);
    if (pocket) {
        vec3 tan_leather=vec3(.80,.60,.38);
        float palm=smoothstep(.80+soft*.3,.80-soft*.3,p.x);
        dye=mix(dye,tan_leather,palm);
        // Bound with a cord where the palm meets the edge.
        dye=mix(dye,rail,smoothstep(.80,.82,p.x)*(1.-smoothstep(.89,.91,p.x)));
        light-=.30*(1.-smoothstep(.10,.85,p.x));
        // The crease it closes along.
        light-=.16*smoothstep(.16+soft,.10,abs(x-.12*(y+.6)))*smoothstep(-.4,-.7,y)*palm;
    } else {
        // Four fingers, and the thumb in the other color.
        float finger=abs(fract((x+.10*y-.75)*1.45)-.5)/1.45;
        light-=.26*smoothstep(.10+soft,.04,.345-finger)*step(.9,x)*smoothstep(-1.6,-1.2,y);
        dye=mix(dye,rail,smoothstep(-soft,soft,.36-abs(y-.75-.35*(abs(x)-2.)))*step(.9,abs(x)));
        dye=mix(dye,rail,smoothstep(1.24,1.20,p.x));
    }
    // The laces: dark between, seen from both sides.
    vec2 q=vec2(x+y,x-y)*1.02;
    vec2 cross_at=abs(fract(q)-.5)/1.02;
    float lace=smoothstep(-soft,soft,.105-min(cross_at.x,cross_at.y));
    dye=mix(dye,mix(vec3(.045,.05,.085),vec3(.86,.88,.92),lace),web);
    light=mix(light,mix(.30,.66,lace),web*.75);
    // The T, of the paler of the two leathers so that it shows.
    vec3 pale=dot(pad_color.rgb,vec3(1.))>dot(rail,vec3(1.)) ? pad_color.rgb : rail;
    float t=max(bar,stem*web);
    dye=mix(dye,pale,t);
    light=mix(light,max(light,.62),t);
    return dye;
}

void fragment() {
    if (official && part_id>=16) discard;
    if (suit && (role==STEEL || part_id==3 && role==INK)) discard;
    if (max(abs(inside.x),abs(inside.y))>1.) discard;
    vec3 n=normalize(shape);
    bool back=n.z<0.;
    vec3 c=NAVY;
    if (hull>0.) {
        if (!back && abs(n.z)>.12) discard;
    } else {
        // One high key light from the left, sky from above, a cool rim from the right.
        float key=max(dot(n,normalize(vec3(-.55,.85,1.))),0.);
        float fill=max(dot(n,normalize(vec3(1.,.2,.3))),0.);
        float light=.23+.59*key+.12*fill+.09*n.y;
        light+=.20*tall*max(dot(n,vec3(0.,-.40,.917)),0.);
        bool real=role==SKIN || official && (role==GLOVE || role==PALM || role==PAD);      // bare skin: see flesh()
        vec2 p=UV;
        vec4 ink=vec4(0.);
        vec3 dye=body_color.rgb;
        if (role==TORSO) {
            float a=(p.x-.5)*1.44;
            bool chest=abs(a)<1.5707963;
            if (!chest) a-=sign(a)*3.14159265;
            p.x=.5+a/1.44;
            if (mirrored) p.x=1.-p.x;
            dye=mix(sleeve_color.rgb,dye,smoothstep(yoke_line-.06,yoke_line+.06,p.y));
            dye=signature_stripe(dye,chest ? p : vec2(1.-p.x,p.y),255);
            if (chest) { if (has_crest) ink=chest_mark(p,5./density); }
            else ink=lettering(p,false);
            // The arms and the helmet keep light from the armpits and the collar.
            light-=.10*smoothstep(.10,-.25,p.y);
        } else if (role==SLEEVE) {
            vec2 q=vec2(p.x+facing/1.76,p.y);
            if (mirrored) { p.x=1.-p.x; q.x=1.-q.x; }
            dye=mix(sleeve_color.rgb,arm_color.rgb,smoothstep(yoke_end-.055,yoke_end+.055,p.y));
            dye=signature_stripe(dye,p,130);
            ink=lettering(q,true);
        } else if (role==CUFF) {
            dye=signature_stripe(arm_color.rgb,p,20);
        } else if (role==SOCK) {
            dye=signature_stripe(sock_color.rgb,p,41);
        } else if (role==PANTS) {
            dye=pants_color.rgb;
            light*=.94;
        } else if (role==HELMET) {
            dye=helmet_color.rgb;
            // Two vents and a glint give the shell its form.
            float vent=(1.-smoothstep(.10,.2,abs(abs(at.x)-1.0)))*smoothstep(-1.4,-1.2,at.z)*(1.-smoothstep(.7,.9,at.z))*step(1.6,at.y);
            light=.10+light*.98-.5*vent;
            light+=.35*(1.-smoothstep(.25,.62,length(vec2(at.x+.95,(at.y-2.2)*1.1)+vec2(0.,.5)*(at.z-1.5))))*step(0.,at.z);
        } else if (role==SKIN) {
            dye=skin_color;
            light=.30+light*.62;
            if (part_id==3) {
                light-=.13*smoothstep(-.45,.25,at.y);           // under the brim
                light-=.16*smoothstep(-2.40,-2.70,at.y)*smoothstep(.2,.9,at.z);      // below the mouth: the chin is no shelf
                // Four looks at each pixel: an eye is five of them wide.
                vec2 u=dFdx(at.xy), v=dFdy(at.xy);
                vec3 sum=features(dye,at.xy+.125*u+.375*v)+features(dye,at.xy+.375*u-.125*v)+features(dye,at.xy-.125*u-.375*v)+features(dye,at.xy-.375*u+.125*v);
                dye=mix(dye,sum*.25,smoothstep(.2,.9,at.z));
            }
        } else if (role==HAIR) { dye=hair_color; light+=sqrt(locks)*.09*sin(at.x*8.+at.y*.8); }
        else if (role==INK) { dye=vec3(.07,.08,.13); }
        else if (role==GLOVE) { dye=glove_color.rgb; light=.06+light*.96; }
        else if (role==PALM && part_id>=8) {
            // Worn leather in the hand.
            dye=mix(glove_color.rgb,vec3(.80,.74,.64),.72); light=.10+light*.88;
        } else if (role==PALM) {
            // The welt of the cuff in the color of the stripes.
            dye=distance(trim_color.rgb,glove_color.rgb)<.25 ? secondary_color.rgb : trim_color.rgb;
            dye=mix(dye,vec3(.93,.95,.98),1.-smoothstep(.12,.20,abs(at.y-3.12)));
        } else if (role==BOOT) { dye=vec3(.13,.145,.20); light=.14+light*.9; }
        else if (role==STEEL) { dye=vec3(.80,.86,.93); }
        else if (role==LACE) { dye=vec3(.93,.95,.98); light*=.97; }
        else if (role==WOOD) {
            // Everyone has a stick of his own: black, silver, white or pale ash, with a band in the team's color.
            int make=keeper ? 2 : (shirt_number*7+3)%10;
            dye=make<6 ? vec3(.115,.125,.165) : (make<8 ? vec3(.60,.65,.72) : (make==8 ? vec3(.90,.92,.95) : vec3(.86,.74,.52)));
            if (keeper) dye=vec3(.91,.93,.96);
            float band=smoothstep(.55,.56,p.x)*(1.-smoothstep(.76,.77,p.x));
            vec3 tint=max(trim_color.r,max(trim_color.g,trim_color.b))>.35 ? trim_color.rgb : body_color.rgb;
            dye=mix(dye,tint,band*(keeper ? .0 : .85));
            if (keeper) dye=mix(dye,tint,smoothstep(.70,.71,p.x)*(1.-smoothstep(.84,.85,p.x)));
            light=.26+light*.72;
            // The light runs along its edge.
            dye=mix(dye,vec3(.80,.86,.95),.55*smoothstep(.80,.96,cos(p.y+.7))*(make<6 ? 1. : .5));
        }
        else if (role==TAPE) {
            // Tape: black, as a white blade is lost on the ice. Only the goalies have it white.
            bool pale=part_id==17 && keeper;
            dye=pale ? vec3(.84,.87,.92) : vec3(.105,.11,.145);
            light=.22+light*.80;
            if (part_id==16) { dye=vec3(.86,.89,.94); }
            else {
                float turn=smoothstep(.62,.95,sin(at.y*5.6+at.x*1.2)*.5+.5);
                dye+=pale ? vec3(-.20)*turn : vec3(.075,.08,.095)*turn;
                // Worn bright along the top edge, bare at the toe.
                dye=mix(dye,vec3(.62,.68,.78),pale ? 0. : .65*smoothstep(.50,.66,at.x));
            }
        }
        else if (role==MITT && part_id==8) { dye=catcher(p,light); }
        else if (role==PAD || role==MITT) {
            dye=pad_dye(p);
            // Rolls of the leg pads.
            if (role==PAD) light-=.16*smoothstep(.80,1.,abs(sin(p.y*18.8)))*step(.12,p.y);
            light=.12+light*.92;
        } else if (role==MASK) {
            dye=shell_color.a>0. ? shell_color.rgb : helmet_color.rgb;
            light=.10+light*.95;
            if (own_mask) {
                vec3 to=normalize((at-vec3(0.,-.35,0.))/MASK_SIZE);
                to.yz=vec2(to.y*cos(AHEAD)-to.z*sin(AHEAD),to.z*cos(AHEAD)+to.y*sin(AHEAD));
                vec2 q=vec2(mirrored ? -to.x : to.x,-to.y);
                vec4 own=texture(mask_page,.5+.5*q/max(length(q),.001)*acos(clamp(to.z,-1.,1.))/AROUND,-.5);
                dye=mix(dye,own.rgb,own.a);
            } else if (shell_color.a<=0. && !birdcage) {
                dye=mix(dye,secondary_color.rgb,smoothstep(.0,.12,abs(at.x)-1.15-.35*at.y)*step(.3,at.y));
                dye=mix(dye,trim_color.rgb,smoothstep(-1.75,-1.9,at.y-.25*abs(at.x)));
            }
            float hole=(1.-smoothstep(.95,1.05,length(own_mask ? vec2(at.x/2.25,(at.y+.50)/1.60) : vec2(at.x/1.75,(at.y+.55)/1.35))))*step(1.2,at.z);
            float bars=min(abs(fract(at.x*1.15+.5)-.5)/1.15,abs(fract((at.y+.1)*1.05+.5)-.5)/1.05);
            float steel=1.-smoothstep(.09,.15,bars);
            if (birdcage) {
                // Below the rim of the helmet his hair, and before his face the cage, from ear to ear.
                float rim=at.y-mix(-.85,.35,smoothstep(-.4,2.4,at.z));
                float below=1.-smoothstep(-.06,.06,rim);
                float face_side=smoothstep(.15,.35,at.z);
                steel=max(steel,(1.-smoothstep(.16,.24,abs(rim+.16)))*face_side);
                dye=mix(dye,mix(hair_color,mix(skin_color*.80,cage_color.rgb,steel),face_side),below);
                light=mix(light,mix(light*.9,mix(.50,.74,steel),face_side),below);
            } else {
                dye=mix(dye,mix(vec3(.10,.09,.12),cage_color.rgb,steel),hole);
                light=mix(light,mix(.62,.72,steel),hole);
            }
        } else if (role==VISOR) {
            // Clear plastic: only its edge and a streak of light are seen.
            if (!visor) discard;
            float edge=1.-smoothstep(.06,.14,at.y+.95);
            float streak=1.-smoothstep(.07,.15,abs(p.x+.55+.5*at.y));
            if (max(edge,streak)<.5) discard;
            dye=vec3(.80,.90,1.); light=.75;
        }
        if (suit) {
            ink.a=0.;
            if (role==SKIN || role==GLOVE || role==PALM || role==PAD) {
                if (role!=SKIN) { dye=vec3(.975,.745,.585); light=.30+light*.62; }
            } else {
                dye=part_id==3 ? vec3(.30,.19,.10) : BLACK;
                light=.12+light*.95;
                // The shirt and the tie where the jacket is open.
                float open=(at.y-3.0)*.62, off=abs(at.x);
                if (role==TORSO && at.z>0. && off<open+.12) dye=vec3(.03,.033,.045);
                if (role==TORSO && at.z>0. && off<open) dye=off<.42 ? vec3(.72,.05,.08) : vec3(.95,.965,.985);
                if (role==CUFF && at.y>4.1) dye=vec3(.95,.965,.985);
            }
        } else if (official && role!=SKIN && role!=HAIR && role!=STEEL && role!=LACE && role!=VISOR) {
            ink.a=0.;
            dye=BLACK;
            light=.12+light*.95;
            if (role==TORSO || role==SLEEVE || role==CUFF) {
                // Black and white stripes, and the orange bands of a referee.
                float s=abs(fract(UV.x*(role==TORSO ? 7. : 3.5))-.5)*2.;
                dye=mix(dye,vec3(.95,.965,.985),smoothstep(.42,.58,s));
                if (role==TORSO) {
                    // The belt, and trousers under it: one clear line round him.
                    dye=mix(vec3(.03,.033,.045),dye,smoothstep(BELT+.28,BELT+.36,at.y));
                    dye=mix(BLACK,dye,smoothstep(BELT-.36,BELT-.28,at.y));
                }
                if (role==SLEEVE) dye=mix(dye,vec3(1.,.42,.05),smoothstep(.34,.36,UV.y)*(1.-smoothstep(.72,.74,UV.y)));
            } else if (role==GLOVE || role==PALM || role==PAD) { dye=vec3(.975,.745,.585); light=.30+light*.62; }
        }
        // Navy cloth has no light of its own and would read as black.
        float navy=smoothstep(.03,.09,dye.b-dye.r)*(1.-smoothstep(.28,.42,max(dye.g,dye.b)));
        if (role<=PANTS) dye+=navy*(dye*.45+vec3(.012,.035,.10));
        c=role==PAD||role==MITT ? cel_leather(dye,clamp(light,0.,1.)) : real ? flesh(dye,light) : brush(dye,clamp(light,0.,1.));
        c=mix(c,ink.rgb*clamp(.62+.45*light,.6,1.),ink.a);
        // A keyline inside the form where it turns away.
        c=mix(c,NAVY,.42*smoothstep(.28,.10,abs(n.z))*(role==WOOD||role==VISOR ? 0. : 1.));
    }
    // The paint is already in sRGB. Compatibility (including WebGL) converts
    // ALBEDO itself. Converting twice crushes the folds in black sweaters.
    ALBEDO=OUTPUT_IS_SRGB ? c : pow((max(c,0.)+.055)/1.055,vec3(2.4));
}
