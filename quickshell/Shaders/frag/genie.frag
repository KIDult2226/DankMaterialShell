#version 450

// Inverse-map a sheet flowing through a fixed funnel, with +Y toward the Dock.
// Ported from niri's render_helpers/shaders/genie.frag.
// Side-rail Bezier control points follow usagimaru/GenieWarpMesh (MIT); the
// notice travels with this shader as ../genie.LICENSE.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 window_rect;
    vec4 target_rect;
    vec4 texture_rect;
    vec2 area_origin;
    vec2 effect_size;
    float dpr;
    float edge;
    float morph;
} ubuf;

layout(binding = 1) uniform sampler2D niri_tex;

vec2 to_axis(vec2 p) {
    if (ubuf.edge < 0.5) return p;
    if (ubuf.edge < 1.5) return vec2(p.y, -p.x);
    if (ubuf.edge < 2.5) return p.yx;
    return vec2(p.x, -p.y);
}
vec2 from_axis(vec2 p) {
    if (ubuf.edge < 0.5) return p;
    if (ubuf.edge < 1.5) return vec2(-p.y, p.x);
    if (ubuf.edge < 2.5) return p.yx;
    return vec2(p.x, -p.y);
}
vec4 axis_rect(vec4 r) {
    vec2 a = to_axis(r.xy);
    vec2 b = to_axis(r.xy + r.zw);
    return vec4(min(a, b), abs(b - a));
}
float funnel_pull(float distance) {
    float u = clamp(distance, 0.0, 1.0);
    for (int i = 0; i < 4; i++) {
        float y = u * (1.35 + u * (-0.75 + 0.4 * u));
        float dy = 1.35 + u * (-1.5 + 1.2 * u);
        u = clamp(u - (y - distance) / dy, 0.0, 1.0);
    }
    return u * u * (3.0 - 2.0 * u);
}

void main() {
    vec4 w = axis_rect(ubuf.window_rect);
    vec4 t = axis_rect(ubuf.target_rect);
    vec2 point = to_axis(ubuf.area_origin + qt_TexCoord0 * ubuf.effect_size);

    float lead = smoothstep(0.0, 0.55, ubuf.morph);
    float gather = smoothstep(0.0, 0.4, ubuf.morph);
    float lag = smoothstep(0.38, 1.0, ubuf.morph);
    float mouth = t.y + t.w * 0.5;
    float far_edge = mix(w.y, mouth, lag);
    float feed = smoothstep(0.55, 1.0, ubuf.morph);
    float near_edge = mix(w.y + w.w, mouth, lead) + w.w * feed;
    float length = max(near_edge - far_edge, 0.001);
    float row = (point.y - far_edge) / length;

    float distance = clamp((point.y - w.y) / max(mouth - w.y, 0.001), 0.0, 1.0);
    float pull = funnel_pull(distance) * gather;
    float width = mix(w.z, t.z, pull);
    float center = mix(w.x + w.z * 0.5, t.x + t.z * 0.5, pull);
    float column = (point.x - center) / max(width, 0.001) + 0.5;

    vec2 src_pt = from_axis(w.xy + vec2(column, row) * w.zw);
    vec2 uv = (src_pt - ubuf.window_rect.xy) / ubuf.window_rect.zw;
    uv = (uv - ubuf.texture_rect.xy) / ubuf.texture_rect.zw;
    vec2 extent = (ubuf.edge < 0.5 || ubuf.edge > 2.5)
        ? vec2(width, length) : vec2(length, width);
    vec2 coverage = clamp(min(uv, 1.0 - uv) * extent * ubuf.texture_rect.zw * ubuf.dpr + 0.5, 0.0, 1.0);
    vec4 texture_bounds = axis_rect(vec4(
        ubuf.window_rect.xy + ubuf.texture_rect.xy * ubuf.window_rect.zw,
        ubuf.texture_rect.zw * ubuf.window_rect.zw));
    float intake = mix(max(mouth, texture_bounds.y + texture_bounds.w), mouth, lead);
    float intake_coverage = clamp((intake - point.y) * ubuf.dpr + 0.5, 0.0, 1.0);
    vec4 color = texture(niri_tex, clamp(uv, 0.0, 1.0))
        * (coverage.x * coverage.y * intake_coverage);
    fragColor = color * ubuf.qt_Opacity;
}
