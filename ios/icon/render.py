# 雲朵圖示：照 prototype/web/icon.svg 的數字用 PIL 畫 4 倍再縮小。滿版、不留圓角（iOS 自己切）、沒有透明
# 用法：python render.py ../NieNie/Assets.xcassets/AppIcon.appiconset/AppIcon.png 1024
import sys
from PIL import Image, ImageDraw

SS = 4
N = 1024 * SS
K = N / 64   # svg 的 viewBox 是 64
SKY, BODY, INK = (0xBF, 0xDD, 0xF2), (0xF7, 0xF6, 0xF2), (0x3B, 0x3F, 0x55)


def render(out, size):
    im = Image.new('RGB', (N, N), SKY)
    d = ImageDraw.Draw(im)

    def dot(x, y, r, c):
        d.ellipse([(x - r) * K, (y - r) * K, (x + r) * K, (y + r) * K], fill=c)

    for x, y, r in ((16, 36, 9), (25, 28, 11), (38, 25, 13), (49, 36, 9)):
        dot(x, y, r, BODY)
    d.rounded_rectangle([12 * K, 32 * K, 54 * K, 47 * K], radius=7.5 * K, fill=BODY)
    dot(27, 35, 2, INK)
    dot(39, 35, 2, INK)
    # 嘴：M30.5 38.5 q2.5 2.6 5 0，線寬 1.4、圓頭
    for i in range(401):
        t = i / 400
        dot(30.5 + 5 * t, 38.5 + 2 * (1 - t) * t * 2.6, 0.7, INK)
    im.resize((size, size), Image.LANCZOS).save(out)


if __name__ == '__main__':
    render(sys.argv[1], int(sys.argv[2]))
    print('ok', sys.argv[1], sys.argv[2])
