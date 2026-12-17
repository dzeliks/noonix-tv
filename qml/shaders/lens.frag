#version 440
// the rail's held lens: a drop of clear glass. what's under it comes up a little larger and bends in
// at the rim, a bright edge lit from the top left, a soft glint along the top. a capsule, antialiased
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;        // the lens in px
    vec2 center;      // its centre over the source, in the source's px
    vec2 srcSize;     // the source's px
    float mag;        // how much larger the middle shows
    float bend;       // how far the rim pulls in (share of the radius)
    float px;         // one device pixel in item px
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
    float rim = 1.0 - inside;
    // magnified in the middle, pulled in towards the rim like a thick lens
    vec2 dir = length(q) > 0.0 ? normalize(q) * sign(d) : vec2(0.0);
    vec2 s = d / mag - dir * bend * r * rim * rim * rim;
    vec2 uv = (center + s) / srcSize;
    vec4 c = texture(src, clamp(uv, vec2(0.0), vec2(1.0)));
    float onSrc = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
    c *= onSrc;
    // the glass itself (all premultiplied): a faint body, lighter towards the rim
    float ga = 0.05 + 0.10 * rim * rim;
    vec4 col = c + vec4(vec3(ga), ga) * (1.0 - c.a);
    // the edge: brightest where it faces the light (top left), a thin darker line inside it
    vec2 n = length(q) > 0.0 ? normalize(q * sign(d)) : vec2(0.0, -1.0);
    float facing = 0.35 + 0.65 * clamp(dot(n, normalize(vec2(-0.45, -0.9))) * 0.5 + 0.5, 0.0, 1.0);
    float edge = (1.0 - smoothstep(0.0, 2.2 * px, -dist)) * 0.8 * facing;
    float inner = (1.0 - smoothstep(2.2 * px, 5.0 * px, -dist)) * (1.0 - smoothstep(0.0, 2.2 * px, -dist));
    col = col * (1.0 - edge) + vec4(edge);
    col.rgb *= 1.0 - inner * 0.12;
    // the glint: a soft band near the top
    float glint = smoothstep(r * 0.95, r * 0.35, abs(d.y + r * 0.55)) * smoothstep(0.0, 0.25, inside) * 0.10;
    col.rgb += vec3(glint) * col.a;
    float alpha = clamp(0.5 - dist / px, 0.0, 1.0);
    fragColor = vec4(col.rgb * alpha, col.a * alpha) * qt_Opacity;
}
