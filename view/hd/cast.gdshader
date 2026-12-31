shader_type canvas_item;
render_mode unshaded;
// A man's shadow (live.gd): the shape of his picture, soft, and softer the taller he is.
uniform float strength=.3;
uniform float up=1.;        // 0 for one who lies: all of him is at the ice
uniform float fine=6.;      // pixels of the picture for a rink unit
varying vec2 rest;
void vertex(){rest=VERTEX/fine;}
void fragment(){
    float high=clamp(-rest.y/26.,0.,1.)*up;
    vec2 r=TEXTURE_PIXEL_SIZE*fine*mix(.5,2.1,high);
    float a=texture(TEXTURE,UV).a*.2;
    for(int i=0;i<4;i++){
        float t=float(i)*1.5708+.6;
        a+=texture(TEXTURE,UV+vec2(cos(t),sin(t))*r).a*.12;
        a+=texture(TEXTURE,UV+vec2(cos(t+.8),sin(t+.8))*r*.55).a*.08;
    }
    COLOR=vec4(.10,.17,.30,a*strength*mix(1.,.35,high));
}
