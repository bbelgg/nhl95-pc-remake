shader_type canvas_item;
render_mode unshaded;
// The goal light on the ice: two beams that turn, and a glow that beats with them.
// The quad covers the rink, 384 x 592.
uniform vec2 lamp;
uniform float turn;
uniform float power;
void fragment(){
    vec2 d=(UV*vec2(384.,592.)-lamp)*vec2(1.,1.3);
    float r=length(d);
    float beam=cos(atan(d.y,d.x)-turn);
    beam*=beam;
    beam*=beam;
    beam*=beam;
    float near=exp(-r/95.);
    float a=(.62*beam*exp(-r/190.)+near*(.34+.18*cos(turn*2.)))*power;
    COLOR=vec4(mix(vec3(.93,.05,.07),vec3(1.,.25,.16),near),min(a,.72));
}
