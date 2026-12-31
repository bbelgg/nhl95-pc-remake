shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, ambient_light_disabled, fog_disabled, skip_vertex_transform;
// The Stanley Cup (cup.gd): a silver barrel with bands, a neck and a bowl, turned on a lathe. It is drawn
// in the tile of the man who has it, among his arms.
uniform vec4 tile;      // as in live.gdshader
uniform vec2 span;
uniform vec2 pivot;
uniform vec3 middle;    // in his own coordinates
uniform vec3 axis;      // from the foot to the bowl
uniform bool turned;    // he is mirrored
varying vec3 shape;
varying vec2 inside;
varying float along;    // 0 at the foot, 1 at the bowl
varying float side;     // -1..1 across it, where the light falls
varying flat float hull;

void vertex() {
    vec3 a=normalize(axis);
    vec3 one=normalize(cross(a,abs(a.z)<.9 ? vec3(0.,0.,1.) : vec3(1.,0.,0.))), two=cross(a,one);
    vec3 p=middle+one*VERTEX.x+a*VERTEX.y+two*VERTEX.z;
    vec3 n=one*NORMAL.x+a*NORMAL.y+two*NORMAL.z;
    along=UV.x;
    hull=UV2.x;
    // Light from above and from the left, whichever way it lies.
    vec2 flat_way=length(a.xy)>.05 ? normalize(a.xy) : vec2(1.,0.);
    side=dot(n.xy,vec2(flat_way.y,-flat_way.x))*(flat_way.x<-.05 ? -1. : 1.);
    if (turned) { p.x=1.-p.x; n.x=-n.x; }
    shape=n;
    if (hull>0.) {
        p.xy+=n.xy/max(length(n.xy),.25)*.25;
        p.z-=.55;
    }
    inside=(p.xy-pivot)/span;
    vec2 screen=tile.xy+inside*tile.zw;
    POSITION=vec4(screen.x,-screen.y,clamp(p.z/90.,-.99,.99),1.);
}

void fragment() {
    if (max(abs(inside.x),abs(inside.y))>1.) discard;
    vec3 c=vec3(.015,.031,.102);
    if (hull<=0.) {
        // Polished: bright above, dark in the middle, and bright again from the ice.
        float v=side;
        float l=.80-.42*smoothstep(-.35,.25,v)+.30*smoothstep(.35,.72,v)-.42*smoothstep(.78,1.,v)+.20*exp(-pow((v+.55)*7.,2.));
        c=vec3(l*.97,l,l*1.05);
        if (along<.55 && fract(along*11.)<.13) c*=.62;
    }
    ALBEDO=OUTPUT_IS_SRGB ? c : pow((max(c,0.)+.055)/1.055,vec3(2.4));
}
