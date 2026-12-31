shader_type canvas_item;
render_mode unshaded;
// What the skates leave on the ice: a pair of cuts, or the scrape of a stop.
// custom: birth, 1 for a scrape, pressure of the left and right skate.
// look: seed, length and width in rink pixels, strength.
uniform sampler2D pieces : filter_nearest, repeat_disable;    // four texels a piece: see Ring in ice.gd
uniform float now;
uniform float life=480.;
varying vec2 at;        // along and across, in rink pixels
varying vec4 ink;       // seed, half width, strength now, scrape
varying vec3 press;     // left, right, length
void vertex(){
    int piece=VERTEX_ID/4;
    ivec2 cell=ivec2(piece%32*4,piece/32);
    vec4 axes=texelFetch(pieces,cell,0);
    vec2 place=texelFetch(pieces,cell+ivec2(1,0),0).xy;
    vec4 custom=texelFetch(pieces,cell+ivec2(2,0),0);
    vec4 look=texelFetch(pieces,cell+ivec2(3,0),0);
    float t=mod(now-custom.x,2048.);
    float left=1.-t/life;
    left=left*mix(left,1.,.4);
    at=vec2((VERTEX.x+.5)*look.g,VERTEX.y*look.b);
    ink=vec4(look.r,look.b*.5,look.a*left,custom.y);
    press=vec3(custom.zw,look.g);
    if(custom.x<0. || left<=0.)VERTEX=vec2(0.);
    VERTEX=axes.xy*VERTEX.x+axes.zw*VERTEX.y+place;
}
float grain(float n){return fract(sin(n*91.7+ink.x*47.3)*4371.7);}
float cut(float y,float wide,float soft){return 1.-smoothstep(wide,wide+soft,abs(y));}
void fragment(){
    float px=fwidth(at.y)+.001;
    if(ink.w>.5){
        float row=(at.y/ink.y*.5+.5)*13.;
        float a=grain(floor(row));
        float b=grain(floor(row)+1.);
        float n=mix(a,b,smoothstep(.2,.8,fract(row)));
        float side=1.-pow(abs(at.y)/ink.y,3.);
        side*=smoothstep(0.,1.6+2.*a,at.x)*smoothstep(0.,1.+2.4*b,press.z-at.x);
        // Dark scratches and the snow between them.
        float dark=smoothstep(.52,.9,n);
        COLOR=vec4(mix(vec3(.99,1.,1.),vec3(.40,.59,.79),dark),side*mix(.42,.50,dark)*ink.z);
    }else{
        float y=abs(at.y)-1.35;
        float weight=at.y<0.?press.x:press.y;
        float dark=cut(y,.10,px);
        float lit=cut(y-.34,.10,px);
        COLOR=vec4(mix(vec3(1.),vec3(.36,.54,.74),dark),max(dark*.30,lit*.42)*weight*ink.z);
    }
}
