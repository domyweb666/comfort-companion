"""雲朵的六種樣子（多米 2026-12-30：毛茸茸的有點噁心，做成可以在 App 裡切換）。

畫法只寫在這裡一份，跑一次就寫進兩邊：
  python ios/tools/cloud_looks.py
    -> ios/NieNie/Slime/JellySkin.metal 和 prototype/web/index.html 裡 CLOUD LOOKS 標記之間
不要直接改那兩邊標記之間的東西，下次跑會被蓋掉。

look：0 麻糬、1 雲霧、2 夜燈、3 繪本、4 晚霞、5 紙雕。順序要跟 CloudLook（CloudShape.swift）一樣。
座標：Q 是像素、y 向下；R 是身體半徑（像素）。只管畫，物理的外框一個數字都沒動。
"""
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[2]

COMMON = r"""
// smoothstep 反著給（大的在前）規格上沒有保證，自己寫一個
FN float ckS(float a, float b, float x) {
    float t = clamp((x - a) / (b - a), 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}
// 離輪廓多遠（單位 R，裡面是負的）。身體的遮罩加上每個鼓包的圓，雲才會一顆一顆圓圓的；圓最多只准比身體多出 0.10，捏扁拉長時不會浮在外面
FN float ckSd(DECL vec2 Q) {
    float b = clamp(SB1(Q), 0.004, 0.996), dm = -0.055 * log(b / (1.0 - b)), s = 0.0;
    for (int i = 0; i < NP; i++) {
        vec4 p = PU(i);
        if (p.w < 0.5) s += exp(-20.0 * (length(Q - p.xy) - p.z) / R);
    }
    float dp = max(-log(s + 1e-9) / 20.0, dm - 0.10), h = clamp(0.5 + 0.5 * (dp - dm) / 0.05, 0.0, 1.0);
    return mix(dp, dm, h) - 0.05 * h * (1.0 - h);
}

// lG：整個身體的明暗（0 暗 1 亮），呼叫的人算好。回傳已經乘過透明度的顏色
FN vec4 ckLook(DECL vec2 Q, float lG, int look) {
    float b1 = SB1(Q), b2 = SB2(Q);
    if (b1 < 0.005 && b2 < 0.006) return vec4(0.0);
    vec3 LC = normalize(vec3(-0.38, -0.80, 0.46));
    float wS = 1e-5, lS = 0.0;
    vec2 C = vec2(0.0);
    for (int i = 0; i < NP; i++) {   // 每個鼓包當一顆軟球打光，靠得近的互相融合
        vec4 p = PU(i);
        vec2 q = (Q - p.xy) / p.z;
        float d2 = dot(q, q), w = exp(6.5 * (1.0 - d2) + p.w);
        lS += w * (dot(normalize(vec3(q, sqrt(max(1.0 - d2, 0.04)))), LC) * 0.5 + 0.5);
        wS += w;
        C += p.xy;
    }
    vec2 qc = (Q - C / max(float(NP), 1.0)) / R;   // 以雲的中間為準
    float li = mix(lG, mix(lG, lS / wS, 0.75), ckS(0.0, 2.0, wS));
    float sd = ckSd(PASS Q), al = ckS(0.012, -0.012, sd);
    vec3 c = vec3(1.0);
    vec4 back = vec4(0.0);   // 身體外面的光或霧（已經乘過透明度）
    if (look == 0) {   // 麻糬：霧面，暗的那邊透一點粉
        float l = clamp((li - 0.60) * 1.25 + 0.62, 0.0, 1.0);
        c = mix(vec3(0.725, 0.722, 0.859), vec3(0.922, 0.867, 0.894), ckS(0.18, 0.48, l));
        c = mix(c, vec3(0.984, 0.969, 0.945), ckS(0.42, 0.72, l));
        c = mix(c, vec3(1.0), 0.8 * ckS(0.74, 0.98, l));
        c = mix(c, vec3(0.984, 0.851, 0.824), 0.55 * ckS(-0.14, 0.0, sd) * ckS(0.62, 0.30, li));
    } else if (look == 1) {   // 雲霧：沒有硬邊，邊緣化進夜空，下面拖一點薄霧
        float n = fN(qc * 5.0 + 11.0) * 0.75 + fN(qc * 10.0 + 3.0) * 0.25 - 0.5, n2 = fN(qc * 3.4 + 29.0) - 0.5;
        float d = sd + 0.070 * n, l = clamp((li - 0.60) * 1.35 + 0.60, 0.0, 1.0);
        al = pow(ckS(0.055, -0.16, d), 0.85);
        c = mix(vec3(0.639, 0.671, 0.839), vec3(0.855, 0.859, 0.941), ckS(0.12, 0.42, l));
        c = mix(c, vec3(0.973, 0.965, 0.973), ckS(0.36, 0.70, l));
        c = mix(c, vec3(1.0), ckS(0.70, 0.95, l));
        c = mix(c, vec3(0.788, 0.804, 0.922), 0.55 * ckS(-0.10, 0.06, d));
        back = vec4(0.788, 0.804, 0.922, 1.0) * (0.40 * ckS(0.03, 0.42, b2 + 0.16 * n2) * ckS(0.02, 0.12, b2) * ckS(-0.45, 0.55, qc.y));
    } else if (look == 2) {   // 夜燈：光從身體裡面透出來，照到旁邊的夜空
        vec2 e = vec2(qc.x / 1.10, (qc.y - 0.02) / 0.82);
        float t = clamp(0.66 * exp(-dot(e, e)) + 0.34 * ckS(0.35, 1.0, b2) + 0.24 * (li - 0.5), 0.0, 1.0);
        c = mix(vec3(0.663, 0.639, 0.878), vec3(0.953, 0.765, 0.745), ckS(0.02, 0.30, t));
        c = mix(c, vec3(1.0, 0.890, 0.706), ckS(0.32, 0.62, t));
        c = mix(c, vec3(1.0, 0.965, 0.875), ckS(0.58, 0.92, t));
        c = mix(c, vec3(0.914, 0.886, 1.0), 0.65 * ckS(-0.055, 0.0, sd));
        float o = max(sd, 0.0), g = 0.50 * exp(-o / 0.08) * ckS(0.0, 0.25, b2) + 0.34 * ckS(0.006, 0.60, b2);
        back = vec4(mix(vec3(0.788, 0.655, 0.910), vec3(1.0, 0.851, 0.690), exp(-o / 0.12)), 1.0) * min(g, 0.8);
    } else if (look == 3) {   // 繪本：平塗，陰影是同一個形狀往左上移，鼓包裡各一筆
        float pap = fN(qc * 46.0) - 0.5, wash = fN(qc * 4.0 + 7.0) - 0.5;
        float sh = ckS(-0.012, 0.012, ckSd(PASS Q + vec2(0.085, 0.15) * R));
        for (int i = 1; i < 4; i++) {
            if (i >= NP) break;
            vec4 p = PU(i);
            vec2 q = Q - p.xy;
            float a = abs(atan2(q.y, q.x) + 0.72), wid = 0.022 * ckS(0.62, 0.0, a);
            if (wid > 0.001) sh = max(sh, 0.8 * ckS(0.007, -0.007, abs(length(q) - p.z * 0.66) / R - wid));
        }
        c = mix(vec3(0.992, 0.969, 0.925), vec3(0.749, 0.776, 0.910), sh * (0.76 + 0.20 * pap + 0.14 * wash)) * (1.0 + 0.030 * pap + 0.020 * wash);
    } else if (look == 4) {   // 晚霞：由上到下奶油、粉、紫，底下幾顆小星星
        float t = clamp((qc.y + 0.85) / 1.45 + 0.05 * sin(qc.x * 2.6 + 0.6) + 0.10 * (fN(qc * 1.6 + 5.0) - 0.5), 0.0, 1.0);
        c = mix(vec3(1.0, 0.957, 0.902), vec3(0.984, 0.827, 0.827), ckS(0.10, 0.48, t));
        c = mix(c, vec3(0.827, 0.741, 0.941), ckS(0.45, 0.78, t));
        c = mix(c, vec3(0.557, 0.576, 0.878), ckS(0.76, 1.0, t));
        c *= 0.86 + 0.22 * ckS(0.20, 0.85, li);
        c = mix(c, vec3(1.0), 0.45 * ckS(0.75, 1.0, li));
        c = mix(c, vec3(1.0, 0.914, 0.949), 0.6 * ckS(-0.06, 0.0, sd));
        vec2 g = qc * 7.0, cell = floor(g);
        float r0 = fH(cell + 3.0), r1 = fH(cell + 17.0), r2 = fH(cell + 41.0);
        vec2 at = cell + vec2(0.12 + 0.76 * r1, 0.12 + 0.76 * r2);
        float s = length(g - at) / 7.0, big = 0.007 + 0.012 * r1 * r2;
        if (r0 > 0.55) c = mix(c, vec3(1.0, 1.0, 0.96), ckS(0.52, 0.85, t) * min(1.0, ckS(big, big * 0.4, s) + 0.35 * exp(-s * s / (big * big * 6.0))));
    } else {   // 紙雕：每個鼓包一張紙，前面一張大的，紙和紙之間有影子
        float fib = 0.030 * (fN(qc * 60.0) - 0.5) + 0.022 * (fN(qc * 18.0) - 0.5), keep = sd;
        c = vec3(0.851, 0.851, 0.933) + fib;   // 最底下一張是整個身體，拉長的地方才不會空掉
        for (int k = 0; k < 6; k++) {
            float d = 0.0, dS = 0.0;
            vec2 QS = Q - vec2(0.018, -0.030) * R;
            if (k < 5) {
                int i = k == 0 ? 2 : (k == 1 ? 1 : (k == 2 ? 3 : (k == 3 ? 0 : 4)));   // 大的在後面
                if (i >= NP) continue;
                vec4 p = PU(i);
                d = (length(Q - p.xy) - p.z) / R; dS = (length(QS - p.xy) - p.z) / R;
            } else {
                for (int i = 0; i < NP; i++) {
                    vec4 p = PU(i);
                    if (i > 0 && i < 4) continue;
                    vec2 o = p.xy + (p.w > 0.5 ? vec2(0.0, -0.05) : vec2(0.0, 0.05)) * R;
                    float r = p.z * (p.w > 0.5 ? 0.92 : 0.86);
                    d += exp(-9.0 * (length(Q - o) - r) / R); dS += exp(-9.0 * (length(QS - o) - r) / R);   // 相加再取對數：圓和圓之間補平
                }
            }
            if (k == 5) { d = -log(d + 1e-9) / 9.0; dS = -log(dS + 1e-9) / 9.0; }
            d = max(d, keep);
            float on = ckS(0.008, -0.008, d), f = float(k) / 5.0;
            c = mix(c, vec3(0.361, 0.373, 0.580), 0.40 * ckS(0.075, -0.045, dS) * (1.0 - on));
            vec3 s = mix(vec3(0.867, 0.867, 0.941), vec3(1.0, 0.992, 0.976), f) + fib;
            s = mix(s, vec3(1.0), 0.75 * ckS(-0.020, -0.004, d));
            c = mix(c, s, on);
        }
    }
    return vec4(c, 1.0) * al + back * (1.0 - al);
}
"""



def metal():
    s = COMMON
    s = re.sub(r"\bFN\b", "static", s)
    s = s.replace("DECL ", "texture2d<float> B1, texture2d<float> B2, sampler sm, constant LightU& u, ").replace("PASS ", "B1, B2, sm, u, ")
    s = re.sub(r"SB1\((\w+)\)", r"B1.sample(sm, \1 / u.resRpxN.xy).r", s)
    s = re.sub(r"SB2\((\w+)\)", r"B2.sample(sm, \1 / u.resRpxN.xy).r", s)
    s = re.sub(r"PU\((\w+)\)", r"u.uP[\1]", s)
    s = re.sub(r"\bNP\b", "int(u.cloud.y)", s)
    s = re.sub(r"\bR\b", "u.resRpxN.z", s)
    return re.sub(r"\bvec([234])\b", r"float\1", s)


def glsl():
    s = COMMON
    s = s.replace("FN ", "").replace("DECL ", "").replace("PASS ", "")
    s = re.sub(r"SB([12])\((\w+)\)", r"textureLod(B\1,vec2(\2.x,res.y-\2.y)/res,0.).r", s)
    s = re.sub(r"PU\((\w+)\)", r"vec4(uP[\1].x,res.y-uP[\1].y,uP[\1].zw)", s)
    s = re.sub(r"\bNP\b", "nP", s)
    s = re.sub(r"\bR\b", "rpx", s)
    return s.replace("atan2(", "atan(")


def put(path, code, a, b):
    p = ROOT / path
    raw = p.read_bytes().decode("utf-8")
    nl = "\r\n" if "\r\n" in raw else "\n"
    i, j = raw.index(a), raw.index(b)
    out = raw[:i] + a + code.replace("\n", nl) + raw[j:]
    if out != raw:
        p.write_bytes(out.encode("utf-8"))
    print(path, "changed" if out != raw else "same")


if __name__ == "__main__":
    A, B = "// CLOUD LOOKS BEGIN (ios/tools/cloud_looks.py)", "// CLOUD LOOKS END"
    put("ios/NieNie/Slime/JellySkin.metal", metal(), A, B)
    put("prototype/web/index.html", glsl(), A, B)
