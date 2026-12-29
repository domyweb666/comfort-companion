"""雲朵的聲音（多米 2026-12-29：重配）。全部用程式合成，沒有取樣，沒有授權問題。
捏、放、拉、揉是棉花和絨毛：悶、軟、沒有水聲。牠自己的聲音是小小的、帶氣音的哼聲。
種類、檔名後面的張數、長度跟原本那套一樣，播放的程式（SlimeAudio.swift）不用改。擺飾（ai-prop-*）、ding、環境音不動。

用法：python ios/tools/make_sounds.py    會重寫 Resources/cloud-*.wav 和 manifest.json 裡對應的幾組
"""
import glob, json, os
import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, sosfilt, sosfiltfilt

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "NieNie", "Resources")
rng = np.random.default_rng(1229)
U = rng.uniform

def n_(d): return int(round(d * SR))
def tt(d): return np.arange(n_(d)) / SR
def filt(x, lo=None, hi=None, order=2):
    if lo: x = sosfilt(butter(order, lo, "high", fs=SR, output="sos"), x)
    if hi: x = sosfilt(butter(order, hi, "low", fs=SR, output="sos"), x)
    return x
def pink(n):
    f = np.fft.rfftfreq(n, 1 / SR); f[0] = f[1]
    return np.fft.irfft(np.fft.rfft(rng.standard_normal(n)) / np.sqrt(f), n) * 30
def env(d, a, r, hold=0.0):
    """慢慢起、慢慢落，兩頭都是零"""
    t = tt(d)
    up = 0.5 - 0.5 * np.cos(np.pi * np.clip(t / a, 0, 1))
    return up * np.exp(-np.clip(t - a - hold, 0, None) / r) * np.clip((d - t) / min(0.03, d / 4), 0, 1)
def fibres(n, per_sec, lo=900, hi=4200):
    """一根一根纖維擦過去：很多很小、很軟的顆粒"""
    x = np.zeros(n + 2000)
    for _ in range(int(per_sec * n / SR) + 1):
        L = int(U(0.002, 0.009) * SR); i = int(U(0, n))
        x[i:i + L] += np.hanning(L) * rng.standard_normal(L) * U(0.2, 1) ** 2
    return filt(x[:n], lo, hi)
def room(x, amount=0.12, d=0.16):
    """一點點柔軟的空間，像在棉被裡"""
    k = filt(rng.standard_normal(n_(d)), 250, 2600) * np.exp(-tt(d) / 0.045)
    k /= np.sqrt(np.sum(k ** 2))
    return x + amount * np.convolve(x, k)[:len(x)]
def loop_noise(d, lo, hi, tilt=1.0):
    """頭尾接得起來的噪音：在頻域裡做，本來就是週期的"""
    n = n_(d); f = np.fft.rfftfreq(n, 1 / SR); f[0] = f[1]
    shape = 1 / f ** (tilt / 2) / np.sqrt(1 + (lo / f) ** 4) / np.sqrt(1 + (f / hi) ** 4)
    x = np.fft.irfft(shape * np.exp(2j * np.pi * rng.random(len(f))), n)
    return x / np.std(x)
def loop_mod(d, top, depth):
    t = tt(d); m = np.zeros(len(t))
    for k in range(1, max(2, int(top * d)) + 1): m += np.sin(2 * np.pi * (k * t / d + rng.random())) / np.sqrt(k)
    return 1 + depth * m / np.max(np.abs(m))
def loop_fibres(d, per_sec, lo, hi):
    n = n_(d); x = np.zeros(n)
    for _ in range(int(per_sec * d)):
        L = int(U(0.003, 0.010) * SR); i = (int(U(0, n)) + np.arange(L)) % n
        x[i] += np.hanning(L) * rng.standard_normal(L) * U(0.2, 1) ** 2
    y = filt(np.tile(x, 3), lo, hi)[n:2 * n]
    return y / np.std(y)

# ---- 棉花 ----
def thump(d, f0, f1):
    t = tt(d); f = f1 + (f0 - f1) * np.exp(-t / 0.05)
    ph = 2 * np.pi * np.cumsum(f) / SR; tone = np.sin(ph) + 0.4 * np.sin(2 * ph)   # 手機喇叭放不出太低的，靠兩倍音撐
    x = tone * env(d, 0.012, 0.055) + 0.5 * filt(pink(len(t)), 120, 520) * env(d, 0.015, 0.05)
    return filt(x, 90, 750)
def squash(d):   # 棉花被壓下去：噗，再帶一點纖維
    n = n_(d); a = U(0.02, 0.035)
    return room(filt(pink(n), U(180, 260), U(1300, 1900)) * env(d, a, U(0.055, 0.085)) + 0.5 * fibres(n, 260) * env(d, a, 0.09))
def puff(d, hi=3800):
    n = n_(d); return filt(pink(n), 500, hi) * env(d, d * U(0.18, 0.3), d * 0.22)
def fluff_up(d):   # 放手：蓬回來，越來越亮一點
    n = n_(d); t = tt(d); k = np.clip(t / (d * 0.6), 0, 1)
    dark, bright = filt(pink(n), 180, 900), filt(pink(n), 500, 2800)
    return room((dark * (1 - 0.6 * k) + bright * 0.8 * k) * env(d, d * U(0.22, 0.32), d * 0.2) + 0.35 * fibres(n, 200) * env(d, d * 0.3, d * 0.2))
def tick(d, f=None):   # 一根纖維彈開：很小的「噗」，帶一點點音高
    f = f or U(420, 760); t = tt(d)
    x = np.sin(2 * np.pi * f * t * (1 + 0.12 * np.exp(-t / 0.012))) * env(d, 0.004, 0.014)
    return filt(x * 0.7 + filt(pink(len(t)), 500, 3000) * env(d, 0.004, 0.012) * 0.8, 200, 4000)
def stretch_loop(d): return loop_noise(d, 260, 1300) * loop_mod(d, 7, 0.3) + 0.45 * loop_fibres(d, 420, 700, 3200)
def stroke_loop(d): return loop_noise(d, 350, 2100) * loop_mod(d, 5, 0.25) + 0.55 * loop_fibres(d, 900, 900, 4200)

# ---- 牠的聲音 ----
VOWEL = {"m": (300, 900, 0.10), "u": (380, 1000, 0.4), "o": (520, 1050, 0.6), "a": (820, 1450, 0.8), "i": (380, 2500, 0.4), "e": (560, 2000, 0.6)}
def sing(d, pitch, vowels, amp, breath=0.16, vib=0.012):
    """pitch、vowels、amp 都是 [(第幾成, 值)]。小小的身體：音高高、共振峰也往上搬"""
    t = tt(d); u = t / d; size = U(1.18, 1.3)
    f = np.exp(np.interp(u, [p[0] for p in pitch], np.log([p[1] for p in pitch])))
    w = n_(0.03); f = np.convolve(np.pad(f, w, mode="edge"), np.hanning(w) / np.hanning(w).sum(), "same")[w:-w]
    f = f * U(0.95, 1.06) * (1 + vib * np.sin(2 * np.pi * U(5, 6.2) * t + U(0, 6)) * np.clip(u * 3, 0, 1))
    at = [v[0] for v in vowels]
    F1, F2, op = (np.interp(u, at, [VOWEL[v[1]][k] * (size if k < 2 else 1) for v in vowels]) for k in range(3))
    ph = 2 * np.pi * np.cumsum(f) / SR; x = np.zeros(len(t))
    for h in range(1, 14):
        fh = f * h
        g = (1 / h ** 1.5) * (1 / (1 + ((fh - F1) / 230) ** 2) + 0.35 * op / (1 + ((fh - F2) / 320) ** 2) + 0.10)
        x += g * np.sin(h * ph + 0.3 * h) * np.clip((7000 - fh) / 2000, 0, 1)
    x /= np.max(np.abs(x)) + 1e-9
    b = filt(pink(len(t)), 700, 4200); b /= np.std(b) * 3
    a = np.interp(u, [p[0] for p in amp], [p[1] for p in amp])
    w = n_(0.018); a = np.convolve(np.pad(a, w, mode="edge"), np.hanning(w) / np.hanning(w).sum(), "same")[w:-w]
    a *= np.clip(t / 0.012, 0, 1) * np.clip((d - t) / 0.03, 0, 1)
    return room(filt((x + breath * b) * a, 180, 5200), 0.16)
def lift(k=0.05): return U(1 - k, 1 + k)
V = {
    "poke": lambda: sing(0.30, [(0, 520), (.45, 700 * lift()), (1, 640)], [(0, "u"), (.5, "i"), (1, "u")], [(0, .3), (.2, 1), (.6, .5), (1, 0)], .2),
    "mmm": lambda: sing(1.5, [(0, 400), (.25, 450 * lift()), (.7, 400), (1, 350)], [(0, "m"), (1, "m")], [(0, 0), (.15, .8), (.6, 1), (1, 0)], .1, .016),
    "protest": lambda: sing(0.75, [(0, 520), (.3, 600 * lift()), (.6, 460), (1, 400)], [(0, "m"), (.25, "u"), (.7, "o"), (1, "m")], [(0, 0), (.15, 1), (.35, .6), (.5, .95), (1, 0)], .16, .03),
    "happy": lambda: sing(0.58, [(0, 560), (.35, 620), (.48, 760 * lift()), (.8, 880 * lift()), (1, 840)], [(0, "u"), (.3, "a"), (.45, "u"), (.7, "a"), (1, "a")], [(0, .2), (.18, .9), (.42, .2), (.6, 1), (1, 0)], .16),
    "ask": lambda: sing(0.95, [(0, 470), (.35, 450), (.75, 640 * lift()), (1, 760)], [(0, "m"), (.45, "u"), (1, "u")], [(0, 0), (.15, .7), (.7, 1), (1, 0)], .12),
    "hello": lambda: sing(0.68, [(0, 560), (.3, 680 * lift()), (.45, 560), (.75, 620 * lift()), (1, 560)], [(0, "u"), (.28, "a"), (.46, "m"), (.7, "o"), (1, "u")], [(0, .1), (.2, 1), (.44, .25), (.62, .9), (1, 0)], .16),
    "tear": lambda: sing(1.4, [(0, 440), (.3, 700 * lift()), (.55, 740), (1, 420)], [(0, "u"), (.3, "a"), (.7, "o"), (1, "m")], [(0, 0), (.2, .8), (.5, 1), (1, 0)], .2, .022),
    "startle": lambda: sing(0.36, [(0, 560), (.3, 900 * lift()), (1, 820)], [(0, "i"), (.4, "a"), (1, "i")], [(0, .4), (.15, 1), (.5, .5), (1, 0)], .3),
}
def giggle():
    d = 0.8; x = np.zeros(n_(d)); k = int(rng.integers(3, 6)); at = 0.0
    for j in range(k):
        L = U(0.10, 0.13); f = (760 - 45 * j) * lift(.04)
        y = sing(L, [(0, f), (.4, f * 1.1), (1, f * .92)], [(0, "e"), (.5, "a"), (1, "e")], [(0, .2), (.25, 1), (1, 0)], .3) * (1 - .1 * j)
        i = n_(at); m = min(len(y), len(x) - i); x[i:i + m] += y[:m]; at += L + U(0.015, 0.035)
    return x
def gulp():
    x = np.zeros(n_(0.9)); a = sing(0.22, [(0, 520), (1, 300)], [(0, "o"), (1, "m")], [(0, .3), (.3, 1), (1, 0)], .1)
    b = sing(0.42, [(0, 430), (.5, 480 * lift()), (1, 420)], [(0, "m"), (1, "m")], [(0, 0), (.3, .7), (1, 0)], .1)
    x[:len(a)] += a; i = n_(0.36); x[i:i + len(b)] += b
    return x
V["giggle"], V["gulp"] = giggle, gulp
def breath(d, peak, lo, hi, hum=0.0):
    t = tt(d); u = t / d; e = np.interp(u, [0, peak, 1], [0, 1, 0]) ** 1.6
    x = filt(pink(len(t)), lo, hi); x = x / np.std(x) * e
    if hum: x += hum * np.sin(2 * np.pi * np.cumsum(np.interp(u, [0, .3, 1], [400, 420, 310])) / SR) * e
    return x
def snore():
    x = np.zeros(n_(2.5)); a = breath(1.0, .6, 250, 1100); t = tt(1.0); a *= 1 + .35 * np.sin(2 * np.pi * 22 * t)
    b = breath(1.2, .3, 350, 1700, .35); x[:len(a)] += a * .8; i = n_(1.2); x[i:i + len(b)] += b * .7
    return x
def rustle(d): n = n_(d); return room(filt(pink(n), 220, 1700) * env(d, d * .3, d * .25) + .7 * fibres(n, 420) * env(d, d * .3, d * .3))
def plop(d): return thump(d, U(240, 290), 140) + .5 * np.pad(squash(d * .9), (0, n_(d) - n_(d * .9)))

# 種類、層、張數、怎麼做、響度（loud，照原本那套量出來的，dBA）、最大聲不超過多少
SETS = [
    ("press", "body", 6, lambda: thump(.30, U(230, 280), 140), -34, -9), ("press", "wet", 8, lambda: squash(.36), -29, -10), ("press", "air", 6, lambda: puff(.13), -34, -13),
    ("release", "air", 8, lambda: puff(.13, 3200), -32, -11), ("release", "wet", 8, lambda: fluff_up(.29), -32, -11), ("release", "body", 5, lambda: thump(.24, U(200, 240), 165), -35, -10),
    ("pull", "loop", 4, lambda: stretch_loop(2.2), -32, -10), ("pull", "strand", 10, lambda: tick(.11), -35, -12),
    ("rub", "loop", 4, lambda: stroke_loop(2.2), -31, -10), ("rub", "loop61", 4, lambda: stroke_loop(2.2), -30, -10),
    ("settle", "bubble", 10, lambda: tick(.11, U(520, 980)), -34, -12), ("settle", "hiss", 3, lambda: puff(.40, 2600), -34, -18),
] + [("voice", k, c, V[k], -26, -8) for k, c in dict(poke=6, mmm=4, protest=4, happy=6, ask=4, giggle=6, gulp=4, hello=6, tear=4, startle=6).items()] + [
    ("fx", "crawl", 8, lambda: rustle(.35), -32, -12), ("fx", "climb", 8, lambda: rustle(.45), -32, -12), ("fx", "land", 4, lambda: plop(.26), -32, -8),
    ("fx", "swimin", 4, lambda: rustle(.7), -30, -12), ("fx", "cling", 4, lambda: squash(.3), -31, -11), ("fx", "unstick", 4, lambda: fluff_up(.3), -31, -11),
    ("fx", "drip", 6, lambda: tick(.12, U(600, 900)), -34, -12), ("fx", "topple", 4, lambda: plop(.4), -29, -8), ("fx", "fallout", 4, lambda: fluff_up(.6), -33, -11),
    ("fx", "snore", 4, snore, -32, -10), ("fx", "sigh", 4, lambda: breath(U(1.9, 2.3), .22, 300, 1900, .25), -29, -12),
]

def loud(x):
    """人耳聽起來多大聲：A 加權之後，最大聲的那 0.1 秒"""
    X = np.fft.rfft(x); f2 = np.fft.rfftfreq(len(x), 1 / SR) ** 2
    A = 1.2589 * 12194 ** 2 * f2 ** 2 / ((f2 + 20.6 ** 2) * np.sqrt((f2 + 107.7 ** 2) * (f2 + 737.9 ** 2)) * (f2 + 12194 ** 2))
    y = np.fft.irfft(X * A, len(x)) ** 2; w = min(len(x), n_(0.1))
    return 10 * np.log10(np.convolve(y, np.ones(w) / w, "valid").max() + 1e-12)

def main():
    path = os.path.join(OUT, "manifest.json"); m = json.load(open(path, encoding="utf-8"))
    for f in glob.glob(os.path.join(OUT, "cloud-*.wav")): os.remove(f)
    for kind, layer, count, make, want, peak in SETS:
        assert len(m[kind][layer]) == count, (kind, layer, len(m[kind][layer]))
        names = []
        for i in range(count):
            x = make(); assert np.all(np.isfinite(x)), (kind, layer)
            if "loop" not in layer: x = sosfiltfilt(butter(2, 40, "high", fs=SR, output="sos"), x); k = n_(.004); x[:k] *= np.linspace(0, 1, k); x[-k:] *= np.linspace(1, 0, k)
            x = x * min(10 ** ((want - loud(x)) / 20), 10 ** (peak / 20) / np.max(np.abs(x)))
            names.append(f"cloud-{kind}-{layer}-{i + 1:02d}.wav")
            wavfile.write(os.path.join(OUT, names[-1]), SR, (x * 32767).astype(np.int16))
        m[kind][layer] = names
    json.dump(m, open(path, "w", encoding="utf-8", newline="\n"), ensure_ascii=False, indent=2)
    print("ok", sum(s[2] for s in SETS))

if __name__ == "__main__":
    main()
