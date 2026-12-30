"""App 圖示、網頁圖示、日記本封面上的麻糬，都從這裡畫。

用法：python ios/tools/make_mochi.py
  -> ios/NieNie/Assets.xcassets/AppIcon.appiconset/AppIcon.png（1024，滿版、沒有透明，圓角 iOS 自己切）
  -> prototype/web/icon.png（256，圓角）
  -> ios/NieNie/Assets.xcassets/CoverMochi.imageset（封面用，去背 @2x @3x）
形狀照 ios/NieNie/Slime/CloudShape.swift，明暗和顏色照 cloud_looks.py，那邊改了這裡的數字要跟著改。
"""
import json
import pathlib

import numpy as np
from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parents[2]
ASSETS = ROOT / "ios/NieNie/Assets.xcassets"
SEED, SS = 7, 2
INK = np.array([0x3B, 0x3F, 0x55]) / 255
BLUSH = np.array([242, 176, 178]) / 255
PW = {0: 0.0, 1: 1.2}   # 鼓包打光時的權重（JellySkin 的 uP.w）
WX, WY = .90, 1.07   # 飄著的時候身體會縮圓一點，照 App 截圖的寬高比
SKY_TOP, SKY_LOW = np.array([0xA9, 0xD2, 0xF0]) / 255, np.array([0xD6, 0xEA, 0xF7]) / 255
SRC = [(-.90, .24, .33, 0), (-.56, -.20, .40, 0), (.08, -.50, .53, 0), (.66, -.12, .37, 0), (.93, .28, .30, 0), (-.36, .22, .46, 1), (.36, .22, .46, 1)]


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def shape():
    """CloudShape.init：鼓包和每半度一格的半徑"""
    x = SEED * 9301 + 49297

    def rnd():
        nonlocal x
        x = (x * 9301 + 49297) % 233280
        return x / 233280
    flip, ps = (1 if SEED % 2 else -1), []
    for px, py, r, base in SRC:
        if not base:
            py += (rnd() - .5) * .05
            r *= .97 + .06 * rnd()
        ps.append((flip * px, py, r, base))
    n = 720
    a = np.arange(n) / n * 2 * np.pi
    best = np.full(n, .3)
    for px, py, r, _ in ps:
        b = np.cos(a) * px + np.sin(a) * py
        q = b * b - (px * px + py * py - r * r)
        best = np.where(q > 0, np.maximum(best, b + np.sqrt(np.maximum(q, 0))), best)
    s = np.sin(a)
    raw = np.where(s > 0, np.minimum(best, .60 / np.maximum(s, 1e-9)), best)

    def smooth(ks, d):
        w = [np.exp(-k * k / d) for k in ks]
        return sum(g * np.roll(raw, -k) for g, k in zip(w, ks)) / sum(w)
    v, u = smooth(range(-14, 15), 50), smooth(range(-60, 61, 2), 1600)
    out = v + np.where(s < .15, .4 * (v - u), 0)
    k = .98 / np.sqrt((out ** 2).mean())
    return [(px * k, py * k, r * k, b) for px, py, r, b in ps], out * k


def blur(m, sig):
    h, w = m.shape
    fy, fx = np.fft.fftfreq(h)[:, None], np.fft.rfftfreq(w)[None]
    return np.fft.irfft2(np.fft.rfft2(m) * np.exp(-2 * (np.pi * sig) ** 2 * (fx * fx + fy * fy)), s=m.shape)


def mochi(size, R, cx, cy):
    """畫一張 size×size 的麻糬。R 是半徑，cx、cy 是中心，單位都是圖寬。回傳 (顏色, 透明度)"""
    N = size * SS
    puffs, tab = shape()
    yy, xx = np.mgrid[0:N, 0:N].astype(np.float64)
    FX, FY = ((xx + .5) / N - cx) / R, ((yy + .5) / N - cy) / R   # 臉的座標，不跟著壓
    X, Y = FX / WX, FY / WY
    px = R * N   # 一個 R 有幾個像素
    ang = np.arctan2(Y, X) % (2 * np.pi)
    m = (np.hypot(X, Y) < np.interp(ang, np.arange(721) / 720 * 2 * np.pi, np.append(tab, tab[0]))).astype(float)
    b1, b2 = blur(m, .095 * px), blur(m, .24 * px)
    b = np.clip(b1, .004, .996)
    dm = -.055 * np.log(b / (1 - b))
    s, wS, lS = np.zeros((N, N)), np.full((N, N), 1e-5), np.zeros((N, N))
    LC = np.array([-.38, -.80, .46])
    LC /= np.linalg.norm(LC)
    for x, y, r, base in puffs:
        r *= 1.12
        if not base:
            s += np.exp(-14 * (np.hypot(X - x, Y - y) - r))
        qx, qy = (X - x) / r, (Y - y) / r
        d2 = qx * qx + qy * qy
        z = np.sqrt(np.maximum(1 - d2, .04))
        w = np.exp(np.clip(6.5 * (1 - d2) + PW[base], -700, 50))
        lS += w * ((qx * LC[0] + qy * LC[1] + z * LC[2]) / np.sqrt(d2 + z * z) * .5 + .5)
        wS += w
    x = dm + np.log(s + 1e-9) / 14
    up = np.where(x > .4, x, np.log1p(np.exp(26 * np.minimum(x, .4))) / 26)
    sd = dm - .10 * (1 - np.exp(-up / .10))
    hy, hx = np.gradient(b1 + .55 * b2)
    gx, gy = -hx * px * .8, -hy * px * .8
    lG = (gx * LC[0] + gy * LC[1] + LC[2]) / np.sqrt(gx * gx + gy * gy + 1) * .5 + .5
    li = lG + (lG + (lS / wS - lG) * .75 - lG) * ss(0, 2, wS)
    soft = max(.012, 1.2 / px)
    al = ss(soft, -soft, sd)
    l = np.clip((li - .60) * 1.25 + .62, 0, 1)

    def mix(c, to, t):
        return c + (np.array(to) - c) * t[..., None]
    c = mix(np.broadcast_to(np.array([.725, .722, .859]), (N, N, 3)), [.922, .867, .894], ss(.18, .48, l))
    c = mix(c, [.984, .969, .945], ss(.42, .72, l))
    c = mix(c, [1., 1, 1], .8 * ss(.74, .98, l))
    c = mix(c, [.984, .851, .824], .55 * ss(-.14, 0, sd) * ss(.62, .30, li))

    # 臉：比例量自 App 的截圖（R 約 0.45 個身寬），微笑
    aa = .7 / px

    def disc(x, y, rx, ry):
        d = np.hypot((FX - x) / rx, (FY - y) / ry)
        return ss(1 + aa / min(rx, ry), 1 - aa / min(rx, ry), d)
    fx, fy = .0, .07
    for k in (-1, 1):
        d = np.hypot((FX - fx - k * .53) / .19, (FY - fy - .16) / .125)
        c = mix(c, BLUSH, .85 * ss(1, .12, d))
    for k in (-1, 1):
        c = mix(c, INK, disc(fx + k * .25, fy, .092, .132))
        c = mix(c, [1., 1, 1], disc(fx + k * .25 - .027, fy - .055, .032, .032))
    t = np.linspace(-1, 1, 121)
    mouth = np.full((N, N), 9.)
    for u in t:
        mouth = np.minimum(mouth, np.hypot(FX - fx - .085 * u, FY - fy - .125 - .052 * (1 - u * u)))
    c = mix(c, INK, ss(.019 + aa, .019 - aa, mouth))
    return c, al


def small(a, size):
    """預先乘好透明度再縮，邊緣才不會有白邊或黑邊"""
    h = a.reshape(size, SS, size, SS, -1).mean((1, 3))
    return h


def cloud(size, R, cx, cy):
    c, al = mochi(size, R, cx, cy)
    p = small(np.dstack([c * al[..., None], al]), size)
    return p[..., :3], p[..., 3:]


def png(a, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray((np.clip(a, 0, 1) * 255 + .5).astype(np.uint8)).save(path, optimize=True)
    print(path.relative_to(ROOT))


def icon(size):
    p, al = cloud(size, .345, .5, .585)
    y = np.linspace(0, 1, size)[:, None, None]
    bg = np.broadcast_to(SKY_TOP + (SKY_LOW - SKY_TOP) * y, (size, size, 3))
    return p + bg * (1 - al)


if __name__ == "__main__":
    im = icon(1024)
    png(im, ASSETS / "AppIcon.appiconset/AppIcon.png")
    w = icon(256)
    yy, xx = np.mgrid[0:256, 0:256] + .5
    q = np.hypot(np.maximum(abs(xx - 128) - 72, 0), np.maximum(abs(yy - 128) - 72, 0))
    png(np.dstack([w, np.clip(56.5 - q, 0, 1)]), ROOT / "prototype/web/icon.png")
    # 封面：方圖裁成上下剛好，寬 180pt
    d = ASSETS / "CoverMochi.imageset"
    for k in (2, 3):
        n = 180 * k
        p, al = cloud(n, .40, .5, .5)
        a = np.dstack([p / np.maximum(al, 1e-6), al])
        png(a[int(n * .01):int(n * .79)], d / f"mochi@{k}x.png")
    (d / "Contents.json").write_text(json.dumps({"images": [{"filename": f"mochi@{k}x.png", "idiom": "universal", "scale": f"{k}x"} for k in (2, 3)],
                                                 "info": {"author": "xcode", "version": 1}}, indent=2) + "\n", encoding="utf-8")
