// The glass, the sensor and the housing of a small wide camera.
cbuffer C : register(b0) {
    float aspect, bend; float2 shift;
    float cosR, sinR, zoom, skew;
    float2 maskAt; float maskR, maskOn;
    float fringe, soft, glow, cold;
    float grain, seed, exposure, adapt;
    float2 px; float broken, fade;
    float wide, clean; float2 unused;
    float4 face[6];      // middle, half a side, how strong; on the finished picture, in half screen heights
};
Texture2D Frame : register(t0);
Texture2D Light : register(t1);
Texture2D Glow : register(t2);
SamplerState S : register(s0);
static const float3 LUMA = float3(0.2126, 0.7152, 0.0722);

struct V { float4 pos : SV_Position; float2 uv : TEXCOORD; };
V vs(uint i : SV_VertexID) {
    V o; o.uv = float2((i << 1) & 2, i & 2);
    o.pos = float4(o.uv * float2(2, -2) + float2(-1, 1), 0, 1);
    return o;
}
float rnd(float2 p) { float3 q = frac(p.xyx * 0.1031); q += dot(q, q.yzx + 33.33); return frac((q.x + q.y) * q.z); }
float3 lin(float3 c) { return c * c * (0.8 + 0.2 * c); }

// Takes the crosshair out of the middle of the game's picture, before everything else. A mark of it is a thin line or dot that
// is lighter than what lies on both sides of it (it may be see-through), has no colour of its own, and has a twin on the other
// side of the middle. What lies beside the mark is drawn over it. A red dot sight and dark iron sights stay.
float top(float3 c) { return max(c.r, max(c.g, c.b)); }
float ridge(float2 uv) {
    float3 c = Frame.SampleLevel(S, uv, 0).rgb;
    float best = 0;
    [unroll] for (int i = 0; i < 4; i++) {
        float2 d = float2(cos(i * 0.7854) / aspect, sin(i * 0.7854)) * 0.0076;     // of the height: 11 pixels at 1440
        float3 a = Frame.SampleLevel(S, uv + d, 0).rgb, b = Frame.SampleLevel(S, uv - d, 0).rgb;
        float3 e = c - (a + b) * 0.5;
        float r = top(c) - max(top(a), top(b));
        best = max(best, r * (1 - smoothstep(0.35, 0.6, (top(e) - min(e.r, min(e.g, e.b))) / max(top(e), 0.02))));
    }
    return best;
}
float mark(float2 uv) {
    float m = ridge(uv);
    [branch] if (m > 0.05) {
        float2 q = abs(uv - 0.5) * float2(aspect, 1);
        m = min(m, ridge(float2(1 - uv.x, uv.y)));
        [branch] if (m > 0.05 && min(q.x, q.y) > 0.006) m = min(m, ridge(float2(uv.x, 1 - uv.y)));   // off its lines also above and below
    }
    return m;
}
float4 wipe(V i) : SV_Target {
    // The rectangle covers the whole picture; the scissor keeps it to the middle.
    float2 uv = i.uv;
    float3 c = Frame.SampleLevel(S, uv, 0).rgb;
    float away = length((uv * 2 - 1) * float2(aspect, 1));
    float best = mark(uv);
    int n;
    [loop] for (n = 0; n < 16; n++) {      // its dark outline goes too
        float2 d = float2(cos(n * 0.7854) / aspect, sin(n * 0.7854)) * (n < 8 ? 0.0012 : 0.0025);
        best = max(best, mark(uv + d));
    }
    float amount = smoothstep(0.06, 0.11, best) * smoothstep(0.17, 0.15, away) * clean;
    [branch] if (amount > 0) {
        float3 l[16], r[16], m = 0;
        [unroll] for (n = 0; n < 16; n++) {
            float2 d = float2(cos(n * 0.3927 + 0.1) / aspect, sin(n * 0.3927 + 0.1)) * (n < 8 ? 0.0078 : 0.0100);
            l[n] = Frame.SampleLevel(S, uv + d, 0).rgb; r[n] = Frame.SampleLevel(S, uv - d, 0).rgb;
            m += (l[n] + r[n]) / 32;
        }
        [unroll] for (int k = 0; k < 3; k++) {             // the middle of them all, then the pairs that agree best
            float3 sum = 0; float w = 0;
            [unroll] for (n = 0; n < 16; n++) {
                float g = 1 / (0.01 + 6 * dot(l[n] - m, l[n] - m)), h = 1 / (0.01 + 6 * dot(r[n] - m, r[n] - m));
                sum += l[n] * g + r[n] * h; w += g + h;
            }
            m = sum / w;
        }
        float3 sum = 0; float w = 0;
        [unroll] for (n = 0; n < 16; n++) {
            float3 e = (l[n] + r[n]) * 0.5;
            float g = 1 / ((0.004 + dot(l[n] - r[n], l[n] - r[n])) * (0.02 + dot(e - m, e - m)));
            sum += e * g; w += g;
        }
        c = lerp(c, sum / w, amount);
    }
    return float4(c, 1);
}

// Average light, in one pixel; blended over the old one with ADAPT, so the exposure lags like a real one.
float4 light(V i) : SV_Target {
    float sum = 0, n = 0;
    [loop] for (int y = 0; y < 9; y++) [loop] for (int x = 0; x < 16; x++) {
        float2 p = (float2(x, y) + 0.5) / float2(16, 9);
        float w = 1.2 - length(p - 0.5);
        sum += w * log2(dot(lin(Frame.SampleLevel(S, p, 0).rgb), LUMA) + 0.003); n += w;
    }
    return float4(exp2(sum / n).xxx, adapt);
}
// Bright parts at an eighth of the size, for the bloom.
float4 bright(V i) : SV_Target {
    float3 c = 0;
    [loop] for (int y = 0; y < 4; y++) [loop] for (int x = 0; x < 4; x++)
        c += lin(Frame.SampleLevel(S, i.uv + (float2(x, y) - 1.5) * 2 * px, 0).rgb);
    c /= 16;
    return float4(c * smoothstep(0.55, 1.0, dot(c, LUMA)), 1);
}

// From a place on the sensor (half screen heights from the middle) to the game's flat picture: equal angles, as a fisheye.
float2 through(float2 p) {
    // WIDE is where the side of the game's picture lands, as a part of half the screen's width: less shows more.
    float r = max(length(p) / aspect, 1e-4);
    p *= bend > 0.02 ? tan(min(r * bend / wide, 1.45)) / (tan(bend) * r) : 1 / wide;
    p = float2(p.x * cosR - p.y * sinR, p.x * sinR + p.y * cosR) * zoom + shift;
    p.x += skew * p.y;
    float2 u = p / float2(aspect, 1) * 0.5 + 0.5;
    return 1 - abs(1 - abs(u));                       // past the side, under the dark edge: mirrored
}

float4 record(V i) : SV_Target {
    float2 p = (i.uv * 2 - 1) * float2(aspect, 1);
    if (broken > 0.01) {   // blocks slip sideways after a hit
        float row = floor(i.uv.y * 34), n = rnd(float2(row, floor(seed * 25)));
        p.x += n > 1 - 0.45 * broken ? (rnd(float2(row, seed + 3)) - 0.5) * 0.5 * broken : 0;
    }
    float d = length(p) / aspect, edge = saturate(d);         // 1 at the left and right edge
    float2 dir = p / max(length(p), 1e-4);

    // Colours split and the picture softens towards the edge: one set of samples does both.
    const int N = 14;
    float turn = rnd(i.pos.xy + seed * 61) * 6.2832;
    float split = fringe * (0.0015 + 0.017 * edge * edge), blur = soft * (0.0004 + 0.013 * edge * edge * edge);
    float3 c = 0, wsum = 0;
    [loop] for (int k = 0; k < N; k++) {
        float t = (k + 0.5) / N * 2 - 1, a = turn + k * 2.39996;
        float2 q = p * (1 + t * split) + float2(cos(a), sin(a)) * sqrt((k + 0.5) / N) * blur;
        float3 w = saturate(1 - abs(t - float3(-0.62, 0, 0.62)) * float3(1.5, 1.7, 1.5));
        c += Frame.SampleLevel(S, through(q), 0).rgb * w; wsum += w;
    }
    c /= wsum;
    float2 u = through(p), e = px * 1.3;
    float3 near4 = (Frame.SampleLevel(S, u + float2(e.x, 0), 0).rgb + Frame.SampleLevel(S, u - float2(e.x, 0), 0).rgb
                   + Frame.SampleLevel(S, u + float2(0, e.y), 0).rgb + Frame.SampleLevel(S, u - float2(0, e.y), 0).rgb) * 0.25;
    float3 mid = Frame.SampleLevel(S, u, 0).rgb;
    c = max(0, c + clamp(mid - near4, -0.10, 0.10) * 1.5 * fade * (1 - edge * edge));

    float3 x = lin(c), g = 0;
    [loop] for (int j = 0; j < 16; j++) {
        float a = turn + j * 2.39996, r = (j + 0.5) / 16;
        g += Glow.SampleLevel(S, u + float2(cos(a) / aspect, sin(a)) * r * 0.055, 0).rgb * (1.25 - r);
    }
    x += g / 28 * glow * float3(0.85, 1.0, 1.25);

    // A small sensor: lifts the shade, burns out the sky, little colour, cold white balance.
    float gain = clamp(0.125 / max(Light.SampleLevel(S, float2(0.5, 0.5), 0).r, 0.004), 0.55, 2.4);
    float3 s = x * lerp(1, gain, exposure);
    float l = dot(s, LUMA);
    s = lerp(s, l.xxx, 0.48 * cold) * lerp(float3(1, 1, 1), float3(0.90, 1.0, 1.13), cold);
    s = saturate((1 - exp(-s * 1.75)) * 1.22);
    s = sqrt(s);
    s = lerp(s, s * s * (3 - 2 * s), 0.38);
    float3 o = lerp(sqrt(saturate(x)), s, fade);

    // Frames on faces, as the camera draws them: straight, whatever the glass does.
    [loop] for (int h = 0; h < 6; h++) {
        [branch] if (face[h].w > 0) {
            float2 q = abs(p - face[h].xy);
            float side = abs(max(q.x, q.y) - face[h].z), t = 2 * px.y;
            o = lerp(o, 0, (1 - smoothstep(1.2 * t, 2.6 * t, side)) * 0.35 * face[h].w);
            o = lerp(o, float3(1, 1, 1), (1 - smoothstep(0.7 * t, 1.5 * t, side)) * 0.92 * face[h].w);
        }
    }

    // Noise is strongest in the dark and has a little colour.
    float2 cell = floor(i.pos.xy / 1.6);
    float3 n = float3(rnd(cell + seed * 917), rnd(cell + seed * 733 + 41), rnd(cell + seed * 577 + 97)) - 0.5;
    o += lerp(n.ggg, n, 0.35) * grain * (0.10 - 0.075 * saturate(dot(o, LUMA)));

    // The housing: red gets furthest behind its edge, which gives the warm rim.
    float m = length(p - maskAt) / aspect;
    float3 rim = maskR + float3(0.020, 0.008, 0.0) * fringe;
    float3 open = 1 - smoothstep(rim - 0.075, rim + 0.012, m.xxx);
    open *= 1 - 0.30 * saturate(m * m * m * m);
    o *= lerp(1, open * lerp(1, float3(1.12, 1.0, 0.92), smoothstep(maskR - 0.12, maskR, m)), maskOn);
    return float4(saturate(o), 1);
}
