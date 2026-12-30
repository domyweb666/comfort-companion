#include <metal_stdlib>
using namespace metal;

// v2.28 果凍皮 / v2.31 皮 A 清透 (多米 11-07): the body as a lit, see-through jelly. Port of the web's WebGL2 shaders (index.html, jelInit):
// a mask of the body, a small and a large gaussian blur of it (edge thickness and inner shading), then one lighting pass.
// The web's texture space has y up; here uv.y runs down, so the slope's y and the edge gradient's y are flipped where they are
// computed and every constant stays as on the web.

struct VOut { float4 pos [[position]]; float2 uv; };

vertex VOut jelVertex(uint vid [[vertex_id]]) {
    float2 p = float2(vid == 1 ? 3.0 : -1.0, vid == 2 ? 3.0 : -1.0);
    VOut o;
    o.pos = float4(p, 0.0, 1.0);
    o.uv = float2(p.x * 0.5 + 0.5, 1.0 - (p.y * 0.5 + 0.5));
    return o;
}

// v2.61 A1 網格聯集的皮 (web: JELX.mode 9, jelMeshInit's VM FM VC FC): the mask drawn from the body's own triangles instead of its outline. Every triangle writes 1,
// the capsules (the keep-alive line where it is thin) their own soft edge, all blended with max, so neither the winding nor the order matters.
// Points are screen points, y down; u.xy = 2 / the mask's size.
struct MeshOut { float4 pos [[position]]; };

vertex MeshOut jelMeshVertex(uint vid [[vertex_id]], const device float2* p [[buffer(0)]], constant float4& u [[buffer(1)]]) {
    MeshOut o;
    o.pos = float4(p[vid].x * u.x - 1.0, 1.0 - p[vid].y * u.y, 0.0, 1.0);
    return o;
}

fragment float4 jelMeshFragment(MeshOut in [[stage_in]]) {
    return float4(1.0);
}

struct CapIn { float4 ab; float4 r; };   // the two ends; the radius in r.x (Swift: SkinMesh.Cap)
struct CapOut { float4 pos [[position]]; float2 q; float4 sg [[flat]]; float rd [[flat]]; };

vertex CapOut jelCapVertex(uint vid [[vertex_id]], uint iid [[instance_id]], const device CapIn* c [[buffer(0)]], constant float4& u [[buffer(1)]]) {
    float2 p = float2(float(vid & 1u), float(vid >> 1) * 2.0 - 1.0);   // a strip of four: (0,-1) (1,-1) (0,1) (1,1)
    float4 ab = c[iid].ab;
    float r = c[iid].r.x;
    float2 a = ab.xy, b = ab.zw, d = b - a;
    float L = length(d);
    float2 along = L > 1e-5 ? d / L : float2(1.0, 0.0);
    float2 n = float2(-along.y, along.x);
    float2 q = mix(a, b, p.x) + along * (p.x * 2.0 - 1.0) * (r + 1.0) + n * p.y * (r + 1.0);
    CapOut o;
    o.pos = float4(q.x * u.x - 1.0, 1.0 - q.y * u.y, 0.0, 1.0);
    o.q = q;
    o.sg = ab;
    o.rd = r;
    return o;
}

fragment float4 jelCapFragment(CapOut in [[stage_in]]) {
    float2 a = in.sg.xy, ba = in.sg.zw - a, pa = in.q - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return float4(clamp(in.rd + 0.5 - length(pa - ba * h), 0.0, 1.0));
}

struct BlurU { float2 d; float s; float pad; };

fragment float4 jelBlur(VOut in [[stage_in]], texture2d<float> t [[texture(0)]], sampler sm [[sampler(0)]], constant BlurU& u [[buffer(0)]]) {
    float sum = 0.0, w = 0.0;
    int N = int(ceil(u.s * 2.6));
    for (int i = -N; i <= N; i++) {
        float g = exp(-0.5 * float(i * i) / (u.s * u.s));
        sum += t.sample(sm, in.uv + u.d * float(i)).r * g;
        w += g;
    }
    return float4(sum / w, 0.0, 0.0, 1.0);
}

// all float4 so the Swift side can hand over a plain array of SIMD4<Float>
struct LightU {
    float4 resRpxN;      // res.x, res.y, rpx, nD
    float4 uD[6];        // dents: x, y (pixels, y down), radius, depth
    float4 cEdge, cCore, cLine, cGlow;
    float4 k0;           // aEdge, aCore, amb, dif
    float4 k1;           // glow, line, nk, shin
    float4 k2;           // s0, s1, spec, sheen
    float4 k3;           // arc, rnd (v2.47: threshold on the small blur for the outline, 0 = the mask), wet (v2.47)
    float4 k4;           // v2.49: water (0 = the v2.48 skin), refr (how far the background bends, in radii), absorb (how much the thick part takes its colour); v2.51 w: opaque
    // v2.65 #9 markStyle (web uD2, uPull0, uPull1, cSat; 實作對照.md): uD2 per dent x seconds since let go (-1 held), w its depth when let go (the ripple);
    // uPull0 the neck's root B.xy and tip T.xy (pixels, y down); uPull1 x stretch s, y fade, z markStyle; cSat the body colour, saturation +25%, value +10%
    float4 uD2[6];
    float4 uPull0;
    float4 uPull1;
    float4 cSat;
    // 雲朵（網頁 uP、nP、cld、cBody、cShade）：uP 每個鼓包 x、y（像素，y 向下）、半徑、底部鼓包的加權；cloud.x 開關、cloud.y 幾個、cloud.z 哪一種樣子（CloudLook）
    float4 uP[8];
    float4 cloud;
    float4 cBody;
    float4 cShade;
};

static float mkLin(float x, float a, float va, float b, float vb) { return mix(va, vb, clamp((x - a) / (b - a), 0.0, 1.0)); }   // the design's gradients, straight pieces

static float H1(float2 uv, texture2d<float> B1, sampler sm, constant LightU& u) {
    float h = 0.45 * smoothstep(0.0, 1.0, B1.sample(sm, uv).r);
    float2 px = uv * u.resRpxN.xy;
    int nD = int(u.resRpxN.w);
    if (u.uPull1.z < 0.5) {   // v2.65 #9 markStyle 1, 2: dents no longer dig the height field (no dark ring, bright rim, doubled background)
        for (int i = 0; i < nD; i++) {
            float2 q = (px - u.uD[i].xy) / u.uD[i].z;
            h -= u.uD[i].w * 0.24 * exp(-dot(q, q) * 1.6);
        }
    }
    return h;
}

// 雲朵用的雜訊（網頁 fH、fN）
static float fH(float2 p) {
    float3 a = fract(float3(p.x, p.y, p.x) * 0.1031);
    a += dot(a, a.yzx + 33.33);
    return fract((a.x + a.y) * a.z);
}
static float fN(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(fH(i), fH(i + float2(1.0, 0.0)), f.x), mix(fH(i + float2(0.0, 1.0)), fH(i + float2(1.0, 1.0)), f.x), f.y);
}

// CLOUD LOOKS BEGIN (ios/tools/cloud_looks.py)
// smoothstep 反著給（大的在前）規格上沒有保證，自己寫一個
static float ckS(float a, float b, float x) {
    float t = clamp((x - a) / (b - a), 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}
// 離輪廓多遠（單位 u.resRpxN.z，裡面是負的）。身體的遮罩加上每個鼓包的圓，雲才會一顆一顆圓圓的；圓最多只准比身體多出 0.10，捏扁拉長時不會浮在外面
static float ckSd(texture2d<float> B1, texture2d<float> B2, sampler sm, constant LightU& u, float2 Q) {
    float b = clamp(B1.sample(sm, Q / u.resRpxN.xy).r, 0.004, 0.996), dm = -0.055 * log(b / (1.0 - b)), s = 0.0;
    for (int i = 0; i < int(u.cloud.y); i++) {
        float4 p = u.uP[i];
        if (p.w < 0.5) s += exp(-20.0 * (length(Q - p.xy) - p.z) / u.resRpxN.z);
    }
    float dp = max(-log(s + 1e-9) / 20.0, dm - 0.10), h = clamp(0.5 + 0.5 * (dp - dm) / 0.05, 0.0, 1.0);
    return mix(dp, dm, h) - 0.05 * h * (1.0 - h);
}

// lG：整個身體的明暗（0 暗 1 亮），呼叫的人算好。回傳已經乘過透明度的顏色
static float4 ckLook(texture2d<float> B1, texture2d<float> B2, sampler sm, constant LightU& u, float2 Q, float lG, int look) {
    float b1 = B1.sample(sm, Q / u.resRpxN.xy).r, b2 = B2.sample(sm, Q / u.resRpxN.xy).r;
    if (b1 < 0.005 && b2 < 0.006) return float4(0.0);
    float3 LC = normalize(float3(-0.38, -0.80, 0.46));
    float wS = 1e-5, lS = 0.0;
    float2 C = float2(0.0);
    for (int i = 0; i < int(u.cloud.y); i++) {   // 每個鼓包當一顆軟球打光，靠得近的互相融合
        float4 p = u.uP[i];
        float2 q = (Q - p.xy) / p.z;
        float d2 = dot(q, q), w = exp(6.5 * (1.0 - d2) + p.w);
        lS += w * (dot(normalize(float3(q, sqrt(max(1.0 - d2, 0.04)))), LC) * 0.5 + 0.5);
        wS += w;
        C += p.xy;
    }
    float2 qc = (Q - C / max(float(int(u.cloud.y)), 1.0)) / u.resRpxN.z;   // 以雲的中間為準
    float li = mix(lG, mix(lG, lS / wS, 0.75), ckS(0.0, 2.0, wS));
    float sd = ckSd(B1, B2, sm, u, Q), al = ckS(0.012, -0.012, sd);
    float3 c = float3(1.0);
    float4 back = float4(0.0);   // 身體外面的光或霧（已經乘過透明度）
    if (look == 0) {   // 麻糬：霧面，暗的那邊透一點粉
        float l = clamp((li - 0.60) * 1.25 + 0.62, 0.0, 1.0);
        c = mix(float3(0.725, 0.722, 0.859), float3(0.922, 0.867, 0.894), ckS(0.18, 0.48, l));
        c = mix(c, float3(0.984, 0.969, 0.945), ckS(0.42, 0.72, l));
        c = mix(c, float3(1.0), 0.8 * ckS(0.74, 0.98, l));
        c = mix(c, float3(0.984, 0.851, 0.824), 0.55 * ckS(-0.14, 0.0, sd) * ckS(0.62, 0.30, li));
    } else if (look == 1) {   // 雲霧：沒有硬邊，邊緣化進夜空，下面拖一點薄霧
        float n = fN(qc * 5.0 + 11.0) * 0.75 + fN(qc * 10.0 + 3.0) * 0.25 - 0.5, n2 = fN(qc * 3.4 + 29.0) - 0.5;
        float d = sd + 0.070 * n, l = clamp((li - 0.60) * 1.35 + 0.60, 0.0, 1.0);
        al = pow(ckS(0.055, -0.16, d), 0.85);
        c = mix(float3(0.639, 0.671, 0.839), float3(0.855, 0.859, 0.941), ckS(0.12, 0.42, l));
        c = mix(c, float3(0.973, 0.965, 0.973), ckS(0.36, 0.70, l));
        c = mix(c, float3(1.0), ckS(0.70, 0.95, l));
        c = mix(c, float3(0.788, 0.804, 0.922), 0.55 * ckS(-0.10, 0.06, d));
        back = float4(0.788, 0.804, 0.922, 1.0) * (0.40 * ckS(0.03, 0.42, b2 + 0.16 * n2) * ckS(0.02, 0.12, b2) * ckS(-0.45, 0.55, qc.y));
    } else if (look == 2) {   // 夜燈：光從身體裡面透出來，照到旁邊的夜空
        float2 e = float2(qc.x / 1.10, (qc.y - 0.02) / 0.82);
        float t = clamp(0.66 * exp(-dot(e, e)) + 0.34 * ckS(0.35, 1.0, b2) + 0.24 * (li - 0.5), 0.0, 1.0);
        c = mix(float3(0.663, 0.639, 0.878), float3(0.953, 0.765, 0.745), ckS(0.02, 0.30, t));
        c = mix(c, float3(1.0, 0.890, 0.706), ckS(0.32, 0.62, t));
        c = mix(c, float3(1.0, 0.965, 0.875), ckS(0.58, 0.92, t));
        c = mix(c, float3(0.914, 0.886, 1.0), 0.65 * ckS(-0.055, 0.0, sd));
        float o = max(sd, 0.0), g = 0.50 * exp(-o / 0.08) * ckS(0.0, 0.25, b2) + 0.34 * ckS(0.006, 0.60, b2);
        back = float4(mix(float3(0.788, 0.655, 0.910), float3(1.0, 0.851, 0.690), exp(-o / 0.12)), 1.0) * min(g, 0.8);
    } else if (look == 3) {   // 繪本：平塗，陰影是同一個形狀往左上移，鼓包裡各一筆
        float pap = fN(qc * 46.0) - 0.5, wash = fN(qc * 4.0 + 7.0) - 0.5;
        float sh = ckS(-0.012, 0.012, ckSd(B1, B2, sm, u, Q + float2(0.085, 0.15) * u.resRpxN.z));
        for (int i = 1; i < 4; i++) {
            if (i >= int(u.cloud.y)) break;
            float4 p = u.uP[i];
            float2 q = Q - p.xy;
            float a = abs(atan2(q.y, q.x) + 0.72), wid = 0.022 * ckS(0.62, 0.0, a);
            if (wid > 0.001) sh = max(sh, 0.8 * ckS(0.007, -0.007, abs(length(q) - p.z * 0.66) / u.resRpxN.z - wid));
        }
        c = mix(float3(0.992, 0.969, 0.925), float3(0.749, 0.776, 0.910), sh * (0.76 + 0.20 * pap + 0.14 * wash)) * (1.0 + 0.030 * pap + 0.020 * wash);
    } else if (look == 4) {   // 晚霞：由上到下奶油、粉、紫，底下幾顆小星星
        float t = clamp((qc.y + 0.85) / 1.45 + 0.05 * sin(qc.x * 2.6 + 0.6) + 0.10 * (fN(qc * 1.6 + 5.0) - 0.5), 0.0, 1.0);
        c = mix(float3(1.0, 0.957, 0.902), float3(0.984, 0.827, 0.827), ckS(0.10, 0.48, t));
        c = mix(c, float3(0.827, 0.741, 0.941), ckS(0.45, 0.78, t));
        c = mix(c, float3(0.557, 0.576, 0.878), ckS(0.76, 1.0, t));
        c *= 0.86 + 0.22 * ckS(0.20, 0.85, li);
        c = mix(c, float3(1.0), 0.45 * ckS(0.75, 1.0, li));
        c = mix(c, float3(1.0, 0.914, 0.949), 0.6 * ckS(-0.06, 0.0, sd));
        float2 g = qc * 7.0, cell = floor(g);
        float r0 = fH(cell + 3.0), r1 = fH(cell + 17.0), r2 = fH(cell + 41.0);
        float2 at = cell + float2(0.12 + 0.76 * r1, 0.12 + 0.76 * r2);
        float s = length(g - at) / 7.0, big = 0.007 + 0.012 * r1 * r2;
        if (r0 > 0.55) c = mix(c, float3(1.0, 1.0, 0.96), ckS(0.52, 0.85, t) * min(1.0, ckS(big, big * 0.4, s) + 0.35 * exp(-s * s / (big * big * 6.0))));
    } else {   // 紙雕：每個鼓包一張紙，前面一張大的，紙和紙之間有影子
        float fib = 0.030 * (fN(qc * 60.0) - 0.5) + 0.022 * (fN(qc * 18.0) - 0.5), keep = sd;
        c = float3(0.851, 0.851, 0.933) + fib;   // 最底下一張是整個身體，拉長的地方才不會空掉
        for (int k = 0; k < 6; k++) {
            float d = 0.0, dS = 0.0;
            float2 QS = Q - float2(0.018, -0.030) * u.resRpxN.z;
            if (k < 5) {
                int i = k == 0 ? 2 : (k == 1 ? 1 : (k == 2 ? 3 : (k == 3 ? 0 : 4)));   // 大的在後面
                if (i >= int(u.cloud.y)) continue;
                float4 p = u.uP[i];
                d = (length(Q - p.xy) - p.z) / u.resRpxN.z; dS = (length(QS - p.xy) - p.z) / u.resRpxN.z;
            } else {
                for (int i = 0; i < int(u.cloud.y); i++) {
                    float4 p = u.uP[i];
                    if (i > 0 && i < 4) continue;
                    float2 o = p.xy + (p.w > 0.5 ? float2(0.0, -0.05) : float2(0.0, 0.05)) * u.resRpxN.z;
                    float r = p.z * (p.w > 0.5 ? 0.92 : 0.86);
                    d += exp(-9.0 * (length(Q - o) - r) / u.resRpxN.z); dS += exp(-9.0 * (length(QS - o) - r) / u.resRpxN.z);   // 相加再取對數：圓和圓之間補平
                }
            }
            if (k == 5) { d = -log(d + 1e-9) / 9.0; dS = -log(dS + 1e-9) / 9.0; }
            d = max(d, keep);
            float on = ckS(0.008, -0.008, d), f = float(k) / 5.0;
            c = mix(c, float3(0.361, 0.373, 0.580), 0.40 * ckS(0.075, -0.045, dS) * (1.0 - on));
            float3 s = mix(float3(0.867, 0.867, 0.941), float3(1.0, 0.992, 0.976), f) + fib;
            s = mix(s, float3(1.0), 0.75 * ckS(-0.020, -0.004, d));
            c = mix(c, s, on);
        }
    }
    return float4(c, 1.0) * al + back * (1.0 - al);
}
// CLOUD LOOKS END

fragment float4 jelLight(VOut in [[stage_in]], texture2d<float> M [[texture(0)]], texture2d<float> B1 [[texture(1)]], texture2d<float> B2 [[texture(2)]], texture2d<float> BG [[texture(3)]],
                         sampler sm [[sampler(0)]], constant LightU& u [[buffer(0)]]) {
    float2 v = in.uv, res = u.resRpxN.xy;
    float rpx = u.resRpxN.z;
    float aEdge = u.k0.x, aCore = u.k0.y, amb = u.k0.z, dif = u.k0.w;
    float glow = u.k1.x, line = u.k1.y, nk = u.k1.z, shin = u.k1.w;
    float s0 = u.k2.x, s1 = u.k2.y, spec = u.k2.z, sheen = u.k2.w, arc = u.k3.x, rnd = u.k3.y, wet = u.k3.z, ec = u.k3.w;   // v2.61b ec: edgeClean (opaque only)
    // v2.47 rnd: the outline from the blurred mask, so sharp corners and thin spikes round off and concave corners join like water
    float m = M.sample(sm, v).r, cov = rnd > 0.0 ? smoothstep(rnd - 0.05 * (1.0 - 0.6 * ec), rnd + 0.05 * (1.0 - 0.6 * ec), B1.sample(sm, v).r) : smoothstep(mix(0.18, 0.38, ec), mix(0.82, 0.62, ec), m);
    if (cov <= 0.0 && u.cloud.x < 0.5) return float4(0.0);   // 雲朵的光和霧會到外框外面，自己在下面判斷
    float mS = u.uPull1.z, b2 = B2.sample(sm, v).r, thick0 = smoothstep(0.08, 0.8, b2);
    float kB2 = mS > 0.5 ? 0.55 * smoothstep(0.10, 0.45, thick0) : 0.55;   // v2.65 #9 markStyle 1, 2: the large blur's slope eased where it is thin (the dark streaks along a pull)
    float2 e = 2.0 / res, E = 8.0 / res;
    float gx = (H1(v + float2(e.x, 0.0), B1, sm, u) - H1(v - float2(e.x, 0.0), B1, sm, u)) / 4.0
             + kB2 * (B2.sample(sm, v + float2(E.x, 0.0)).r - B2.sample(sm, v - float2(E.x, 0.0)).r) / 16.0;
    float gyDown = (H1(v + float2(0.0, e.y), B1, sm, u) - H1(v - float2(0.0, e.y), B1, sm, u)) / 4.0
                 + kB2 * (B2.sample(sm, v + float2(0.0, E.y)).r - B2.sample(sm, v - float2(0.0, E.y)).r) / 16.0;
    float gy = -gyDown;   // the web's y ran up
    float3 n = normalize(float3(-gx * rpx * nk, -gy * rpx * nk, 1.0));
    float3 L = normalize(float3(-0.5, 0.72, 0.9)), Hv = normalize(L + float3(0.0, 0.0, 1.0));
    float b1 = B1.sample(sm, v).r, thick = thick0, fres = pow(1.0 - n.z, 2.0);
    // 雲朵：不折射、不描邊、沒有亮光。六種樣子在上面的 ckLook，光從左上來
    if (u.cloud.x > 0.5) {
        float2 Q = v * res;
        float lG = dot(normalize(float3(-gx * rpx * 0.8, -gy * rpx * 0.8, 1.0)), normalize(float3(-0.38, 0.80, 0.46))) * 0.5 + 0.5;
        float4 cc = ckLook(B1, B2, sm, u, Q, lG, int(u.cloud.z + 0.5));
        cc.rgb *= min(u.cBody.rgb / float3(0.969, 0.965, 0.949), float3(1.06));   // 心情色、生病：照原本的奶油白變了多少，乘在每一種樣子上
        int nDc = int(u.resRpxN.w);
        for (int i = 0; i < nDc; i++) {   // 按下去的凹：變暗一點；夜燈往暖橘走，變灰看起來會髒
            float2 q = (Q - u.uD[i].xy) / u.uD[i].z;
            cc.rgb *= 1.0 - (int(u.cloud.z + 0.5) == 2 ? float3(0.01, 0.13, 0.22) : float3(0.15, 0.14, 0.07)) * max(u.uD[i].w, 0.0) * exp(-dot(q, q) * 1.8);
        }
        return float4(min(cc.rgb, float3(cc.a)), cc.a);
    }
    // v2.65 #9 B 壓薄透光 (markStyle 2): under the finger the body is pressed thin (thick smaller: paler, what is behind shows), the middle of a pulled neck too;
    // what shows through is bent by the body's own refraction (ro reads thick0), so it does not shift
    float2 P = v * res;
    int nD = int(u.resRpxN.w);
    float pk = 0.0, neckM = 0.0, neckW = 0.0;
    float3 cE = u.cEdge.rgb;
    if (mS > 1.5) {
        for (int i = 0; i < nD; i++) {
            float d = u.uD[i].w;
            if (d <= 0.0) continue;
            float lq = length(P - u.uD[i].xy) / u.uD[i].z / 0.95;
            thick *= 1.0 - 0.6 * d * (lq < 0.5 ? mkLin(lq, 0.0, 1.0, 0.5, 0.85) : mkLin(lq, 0.5, 0.85, 1.0, 0.0));
        }
        if (u.uPull1.x > 0.0 && u.uPull1.y > 0.0) {
            float2 Bp = u.uPull0.xy, BT = u.uPull0.zw - Bp;
            float hN = clamp(dot(P - Bp, BT) / max(dot(BT, BT), 1.0), 0.0, 1.0), dN = length(P - (Bp + BT * hN));
            float al = smoothstep(-0.3 * rpx, 0.15 * rpx, dot(P - Bp, BT) / max(length(BT), 1.0));   // the root end fades in pixels (hN's 0 to 0.15 cut a straight line on a short pull)
            pk = u.uPull1.x * u.uPull1.y;
            thick *= 1.0 - 0.22 * pk * exp(-pow(dN / (0.4 * rpx), 2.0));   // the base: a pulled neck is thinner anyway
            neckM = exp(-pow(dN / (0.3 * rpx * (1.0 - 0.3 * u.uPull1.x)), 2.0)) * al;
            neckW = exp(-pow(dN / (0.2 * rpx), 2.0)) * al;
            thick *= 1.0 - 0.72 * pk * neckM;
            cE = mix(u.cEdge.rgb, u.cSat.rgb, 0.55 * pk);
        }
    }
    float3 col = mix(cE, u.cCore.rgb, thick);
    col *= amb + dif * clamp(dot(n, L), 0.0, 1.0);
    float tr = clamp(dot(n.xy, normalize(float2(0.35, -0.94))), 0.0, 1.0);
    col += u.cGlow.rgb * smoothstep(0.0, 0.7, tr) * (0.25 + 0.75 * fres) * glow;
    float a = mix(aEdge, aCore, thick);
    float4 c = float4(col * a, a);
    // v2.49 看得出是水 (多米 11-16: it should read as made of water, 95% water): what is behind it shows through, bent (most at the edge, like looking
    // through a drop); thin places are almost colourless, only the thick part takes its colour; a band of light gathers inside the far edge; the rim reflects the sky
    float water = u.k4.x;
    if (water > 0.0) {
        float2 ro = float2(-n.x, n.y) * rpx * u.k4.y / res * (0.3 + 0.7 * thick0);   // n's y runs up, the texture's down
        if (mS > 0.5) ro *= smoothstep(0.05, 0.35, thick0);   // v2.65 #9 markStyle 1, 2: no pushing the background inside a thin neck
        float3 bg = BG.sample(sm, v + ro).rgb;
        float3 T = mix(float3(1.0), u.cCore.rgb, clamp(thick * u.k4.z + 0.05, 0.0, 1.0));
        float3 w = bg * T + u.cGlow.rgb * smoothstep(0.15, 0.8, tr) * (0.2 + 0.8 * fres) * glow * 0.5;
        w = mix(w, col, clamp(smoothstep(0.03 * (1.0 - ec), mix(0.35, 0.1, ec), thick) * u.k4.w * (1.0 + 0.5 * pk * (1.0 - thick) * (1.0 - neckM)), 0.0, 1.0));   // v2.51: the thick part hides what is behind it; v2.65 B: a pull makes the edge layer richer (×1 + 0.5·pk)
        w *= 1.0 - 0.16 * (1.0 - ec) * smoothstep(0.2, 0.55, fres) * (1.0 - smoothstep(0.55, 0.9, fres));
        w = mix(w, float3(0.95, 0.98, 1.0), fres * 0.3);
        c = mix(c, float4(w, 1.0), water);
    }
    // v2.65 #9 B 壓薄透光's colour layer (after the water, before the outline): under the finger the body's light colour 22% and white 14%; the ring pushed aside
    // toward cSat (richer, not black); let go, that ring spreads out for 0.5 s; a pulled neck's middle white 16%
    if (mS > 1.5) {
        for (int i = 0; i < nD; i++) {
            float lq = length(P - u.uD[i].xy) / u.uD[i].z, d = max(u.uD[i].w, 0.0);
            if (d > 0.0) {
                float g = lq < 0.6 ? mkLin(lq, 0.0, 1.0, 0.6, 0.45) : mkLin(lq, 0.6, 0.45, 1.0, 0.0);
                c.rgb = mix(c.rgb, u.cCore.rgb * c.a, 0.22 * d * g);
                c.rgb = mix(c.rgb, float3(c.a), 0.14 * d * g);
                float uu = lq / 1.45, ring = uu < 0.7 ? mkLin(uu, 0.5, 0.0, 0.7, 0.32) : (uu < 0.86 ? mkLin(uu, 0.7, 0.32, 0.86, 0.14) : mkLin(uu, 0.86, 0.14, 1.0, 0.0));
                c.rgb = mix(c.rgb, u.cSat.rgb * c.a, ring * d);
            }
            float rel = u.uD2[i].x, d0 = u.uD2[i].w;
            if (rel >= 0.0 && rel < 0.5 && d0 > 0.0) {
                float t = rel / 0.5, R2 = 1.0 + 0.75 * (1.0 - (1.0 - t) * (1.0 - t)), a2 = 0.3 * d0 * pow(1.0 - t, 1.4), uu = lq / (1.45 * R2);
                float ra = uu < 0.8 ? mkLin(uu, 0.62, 0.0, 0.8, a2) : (uu < 0.9 ? mkLin(uu, 0.8, a2, 0.9, 0.35 * a2) : mkLin(uu, 0.9, 0.35 * a2, 1.0, 0.0));
                float3 rc = mix(u.cSat.rgb, float3(1.0), clamp((uu - 0.8) / 0.1, 0.0, 1.0));
                c.rgb = mix(c.rgb, rc * c.a, ra);
            }
        }
        c.rgb = mix(c.rgb, float3(c.a), 0.16 * pk * neckW);
    }
    c = mix(c, float4(u.cLine.rgb, 1.0), (1.0 - smoothstep(0.5, 0.66, b1)) * line * (1.0 - 0.7 * ec));
    // v2.65 #9 markStyle 1, 2: the highlight pushed aside by the finger (only the highlight's normal; the shading and the refraction stay); 0.2R, a 0.86R gaussian in the design
    float3 ns = n;
    if (mS > 0.5) {
        float2 aw = float2(0.0);
        for (int i = 0; i < nD; i++) {
            float2 q = (P - u.uD[i].xy) / u.uD[i].z;
            float l = length(q);
            if (l > 1e-4) aw += q / l * 0.35 * u.uD[i].w * exp(-dot(q, q) * 0.6);
        }
        ns = normalize(n + float3(aw.x, -aw.y, 0.0));   // P's y runs down, n's up
    }
    float nh = max(dot(ns, Hv), 0.0);
    c.rgb += float3(pow(nh, shin * 0.22) * sheen * (1.0 - thick * 0.4)) * c.a;
    c = mix(c, float4(1.0), smoothstep(s0, s1, pow(nh, shin)) * spec);
    // v2.47 水潤: a second small highlight beside the main one, a rim of light along the edge
    if (wet > 0.0) {
        float3 H2 = normalize(normalize(float3(-0.26, 0.46, 0.9)) + float3(0.0, 0.0, 1.0));
        c = mix(c, float4(1.0), smoothstep(0.5, 0.8, pow(max(dot(ns, H2), 0.0), shin * 2.2)) * 0.75 * wet);
        c.rgb += float3(fres * 0.30 * wet * (1.0 - 0.6 * water)) * c.a;
    }
    // the bright arc: along the contour just inside the outline, only the part facing the light; it follows a pull or a squash, thin places lose it
    float2 g2 = float2(B1.sample(sm, v + float2(e.x, 0.0)).r - B1.sample(sm, v - float2(e.x, 0.0)).r,
                       -(B1.sample(sm, v + float2(0.0, e.y)).r - B1.sample(sm, v - float2(0.0, e.y)).r));
    float gl2 = length(g2);
    if (gl2 > 1e-5 && arc > 0.0) {
        float wd = 0.05 * smoothstep(0.70, 0.97, dot(-g2 / gl2, normalize(float2(-0.62, 0.78))));
        if (wd > 0.002) c = mix(c, float4(1.0), (1.0 - smoothstep(wd * 0.55, wd, abs(b1 - 0.90))) * arc);
    }
    return c * cov;
}
