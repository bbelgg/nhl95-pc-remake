// The team paint shared by the baked pictures (illustrated.gdshader) and the live
// skater (live.gdshader): kit colors, stripes, crest, numbers and the steps of light.
// PAINT and TINT are the color hints: a 3D shader has to keep the colors as they are stored.
uniform sampler2D crest : TINT filter_linear_mipmap, repeat_disable;
uniform sampler2D digits : filter_linear, repeat_disable;
uniform int shirt_number;
uniform bool mirrored;
uniform bool front;
uniform bool goalie;
uniform bool has_crest;
uniform vec4 body_color PAINT;
uniform vec4 sleeve_color PAINT;
uniform vec4 arm_color PAINT;
uniform vec4 sock_color PAINT;
uniform vec4 trim_color PAINT;
uniform vec4 secondary_color PAINT;
uniform vec4 helmet_color PAINT;
uniform vec4 pants_color PAINT;
uniform vec4 glove_color PAINT;
uniform vec4 pad_color PAINT;
uniform sampler2D swatches : filter_linear_mipmap,repeat_disable;
uniform int stripe_style;
uniform int pad_style;
uniform bool detail;

vec3 stripe(vec3 base, vec2 q) {
    float x=q.y;
    if(stripe_style==5)x-=.78*abs(q.x-.5);
    float d=abs(x);
    vec3 inner=trim_color.rgb;
    vec3 outer=trim_color.rgb;
    if(stripe_style==1)inner=secondary_color.rgb;
    if(stripe_style==2 || stripe_style==5)outer=secondary_color.rgb;
    if(stripe_style==3)inner=base;
    if(stripe_style==4 && x>0.)inner=secondary_color.rgb;
    return mix(mix(inner,outer,smoothstep(.35,.52,d)),base,smoothstep(.85,1.05,d));
}

// Stripe.CANADIENS through Stripe.BLUES in styles.gd. Use the same local
// coordinates as the crest, before resizing it. Socks use their own UVs.
uniform bool road_jersey;
// The yoke color ends here on the chest. Higher up for a man in the penalty box:
// his arms hide the rest.
uniform float yoke_line = .02;
// The yoke color ends here on the arm: .875 at the shoulder, 1.2 above the cuff.
uniform float yoke_end = .875;

vec3 signature_stripe(vec3 base, vec2 p, int tag) {
    bool chest = tag > 235;
    bool arm = abs(tag-130) < 9;
    float x = chest ? (p.y-1.19)*6. : (arm ? (p.y-1.46)*4. : (p.y-(tag==41?.45:.54))*5.);
    if (stripe_style < 6) return stripe(base,vec2(p.x,x));

    vec3 trim = trim_color.rgb;
    vec3 accent = secondary_color.rgb;
    float d = abs(x);
    if (stripe_style == 6) {
        // Montreal's blue chest band wraps around the red sweater only.
        if (chest && road_jersey) {
            float y = abs(p.y-.50);
            vec3 band = mix(trim,accent,smoothstep(.238,.276,y));
            base = mix(band,base,smoothstep(.314,.354,y));
            return mix(base,accent,1.-smoothstep(.38,.57,d));
        }
        vec3 band = mix(trim,accent,smoothstep(.61,.79,d));
        return mix(band,base,smoothstep(.98,1.18,d));
    }
    if (stripe_style == 7) {
        // Rangers: separate the red and blue rails with white fabric.
        vec3 white = road_jersey ? accent : body_color.rgb;
        vec3 band = mix(trim,white,smoothstep(.32,.49,d));
        band = mix(band,accent,smoothstep(.61,.77,d));
        if (chest && !road_jersey) {
            float seam = p.y-.02-.19*abs(p.x-.5);
            base = mix(sleeve_color.rgb,trim,smoothstep(-.05,.01,seam));
            base = mix(base,white,smoothstep(.045,.095,seam));
        }
        return mix(band,base,smoothstep(1.02,1.22,d));
    }
    if (stripe_style == 8) {
        // Vancouver: black, gold and red with a black lower panel.
        vec3 black = pants_color.rgb;
        vec3 band = mix(black,accent,smoothstep(-.78,-.60,x));
        band = mix(band,trim,smoothstep(-.10,.10,x));
        band = mix(band,black,smoothstep(.60,.78,x));
        if (!chest) band = mix(band,base,smoothstep(.99,1.19,x));
        return mix(base,band,smoothstep(-1.19,-.99,x));
    }
    // A continuous diagonal across the torso, reversed on the back.
    // Limit the slope at the wraparound so it stays below the crest.
    float across = clamp(p.x-.5,-.83,.83);
    if (chest) x += (front ? 1. : -1.)*across*1.35;
    if (arm) x += across*.73;
    if (stripe_style == 9) {
        // Anaheim: a silver welt and teal inset over a contrasting hem.
        vec3 band = mix(base,vec3(.72,.76,.81),smoothstep(-1.17,-.96,x));
        band = mix(band,accent,smoothstep(-.75,-.56,x));
        band = mix(band,trim,smoothstep(.08,.27,x));
        return chest ? band : mix(band,base,smoothstep(.98,1.18,x));
    }
    // St Louis: descending gold and blue piping into a deep red panel.
    vec3 blue = road_jersey ? body_color.rgb : trim;
    vec3 gold = road_jersey ? trim : vec3(1.,.73,.14);
    vec3 band = mix(base,blue,smoothstep(-1.2,-1.,x));
    band = mix(band,gold,smoothstep(-.75,-.55,x));
    band = mix(band,blue,smoothstep(-.32,-.13,x));
    band = mix(band,accent,smoothstep(.02,.23,x));
    return chest ? band : mix(band,base,smoothstep(1.02,1.22,x));
}

uniform sampler2D knit : TINT filter_linear_mipmap,repeat_disable;

vec4 filtered_ink(sampler2D art, vec2 pos, vec2 radius) {
    vec2 d = vec2(radius.x, -radius.y);
    return 0.25 * (texture(art,pos-radius) + texture(art,pos+radius)
                + texture(art,pos-d) + texture(art,pos+d));
}

vec4 chest_mark(vec2 p, float atlas_step) {
    // The 4:3 mark spans about 30 x 22 atlas pixels on a frontal pose.
    // The keeper's panel is slightly shorter than the skater's.
    vec2 size = goalie ? vec2(1.17,1.05) : vec2(1.32,.81);
    vec2 q = (p - vec2(.5,.48)) / size + .5;
    if (max(abs(q.x-.5),abs(q.y-.5)) > .55) {
        return vec4(0.);
    }
    // Use sprite scale for the mip level. UV jumps at the glove and sleeve
    // boundaries would otherwise blur the mark as the arms cross it.
    vec2 pixels = vec2(textureSize(crest,0));
    float lod = max(0.,log2(max(1.,atlas_step*pixels.x/30.))-.45);
    vec4 mark = textureLod(crest,q,lod);
    vec2 rim = vec2(.033,.045);
    float coverage = max(max(textureLod(crest,q+vec2(rim.x,0.),lod).a,
                             textureLod(crest,q-vec2(rim.x,0.),lod).a),
                         max(textureLod(crest,q+vec2(0.,rim.y),lod).a,
                             textureLod(crest,q-vec2(0.,rim.y),lod).a));
    vec3 thread = dot(body_color.rgb,vec3(.299,.587,.114)) < .57
        ? vec3(1.,.986,.958) : vec3(.042,.049,.071);
    float border = .92 * max(0.,coverage-mark.a);
    float alpha = mark.a + border;
    return vec4((mark.rgb*mark.a + thread*border)/max(alpha,.0001),alpha);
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
            vec3 panel_color = sleeve ? sleeve_color.rgb : body_color.rgb;
            bool light_ink = dot(panel_color,vec3(.299,.587,.114)) < .57;
            vec3 fill = light_ink ? white : black;
            vec3 binding = light_ink ? black : trim_color.rgb;
            result = vec4(mix(binding,fill,mask.r),mix(mask.g,mask.b,0.23));
        }
    }
    return result;
}

// Stage 5C.1. The approved red, blue and white paint was mixed for these three
// fabrics of the Rangers and Montreal kits. Every other dye gets the same
// steps of light and shadow from its own color.
float same(vec3 dye,vec3 swatch){return 1.-smoothstep(.04,.10,distance(dye,swatch));}
float red_cloth(vec3 dye){return same(dye,vec3(.863,.098,.184));}
float blue_cloth(vec3 dye){return same(dye,vec3(.086,.282,.596));}
float white_cloth(vec3 dye){return same(dye,vec3(.973,.980,.988));}
vec3 cel(vec3 dye,float light){
    float black=1.-smoothstep(.20,.42,max(dye.r,max(dye.g,dye.b)));
    vec3 tone=mix(dye*.36,vec3(.018,.028,.075),.35);
    tone=mix(tone,mix(dye*.68,vec3(.018,.031,.105),.10),smoothstep(.115,.23,light));
    tone=mix(tone,dye*.90,smoothstep(.32,.44,light));
    tone=mix(tone,dye*1.03+.012+black*vec3(.004,.006,.014),smoothstep(.56,.68,light));
    return mix(tone,mix(dye,vec3(1.),mix(.20,.07,black)),smoothstep(.80,.95,light));
}

vec3 pad_dye(vec2 q){
    float x=q.x-.5;
    float y=q.y-.5;
    float d=abs(abs(x)-.35);
    if(pad_style==1)d=abs(abs(y)-.24);
    if(pad_style==2)d=abs(y+.66*x);
    if(pad_style==3)d=abs(y-.72*abs(x)+.16);
    if(pad_style==4)d=max(0.,x+.28);
    if(pad_style==5)d=abs(abs(y+.52*x)-.18);
    vec3 rail=distance(trim_color.rgb,pad_color.rgb)<.47?body_color.rgb:trim_color.rgb;
    vec3 piping=distance(secondary_color.rgb,pad_color.rgb)<.42?rail:secondary_color.rgb;
    return mix(mix(rail,piping,smoothstep(.045,.07,d)),pad_color.rgb,smoothstep(.09,.115,d));
}

// Goalie leather in the same four steps. Pale pads take the cool shadow of the
// skaters' white cloth and keep only a hint of their own cream or grey.
vec3 cel_leather(vec3 dye,float light){
    vec3 pale=mix(vec3(.105,.150,.300),vec3(.40,.50,.69),smoothstep(.115,.23,light));
    pale=mix(pale,vec3(.68,.765,.90),smoothstep(.32,.44,light));
    pale=mix(pale,vec3(.915,.945,.99),smoothstep(.56,.68,light));
    pale=mix(pale,vec3(1.,.996,.985),smoothstep(.80,.95,light));
    pale*=mix(vec3(1.),dye/max(dye.r,max(dye.g,dye.b)),.6);
    return mix(cel(dye,light),pale,smoothstep(.62,.80,min(dye.r,min(dye.g,dye.b))));
}
