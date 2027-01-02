#version 440
// the item's uv plus its screen position, so the glass samples the backdrop
// right under it through any move or scale
layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 qt_TexCoord0;
layout(location = 1) out vec2 screenUv;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float w;            // item size, px (floats: no js vector per change)
    float h;
    float radius;
    float bevel;
    float refraction;
    float frost;
    float frostRadius;
    float tint;
    float dim;
    float adapt;
    float rim;
    float rimWidth;
    float sat;
    vec4 wash;
    float texelX;       // 1 / overlay size
    float texelY;
    float backdropOn;
    float soft;
    vec4 selfUv;        // where the item sits on screen (uv x, y, w, h): for a copy of it in a layer it fills; 0 = unused
    vec2 frostSize;     // the blurred copy, in its own pixels (upright on a phone: 135x240)
    vec4 layerUv;       // the layer it's drawn into, where that sits on screen (uv x, y, w, h); 0 = straight to the screen
};
#define size vec2(w, h)
#define screenTexel vec2(texelX, texelY)
out gl_PerVertex { vec4 gl_Position; };

void main()
{
    qt_TexCoord0 = qt_MultiTexCoord0;
    gl_Position = qt_Matrix * qt_Vertex;
    // the backdrop's v runs down the screen. ndc is y-up on screen but comes flipped when this
    // glass is drawn into a layer (the backdrop copy itself): the item's own top tells which
    float top = (qt_Matrix * vec4(0.0, 0.0, 0.0, 1.0)).y;
    float bottom = (qt_Matrix * vec4(0.0, size.y, 0.0, 1.0)).y;
    screenUv = vec2(gl_Position.x * 0.5 + 0.5, 0.5 + gl_Position.y * (top > bottom ? -0.5 : 0.5));
    // a row of a list that's drawn into a layer first: what came out above is its place in that, not on the screen
    if (layerUv.z > 0.0) screenUv = layerUv.xy + screenUv * layerUv.zw;
    // drawn into a layer of its own (the rail lens's copy): the layer is all of it, not the screen, so the
    // backdrop comes from where the item really is
    if (selfUv.z > 0.0) {
        vec4 a = qt_Matrix * vec4(0.0, 0.0, 0.0, 1.0);
        vec4 b = qt_Matrix * vec4(size, 0.0, 1.0);
        if (abs(abs(b.x - a.x) - 2.0) < 0.01 && abs(abs(b.y - a.y) - 2.0) < 0.01)
            screenUv = selfUv.xy + qt_MultiTexCoord0 * selfUv.zw;
    }
}
