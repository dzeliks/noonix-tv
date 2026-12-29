#version 440
// a theme's backdrop (Sky.qml): two hues across at an angle, sinking into the deep colour. a piece of
// it (region) comes out as the whole does there, so a shade over a page never shows its edge
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float angle;
    float sink;         // how much of the deep colour is over the hues at the foot
    float lift;         // 1: the deep colour on top, the hues rise from the foot
    vec4 region;        // this item's place in the whole: x, y, w, h (0..1)
    vec2 size;          // the whole, in points
    vec4 c1;
    vec4 c2;
    vec4 deep;
    vec4 fade;          // see-through down the item: at the top, where the middle is, there, at the foot
};
void main() {
    vec2 p = region.xy + qt_TexCoord0 * region.zw;
    vec2 dir = vec2(sin(angle), -cos(angle));
    float len = abs(size.x * dir.x) + abs(size.y * dir.y);
    float t = clamp((dot((p - 0.5) * size, dir) / len + 0.5 - 0.08) / 0.84, 0.0, 1.0);
    float a = lift > 0.5 ? mix(1.0, 1.0 - sink * 1.1, clamp((p.y - 0.3) / 0.7, 0.0, 1.0)) : p.y * sink;
    vec3 c = mix(mix(c1.rgb, c2.rgb, t), deep.rgb, clamp(a, 0.0, 1.0));
    // dark slopes this long show their steps: under one step of noise hides them
    // (black stays black: its pixels are off on an oled)
    if (c.r + c.g + c.b > 0.001) c += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.0;
    float y = qt_TexCoord0.y;
    float o = y < fade.y ? mix(fade.x, fade.z, y / max(fade.y, 0.001)) : mix(fade.z, fade.w, (y - fade.y) / max(1.0 - fade.y, 0.001));
    fragColor = vec4(c, 1.0) * o * qt_Opacity;
}
