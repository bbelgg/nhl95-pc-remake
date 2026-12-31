shader_type canvas_item;
render_mode unshaded;
// Snow from the skates. A piece is written once, when it leaves the ice.
// custom: birth, way per step (x, y), rise per step.
// look: seed, life in steps, size, 1 for a puff.
uniform sampler2D pieces : filter_nearest, repeat_disable;    // four texels a piece: see Ring in ice.gd
uniform float now;
varying vec2 at;
varying vec4 bit;       // seed, share of its life, puff, turned so far
void vertex(){
    int piece=VERTEX_ID/4;
    ivec2 cell=ivec2(piece%32*4,piece/32);
    vec4 axes=texelFetch(pieces,cell,0);
    vec2 place=texelFetch(pieces,cell+ivec2(1,0),0).xy;
    vec4 custom=texelFetch(pieces,cell+ivec2(2,0),0);
    vec4 look=texelFetch(pieces,cell+ivec2(3,0),0);
    float t=mod(now-custom.x,256.);
    float u=t/max(look.g,1.);
    at=VERTEX*2.;
    bit=vec4(look.r,u,look.a,look.r*6.28+t*(look.r-.5)*.5);
    if(custom.x<0. || u>=1.)VERTEX=vec2(0.);
    else{
        float size=look.b*(look.a>.5?.5+1.0*sqrt(u):1.-.3*u*u);
        float high=max(0.,custom.w*t-.03*t*t);
        VERTEX=VERTEX*size*(look.a>.5?vec2(1.,.68):vec2(1.))
            +custom.yz*(1.-exp(-.1*t))*10.-vec2(0.,1.5*high);
    }
    VERTEX=axes.xy*VERTEX.x+axes.zw*VERTEX.y+place;
}
void fragment(){
    float a=atan(at.y,at.x);
    float r=length(at);
    float w=fwidth(r)+.001;
    float u=bit.y;
    // White snow on white ice: the cold side below makes it show.
    float low=at.y*.85+at.x*.35;
    if(bit.z>.5){
        float edge=.80+.10*sin(a*4.+bit.x*40.)+.05*sin(a*7.-bit.x*23.);
        float body=1.-smoothstep(edge-.22,edge,r);
        vec3 c=mix(vec3(1.),vec3(.58,.77,.94),smoothstep(-.1,.75,low));
        COLOR=vec4(c,body*.72*(1.-smoothstep(.15,1.,u)));
    }else{
        float edge=.78+.15*cos(a*3.+bit.w)+.07*cos(a*5.-bit.w*2.);
        float body=1.-smoothstep(edge-w,edge,r);
        vec3 c=mix(vec3(1.),vec3(.44,.68,.93),smoothstep(.05,.45,low));
        c=mix(c,vec3(.20,.47,.80),smoothstep(edge-.30-w,edge-.18,r)*smoothstep(-.35,.35,low));
        COLOR=vec4(c,body*(1.-smoothstep(.7,1.,u)));
    }
}
