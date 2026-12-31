shader_type canvas_item;
render_mode unshaded;

// Register the two photographed angles to the existing net sprites. The
// native crossbar and ice anchors stay at y 44/131 and y 10/112 respectively.
uniform sampler2D goals : source_color,filter_linear_mipmap,repeat_disable;
uniform bool near_end;
// A goal: how far the mesh gives, in texels, where the puck hit it, and the
// steps since. ice.gd sets these. The steel stays where it is.
uniform float bulge=0.;
uniform vec2 dent;
uniform float beat=0.;
varying vec2 point;
void vertex(){
    point=VERTEX+vec2(125.,near_end?125.:115.);
}
vec2 place(vec2 p){
    if(near_end){
        float s=clamp((p.y-10.)/102.,0.,1.);
        return vec2(572.+(p.x-121.)*mix(4.53,4.24,s),p.y<112.?745.+(p.y-10.)*4.12:1165.+(p.y-112.)*3.79);
    }
    float s=clamp((p.y-44.)/87.,0.,1.);
    return vec2(571.+(p.x-124.5)*mix(4.62,4.29,s),p.y<44.?333.+(p.y-44.)*6.72:333.+(p.y-44.)*3.04);
}
void fragment(){
    vec2 p=point;
    vec2 atlas=place(p);
    vec4 raw=textureLod(goals,atlas/vec2(1145.,1374.),1.79);
    float post=smoothstep(.15,.43,raw.r-raw.g);
    if(bulge>0.){
        vec2 from=(p-dent)/vec2(46.,34.);
        float d=length(from);
        float give=exp(-d*d)*cos(beat*.25)+.55*exp(-d*.9)*sin(beat*.45-d*3.5);
        // The outer edge hangs on the same mesh. It swings out more than in.
        vec2 brim=(p-vec2(dent.x,near_end?146.:8.))/vec2(40.,20.);
        give+=.7*exp(-dot(brim,brim))*cos(beat*.25);
        give*=give<0.?.4:1.;
        vec2 away=vec2(from.x*.45,near_end?1.:-1.);
        vec2 moved=place(p-away*bulge*give*(1.-post));
        vec4 mesh=textureLod(goals,moved/vec2(1145.,1374.),1.79);
        // Never drag a post or the crossbar along.
        float steel=max(post,smoothstep(.02,.09,mesh.r-mesh.g));
        raw=mix(mesh,raw,steel);
        atlas=mix(moved,atlas,steel);
    }
    float cable=smoothstep(.78,.97,raw.a);
    float outside=near_end?step(694.,atlas.y):1.-step(628.,atlas.y);
    float coverage=raw.a*mix(.74,1.,max(cable,post))*outside;
    vec3 c=mix(raw.rgb*vec3(.93,.985,1.04)+vec3(.045,.054,.072),raw.rgb,post);
    // Ground the steel posts and the curved pad against the crease.
    vec2 foot=near_end?vec2(105.,114.):vec2(102.,131.);
    vec2 q=vec2(abs(p.x-(near_end?121.:124.5)),p.y);
    float shadow=.48*exp(-dot((q-foot)/vec2(8.,5.),(q-foot)/vec2(8.,5.)));
    float lip=near_end?154.-pow(q.x/113.,5.)*17.:72.+pow(q.x/103.,4.)*31.;
    shadow+=.29*exp(-pow(abs(p.y-lip)/7.8,2.))*(1.-smoothstep(100.,117.,q.x));
    float a=coverage+shadow*(1.-coverage);
    COLOR=vec4(mix(vec3(.077,.16,.28),c,coverage/max(.001,a)),a);
}
