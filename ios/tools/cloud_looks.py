"""雲朵的畫法：麻糬（多米 2026-12-30 從六種裡選的；另外五種要找回看 e2e9cff）。

畫法只寫在這裡一份，跑一次就寫進兩邊：
  python ios/tools/cloud_looks.py
    -> ios/NieNie/Slime/JellySkin.metal 和 prototype/web/index.html 裡 CLOUD LOOKS 標記之間
不要直接改那兩邊標記之間的東西，下次跑會被蓋掉。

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
// 離輪廓多遠（單位 R，裡面是負的）。身體的遮罩往外鼓一點，鼓多少看每個鼓包的圓，雲才會一顆一顆圓圓的。
// 每一步都是平滑的，不能用 max 硬切：切到的地方邊緣會折一個角。ST 是身體被拉歪多少（0 到 1）：圓不會跟著身體變形，拉開時要退掉，邊緣才會順著身體走
FN float ckSd(DECL vec2 Q) {
    float b = clamp(SB1(Q), 0.004, 0.996), dm = -0.055 * log(b / (1.0 - b)), s = 0.0;
    for (int i = 0; i < NP; i++) {
        vec4 p = PU(i);
        if (p.w < 0.5) s += exp(-14.0 * (length(Q - p.xy) - p.z) / R);
    }
    float x = dm + log(s + 1e-9) / 14.0, most = mix(0.10, 0.012, ST);   // x：圓比身體多出多少
    float up = x > 0.4 ? x : log(1.0 + exp(26.0 * x)) / 26.0;
    return dm - most * (1.0 - exp(-up / most));
}

// lG：整個身體的明暗（0 暗 1 亮），呼叫的人算好。回傳已經乘過透明度的顏色
FN vec4 ckLook(DECL vec2 Q, float lG) {
    if (SB1(Q) < 0.005) return vec4(0.0);
    vec3 LC = normalize(vec3(-0.38, -0.80, 0.46));
    float wS = 1e-5, lS = 0.0;
    for (int i = 0; i < NP; i++) {   // 每個鼓包當一顆軟球打光，靠得近的互相融合
        vec4 p = PU(i);
        vec2 q = (Q - p.xy) / p.z;
        float d2 = dot(q, q), w = exp(6.5 * (1.0 - d2) + p.w);
        lS += w * (dot(normalize(vec3(q, sqrt(max(1.0 - d2, 0.04)))), LC) * 0.5 + 0.5);
        wS += w;
    }
    float li = mix(lG, mix(lG, lS / wS, mix(0.75, 0.40, ST)), ckS(0.0, 2.0, wS));
    float sd = ckSd(PASS Q), al = ckS(0.012, -0.012, sd);
    // 霧面，暗的那邊透一點粉
    float l = clamp((li - 0.60) * 1.25 + 0.62, 0.0, 1.0);
    vec3 c = mix(vec3(0.725, 0.722, 0.859), vec3(0.922, 0.867, 0.894), ckS(0.18, 0.48, l));
    c = mix(c, vec3(0.984, 0.969, 0.945), ckS(0.42, 0.72, l));
    c = mix(c, vec3(1.0), 0.8 * ckS(0.74, 0.98, l));
    c = mix(c, vec3(0.984, 0.851, 0.824), 0.55 * ckS(-0.14, 0.0, sd) * ckS(0.62, 0.30, li));
    return vec4(c, 1.0) * al;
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
    s = re.sub(r"\bST\b", "u.cloud.z", s)
    s = re.sub(r"\bR\b", "u.resRpxN.z", s)
    return re.sub(r"\bvec([234])\b", r"float\1", s)


def glsl():
    s = COMMON
    s = s.replace("FN ", "").replace("DECL ", "").replace("PASS ", "")
    s = re.sub(r"SB([12])\((\w+)\)", r"textureLod(B\1,vec2(\2.x,res.y-\2.y)/res,0.).r", s)
    s = re.sub(r"PU\((\w+)\)", r"vec4(uP[\1].x,res.y-uP[\1].y,uP[\1].zw)", s)
    s = re.sub(r"\bNP\b", "nP", s)
    s = re.sub(r"\bST\b", "cst", s)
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
