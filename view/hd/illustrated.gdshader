shader_type canvas_item;
render_mode unshaded;

// The UV pass uses exactly the same atlas rectangles as the Cycles render.
// Black is an occluder. Blue distinguishes torso, sleeves and stick tape.
uniform sampler2D print_map : filter_linear, repeat_disable;
#define PAINT : source_color
#define TINT source_color,
#include "kit.gdshaderinc"
vec3 leather(vec2 q){
    float grain=textureLod(swatches,vec2(.02,.52)+.46*q,3.8).r;
    return pad_dye(q)*(.77+.34*grain);
}
// Smooth the sampled UV pass within each printed surface. Discard neighbours
// across sleeve/torso/occluder seams. Averages are in atlas texels, not screen
// pixels, so the number stays sewn to its original jersey through a zoom.
vec3 join_patch(vec3 here, vec3 there) {
    vec3 d=abs(there-here);
    float w=1.0-smoothstep(0.027,0.061,max(d.b*2.0,max(d.r,d.g)));
    return vec3(there.rg*w,w);
}
// The goalie's print from the whole texels of one part only. A linear sample
// mixes a trace of the neighbouring part into the pattern along each seam, and
// the outermost texels were baked half covered, so read just inside them.
float own_part(ivec2 at,float b){return step(abs(texelFetch(print_map,at,0).b-b),.018);}
// Where two parts meet, stray texels can carry the tag of a third. Give those to
// the part that surrounds them.
vec3 settle(ivec2 at,vec3 here){
    vec3 s[9];
    for(int i=0;i<9;i++)s[i]=texelFetch(print_map,at+ivec2(i%3-1,i/3-1),0).rgb;
    vec3 best=here;
    int most=0;
    int own=0;
    for(int i=0;i<9;i++){
        if(abs(s[i].b-here.b)<.018)own++;
        if(s[i].b<.06)continue;
        int n=0;
        for(int j=0;j<9;j++)if(abs(s[i].b-s[j].b)<.018)n++;
        if(n>most){most=n;best=s[i];}
    }
    return own<4&&here.b>.06?best:here;
}
vec2 own_print(vec2 q,vec3 here){
    ivec2 at=ivec2(q);
    vec2 inward=vec2(own_part(at+ivec2(1,0),here.b)-own_part(at-ivec2(1,0),here.b),
                     own_part(at+ivec2(0,1),here.b)-own_part(at-ivec2(0,1),here.b));
    vec3 inside=texelFetch(print_map,at+ivec2(inward),0).rgb;
    if(abs(inside.b-here.b)<.018){q+=inward;here=inside;}
    vec2 cell=floor(q);
    vec2 f=q-cell-.5;
    vec3 sum=vec3(0.);
    for(int y=-1;y<2;y++)for(int x=-1;x<2;x++){
        vec2 o=vec2(float(x),float(y));
        vec3 s=texelFetch(print_map,ivec2(cell+o),0).rgb;
        vec2 e=abs(o-f);
        vec2 k=mix(.75-e*e,.5*(1.5-e)*(1.5-e),step(.5,e));
        vec3 gap=abs(s-here);
        float w=k.x*k.y*step(gap.b,.018)*(1.-smoothstep(.06,.14,max(gap.r,gap.g)));
        sum+=vec3(s.rg,1.)*w;
    }
    return sum.z>.0001?sum.xy/sum.z:here.rg;
}
vec4 smooth_light(vec4 c,vec4 s){
    vec3 delta=s.rgb-c.rgb;
    float w=(1.0-smoothstep(.018,.19,dot(delta,delta)))*s.a;
    return vec4(s.rgb*w,w);
}

// Read modulation before the automatic texture sample. Hide only the source
// sprite when its registered replacement is drawn, leaving child shadows alone.
varying float opacity;
void vertex(){ opacity=COLOR.a; }
void fragment(){
    vec2 atlas_scale = fwidth(UV)/TEXTURE_PIXEL_SIZE;
    if(opacity==0.){discard;}
    vec4 raw=texture(TEXTURE,UV);
    // Empty corners of the silhouette cannot contribute to the output.
    
    // Draw the keyline from the baked alpha, with slightly more weight
    // under the skates and the shadow side of each form.
    float outline=0.;
    if (raw.a<1.){
        // Use a lighter line on the thin wooden shaft and taped blade.
        vec2 axis=TEXTURE_PIXEL_SIZE*vec2(1.7,0.);
        float coverage=max(max(texture(print_map,UV-axis).b,texture(print_map,UV+axis).b),
                           max(texture(print_map,UV-axis.yx).b,texture(print_map,UV+axis.yx).b));
        vec2 d=TEXTURE_PIXEL_SIZE*mix(.79,1.44,smoothstep(.04,.275,coverage));
        vec2 a=vec2(d.x,0.), b0=vec2(0.,d.y);
        float side=max(texture(TEXTURE,UV-a).a,texture(TEXTURE,UV+a).a);
        float down=texture(TEXTURE,UV-b0).a;
        float up=texture(TEXTURE,UV+b0*.78).a;
        vec2 skew=d*.71;
        vec2 cross_d=vec2(skew.x,-skew.y);
        float diagonal=max(max(texture(TEXTURE,UV-skew).a,texture(TEXTURE,UV+skew).a),
                           max(texture(TEXTURE,UV-cross_d).a,texture(TEXTURE,UV+cross_d).a));
        outline=max(max(side*.95,diagonal*.93),max(down,up*.75));
    }
    if(max(raw.a,outline)<.003){discard;}
    vec3 m=texture(print_map,UV).rgb;
    vec2 h=TEXTURE_PIXEL_SIZE*vec2(0.84,0.0);
    vec2 v=h.yx;
    vec4 l=texture(TEXTURE,UV-h);
    vec4 r=texture(TEXTURE,UV+h);
    vec4 t=texture(TEXTURE,UV-v);
    vec4 b=texture(TEXTURE,UV+v);
    vec4 light=vec4(raw.rgb*1.65,1.65)+smooth_light(raw,l)+smooth_light(raw,r)+smooth_light(raw,t)+smooth_light(raw,b);
    vec3 c=light.rgb/light.a;
    vec3 baked=c;
    if(detail && m.b<.1) {
        vec3 neighbourhood=.25*(l.rgb+r.rgb+b.rgb+t.rgb);
        c=mix(c,raw.rgb,.64)+clamp((raw.rgb-neighbourhood)*.27,vec3(-.055),vec3(.07));
    }
    vec3 part=texelFetch(print_map,ivec2(UV/TEXTURE_PIXEL_SIZE),0).rgb;
    vec2 texel_at=UV*vec2(textureSize(print_map,0));
    if(goalie){part=settle(ivec2(texel_at),part);}
    int tag=int(round(part.b*255.));
    // The shaft and skates are tagged 0 or 1.
    if(goalie&&tag==1){tag=0;}
    // Dark ends of the straps poke through the leg pads. Close the pad over a
    // speck with leather around it. Wood or any other part nearby rules it out.
    float patched=0.;
    bool enclosed=false;
    if(goalie&&(tag==0||abs(tag-189)<5||abs(tag-164)<5)){
        vec4 face=vec4(0.);
        vec2 at=vec2(0.);
        float tone=0.;
        for(int i=0;i<8;i++){
            float turn=.7853982*float(i);
            vec2 away=5.*vec2(cos(turn),sin(turn));
            vec2 ring=UV+away*TEXTURE_PIXEL_SIZE;
            vec3 s=texelFetch(print_map,ivec2(texel_at+away),0).rgb;
            vec4 lit_ring=texture(TEXTURE,ring);
            if(min(abs(s.b-.741),abs(s.b-.643))<.018&&(tone==0.||abs(s.b-tone)<.018)){
                tone=s.b;
                face+=vec4(lit_ring.rgb,1.);
                at+=s.rg;
            }else if(s.b>.02||lit_ring.a<.98||lit_ring.r-lit_ring.b>.07){face.a-=8.;}
        }
        enclosed=face.a>5.5;
        if(enclosed){
            vec3 around=face.rgb/face.a;
            patched=tag==0?1.:smoothstep(.10,.25,max(around.r,max(around.g,around.b))-max(c.r,max(c.g,c.b)));
            c=mix(c,around,patched);
            if(tag==0){
                part=vec3(at/face.a,tone);
                tag=int(round(tone*255.));
            }
        }
    }
    vec2 p=part.rg;
    bool torso=tag>235;
    bool sleeve=abs(tag-130)<9;
    vec4 ink=vec4(0.);
    float fold=1.;
    if(torso||sleeve){
        if(abs(m.b-part.b)>.018)m=part;
        vec3 avg=vec3(1.7*m.rg,1.7)+join_patch(m,texture(print_map,UV-h).rgb)
            +join_patch(m,texture(print_map,UV+h).rgb)+join_patch(m,texture(print_map,UV-v).rgb)
            +join_patch(m,texture(print_map,UV+v).rgb);
        // Replace the sum, not p: another write to p changes how Metal rounds it
        // for a few skater pixels.
        if(goalie){avg=vec3(own_print(texel_at,part),1.);}
        p=(avg.xy/avg.z-.5)/.30+.5;
        if(sleeve){p=1.-p;}
        if(mirrored){p.x=1.-p.x;}
        vec2 panel=(p-.5)*vec2(.80,.85)+vec2(.50,.47);
        float hem=1.-smoothstep(.41,.545,max(abs(panel.x-.5),abs(panel.y-.5)));
        float loom=textureLod(knit,panel,sleeve?5.4:4.15).g;
        fold+=hem*clamp((loom-.915)*(sleeve?.87:1.55),-.29,.095);
        if(torso&&front&&has_crest){
            ink=chest_mark(p,max(atlas_scale.x,atlas_scale.y));
        }else{ink=lettering(p,sleeve);}
    }
    bool leg_pad=goalie&&tag==189;
    bool mitt=goalie&&tag==164;
    if((leg_pad||mitt)&&patched<1.){p=own_print(texel_at,part);}
    // Part IDs occupy the unused blue values of the original print pass.
    float value=max(c.r,max(c.g,c.b));
    float red=smoothstep(.10,.34,c.r-c.g)*smoothstep(.055,.20,c.r-c.g*1.72);
    float neutral=1.-smoothstep(.055,.19,abs(c.r-c.b)+abs(c.g-c.b));
    vec3 dye=body_color.rgb;
    float amount=1.;
    float shade=value*(1.04+.10*red);
    if(torso || sleeve || tag==20 || tag==41){
        float weave=textureLod(swatches,.022+.45*fract(p),4.05).r;
        shade*=clamp(.895+.16*weave,.93,1.04);
        if(torso){
            dye=mix(sleeve_color.rgb,dye,smoothstep(yoke_line-.06,yoke_line+.06,p.y));
            dye=signature_stripe(dye,p,tag);
        }else if(sleeve){
            dye=mix(sleeve_color.rgb,arm_color.rgb,smoothstep(yoke_end-.055,yoke_end+.055,p.y));
            dye=signature_stripe(dye,p,tag);
        }else{
            dye=signature_stripe(sock_color.rgb,p,tag);
            amount=smoothstep(.12,.32,value);
        }
    }else if(tag==189){
        dye=leather(p);
        shade=clamp(.12+value*1.13,0.,1.05);
        amount=smoothstep(.1,.31,value);
    }else if(tag==102){
        dye=helmet_color.rgb;
        amount=neutral*smoothstep(.625,.69,p.y+.32*abs(p.x-.5)*abs(p.x-.5));
        shade=value*1.07;
        if(goalie){
            float paint=textureLod(swatches,.52+.46*p,4.).r;
            vec3 accent=distance(trim_color.rgb,secondary_color.rgb)<.36?body_color.rgb:secondary_color.rgb;
            dye=mix(trim_color.rgb,accent,smoothstep(.32,.68,paint));
            shade=value*(.70+.55*paint);
            amount=smoothstep(.09,.23,c.r-c.g);
        }
    }else if(tag==82){
        dye=pants_color.rgb;
        shade=clamp(value*2.7+.09,0.,1.15);
        amount=1.-smoothstep(.32,.51,value);
        c=mix(c,body_color.rgb*value,1.-amount);
    }else if(tag==164){
        dye=goalie?leather(p):mix(pants_color.rgb,trim_color.rgb,1.-smoothstep(.035,.075,abs(p.y-.20)));
        shade=goalie?value*1.18:value*2.4;
        amount=goalie?.86:.68;
    }else{
        dye=trim_color.rgb;
        amount=red;
    }
    c=mix(c,(.035+.965*dye)*shade,amount);
    // Both teams share the art of a white helmet. Its lower part, around the ear
    // and neck, goes dark with a coloured shell.
    if(tag==102 && !goalie){
        float under=1.-smoothstep(.625,.69,p.y+.32*abs(p.x-.5)*abs(p.x-.5));
        c*=mix(1.,.34,neutral*under*(1.-white_cloth(helmet_color.rgb)));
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
    c=mix(c,ink.rgb*clamp(.33+.70*value,.49,1.025),ink.a)*fold;
    // Stage 5B. Four broad paint values sampled from the B/C color key.
    // The ramps run on material color, before applying the existing team ink.
    {
        vec3 navy=vec3(.035,.058,.145);
        float high=max(c.r,max(c.g,c.b));
        float low=min(c.r,min(c.g,c.b));
        float s=high-low;
        float scarlet=smoothstep(.08,.25,c.r-max(c.b,c.g));
        float cobalt=smoothstep(.035,.14,c.b-c.r)*smoothstep(.012,.065,c.b-c.g);
        float level=clamp(high,0.,1.);
        float dark=smoothstep(.115,.23,level);
        float mid=smoothstep(.32,.44,level);
        float bright=smoothstep(.56,.68,level);
        float glint=smoothstep(.80,.95,level);
        vec3 frost=mix(navy,vec3(.21,.30,.49),dark);
        frost=mix(frost,vec3(.55,.65,.82),mid);
        frost=mix(frost,vec3(.842,.898,.99),bright);
        frost=mix(frost,vec3(1.,.992,.972),glint);
        vec3 red_paint=mix(vec3(.29,.016,.046),vec3(.647,.075,.098),dark);
        red_paint=mix(red_paint,vec3(.91,.102,.118),mid);
        red_paint=mix(red_paint,vec3(.994,.095,.135),bright);
        red_paint=mix(red_paint,vec3(1.,.305,.275),glint);
        vec3 blue_paint=mix(navy,vec3(.059,.133,.378),dark);
        blue_paint=mix(blue_paint,vec3(.043,.231,.659),mid);
        blue_paint=mix(blue_paint,vec3(.106,.341,.804),bright);
        blue_paint=mix(blue_paint,vec3(.237,.534,.994),glint);
        vec3 paint=mix(frost,blue_paint,cobalt);
        paint=mix(paint,red_paint,scarlet);
        // Keep the stick's golden wood separate from the red uniform.
        float wood=tag==0?smoothstep(.035,.16,c.g-c.b)*smoothstep(.28,.50,c.g):0.;
        float timber=0.;
        if(goalie && tag==0){
            // The wide paddle often lies in shadow: go by hue, not brightness.
            float hue=baked.g/max(baked.r,.001);
            timber=smoothstep(.24,.33,hue)*(1.-smoothstep(.80,.90,hue))
                *smoothstep(.25,.42,(baked.r-baked.b)/max(baked.r,.001))*smoothstep(.07,.13,baked.r);
            wood=max(wood,timber);
        }
        vec3 painted=mix(c,paint,.80);
        // Light on the fabric without the darkness of the dye itself.
        float light=.90*high/(.035+.965*max(dye.r,max(dye.g,dye.b)));
        float own=amount*(1.-max(red_cloth(dye),max(blue_cloth(dye),white_cloth(dye))));
        painted=mix(painted,mix(c,cel(dye,light),.88),own);
        painted=mix(painted,c*vec3(1.12,1.05,.81),wood);
        painted=mix(painted,cel(vec3(.93,.56,.15),baked.r*.95),timber);
        if(tag==102 && !goalie){
            float skin=(1.-smoothstep(.61,.70,p.y))*smoothstep(.018,.064,raw.r-raw.g)
                *smoothstep(.002,.024,raw.g-raw.b)*smoothstep(.12,.25,raw.r)
                *smoothstep(.36,.54,raw.g/max(raw.r,.001));
            float plane=.32*value+.68*(1.-p.y);
            vec3 cheek=mix(vec3(.46,.196,.134),vec3(.973,.638,.415),smoothstep(.52,.61,plane));
            cheek*=.91+.14*smoothstep(.35,.67,raw.r);
            painted=mix(painted,cheek,skin);
        }

        // Stage 5C. Paint each piece in its own local coordinates so that
        // folds and specular shapes travel with the equipment.
        navy=vec3(.018,.031,.105);
        vec3 sapphire=vec3(.055,.218,.68);
        vec3 cobalt_hi=vec3(.12,.425,.98);
        vec3 steel=vec3(.693,.818,.976);
        float lightness=dot(c,vec3(.26,.55,.19));
        float facet=clamp(.65*value+.35*lightness,.0,1.);
        if(leg_pad||mitt){
            painted=cel_leather(pad_dye(p),leg_pad?.08+value*1.02:value*1.08);
        }else if(tag==102 && !goalie){
            float shell=smoothstep(.625,.69,p.y+.32*pow(abs(p.x-.5),2.));
            float white_hat=white_cloth(helmet_color.rgb);
            vec3 hat=mix(vec3(.032,.118,.41),vec3(.055,.30,.90),smoothstep(.655,.82,p.y));
            hat=mix(hat,mix(vec3(.66,.775,.91),vec3(.985,.995,1.),smoothstep(.65,.78,p.y)),white_hat);
            float own_hat=1.-max(white_hat,blue_cloth(helmet_color.rgb));
            hat=mix(hat,cel(helmet_color.rgb,mix(.30,.74,smoothstep(.655,.82,p.y))),own_hat);
            float stripe=p.y-.20*(p.x-.5)*(p.x-.5);
            float rim=1.-smoothstep(.013,.040,abs(stripe-.682));
            float glimmer=length(vec2((p.x-.39)*.43,p.y-.817+.55*(p.x-.39)*(p.x-.39)));
            hat=mix(hat,vec3(1.),1.-smoothstep(.033,.072,glimmer));
            hat=mix(hat,navy,.88*rim);
            painted=mix(painted,hat,.84*shell);
        }else if(tag==164){
            float cuff=1.-smoothstep(.07,.105,abs(p.y-.20));
            float seam=1.-smoothstep(.018,.047,abs(abs(p.y-.20)-.10));
            vec3 glove=mix(navy,sapphire,smoothstep(.052,.185,value));
            glove=mix(glove,cobalt_hi,cuff*.94);
            vec3 leather_tone=cel(glove_color.rgb,mix(.10,.60,smoothstep(.052,.185,value)));
            leather_tone=mix(leather_tone,mix(glove_color.rgb,vec3(1.),.16),cuff*.94);
            glove=mix(leather_tone,glove,blue_cloth(glove_color.rgb));
            float pads=abs(fract(p.x*3.+.16*p.y)-.5);
            glove=mix(glove,navy,.8*max(seam,smoothstep(.36,.5,pads)*smoothstep(.29,.42,p.y)));
            glove=mix(glove,steel,.8*(1.-smoothstep(.008,.04,abs(p.y-.15))));
            painted=mix(painted,glove,.91);
        }else if(tag==82){
            float seam=p.y+.33*abs(p.x-.5);
            float cut=1.-smoothstep(.0,.06,abs(seam-.72));
            float panel=smoothstep(.62,.705,seam);
            vec3 red_pads=mix(vec3(.55,.008,.075),vec3(.99,.035,.086),smoothstep(.16,.29,facet));
            vec3 blue_pads=mix(vec3(.019,.059,.236),sapphire,smoothstep(.129,.22,facet));
            vec3 pants=cel(pants_color.rgb,mix(.20,.62,smoothstep(.129,.27,facet)));
            pants=mix(pants,blue_pads,blue_cloth(pants_color.rgb));
            pants=mix(pants,red_pads,red_cloth(pants_color.rgb));
            pants=mix(pants,navy,.38*cut+.18*(1.-panel));
            // The thighs above the pads are pants too, not sweater.
            if(goalie){painted=pants;}
            else{painted=mix(painted,pants,.68);}
        }else if(tag==0 && wood<.05 && high<.5){
            vec3 boot=mix(navy,vec3(.2,.274,.388),smoothstep(.131,.24,level));
            boot=mix(boot,steel,smoothstep(.31,.44,level));
            painted=mix(painted,boot,.84);
        }
        // Narrow contour inside each existing silhouette, with a broken interior keyline.
        vec2 dx=1.48*h,dy=1.48*v;
        vec4 u0=texture(TEXTURE,UV-dx),u1=texture(TEXTURE,UV+dx);
        vec4 v0=texture(TEXTURE,UV-dy),v1=texture(TEXTURE,UV+dy);
        float outside=1.-min(min(u0.a,u1.a),min(v0.a,v1.a));
        float ridge=max(length(u1.rgb-u0.rgb),length(v1.rgb-v0.rgb));
        float pen=smoothstep(.42,.91,ridge)*(1.-smoothstep(.32,.79,value));
        
        float split=abs(texture(print_map,UV-v).b-part.b);
        float seam_ink=smoothstep(.087,.20,split)*.69;
        if(enclosed){seam_ink=0.;}
        float line=max(.85*smoothstep(.13,.96,outside),max(.66*pen,seam_ink));
        line*=1.-patched;
        painted=mix(painted,navy,line*(1.-wood*.75));
        c=mix(painted,ink.rgb*clamp(.72+.38*value,.78,1.),ink.a)*clamp(fold,.89,1.04);
    }
    // Tape follows the baked blade mask, including its original contact edge.
    if(abs(m.b-.23)<.019 && m.r<.08 && m.g<.08){
        if(detail)c+=vec3(.15,.16,.17)*max(0.,edge);
        float band=.5+.5*cos(dot(UV/TEXTURE_PIXEL_SIZE,vec2(1.47,1.1)));
        c*=vec3(.73,.79,.84)+.10*band;
        c+=vec3(.014,.021,.029)*clamp(lit*2.,0.,1.);
    }

    float stroke=outline*(1.-raw.a);
    float alpha=raw.a+stroke;
    vec3 fill=(clamp(c,0.,1.)*raw.a+vec3(.015,.031,.102)*stroke)/max(.001,alpha);
    COLOR=vec4(fill,alpha);
}
