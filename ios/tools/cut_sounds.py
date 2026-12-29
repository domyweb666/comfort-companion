"""雲朵的聲音，AI 版（多米 2026-12-29：合成那套不喜歡，改用 AI 生成）。來源是 fal.ai 的 elevenlabs/sound-effects/v3，每段裡有好幾個、中間有靜音。
這支把每一段切成一個一個，挑好的、對齊響度，寫成 Resources/cloud-*.wav 並更新 manifest.json。

用法：python ios/tools/cut_sounds.py 原始檔資料夾 [A|B] [--look]    A 小動物的聲音、B 陶笛；--look 只看切出幾個，不寫檔
"""
import glob, json, os, subprocess, sys
import numpy as np
from scipy.io import wavfile
from scipy.signal import resample_poly
from make_sounds import OUT, SR, filt, loud, n_

OUT = os.environ.get("CLOUD_OUT", OUT)   # 試聽用：寫到別的資料夾

# 種類、層、張數、原始檔編號（B 的聲音 +20）、最長幾秒、響度 dBA、最大聲 dB
SETS = [("press", "body", 6, 3, .35, -34, -9), ("press", "wet", 8, 0, .45, -29, -8), ("press", "air", 6, 2, .2, -34, -12),
        ("release", "air", 8, 2, .2, -33, -11), ("release", "wet", 8, 1, .45, -31, -10), ("release", "body", 5, 3, .28, -36, -10),
        ("pull", "strand", 10, 4, .14, -35, -10), ("settle", "bubble", 10, 4, .14, -35, -10), ("settle", "hiss", 3, 1, .5, -35, -15),
        ("fx", "crawl", 8, 7, .5, -32, -10), ("fx", "climb", 8, 7, .6, -32, -10), ("fx", "land", 4, 8, .4, -32, -8), ("fx", "swimin", 4, 7, .9, -31, -10),
        ("fx", "cling", 4, 0, .4, -31, -9), ("fx", "unstick", 4, 1, .45, -32, -10), ("fx", "drip", 6, 4, .14, -35, -10), ("fx", "topple", 4, 8, .5, -30, -8),
        ("fx", "fallout", 4, 1, .8, -33, -10), ("fx", "snore", 4, 10, 3.2, -32, -9), ("fx", "sigh", 4, 9, 3.0, -29, -9),
        ("voice", "poke", 6, 20, .5, -26, -7), ("voice", "mmm", 4, 21, 2.4, -27, -8), ("voice", "protest", 4, 22, 1.2, -27, -8), ("voice", "happy", 6, 23, .9, -26, -7),
        ("voice", "ask", 4, 24, 1.3, -26, -7), ("voice", "giggle", 6, 25, 1.4, -27, -7), ("voice", "gulp", 4, 26, 1.2, -27, -8), ("voice", "hello", 6, 27, 1.1, -26, -7),
        ("voice", "tear", 4, 28, 2.0, -27, -8), ("voice", "startle", 6, 29, .5, -27, -7)]
LOOPS = [("pull", "loop", 4, 5, -32), ("rub", "loop", 4, 6, -31), ("rub", "loop61", 4, 6, -30)]

def read(d, i):
    p = glob.glob(os.path.join(d, f"{i}.*"))[0]
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", p, "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"], capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.float32).astype(float)

def cut(x, gap, down=30):
    """一段裡有聲音的地方，一塊一塊：[(開始, 結束)]"""
    h = n_(.005); e = np.array([np.sqrt(np.mean(x[i:i + 2 * h] ** 2)) for i in range(0, len(x) - 2 * h, h)]) + 1e-7
    db = 20 * np.log10(e); on = db > max(db.max() - down, np.percentile(db, 10) + 8)
    out = []
    for i in np.flatnonzero(on):
        if out and (i - out[-1][1]) * h <= gap * SR: out[-1][1] = i
        else: out.append([i, i])
    return [(max(0, a * h - n_(.006)), min(len(x), (b + 3) * h + n_(.04))) for a, b in out if (b - a) * h >= n_(.02)]

def takes(x, longest, need=4):
    gap = .25 if longest > 1 else .12 if longest > .3 else .05
    best = []
    for down in (30, 24, 19, 15, 11):                # 黏在一起分不開就把門檻往上調
        t = [x[a:b] for a, b in cut(x, gap, down)]
        if len(t) > len(best): best = t
        if len(best) >= min(4, need): break
    t = [tight(y) for y in best] if longest <= .5 else best
    if not t: return []
    top = max(loud(y) for y in t)
    return [y for y in t if loud(y) > top - 14]      # 太小聲的多半是殘響、雜音

def tight(y):
    """按下去要馬上有聲音：從它大聲起來的地方開始，不要前面慢慢摸的那一段"""
    w = n_(.01); e = np.sqrt(np.convolve(y ** 2, np.ones(w) / w, "same"))
    return y[max(0, int(np.argmax(e > e.max() * .25)) - n_(.008)):]

def shape(y, longest):
    long = len(y) > n_(longest)
    y = y[:n_(longest)].copy(); a, b = min(n_(.003), len(y) // 4), min(n_(.05 if not long else max(.06, longest * .35)), len(y) // 2)
    y[:a] *= np.linspace(0, 1, a); y[-b:] *= .5 + .5 * np.cos(np.linspace(0, np.pi, b))
    return y

# 太亮、刺耳的幾段收高頻（來源編號：從幾 Hz 開始收）；風聲太低的切掉
SOFT, LOW = {0: 2600, 5: 3000, 6: 2600, 7: 3500}, {2: 220}
def tone(x, src):
    if src in SOFT: x = filt(filt(x, None, SOFT[src], 1), None, SOFT[src] * 2.5, 1)
    return filt(x, LOW.get(src, 60), None)

def level(y, want, peak): return y * min(10 ** ((want - loud(y)) / 20), 10 ** (peak / 20) / np.max(np.abs(y)))

def main():
    d, style, look = sys.argv[1], (sys.argv + ["A"])[2], "--look" in sys.argv
    path = os.path.join(OUT, "manifest.json"); m = json.load(open(path, encoding="utf-8")); done = []
    if not look:
        for f in glob.glob(os.path.join(OUT, "cloud-*.wav")): os.remove(f)
    def write(kind, layer, i, y):
        f = f"cloud-{kind}-{layer}-{i + 1:02d}.wav"; wavfile.write(os.path.join(OUT, f), SR, (np.clip(y, -1, 1) * 32767).astype(np.int16)); return f
    for kind, layer, count, src, longest, want, peak in SETS:
        src += 20 if style == "B" and kind == "voice" else 0
        t = takes(tone(read(d, src), src), longest, count)
        print(f"{kind}.{layer:8s} {len(t):2d}/{count}  " + " ".join(f"{len(y) / SR:.2f}" for y in t))
        if look: continue
        assert t, (kind, layer)
        names = []
        for i in range(count):
            y = t[i % len(t)]
            if i >= len(t): up = [21, 19, 22, 18][(i // len(t) - 1) % 4]; y = resample_poly(y, up, 20)   # 不夠就拿同一個換一點音高
            names.append(write(kind, layer, i, level(shape(y, longest), want, peak)))
        m[kind][layer] = names
    for kind, layer, count, src, want in LOOPS:
        x = tone(read(d, src), src); L, f = n_(2.6), n_(.35); names = []
        if look: print(kind, layer, round(len(x) / SR, 2)); continue
        for i in range(count):                         # 頭尾交叉淡化，接起來沒有縫
            s = int((len(x) - L - f) * i / max(1, count - 1)); y = x[s:s + L].copy(); w = np.sqrt(np.linspace(0, 1, f))
            y[:f] = y[:f] * w + x[s + L:s + L + f] * w[::-1]
            names.append(write(kind, layer, i, level(y, want, -8)))
        m[kind][layer] = names
    if not look: json.dump(m, open(path, "w", encoding="utf-8", newline="\n"), ensure_ascii=False, indent=2)

if __name__ == "__main__":
    main()
