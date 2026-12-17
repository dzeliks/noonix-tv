#version 440
// the rail's held lens: a drop of clear glass. what's under it comes up a little larger and bends at
// its rounded shoulder (colours split a little there), a hairline rim, a soft sheen. a capsule, antialiased.
// lift 0 is the resting pill: no copy, only its white over the rail (the same pixels as the pill)
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;        // the lens in px
    vec2 center;      // its centre over the source, in the source's px
    vec2 srcSize;     // the source's px
    float mag;        // how much larger the middle shows
    float bend;       // how far the shoulder bends (share of the radius)
    float px;         // one device pixel in item px
    float lift;       // 0 the pill .. 1 the drop: the glass, its edge and the copy come with it
    float fill;       // the pill's white (premultiplied alpha)
};
layout(binding = 1) uniform sampler2D src;

void main()
{
    vec2 p = qt_TexCoord0 * size;
    vec2 d = p - size * 0.5;
    float r = size.y * 0.5;
    vec2 q = vec2(max(abs(d.x) - (size.x * 0.5 - r), 0.0), d.y);
    float dist = length(q) - r;                  // < 0 inside
    float inside = clamp(-dist / r, 0.0, 1.0);   // 0 at the rim, 1 deep in
    // magnified in the middle; across the rounded shoulder near the rim it bends like the app's other glass
    // (glass.frag: a bevel, bend ~ edge^1.3, the colours split a little where it bends most)
    vec2 n = length(q) > 0.0 ? normalize(q * sign(d)) : vec2(0.0, -1.0);
    float t = clamp(-dist / (r * 0.6), 0.0, 1.0);
    float edge = (1.0 - t) * (1.0 - t);
    vec2 bendv = n * bend * r * pow(edge, 1.3);
    vec2 s = d / mag + bendv;
    vec2 uv = (center + s) / srcSize;
    vec4 c = texture(src, clamp(uv, vec2(0.0), vec2(1.0)));
    float disp = 0.35 * edge * edge;
    if (disp > 0.002) {
        c.r = mix(c.r, texture(src, clamp((center + d / mag + bendv * 1.12) / srcSize, vec2(0.0), vec2(1.0))).r, disp);
        c.b = mix(c.b, texture(src, clamp((center + d / mag + bendv * 0.88) / srcSize, vec2(0.0), vec2(1.0))).b, disp);
    }
    float onSrc = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
    // the copy comes in quickly as it lifts (at rest the rail under it shows as it is)
    c *= onSrc * clamp(lift * 3.0, 0.0, 1.0);
    // the glass itself (all premultiplied): nearly clear, a touch lighter on the shoulder
    float ga = (0.02 + 0.07 * edge) * lift;
    vec4 col = c + vec4(vec3(ga), ga) * (1.0 - c.a);
    col = col * (1.0 - fill) + vec4(fill);
    // the rim: a hairline, brightest along the top and the bottom (the system lens's look), faint at the sides
    float facing = 0.25 + 0.75 * abs(n.y);
    float rimA = (1.0 - smoothstep(0.0, 1.3 * px, -dist)) * 0.42 * facing * lift;
    col = col * (1.0 - rimA) + vec4(rimA);
    // a soft sheen inside the top edge
    float glint = smoothstep(r * 0.95, r * 0.35, abs(d.y + r * 0.55)) * smoothstep(0.0, 0.25, inside) * 0.06 * lift;
    col.rgb += vec3(glint) * col.a;
    float alpha = clamp(0.5 - dist / px, 0.0, 1.0);
    fragColor = vec4(col.rgb * alpha, col.a * alpha) * qt_Opacity;
}
