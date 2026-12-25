#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// The setup's picture (artifacts/ux-audit/prototip-son.html). The lines of the welcome
// animation wrap whatever stands on the stage; what stands there is reeded glass, lit from
// its foot. Words are the same light: the layer holds them, one colour channel per ink.
//
// The layer is the stage at full size (496 × 212) and under it two quarter-size copies,
// softened: they are the glow of the words and the swell of the lines around them.

namespace {
    constant float2 stageSize = float2(496.0, 212.0);
    constant float3 teal = float3(0.078, 0.94, 0.83);
    constant float3 amber = float3(1.0, 0.64, 0.26);
    constant float pi = 3.14159265;

    float sat(float x) { return clamp(x, 0.0, 1.0); }
    float sq(float x) { return x * x; }
    float ease(float x) { x = sat(x); return x * x * (3.0 - 2.0 * x); }
    /// Like `smoothstep`, also from a larger to a smaller edge.
    float ramp(float a, float b, float x) { return ease((x - a) / (b - a)); }
    float bump(float d, float w) { return exp(-d * d / (w * w)); }
    float inside(float d) { return 1.0 - ramp(-0.3, 0.3, d); }

    float box(float2 p, float2 b, float r) {
        float2 d = abs(p) - b + r;
        return min(max(d.x, d.y), 0.0) + length(max(d, 0.0)) - r;
    }

    float melt(float a, float b, float r) {
        if (r < 0.01) return min(a, b);
        float h = sat(0.5 + 0.5 * (b - a) / r);
        return mix(b, a, h) - r * h * (1.0 - h);
    }

    float3 tone(float f, float a) { return mix(teal, amber, a) * f + float3(0.35) * f * f; }

    float3 lit(float b, float a) {
        return mix(teal, amber, a) * b + mix(float3(0.72, 0.42, 0.45), float3(0.30, 0.55, 0.75), a) * max(b - 0.52, 0.0) * 1.25;
    }

    /// The gradient of the mark's cells.
    float3 skin(float2 g, float am) {
        float r = sat(length(g));
        float3 a = mix(float3(0.741, 1.0, 0.961), float3(1.0, 0.93, 0.82), am);
        float3 b = mix(float3(0.078, 0.941, 0.831), float3(1.0, 0.706, 0.361), am);
        float3 c = mix(float3(0.031, 0.467, 0.431), float3(0.62, 0.36, 0.13), am);
        return r < 0.49 ? mix(a, b, r / 0.49) : mix(b, c, (r - 0.49) / 0.51);
    }

    float wobble(float2 p, float s) {
        return sin(p.x * 0.021 + s * 0.7 + sin(p.y * 0.03 - s * 0.4) * 1.3) * 0.5 + sin(p.y * 0.037 - s * 0.5 + p.x * 0.011) * 0.5;
    }

    /// The two sides of a call take turns. `mine` is 1 for the microphone.
    float voice(float s, float mine) {
        if (s < 0.0) return 0.0;
        float turn = sat(0.5 + 1.3 * sin(s * 1.5 + (mine > 0.5 ? 0.6 : 3.7)));
        return ramp(0.0, 0.28, s) * turn
            * (0.35 + 0.65 * abs(sin(s * (mine > 0.5 ? 7.3 : 6.1)) * cos(s * (mine > 0.5 ? 2.6 : 3.4))));
    }

    /// A bundle of fine threads; `x` runs across it from -1 to 1.
    float threads(float x, float n, float s) {
        float l = 0.5 + 0.5 * cos(x * n * pi * 2.0 + s);
        return 0.16 + 0.30 * l + 0.95 * pow(l, 7.0);
    }

    float3 solid(float2 q, float4 r, float l, float am) {
        float2 p = q - r.xy;
        float2 g = (p - float2(-3.0, -5.0) * float2(1.0, r.w / 9.75)) / float2(16.0 * r.z / 9.75, 16.0 * r.w / 9.75);
        float3 s = mix(skin(g, am), float3(1.0), 0.63 * (1.0 - ramp(0.5, 0.9, p.y + r.w)));
        return s * l + mix(teal, amber, am) * l * 0.72 * (1.0 - l);
    }

    struct Stage {
        SwiftUI::Layer words;
        float3x3 unmix;
        device const packed_float4 *v;
        float t, tn, to, w, k, wd0, wd1, wm, sol, goo;
        int s0, s1;
        float4 u0, u1;

        /// Middle and half size of a piece.
        float4 G(int i) const { return float4(v[5 + i]); }
        /// Its light, amber, presence and corner.
        float4 M(int i) const { return float4(v[13 + i]); }
        /// A cell of the mark: middle and light.
        float4 P(int i) const { return float4(v[21 + i]); }

        /// Ink of the words: white, amber, quiet.
        float3 ink(float2 p) const {
            float3 c = unmix * float3(words.sample(p).rgb);
            return max(float3(c.g, c.b, c.r), 0.0);
        }
        float3 ink(float2 q, int copy) const {
            return ink(float2(copy == 0 ? 0.0 : 132.0, 216.0) + clamp(q, float2(2.0), stageSize - 2.0) * 0.25);
        }

        /// What moves between the pieces: strength, amber.
        float2 flow(int s, float2 q, float T, float4 u) const {
            float z = 0.0, am = 0.0, x = q.x, y = q.y, dy = y - 106.0;
            if (s == 0) { // the day runs into its meetings
                if (x > 143.0 && x < 262.0) {
                    float e = ease((x - 146.0) / 104.0);
                    for (int i = 0; i < 3; i++) {
                        float fi = float(i), y0 = 106.0 + (fi - 1.0) * 15.0;
                        float yy = mix(y0, 68.0 + 38.0 * fi, e) + sin(x * 0.045 - T * 1.7 + fi * 2.0) * 3.0 * e * (1.0 - e) * 4.0;
                        float n = (y - yy) / mix(6.0, 11.0, e);
                        float run = mix(1.0, sat(((T - 0.25 - fi * 0.22) * 620.0 - (x - 146.0)) / 40.0), u.x);
                        float pulse = 0.5 + 0.5 * sin(x * 0.05 - T * 7.0 * u.y - fi * 2.0);
                        float f = ramp(1.12, 0.55, abs(n)) * threads(n, 2.5, 0.0) * run * mix(0.16, 0.30 + 0.62 * pulse, u.x)
                            * ramp(143.0, 156.0, x) * mix(ramp(238.0, 176.0, x), ramp(262.0, 250.0, x), u.x);
                        if (f > z) { z = f; am = i == 0 ? u.x * u.z : 0.0; }
                    }
                }
            } else if (s == 2) { // both voices
                for (int j = 0; j < 2; j++) {
                    float mine = float(1 - j), level = j == 0 ? u.x : u.y, d = j == 0 ? x - 99.0 : 397.0 - x;
                    if (d < 0.0 || level < 0.01) continue;
                    float a = voice(T - d / 300.0, mine) * level;
                    float A = (17.0 + 78.0 * a) * sat(0.28 + d / 52.0) * sat(1.12 - d / 310.0) * sat(0.45 + d / 60.0);
                    float n = (dy + sin(d * 0.062 - T * 6.0) * 5.0 * a) / max(A, 2.0);
                    float f = (1.0 - n * n) * step(abs(n), 1.0) * (0.22 + 0.86 * a) * sat(1.2 - d / 330.0)
                        * threads(n, A / 11.0 + 1.2, sin(d * 0.03 - T * 3.0) * 0.9) * ramp(0.0, 16.0, d);
                    if (f > z) { z = f; am = 1.0 - mine; }
                }
            } else if (s == 3) { // loose talk settles into lines
                if (x < 256.0) {
                    float kk = ease((x - 60.0) / 150.0), n1 = wobble(q * 1.7, T * 1.6);
                    float n2 = wobble(float2(y * 2.1 + 90.0, x * 1.5), T * 1.3), A = mix(88.0, 25.0, kk);
                    float n = (y - mix(106.0, 81.0, kk) + (n1 * 26.0 + n2 * 12.0) * (1.0 - kk)) / A;
                    float e = 0.5 + 0.5 * sin(x * 0.035 - T * 4.2 + n1 * 1.6), many = mix(6.5, 2.5, kk);
                    float across = n + n2 * 0.12 * (1.0 - kk);
                    z = (1.0 - n * n) * step(abs(n), 1.0) * mix(0.22 + 0.62 * sat(0.5 + n1 * 0.9), 0.42 + 0.5 * e, kk)
                        * threads(across, many, 0.0) * ramp(6.0, 70.0, x) * ramp(256.0, 206.0, x);
                    am = step(0.5, fract(floor(across * many + 0.5) * 0.5)) * ramp(0.80, 0.40, kk);
                }
            } else if (s == 5) { // the voice leaves the key and becomes a line
                float level = u.x, d = x - 112.0;
                if (d > 0.0 && x < 282.0) {
                    float e = sat(d / 170.0), a = (0.3 + 0.7 * abs(sin((T - d / 330.0) * 6.3) * cos((T - d / 330.0) * 2.7))) * level;
                    float A = mix(14.0 + 72.0 * a, 13.0, ease(e)) * mix(0.42, 1.0, ease(d / 46.0));
                    float n = (dy + sin(d * 0.05 - T * 7.0) * 6.0 * a * (1.0 - e)) / A;
                    z = (1.0 - n * n) * step(abs(n), 1.0) * (0.30 + 0.75 * a) * level * threads(n, A / 11.0 + 1.2, 0.0)
                        * ramp(284.0, 262.0, x) * ramp(0.0, 12.0, d);
                    am = 1.0;
                    float idle = (1.0 - level) * 0.30 * bump(dy, 22.0) * (0.5 + 0.5 * sin(d * 0.06 - T * 4.0)) * sat((6.5 - T) * 0.5)
                        * threads(dy / 22.0, 2.0, 0.0) * ramp(280.0, 200.0, x);
                    if (idle > z) { z = idle; am = 0.0; }
                }
            } else if (s == 6) { // the account flows through its switch
                float on = u.x, xs = 234.0, wave = 0.5 + 0.5 * sin(x * 0.055 - T * 6.5), a = u.z;
                if (x < xs + 2.0 && x > a) {
                    float jam = (1.0 - on) * ease((x - 167.0) / 60.0), n = dy / mix(12.0, 26.0, jam);
                    z = (1.0 - n * n) * step(abs(n), 1.0) * mix(0.35 + 0.5 * wave, 0.7, jam) * threads(n, 2.5, 0.0) * ramp(a, a + 8.0, x);
                }
                if (x > 321.0 && x < 408.0) {
                    float r = on * sat(((u.y - 1.9) * 420.0 - (x - 323.0)) / 30.0), n = dy / mix(26.0, 13.0, ease((x - 323.0) / 70.0));
                    float f = (1.0 - n * n) * step(abs(n), 1.0) * (r * (0.42 + 0.5 * wave) + (1.0 - r) * 0.10) * threads(n, 2.5, 0.0)
                        * ramp(321.0, 333.0, x) * ramp(408.0, 398.0, x);
                    if (f > z) { z = f; am = step(0.5, r); }
                }
            }
            return float2(z, am);
        }

        float piece(int i, float2 q) const {
            float4 r = G(i), m = M(i);
            float h = min(r.z, r.w);
            return box(q - r.xy, r.zw, min(m.w, h)) + (1.0 - m.z) * h * 1.15
                + wobble(q * 2.4 + float(i) * 37.0, t * 1.5) * 0.034 * h * (1.0 - sol);
        }

        /// How far the nearest piece is; the lines are drawn at equal distances from it.
        float nearest(float2 q) const {
            float d = 400.0;
            for (int i = 0; i < 8; i++) {
                float4 r = G(i), m = M(i);
                if (m.z < 0.004) continue;
                d = melt(d, box(q - r.xy, r.zw, min(m.w + 1.0, min(r.z, r.w))) + (1.0 - m.z) * 90.0, 34.0);
            }
            float fan = mix(wd0, wd1, k);
            if (fan > 0.004) d = melt(d, length(q - float2(248.0, 106.0)) - 90.0 + (1.0 - fan) * 110.0, 20.0);
            if (wm > 0.004) d = melt(d, box(q - float2(431.0, 106.0), float2(28.0, 18.0), 14.0) + (1.0 - wm) * 90.0, 20.0);
            return d;
        }

        /// What a finished task, a held key or a waking mark sends through the lines.
        float2 rings(int s, float2 q, float T, float4 u) const {
            float z = 0.0, a = 0.0;
            if (s == 4) {
                for (int i = 0; i < 3; i++) {
                    float t0 = T - 0.7 - float(i) * 1.05;
                    if (t0 <= 0.0) continue;
                    float r = length(q - float2(172.0, 66.0 + 40.0 * float(i)));
                    float f = bump(r - t0 * 330.0, 26.0) * sat(1.25 - r / 440.0) * sat(1.9 - t0);
                    if (f > z) { z = f; a = ramp(0.45, 0.85, f) * 0.8; }
                }
            } else if (s == 5) {
                float r = length(q - float2(80.0, 106.0));
                z = bump(max(0.0, r - 48.0), 34.0) * (0.25 + 0.75 * (0.5 + 0.5 * sin(r * 0.09 - T * mix(3.0, 7.0, u.x)))) * (0.30 + 0.6 * u.x);
                a = u.x;
            } else if (s == 0) {
                float r = length(q - float2(104.0, 106.0));
                z = bump(max(0.0, r - 52.0), 40.0) * (0.3 + 0.7 * (0.5 + 0.5 * sin(r * 0.09 - T * 3.2))) * mix(0.18, 0.42, u.x);
            } else if (s == 1) {
                float r = length(q - float2(248.0, 106.0)), wave = 0.5 + 0.5 * sin(r * 0.062 - T * 3.4);
                z = bump(max(0.0, r - 96.0), 80.0) * wave * wave * 0.55;
            } else if (s == 6) {
                float r = length(q - float2(431.0, 106.0));
                z = u.x * sat((u.y - 2.3) * 2.0) * bump(max(0.0, r - 34.0), 32.0) * (0.3 + 0.7 * (0.5 + 0.5 * sin(r * 0.1 - T * 6.0)));
            }
            return float2(z, a);
        }

        /// The lines: at `w` 0 the welcome animation's last frame, at 1 around the pieces.
        float2 lines(float2 q) const {
            float2 c = q - float2(248.0, 102.0);
            float a = abs(c.x), g = 0.0, z = a + sin(c.y * 0.046 - t * 1.5) * 1.2 * w;
            for (int i = 0; i < 3; i++) {
                float dx = z - (float(i) + 0.5) * (18.0 + 0.0017 * sq(c.y - 8.0)), l = exp(-0.013 * dx * dx);
                g += l * (0.5 + 0.5 * cos(dx * 2.1 + c.y * 0.04)) * 0.3 + l * 0.22;
            }
            float x = a - 3.0 * g, d = box(float2(x, c.y + 90.0), float2(55.0, 120.0), 25.0) - 12.0 * exp(-x * x * 0.00086), open = 1.0;
            if (w > 0.001) {
                float n = nearest(q);
                d = mix(d, n + 3.0, w);
                open = mix(1.0, ramp(1.0, 11.0, n), w);
            }
            float swell = w > 0.001 ? sat(dot(ink(q, 1), float3(1.6))) : 0.0;
            float ref = d - 5.0 * g * (1.0 - w) + w * 7.0 * swell + (sin(d * 0.12 - t * 2.1) * 1.3 + wobble(q, t * 1.1) * 5.0) * w;
            float tooth = abs(fract(ref / 5.4 - 0.35) - 0.5) * 5.4, seam = exp(-tooth * tooth * 4.0);
            float silk = 0.5 + 0.5 * cos(0.051 * ref + 0.014 * a - t * 0.9 * w);
            // The lines of a note need calm around them.
            float quiet = ((s1 == 3 ? k : 0.0) + (s0 == 3 ? 1.0 - k : 0.0)) * ramp(190.0, 236.0, q.x) * w;
            float2 r = mix(rings(s0, q, to, u0), rings(s1, q, tn, u1), k) * w;
            float drift = 0.5 + 0.5 * wobble(q * float2(0.8, 1.1) + 20.0, t * 0.8);
            float bright = exp(-abs(ref - 153.0) * 0.07) * (1.0 - w), edge = exp(-abs(d) * mix(0.016, 0.017, w));
            float fall = mix((1.0 - ramp(120.0, 247.0, a)) * (1.0 - ramp(49.0, 86.0, abs(c.y))),
                             ramp(0.0, 64.0, q.x) * ramp(496.0, 432.0, q.x) * ramp(2.0, 34.0, q.y) * ramp(212.0, 176.0, q.y), w);
            float f = edge * mix(1.0, 0.45 + 0.9 * drift * drift, w) * (0.064 + seam * (0.18 + silk * 0.32) + 0.13 * silk)
                + bright * (0.36 + seam * 0.8) + r.x * (0.05 + seam * 0.85)
                + g * max(0.0, -c.y * 0.016 + mix(0.18, -0.22, w)) * mix(1.0, 0.80, w) * (1.0 - 0.75 * quiet) * (1.0 - 0.55 * edge * w);
            f *= fall * open * mix(0.065 + 0.83 * ramp(34.0, 80.0, length(c * float2(0.86, 1.25))), 1.0, w);
            return float2(f + 0.025 * exp(-dot(c, c) * 0.00038) * (1.0 - w), r.y * sat(r.x * 3.0));
        }

        /// Everything behind the glass.
        float3 air(float2 q) const {
            float2 l = lines(q), f = float2(0.0);
            if (w > 0.01) {
                if (k < 0.999) {
                    f = flow(s0, q, to, u0);
                    f.x *= pow(1.0 - k, 5.0);
                }
                float2 g = flow(s1, q, tn, u1);
                g.x *= k * w;
                if (g.x > f.x) f = g;
            }
            return tone(l.x * (1.0 - sat(f.x * 1.3)), l.y) + lit(f.x * 0.86, f.y);
        }

        float3 glass(float2 q, float4 r, float level, float am, float d) const {
            float2 p = q - r.xy;
            float n = max(-d, 0.0), ny = clamp(p.y / r.w, -1.0, 1.0), up = r.w - p.y, bow = sqrt(1.0 - 0.42 * ny * ny);
            float reeds = max(3.0, floor(r.z * 2.0 / 5.8 + 0.5));
            float a = (p.x * mix(1.0, 1.0 / bow, min(1.0, 1.2 * r.w / r.z) * min(1.0, r.w / r.z)) + sin(p.y * 0.07 + t * 1.1) * 1.6)
                / (r.z * 2.0) * reeds * pi * 2.0;
            float dome = 0.5 + 0.5 * cos(a), low = ramp(-0.5, 1.0, ny), depth = ramp(0.0, 7.0, n);
            float3 back = air(q + float2(sin(a) * 1.8, -dome * 1.2) * depth) * (0.25 + 0.45 * dome) * depth;
            float wave = 0.8 + 0.2 * sin(p.x * 0.07 - t * 1.9 + p.y * 0.05);
            float climb = level * wave * ((0.09 + 0.40 * dome * dome) * exp(-up * 0.013 * min(1.0, 34.0 / r.w) * 2.0)
                                          + 0.62 * low * exp(-n * 0.21) + 0.16 * low * exp(-n * 0.07));
            float3 c = lit(0.018 + 0.035 * dome * depth + climb, am * ramp(0.0, 0.25, level)) + back;
            return c + lit(exp(-n * 0.55) * (0.07 + level * (0.10 + 0.42 * low + 0.10 * ramp(-0.4, -1.0, ny))), am * level);
        }

        /// The countdown: a ring of fine rays, their length runs round it as a wave.
        float3 rays(float2 q, float p) const {
            float2 e = q - float2(248.0, 106.0);
            float r = length(e), f = (atan2(e.x, -e.y) * 180.0 / pi + 120.0) / 240.0;
            if (f < 0.0 || f > 1.0 || r < 48.0 || r > 112.0) return float3(0.0);
            float an = f * 240.0, L = 27.0 + 7.0 * sin(an * 0.075 - t * 2.0) + 4.0 * sin(an * 0.19 + t * 1.3);
            float x = 0.5 + 0.5 * cos(f * 76.0 * pi * 2.0), on = ramp(p + 0.006, p - 0.006, f), head = on * bump(f - p, 0.05);
            float u = (r - 60.0) / L, ends = ramp(0.0, 0.02, f) * ramp(1.0, 0.98, f);
            float ray = pow(x, mix(2.2, 7.0, sat(u))) * ramp(-0.12, 0.12, u) * exp(-sq(max(u - 0.35, 0.0) / 0.38));
            float fog = ramp(-0.2, 0.1, u) * exp(-max(u, 0.0) * 2.4);
            return (lit(ray * (0.52 + 0.30 * exp(-u * 2.0) + 0.45 * head) + fog * 0.16, 1.0) * on + amber * ray * 0.13 * (1.0 - on)) * ends;
        }

        /// The lines a note is written on.
        float3 note(float2 q, float T) const {
            float3 c = float3(0.0);
            for (int i = 0; i < 3; i++) {
                float fi = float(i), x = q.x - 226.0, end = 190.0 * (i == 0 ? 1.0 : i == 1 ? 0.82 : 0.56);
                float run = min(end, (T - 0.35 - fi * 0.12) * 520.0);
                if (run < 2.0 || x < -24.0 || x > run + 20.0) continue;
                float y = 71.0 + 10.0 * fi + sin(q.x * 0.05 - T * 2.6 + fi * 0.8) * (0.7 + 2.6 * exp(-max(x, 0.0) / 70.0));
                float dy = abs(q.y - y), pulse = 0.5 + 0.5 * sin(q.x * 0.045 - T * 3.0 + fi);
                float e = ramp(-22.0, 24.0, x) * ramp(run + 4.0, run - 34.0, x);
                c += (lit(exp(-dy * dy * 1.5) * (0.46 + 0.30 * pulse), 0.0) + teal * 0.10 * exp(-dy * 0.34)) * e;
            }
            return c;
        }

        float3 color(float2 q) const {
            float3 c = air(q), glow = float3(0.0);
            float D[8];
            float near = 400.0;
            for (int i = 0; i < 8; i++) {
                D[i] = M(i).z < 0.004 ? 400.0 : piece(i, q);
                near = min(near, D[i]);
            }
            float bd = 400.0, sum = 0.0, level = 0.0, am = 0.0, share = 0.22 + goo * 0.42;
            float4 br = float4(0.0);
            for (int i = 0; i < 8; i++) {
                float4 r = G(i), m = M(i);
                if (m.z < 0.004) continue;
                float2 p = q - r.xy;
                float d = D[i], o = max(d, 0.0), ld = m.x * m.z;
                float3 hue = mix(teal, amber, m.y);
                glow += hue * ld * mix((0.17 * exp(-o * 0.13) + 0.065 * exp(-o * 0.034)) * (0.5 + 0.5 * sat(p.y / r.w * 0.5 + 0.5)),
                                       0.42 * ld * exp(-o * o / 45.0), sol);
                float2 z = float2(p.x / r.z, (p.y - r.w - 4.0) / 8.0);
                glow += hue * ld * 0.20 * exp(-z.x * z.x * 1.9 - z.y * z.y) * ramp(-2.0, 4.0, d) * (1.0 - sol);
                float weight = exp(-min((d - near) / share, 60.0));
                br += r * weight; level += m.x * weight; am += m.y * weight; sum += weight;
                bd = melt(bd, d, goo);
            }
            float cover = 0.0;
            if (bd < 1.5 && sum > 0.0) {
                br /= sum; level /= sum; am /= sum;
                cover = mix(1.0 - ramp(-0.9, 0.9, bd), inside(bd), sol);
            }
            if (cover > 0.002) {
                float3 g = sol > 0.996 ? float3(0.0) : glass(q, br, level, am, bd);
                if (sol > 0.003) g = mix(g, solid(q, br, max(level, 0.02), am), sol);
                c = (c + glow) * (1.0 - cover) + g * cover;
            } else {
                c += glow;
            }

            if (wd0 * (1.0 - k) > 0.004) c += rays(q, u0.x) * wd0 * (1.0 - k);
            if (wd1 * k > 0.004) c += rays(q, u1.x) * wd1 * k;

            if (wm > 0.004) {
                for (int i = 0; i < 6; i++) {
                    float4 r = float4(P(i).xy, 6.8, 6.8);
                    float d = box(q - r.xy, r.zw, 0.0), l = P(i).z;
                    c += teal * l * l * 0.36 * exp(-sq(max(d, 0.0)) / 40.0) * (1.0 - inside(d)) * wm;
                    c = mix(c, mix(float3(0.10, 0.115, 0.12), solid(q, r, max(l, 0.02), 0.0), ramp(0.0, 0.25, l)), inside(d) * wm);
                }
            }
            float account = (s1 == 6 ? k : 0.0) + (s0 == 6 ? 1.0 - k : 0.0);
            if (account > 0.01) {
                float on = (s1 == 6 ? u1 : u0).w, x = mix(265.5, 290.5, on);
                float d = box(q - float2(278.0, 116.0), float2(23.0, 10.5), 10.5), e = box(q - float2(x, 116.0), float2(7.8), 7.8);
                c = mix(c, float3(0.004, 0.02, 0.018) + teal * 0.10 * exp(-sq(d + 1.0)), inside(d) * account);
                c += amber * on * 0.30 * exp(-max(e, 0.0) * 0.16) * inside(d) * (1.0 - inside(e)) * account;
                c = mix(c, mix(float3(0.52), solid(q, float4(x, 116.0, 7.8, 7.8), 1.0, 1.0), on), inside(e) * account);
            }
            if (s1 == 3 && k * w > 0.01) c += note(q, tn) * k * w;
            if (s0 == 3 && k < 0.99) c += note(q, to) * (1.0 - k);

            // Words are bent by the reeds, lit by the passing wave and crossed by the lines.
            float2 at = q + float2(sin(q.x * 1.083) * 0.20 + sin(q.y * 0.30 + t * 1.3) * 0.35, sin(q.x * 0.048 - t * 1.5) * 1.15);
            float2 safe = clamp(at, float2(0.5), stageSize - 0.5);
            float3 word = (ink(safe + float2(0.28, 0.0)) + ink(safe - float2(0.28, 0.0)) + ink(safe + float2(0.0, 0.28)) + ink(safe - float2(0.0, 0.28))) * 0.25;
            float3 halo = ink(at, 0);
            float wave = 0.5 + 0.5 * sin(q.x * 0.052 - t * 1.9 + q.y * 0.035), reed = 0.5 + 0.5 * cos(q.x * 1.083);
            float shine = 0.56 + 0.30 * wave + 0.14 * reed;
            c += lit(word.x * shine, 0.0) + lit(word.y * shine, 1.0) + teal * word.z * (0.22 + 0.14 * wave);
            c += (teal * halo.x + amber * halo.y) * (0.13 + 0.10 * wave);

            float grain = fract(sin(dot(q * 2.0, float2(12.9898, 78.233))) * 43758.5453) - 0.5;
            return c + grain * 0.007 * step(0.004, c.g);
        }
    };
}

/// One moment of the stage. `values` are written by `SetupStage.Moment`; the three colours are
/// sRGB's own primaries as this display names them, so words keep one channel each and the
/// light keeps its colour on a wide-gamut screen.
[[ stitchable ]] half4 crenelSetupStage(float2 position, SwiftUI::Layer layer, half4 red, half4 green, half4 blue,
                                        device const float *values, int count) {
    if (position.y > stageSize.y || count < 108) return half4(0.0);
    float3 R = float3(red.rgb), G = float3(green.rgb), B = float3(blue.rgb);
    float3 gb = cross(G, B), br = cross(B, R), rg = cross(R, G);
    float whole = dot(R, gb);

    Stage s{layer, transpose(float3x3(gb / whole, br / whole, rg / whole)), (device const packed_float4 *)values};
    s.t = values[0]; s.tn = values[1]; s.to = values[2]; s.w = values[3];
    s.k = values[4]; s.wd0 = values[5]; s.wd1 = values[6]; s.wm = values[7];
    s.sol = values[8]; s.goo = values[9];
    s.s0 = int(values[10]); s.s1 = int(values[11]);
    s.u0 = float4(s.v[3]);
    s.u1 = float4(s.v[4]);

    float3 c = clamp(s.color(position), 0.0, 1.0);
    c = clamp(R * c.r + G * c.g + B * c.b, 0.0, 1.0);
    return half4(half3(c), half(max(c.r, max(c.g, c.b))));
}
