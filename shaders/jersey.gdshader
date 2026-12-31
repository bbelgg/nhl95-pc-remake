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

vec4 filtered_ink(sampler2D art, vec2 pos, vec2 radius) {
    vec2 d = vec2(radius.x, -radius.y);
    return 0.25 * (texture(art,pos-radius) + texture(art,pos+radius)
                + texture(art,pos-d) + texture(art,pos+d));
}

vec4 lettering(vec2 p, bool sleeve) {
    vec4 result = vec4(0.0);
    if (shirt_number > 0) {
        float count = shirt_number > 9 ? 2.0 : 1.0;
        vec2 size = sleeve ? vec2(0.41 * count, 0.76) : vec2(0.49 * count, 0.83);
        vec2 q = (p - 0.5) / size + 0.5;
        if (min(q.x,q.y) >= 0.0 && max(q.x,q.y) < 1.0) {
            float col = floor(q.x * count);
            int digit = count > 1.0 && col < 1.0 ? shirt_number / 10 : shirt_number % 10;
            vec2 digit_uv = vec2((float(digit)+fract(q.x * count))*0.1,q.y);
            vec3 mask = filtered_ink(digits,digit_uv,vec2(0.0019,0.011) * (sleeve ? 2.1 : 1.0)).rgb;
            vec3 white = vec3(1.0,0.986,0.958);
            vec3 black = vec3(0.042,0.049,0.071);
            vec3 red = vec3(0.76,0.045,0.086);
            bool light_ink = sleeve && flyers ? !dark_kit : dark_kit;
            vec3 fill = light_ink ? white : black;
            vec3 binding = light_ink ? black : (flyers ? white : red);
            result = vec4(mix(mix(black,binding,mask.g),fill,mask.r),mask.b);
        }
    }
    return result;
}

void fragment() {
    vec4 base = texture(TEXTURE,UV);
    vec3 surface = texture(print_map,UV).rgb;
    bool torso = surface.b > 0.94;
    bool sleeve = abs(surface.b - 0.51) < 0.025;
    vec2 p = (surface.rg - vec2(0.5)) / 0.30 + vec2(0.5);
    if (sleeve) {
        p = vec2(1.0) - p;
    }
    if (mirrored) {
        p.x = 1.0 - p.x;
    }
    vec4 ink = vec4(0.0);
    if (torso && front) {
        if (min(p.x,p.y) >= 0.0 && max(p.x,p.y) <= 1.0) {
            ink = filtered_ink(crest,p,vec2(0.012,0.014));
        }
    } else if (torso || sleeve) {
        ink = lettering(p,sleeve);
    }
    float light = clamp(max(base.r,max(base.g,base.b))*0.69+0.38,0.46,1.08);
    COLOR = vec4(mix(base.rgb,ink.rgb*light,ink.a),base.a);
}
