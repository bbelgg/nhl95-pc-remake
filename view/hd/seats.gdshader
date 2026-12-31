shader_type canvas_item;
render_mode unshaded;
varying vec2 world;
varying vec4 tone;
// The spectators and the benches in the skaters' comic style: a navy keyline, flat
// steps of light and strong colors. Both sheets hold premultiplied colors and
// mipmaps (crowd.gd). Lengths are in layer units, 1920 across the rink.
const vec3 NAVY=vec3(.035,.058,.145);
const float PEN=1.25;
// Where the three rows of figures begin on each page of spectators, and on the bench.
const vec4 FAN_ROWS[3]={vec4(4.,359.,655.,1019.),vec4(13.,352.,668.,1015.),vec4(8.,342.,675.,1024.)};
const vec4 BENCH_ROWS=vec4(0.,375.,719.,1086.);
// Both benches, dyed like the players on the ice (stage.gd bench_colors). Per team
// body, yoke, trim, accent, helmet, pants, gloves, sleeves and socks: the home side
// comes first.
uniform vec4 kits[18] : source_color;
uniform int stripe_style[2];
uniform float yoke_end[2];
uniform bool road_jersey[2];
// The visitors sit above this line, the home team below it.
uniform float aisle;
// The size of the picture of the live men on the benches (bench.gd): they are painted already.
uniform vec2 live=vec2(0.);
// A goal of the home team: how loud, the steps gone by and the color of its lights.
uniform float cheer=0.;
uniform float beat=0.;
uniform vec3 beam=vec3(1.);

// The stripes of illustrated.gdshader for a man seen from the side. x runs from
// -1 to 1 across a stripe and y is the height on the jersey.
vec3 stripes(vec3 base,float x,float y,bool chest,int side){
    vec3 body=kits[side*9].rgb;
    vec3 trim=kits[side*9+2].rgb;
    vec3 accent=kits[side*9+3].rgb;
    int style=stripe_style[side];
    bool road=road_jersey[side];
    float d=abs(x);
    if(style<6){
        vec3 inner=style==1||(style==4&&x>0.)?accent:(style==3?base:trim);
        vec3 outer=style==2||style==5?accent:trim;
        return mix(mix(inner,outer,smoothstep(.35,.52,d)),base,smoothstep(.85,1.05,d));
    }
    if(style==6){
        if(chest&&road){
            float wide=abs(y-.50);
            base=mix(mix(trim,accent,smoothstep(.238,.276,wide)),base,smoothstep(.314,.354,wide));
            return mix(base,accent,1.-smoothstep(.38,.57,d));
        }
        return mix(mix(trim,accent,smoothstep(.61,.79,d)),base,smoothstep(.98,1.18,d));
    }
    if(style==7){
        vec3 white=road?accent:body;
        vec3 band=mix(trim,white,smoothstep(.32,.49,d));
        band=mix(band,accent,smoothstep(.61,.77,d));
        return mix(band,base,smoothstep(1.02,1.22,d));
    }
    if(style==8){
        vec3 black=kits[side*9+5].rgb;
        vec3 band=mix(black,accent,smoothstep(-.78,-.60,x));
        band=mix(band,trim,smoothstep(-.10,.10,x));
        band=mix(band,black,smoothstep(.60,.78,x));
        if(!chest)band=mix(band,base,smoothstep(.99,1.19,x));
        return mix(base,band,smoothstep(-1.19,-.99,x));
    }
    if(style==9){
        vec3 band=mix(base,vec3(.72,.76,.81),smoothstep(-1.17,-.96,x));
        band=mix(band,accent,smoothstep(-.75,-.56,x));
        band=mix(band,trim,smoothstep(.08,.27,x));
        return chest?band:mix(band,base,smoothstep(.98,1.18,x));
    }
    vec3 blue=road?body:trim;
    vec3 gold=road?trim:vec3(1.,.73,.14);
    vec3 band=mix(base,blue,smoothstep(-1.2,-1.,x));
    band=mix(band,gold,smoothstep(-.75,-.55,x));
    band=mix(band,blue,smoothstep(-.32,-.13,x));
    band=mix(band,accent,smoothstep(.02,.23,x));
    return chest?band:mix(band,base,smoothstep(1.02,1.22,x));
}

// The part of one texel of the bench art and its light. The left half of the sheet
// maps the right half (tools/pack-bench.gd): the part, the light on it and its
// height on the jersey.
int part_of(vec3 map){return int(round(map.r*255./16.));}

vec3 dye_of(vec3 map,int side){
    int part=part_of(map);
    float y=map.b*2.5-.5;
    vec3 body=kits[side*9].rgb;
    vec3 yoke=kits[side*9+1].rgb;
    if(part==1)return stripes(mix(yoke,body,smoothstep(-.04,.08,y)),(y-1.19)*6.,y,true,side);
    if(part==2)return stripes(mix(yoke,kits[side*9+7].rgb,smoothstep(yoke_end[side]-.055,yoke_end[side]+.055,y)),(y-1.46)*4.,y,false,side);
    if(part==3)return stripes(kits[side*9+8].rgb,(y-.5)*5.,y,false,side);
    if(part==4)return kits[side*9+4].rgb;
    if(part==5)return kits[side*9+5].rgb;
    if(part==6)return kits[side*9+6].rgb;
    return kits[side*9+2].rgb;
}

// The steps of illustrated.gdshader (cel, cel_leather). White cloth gets cool shadows.
vec3 cel(vec3 dye,float light){
    float low=smoothstep(.115,.23,light),mid=smoothstep(.32,.44,light);
    float full=smoothstep(.56,.68,light),high=smoothstep(.80,.95,light);
    float black=1.-smoothstep(.20,.42,max(dye.r,max(dye.g,dye.b)));
    vec3 ink=mix(dye*.36,vec3(.018,.028,.075),.35);
    ink=mix(ink,mix(dye*.68,vec3(.018,.031,.105),.10),low);
    ink=mix(ink,dye*.90,mid);
    ink=mix(ink,dye*1.03+.012+black*vec3(.004,.006,.014),full);
    ink=mix(ink,mix(dye,vec3(1.),mix(.20,.07,black)),high);
    vec3 pale=mix(vec3(.105,.150,.300),vec3(.40,.50,.69),low);
    pale=mix(pale,vec3(.68,.765,.90),mid);
    pale=mix(pale,vec3(.915,.945,.99),full);
    pale*=mix(vec3(1.),dye/max(max(dye.r,max(dye.g,dye.b)),.01),.6);
    return mix(ink,pale,smoothstep(.62,.80,min(dye.r,min(dye.g,dye.b))));
}

// A photograph in flat paint. `around` is the same place blurred: what is darker
// than its surroundings becomes a pen line.
vec3 comic(vec3 c,vec3 around){
    float v=max(c.r,max(c.g,c.b));
    float q=pow(v,.62)*5.;
    float level=(floor(q)+smoothstep(.34,.66,fract(q))+.22)/5.;
    vec3 flat_c=c*(pow(level,1.62)/max(v,.02));
    flat_c=max(mix(vec3(dot(flat_c,vec3(.3,.55,.15))),flat_c,1.32),0.);
    flat_c=mix(vec3(.022,.034,.085),flat_c,.93);
    // Skin keeps its own shade, in three steps.
    float g=c.g/max(c.r,.01),b=c.b/max(c.g,.01);
    float skin=smoothstep(.20,.30,c.r)*smoothstep(.48,.56,g)*(1.-smoothstep(.84,.90,g))*smoothstep(.48,.60,b)*(1.-smoothstep(.90,.96,b));
    float step_v=.30+.27*smoothstep(.36,.43,v)+.33*smoothstep(.55,.64,v);
    flat_c=mix(flat_c,step_v*mix(c/max(v,.02),vec3(1.,.67,.46),.55),skin);
    float l=dot(c,vec3(.3,.55,.15)),wide=dot(around,vec3(.3,.55,.15));
    float pen=smoothstep(.24,.48,(wide-l)/(wide+.10));
    return mix(flat_c,NAVY,.78*pen);
}

void vertex(){
    world=VERTEX;
    tone=COLOR;
    if(cheer>0.){
        // They jump: the seats stay, the heads go up. A figure's own shade sets his pace.
        vec2 size=1./TEXTURE_PIXEL_SIZE;
        if(abs(size.x-1536.)<.5){
            float y=mod(UV.y*size.y-1.,1024.)+1.;
            float cut=y<347.?0.:(y<660.?346.:660.);
            float top=1.-smoothstep(90.,200.,y-cut);
            float own=fract(sin(dot(COLOR.rgb,vec3(127.1,311.7,74.7)))*43758.5);
            VERTEX.y-=cheer*top*9.*abs(sin(beat*(.13+.05*own)+own*6.28));
        }
    }
}
void fragment(){
    vec4 c=COLOR;
    vec2 px=fwidth(UV)/TEXTURE_PIXEL_SIZE;
    vec2 unit=px/max(fwidth(world),vec2(1e-5));
    vec2 size=1./TEXTURE_PIXEL_SIZE;
    // The glass is a separate draw on this same layer. Only the two sheets have
    // these sizes.
    bool fan=abs(size.x-1536.)<.5;
    bool seat=abs(size.x-1448.)<.5 && abs(size.y-1086.)<.5;
    if(abs(size.x-live.x)+abs(size.y-live.y)<.5){
        c.rgb/=max(c.a,.001);
        fan=false;
        seat=false;
    }
    if(fan||seat){
        vec2 at=UV*size;
        // Stay on the figure's own row: the next one begins a few texels away.
        float page=fan?floor(at.y/1024.):0.;
        vec4 rows=fan?FAN_ROWS[int(page)]:BENCH_ROWS;
        float y=at.y-page*1024.;
        vec2 lane=y<rows.y?rows.xy:(y<rows.z?rows.yz:rows.zw);
        lane+=vec2(1.,-1.)+page*1024.;
        float fine=max(log2(max(max(px.x,px.y),1.)),log2(max(unit.x*.8,1.)));
        float broad=log2(max(unit.x*3.4,1.));
        vec4 raw=textureLod(TEXTURE,UV,fine);
        vec4 blur=textureLod(TEXTURE,vec2(at.x,clamp(at.y,lane.x+4.,lane.y-4.))/size,broad);
        float a=smoothstep(.12,.62,raw.a);
        float most=a,least=a;
        // Far from the edge all neighbours are alike.
        if(blur.a>.004&&blur.a<.996){
            vec2 pen=unit*PEN;
            for(int i=0;i<6;i++){
                float turn=float(i)*1.0471976+.5235988;
                vec2 spot=at+pen*vec2(cos(turn),sin(turn));
                spot.y=clamp(spot.y,lane.x,lane.y);
                float near=smoothstep(.12,.62,textureLod(TEXTURE,spot/size,fine).a);
                most=max(most,near*(i==4?.80:.97));
                least=min(least,near);
            }
        }
        if(most<.004){discard;}
        vec3 paint=comic(raw.rgb/max(raw.a,.02),blur.rgb/max(blur.a,.02));
        if(seat&&a>0.){
            // The sticks are of the skaters' orange wood.
            vec3 wood=raw.rgb/max(raw.a,.02);
            float shaft=smoothstep(.26,.38,wood.r)*smoothstep(.05,.10,wood.r-wood.g)*(1.-smoothstep(.62,.70,wood.b/max(wood.g,.01)));
            paint=mix(paint,cel(vec3(.93,.56,.15),wood.r*1.05),shaft);
            // Dye the texels first, then blend them: parts must not mix. The light
            // comes from a wider spot of the same part, which leaves out the weave.
            vec2 step_x=dFdx(UV)*size;
            vec2 step_y=dFdy(UV)*size;
            int side=world.y>aisle?0:1;
            vec3 dye=vec3(0.);
            float own=0.;
            for(int i=0;i<9;i++){
                vec2 o=vec2(float(i%3-1),float(i/3-1))/3.;
                vec3 map=texelFetch(TEXTURE,ivec2(at+o.x*step_x+o.y*step_y)-ivec2(724,0),0).rgb;
                if(part_of(map)>0){dye+=dye_of(map,side);own+=1.;}
            }
            if(own>0.){
                vec3 middle=texelFetch(TEXTURE,ivec2(at)-ivec2(724,0),0).rgb;
                int part=part_of(middle);
                float light=0.,count=0.,seam=0.;
                for(int i=0;i<8;i++){
                    float turn=float(i)*.7853982;
                    float reach=i%2==0?.75:1.6;
                    vec2 spot=at+unit*reach*vec2(cos(turn),sin(turn));
                    vec3 map=texelFetch(TEXTURE,ivec2(spot)-ivec2(724,0),0).rgb;
                    int other=part_of(map);
                    if(other==part||(part==0&&other>0)){light+=map.g;count+=1.;}
                    else if(i%2==0&&other>0&&part>0&&other!=7&&part!=7){seam+=.5;}
                }
                light=part>0?(light+middle.g)/(count+1.):light/max(count,1.);
                vec3 cloth=cel(dye/own,(light-.5)*1.5+.19);
                paint=mix(paint,mix(cloth,NAVY,.72*min(seam,1.)),own/9.);
            }
        }
        paint*=tone.rgb;
        paint=mix(paint,NAVY,.80*smoothstep(.15,.95,1.-least));
        c=vec4(mix(NAVY,paint,a/max(most,.004)),most*tone.a);
    }
    if(fan){
        // Match the HD kick plate's rounded footprint.
        vec2 d=max(abs(world-vec2(960.,1590.5))-vec2(478.,984.5),vec2(0.));
        d/=vec2(355.,world.y<1590.?412.:355.);
        float lip=length(d);
        c.a*=smoothstep(1.,1.005,lip);
        c.rgb*=vec3(.94,.97,1.02)*(.75+.25*smoothstep(1.,1.046,lip));
        if(cheer>0.){
            // The house goes dark, lights sweep over the stands and cameras flash.
            float ray=world.x*.0042+world.y*.0021;
            float one=smoothstep(.72,1.,sin(ray-beat*.062)),two=smoothstep(.78,1.,sin(world.x*.0036-world.y*.0027+beat*.047));
            c.rgb=mix(c.rgb,c.rgb*(.50+beam*1.25*one+vec3(.95)*two),cheer);
            vec2 cell=floor(world/vec2(64.,74.));
            vec3 r=fract(sin(vec3(dot(cell,vec2(12.9,78.2)),dot(cell,vec2(39.3,11.1)),dot(cell+floor(beat/5.),vec2(73.1,52.7))))*43758.5);
            float far=length((world-(cell+.25+.5*r.xy)*vec2(64.,74.)));
            float pop=step(.991,r.z)*(1.-fract(beat/5.))*cheer;
            c=mix(c,vec4(1.),pop*max(1.-smoothstep(3.,8.,far),.55*exp(-far*.09)));
        }
    }
    COLOR=c;
}
