shader_type canvas_item;
render_mode unshaded;
// The painted rink with whiter, glossier ice: the blue goes out of it, and the
// far boards and the goal line's end of the rink shine in it. The art stays as it is.
// UV runs over the whole picture, 1920 x 2960.
uniform vec2 eye=vec2(.5);       // the middle of the view
uniform float show=0.;           // a goal of the home team: the boards light up in its color
uniform vec3 paint : source_color=vec3(.1,.2,.5);
const float FOOT=.0945;      // where the far boards meet the ice
float grain(vec2 p){
    vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
    vec4 h=fract(sin(vec4(dot(i,vec2(12.9,78.2)),dot(i+vec2(1,0),vec2(12.9,78.2)),dot(i+vec2(0,1),vec2(12.9,78.2)),dot(i+1.,vec2(12.9,78.2))))*43758.5);
    return mix(mix(h.x,h.y,f.x),mix(h.z,h.w,f.x),f.y);
}

void fragment(){
    vec3 c=texture(TEXTURE,UV).rgb;
    float low=min(c.r,min(c.g,c.b)),high=max(c.r,max(c.g,c.b));
    // Ice is pale and a little blue; the lines, the crease and the boards are not.
    vec2 at=abs(UV-vec2(.5,.538));
    vec2 round=max(at-vec2(.420-.17,.444-.112),vec2(0.))/vec2(.17,.112);
    float inside=1.-smoothstep(.985,1.0,length(round));
    float ice=inside*smoothstep(.46,.60,low)*(1.-smoothstep(.31,.36,high-low));
    // The white of the boards, not the steps of the stands above them.
    float wall=show*(1.-inside)*smoothstep(.62,.74,low)*step(abs(UV.x-.5),.436);
    c=mix(c,paint*(.55+.55*low),wall);
    // The crease keeps its blue, scratches and all.
    float top=UV.y<.5 ? UV.y-.1487 : .9345-UV.y;
    // Behind the goal line it is a box with two round corners, in pixels of the picture.
    vec2 box=vec2(abs(UV.x-.5)*1920.,-top*2960.);
    float behind=step(length(max(box-vec2(92.,30.),vec2(0.))/vec2(25.,21.)),1.)*step(-4.,box.y);
    float crease=max(step(length(vec2((UV.x-.5)/.1005,top/.0455)),1.)*step(0.,top),behind);
    ice*=1.-crease;
    float grey=dot(c,vec3(.30,.55,.15));
    vec3 white=mix(vec3(grey),c,.34);
    // Less of the dark rim, and paler between the lamps.
    white=mix(white,vec3(.905,.925,.955),.55);
    c=mix(c,white,ice);
    // The L marks at the four end dots, in rink feet from the dot.
    vec2 foot=vec2(abs(UV.x-.5)-.25,UV.y-(UV.y<.5 ? .2298 : .853))*vec2(127.,300.);
    vec2 q=abs(foot);
    vec2 px=fwidth(UV)*vec2(127.,300.)*.6;      // (not of foot, which jumps in the middle of the rink)
    float across=(1.-smoothstep(.13,.13+px.y,abs(q.y-2.1)))*smoothstep(.8-px.x,.8,q.x)*(1.-smoothstep(3.8,3.8+px.x,q.x));
    float up=(1.-smoothstep(.11,.11+px.x,abs(q.x-.92)))*smoothstep(2.-px.y,2.,q.y)*(1.-smoothstep(5.,5.+px.y,q.y));
    c=mix(c,vec3(.87,.31,.37),max(across,up)*.92);
    // The lamps over the ice. Their glare goes half as fast as the ice below the camera.
    vec2 lamp=(UV-eye*.5)*vec2(384.,592.)/vec2(52.,58.);
    vec2 cell=floor(lamp);
    vec2 in_cell=(lamp-cell-.5)*vec2(52.,58.);
    float tube=0.;
    for(int i=-1;i<=1;i++){
        vec2 d=(in_cell-vec2(float(i)*6.5,0.))/vec2(3.6,7.);
        tube+=exp(-dot(d,d)*1.4);
    }
    float rough=grain(UV*vec2(384.,592.)*vec2(3.2,.9))*.4+grain(UV*vec2(384.,592.)*vec2(.6,.35))*.6;
    float side=mod(cell.x+cell.y,2.)<.5 ? 1. : .35;
    float glare=min(tube,1.)*side*smoothstep(.12,.62,rough)*inside;
    c=mix(c,vec3(1.),glare*.85);
    // The far boards, upside down in the ice, softer the farther they are.
    float deep=UV.y-FOOT;
    if(deep>0. && deep<.05 && inside>0.){
        float blur=deep*.10+.0006;
        vec3 m=vec3(0.);
        for(int i=-2;i<=2;i++)m+=texture(TEXTURE,vec2(UV.x+float(i)*blur*.6,FOOT-deep*.62+float(i)*blur)).rgb;
        float straight=1.-smoothstep(.17,.27,abs(UV.x-.5));
        m=mix(m,m*(paint*.8+.25),show*.8);
        c=mix(c,c*(.55+.5*m/5.),inside*straight*.55*(1.-smoothstep(.0,.045,deep)));
    }
    COLOR=vec4(c,1.);
}
