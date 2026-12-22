#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Crenel's shader vocabulary. Every effect is a SwiftUI stitchable `colorEffect` or
// `layerEffect`, driven by a TimelineView clock and a few parameters.

namespace crenel {
    float hash(float2 p) {
        p = fract(p * float2(123.34, 456.21));
        p += dot(p, p + 45.32);
        return fract(p.x * p.y);
    }

    float noise(float2 p) {
        float2 i = floor(p);
        float2 f = fract(p);
        float2 u = f * f * (3.0 - 2.0 * f);
        return mix(mix(hash(i), hash(i + float2(1, 0)), u.x),
                   mix(hash(i + float2(0, 1)), hash(i + float2(1, 1)), u.x), u.y);
    }

    float fbm(float2 p) {
        float value = 0.0;
        float amplitude = 0.5;
        for (int i = 0; i < 4; i++) {
            value += amplitude * noise(p);
            p *= 2.03;
            amplitude *= 0.5;
        }
        return value;
    }
}

/// A slowly turning sphere of dots. `level` (0…1) swells the dots with the voice; the
/// sphere's colour runs from `top` to `bottom`. Used for dictation, recording and the
/// onboarding hero.
[[ stitchable ]] half4 crenelDotOrb(float2 position, half4 color, float2 size, float time,
                                    half4 top, half4 bottom, float level, float density) {
    float2 center = size * 0.5;
    float radius = min(size.x, size.y) * 0.42 * (1.0 + level * 0.06);
    float2 uv = (position - center) / radius;
    float r2 = dot(uv, uv);

    // Soft halo outside the sphere.
    float halo = exp(-max(0.0, sqrt(r2) - 1.0) * 5.0) * (0.22 + level * 0.35);
    half3 haloColor = mix(top.rgb, bottom.rgb, half(0.65));
    if (r2 > 1.0) {
        return half4(haloColor * half(halo), half(halo));
    }

    float z = sqrt(1.0 - r2);
    float3 p = float3(uv.x, uv.y, z);
    // Rotate around Y with time and a slight tilt around X.
    float a = time * 0.35;
    float3 q = float3(p.x * cos(a) + p.z * sin(a), p.y, -p.x * sin(a) + p.z * cos(a));
    float tilt = 0.32;
    q = float3(q.x, q.y * cos(tilt) - q.z * sin(tilt), q.y * sin(tilt) + q.z * cos(tilt));

    float latitude = asin(clamp(q.y, -1.0, 1.0));
    float longitude = atan2(q.x, q.z);
    float rows = density;
    float row = floor((latitude / M_PI_F + 0.5) * rows);
    float rowLatitude = ((row + 0.5) / rows - 0.5) * M_PI_F;
    float columns = max(3.0, floor(rows * 2.0 * cos(rowLatitude)));
    float column = floor((longitude / (2.0 * M_PI_F) + 0.5) * columns);
    float cellLongitude = ((column + 0.5) / columns - 0.5) * 2.0 * M_PI_F;
    float3 cell = float3(cos(rowLatitude) * sin(cellLongitude), sin(rowLatitude), cos(rowLatitude) * cos(cellLongitude));
    float distanceToCell = length(q - cell);

    // Dots breathe individually and with the voice level.
    float jitter = crenel::hash(float2(row, column));
    float pulse = 0.5 + 0.5 * sin(time * 2.2 + jitter * 6.283);
    float dotRadius = (0.55 + 0.25 * pulse * level + level * 0.35) * (M_PI_F / rows) * 0.42;
    float dotMask = smoothstep(dotRadius, dotRadius * 0.55, distanceToCell);

    // Front-facing dots are brighter; the rim fades out.
    float facing = smoothstep(0.0, 0.6, z);
    half3 tint = mix(top.rgb, bottom.rgb, half(smoothstep(-0.55, 0.65, -uv.y)));
    half3 glow = haloColor * half(halo * 0.6);
    half alpha = half(dotMask * (0.25 + 0.75 * facing));
    return half4(tint * alpha + glow, max(alpha, half(halo * 0.6)));
}

/// A living ambient light: soft noise-driven colour pools drifting under content. Used
/// behind hero cards so surfaces feel lit, not flat.
[[ stitchable ]] half4 crenelAura(float2 position, half4 color, float2 size, float time,
                                  half4 tint, float intensity) {
    float2 uv = position / max(size.x, size.y);
    float n = crenel::fbm(uv * 2.4 + float2(time * 0.05, -time * 0.035));
    float m = crenel::fbm(uv * 3.1 - float2(time * 0.03, time * 0.045) + 7.1);
    float2 focus = float2(0.18 + 0.08 * sin(time * 0.2), 0.0 + 0.05 * cos(time * 0.17));
    float falloff = exp(-length((position / size) - focus) * 2.2);
    float value = (n * 0.6 + m * 0.4) * falloff * intensity;
    return half4(tint.rgb * half(value), half(value));
}

/// A highlight band sweeping across text or a glyph, keeping its alpha. Marks work in
/// progress (transcribing, summarizing) without a spinner.
[[ stitchable ]] half4 crenelShimmer(float2 position, half4 color, float2 size, float time,
                                     float strength) {
    float band = fract(time * 0.45) * (size.x + 160.0) - 80.0;
    float d = abs(position.x - band - position.y * 0.35);
    float highlight = smoothstep(46.0, 0.0, d) * strength;
    half3 lifted = mix(color.rgb, half3(color.a), half(highlight));
    return half4(lifted, color.a);
}

/// Edge glow tracing the inside of the notch while it listens or records.
[[ stitchable ]] half4 crenelEdgeGlow(float2 position, half4 color, float2 size, float time,
                                      half4 tint, float level) {
    float2 d = min(position, size - position);
    float edge = min(d.x, d.y * 1.6);
    float wave = 0.5 + 0.5 * sin(position.x * 0.035 - time * 3.0);
    float glow = exp(-edge / (6.0 + level * 10.0)) * (0.35 + 0.65 * wave) * (0.4 + level);
    return half4(tint.rgb * half(glow), half(glow) * tint.a);
}

// MARK: Notch light (docs/design/crenel-next.html, "etch")

namespace crenel {
    float roundedBox(float2 p, float2 b, float r) {
        float2 d = abs(p) - b + r;
        return min(max(d.x, d.y), 0.0) + length(max(d, 0.0)) - r;
    }

    /// Light over black: premultiplied, so it adds to whatever it covers.
    half4 light(float3 ink, float f) {
        float3 c = clamp(ink * f + float3(0.35) * f * f, 0.0, 1.0);
        return half4(half3(c), half(max(c.r, max(c.g, c.b))));
    }
}

/// One stepped scan front passing over a surface that just opened. `phase` runs 0…1.
[[ stitchable ]] half4 crenelNotchScan(float2 position, half4 color, float2 size, float phase,
                                       float reversed, half4 tint) {
    float2 uv = position / size;
    float width = 496.0;
    float height = size.y * width / size.x;
    float a = abs((uv.x - 0.5) * width);
    float p = reversed > 0.5 ? 1.0 - phase : phase;
    float stepY = 14.0 * smoothstep(0.0, 24.0, a) + 12.0 * smoothstep(35.0, 60.0, a) + 17.0 * smoothstep(73.0, 108.0, a);
    float front = (uv.y - p * 1.45 + 0.18) * height + stepY;
    float tooth = abs(fract((front + 2.0 * sin(a * 0.052)) * 0.19) - 0.5);
    float f = (0.13 + 0.23 * exp(-tooth * tooth * 50.0)) * exp(-abs(front) * 0.045) + 0.39 * exp(-abs(front) * 0.55);
    f *= sin(M_PI_F * p) * (0.38 + 0.62 * exp(-a * 0.01));
    return crenel::light(float3(tint.rgb), max(f, 0.0));
}

/// Six fluted light guides cut into the camera's own rounded step: the setup hero.
/// At `phase` 1 it is a still picture, so nothing has to keep drawing it.
[[ stitchable ]] half4 crenelNotchHero(float2 position, half4 color, float2 size, float phase, half4 tint) {
    float2 q = (position / size - 0.5) * float2(496.0, 172.0);
    float a = abs(q.x);
    float e = phase * phase * (3.0 - 2.0 * phase);
    float z = a + sin(q.y * 0.046 - 7.0 * phase) * 4.0 * (1.0 - e);
    float g = 0.0;
    for (int i = 0; i < 3; i++) {
        float off = abs(q.y - 8.0);
        float dx = z - (float(i) + 0.5) * (18.0 + 0.0017 * off * off);
        float lens = exp(-0.013 * dx * dx);
        g += lens * (0.5 + 0.5 * cos(dx * 2.1 + q.y * 0.04)) * 0.3 + lens * 0.22;
    }
    float x = z - 3.0 * g;
    float y = q.y - 8.0 - 12.0 * (1.0 - e);
    float d = crenel::roundedBox(float2(x, y + 98.0), float2(55.0, 120.0), 25.0);
    d -= 12.0 * exp(-x * x * 0.00086);
    float ref = d - 5.0 * g + sin(d * 0.12 - 9.0 * phase) * 4.0 * (1.0 - e);
    float tooth = abs(fract(ref / 5.4 - 0.35 * phase) - 0.5) * 5.4;
    float seam = exp(-tooth * tooth * 4.0);
    float bright = exp(-abs(ref - 185.0 * phase + 32.0) * 0.07);
    float edge = exp(-abs(d) * 0.016);
    float falloff = (1.0 - smoothstep(120.0, 247.0, a)) * (1.0 - smoothstep(49.0, 86.0, abs(q.y)));
    float silk = 0.5 + 0.5 * cos(0.051 * ref + 0.014 * a);
    float f = falloff * (edge * (0.064 + seam * (0.18 + silk * 0.32) + 0.13 * silk)
                         + bright * (0.36 + seam * 0.8) + g * max(0.0, -q.y * 0.016 + 0.18));
    float hollow = smoothstep(34.0, 80.0, length(q * float2(0.86, 1.25)));
    f = f * (0.065 + 0.83 * hollow) + 0.025 * exp(-dot(q, q) * 0.00038);
    return crenel::light(float3(tint.rgb), max(f, 0.0));
}
