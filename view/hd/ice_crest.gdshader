shader_type canvas_item;
render_mode unshaded;
// The home team's crest at centre ice, under a thin layer of ice. It lies over the red line, which would run through
// its letters, and leaves the face-off dot free.
uniform float frost=.52;
const vec3 ICE=vec3(.935,.95,.97);
const vec2 SIZE=vec2(46.,30.);       // in rink pixels (view/Main.gd)
const vec2 DOT=vec2(3.9,2.3);        // the dot of the rink picture...
const vec2 RING=vec2(4.7,3.);        // ...and a little ice around it

float inside(vec2 at,vec2 size){
    float d=length(at/size);
    float edge=max(fwidth(d),.02);
    return 1.-smoothstep(1.-edge,1.+edge,d);
}

void fragment(){
    vec4 c=texture(TEXTURE,UV);
    vec2 at=(UV-.5)*SIZE;
    float ring=inside(at,RING);
    COLOR=vec4(mix(mix(c.rgb,ICE,frost),ICE,ring),max(c.a,ring)*(1.-inside(at,DOT)));
}
