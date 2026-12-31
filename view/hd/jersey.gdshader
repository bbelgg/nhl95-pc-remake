shader_type canvas_item;
render_mode unshaded;

// The UV pass uses exactly the same atlas rectangles as the Cycles render.
// Black is an occluder. Blue distinguishes torso, sleeves and stick tape.
uniform sampler2D print_map : filter_linear, repeat_disable;
uniform sampler2D crest : source_color, filter_linear, repeat_disable;
uniform sampler2D digits : filter_linear, repeat_disable;
uniform int shirt_number;
uniform bool mirrored;
uniform bool front;
uniform bool dark_kit;
uniform bool flyers;
uniform sampler2D knit : source_color,filter_linear_mipmap,repeat_disable;

vec4 filtered_ink(sampler2D art, vec2 pos, vec2 radius) {
    vec2 d = vec2(radius.x, -radius.y);
    return 0.25 * (texture(art,pos-radius) + texture(art,pos+radius)
                + texture(art,pos-d) + texture(art,pos+d));
}

vec4 lettering(vec2 p, bool sleeve) {
    vec4 result = vec4(0.0);
    if (shirt_number > 0) {
        float count = shirt_number > 9 ? 2.0 : 1.0;
        vec2 size = sleeve ? vec2(0.456 * count, 0.82) : vec2(0.486 * count, 0.87);
        vec2 q = (p - 0.5) / size + 0.5;
        if (min(q.x,q.y) >= 0.0 && max(q.x,q.y) < 1.0) {
            float col = floor(q.x * count);
            int digit = count > 1.0 && col < 1.0 ? shirt_number / 10 : shirt_number % 10;
            vec2 digit_uv = vec2((float(digit)+fract(q.x * count))*0.1,q.y);
            vec3 mask = filtered_ink(digits,digit_uv,vec2(0.0025,0.016) * (sleeve ? 1.9 : 1.0)).rgb;
            vec3 white = vec3(1.0,0.986,0.958);
            vec3 black = vec3(0.042,0.049,0.071);
            vec3 red = vec3(0.90,0.06,0.105);
            bool light_ink = sleeve && flyers ? !dark_kit : dark_kit;
            vec3 fill = light_ink ? white : black;
            vec3 binding = light_ink ? black : (flyers ? white : red);
            result = vec4(mix(binding,fill,mask.r),mix(mask.g,mask.b,0.23));
        }
    }
    return result;
}

// Smooth the sampled UV pass within each printed surface. Discard neighbours
// across sleeve/torso/occluder seams. Averages are in atlas texels, not screen
// pixels, so the number stays sewn to its original jersey through a zoom.
vec3 join_patch(vec3 here, vec3 there) {
    vec3 d=abs(there-here);
    float w=1.0-smoothstep(0.027,0.061,max(d.b*2.0,max(d.r,d.g)));
    return vec3(there.rg*w,w);
}
vec4 smooth_light(vec4 c,vec4 s){
    vec3 delta=s.rgb-c.rgb;
    float w=(1.0-smoothstep(.018,.19,dot(delta,delta)))*s.a;
    return vec4(s.rgb*w,w);
}
void fragment(){
    vec4 raw=texture(TEXTURE,UV);
    vec3 m=texture(print_map,UV).rgb;
    vec2 h=TEXTURE_PIXEL_SIZE*vec2(0.84,0.0);
    vec2 v=h.yx;
    vec4 l=texture(TEXTURE,UV-h);
    vec4 r=texture(TEXTURE,UV+h);
    vec4 t=texture(TEXTURE,UV-v);
    vec4 b=texture(TEXTURE,UV+v);
    vec4 light=vec4(raw.rgb*1.65,1.65)+smooth_light(raw,l)+smooth_light(raw,r)+smooth_light(raw,t)+smooth_light(raw,b);
    vec3 c=light.rgb/light.a;
    bool torso=m.b>.925;
    bool sleeve=abs(m.b-.51)<.035;
    vec4 ink=vec4(0.);
    float fold=1.;
    if(torso||sleeve){
        vec3 avg=vec3(1.7*m.rg,1.7)+join_patch(m,texture(print_map,UV-h).rgb)
            +join_patch(m,texture(print_map,UV+h).rgb)+join_patch(m,texture(print_map,UV-v).rgb)
            +join_patch(m,texture(print_map,UV+v).rgb);
        vec2 p=(avg.xy/avg.z-.5)/.30+.5;
        if(sleeve){p=1.-p;}
        if(mirrored){p.x=1.-p.x;}
        vec2 panel=(p-.5)*vec2(.80,.85)+vec2(.50,.47);
        float hem=1.-smoothstep(.41,.545,max(abs(panel.x-.5),abs(panel.y-.5)));
        float loom=textureLod(knit,panel,sleeve?5.4:4.15).g;
        fold+=hem*clamp((loom-.915)*(sleeve?.87:1.55),-.29,.095);
        if(torso&&front){
            if(min(p.x,p.y)>=0. && max(p.x,p.y)<=1.){ink=filtered_ink(crest,p,vec2(.014,.015));}
        }else{ink=lettering(p,sleeve);}
    }
    // Deep navy bounce in dark gear, warm crest and sweater midtones.
    float lit=max(c.r,max(c.g,c.b));
    float warm=smoothstep(.075,.35,c.r-c.b);
    float cool=(1.-warm)*(1.-smoothstep(.19,.87,lit));
    float edge=clamp((b.a+r.a-t.a-l.a)*.65,-.75,1.);
    vec3 fabric=mix(vec3(.86,.91,1.04),vec3(1.015,1.012,1.),smoothstep(.27,.97,lit));
    c*=mix(fabric,vec3(.99,.93,.91),warm);
    c+=cool*vec3(.001,.012,.034)+edge*vec3(.075,.095,.135);
    c+=warm*vec3(.018,.007,.002);
    c+=.015*(t.rgb+l.rgb-b.rgb-r.rgb);
    c=mix(c,ink.rgb*clamp(.33+.70*lit,.49,1.025),ink.a)*fold;
    // Tape follows the baked blade mask, including its original contact edge.
    if(abs(m.b-.23)<.019 && m.r<.08 && m.g<.08){
        float band=.5+.5*cos(dot(UV/TEXTURE_PIXEL_SIZE,vec2(1.47,1.1)));
        c*=vec3(.73,.79,.84)+.10*band;
        c+=vec3(.014,.021,.029)*clamp(lit*2.,0.,1.);
    }
    COLOR=vec4(clamp(c,0.,1.),raw.a);
}
