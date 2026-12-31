shader_type canvas_item;
render_mode unshaded;
// The ten native tumbling frames have distinct silhouettes and offsets.
uniform vec4 bounds;
varying vec2 point;
void vertex(){point=(VERTEX-bounds.xy)/bounds.zw;}
void fragment(){
    vec4 raw=texture(TEXTURE,UV);
    vec2 p=point;
    float low_angle=1.-smoothstep(.4,.96,bounds.w/bounds.z);
    float d=length(vec2(p.x*1.04,(p.y+.22*low_angle)*(1.+.45*low_angle)));
    float edge=1.-smoothstep(.08,.22,abs(.84-d));
    float high=(.65-.34*p.x-.31*p.y);
    vec3 black=vec3(.012,.024,.044);
    vec3 top=vec3(.150,.168,.215)+vec3(.056,.067,.088)*high;
    vec3 c=mix(black,top,1.-smoothstep(.79,.98,d));
    c+=edge*high*high*vec3(.30,.33,.37);
    COLOR=vec4(c,raw.a);
}
