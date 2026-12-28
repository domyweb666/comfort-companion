"""日記用的思源宋體（Noto Serif TC，OFL 授權）：從可變字型切出 App 要包的兩份。
Regular：Big5 全部的字，寫日記、對話用。SemiBold：只有程式裡出現過的字，標題和按鈕用；改了標題的字要重跑一次。
缺的字 iOS 會自己換成系統字體。

用法：python ios/tools/make_fonts.py [NotoSerifTC-VF.ttf 的路徑]
"""
import glob, os, sys
from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

here = os.path.dirname(os.path.abspath(__file__))
src = sys.argv[1] if len(sys.argv) > 1 else "C:/Windows/Fonts/NotoSerifTC-VF.ttf"
out = os.path.join(here, "..", "NieNie", "Resources", "fonts")
os.makedirs(out, exist_ok=True)

basic = set(range(0x20, 0x7F)) | set(range(0xA0, 0x180)) | set(range(0x2010, 0x2040)) | set(range(0x3000, 0x3130)) | set(range(0xFF01, 0xFF5F))
big5 = set()
for hi in range(0xA1, 0xFA):
    for lo in list(range(0x40, 0x7F)) + list(range(0xA1, 0xFF)):
        try:
            big5.update(ord(c) for c in bytes([hi, lo]).decode("big5"))
        except UnicodeDecodeError:
            pass
used = set()
for f in glob.glob(os.path.join(here, "..", "NieNie", "**", "*.swift"), recursive=True):
    used.update(ord(c) for c in open(f, encoding="utf-8").read())

for name, weight, chars in [("Regular", 400, basic | big5), ("SemiBold", 600, basic | {c for c in used if c > 0x7F})]:
    font = instancer.instantiateVariableFont(TTFont(src), {"wght": weight})
    o = subset.Options()
    o.layout_features = ["kern", "mark", "mkmk", "ccmp", "locl", "palt"]
    o.hinting = False
    o.name_IDs = ["*"]
    s = subset.Subsetter(o)
    s.populate(unicodes=chars)
    s.subset(font)
    ps = "NotoSerifTC-" + name
    for r in list(font["name"].names):
        if r.nameID in (16, 17, 21, 22, 25):
            font["name"].names.remove(r)
    for i, v in {1: "Noto Serif TC" + ("" if name == "Regular" else " " + name), 2: "Regular", 3: ps, 4: "Noto Serif TC " + name, 6: ps}.items():
        font["name"].setName(v, i, 3, 1, 0x409)
        font["name"].setName(v, i, 1, 0, 0)
    font["OS/2"].usWeightClass = weight
    path = os.path.join(out, ps + ".ttf")
    font.save(path)
    print(ps, len(font.getBestCmap()), "chars", os.path.getsize(path) // 1024, "KB")
