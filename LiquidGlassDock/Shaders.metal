#include <metal_stdlib>
using namespace metal;

struct GlassUniforms {
    float4 tint;
    float2 viewport;
    float2 dockCenter;
    float2 dockHalf;
    float2 light;
    float2 touch;
    float radius;
    float edge;
    float refraction;
    float dispersion;
    float maxLod;
    float saturation;
    float brightness;
    float rimPower;
    float time;
    float scroll;
    float touchStrength;
    float touchRadius;
    float enabled;
};

struct VOut {
    float4 pos [[position]];
    float2 uv;
};

vertex VOut fullscreenVertex(uint vid [[vertex_id]]) {
    float2 pos[4] = { float2(-1.0, -1.0), float2(1.0, -1.0), float2(-1.0, 1.0), float2(1.0, 1.0) };
    float2 uv[4] = { float2(0.0, 1.0), float2(1.0, 1.0), float2(0.0, 0.0), float2(1.0, 0.0) };
    VOut o;
    o.pos = float4(pos[vid], 0.0, 1.0);
    o.uv = uv[vid];
    return o;
}

float sdRoundBox(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float3 palette(float t) {
    return 0.5 + 0.5 * cos(6.28318 * (t + float3(0.0, 0.33, 0.67)));
}

fragment float4 sceneFragment(VOut in [[stage_in]],
                              constant GlassUniforms &u [[buffer(0)]]) {
    float2 uv = in.uv;
    float aspect = u.viewport.x / max(u.viewport.y, 1.0);
    float2 p = float2(uv.x * aspect, uv.y);
    float t = u.time * 0.10;

    float n1 = 0.5 + 0.5 * sin(p.x * 3.1 + t * 1.4 + sin(p.y * 4.0 - t));
    float n2 = 0.5 + 0.5 * cos(p.y * 4.3 - t * 1.2 + sin(p.x * 2.6 + t * 0.8));
    float n3 = 0.5 + 0.5 * sin((p.x + p.y) * 5.0 + t * 0.7);

    float3 bg = mix(float3(0.05, 0.08, 0.32), float3(0.62, 0.12, 0.52), n1);
    bg = mix(bg, float3(0.04, 0.45, 0.62), n2 * 0.55);
    bg += float3(1.0, 0.55, 0.15) * pow(n3, 5.0) * 0.45;
    float2 q = uv - 0.5;
    bg *= 1.0 - 0.55 * dot(q, q);

    float2 g = float2(p.x, p.y + u.scroll);
    float cell = 0.132;
    float2 cellId = floor(g / cell);
    float2 f = fract(g / cell) - 0.5;
    float2 local = f * cell;
    float hs = 0.046;
    float dTile = sdRoundBox(local, float2(hs, hs), 0.021);
    float tile = 1.0 - smoothstep(-0.0015, 0.0015, dTile);

    float rnd = hash21(cellId);
    float3 tc = mix(palette(rnd), float3(1.0), 0.12) * 0.95;

    float2 lf = local / hs;
    float kind = floor(rnd * 16.0);
    float gl = 0.0;
    if (kind < 4.0) {
        gl = 1.0 - smoothstep(0.0, 0.10, abs(length(lf) - 0.45));
    } else if (kind < 8.0) {
        float box = max(abs(lf.x), abs(lf.y));
        gl = 1.0 - smoothstep(0.0, 0.08, abs(box - 0.42));
    } else if (kind < 12.0) {
        float dx = min(abs(lf.x - lf.y), abs(lf.x + lf.y));
        gl = 1.0 - smoothstep(0.0, 0.08, dx - 0.08);
    } else {
        float plus = max(1.0 - smoothstep(0.0, 0.08, abs(lf.x) - 0.12),
                         1.0 - smoothstep(0.0, 0.08, abs(lf.y) - 0.12));
        gl = plus * (1.0 - smoothstep(0.42, 0.52, max(abs(lf.x), abs(lf.y))));
    }
    gl = saturate(gl);
    tc = mix(tc, float3(1.0), gl * 0.9);

    float2 lab = float2(local.x, local.y - 0.064);
    float label = (1.0 - smoothstep(0.0, 0.004, abs(lab.y) - 0.005)) *
                  (1.0 - smoothstep(0.0, 0.006, abs(lab.x) - 0.030));

    float3 col = bg;
    col = mix(col, tc, tile);
    col = mix(col, float3(1.0), label * 0.5 * (1.0 - tile));
    return float4(col, 1.0);
}

fragment float4 compositeFragment(VOut in [[stage_in]],
                                  texture2d<float> scene [[texture(0)]],
                                  constant GlassUniforms &u [[buffer(0)]]) {
    constexpr sampler smp(address::clamp_to_edge, filter::linear, mip_filter::linear);

    float2 uv = in.uv;
    float3 base = scene.sample(smp, uv, level(0.0)).rgb;
    if (u.enabled < 0.5) {
        return float4(base, 1.0);
    }

    float2 fragPx = uv * u.viewport;
    float2 p = fragPx - u.dockCenter;
    float d = sdRoundBox(p, u.dockHalf, u.radius);

    float shadow = exp(-max(d, 0.0) / max(u.radius * 0.22, 1.0)) * step(0.0, d) * 0.45;
    base *= 1.0 - shadow;

    float mask = 1.0 - smoothstep(-1.0, 1.0, d);
    if (mask <= 0.0) {
        return float4(base, 1.0);
    }

    float edgeT = saturate(1.0 - (-d) / max(u.edge, 1.0));
    float e = 1.0;
    float2 n2 = float2(
        sdRoundBox(p + float2(e, 0.0), u.dockHalf, u.radius) - sdRoundBox(p - float2(e, 0.0), u.dockHalf, u.radius),
        sdRoundBox(p + float2(0.0, e), u.dockHalf, u.radius) - sdRoundBox(p - float2(0.0, e), u.dockHalf, u.radius)
    );
    n2 = normalize(n2 + float2(1e-5, 1e-5));

    float td = length(p - (u.touch - u.dockCenter)) / max(u.touchRadius, 1.0);
    float touchMask = pow(saturate(1.0 - td), 2.0) * u.touchStrength;
    float2 offPx = n2 * (u.refraction * (pow(edgeT, 2.2) + touchMask * 0.8));
    float2 off = offPx / max(u.viewport, float2(1.0, 1.0));

    float3 gcol;
    gcol.r = scene.sample(smp, uv + off * (1.0 + u.dispersion), level(0.0)).r;
    gcol.g = scene.sample(smp, uv + off, level(0.0)).g;
    gcol.b = scene.sample(smp, uv + off * (1.0 - u.dispersion), level(0.0)).b;

    float lod = mix(u.maxLod, 1.2, edgeT);
    float3 blurred = scene.sample(smp, uv + off, level(lod)).rgb;
    gcol = mix(gcol, blurred, 0.88);

    float luma = dot(gcol, float3(0.2126, 0.7152, 0.0722));
    gcol = mix(float3(luma, luma, luma), gcol, u.saturation) * u.brightness;
    gcol = mix(gcol, u.tint.rgb, u.tint.a * (0.35 + 0.65 * luma));

    float2 L = normalize(u.light + float2(1e-5, 1e-5));
    float rim = pow(edgeT, u.rimPower);
    float spec = pow(saturate(dot(n2, L)), 6.0) * rim;
    float line = smoothstep(0.0, 1.5, -d) * (1.0 - smoothstep(1.5, 3.5, -d));
    gcol += float3(1.0, 1.0, 1.0) * (spec * 1.5 + line * 0.06);
    gcol += float3(0.55, 0.75, 1.0) * touchMask * 0.12;

    float3 inside = mix(base, gcol, 0.88 + 0.12 * edgeT);
    return float4(mix(base, inside, mask), 1.0);
}
